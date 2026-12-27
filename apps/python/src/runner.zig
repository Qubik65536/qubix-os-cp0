//! The app's screen: a language's recent files, its interactive prompt if it has one, and a
//! new file. Enter runs a file on the output screen or opens the prompt's own screen, T runs
//! a file in Terminal, and E opens a file in Editor.

const std = @import("std");
const builtin = @import("builtin");
const kit = @import("kit");
const language = @import("language.zig");
const outputs = @import("output.zig");
const ptys = @import("pty.zig");
const repls = @import("repl.zig");
const scripts = @import("scripts.zig");
const sessions = @import("session.zig");
const shell = @import("shell.zig");
const tools = @import("tools.zig");

pub const Language = language.Language;

const max_path = 1024;
const max_lines = scripts.max_entries + 6;
const header_height = kit.ui.compact_height;
const item_height = kit.ui.row_height;
/// The room between the bars, inside the screen's padding.
const list_height = kit.widgets.content.h - kit.ui.screen_padding.top - kit.ui.screen_padding.bottom;
/// How many cells a row's name and value share: the row less its padding and the gap
/// between them.
const row_room: usize = @divTrunc(kit.width - 2 * kit.ui.Space.small.pixels() - 3 * kit.ui.Space.medium.pixels(), kit.mono.advance);
const exe = if (builtin.os.tag == .windows) ".exe" else "";
const terminal_name = "qubix-terminal" ++ exe;
const editor_name = "qubix-editor" ++ exe;

/// The example of the system's tour that this app reports done; see kit/example.zig.
const example_name = "python-output";

/// Screens for the documentation.
pub const Example = enum { recent, missing_tool, empty };
/// Screens of the interactive prompt for the documentation: see showPromptExample.
pub const PromptExample = repls.Example;
/// Screens of the output for the documentation: see showOutputExample.
pub const OutputExample = outputs.Example;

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

/// A line of the list.
const Line = struct {
    kind: enum { header, script, empty, prompt, new },
    /// The script's index, for a script line.
    index: usize = 0,

    fn height(self: Line) i32 {
        return if (self.kind == .header) header_height else item_height;
    }
};

/// A sheet over the list, until the next key: what went wrong and how to fix it.
pub const Notice = struct {
    title: []const u8,
    message: []const u8,
    /// A command that fixes it, shown on its own line.
    command: ?[]const u8 = null,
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
    /// The language's folder, absolute when the home folder exists.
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
    /// The output of a file run, in front of the list while it is open.
    output: outputs.Output = .{},
    output_open: bool = false,
    /// The file that ran, for E and F5 on its output, and the tool that runs it.
    ran: [scripts.max_name]u8 = undefined,
    ran_len: usize = 0,
    ran_tool: language.Tool = .python3,
    /// Takes the place of the interpreter, or of the program run from a file, in the tests.
    fake: ?*sessions.Fake = null,
    list: scripts.Scripts = .{},
    /// The selected choice, counted over scripts, the prompt and New.
    selected: usize = 0,
    /// The first line in view.
    top: usize = 0,
    notice: ?Notice = null,
    /// The keys that are down: a held key that opened a screen does nothing more there.
    held: kit.HeldKeys = .{},
    notice_buffer: [48]u8 = undefined,
    /// The file that New made, to select when Editor quits.
    created: [scripts.max_name]u8 = undefined,
    created_len: usize = 0,
    /// The command line of the last run, which Terminal gets too, and the path for Editor:
    /// what the runtime opens after handleKey returns.
    command: shell.Line = .{},
    argument: [max_path]u8 = undefined,
    /// The result of the tour's example was seen, for the tests.
    example_reached: bool = false,

    fn about(self: *const Runner) language.Info {
        return self.language.info();
    }

    fn folderPath(self: *const Runner) []const u8 {
        return self.folder[0..self.folder_len];
    }

    fn hasPrompt(self: *const Runner) bool {
        return self.about().prompt != null;
    }

    pub fn choiceCount(self: *const Runner) usize {
        return self.list.count + @intFromBool(self.hasPrompt()) + 1;
    }

    pub fn choice(self: *const Runner, index: usize) Choice {
        if (index < self.list.count) return .{ .script = index };
        if (index == self.list.count and self.hasPrompt()) return .prompt;
        return .new;
    }

    fn choiceIndex(self: *const Runner, wanted: Choice) usize {
        return switch (wanted) {
            .script => |index| index,
            .prompt => self.list.count,
            .new => self.choiceCount() - 1,
        };
    }

    /// The lines of the list. Returns how many there are.
    fn layout(self: *const Runner, lines: *[max_lines]Line) usize {
        var count: usize = 0;
        const add = struct {
            fn line(all: *[max_lines]Line, length: *usize, kind: @FieldType(Line, "kind"), index: usize) void {
                all[length.*] = .{ .kind = kind, .index = index };
                length.* += 1;
            }
        }.line;
        add(lines, &count, .header, 0);
        if (self.list.count == 0) add(lines, &count, .empty, 0);
        for (0..self.list.count) |index| add(lines, &count, .script, index);
        add(lines, &count, .header, 1);
        if (self.hasPrompt()) add(lines, &count, .prompt, 0);
        add(lines, &count, .new, 0);
        return count;
    }

    /// How many lines from `first` on fit between the bars.
    fn fittingFrom(lines: []const Line, first: usize) usize {
        var used: i32 = 0;
        var count: usize = 0;
        for (lines[first..]) |line| {
            used += line.height();
            if (used > list_height) break;
            count += 1;
        }
        return count;
    }

    fn isChoiceLine(self: *const Runner, line: Line) bool {
        return switch (self.choice(self.selected)) {
            .script => |index| line.kind == .script and line.index == index,
            .prompt => line.kind == .prompt,
            .new => line.kind == .new,
        };
    }

    /// Scrolls so that the selected row shows, with its heading when it is the first below it.
    /// It scrolls by whole lines, so that no row is cut.
    fn showSelected(self: *Runner) void {
        var buffer: [max_lines]Line = undefined;
        const lines = buffer[0..self.layout(&buffer)];
        for (lines, 0..) |line, position| {
            if (!self.isChoiceLine(line)) continue;
            const first = if (position > 0 and lines[position - 1].kind == .header) position - 1 else position;
            if (first < self.top) self.top = first;
            while (self.top + fittingFrom(lines, self.top) <= position) self.top += 1;
        }
        // No empty room at the end while there are lines above.
        while (self.top > 0 and self.top - 1 + fittingFrom(lines, self.top - 1) >= lines.len) self.top -= 1;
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
        // Editor gets a full path; it doesn't start in the home folder. Only the home folder is
        // resolved: the language's own may be a link to another disk, and commands run from home.
        var buffer: [max_path]u8 = undefined;
        const home = if (std.Io.Dir.cwd().realPathFile(io, places.home, &buffer)) |length| buffer[0..length] else |_| places.home;
        self.folder_len = joinPath(&self.folder, &.{ home, chosen.info().folder }).len;
        if (places.programs) |programs| {
            self.terminal_len = joinPath(&self.terminal, &.{ programs, terminal_name }).len;
            self.editor_len = joinPath(&self.editor, &.{ programs, editor_name }).len;
        }
        self.read();
        // The first row, whatever was there before.
        self.selected = 0;
        self.top = 0;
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
        const help = tool.install();
        self.notice = .{ .title = title, .message = help.message, .command = help.command };
    }

    /// Whether the tool and Terminal are there. If not, a notice says which is missing.
    fn canRun(self: *Runner, tool: language.Tool) bool {
        if (!self.tools.contains(tool)) {
            self.missingTool(tool);
            return false;
        }
        if (!self.isInstalled(self.terminal[0..self.terminal_len])) {
            self.notice = .{ .title = "Terminal isn't installed.", .message = "T needs it. It comes with Qubix OS." };
            return false;
        }
        return true;
    }

    fn openTerminal(self: *Runner, tool: language.Tool) kit.Action {
        if (!self.canRun(tool)) return .none;
        const line = self.command.text() orelse {
            self.notice = .{ .title = "The command is too long.", .message = "Give the file a shorter name." };
            return .none;
        };
        return .{ .open = .{ .path = self.terminal[0..self.terminal_len], .argument = line } };
    }

    /// The home folder, where a file runs, as in Terminal.
    fn homePath(self: *const Runner) []const u8 {
        return std.fs.path.dirname(self.folderPath()) orelse ".";
    }

    /// Builds the command line that runs the script, and remembers the script. Returns false,
    /// with a notice, where it can't run.
    fn prepareRun(self: *Runner, index: usize) bool {
        const entry = &self.list.entries[index];
        const tool = language.runTool(self.language, entry.kind);
        if (!self.tools.contains(tool)) {
            self.missingTool(tool);
            return false;
        }
        if (entry.kind == .file) if (language.cacheFolder(self.language)) |folder| {
            // rustc needs the folder for its program to exist.
            var buffer: [max_path]u8 = undefined;
            std.Io.Dir.cwd().createDirPath(self.io, joinPath(&buffer, &.{ self.homePath(), folder })) catch {
                self.notice = .{ .title = "The cache folder can't be made.", .message = "Programs are built in .cache/qubix in the home folder." };
                return false;
            };
        };
        self.command = .{};
        language.runLine(self.language, entry.slice(), entry.kind, &self.command);
        if (self.command.text() == null) {
            self.notice = .{ .title = "The command is too long.", .message = "Give the file a shorter name." };
            return false;
        }
        @memcpy(self.ran[0..entry.name_len], entry.slice());
        self.ran_len = entry.name_len;
        self.ran_tool = tool;
        return true;
    }

    /// Starts the last command on the output screen: its first run, or F5 again.
    fn startOutput(self: *Runner) void {
        const line = self.command.text() orelse return;
        _ = self.held.handOver();
        if (self.fake) |fake| {
            self.output.openFake(self.language, line, fake);
        } else {
            const environment = self.environment orelse {
                self.notice = .{ .title = "The run has no environment.", .message = "Start the app again." };
                return;
            };
            self.output.open(self.language, line, environment, self.homePath());
        }
        self.output_open = true;
    }

    /// Runs the script on the output screen.
    pub fn run(self: *Runner, index: usize) void {
        if (self.prepareRun(index)) self.startOutput();
    }

    /// Runs the script in Terminal, for a program that draws a full screen.
    pub fn runInTerminal(self: *Runner, index: usize) kit.Action {
        if (!self.prepareRun(index)) return .none;
        return self.openTerminal(self.ran_tool);
    }

    /// The output screen has closed: what ran may have changed files.
    fn closeOutput(self: *Runner) void {
        _ = self.held.handOver();
        self.output.close();
        self.output_open = false;
        self.read();
    }

    /// The keys of the output screen, and what its outcome opens.
    fn handleOutputKey(self: *Runner, event: kit.KeyEvent) kit.Action {
        switch (self.output.handleKey(event)) {
            .stay => {},
            .leave => self.closeOutput(),
            .again => self.startOutput(),
            .edit => {
                self.closeOutput();
                const index = self.list.find(self.ran[0..self.ran_len]) orelse return .none;
                return self.edit(index);
            },
            .terminal => {
                self.closeOutput();
                return self.openTerminal(self.ran_tool);
            },
        }
        return .none;
    }

    /// Where the interpreter starts: the language's folder, so that its files can be
    /// imported, or else the home folder.
    fn promptFolder(self: *const Runner) []const u8 {
        std.Io.Dir.cwd().access(self.io, self.folderPath(), .{}) catch return std.fs.path.dirname(self.folderPath()) orelse ".";
        return self.folderPath();
    }

    /// Opens the interactive prompt on its own screen, if the interpreter is installed.
    fn openPrompt(self: *Runner) void {
        const tool = (self.about().prompt orelse return).tool;
        if (!self.tools.contains(tool)) return self.missingTool(tool);
        self.prompt_open = true;
        _ = self.held.handOver();
        if (self.fake) |fake| return self.repl.openFake(self.language, fake);
        const environment = self.environment orelse {
            self.prompt_open = false;
            self.notice = .{ .title = "The prompt has no environment.", .message = "Start the app again." };
            return;
        };
        self.repl.open(self.language, environment, self.promptFolder());
    }

    fn openEditor(self: *Runner, path: []const u8) kit.Action {
        if (path.len == 0) {
            self.notice = .{ .title = "The path is too long.", .message = "Give the file a shorter name." };
            return .none;
        }
        return .{ .open = .{ .path = self.editor[0..self.editor_len], .argument = path } };
    }

    /// Opens the script in Editor; for a cargo project, its main file.
    fn edit(self: *Runner, index: usize) kit.Action {
        if (!self.isInstalled(self.editor[0..self.editor_len])) {
            self.notice = .{ .title = "Editor isn't installed.", .message = "Files open in Editor, which comes with Qubix OS." };
            return .none;
        }
        const entry = &self.list.entries[index];
        const path = if (entry.kind == .project)
            joinPath(&self.argument, &.{ self.folderPath(), entry.slice(), "src/main.rs" })
        else
            joinPath(&self.argument, &.{ self.folderPath(), entry.slice() });
        return self.openEditor(path);
    }

    /// Opens Editor on a free name in the language's folder. Nothing is written: the file
    /// exists, and is listed, once Editor saves it.
    fn newFile(self: *Runner) kit.Action {
        if (!self.isInstalled(self.editor[0..self.editor_len])) {
            self.notice = .{ .title = "Editor isn't installed.", .message = "Files open in Editor, which comes with Qubix OS." };
            return .none;
        }
        const cwd = std.Io.Dir.cwd();
        // Editor can't save into a folder that doesn't exist.
        cwd.createDirPath(self.io, self.folderPath()) catch {
            self.notice = .{ .title = "The folder can't be made.", .message = "Check that the home folder can be written to." };
            return .none;
        };
        var name_buffer: [64]u8 = undefined;
        const name = scripts.newName(self.io, self.folderPath(), self.language, &name_buffer) orelse {
            self.notice = .{ .title = "No name is free for a new file.", .message = "Rename or delete some untitled files." };
            return .none;
        };
        const path = joinPath(&self.argument, &.{ self.folderPath(), name });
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

    pub fn handleKey(self: *Runner, key: kit.KeyEvent) kit.Action {
        const event = self.held.filter(key) orelse return .none;
        if (self.output_open) return self.handleOutputKey(event);
        if (self.prompt_open) {
            if (self.repl.handleKey(event) == .leave) {
                self.prompt_open = false;
                _ = self.held.handOver();
                // Something run at the prompt may have made or changed a file.
                self.read();
            }
            return .none;
        }
        if (!event.down) return .none;
        if (self.notice != null) {
            self.notice = null;
            // Esc closes the sheet, not the app behind it.
            if (event.is(.esc)) return .none;
        }
        if (event.ctrl or event.alt) return .none;
        // Moving repeats while a key is held; the rest takes a fresh press.
        const moves = event.is(.up) or event.is(.down) or (event.key == .character and (event.key.character == 'f' or event.key.character == 'x'));
        if (event.repeat and !moves) return .none;
        switch (event.key) {
            .character => |character| switch (character) {
                'f' => self.move(false),
                'x' => self.move(true),
                'e', 'E' => switch (self.choice(self.selected)) {
                    .script => |index| return self.edit(index),
                    else => {},
                },
                't', 'T' => switch (self.choice(self.selected)) {
                    .script => |index| return self.runInTerminal(index),
                    else => {},
                },
                else => {},
            },
            .named => |named| switch (named) {
                .up => self.move(false),
                .down => self.move(true),
                .enter => return switch (self.choice(self.selected)) {
                    .script => |index| {
                        self.run(index);
                        return .none;
                    },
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
        self.tools = .initMany(&.{ .python3, .ocaml, .rustc, .cargo, .go, .yaegi });
        const names: []const []const u8 = switch (example) {
            .empty => &.{},
            else => switch (chosen) {
                .python => &.{"convert.py"},
                .ocaml => &.{ "convert.ml", "hello.ml" },
                .rust => &.{ "counter", "hello.rs" },
                .go => &.{ "convert.go", "hello.go" },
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
        if (self.output_open) return self.output.tickInterval();
        return if (self.prompt_open) self.repl.tickInterval() else null;
    }

    /// A script ran to its end on the output screen. Only when the system's tour opened
    /// the app for this example.
    fn reachExample(self: *Runner) void {
        if (!std.mem.eql(u8, kit.example.name() orelse return, example_name)) return;
        self.example_reached = true;
        kit.example.done();
    }

    pub fn tick(self: *Runner, elapsed_ms: u32) void {
        if (self.output_open) {
            const was_running = self.output.isRunning();
            self.output.tick(elapsed_ms);
            if (was_running and self.language == .python and self.output.ranToEnd()) self.reachExample();
        }
        if (self.prompt_open) self.repl.tick(elapsed_ms);
    }

    /// The app ends, however that came: so does what it started.
    pub fn close(self: *Runner) void {
        self.output.close();
        self.repl.close();
    }

    /// Puts the app on the output screen of the sample file for a documentation snapshot,
    /// without a program: a run that worked, or one that failed.
    pub fn showOutputExample(self: *Runner, chosen: Language, example: OutputExample) void {
        self.showExample(chosen, .recent);
        self.output_open = true;
        self.output.showExample(chosen, example);
    }

    /// Puts the app on the interactive prompt's screen for a documentation snapshot, without
    /// an interpreter: the sketch's conversion with the next entry being typed, a block being
    /// typed, an error, or an entry that is still running. The language must have a prompt.
    pub fn showPromptExample(self: *Runner, chosen: Language, example: PromptExample) void {
        self.showExample(chosen, .recent);
        self.prompt_open = true;
        self.repl.showExample(chosen, example);
    }

    /// A row's name, cut to the room that its value leaves.
    fn rowItem(ui: *kit.Ui, name: []const u8, value: []const u8) kit.ui.ListItem {
        const room = row_room -| value.len -| 1;
        const shown = if (name.len <= room) name else ui.print("{s}~", .{kit.utf8.cut(name, room -| 1)});
        return .{ .label = shown, .value = value };
    }

    fn lineElement(self: *const Runner, ui: *kit.Ui, line: Line) *kit.ui.Element {
        const info = self.about();
        const selected = self.isChoiceLine(line);
        return switch (line.kind) {
            .header => ui.row().height(header_height).alignment(.center).paddingLeft(.small)
                .child(ui.text(if (line.index == 0) info.recent else "Start").color(.highlight)),
            .empty => ui.row().height(item_height).alignment(.center).paddingLeft(.medium)
                .child(ui.text("There is nothing here yet.").color(.text)),
            .script => blk: {
                const entry = &self.list.entries[line.index];
                const name = if (entry.kind == .project) ui.print("{s}/", .{entry.slice()}) else entry.slice();
                break :blk ui.listRow(rowItem(ui, name, "Run"), selected);
            },
            .prompt => ui.listRow(rowItem(ui, "Interactive Prompt", info.prompt.?.mark), selected),
            .new => ui.listRow(rowItem(ui, info.new, "New"), selected),
        };
    }

    /// The notice: a sheet over the list, with the fix on its own line.
    fn noticeElement(ui: *kit.Ui, notice: Notice) *kit.ui.Element {
        const alert = ui.alert(notice.title, notice.message, .{ .failed = true });
        if (notice.command) |command| _ = alert.child(ui.text(command).font(.mono).color(.name));
        return alert;
    }

    pub fn view(self: *const Runner, ui: *kit.Ui) void {
        if (self.output_open) return self.output.view(ui);
        if (self.prompt_open) return self.repl.view(ui);
        ui.title(self.about().name);
        // On a file, T runs it in Terminal instead of on the output screen.
        ui.hints(if (self.choice(self.selected) == .script) &.{
            .{ .key = "F/X", .action = "Move" },
            .{ .key = "Ent", .action = "Run" },
            .{ .key = "E", .action = "Edit" },
            .{ .key = "T", .action = "Term" },
        } else &.{
            .{ .key = "F/X", .action = "Move" },
            .{ .key = "Ent", .action = "Open" },
            .{ .key = "Esc", .action = "Back" },
        });
        var buffer: [max_lines]Line = undefined;
        const lines = buffer[0..self.layout(&buffer)];
        const shown = fittingFrom(lines, self.top);
        // The rows touch, as in the kit's lists; the headings stand between them.
        const column = ui.column().grow();
        for (lines[self.top..][0..shown]) |line| _ = column.child(self.lineElement(ui, line));
        if (shown < lines.len) _ = column.child(ui.scrollBar(self.top, shown, lines.len).at(.top_right, .px(-3), .none).fillHeight());
        ui.add(column);
        if (self.notice) |notice| ui.sheet(column, noticeElement(ui, notice));
    }

    /// The whole frame, for the tests and the snapshots, which draw outside the runtime.
    pub fn render(self: *const Runner, canvas: *kit.Canvas, context: kit.Context) void {
        kit.ui.draw(self, canvas, context);
    }

    /// The app has left the front, or come back: a word half spelled is dropped.
    pub fn focused(self: *Runner, on: bool) void {
        if (!on) self.held.forget();
        // Another app may have saved a file here, or Terminal installed a tool, in the meantime.
        if (on and !self.prompt_open and !self.output_open and self.folder_len > 0) self.read();
        if (self.prompt_open) self.repl.focused(on);
        if (self.output_open) self.output.focused(on);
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

/// As if the system opened the app for this example of its tour, or for none with "".
fn setExample(name: []const u8) !void {
    var environment: std.process.Environ.Map = .init(std.testing.allocator);
    defer environment.deinit();
    try environment.put("QUBIX_EXAMPLE", name);
    kit.example.load(null, &environment);
}

/// The help on Fn+H has this key beside the hints, and no key twice.
fn expectHelp(subject: anytype, key: []const u8) !void {
    const theme = kit.BuiltInTheme.default.load();
    var ui: kit.Ui = .begin(&test_canvas, .{ .theme = &theme, .status = .{} });
    kit.ui.build(&ui, subject);
    var keys: [32][]const u8 = undefined;
    var count: usize = 0;
    var found = false;
    for ([_][]const kit.widgets.Hint{ ui.hint_buffer[0..ui.hint_count], ui.help_buffer[0..ui.help_count] }, 0..) |list, part| for (list) |hint| {
        for (keys[0..count]) |other| try std.testing.expect(!std.mem.eql(u8, other, hint.key));
        keys[count] = hint.key;
        count += 1;
        if (part == 1 and std.mem.eql(u8, hint.key, key)) found = true;
    };
    try std.testing.expect(found);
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
            .go => &.{ "golang/hello.go", "golang/convert.go" },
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

test "T runs a script in Terminal, and the prompt opens the language's prompt" {
    if (builtin.os.tag == .windows) return error.SkipZigTest;
    var scratch: Scratch = undefined;
    try scratch.init(.python, &.{.python3});
    defer scratch.directory.cleanup();
    const runner = &test_runner;
    runner.init(std.testing.io, .python, scratch.places());
    try std.testing.expectEqualStrings("convert.py", runner.list.entries[0].slice());
    const run_action = runner.handleKey(letterKey('t'));
    try std.testing.expect(!runner.output_open);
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

/// A python3 for the shell to find: it says what it runs, asks a question and ends with
/// status 3, also when its input has ended.
const asking_program =
    \\#!/bin/sh
    \\echo "running $1"
    \\printf 'Name? '
    \\read name
    \\echo "Hello $name"
    \\exit 3
    \\
;

/// Ticks the output screen until the program asks its question, or has ended.
fn waitForOutput(runner: *Runner, until: enum { question, end }) !void {
    var waited_ms: u32 = 0;
    while (waited_ms < 10_000) : (waited_ms += 10) {
        runner.tick(10);
        const done = switch (until) {
            .question => std.mem.eql(u8, "Name? ", runner.output.session.reader.partialText()),
            .end => !runner.output.isRunning(),
        };
        if (done) return;
        try std.Io.sleep(std.testing.io, .fromMilliseconds(10), .awake);
    }
    return error.Timeout;
}

fn typeLine(runner: *Runner, text: []const u8) void {
    for (text) |character| _ = runner.handleKey(letterKey(character));
    _ = runner.handleKey(namedKey(.enter));
}

test "a run shows its output and status on its own screen, then F5, E and T" {
    if (!ptys.supported) return error.SkipZigTest;
    const io = std.testing.io;
    var scratch: Scratch = undefined;
    try scratch.init(.python, &.{});
    defer scratch.directory.cleanup();
    try scratch.directory.dir.writeFile(io, .{ .sub_path = "bin/python3", .data = asking_program, .flags = .{ .permissions = .executable_file } });
    var arena_state: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena_state.deinit();
    var environment: std.process.Environ.Map = .init(arena_state.allocator());
    var path_buffer: [max_path + 32]u8 = undefined;
    const path = try std.fmt.bufPrint(&path_buffer, "{s}:/usr/bin:/bin", .{scratch.bin[0..scratch.bin_len]});
    try environment.put("PATH", path);
    var places = scratch.places();
    places.path = path;
    places.environment = &environment;
    const runner = &test_runner;
    runner.init(io, .python, places);

    // Enter runs convert.py there, from the home folder; a line answers its question.
    try std.testing.expectEqual(kit.Action.none, runner.handleKey(namedKey(.enter)));
    try std.testing.expect(runner.output_open);
    // macOS drops what is typed before the program reads, so the test waits for it to ask.
    try waitForOutput(runner, .question);
    typeLine(runner, "Ada");
    try waitForOutput(runner, .end);
    const lines = &runner.output.lines;
    const expected = [_][]const u8{ "$ python3 python/convert.py", "running python/convert.py", "Name? Ada", "Hello Ada" };
    try std.testing.expectEqual(expected.len, lines.count);
    for (expected, 0..) |text, index| try std.testing.expectEqualStrings(text, lines.get(index).slice());
    try std.testing.expectEqual(ptys.Exit{ .code = 3 }, runner.output.session.exit.?);
    try std.testing.expectEqual(null, runner.tickInterval());

    // F5 runs it again; Ctrl+D ends its input this time.
    try std.testing.expectEqual(kit.Action.none, runner.handleKey(namedKey(.f5)));
    try std.testing.expect(runner.output.isRunning());
    try waitForOutput(runner, .question);
    _ = runner.handleKey(.{ .key = .{ .character = 'd' }, .down = true, .ctrl = true });
    try waitForOutput(runner, .end);
    // Nothing was typed, so the answer follows the question on its line, as on a terminal.
    try std.testing.expectEqualStrings("Name? Hello", std.mem.trimEnd(u8, lines.get(lines.count - 1).slice(), " "));

    // E opens the file in Editor, and the list is back behind it.
    const edit_action = runner.handleKey(letterKey('e'));
    try std.testing.expect(!runner.output_open);
    try std.testing.expect(std.mem.endsWith(u8, edit_action.open.path, editor_name));
    try std.testing.expect(std.mem.endsWith(u8, edit_action.open.argument.?, "/python/convert.py"));

    // T runs the same command in Terminal instead.
    _ = runner.handleKey(namedKey(.enter));
    try waitForOutput(runner, .question);
    typeLine(runner, "Bo");
    try waitForOutput(runner, .end);
    const terminal_action = runner.handleKey(letterKey('t'));
    try std.testing.expect(!runner.output_open);
    try std.testing.expect(std.mem.endsWith(u8, terminal_action.open.path, terminal_name));
    try std.testing.expectEqualStrings("python3 python/convert.py", terminal_action.open.argument.?);

    // Esc while it runs stops it and keeps its output, and the next one comes back to the list.
    _ = runner.handleKey(namedKey(.enter));
    try waitForOutput(runner, .question);
    try std.testing.expectEqual(kit.Action.none, runner.handleKey(namedKey(.esc)));
    try waitForOutput(runner, .end);
    try std.testing.expect(runner.output_open);
    try std.testing.expectEqual(kit.Action.none, runner.handleKey(namedKey(.esc)));
    try std.testing.expect(!runner.output_open);
    try std.testing.expect(!runner.output.session.isRunning());
    try std.testing.expectEqualStrings("convert.py", runner.selectedName().?);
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
    try std.testing.expectEqualStrings("cd rust/counter && cargo run", runner.handleKey(letterKey('t')).open.argument.?);
    _ = runner.handleKey(letterKey('x'));
    try std.testing.expect(std.mem.endsWith(u8, runner.handleKey(letterKey('E')).open.argument.?, "/rust/hello.rs"));
    try std.testing.expectEqualStrings("rustc rust/hello.rs -o .cache/qubix/rust/hello && .cache/qubix/rust/hello", runner.handleKey(letterKey('T')).open.argument.?);
    var cache: [max_path]u8 = undefined;
    try std.Io.Dir.cwd().access(std.testing.io, joinPath(&cache, &.{ scratch.home[0..scratch.home_len], language.rust_cache }), .{});
}

test "a folder that links to another disk still runs its files from home" {
    if (builtin.os.tag == .windows) return error.SkipZigTest;
    const io = std.testing.io;
    var scratch: Scratch = undefined;
    try scratch.init(.python, &.{.python3});
    defer scratch.directory.cleanup();
    try scratch.directory.dir.rename("home/python", scratch.directory.dir, "disk", io);
    try scratch.directory.dir.symLink(io, "../disk", "home/python", .{ .is_directory = true });
    const runner = &test_runner;
    runner.init(io, .python, scratch.places());
    try std.testing.expectEqualStrings("convert.py", runner.list.entries[0].slice());
    try std.testing.expectEqualStrings(scratch.home[0..scratch.home_len], runner.homePath());
}

fn heldKey(key: kit.NamedKey) kit.KeyEvent {
    return .{ .key = .{ .named = key }, .down = true, .repeat = true };
}

test "a held Enter or F5 starts one run, and answers nothing in it" {
    if (builtin.os.tag == .windows) return error.SkipZigTest;
    var scratch: Scratch = undefined;
    try scratch.init(.python, &.{.python3});
    defer scratch.directory.cleanup();
    const runner = &test_runner;
    runner.init(std.testing.io, .python, scratch.places());
    runner.fake = &test_fake;
    _ = runner.handleKey(namedKey(.enter));
    runner.tick(10);
    for (0..5) |_| _ = runner.handleKey(heldKey(.enter));
    runner.tick(10);
    try std.testing.expect(runner.output.isRunning());
    // Answered, it ends; F5 runs it again, and goes on being held.
    typeLine(runner, "Ada");
    runner.tick(10);
    try std.testing.expect(!runner.output.isRunning());
    _ = runner.handleKey(namedKey(.f5));
    typeLine(runner, "Bo");
    runner.tick(10);
    try std.testing.expect(!runner.output.isRunning());
    _ = runner.handleKey(heldKey(.f5));
    try std.testing.expect(!runner.output.isRunning());
    // The Esc that stops a run doesn't quit the app when it is held.
    _ = runner.handleKey(namedKey(.esc));
    _ = runner.handleKey(namedKey(.enter));
    _ = runner.handleKey(namedKey(.esc));
    try std.testing.expectEqual(kit.Action.none, runner.handleKey(heldKey(.esc)));
}

test "the tour's example is done when a Python script ran to its end here, and only then" {
    if (builtin.os.tag == .windows) return error.SkipZigTest;
    defer setExample("") catch {};
    const Case = struct { example: []const u8, chosen: Language = .python, is_stopped: bool = false, done: bool = false };
    for ([_]Case{
        .{ .example = example_name, .done = true },
        .{ .example = example_name, .is_stopped = true },
        .{ .example = example_name, .chosen = .ocaml },
        .{ .example = "nfc-share" },
        .{ .example = "" },
    }) |case| {
        try setExample(case.example);
        var scratch: Scratch = undefined;
        try scratch.init(case.chosen, &.{case.chosen.info().file_tool});
        defer scratch.directory.cleanup();
        const runner = &test_runner;
        runner.init(std.testing.io, case.chosen, scratch.places());
        runner.fake = &test_fake;
        _ = runner.handleKey(namedKey(.enter));
        runner.tick(10);
        try std.testing.expect(runner.output.isRunning() and !runner.example_reached);
        if (case.is_stopped) {
            _ = runner.handleKey(.{ .key = .{ .character = 'c' }, .down = true, .ctrl = true });
        } else typeLine(runner, "Ada");
        runner.tick(10);
        try std.testing.expect(!runner.output.isRunning());
        try std.testing.expectEqual(case.done, runner.example_reached);
    }
}

test "the help on Fn+H has the keys that the hints leave out" {
    const runner = &test_runner;
    runner.init(std.testing.io, .python, .{ .home = "." });
    runner.showPromptExample(.python, .sketch);
    try expectHelp(runner, "Ctrl+Spc");
    try expectHelp(runner, "^L");
    runner.showOutputExample(.python, .done);
    for (0..20) |_| runner.output.lines.add(.output, "a line");
    try expectHelp(runner, "Fn+L/M");
    runner.output.openFake(.python, "python3 python/ask.py", &test_fake);
    runner.output.tick(10);
    try expectHelp(runner, "^U");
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
    try std.testing.expectEqualStrings("sudo apt install ocaml", runner.notice.?.command.?);
    // Esc closes the notice, and the app stays.
    try std.testing.expectEqual(kit.Action.none, runner.handleKey(namedKey(.esc)));
    try std.testing.expectEqual(null, runner.notice);
    _ = runner.handleKey(namedKey(.enter));
    _ = runner.handleKey(letterKey('x'));
    try std.testing.expectEqual(null, runner.notice);
    _ = runner.handleKey(letterKey('x'));
    try std.testing.expectEqual(Choice.prompt, runner.choice(runner.selected));
    try std.testing.expectEqual(kit.Action.none, runner.handleKey(namedKey(.enter)));
    try std.testing.expectEqualStrings("ocaml isn't installed.", runner.notice.?.title);
}

test "the prompt needs its interpreter, and Rust's list has no prompt" {
    if (builtin.os.tag == .windows) return error.SkipZigTest;
    var scratch: Scratch = undefined;
    try scratch.init(.ocaml, &.{.python3});
    defer scratch.directory.cleanup();
    const runner = &test_runner;
    runner.init(std.testing.io, .ocaml, scratch.places());
    runner.fake = &test_fake;
    runner.selected = runner.choiceIndex(.prompt);
    _ = runner.handleKey(namedKey(.enter));
    try std.testing.expect(!runner.prompt_open);
    try std.testing.expectEqualStrings("ocaml isn't installed.", runner.notice.?.title);
    try std.testing.expectEqualStrings("sudo apt install ocaml", runner.notice.?.command.?);
    // Installed meanwhile, as in Terminal: it is found when the app resumes.
    try scratch.directory.dir.writeFile(std.testing.io, .{ .sub_path = "bin/ocaml", .data = "", .flags = .{ .permissions = .executable_file } });
    var environment: kit.Environment = .init();
    runner.resumed(&environment);
    try std.testing.expectEqual(Choice.prompt, runner.choice(runner.selected));
    _ = runner.handleKey(namedKey(.enter));
    try std.testing.expect(runner.prompt_open);
    _ = runner.handleKey(namedKey(.esc));

    // Rust's files, then New.
    var rust_scratch: Scratch = undefined;
    try rust_scratch.init(.rust, &.{ .rustc, .cargo });
    defer rust_scratch.directory.cleanup();
    runner.init(std.testing.io, .rust, rust_scratch.places());
    try std.testing.expectEqual(3, runner.choiceCount());
    try std.testing.expectEqual(Choice.new, runner.choice(2));
    for (0..3) |_| _ = runner.handleKey(letterKey('x'));
    try std.testing.expectEqual(Choice.new, runner.choice(runner.selected));
    var lines: [max_lines]Line = undefined;
    for (lines[0..runner.layout(&lines)]) |line| try std.testing.expect(line.kind != .prompt);
}

test "a file that another app saved is listed when the app comes back to the front" {
    if (builtin.os.tag == .windows) return error.SkipZigTest;
    var scratch: Scratch = undefined;
    try scratch.init(.go, &.{.go});
    defer scratch.directory.cleanup();
    const runner = &test_runner;
    runner.init(std.testing.io, .go, scratch.places());
    const before = runner.list.count;
    const kept = runner.selectedName().?;
    var name_buffer: [scripts.max_name]u8 = undefined;
    @memcpy(name_buffer[0..kept.len], kept);
    runner.focused(false);
    try scratch.directory.dir.writeFile(std.testing.io, .{ .sub_path = "home/golang/new.go", .data = "package main\n" });
    try std.testing.expectEqual(before, runner.list.count);
    runner.focused(true);
    try std.testing.expectEqual(before + 1, runner.list.count);
    try std.testing.expectEqualStrings(name_buffer[0..kept.len], runner.selectedName().?);
}

test "New opens Editor on a free name without making the file, and selects it once saved" {
    if (builtin.os.tag == .windows) return error.SkipZigTest;
    const io = std.testing.io;
    for (std.enums.values(Language)) |chosen| {
        var scratch: Scratch = undefined;
        try scratch.init(chosen, &.{});
        defer scratch.directory.cleanup();
        // A home without the language's folder yet.
        var folder: [max_path]u8 = undefined;
        try std.Io.Dir.cwd().deleteTree(io, joinPath(&folder, &.{ scratch.home[0..scratch.home_len], chosen.info().folder }));
        const runner = &test_runner;
        runner.init(io, chosen, scratch.places());
        runner.selected = runner.choiceIndex(.new);
        const action = runner.handleKey(namedKey(.enter));
        try std.testing.expect(std.mem.endsWith(u8, action.open.path, editor_name));
        var expected: [64]u8 = undefined;
        try std.testing.expect(std.mem.endsWith(u8, action.open.argument.?, try std.fmt.bufPrint(&expected, "/{s}/untitled-1{s}", .{ chosen.info().folder, chosen.info().extension })));
        // Only the folder is made, for Editor to save into.
        try std.testing.expectError(error.FileNotFound, std.Io.Dir.cwd().access(io, action.open.argument.?, .{}));
        try std.Io.Dir.cwd().access(io, std.fs.path.dirname(action.open.argument.?).?, .{});
        // Left without saving: nothing is listed, and New stays selected.
        var environment: kit.Environment = .init();
        runner.resumed(&environment);
        try std.testing.expectEqual(Choice.new, runner.choice(runner.selected));
        try std.testing.expectEqualStrings(std.fs.path.basename(action.open.argument.?), std.fs.path.basename(runner.handleKey(namedKey(.enter)).open.argument.?));
        // Saved this time: the file is listed and selected.
        try std.Io.Dir.cwd().writeFile(io, .{ .sub_path = action.open.argument.?, .data = "\n" });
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
    try std.testing.expectEqual(kit.Action.none, runner.handleKey(letterKey('t')));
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
            if (chosen.info().prompt == null) continue;
            test_runner.showPromptExample(chosen, example);
            test_runner.render(&test_canvas, context);
        };
        for (std.enums.values(Language)) |chosen| for (std.enums.values(OutputExample)) |example| {
            test_runner.showOutputExample(chosen, example);
            test_runner.render(&test_canvas, context);
        };
    }
    try std.testing.expect(test_runner.output_open);
}

fn expectRules(runner: *const Runner) !void {
    try std.testing.expect(runner.selected < runner.choiceCount());
    var buffer: [max_lines]Line = undefined;
    const lines = buffer[0..runner.layout(&buffer)];
    const shown = Runner.fittingFrom(lines, runner.top);
    try std.testing.expect(shown > 0 and runner.top + shown <= lines.len);
    var found = false;
    for (lines, 0..) |line, position| if (runner.isChoiceLine(line)) {
        found = true;
        try std.testing.expect(position >= runner.top and position < runner.top + shown);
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
        namedKey(.tab), namedKey(.esc), .{ .key = .{ .character = 'e' }, .down = true, .ctrl = true }, .{ .key = .{ .named = .enter }, .down = false }, letterKey('t'),
        namedKey(.f5),
    };
    const theme = kit.BuiltInTheme.default.load();
    const context: kit.Context = .{ .theme = &theme, .status = .{} };
    for (std.enums.values(Language), 0..) |chosen, seed| {
        var scratch: Scratch = undefined;
        try scratch.init(chosen, &.{ .python3, .ocaml, .rustc, .cargo, .go, .yaegi });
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
            if (step % 50 == 0 and !runner.prompt_open and !runner.output_open) {
                escape_runner = runner.*;
                try std.testing.expectEqual(kit.Action.quit, escape_runner.handleKey(namedKey(.esc)));
            }
        }
        try std.testing.expect(opens > 0 and quits > 0);
    }
}
