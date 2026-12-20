//! The file browser: a folder's entries, opened with Enter and left with Esc. Folders open in
//! place and files open in Editor. Each folder keeps its selection while you browse.

const std = @import("std");
const builtin = @import("builtin");
const kit = @import("kit");
const listing = @import("listing.zig");
const paths = @import("paths.zig");

const Listing = listing.Listing;

const visible_rows = 7;
const row_height = 18;
const list_top = 22;
const list_left = 4;
const list_width = 308;
const scrollbar_x = 314;
/// Characters of the title that fit before the signal strength in the title bar.
const title_room = 24;
const editor_name = "qubix-editor" ++ (if (builtin.os.tag == .windows) ".exe" else "");
const max_remembered = 32;
const max_name = 256;
const hint_text_top = kit.widgets.content.y + kit.widgets.content.h + 4;

/// The selection of a folder that was left, found again by name when the folder is entered.
const Remembered = struct {
    path_hash: u64 = 0,
    name: [max_name]u8 = undefined,
    name_len: usize = 0,
    /// When it was stored, to replace the oldest when all are used. 0 is unused.
    stamp: u64 = 0,
};

/// A name and its suffix in `room` characters. A longer name is cut and ends in ~, as on
/// Home's tiles.
fn fitted(name: []const u8, suffix: []const u8, room: usize, buffer: []u8) []const u8 {
    if (name.len + suffix.len <= room) {
        @memcpy(buffer[0..name.len], name);
        @memcpy(buffer[name.len..][0..suffix.len], suffix);
        return buffer[0 .. name.len + suffix.len];
    }
    const kept = @min(room -| (suffix.len + 1), buffer.len - suffix.len - 1);
    @memcpy(buffer[0..kept], name[0..kept]);
    buffer[kept] = '~';
    @memcpy(buffer[kept + 1 ..][0..suffix.len], suffix);
    return buffer[0 .. kept + 1 + suffix.len];
}

pub const Files = struct {
    io: std.Io,
    path: [paths.max_path]u8 = undefined,
    path_len: usize = 0,
    /// The start folder is the first part of the path. It shows as ~, and Esc in it quits.
    home_len: usize = 0,
    entries: Listing = .{},
    selected: usize = 0,
    /// The first visible row.
    top: usize = 0,
    show_hidden: bool = false,
    /// Shown in place of the key hints until the next key.
    message: ?[]const u8 = null,
    /// Editor's program, or "" when there is no folder to look in.
    editor: [paths.max_path]u8 = undefined,
    editor_len: usize = 0,
    /// The file for Editor. The runtime uses it after handleKey returns, so it lives here.
    argument: [paths.max_path]u8 = undefined,
    argument_len: usize = 0,
    remembered: [max_remembered]Remembered = @splat(.{}),
    stamp: u64 = 0,

    pub fn folder(self: *const Files) []const u8 {
        return self.path[0..self.path_len];
    }

    fn home(self: *const Files) []const u8 {
        return self.path[0..self.home_len];
    }

    fn selectedName(self: *const Files) ?[]const u8 {
        return if (self.entries.count == 0) null else self.entries.name(self.selected);
    }

    fn showSelected(self: *Files) void {
        if (self.selected < self.top) self.top = self.selected;
        if (self.selected >= self.top + visible_rows) self.top = self.selected + 1 - visible_rows;
        self.top = @min(self.top, self.entries.count -| visible_rows);
    }

    /// Reads the folder, then selects `wanted` if it is there, or else stays on the same row.
    fn read(self: *Files, wanted: ?[]const u8) void {
        // The name may lie in the listing that is about to be read again.
        var kept: [max_name]u8 = undefined;
        var kept_len: ?usize = null;
        if (wanted) |name| if (name.len <= kept.len) {
            @memcpy(kept[0..name.len], name);
            kept_len = name.len;
        };
        listing.read(self.io, self.folder(), self.show_hidden, &self.entries);
        if (kept_len) |length| self.selected = self.entries.find(kept[0..length]) orelse self.selected;
        self.selected = @min(self.selected, self.entries.count -| 1);
        self.showSelected();
    }

    /// Reads the folder again, keeping the selection on the same entry.
    fn reread(self: *Files) void {
        self.read(self.selectedName());
    }

    /// Stores this folder's selection, to find it again when the folder is entered later.
    fn remember(self: *Files) void {
        const name = self.selectedName() orelse return;
        if (name.len > max_name) return;
        const path_hash = std.hash.Wyhash.hash(0, self.folder());
        var slot = &self.remembered[0];
        for (&self.remembered) |*record| {
            if (record.stamp != 0 and record.path_hash == path_hash) {
                slot = record;
                break;
            }
            if (record.stamp < slot.stamp) slot = record;
        }
        self.stamp += 1;
        slot.* = .{ .path_hash = path_hash, .name_len = name.len, .stamp = self.stamp };
        @memcpy(slot.name[0..name.len], name);
    }

    fn recall(self: *const Files) ?[]const u8 {
        const path_hash = std.hash.Wyhash.hash(0, self.folder());
        for (&self.remembered) |*record| {
            if (record.stamp != 0 and record.path_hash == path_hash) return record.name[0..record.name_len];
        }
        return null;
    }

    /// Enters a folder of this one. On failure it stays, and says why.
    fn enter(self: *Files, name: []const u8) bool {
        const previous = self.path_len;
        self.path_len = paths.join(&self.path, previous, name) orelse {
            self.message = "The path is too long";
            return false;
        };
        const length = self.path_len;
        self.path_len = previous;
        self.remember();
        self.path_len = length;
        self.selected = 0;
        self.top = 0;
        self.read(self.recall());
        if (!self.entries.failed) return true;
        self.path_len = previous;
        // The name is still in the path buffer, past the folder.
        self.read(self.path[length - name.len .. length]);
        self.message = "Can't open this folder";
        return false;
    }

    /// Goes to the parent folder, with the folder it came from selected. In the start folder
    /// it returns false: there is no way up from there.
    fn goUp(self: *Files) bool {
        if (self.path_len <= self.home_len) return false;
        self.remember();
        const parent = paths.parentLength(self.folder());
        const child_start = if (self.path[parent] == '/') parent + 1 else parent;
        const child_end = self.path_len;
        self.path_len = parent;
        self.selected = 0;
        self.top = 0;
        self.read(self.path[child_start..child_end]);
        return true;
    }

    fn editorIsInstalled(self: *const Files) bool {
        if (self.editor_len == 0) return false;
        std.Io.Dir.cwd().access(self.io, self.editor[0..self.editor_len], .{}) catch return false;
        return true;
    }

    fn openSelected(self: *Files) kit.Action {
        const name = self.selectedName() orelse return .none;
        const entry = self.entries.entries[self.selected];
        if (!entry.readable) {
            self.message = if (entry.kind == .folder) "Can't open this folder" else "Can't read this file";
            return .none;
        }
        if (entry.kind == .folder) {
            _ = self.enter(name);
            return .none;
        }
        if (!self.editorIsInstalled()) {
            self.message = "Editor isn't installed";
            return .none;
        }
        @memcpy(self.argument[0..self.path_len], self.folder());
        self.argument_len = paths.join(&self.argument, self.path_len, name) orelse {
            self.message = "The path is too long";
            return .none;
        };
        return .{ .open = .{ .path = self.editor[0..self.editor_len], .argument = self.argument[0..self.argument_len] } };
    }

    fn move(self: *Files, down: bool) void {
        if (down) {
            if (self.selected + 1 < self.entries.count) self.selected += 1;
        } else self.selected -|= 1;
        self.showSelected();
    }

    /// Moves a page, and the view with it, so the selection keeps its place on the screen.
    fn page(self: *Files, down: bool) void {
        if (down) {
            self.selected = @min(self.selected + visible_rows, self.entries.count -| 1);
            self.top = @min(self.top + visible_rows, self.entries.count -| visible_rows);
        } else {
            self.selected -|= visible_rows;
            self.top -|= visible_rows;
        }
        self.showSelected();
    }

    /// Starts in `start`, which may be relative, and looks for Editor in `editor_folder`.
    pub fn init(self: *Files, io: std.Io, start: []const u8, editor_folder: ?[]const u8) void {
        self.* = .{ .io = io };
        if (std.Io.Dir.cwd().realPathFile(io, start, &self.path)) |length| {
            self.path_len = length;
        } else |_| {
            // It reads as a folder that can't be read, and Esc quits.
            self.path_len = @min(start.len, self.path.len);
            @memcpy(self.path[0..self.path_len], start[0..self.path_len]);
        }
        self.home_len = self.path_len;
        if (editor_folder) |editor| if (editor.len < self.editor.len) {
            @memcpy(self.editor[0..editor.len], editor);
            self.editor_len = paths.join(&self.editor, editor.len, editor_name) orelse 0;
        };
        self.read(null);
    }

    /// Puts Files in a state to show, such as for a picture: in `path`, a folder below the
    /// start folder such as "projects/hello", with the entry `selected` selected.
    pub fn goTo(self: *Files, path: []const u8, selected: ?[]const u8) !void {
        var names = std.mem.tokenizeScalar(u8, path, '/');
        while (names.next()) |name| if (!self.enter(name)) return error.FolderNotFound;
        const wanted = selected orelse return;
        self.selected = self.entries.find(wanted) orelse return error.EntryNotFound;
        self.showSelected();
    }

    /// Editor has quit: the folder is read again, for new sizes.
    pub fn resumed(self: *Files, _: *kit.Environment) void {
        self.reread();
    }

    pub fn handleKey(self: *Files, event: kit.KeyEvent) kit.Action {
        if (!event.down) return .none;
        self.message = null;
        if (event.ctrl or event.alt) return .none;
        switch (event.key) {
            .character => |character| switch (character) {
                'f' => self.move(false),
                'x' => self.move(true),
                'z' => self.page(false),
                'c' => self.page(true),
                '.' => {
                    self.show_hidden = !self.show_hidden;
                    self.reread();
                },
                else => {},
            },
            .named => |named| switch (named) {
                .up => self.move(false),
                .down => self.move(true),
                .left => self.page(false),
                .right => self.page(true),
                .enter => return self.openSelected(),
                .esc => if (!self.goUp()) return .quit,
                // Only up: quitting is for Esc.
                .backspace => _ = self.goUp(),
                else => {},
            },
        }
        return .none;
    }

    fn renderRow(self: *const Files, canvas: *kit.Canvas, theme: *const kit.Theme, index: usize, row: usize) void {
        const entry = self.entries.entries[index];
        const rect: kit.Rect = .{ .x = list_left, .y = list_top + @as(i32, @intCast(row)) * row_height, .w = list_width, .h = row_height - 2 };
        const is_selected = index == self.selected;
        const is_filled = is_selected and theme.selected == .fill;
        canvas.fill(rect, if (is_selected) theme.selected_tile else theme.tile);
        if (is_selected and !is_filled) canvas.stroke(rect, 1, theme.main);
        const text_y = rect.y + @divTrunc(rect.h - kit.mono.cap_height, 2);

        var size: [16]u8 = undefined;
        const detail = if (!entry.readable) "no access" else if (entry.kind == .file) listing.formatSize(entry.size, &size) else "";
        const right = rect.x + rect.w - 8;
        kit.mono.drawRightAligned(canvas, right, text_y, detail, if (is_filled) theme.text_on_main else theme.text);

        const gap: i32 = if (detail.len > 0) kit.mono.advance else 0;
        const room: usize = @intCast(@divTrunc(right - gap - kit.mono.measure(detail) - (rect.x + 9), kit.mono.advance));
        var name: [64]u8 = undefined;
        const shown = fitted(self.entries.name(index), if (entry.kind == .folder) "/" else "", room, &name);
        const color = if (is_filled) theme.text_on_main else if (entry.readable) theme.name else theme.text;
        kit.mono.draw(canvas, rect.x + 9, text_y, shown, color);
    }

    fn renderScrollbar(self: *const Files, canvas: *kit.Canvas, theme: *const kit.Theme) void {
        const count = self.entries.count;
        if (count <= visible_rows) return;
        const track: kit.Rect = .{ .x = scrollbar_x, .y = list_top, .w = 2, .h = visible_rows * row_height - 2 };
        canvas.fill(track, theme.tile);
        const length: i32 = @max(6, @divTrunc(track.h * visible_rows, @as(i32, @intCast(count))));
        const last_top: i32 = @intCast(count - visible_rows);
        const offset = @divTrunc((track.h - length) * @as(i32, @intCast(self.top)), last_top);
        canvas.fill(.{ .x = track.x, .y = track.y + offset, .w = track.w, .h = length }, theme.main);
    }

    fn renderNote(canvas: *kit.Canvas, theme: *const kit.Theme, first: []const u8, second: []const u8) void {
        kit.mono.draw(canvas, 8, 40, first, theme.name);
        kit.mono.draw(canvas, 8, 60, second, theme.text);
    }

    pub fn render(self: *const Files, canvas: *kit.Canvas, context: kit.Context) void {
        const theme = context.theme;
        canvas.clear(theme.background);
        kit.wallpaper.drawDots(canvas, theme);
        if (self.entries.failed) {
            renderNote(canvas, theme, "Can't read this folder.", "It may be gone, or not yours.");
        } else if (self.entries.count == 0 and self.entries.hidden > 0 and !self.show_hidden) {
            renderNote(canvas, theme, "Only hidden entries here.", "Press . to show them.");
        } else if (self.entries.count == 0) {
            renderNote(canvas, theme, "This folder is empty.", "");
        } else {
            const last = @min(self.top + visible_rows, self.entries.count);
            for (self.top..last, 0..) |index, row| self.renderRow(canvas, theme, index, row);
            self.renderScrollbar(canvas, theme);
        }

        var title: [title_room]u8 = undefined;
        kit.widgets.drawTitleBar(canvas, theme, paths.title(self.folder(), self.home(), title_room, &title), context.status);
        if (self.message) |message| {
            kit.widgets.drawHintBar(canvas, theme, &.{}, null);
            kit.mono.draw(canvas, 8, hint_text_top, message, theme.highlight);
            return;
        }
        const at_start = self.path_len <= self.home_len;
        kit.widgets.drawHintBar(canvas, theme, &.{
            .{ .key = "ent", .action = "open" },
            .{ .key = "esc", .action = if (at_start) "quit" else "back" },
            .{ .key = ".", .action = if (self.show_hidden) "hide hidden" else "show hidden" },
        }, null);
    }
};

// Too large for the stack.
var test_files: Files = undefined;
var escape_files: Files = undefined;
var test_canvas: kit.Canvas = .{};
var sample_path: [paths.max_path]u8 = undefined;

fn letterKey(letter: u8) kit.KeyEvent {
    return .{ .key = .{ .character = letter }, .down = true };
}

fn namedKey(key: kit.NamedKey) kit.KeyEvent {
    return .{ .key = .{ .named = key }, .down = true };
}

fn titleOf(files: *const Files) []const u8 {
    const buffer = struct {
        var text: [title_room]u8 = undefined;
    };
    return paths.title(files.folder(), files.home(), title_room, &buffer.text);
}

fn startInSample(editor_folder: ?[]const u8) *Files {
    test_files.init(std.testing.io, listing.samplePath(&sample_path), editor_folder);
    return &test_files;
}

/// A temporary folder with an empty file named as Editor, and its absolute path.
fn fakeEditor(directory: *std.testing.TmpDir, buffer: []u8) ![]const u8 {
    try directory.dir.writeFile(std.testing.io, .{ .sub_path = editor_name, .data = "" });
    return buffer[0..try directory.dir.realPathFile(std.testing.io, ".", buffer)];
}

test "a long name is cut to fit, and a folder keeps its slash" {
    var buffer: [64]u8 = undefined;
    try std.testing.expectEqualStrings("notes.md", fitted("notes.md", "", 10, &buffer));
    try std.testing.expectEqualStrings("a-long-~/", fitted("a-long-folder", "/", 9, &buffer));
    try std.testing.expectEqualStrings("a-long-f~", fitted("a-long-file", "", 9, &buffer));
}

test "Enter opens a folder, and Esc goes back with it selected" {
    const files = startInSample(null);
    try std.testing.expectEqualStrings("~/", titleOf(files));
    _ = files.handleKey(letterKey('x'));
    try std.testing.expectEqualStrings("projects", files.selectedName().?);
    _ = files.handleKey(namedKey(.enter));
    try std.testing.expectEqualStrings("~/projects/", titleOf(files));
    _ = files.handleKey(namedKey(.enter));
    try std.testing.expectEqualStrings("~/projects/hello/", titleOf(files));
    try std.testing.expectEqualStrings("main.zig", files.selectedName().?);
    try std.testing.expectEqual(kit.Action.none, files.handleKey(namedKey(.esc)));
    try std.testing.expectEqualStrings("hello", files.selectedName().?);
    _ = files.handleKey(namedKey(.backspace));
    try std.testing.expectEqualStrings("projects", files.selectedName().?);
    // Backspace goes up but doesn't quit; Esc in the start folder does.
    try std.testing.expectEqual(kit.Action.none, files.handleKey(namedKey(.backspace)));
    try std.testing.expectEqual(kit.Action.quit, files.handleKey(namedKey(.esc)));
}

test "each folder keeps its selection while you browse" {
    const files = startInSample(null);
    try files.goTo("projects/hello", "README.md");
    _ = files.handleKey(namedKey(.esc));
    _ = files.handleKey(namedKey(.esc));
    _ = files.handleKey(namedKey(.enter));
    _ = files.handleKey(namedKey(.enter));
    try std.testing.expectEqualStrings("README.md", files.selectedName().?);
}

test "a file opens in Editor when Editor is beside Files" {
    var directory = std.testing.tmpDir(.{});
    defer directory.cleanup();
    var buffer: [paths.max_path]u8 = undefined;
    const files = startInSample(try fakeEditor(&directory, &buffer));
    try files.goTo("", "notes.md");
    const action = files.handleKey(namedKey(.enter));
    try std.testing.expect(std.mem.endsWith(u8, action.open.path, "/" ++ editor_name));
    try std.testing.expect(std.mem.startsWith(u8, action.open.argument.?, files.folder()));
    try std.testing.expect(std.mem.endsWith(u8, action.open.argument.?, "/notes.md"));
}

test "without Editor a message replaces the key hints until the next key" {
    const files = startInSample("/no/such/folder");
    try files.goTo("", "todo.txt");
    try std.testing.expectEqual(kit.Action.none, files.handleKey(namedKey(.enter)));
    try std.testing.expectEqualStrings("Editor isn't installed", files.message.?);
    _ = files.handleKey(letterKey('f'));
    try std.testing.expectEqual(null, files.message);
}

test "the folder is read again after Editor, for new sizes" {
    const io = std.testing.io;
    var editor_directory = std.testing.tmpDir(.{});
    defer editor_directory.cleanup();
    var home = std.testing.tmpDir(.{});
    defer home.cleanup();
    try home.dir.writeFile(io, .{ .sub_path = "draft.txt", .data = "hi" });
    var editor_buffer: [paths.max_path]u8 = undefined;
    var home_buffer: [paths.max_path]u8 = undefined;
    const home_path = home_buffer[0..try home.dir.realPathFile(io, ".", &home_buffer)];
    test_files.init(io, home_path, try fakeEditor(&editor_directory, &editor_buffer));
    const files = &test_files;
    try std.testing.expect(files.handleKey(namedKey(.enter)) == .open);
    try home.dir.writeFile(io, .{ .sub_path = "draft.txt", .data = "hello, world" });
    try home.dir.writeFile(io, .{ .sub_path = "another.txt", .data = "" });
    try std.testing.expectEqual(1, files.entries.count);
    var environment: kit.Environment = .init();
    files.resumed(&environment);
    try std.testing.expectEqual(2, files.entries.count);
    try std.testing.expectEqualStrings("draft.txt", files.selectedName().?);
    try std.testing.expectEqual(12, files.entries.entries[files.selected].size);
}

test "dot shows and hides hidden entries" {
    const files = startInSample(null);
    try std.testing.expect(files.entries.find(".config") == null);
    _ = files.handleKey(letterKey('.'));
    try std.testing.expectEqualStrings(".config", files.entries.name(0));
    // The selection stays on photos, which moved down a row.
    try std.testing.expectEqual(1, files.selected);
    _ = files.handleKey(letterKey('f'));
    _ = files.handleKey(namedKey(.enter));
    try std.testing.expectEqualStrings("~/.config/", titleOf(files));
    _ = files.handleKey(namedKey(.esc));
    _ = files.handleKey(letterKey('.'));
    try std.testing.expect(files.entries.find(".config") == null);
}

test "Z and C move a page, and the view follows" {
    const io = std.testing.io;
    var home = std.testing.tmpDir(.{});
    defer home.cleanup();
    for (0..20) |number| {
        var name: [16]u8 = undefined;
        try home.dir.writeFile(io, .{ .sub_path = try std.fmt.bufPrint(&name, "file{d:0>2}", .{number}), .data = "" });
    }
    var home_buffer: [paths.max_path]u8 = undefined;
    test_files.init(io, home_buffer[0..try home.dir.realPathFile(io, ".", &home_buffer)], null);
    const files = &test_files;
    _ = files.handleKey(letterKey('c'));
    try std.testing.expectEqual(7, files.selected);
    try std.testing.expectEqual(7, files.top);
    _ = files.handleKey(namedKey(.right));
    try std.testing.expectEqual(14, files.selected);
    try std.testing.expectEqual(13, files.top);
    _ = files.handleKey(letterKey('c'));
    try std.testing.expectEqual(19, files.selected);
    _ = files.handleKey(letterKey('z'));
    try std.testing.expectEqual(12, files.selected);
    try std.testing.expectEqual(6, files.top);
    _ = files.handleKey(namedKey(.left));
    _ = files.handleKey(namedKey(.left));
    try std.testing.expectEqual(0, files.selected);
    try std.testing.expectEqual(0, files.top);
}

test "every state renders in both themes" {
    const io = std.testing.io;
    var home = std.testing.tmpDir(.{});
    defer home.cleanup();
    try home.dir.createDirPath(io, "empty");
    try home.dir.createDirPath(io, "only-hidden/.secret");
    try home.dir.symLink(io, "nowhere", "a-link-to-nothing-with-a-rather-long-name", .{});
    var home_buffer: [paths.max_path]u8 = undefined;
    const home_path = home_buffer[0..try home.dir.realPathFile(io, ".", &home_buffer)];
    for ([_]kit.BuiltInTheme{ .default, .orange }) |name| {
        const theme = name.load();
        const context: kit.Context = .{ .theme = &theme, .status = .{} };
        const files = startInSample(null);
        files.render(&test_canvas, context);
        try files.goTo("projects/hello", null);
        files.render(&test_canvas, context);
        _ = files.handleKey(namedKey(.enter));
        files.render(&test_canvas, context);
        test_files.init(io, home_path, null);
        files.render(&test_canvas, context);
        try files.goTo("empty", null);
        files.render(&test_canvas, context);
        _ = files.handleKey(namedKey(.esc));
        try files.goTo("only-hidden", null);
        files.render(&test_canvas, context);
        test_files.init(io, "/no/such/folder", null);
        files.render(&test_canvas, context);
        try std.testing.expectEqual(kit.Action.quit, files.handleKey(namedKey(.esc)));
    }
}

fn expectRules(files: *const Files, home: []const u8) !void {
    try std.testing.expectEqualStrings(home, files.home());
    try std.testing.expect(std.mem.startsWith(u8, files.folder(), home));
    const count = files.entries.count;
    if (count == 0) try std.testing.expectEqual(0, files.selected) else try std.testing.expect(files.selected < count);
    try std.testing.expect(files.top <= files.selected and files.selected < files.top + visible_rows);
    try std.testing.expect(files.top <= count -| visible_rows);
}

/// Esc, pressed often enough, leads out of any state to quit. Tried on a copy.
fn expectEscapeQuits(files: *const Files) !void {
    escape_files = files.*;
    for (0..64) |_| if (escape_files.handleKey(namedKey(.esc)) == .quit) return;
    return error.EscapeNeverQuits;
}

test "thousands of random keys keep every rule" {
    const io = std.testing.io;
    var directory = std.testing.tmpDir(.{});
    defer directory.cleanup();
    var buffer: [paths.max_path]u8 = undefined;
    const files = startInSample(try fakeEditor(&directory, &buffer));
    const home = files.home();
    const theme = kit.BuiltInTheme.default.load();
    const context: kit.Context = .{ .theme = &theme, .status = .{} };
    const keys = [_]kit.KeyEvent{
        letterKey('f'),                                                letterKey('x'),                                  letterKey('z'),       letterKey('c'),
        letterKey('.'),                                                letterKey('q'),                                  namedKey(.up),        namedKey(.down),
        namedKey(.left),                                               namedKey(.right),                                namedKey(.enter),     namedKey(.enter),
        namedKey(.enter),                                              namedKey(.esc),                                  namedKey(.backspace), namedKey(.tab),
        .{ .key = .{ .character = 'x' }, .down = true, .ctrl = true }, .{ .key = .{ .named = .enter }, .down = false },
    };
    var prng: std.Random.DefaultPrng = .init(0xf11e5);
    const random = prng.random();
    var quits: usize = 0;
    var opens: usize = 0;
    for (0..4000) |step| {
        switch (files.handleKey(keys[random.uintLessThan(usize, keys.len)])) {
            .none => {},
            .quit => {
                quits += 1;
                try std.testing.expectEqualStrings(home, files.folder());
            },
            .open => |program| {
                opens += 1;
                try std.testing.expect(std.mem.endsWith(u8, program.path, editor_name));
                try std.testing.expect(std.mem.startsWith(u8, program.argument.?, home));
                try std.Io.Dir.cwd().access(io, program.argument.?, .{ .read = true });
            },
        }
        try expectRules(files, home);
        files.render(&test_canvas, context);
        if (step % 50 == 0) try expectEscapeQuits(files);
    }
    try std.testing.expect(quits > 0 and opens > 0);
}
