//! The app's screen: a language's recent files, its interactive prompt and a new file. Enter
//! runs a file in Terminal or opens the prompt's own screen, and E opens a file in Editor.

const std = @import("std");
const builtin = @import("builtin");
const kit = @import("kit");
const language = @import("language.zig");
const repls = @import("repl.zig");
const scripts = @import("scripts.zig");
const sessions = @import("session.zig");
const shell = @import("shell.zig");
const tools = @import("tools.zig");

pub const Language = language.Language;

const max_path = 1024;
const max_lines = scripts.max_entries + 6;
const list_top = kit.widgets.content.y;
const list_height = kit.widgets.content.h;
const header_height = 23;
const item_height = 25;
const item_gap = 2;
const row_left = 4;
const row_width = 312;
const text_x = 12;
const label_right = 293;
const exe = if (builtin.os.tag == .windows) ".exe" else "";
const terminal_name = "qubix-terminal" ++ exe;
const editor_name = "qubix-editor" ++ exe;

/// Screens for the documentation.
pub const Example = enum { recent, missing_tool, empty };
/// Screens of the interactive prompt for the documentation: see showPromptExample.
pub const PromptExample = repls.Example;

/// Where the app finds what it needs. main() works these out from the environment.
pub const Places = struct {
    /// The home folder: QUBIX_HOME, or else HOME.
    home: []const u8,
    /// The folder of this program, where Terminal and Editor lie beside it.
    programs: ?[]const u8 = null,
    /// The value of PATH, where the language's tools are looked up.
    path: []const u8 = "",
    /// The environment that the interpreter of the interactive prompt gets.
    environment: ?*const std.process.Environ.Map = null,
};

/// What a row of the list does.
pub const Choice = union(enum) { script: usize, prompt, new };

/// A line of the list, at its place from the top of the list.
const Line = struct {
    kind: enum { header, script, empty, prompt, new },
    /// The script's index, for a script line.
    index: usize = 0,
    y: i32,
};

/// A box over the list, until the next key: what went wrong and how to fix it.
pub const Notice = struct {
    title: []const u8,
    lines: [3]?[]const u8 = .{ null, null, null },
};

fn joinPath(buffer: []u8, parts: []const []const u8) []const u8 {
    var length: usize = 0;
    for (parts, 0..) |part, index| {
        const slash: []const u8 = if (index == 0) "" else "/";
        if (length + slash.len + part.len > buffer.len) return buffer[0..0];
        @memcpy(buffer[length..][0..slash.len], slash);
        @memcpy(buffer[length + slash.len ..][0..part.len], part);
        length += slash.len + part.len;
    }
    return buffer[0..length];
}

pub const Runner = struct {
    io: std.Io,
    language: Language = .python,
    tools: language.Tools = .empty,
    path_variable: [4096]u8 = undefined,
    path_variable_len: usize = 0,
    /// The language's folder, absolute when it exists.
    folder: [max_path]u8 = undefined,
    folder_len: usize = 0,
    terminal: [max_path]u8 = undefined,
    terminal_len: usize = 0,
    editor: [max_path]u8 = undefined,
    editor_len: usize = 0,
    environment: ?*const std.process.Environ.Map = null,
    /// The interactive prompt, in front of the list while it is open.
    repl: repls.Repl = .{},
    prompt_open: bool = false,
    /// Takes the interpreter's place in the tests.
    fake: ?*sessions.Fake = null,
    list: scripts.Scripts = .{},
    /// The selected choice, counted over scripts, the prompt and New.
    selected: usize = 0,
    /// How far the list is scrolled, in pixels.
    scroll: i32 = 0,
    notice: ?Notice = null,
    notice_buffer: [48]u8 = undefined,
    /// The file that New made, to select when Editor quits.
    created: [scripts.max_name]u8 = undefined,
    created_len: usize = 0,
    /// What the runtime opens after handleKey returns: Terminal's command line, or the
    /// path for Editor.
    command: shell.Line = .{},
    argument: [max_path]u8 = undefined,

    fn about(self: *const Runner) language.Info {
        return self.language.info();
    }

    fn folderPath(self: *const Runner) []const u8 {
        return self.folder[0..self.folder_len];
    }

    pub fn choiceCount(self: *const Runner) usize {
        return self.list.count + 2;
    }

    pub fn choice(self: *const Runner, index: usize) Choice {
        if (index < self.list.count) return .{ .script = index };
        if (index == self.list.count) return .prompt;
        return .new;
    }

    fn choiceIndex(self: *const Runner, wanted: Choice) usize {
        return switch (wanted) {
            .script => |index| index,
            .prompt => self.list.count,
            .new => self.choiceCount() - 1,
        };
    }

    /// The lines of the list and their places. Returns how many there are, and the height.
    fn layout(self: *const Runner, lines: *[max_lines]Line) struct { count: usize, height: i32 } {
        var count: usize = 0;
        var y: i32 = 0;
        const add = struct {
            fn line(all: *[max_lines]Line, length: *usize, top: *i32, kind: @FieldType(Line, "kind"), index: usize) void {
                all[length.*] = .{ .kind = kind, .index = index, .y = top.* };
                length.* += 1;
                top.* += if (kind == .header) header_height else item_height + item_gap;
            }
        }.line;
        add(lines, &count, &y, .header, 0);
        if (self.list.count == 0) add(lines, &count, &y, .empty, 0);
        for (0..self.list.count) |index| add(lines, &count, &y, .script, index);
        add(lines, &count, &y, .header, 1);
        add(lines, &count, &y, .prompt, 0);
        add(lines, &count, &y, .new, 0);
        return .{ .count = count, .height = y - item_gap };
    }

    fn isChoiceLine(self: *const Runner, line: Line) bool {
        return switch (self.choice(self.selected)) {
            .script => |index| line.kind == .script and line.index == index,
            .prompt => line.kind == .prompt,
            .new => line.kind == .new,
        };
    }

    /// Scrolls so that the selected row shows, with its heading when it is the first below it.
    fn showSelected(self: *Runner) void {
        var lines: [max_lines]Line = undefined;
        const shape = self.layout(&lines);
        for (lines[0..shape.count], 0..) |line, position| {
            if (!self.isChoiceLine(line)) continue;
            const top = if (position > 0 and lines[position - 1].kind == .header) lines[position - 1].y else line.y;
            const bottom = line.y + item_height;
            if (top < self.scroll) self.scroll = top;
            if (bottom > self.scroll + list_height) self.scroll = bottom - list_height;
        }
        self.scroll = std.math.clamp(self.scroll, 0, @max(0, shape.height - list_height));
    }

    fn selectedName(self: *const Runner) ?[]const u8 {
        return switch (self.choice(self.selected)) {
            .script => |index| self.list.entries[index].slice(),
            else => null,
        };
    }

    /// Reads the tools and the folder again, keeping the selection on the same row, or on
    /// the file that New made.
    fn read(self: *Runner) void {
        var kept: [scripts.max_name]u8 = undefined;
        var kept_len: ?usize = null;
        const before = self.choice(self.selected);
        if (self.selectedName()) |name| {
            @memcpy(kept[0..name.len], name);
            kept_len = name.len;
        }
        if (self.created_len > 0) {
            @memcpy(kept[0..self.created_len], self.created[0..self.created_len]);
            kept_len = self.created_len;
            self.created_len = 0;
        }
        self.tools = tools.find(self.io, self.path_variable[0..self.path_variable_len]);
        scripts.read(self.io, self.folderPath(), self.language, &self.list);
        self.selected = switch (before) {
            .script => |index| @min(index, self.list.count -| 1),
            .prompt => self.choiceIndex(.prompt),
            .new => self.choiceIndex(.new),
        };
        if (kept_len) |length| if (self.list.find(kept[0..length])) |index| {
            self.selected = index;
        };
        self.selected = @min(self.selected, self.choiceCount() - 1);
        self.showSelected();
    }

    pub fn init(self: *Runner, io: std.Io, chosen: Language, places: Places) void {
        self.* = .{ .io = io, .language = chosen, .environment = places.environment };
        if (places.path.len <= self.path_variable.len) {
            @memcpy(self.path_variable[0..places.path.len], places.path);
            self.path_variable_len = places.path.len;
        }
        var buffer: [max_path]u8 = undefined;
        const folder = joinPath(&buffer, &.{ places.home, chosen.info().name });
        // Editor gets a full path; it doesn't start in the home folder.
        self.folder_len = std.Io.Dir.cwd().realPathFile(io, folder, &self.folder) catch blk: {
            @memcpy(self.folder[0..folder.len], folder);
            break :blk folder.len;
        };
        if (places.programs) |programs| {
            self.terminal_len = joinPath(&self.terminal, &.{ programs, terminal_name }).len;
            self.editor_len = joinPath(&self.editor, &.{ programs, editor_name }).len;
        }
        self.read();
        // The first row, whatever was there before.
        self.selected = 0;
        self.scroll = 0;
    }

    /// Terminal or Editor has quit: a file may be new or changed, or a tool installed.
    pub fn resumed(self: *Runner, _: *kit.Environment) void {
        self.read();
    }

    fn isInstalled(self: *const Runner, program: []const u8) bool {
        if (program.len == 0) return false;
        std.Io.Dir.cwd().access(self.io, program, .{}) catch return false;
        return true;
    }

    fn missingTool(self: *Runner, tool: language.Tool) void {
        const title = std.fmt.bufPrint(&self.notice_buffer, "{t} isn't installed.", .{tool}) catch unreachable;
        self.notice = .{ .title = title, .lines = tool.install() };
    }

    /// Whether the tool and Terminal are there. If not, a notice says which is missing.
    fn canRun(self: *Runner, tool: language.Tool) bool {
        if (!self.tools.contains(tool)) {
            self.missingTool(tool);
            return false;
        }
        if (!self.isInstalled(self.terminal[0..self.terminal_len])) {
            self.notice = .{ .title = "Terminal isn't installed." };
            return false;
        }
        return true;
    }

    fn openTerminal(self: *Runner, tool: language.Tool) kit.Action {
        if (!self.canRun(tool)) return .none;
        const line = self.command.text() orelse {
            self.notice = .{ .title = "The command is too long." };
            return .none;
        };
        return .{ .open = .{ .path = self.terminal[0..self.terminal_len], .argument = line } };
    }

    /// Runs the script in Terminal.
    pub fn run(self: *Runner, index: usize) kit.Action {
        const entry = &self.list.entries[index];
        if (!self.canRun(language.runTool(self.language, entry.kind))) return .none;
        if (self.language == .rust and entry.kind == .file) {
            // rustc needs the folder for its program to exist.
            var buffer: [max_path]u8 = undefined;
            const home = std.fs.path.dirname(self.folderPath()) orelse ".";
            std.Io.Dir.cwd().createDirPath(self.io, joinPath(&buffer, &.{ home, language.rust_cache })) catch {
                self.notice = .{ .title = "The cache folder can't be made." };
                return .none;
            };
        }
        self.command = .{};
        language.runLine(self.language, entry.slice(), entry.kind, &self.command);
        return self.openTerminal(language.runTool(self.language, entry.kind));
    }

    /// Where the interpreter starts: the language's folder, so that its files can be
    /// imported, or else the home folder.
    fn promptFolder(self: *const Runner) []const u8 {
        std.Io.Dir.cwd().access(self.io, self.folderPath(), .{}) catch return std.fs.path.dirname(self.folderPath()) orelse ".";
        return self.folderPath();
    }

    /// Opens the interactive prompt on its own screen, if the interpreter is installed. evcxr
    /// also needs cargo, to build each entry.
    fn openPrompt(self: *Runner) void {
        const tool = self.about().prompt_tool;
        if (!self.tools.contains(tool)) return self.missingTool(tool);
        if (tool == .evcxr and !self.tools.contains(.cargo)) return self.missingTool(.cargo);
        self.prompt_open = true;
        if (self.fake) |fake| return self.repl.openFake(self.language, fake);
        const environment = self.environment orelse {
            self.prompt_open = false;
            self.notice = .{ .title = "The prompt has no environment." };
            return;
        };
        self.repl.open(self.language, environment, self.promptFolder());
    }

    fn openEditor(self: *Runner, path: []const u8) kit.Action {
        if (path.len == 0) {
            self.notice = .{ .title = "The path is too long." };
            return .none;
        }
        return .{ .open = .{ .path = self.editor[0..self.editor_len], .argument = path } };
    }

    /// Opens the script in Editor; for a cargo project, its main file.
    fn edit(self: *Runner, index: usize) kit.Action {
        if (!self.isInstalled(self.editor[0..self.editor_len])) {
            self.notice = .{ .title = "Editor isn't installed." };
            return .none;
        }
        const entry = &self.list.entries[index];
        const path = if (entry.kind == .project)
            joinPath(&self.argument, &.{ self.folderPath(), entry.slice(), "src/main.rs" })
        else
            joinPath(&self.argument, &.{ self.folderPath(), entry.slice() });
        return self.openEditor(path);
    }

    /// Makes a file with a short program in the language's folder, and opens it in Editor.
    fn newFile(self: *Runner) kit.Action {
        if (!self.isInstalled(self.editor[0..self.editor_len])) {
            self.notice = .{ .title = "Editor isn't installed." };
            return .none;
        }
        const cwd = std.Io.Dir.cwd();
        cwd.createDirPath(self.io, self.folderPath()) catch {
            self.notice = .{ .title = "The folder can't be made." };
            return .none;
        };
        var name_buffer: [64]u8 = undefined;
        const name = scripts.newName(self.io, self.folderPath(), self.language, &name_buffer) orelse {
            self.notice = .{ .title = "No free name for a new file." };
            return .none;
        };
        const path = joinPath(&self.argument, &.{ self.folderPath(), name });
        cwd.writeFile(self.io, .{ .sub_path = path, .data = self.about().template, .flags = .{ .exclusive = true } }) catch {
            self.notice = .{ .title = "The file can't be made." };
            return .none;
        };
        @memcpy(self.created[0..name.len], name);
        self.created_len = name.len;
        return self.openEditor(path);
    }

    fn move(self: *Runner, down: bool) void {
        if (down) {
            if (self.selected + 1 < self.choiceCount()) self.selected += 1;
        } else self.selected -|= 1;
        self.showSelected();
    }

    pub fn handleKey(self: *Runner, event: kit.KeyEvent) kit.Action {
        if (self.prompt_open) {
            if (self.repl.handleKey(event) == .leave) {
                self.prompt_open = false;
                // Something run at the prompt may have made or changed a file.
                self.read();
            }
            return .none;
        }
        if (!event.down) return .none;
        self.notice = null;
        if (event.ctrl or event.alt) return .none;
        switch (event.key) {
            .character => |character| switch (character) {
                'f' => self.move(false),
                'x' => self.move(true),
                'e', 'E' => switch (self.choice(self.selected)) {
                    .script => |index| return self.edit(index),
                    else => {},
                },
                else => {},
            },
            .named => |named| switch (named) {
                .up => self.move(false),
                .down => self.move(true),
                .enter => return switch (self.choice(self.selected)) {
                    .script => |index| self.run(index),
                    .prompt => {
                        self.openPrompt();
                        return .none;
                    },
                    .new => self.newFile(),
                },
                .esc => return .quit,
                else => {},
            },
        }
        return .none;
    }

    /// Puts the app in a state for a documentation snapshot, without files: the sketch's
    /// convert.py for Python, and two entries for the others.
    pub fn showExample(self: *Runner, chosen: Language, example: Example) void {
        self.* = .{ .io = self.io, .language = chosen };
        self.tools = .initMany(&.{ .python3, .ocaml, .rustc, .cargo, .evcxr });
        const names: []const []const u8 = switch (example) {
            .empty => &.{},
            else => switch (chosen) {
                .python => &.{"convert.py"},
                .ocaml => &.{ "convert.ml", "hello.ml" },
                .rust => &.{ "counter", "hello.rs" },
            },
        };
        for (names, 0..) |name, index| {
            const kind: language.Kind = if (std.mem.endsWith(u8, name, chosen.info().extension)) .file else .project;
            var entry: scripts.Entry = .{ .name_len = name.len, .kind = kind, .changed = @intCast(names.len - index) };
            @memcpy(entry.name[0..name.len], name);
            self.list.entries[index] = entry;
        }
        self.list.count = names.len;
        if (example == .missing_tool) self.missingTool(chosen.info().file_tool);
        self.showSelected();
    }

    pub fn tickInterval(self: *const Runner) ?u32 {
        return if (self.prompt_open) self.repl.tickInterval() else null;
    }

    pub fn tick(self: *Runner, elapsed_ms: u32) void {
        if (self.prompt_open) self.repl.tick(elapsed_ms);
    }

    /// Puts the app on the interactive prompt's screen for a documentation snapshot, without
    /// an interpreter: the sketch's conversion with the next entry being typed, a block being
    /// typed, an error, or an entry that is still running.
    pub fn showPromptExample(self: *Runner, chosen: Language, example: PromptExample) void {
        self.showExample(chosen, .recent);
        self.prompt_open = true;
        self.repl.showExample(chosen, example);
    }

    fn renderItem(self: *const Runner, canvas: *kit.Canvas, theme: *const kit.Theme, top: i32, name: []const u8, label: []const u8, is_selected: bool) void {
        _ = self;
        const rect: kit.Rect = .{ .x = row_left, .y = top, .w = row_width, .h = item_height };
        const is_filled = is_selected and theme.selected == .fill;
        canvas.fill(rect, if (is_selected) theme.selected_tile else theme.tile);
        if (is_selected and !is_filled) canvas.stroke(rect, 1, theme.main);
        const text_y = top + @divTrunc(item_height - kit.mono.cap_height, 2);
        const room: usize = @intCast(@divTrunc(label_right - text_x - kit.mono.measure(label) - kit.mono.advance, kit.mono.advance));
        var buffer: [64]u8 = undefined;
        const shown = if (name.len <= room) name else blk: {
            const kept = @min(room -| 1, buffer.len - 1);
            @memcpy(buffer[0..kept], name[0..kept]);
            buffer[kept] = '~';
            break :blk buffer[0 .. kept + 1];
        };
        kit.mono.draw(canvas, text_x, text_y, shown, if (is_filled) theme.text_on_main else theme.name);
        kit.mono.drawRightAligned(canvas, label_right, text_y, label, if (is_filled) theme.text_on_main else theme.text);
    }

    fn renderList(self: *const Runner, canvas: *kit.Canvas, theme: *const kit.Theme) void {
        var lines: [max_lines]Line = undefined;
        const shape = self.layout(&lines);
        const info = self.about();
        for (lines[0..shape.count]) |line| {
            const top = list_top + line.y - self.scroll;
            if (top + item_height < list_top or top >= list_top + list_height) continue;
            const text_y = top + @divTrunc(item_height - kit.mono.cap_height, 2);
            const is_selected = self.isChoiceLine(line);
            switch (line.kind) {
                .header => kit.mono.draw(canvas, text_x - 2, top + 6, if (line.index == 0) info.recent else "Start", theme.highlight),
                .empty => kit.mono.draw(canvas, text_x, text_y, "Nothing here yet.", theme.text),
                .script => {
                    const entry = &self.list.entries[line.index];
                    var buffer: [scripts.max_name + 1]u8 = undefined;
                    const name = if (entry.kind == .project) std.fmt.bufPrint(&buffer, "{s}/", .{entry.slice()}) catch entry.slice() else entry.slice();
                    self.renderItem(canvas, theme, top, name, "Run", is_selected);
                },
                .prompt => self.renderItem(canvas, theme, top, "Interactive prompt", info.prompt_mark, is_selected),
                .new => self.renderItem(canvas, theme, top, info.new, "New", is_selected),
            }
        }
    }

    fn renderNotice(canvas: *kit.Canvas, theme: *const kit.Theme, notice: Notice) void {
        var count: i32 = 0;
        for (notice.lines) |line| count += @intFromBool(line != null);
        const rect: kit.Rect = .{ .x = 10, .y = 36, .w = kit.width - 20, .h = 30 + count * 16 };
        canvas.fill(rect, theme.background);
        canvas.stroke(rect, 1, theme.main);
        canvas.strokeCorners(rect, 4, theme.highlight);
        kit.mono.draw(canvas, rect.x + 10, rect.y + 10, notice.title, theme.highlight);
        var y = rect.y + 30;
        for (notice.lines) |line| if (line) |text| {
            kit.mono.draw(canvas, rect.x + 10, y, text, if (std.mem.endsWith(u8, text, ":")) theme.text else theme.name);
            y += 16;
        };
    }

    pub fn render(self: *const Runner, canvas: *kit.Canvas, context: kit.Context) void {
        if (self.prompt_open) return self.repl.render(canvas, context);
        const theme = context.theme;
        canvas.clear(theme.background);
        self.renderList(canvas, theme);
        if (self.notice) |notice| renderNotice(canvas, theme, notice);
        kit.widgets.drawTitleBar(canvas, theme, self.about().name, context.status);
        const is_script = self.choice(self.selected) == .script;
        kit.widgets.drawHintBar(canvas, theme, &.{
            .{ .key = "f/x", .action = "move" },
            .{ .key = "ent", .action = "open" },
            if (is_script) .{ .key = "e", .action = "edit" } else .{ .key = "esc", .action = "quit" },
        }, null);
    }
};

// Too large for the stack.
var test_runner: Runner = undefined;
var test_fake: sessions.Fake = .{};
var escape_runner: Runner = undefined;
var test_canvas: kit.Canvas = .{};

fn letterKey(letter: u8) kit.KeyEvent {
    return .{ .key = .{ .character = letter }, .down = true };
}

fn namedKey(key: kit.NamedKey) kit.KeyEvent {
    return .{ .key = .{ .named = key }, .down = true };
}

/// A home folder with a copy of the sample's files for one language, and a folder with
/// Terminal, Editor and the chosen tools in it, as empty programs.
const Scratch = struct {
    directory: std.testing.TmpDir,
    root: [max_path]u8 = undefined,
    root_len: usize = 0,
    home: [max_path]u8 = undefined,
    home_len: usize = 0,
    bin: [max_path]u8 = undefined,
    bin_len: usize = 0,

    fn init(self: *Scratch, chosen: Language, installed: []const language.Tool) !void {
        const io = std.testing.io;
        self.* = .{ .directory = std.testing.tmpDir(.{}) };
        const dir = self.directory.dir;
        try dir.createDirPath(io, "bin");
        try dir.createDirPath(io, "home");
        for ([_][]const u8{ terminal_name, editor_name }) |name| {
            var path: [64]u8 = undefined;
            try dir.writeFile(io, .{ .sub_path = try std.fmt.bufPrint(&path, "bin/{s}", .{name}), .data = "" });
        }
        for (installed) |tool| {
            var path: [64]u8 = undefined;
            try dir.writeFile(io, .{ .sub_path = try std.fmt.bufPrint(&path, "bin/{t}", .{tool}), .data = "", .flags = .{ .permissions = .executable_file } });
        }
        self.root_len = try dir.realPathFile(io, ".", &self.root);
        const root = self.root[0..self.root_len];
        self.home_len = joinPath(&self.home, &.{ root, "home" }).len;
        self.bin_len = joinPath(&self.bin, &.{ root, "bin" }).len;
        // The sample's files, with their dates in a fixed order.
        var sample_buffer: [max_path]u8 = undefined;
        const sample = scripts.samplePath(&sample_buffer);
        var from: [max_path]u8 = undefined;
        var to: [max_path]u8 = undefined;
        const files: []const []const u8 = switch (chosen) {
            .python => &.{ "python/hello.py", "python/convert.py" },
            .ocaml => &.{ "ocaml/hello.ml", "ocaml/convert.ml" },
            .rust => &.{ "rust/hello.rs", "rust/counter/Cargo.toml", "rust/counter/src/main.rs" },
        };
        for (files, 1..) |file, order| {
            const target = joinPath(&to, &.{ self.home[0..self.home_len], file });
            try std.Io.Dir.cwd().createDirPath(io, std.fs.path.dirname(target).?);
            try std.Io.Dir.copyFile(std.Io.Dir.cwd(), joinPath(&from, &.{ sample, file }), std.Io.Dir.cwd(), target, io, .{});
            try std.Io.Dir.cwd().setTimestamps(io, target, .{ .modify_timestamp = .{ .new = .fromNanoseconds(@as(i96, @intCast(order)) * std.time.ns_per_s) } });
        }
    }

    fn places(self: *const Scratch) Places {
        return .{ .home = self.home[0..self.home_len], .programs = self.bin[0..self.bin_len], .path = self.bin[0..self.bin_len] };
    }
};

test "Enter runs a script in Terminal, and the prompt opens the language's prompt" {
    if (builtin.os.tag == .windows) return error.SkipZigTest;
    var scratch: Scratch = undefined;
    try scratch.init(.python, &.{.python3});
    defer scratch.directory.cleanup();
    const runner = &test_runner;
    runner.init(std.testing.io, .python, scratch.places());
    try std.testing.expectEqualStrings("convert.py", runner.list.entries[0].slice());
    const run_action = runner.handleKey(namedKey(.enter));
    try std.testing.expect(std.mem.endsWith(u8, run_action.open.path, terminal_name));
    try std.testing.expectEqualStrings("python3 python/convert.py", run_action.open.argument.?);
    _ = runner.handleKey(letterKey('x'));
    _ = runner.handleKey(letterKey('x'));
    try std.testing.expectEqual(Choice.prompt, runner.choice(runner.selected));
    runner.fake = &test_fake;
    try std.testing.expectEqual(kit.Action.none, runner.handleKey(namedKey(.enter)));
    try std.testing.expect(runner.prompt_open);
    runner.tick(10);
    try std.testing.expectEqual(sessions.State.ready, runner.repl.session.state);
    // Esc on the empty line comes back to the list, where the prompt is still selected.
    try std.testing.expectEqual(kit.Action.none, runner.handleKey(namedKey(.esc)));
    try std.testing.expect(!runner.prompt_open);
    try std.testing.expectEqual(Choice.prompt, runner.choice(runner.selected));
    try std.testing.expectEqual(null, runner.tickInterval());
}

test "E opens a script in Editor, and a cargo project's main file" {
    if (builtin.os.tag == .windows) return error.SkipZigTest;
    var scratch: Scratch = undefined;
    try scratch.init(.rust, &.{ .rustc, .cargo });
    defer scratch.directory.cleanup();
    const runner = &test_runner;
    runner.init(std.testing.io, .rust, scratch.places());
    try std.testing.expectEqualStrings("counter", runner.list.entries[0].slice());
    const action = runner.handleKey(letterKey('e'));
    try std.testing.expect(std.mem.endsWith(u8, action.open.path, editor_name));
    try std.testing.expect(std.fs.path.isAbsolute(action.open.argument.?));
    try std.testing.expect(std.mem.endsWith(u8, action.open.argument.?, "/rust/counter/src/main.rs"));
    try std.testing.expectEqualStrings("cd rust/counter && cargo run", runner.handleKey(namedKey(.enter)).open.argument.?);
    _ = runner.handleKey(letterKey('x'));
    try std.testing.expect(std.mem.endsWith(u8, runner.handleKey(letterKey('E')).open.argument.?, "/rust/hello.rs"));
    try std.testing.expectEqualStrings("rustc rust/hello.rs -o .cache/qubix/rust/hello && .cache/qubix/rust/hello", runner.handleKey(namedKey(.enter)).open.argument.?);
    var cache: [max_path]u8 = undefined;
    try std.Io.Dir.cwd().access(std.testing.io, joinPath(&cache, &.{ scratch.home[0..scratch.home_len], language.rust_cache }), .{});
}

test "a missing tool is named with how to get it, instead of failing in Terminal" {
    if (builtin.os.tag == .windows) return error.SkipZigTest;
    var scratch: Scratch = undefined;
    try scratch.init(.ocaml, &.{});
    defer scratch.directory.cleanup();
    const runner = &test_runner;
    runner.init(std.testing.io, .ocaml, scratch.places());
    try std.testing.expectEqual(kit.Action.none, runner.handleKey(namedKey(.enter)));
    try std.testing.expectEqualStrings("ocaml isn't installed.", runner.notice.?.title);
    try std.testing.expectEqualStrings("sudo apt install ocaml", runner.notice.?.lines[1].?);
    _ = runner.handleKey(letterKey('x'));
    try std.testing.expectEqual(null, runner.notice);
    _ = runner.handleKey(letterKey('x'));
    try std.testing.expectEqual(Choice.prompt, runner.choice(runner.selected));
    try std.testing.expectEqual(kit.Action.none, runner.handleKey(namedKey(.enter)));
    try std.testing.expectEqualStrings("ocaml isn't installed.", runner.notice.?.title);
}

test "the prompt needs its interpreter, and Rust's needs evcxr and cargo" {
    if (builtin.os.tag == .windows) return error.SkipZigTest;
    var scratch: Scratch = undefined;
    try scratch.init(.rust, &.{ .rustc, .cargo });
    defer scratch.directory.cleanup();
    const runner = &test_runner;
    runner.init(std.testing.io, .rust, scratch.places());
    runner.fake = &test_fake;
    runner.selected = runner.choiceIndex(.prompt);
    _ = runner.handleKey(namedKey(.enter));
    try std.testing.expect(!runner.prompt_open);
    try std.testing.expectEqualStrings("evcxr isn't installed.", runner.notice.?.title);
    try std.testing.expectEqualStrings("Get evcxr-aarch64-linux.tar.gz", runner.notice.?.lines[0].?);
    try std.testing.expectEqualStrings("cargo install --locked evcxr_repl", runner.notice.?.lines[2].?);
    // Installed meanwhile, as in Terminal: it is found when the app resumes.
    try scratch.directory.dir.writeFile(std.testing.io, .{ .sub_path = "bin/evcxr", .data = "", .flags = .{ .permissions = .executable_file } });
    var environment: kit.Environment = .init();
    runner.resumed(&environment);
    try std.testing.expectEqual(Choice.prompt, runner.choice(runner.selected));
    _ = runner.handleKey(namedKey(.enter));
    try std.testing.expect(runner.prompt_open);
    _ = runner.handleKey(namedKey(.esc));

    var ocaml_scratch: Scratch = undefined;
    try ocaml_scratch.init(.ocaml, &.{.python3});
    defer ocaml_scratch.directory.cleanup();
    runner.init(std.testing.io, .ocaml, ocaml_scratch.places());
    runner.fake = &test_fake;
    runner.selected = runner.choiceIndex(.prompt);
    _ = runner.handleKey(namedKey(.enter));
    try std.testing.expectEqualStrings("ocaml isn't installed.", runner.notice.?.title);
    try std.testing.expectEqualStrings("sudo apt install ocaml", runner.notice.?.lines[1].?);
}

test "evcxr without cargo says that cargo is missing" {
    if (builtin.os.tag == .windows) return error.SkipZigTest;
    var scratch: Scratch = undefined;
    try scratch.init(.rust, &.{.evcxr});
    defer scratch.directory.cleanup();
    const runner = &test_runner;
    runner.init(std.testing.io, .rust, scratch.places());
    runner.fake = &test_fake;
    runner.selected = runner.choiceIndex(.prompt);
    _ = runner.handleKey(namedKey(.enter));
    try std.testing.expect(!runner.prompt_open);
    try std.testing.expectEqualStrings("cargo isn't installed.", runner.notice.?.title);
}

test "New makes a file with a short program, opens it in Editor and selects it after" {
    if (builtin.os.tag == .windows) return error.SkipZigTest;
    const io = std.testing.io;
    for (std.enums.values(Language)) |chosen| {
        var scratch: Scratch = undefined;
        try scratch.init(chosen, &.{});
        defer scratch.directory.cleanup();
        // A home without the language's folder yet.
        var folder: [max_path]u8 = undefined;
        try std.Io.Dir.cwd().deleteTree(io, joinPath(&folder, &.{ scratch.home[0..scratch.home_len], chosen.info().name }));
        const runner = &test_runner;
        runner.init(io, chosen, scratch.places());
        runner.selected = runner.choiceIndex(.new);
        const action = runner.handleKey(namedKey(.enter));
        try std.testing.expect(std.mem.endsWith(u8, action.open.path, editor_name));
        var expected: [64]u8 = undefined;
        try std.testing.expect(std.mem.endsWith(u8, action.open.argument.?, try std.fmt.bufPrint(&expected, "/{s}/untitled-1{s}", .{ chosen.info().name, chosen.info().extension })));
        var content: [256]u8 = undefined;
        try std.testing.expectEqualStrings(chosen.info().template, try std.Io.Dir.cwd().readFile(io, action.open.argument.?, &content));
        var environment: kit.Environment = .init();
        runner.resumed(&environment);
        try std.testing.expectEqualStrings(std.fs.path.basename(action.open.argument.?), runner.selectedName().?);
        // The next one takes the next name.
        runner.selected = runner.choiceIndex(.new);
        const next = runner.handleKey(namedKey(.enter)).open.argument.?;
        try std.testing.expectEqualStrings(try std.fmt.bufPrint(&expected, "untitled-2{s}", .{chosen.info().extension}), std.fs.path.basename(next));
    }
}

test "without Terminal or Editor the notice says so" {
    if (builtin.os.tag == .windows) return error.SkipZigTest;
    var scratch: Scratch = undefined;
    try scratch.init(.python, &.{.python3});
    defer scratch.directory.cleanup();
    var places = scratch.places();
    places.programs = "/no/such/folder";
    const runner = &test_runner;
    runner.init(std.testing.io, .python, places);
    try std.testing.expectEqual(kit.Action.none, runner.handleKey(namedKey(.enter)));
    try std.testing.expectEqualStrings("Terminal isn't installed.", runner.notice.?.title);
    try std.testing.expectEqual(kit.Action.none, runner.handleKey(letterKey('e')));
    try std.testing.expectEqualStrings("Editor isn't installed.", runner.notice.?.title);
}

test "every language's screens render in both themes" {
    for ([_]kit.BuiltInTheme{ .default, .orange }) |name| {
        const theme = name.load();
        const context: kit.Context = .{ .theme = &theme, .status = .{} };
        for (std.enums.values(Language)) |chosen| for (std.enums.values(Example)) |example| {
            test_runner.showExample(chosen, example);
            test_runner.render(&test_canvas, context);
            for (0..4) |_| {
                _ = test_runner.handleKey(letterKey('x'));
                test_runner.render(&test_canvas, context);
            }
        };
    }
    test_runner.showExample(.python, .recent);
    try std.testing.expectEqualStrings("convert.py", test_runner.selectedName().?);
    test_runner.showExample(.python, .missing_tool);
    try std.testing.expectEqualStrings("python3 isn't installed.", test_runner.notice.?.title);
    for ([_]kit.BuiltInTheme{ .default, .orange }) |name| {
        const theme = name.load();
        const context: kit.Context = .{ .theme = &theme, .status = .{} };
        for (std.enums.values(Language)) |chosen| for (std.enums.values(PromptExample)) |example| {
            test_runner.showPromptExample(chosen, example);
            test_runner.render(&test_canvas, context);
        };
    }
    try std.testing.expect(test_runner.prompt_open);
}

fn expectRules(runner: *const Runner) !void {
    try std.testing.expect(runner.selected < runner.choiceCount());
    var lines: [max_lines]Line = undefined;
    const shape = runner.layout(&lines);
    try std.testing.expect(runner.scroll >= 0 and runner.scroll <= @max(0, shape.height - list_height));
    var found = false;
    for (lines[0..shape.count]) |line| if (runner.isChoiceLine(line)) {
        found = true;
        try std.testing.expect(line.y >= runner.scroll and line.y + item_height <= runner.scroll + list_height);
    };
    try std.testing.expect(found);
    // Newest first.
    for (1..runner.list.count) |index| try std.testing.expect(runner.list.entries[index - 1].changed >= runner.list.entries[index].changed);
}

test "thousands of random keys keep every rule, in each language" {
    if (builtin.os.tag == .windows) return error.SkipZigTest;
    const keys = [_]kit.KeyEvent{
        letterKey('f'), letterKey('x'), letterKey('x'),                                                letterKey('e'),                                  letterKey('E'),
        letterKey('q'), namedKey(.up),  namedKey(.down),                                               namedKey(.enter),                                namedKey(.left),
        namedKey(.tab), namedKey(.esc), .{ .key = .{ .character = 'e' }, .down = true, .ctrl = true }, .{ .key = .{ .named = .enter }, .down = false },
    };
    const theme = kit.BuiltInTheme.default.load();
    const context: kit.Context = .{ .theme = &theme, .status = .{} };
    for (std.enums.values(Language), 0..) |chosen, seed| {
        var scratch: Scratch = undefined;
        try scratch.init(chosen, &.{ .python3, .ocaml, .rustc, .cargo, .evcxr });
        defer scratch.directory.cleanup();
        const runner = &test_runner;
        runner.init(std.testing.io, chosen, scratch.places());
        runner.fake = &test_fake;
        var prng: std.Random.DefaultPrng = .init(0x9e7 + seed);
        const random = prng.random();
        var opens: usize = 0;
        var quits: usize = 0;
        for (0..3000) |step| {
            // Not a switch: the kit may add actions that this app never asks for.
            const action = runner.handleKey(keys[random.uintLessThan(usize, keys.len)]);
            runner.tick(10);
            if (action == .quit) quits += 1;
            if (action == .open) {
                opens += 1;
                try std.testing.expect(action.open.argument.?.len > 0);
                // As if the program has quit.
                var environment: kit.Environment = .init();
                runner.resumed(&environment);
            }
            try expectRules(runner);
            runner.render(&test_canvas, context);
            if (step % 50 == 0 and !runner.prompt_open) {
                escape_runner = runner.*;
                try std.testing.expectEqual(kit.Action.quit, escape_runner.handleKey(namedKey(.esc)));
            }
        }
        try std.testing.expect(opens > 0 and quits > 0);
    }
}
