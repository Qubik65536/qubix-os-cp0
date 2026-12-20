//! The editor: documents in tabs, View and Edit modes, Find and Go to line, and the screen
//! that shows them.
//!
//! View moves with F/X/Z/C and the arrow keys, and Enter edits at the cursor. In Edit, keys
//! type and the arrow keys (Fn+F/X/Z/C on the device) move. In both, Ctrl+S saves, Ctrl+Z and
//! Ctrl+Y undo and redo, Ctrl+F finds, Ctrl+G goes to a line and Ctrl+Tab shows the next
//! document.

const std = @import("std");
const kit = @import("kit");
const files = @import("files.zig");
const Query = @import("find.zig").Query;
const syntax = @import("syntax.zig");
const text = @import("text.zig");

pub const max_documents = 6;
const max_path = 1024;
const max_query = 40;
const max_indent = 128;

// The layout, in logical pixels, follows the sketches in docs/design.md.
const tabs_top = 22;
const tab_height = 20;
const max_tabs_shown = 3;
const rows_top = 46;
const row_height = 16;
const right_edge = 316;
const field_rect: kit.Rect = .{ .x = 4, .y = 129, .w = 312, .h = 21 };
/// Where text in the hint bar starts, so that a message lines up with the hints.
const hint_text_top = 157;

pub const Mode = enum { view, edit, find, line };

pub const Document = struct {
    path_buffer: [max_path]u8 = undefined,
    path_len: usize = 0,
    buffer: text.Buffer = .{},
    language: syntax.Language = .plain,
    /// The file had CRLF line ends, and a save writes them again.
    crlf: bool = false,
    refusal: ?files.Refusal = null,
    /// A byte offset in the text, always at the start of a character.
    cursor: usize = 0,
    /// The column that up and down keep, so that a short line in between doesn't lose it.
    goal: ?usize = null,
    /// The first line and the first column on the screen.
    top: usize = 0,
    left: usize = 0,

    pub fn path(self: *const Document) []const u8 {
        return self.path_buffer[0..self.path_len];
    }

    pub fn name(self: *const Document) []const u8 {
        return std.fs.path.basename(self.path());
    }

    pub fn bytes(self: *const Document) []const u8 {
        return self.buffer.text();
    }

    pub fn isModified(self: *const Document) bool {
        return self.refusal == null and self.buffer.isModified();
    }

    /// Sets every field but the large buffers, which reset and load fill.
    fn prepare(self: *Document, file_path: []const u8) void {
        @memcpy(self.path_buffer[0..file_path.len], file_path);
        self.path_len = file_path.len;
        self.buffer.reset(0);
        self.language = .plain;
        self.crlf = false;
        self.refusal = null;
        self.cursor = 0;
        self.goal = null;
        self.top = 0;
        self.left = 0;
    }

    fn lineStart(self: *const Document) usize {
        return text.lineStart(self.bytes(), self.cursor);
    }

    fn lineEnd(self: *const Document) usize {
        return text.lineEnd(self.bytes(), self.cursor);
    }

    fn column(self: *const Document) usize {
        const start = self.lineStart();
        return text.column(self.bytes()[start..self.lineEnd()], self.cursor - start);
    }

    fn moveTo(self: *Document, offset: usize) void {
        self.cursor = offset;
        self.goal = null;
        self.buffer.seal();
    }

    fn moveSideways(self: *Document, forward: bool) void {
        const all = self.bytes();
        if (forward and self.cursor < all.len) self.moveTo(text.next(all, self.cursor));
        if (!forward and self.cursor > 0) self.moveTo(text.previous(all, self.cursor));
    }

    /// Moves up or down by lines, keeping the column where the line is long enough.
    fn moveLines(self: *Document, up: bool, count: usize) void {
        const all = self.bytes();
        const goal = self.goal orelse self.column();
        var start = self.lineStart();
        for (0..count) |_| {
            if (up) {
                if (start == 0) break;
                start = text.lineStart(all, start - 1);
            } else {
                const end = text.lineEnd(all, start);
                if (end == all.len) break;
                start = end + 1;
            }
        }
        self.moveTo(start + text.offsetAt(all[start..text.lineEnd(all, start)], goal));
        self.goal = goal;
    }
};

/// The colour role of each class of the highlighting.
fn classColor(theme: *const kit.Theme, class: syntax.Class) kit.Color {
    return switch (class) {
        .plain => theme.name,
        .keyword, .number => theme.highlight,
        .string => theme.icon,
        .comment => theme.text,
    };
}

fn digitsOf(number: usize) usize {
    var digits: usize = 1;
    var rest = number / 10;
    while (rest > 0) : (rest /= 10) digits += 1;
    return digits;
}

/// Where the text starts: after the line numbers and the line that separates them.
fn textLeft(line_count: usize) i32 {
    return @intCast(11 + 8 * digitsOf(line_count) + 6 + 8);
}

fn columnsFor(line_count: usize) usize {
    return @intCast(@divTrunc(right_edge - textLeft(line_count), kit.mono.advance));
}

/// A line cut to a number of characters, ending in ~ when it was cut.
fn fitted(line: []const u8, characters: usize, buffer: []u8) []const u8 {
    if (line.len <= characters) return line;
    const kept = @min(characters -| 1, buffer.len - 1);
    @memcpy(buffer[0..kept], line[0..kept]);
    buffer[kept] = '~';
    return buffer[0 .. kept + 1];
}

/// Words for the errors that a save meets most often.
fn describeError(err: anyerror) []const u8 {
    return switch (err) {
        error.AccessDenied, error.PermissionDenied => "no permission",
        error.NoSpaceLeft, error.DiskQuota => "the disk is full",
        error.FileNotFound => "no such folder",
        error.ReadOnlyFileSystem => "read-only storage",
        error.NameTooLong => "the name is too long",
        error.PathAlreadyExists, error.IsDir => "a folder is in the way",
        else => @errorName(err),
    };
}

const Mark = enum(u8) { none, match, current };

// Room for the classes and the find marks of one line, as long as the longest file.
var line_classes: [text.max_bytes]syntax.Class = undefined;
var line_marks: [text.max_bytes]Mark = undefined;

pub const Editor = struct {
    io: std.Io,
    documents: [max_documents]Document = undefined,
    count: usize = 0,
    current: usize = 0,
    mode: Mode = .view,
    /// The mode that Find and Go to line return to.
    back_to: Mode = .view,
    /// The first Esc with unsaved changes warns; the next one quits.
    warned: bool = false,
    message_buffer: [64]u8 = undefined,
    message_len: usize = 0,
    message_is_error: bool = false,
    query_buffer: [max_query]u8 = undefined,
    query_len: usize = 0,
    line_buffer: [7]u8 = undefined,
    line_len: usize = 0,
    /// Where Find or Go to line started, to return to.
    origin: Place = .{},

    const Place = struct { cursor: usize = 0, top: usize = 0, left: usize = 0 };

    /// Sets every field but the documents, which open fills. The editor is too large for the
    /// stack, so it lives in a global and starts here.
    pub fn init(self: *Editor, io: std.Io) void {
        self.io = io;
        self.count = 0;
        self.current = 0;
        self.mode = .view;
        self.back_to = .view;
        self.warned = false;
        self.message_len = 0;
        self.message_is_error = false;
        self.query_len = 0;
        self.line_len = 0;
        self.origin = .{};
    }

    fn say(self: *Editor, comptime format: []const u8, arguments: anytype, is_error: bool) void {
        var writer: std.Io.Writer = .fixed(&self.message_buffer);
        writer.print(format, arguments) catch {};
        self.message_len = writer.end;
        self.message_is_error = is_error;
    }

    pub fn document(self: *Editor) ?*Document {
        return if (self.count == 0) null else &self.documents[self.current];
    }

    /// The current document, when it is open for editing.
    fn editable(self: *Editor) ?*Document {
        const shown = self.document() orelse return null;
        return if (shown.refusal == null) shown else null;
    }

    /// A new tab for a path, or null when it is open already or there is no room.
    fn newDocument(self: *Editor, path: []const u8) ?*Document {
        for (self.documents[0..self.count], 0..) |*open_document, index| {
            if (std.mem.eql(u8, open_document.path(), path)) {
                self.current = index;
                return null;
            }
        }
        if (path.len > max_path) {
            self.say("the path is too long", .{}, true);
            return null;
        }
        if (self.count == max_documents) {
            self.say("{d} files are open already", .{max_documents}, true);
            return null;
        }
        const created = &self.documents[self.count];
        created.prepare(path);
        self.current = self.count;
        self.count += 1;
        return created;
    }

    fn detectLanguage(opened: *Document) void {
        const all = opened.bytes();
        opened.language = syntax.detect(opened.path(), all[0..text.lineEnd(all, 0)]);
    }

    /// Opens a file in a new tab. A file that doesn't exist yet opens empty, and the first save
    /// creates it. Files passes the path to open as the first argument of the program.
    pub fn open(self: *Editor, path: []const u8) void {
        const opened = self.newDocument(path) orelse return;
        switch (files.load(self.io, path, &opened.buffer.bytes)) {
            .text => |loaded| {
                opened.buffer.reset(loaded.len);
                opened.crlf = loaded.crlf;
            },
            .missing => {},
            .refused => |refusal| opened.refusal = refusal,
        }
        detectLanguage(opened);
    }

    /// Opens text that isn't read from a file, such as for a test or a picture of the screen.
    /// A save writes it to the path.
    pub fn openText(self: *Editor, path: []const u8, content: []const u8) void {
        const opened = self.newDocument(path) orelse return;
        opened.buffer.set(content);
        detectLanguage(opened);
    }

    /// Opens notes.md in a home folder: the document when no file is named.
    pub fn openNotes(self: *Editor, home: []const u8) void {
        var buffer: [max_path]u8 = undefined;
        self.open(std.fmt.bufPrint(&buffer, "{s}/notes.md", .{home}) catch "notes.md");
    }

    fn anyModified(self: *const Editor) bool {
        for (self.documents[0..self.count]) |*each| if (each.isModified()) return true;
        return false;
    }

    fn save(self: *Editor, saved: *Document) bool {
        if (saved.refusal != null) return true;
        files.save(self.io, saved.path(), saved.bytes(), saved.crlf) catch |err| {
            self.say("can't save {s}: {s}", .{ saved.name(), describeError(err) }, true);
            return false;
        };
        saved.buffer.markSaved();
        self.say("saved {s}", .{saved.name()}, false);
        return true;
    }

    fn saveAll(self: *Editor) bool {
        for (self.documents[0..self.count]) |*each| {
            if (each.isModified() and !self.save(each)) return false;
        }
        return true;
    }

    /// The rows of text on the screen: one fewer while the field at the bottom shows.
    pub fn rows(self: *const Editor) usize {
        return if (self.mode == .find or self.mode == .line) 5 else 6;
    }

    /// Scrolls so that the cursor is on the screen.
    fn reveal(self: *Editor) void {
        const shown = self.editable() orelse return;
        const all = shown.bytes();
        const line = text.lineOf(all, shown.cursor);
        const visible_rows = self.rows();
        if (line < shown.top) shown.top = line;
        if (line >= shown.top + visible_rows) shown.top = line + 1 - visible_rows;
        const column = shown.column();
        const columns = columnsFor(text.lineCount(all));
        if (column < shown.left) shown.left = column;
        if (column >= shown.left + columns) shown.left = column + 1 - columns;
    }

    fn insert(self: *Editor, target: *Document, inserted: []const u8, kind: text.Kind) void {
        const at = target.cursor;
        target.buffer.replace(.{ .offset = at, .inserted = inserted, .cursor_before = at, .cursor_after = at + inserted.len, .kind = kind }) catch {
            return self.say("a file can't grow past 256 KiB", .{}, true);
        };
        target.cursor = at + inserted.len;
        target.goal = null;
    }

    fn remove(target: *Document, from: usize, to: usize, kind: text.Kind) void {
        const before = target.cursor;
        // Removing never makes the text too long.
        target.buffer.replace(.{ .offset = from, .removed = to - from, .cursor_before = before, .cursor_after = from, .kind = kind }) catch unreachable;
        target.cursor = from;
        target.goal = null;
    }

    /// Splits the line, and the new line starts with the indentation of the old one.
    fn newLine(self: *Editor, target: *Document) void {
        const all = target.bytes();
        const start = target.lineStart();
        var end = start;
        while (end < target.cursor and end - start < max_indent and (all[end] == ' ' or all[end] == '\t')) end += 1;
        var inserted: [1 + max_indent]u8 = undefined;
        inserted[0] = '\n';
        @memcpy(inserted[1..][0 .. end - start], all[start..end]);
        self.insert(target, inserted[0 .. 1 + end - start], .other);
    }

    fn undo(self: *Editor, target: *Document) void {
        if (target.buffer.undo()) |cursor| {
            target.cursor = cursor;
            target.goal = null;
        } else self.say("nothing to undo", .{}, false);
    }

    fn redo(self: *Editor, target: *Document) void {
        if (target.buffer.redo()) |cursor| {
            target.cursor = cursor;
            target.goal = null;
        } else self.say("nothing to redo", .{}, false);
    }

    fn query(self: *const Editor) Query {
        return .init(self.query_buffer[0..self.query_len]);
    }

    fn returnToOrigin(self: *Editor, target: *Document) void {
        target.moveTo(self.origin.cursor);
        target.top = self.origin.top;
        target.left = self.origin.left;
    }

    /// Moves to the first match at or after an offset, or back to where Find started.
    fn search(self: *Editor, target: *Document, from: usize) void {
        if (self.query().next(target.bytes(), from)) |found| target.moveTo(found) else self.returnToOrigin(target);
    }

    fn openField(self: *Editor, mode: Mode) void {
        const target = self.editable() orelse return;
        self.back_to = self.mode;
        self.mode = mode;
        self.origin = .{ .cursor = target.cursor, .top = target.top, .left = target.left };
        self.line_len = 0;
        target.buffer.seal();
        if (mode == .find and self.query_len > 0) self.search(target, target.cursor);
    }

    fn nextDocument(self: *Editor) void {
        if (self.count < 2) return;
        self.current = (self.current + 1) % self.count;
        if (self.editable() == null) self.mode = .view;
    }

    /// Keys with Ctrl. They never type, in any mode.
    fn shortcut(self: *Editor, event: kit.KeyEvent) void {
        const is_moving = self.mode == .view or self.mode == .edit;
        if (event.is(.tab)) {
            if (is_moving) self.nextDocument();
            return;
        }
        if (event.key != .character) return;
        switch (event.key.character) {
            's' => if (self.editable()) |target| {
                _ = self.save(target);
            },
            'z' => if (is_moving) if (self.editable()) |target| self.undo(target),
            'y' => if (is_moving) if (self.editable()) |target| self.redo(target),
            'f' => if (is_moving) self.openField(.find),
            'g' => if (is_moving) self.openField(.line),
            else => {},
        }
    }

    fn moveKey(target: *Document, key: kit.NamedKey, page: usize) bool {
        switch (key) {
            .up => target.moveLines(true, 1),
            .down => target.moveLines(false, 1),
            .left => target.moveSideways(false),
            .right => target.moveSideways(true),
            .pgup => target.moveLines(true, page),
            .pgdn => target.moveLines(false, page),
            .home => target.moveTo(target.lineStart()),
            .end => target.moveTo(target.lineEnd()),
            else => return false,
        }
        return true;
    }

    fn viewKey(self: *Editor, event: kit.KeyEvent) kit.Action {
        if (event.is(.esc)) {
            if (!self.anyModified()) return .quit;
            self.warned = true;
            return .none;
        }
        const target = self.editable() orelse return .none;
        switch (event.key) {
            .character => |character| switch (character) {
                'f' => target.moveLines(true, 1),
                'x' => target.moveLines(false, 1),
                'z' => target.moveSideways(false),
                'c' => target.moveSideways(true),
                else => {},
            },
            .named => |named| {
                if (named == .enter) self.mode = .edit else _ = moveKey(target, named, self.rows());
            },
        }
        return .none;
    }

    fn editKey(self: *Editor, event: kit.KeyEvent) void {
        const target = self.editable() orelse {
            self.mode = .view;
            return;
        };
        switch (event.key) {
            .character => |character| if (!event.alt) self.insert(target, &.{character}, .typing),
            .named => |named| switch (named) {
                .esc => {
                    self.mode = .view;
                    target.buffer.seal();
                },
                .space => self.insert(target, " ", .typing),
                .enter => self.newLine(target),
                .tab => self.insert(target, "    ", .other),
                .backspace => if (target.cursor > 0) remove(target, text.previous(target.bytes(), target.cursor), target.cursor, .backspace),
                .delete => if (target.cursor < target.bytes().len) {
                    const cursor = target.cursor;
                    remove(target, cursor, text.next(target.bytes(), cursor), .delete);
                },
                else => _ = moveKey(target, named, self.rows()),
            },
        }
    }

    fn findKey(self: *Editor, event: kit.KeyEvent) void {
        const target = self.editable() orelse return;
        const typed: ?u8 = switch (event.key) {
            .character => |character| if (event.alt) null else character,
            .named => |named| if (named == .space) ' ' else null,
        };
        if (typed) |character| {
            if (self.query_len == max_query) return;
            self.query_buffer[self.query_len] = character;
            self.query_len += 1;
            return self.search(target, self.origin.cursor);
        }
        const named = switch (event.key) {
            .character => return,
            .named => |named| named,
        };
        switch (named) {
            .backspace => {
                self.query_len -|= 1;
                self.search(target, self.origin.cursor);
            },
            .enter => if (self.query_len > 0) self.search(target, target.cursor + 1),
            // On a match the cursor stays there, to edit it; without one it goes back.
            .esc => {
                if (!self.query().matchesAt(target.bytes(), target.cursor)) self.returnToOrigin(target);
                self.mode = self.back_to;
            },
            else => {},
        }
    }

    fn lineKey(self: *Editor, event: kit.KeyEvent) void {
        const target = self.editable() orelse return;
        switch (event.key) {
            .character => |character| if (std.ascii.isDigit(character) and self.line_len < self.line_buffer.len) {
                self.line_buffer[self.line_len] = character;
                self.line_len += 1;
            },
            .named => |named| switch (named) {
                .backspace => self.line_len -|= 1,
                .esc => self.mode = self.back_to,
                .enter => {
                    const number = std.fmt.parseInt(usize, self.line_buffer[0..self.line_len], 10) catch 0;
                    if (number > 0) target.moveTo(text.startOfLine(target.bytes(), number - 1));
                    self.mode = self.back_to;
                },
                else => {},
            },
        }
    }

    pub fn handleKey(self: *Editor, event: kit.KeyEvent) kit.Action {
        if (!event.down) return .none;
        self.message_len = 0;
        if (self.warned) {
            self.warned = false;
            if (event.is(.esc) and !event.ctrl) return .quit;
            // Save, and leave as the Esc that warned meant to.
            if (event.ctrl and event.key == .character and event.key.character == 's') return if (self.saveAll()) .quit else .none;
        }
        var action: kit.Action = .none;
        if (event.ctrl) {
            self.shortcut(event);
        } else switch (self.mode) {
            .view => action = self.viewKey(event),
            .edit => self.editKey(event),
            .find => self.findKey(event),
            .line => self.lineKey(event),
        }
        self.reveal();
        return action;
    }

    fn renderTabs(self: *const Editor, canvas: *kit.Canvas, theme: *const kit.Theme) void {
        const shown = @min(self.count, max_tabs_shown);
        const first = @min(self.current -| 1, self.count - shown);
        const gap = 2;
        const width = @divTrunc(312 - gap * @as(i32, @intCast(shown - 1)), @as(i32, @intCast(shown)));
        for (0..shown) |position| {
            const index = first + position;
            const tab = &self.documents[index];
            const rect: kit.Rect = .{ .x = 4 + @as(i32, @intCast(position)) * (width + gap), .y = tabs_top, .w = width, .h = tab_height };
            const is_current = index == self.current;
            canvas.fill(rect, if (is_current) theme.selected_tile else theme.tile);
            if (is_current) canvas.fill(.{ .x = rect.x, .y = rect.y + rect.h, .w = rect.w, .h = 1 }, theme.highlight);
            var label_buffer: [80]u8 = undefined;
            const label = std.fmt.bufPrint(&label_buffer, "{s}{s}", .{ tab.name(), if (tab.isModified()) " *" else "" }) catch tab.name();
            var fit_buffer: [80]u8 = undefined;
            const characters: usize = @intCast(@divTrunc(width - 16, kit.mono.advance));
            const color = if (!is_current) theme.text else if (theme.selected == .fill) theme.text_on_main else theme.name;
            kit.mono.draw(canvas, rect.x + 8, rect.y + 6, fitted(label, characters, &fit_buffer), color);
        }
    }

    fn renderRefusal(canvas: *kit.Canvas, theme: *const kit.Theme, refused: *const Document) void {
        var reason_buffer: [64]u8 = undefined;
        var path_buffer: [40]u8 = undefined;
        kit.mono.draw(canvas, 12, 54, "This file isn't open.", theme.highlight);
        kit.mono.draw(canvas, 12, 74, refused.refusal.?.describe(&reason_buffer), theme.name);
        kit.mono.draw(canvas, 12, 94, fitted(refused.path(), 37, &path_buffer), theme.text);
    }

    /// Marks the bytes of a line that belong to a match, and those of the one at the cursor.
    fn markMatches(self: *const Editor, all: []const u8, start: usize, length: usize, cursor: usize) void {
        @memset(line_marks[0..length], .none);
        if (self.mode != .find) return;
        const current_query = self.query();
        for (0..length) |index| {
            if (!current_query.matchesAt(all, start + index)) continue;
            const mark: Mark = if (start + index == cursor) .current else .match;
            for (line_marks[index..@min(index + current_query.text.len, length)]) |*each| {
                if (each.* != .current) each.* = mark;
            }
        }
    }

    /// Draws the visible part of a line, with the classes and marks of its bytes.
    fn renderLine(canvas: *kit.Canvas, theme: *const kit.Theme, line: []const u8, x: i32, y: i32, left: usize, columns: usize) void {
        var column: usize = 0;
        var index: usize = 0;
        while (index < line.len and column < left + columns) : (index = text.next(line, index)) {
            const byte = line[index];
            const cells = text.width(byte, column);
            defer column += cells;
            if (column + cells <= left) continue;
            const first = @max(column, left);
            const cell_x = x + @as(i32, @intCast(first - left)) * kit.mono.advance;
            const shown_cells: i32 = @intCast(@min(column + cells, left + columns) - first);
            const mark = line_marks[index];
            if (mark != .none) canvas.fill(.{ .x = cell_x, .y = y, .w = shown_cells * kit.mono.advance, .h = row_height }, if (mark == .current) theme.main else theme.wallpaper);
            const color = if (mark == .current) theme.text_on_main else classColor(theme, line_classes[index]);
            if (byte >= ' ' and byte < 127) {
                kit.mono.draw(canvas, cell_x, y + 4, line[index..][0..1], color);
            } else if (byte != '\t') {
                // A character the font doesn't have shows as an empty box.
                canvas.stroke(.{ .x = cell_x + 1, .y = y + 3, .w = 6, .h = 10 }, 1, color);
            }
        }
    }

    fn renderCursor(self: *const Editor, canvas: *kit.Canvas, theme: *const kit.Theme, shown: *const Document, x: i32, y: i32) void {
        const column = shown.column();
        if (column < shown.left) return;
        const cell_x = x + @as(i32, @intCast(column - shown.left)) * kit.mono.advance;
        switch (self.mode) {
            .edit => canvas.fill(.{ .x = cell_x - 1, .y = y + 1, .w = 2, .h = row_height - 2 }, theme.highlight),
            // A bracket above and below the character, as in the sketch.
            .view, .line => {
                canvas.fill(.{ .x = cell_x, .y = y + 1, .w = kit.mono.advance, .h = 1 }, theme.highlight);
                canvas.fill(.{ .x = cell_x, .y = y + row_height - 3, .w = kit.mono.advance, .h = 2 }, theme.highlight);
            },
            // The match at the cursor shows where it is.
            .find => {},
        }
    }

    fn renderText(self: *const Editor, canvas: *kit.Canvas, theme: *const kit.Theme, shown: *const Document) void {
        const all = shown.bytes();
        const line_count = text.lineCount(all);
        const x = textLeft(line_count);
        const columns = columnsFor(line_count);
        const visible_rows = self.rows();
        const cursor_line = text.lineOf(all, shown.cursor);
        var state: syntax.State = .{};
        var start: usize = 0;
        // The lines above the screen only carry the state, such as an open comment.
        for (0..shown.top) |_| {
            const end = text.lineEnd(all, start);
            syntax.highlight(shown.language, &state, all[start..end], null);
            start = @min(end + 1, all.len);
        }
        for (0..visible_rows) |row| {
            const number = shown.top + row;
            if (number >= line_count) break;
            const end = text.lineEnd(all, start);
            const line = all[start..end];
            const y = rows_top + @as(i32, @intCast(row)) * row_height;
            if (number == cursor_line) canvas.fill(.{ .x = 4, .y = y, .w = 312, .h = row_height }, theme.tile);
            var number_buffer: [12]u8 = undefined;
            const label = std.fmt.bufPrint(&number_buffer, "{d}", .{number + 1}) catch unreachable;
            kit.mono.drawRightAligned(canvas, x - 14, y + 4, label, theme.icon);
            syntax.highlight(shown.language, &state, line, &line_classes);
            self.markMatches(all, start, line.len, shown.cursor);
            renderLine(canvas, theme, line, x, y, shown.left, columns);
            if (number == cursor_line) self.renderCursor(canvas, theme, shown, x, y);
            start = end + 1;
        }
        canvas.fill(.{ .x = x - 8, .y = rows_top, .w = 1, .h = @as(i32, @intCast(visible_rows)) * row_height }, theme.wallpaper);
    }

    fn renderField(self: *const Editor, canvas: *kit.Canvas, theme: *const kit.Theme, shown: *const Document) void {
        var count_buffer: [32]u8 = undefined;
        const top = field_rect.y + 6;
        if (self.mode == .find) {
            const current_query = self.query();
            // Only the end of a long query fits beside the count.
            const typed = current_query.text[current_query.text.len -| 20..];
            kit.widgets.drawTextField(canvas, theme, field_rect, "find", typed);
            const total = current_query.count(shown.bytes());
            const count = if (current_query.text.len == 0)
                ""
            else if (total == 0)
                "none"
            else
                std.fmt.bufPrint(&count_buffer, "{d} / {d}", .{ current_query.ordinal(shown.bytes(), shown.cursor), total }) catch "";
            kit.mono.drawRightAligned(canvas, field_rect.x + field_rect.w - 12, top, count, theme.text);
        } else {
            kit.widgets.drawTextField(canvas, theme, field_rect, "line", self.line_buffer[0..self.line_len]);
            const count = std.fmt.bufPrint(&count_buffer, "of {d}", .{text.lineCount(shown.bytes())}) catch "";
            kit.mono.drawRightAligned(canvas, field_rect.x + field_rect.w - 12, top, count, theme.text);
        }
    }

    fn renderHints(self: *const Editor, canvas: *kit.Canvas, theme: *const kit.Theme) void {
        if (self.warned) {
            kit.widgets.drawHintBar(canvas, theme, &.{
                .{ .key = "^s", .action = "save" },
                .{ .key = "esc", .action = "discard" },
            }, null);
            kit.mono.drawRightAligned(canvas, right_edge, hint_text_top, "unsaved", theme.highlight);
            return;
        }
        if (self.message_len > 0) {
            kit.widgets.drawHintBar(canvas, theme, &.{}, null);
            var buffer: [40]u8 = undefined;
            const message = fitted(self.message_buffer[0..self.message_len], 38, &buffer);
            kit.mono.draw(canvas, 6, hint_text_top, message, if (self.message_is_error) theme.highlight else theme.name);
            return;
        }
        const pages: ?kit.widgets.PageIndicator = if (self.count > max_tabs_shown) .{ .count = self.count, .current = self.current } else null;
        const is_open = self.count > 0 and self.documents[self.current].refusal == null;
        kit.widgets.drawHintBar(canvas, theme, switch (self.mode) {
            .view => if (is_open) &.{
                .{ .key = "fxzc", .action = "move" },
                .{ .key = "ent", .action = "edit" },
                .{ .key = "esc", .action = "back" },
            } else if (self.count > 1) &.{
                .{ .key = "^tab", .action = "next file" },
                .{ .key = "esc", .action = "back" },
            } else &.{
                .{ .key = "esc", .action = "back" },
            },
            .edit => &.{
                .{ .key = "^s", .action = "save" },
                .{ .key = "^z", .action = "undo" },
                .{ .key = "esc", .action = "view" },
            },
            .find => &.{
                .{ .key = "ent", .action = "next" },
                .{ .key = "esc", .action = "back" },
            },
            .line => &.{
                .{ .key = "ent", .action = "go" },
                .{ .key = "esc", .action = "back" },
            },
        }, pages);
    }

    pub fn render(self: *const Editor, canvas: *kit.Canvas, context: kit.Context) void {
        const theme = context.theme;
        canvas.clear(theme.background);
        if (self.count == 0) {
            kit.mono.draw(canvas, 12, 54, "No file is open.", theme.name);
        } else {
            self.renderTabs(canvas, theme);
            const shown = &self.documents[self.current];
            if (shown.refusal == null) self.renderText(canvas, theme, shown) else renderRefusal(canvas, theme, shown);
            if (self.mode == .find or self.mode == .line) self.renderField(canvas, theme, shown);
        }
        kit.widgets.drawTitleBar(canvas, theme, switch (self.mode) {
            .view => "editor / view",
            .edit => "editor / edit",
            .find => "editor / find",
            .line => "editor / line",
        }, context.status);
        self.renderHints(canvas, theme);
    }

    /// The code of the sketches in docs/design.md.
    pub const example_code =
        \\fn square(x: i32) i32 {
        \\    return x * x;
        \\}
        \\
        \\const area = square(12);
        \\// area in square units
        \\
    ;
    pub const example_notes =
        \\# Notes
        \\
        \\- Try `Ctrl+F` to find text.
        \\
    ;

    /// Shows the example of the sketches, for a picture of the screen: main.zig and notes.md,
    /// with the cursor at the end of line 5. In Edit, line 5 has an unsaved change; Find looks
    /// for "square" and stands on the match in line 5. Call it on an editor after init.
    pub fn showExample(self: *Editor, mode: Mode) void {
        self.openText("main.zig", example_code);
        self.openText("notes.md", example_notes);
        self.current = 0;
        const shown = &self.documents[0];
        const line_five = text.startOfLine(shown.bytes(), 4);
        shown.moveTo(text.lineEnd(shown.bytes(), line_five));
        if (mode != .view) {
            // Type the semicolon again, which leaves the change unsaved.
            remove(shown, shown.cursor - 1, shown.cursor, .backspace);
            self.insert(shown, ";", .typing);
            self.mode = .edit;
        }
        if (mode == .find) {
            const typed = "square";
            @memcpy(self.query_buffer[0..typed.len], typed);
            self.query_len = typed.len;
            self.openField(.find);
            self.search(shown, line_five);
        }
        if (mode == .line) self.openField(.line);
        self.reveal();
    }
};

var test_editor: Editor = undefined;
var probe: Editor = undefined;
var test_canvas: kit.Canvas = .{};

fn press(editor: *Editor, named: kit.NamedKey) kit.Action {
    return editor.handleKey(.{ .key = .{ .named = named }, .down = true });
}

fn pressCtrl(editor: *Editor, character: u8) kit.Action {
    return editor.handleKey(.{ .key = .{ .character = character }, .down = true, .ctrl = true });
}

fn typeKeys(editor: *Editor, keys: []const u8) void {
    for (keys) |character| _ = if (character == ' ') press(editor, .space) else editor.handleKey(.{ .key = .{ .character = character }, .down = true });
}

fn lineText(editor: *Editor, number: usize) []const u8 {
    const all = editor.document().?.bytes();
    const start = text.startOfLine(all, number);
    return all[start..text.lineEnd(all, start)];
}

fn expectCursor(editor: *Editor, line: usize, column: usize) !void {
    const shown = editor.document().?;
    try std.testing.expectEqual(line, text.lineOf(shown.bytes(), shown.cursor));
    try std.testing.expectEqual(column, shown.column());
}

fn testPath(directory: *const std.testing.TmpDir, name: []const u8, buffer: []u8) ![]const u8 {
    return std.fmt.bufPrint(buffer, ".zig-cache/tmp/{s}/{s}", .{ directory.sub_path, name });
}

/// A fresh editor with the example, in a temporary folder so that saving is harmless.
fn startExample(directory: *const std.testing.TmpDir) !*Editor {
    const editor = &test_editor;
    editor.init(std.testing.io);
    var path_buffer: [256]u8 = undefined;
    editor.openText(try testPath(directory, "main.zig", &path_buffer), Editor.example_code);
    editor.openText(try testPath(directory, "notes.md", &path_buffer), Editor.example_notes);
    editor.current = 0;
    return editor;
}

fn renderAll(editor: *const Editor) void {
    const theme = kit.BuiltInTheme.default.load();
    editor.render(&test_canvas, .{ .theme = &theme, .status = .{} });
}

test "View moves with F, X, Z and C, and Enter starts editing at the cursor" {
    var directory = std.testing.tmpDir(.{});
    defer directory.cleanup();
    const editor = try startExample(&directory);
    typeKeys(editor, "xcc");
    try expectCursor(editor, 1, 2);
    typeKeys(editor, "fz");
    try expectCursor(editor, 0, 1);
    _ = press(editor, .down);
    _ = press(editor, .end);
    try expectCursor(editor, 1, 17);
    // Line 3 is shorter; line 4 has room again, and the column comes back.
    _ = press(editor, .down);
    try expectCursor(editor, 2, 1);
    typeKeys(editor, "xx");
    try expectCursor(editor, 4, 17);
    typeKeys(editor, "ffff");
    _ = press(editor, .home);
    _ = press(editor, .enter);
    try std.testing.expectEqual(Mode.edit, editor.mode);
    typeKeys(editor, "fx");
    try std.testing.expectEqualStrings("fxfn square(x: i32) i32 {", lineText(editor, 0));
}

test "Edit splits a line with its indentation, Tab adds four spaces, Backspace joins" {
    var directory = std.testing.tmpDir(.{});
    defer directory.cleanup();
    const editor = try startExample(&directory);
    typeKeys(editor, "x");
    _ = press(editor, .enter);
    _ = press(editor, .end);
    _ = press(editor, .enter);
    try std.testing.expectEqualStrings("    ", lineText(editor, 2));
    typeKeys(editor, "y");
    _ = press(editor, .tab);
    try std.testing.expectEqualStrings("    y    ", lineText(editor, 2));
    _ = press(editor, .home);
    _ = press(editor, .backspace);
    try std.testing.expectEqualStrings("    return x * x;    y    ", lineText(editor, 1));
    _ = press(editor, .delete);
    try std.testing.expectEqualStrings("    return x * x;   y    ", lineText(editor, 1));
    try std.testing.expectEqual(kit.Action.none, press(editor, .esc));
    try std.testing.expectEqual(Mode.view, editor.mode);
    try std.testing.expect(editor.document().?.isModified());
}

test "undo and redo bring back the text and the cursor" {
    var directory = std.testing.tmpDir(.{});
    defer directory.cleanup();
    const editor = try startExample(&directory);
    _ = press(editor, .enter);
    typeKeys(editor, "abc def");
    _ = pressCtrl(editor, 'z');
    try std.testing.expect(std.mem.startsWith(u8, lineText(editor, 0), "abc fn"));
    try expectCursor(editor, 0, 4);
    _ = pressCtrl(editor, 'z');
    try std.testing.expectEqualStrings(Editor.example_code, editor.document().?.bytes());
    try std.testing.expect(!editor.document().?.isModified());
    _ = pressCtrl(editor, 'y');
    _ = pressCtrl(editor, 'y');
    try std.testing.expect(std.mem.startsWith(u8, lineText(editor, 0), "abc deffn"));
    try expectCursor(editor, 0, 7);
}

test "Esc with unsaved changes warns first, and a second Esc quits" {
    var directory = std.testing.tmpDir(.{});
    defer directory.cleanup();
    const editor = try startExample(&directory);
    try std.testing.expectEqual(kit.Action.quit, press(editor, .esc));
    _ = press(editor, .enter);
    typeKeys(editor, "a");
    _ = press(editor, .esc);
    try std.testing.expectEqual(kit.Action.none, press(editor, .esc));
    try std.testing.expect(editor.warned);
    renderAll(editor);
    // Another key takes the warning back and does its own work.
    typeKeys(editor, "x");
    try std.testing.expect(!editor.warned);
    try expectCursor(editor, 1, 1);
    try std.testing.expectEqual(kit.Action.none, press(editor, .esc));
    try std.testing.expectEqual(kit.Action.quit, press(editor, .esc));
}

test "Ctrl+S saves; in the warning it saves every file and quits" {
    const io = std.testing.io;
    var directory = std.testing.tmpDir(.{});
    defer directory.cleanup();
    const editor = try startExample(&directory);
    _ = press(editor, .enter);
    typeKeys(editor, "a");
    _ = pressCtrl(editor, 's');
    try std.testing.expect(!editor.document().?.isModified());
    var read_buffer: [256]u8 = undefined;
    try std.testing.expect(std.mem.startsWith(u8, try directory.dir.readFile(io, "main.zig", &read_buffer), "afn square"));
    typeKeys(editor, "b");
    _ = editor.handleKey(.{ .key = .{ .named = .tab }, .down = true, .ctrl = true });
    typeKeys(editor, "c");
    _ = press(editor, .esc);
    _ = press(editor, .esc);
    try std.testing.expectEqual(kit.Action.quit, pressCtrl(editor, 's'));
    try std.testing.expect(std.mem.startsWith(u8, try directory.dir.readFile(io, "main.zig", &read_buffer), "abfn square"));
    try std.testing.expect(std.mem.startsWith(u8, try directory.dir.readFile(io, "notes.md", &read_buffer), "c# Notes"));
}

test "a failed save says why and keeps the changes" {
    var directory = std.testing.tmpDir(.{});
    defer directory.cleanup();
    const editor = &test_editor;
    editor.init(std.testing.io);
    var path_buffer: [256]u8 = undefined;
    editor.openText(try testPath(&directory, "missing/main.zig", &path_buffer), "x");
    _ = press(editor, .enter);
    typeKeys(editor, "a");
    _ = pressCtrl(editor, 's');
    try std.testing.expect(editor.message_is_error);
    try std.testing.expectEqualStrings("can't save main.zig: no such folder", editor.message_buffer[0..editor.message_len]);
    try std.testing.expect(editor.document().?.isModified());
    renderAll(editor);
}

test "Ctrl+Tab keeps each document's cursor, scroll and draft" {
    var directory = std.testing.tmpDir(.{});
    defer directory.cleanup();
    const editor = try startExample(&directory);
    typeKeys(editor, "xx");
    _ = press(editor, .enter);
    typeKeys(editor, "q");
    _ = editor.handleKey(.{ .key = .{ .named = .tab }, .down = true, .ctrl = true });
    try std.testing.expectEqual(1, editor.current);
    try expectCursor(editor, 0, 0);
    _ = press(editor, .down);
    _ = editor.handleKey(.{ .key = .{ .named = .tab }, .down = true, .ctrl = true });
    try std.testing.expectEqual(0, editor.current);
    try expectCursor(editor, 2, 1);
    try std.testing.expectEqualStrings("q}", lineText(editor, 2));
    _ = editor.handleKey(.{ .key = .{ .named = .tab }, .down = true, .ctrl = true });
    try expectCursor(editor, 1, 0);
}

test "Find highlights and counts the matches, and Enter goes round them" {
    var directory = std.testing.tmpDir(.{});
    defer directory.cleanup();
    const editor = try startExample(&directory);
    _ = pressCtrl(editor, 'f');
    try std.testing.expectEqual(Mode.find, editor.mode);
    typeKeys(editor, "square");
    try expectCursor(editor, 0, 3);
    renderAll(editor);
    _ = press(editor, .enter);
    try expectCursor(editor, 4, 13);
    _ = press(editor, .enter);
    try expectCursor(editor, 5, 11);
    try std.testing.expectEqual(3, editor.query().ordinal(editor.document().?.bytes(), editor.document().?.cursor));
    _ = press(editor, .enter);
    try expectCursor(editor, 0, 3);
    // Esc on a match leaves the cursor there.
    _ = press(editor, .esc);
    try std.testing.expectEqual(Mode.view, editor.mode);
    try expectCursor(editor, 0, 3);
    // Without a match, the cursor goes back to where Find started.
    typeKeys(editor, "x");
    _ = pressCtrl(editor, 'f');
    try expectCursor(editor, 4, 13);
    for (0..6) |_| _ = press(editor, .backspace);
    typeKeys(editor, "cube");
    try expectCursor(editor, 1, 3);
    _ = press(editor, .esc);
    try expectCursor(editor, 1, 3);
}

test "Ctrl+G goes to a line" {
    var directory = std.testing.tmpDir(.{});
    defer directory.cleanup();
    const editor = try startExample(&directory);
    _ = pressCtrl(editor, 'g');
    typeKeys(editor, "5");
    renderAll(editor);
    _ = press(editor, .enter);
    try std.testing.expectEqual(Mode.view, editor.mode);
    try expectCursor(editor, 4, 0);
    _ = pressCtrl(editor, 'g');
    typeKeys(editor, "99");
    _ = press(editor, .enter);
    try expectCursor(editor, 6, 0);
    _ = pressCtrl(editor, 'g');
    typeKeys(editor, "2");
    _ = press(editor, .esc);
    try expectCursor(editor, 6, 0);
}

test "the view scrolls to keep the cursor on the screen" {
    const editor = &test_editor;
    editor.init(std.testing.io);
    var content: [4096]u8 = undefined;
    var writer: std.Io.Writer = .fixed(&content);
    for (0..40) |line| try writer.print("line {d}\n", .{line + 1});
    try writer.writeAll("a line much longer than the thirty-five columns on the screen\n");
    editor.openText("long.txt", writer.buffered());
    for (0..20) |_| typeKeys(editor, "x");
    try std.testing.expectEqual(15, editor.document().?.top);
    _ = press(editor, .pgdn);
    _ = press(editor, .pgdn);
    _ = press(editor, .pgdn);
    _ = press(editor, .end);
    try expectCursor(editor, 38, 7);
    typeKeys(editor, "xx");
    _ = press(editor, .end);
    try std.testing.expectEqual(40, editor.document().?.top + editor.rows() - 1);
    try std.testing.expect(editor.document().?.left > 0);
    _ = press(editor, .home);
    try std.testing.expectEqual(0, editor.document().?.left);
}

test "a refused file shows why, and keys can't edit it" {
    const io = std.testing.io;
    var directory = std.testing.tmpDir(.{});
    defer directory.cleanup();
    try directory.dir.writeFile(io, .{ .sub_path = "image.png", .data = "PNG\x00" });
    const editor = &test_editor;
    editor.init(io);
    var path_buffer: [256]u8 = undefined;
    editor.open(try testPath(&directory, "image.png", &path_buffer));
    try std.testing.expectEqual(files.Refusal.binary, editor.document().?.refusal.?);
    _ = press(editor, .enter);
    try std.testing.expectEqual(Mode.view, editor.mode);
    typeKeys(editor, "xc");
    _ = pressCtrl(editor, 's');
    _ = pressCtrl(editor, 'f');
    try std.testing.expectEqual(Mode.view, editor.mode);
    renderAll(editor);
    try std.testing.expectEqual(kit.Action.quit, press(editor, .esc));
}

test "with no file named, notes.md in the home folder opens, and the first save creates it" {
    const io = std.testing.io;
    var directory = std.testing.tmpDir(.{});
    defer directory.cleanup();
    const editor = &test_editor;
    editor.init(io);
    var path_buffer: [256]u8 = undefined;
    editor.openNotes(try testPath(&directory, "", &path_buffer));
    try std.testing.expectEqualStrings("notes.md", editor.document().?.name());
    try std.testing.expectEqual(syntax.Language.markdown, editor.document().?.language);
    try std.testing.expectEqual(kit.Action.quit, press(editor, .esc));
    try std.testing.expectError(error.FileNotFound, directory.dir.statFile(io, "notes.md", .{}));
    _ = press(editor, .enter);
    typeKeys(editor, "hi");
    _ = pressCtrl(editor, 's');
    var read_buffer: [16]u8 = undefined;
    try std.testing.expectEqualStrings("hi", try directory.dir.readFile(io, "notes.md", &read_buffer));
}

test "the example for pictures of the screen renders in every mode" {
    for (std.enums.values(Mode)) |mode| {
        const editor = &test_editor;
        editor.init(std.testing.io);
        editor.showExample(mode);
        try std.testing.expectEqual(mode, editor.mode);
        try std.testing.expectEqual(mode != .view, editor.document().?.isModified());
        try expectCursor(editor, 4, if (mode == .find) 13 else 24);
        renderAll(editor);
    }
}

/// The rules that hold after every key: the cursor is at the start of a character in the
/// text, and on the screen.
fn expectRules(editor: *Editor) !void {
    const shown = editor.document().?;
    const all = shown.bytes();
    try std.testing.expect(shown.cursor <= all.len);
    var offset = text.lineStart(all, shown.cursor);
    while (offset < shown.cursor) offset = text.next(all, offset);
    try std.testing.expectEqual(shown.cursor, offset);
    const line = text.lineOf(all, shown.cursor);
    try std.testing.expect(line >= shown.top and line < shown.top + editor.rows());
    const column = shown.column();
    try std.testing.expect(column >= shown.left and column < shown.left + columnsFor(text.lineCount(all)));
}

/// Esc, pressed a few times, always leads out of the editor.
fn expectEscLeadsOut(editor: *const Editor) !void {
    probe = editor.*;
    for (0..4) |_| if (press(&probe, .esc) == .quit) return;
    return error.EscDoesNotLeadOut;
}

test "random keys keep the cursor in the text and on the screen, and undo returns the original" {
    var directory = std.testing.tmpDir(.{});
    defer directory.cleanup();
    const editor = try startExample(&directory);
    // A third document with characters of several bytes, tabs and an invalid byte.
    const mixed = "caf\xC3\xA9\n\tindented\n\xE4\xB8\xAD\xE6\x96\x87 and \xFF\n";
    var path_buffer: [256]u8 = undefined;
    editor.openText(try testPath(&directory, "mixed.txt", &path_buffer), mixed);
    const originals = [_][]const u8{ Editor.example_code, Editor.example_notes, mixed };
    const theme = kit.BuiltInTheme.default.load();
    const context: kit.Context = .{ .theme = &theme, .status = .{} };
    var prng: std.Random.DefaultPrng = .init(0xed17);
    const random = prng.random();
    const characters = "fxzcaeq09 ;{}()\"'#/*-+";
    const named = [_]kit.NamedKey{ .enter, .esc, .tab, .space, .backspace, .delete, .up, .down, .left, .right, .home, .end, .pgup, .pgdn };
    for (0..4000) |step| {
        const choice = random.uintLessThan(u8, 20);
        const event: kit.KeyEvent = if (choice < 10)
            .{ .key = .{ .character = characters[random.uintLessThan(usize, characters.len)] }, .down = true }
        else if (choice < 18)
            .{ .key = .{ .named = named[random.uintLessThan(usize, named.len)] }, .down = true }
        else if (choice == 18)
            .{ .key = .{ .named = .tab }, .down = true, .ctrl = true }
        else
            .{ .key = .{ .character = "szyfg"[random.uintLessThan(usize, 5)] }, .down = true, .ctrl = true };
        // Quitting leaves the state as it is, so the keys go on.
        _ = editor.handleKey(event);
        try expectRules(editor);
        if (step % 10 == 0) editor.render(&test_canvas, context);
        if (step % 100 == 0) try expectEscLeadsOut(editor);
    }
    var checked: usize = 0;
    for (editor.documents[0..editor.count], originals) |*each, original| {
        if (each.buffer.dropped) continue;
        while (each.buffer.undo()) |_| {}
        try std.testing.expectEqualStrings(original, each.bytes());
        checked += 1;
    }
    try std.testing.expectEqual(originals.len, checked);
}
