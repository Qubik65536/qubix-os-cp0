//! The editor: documents in tabs, View and Edit modes, Find, Replace and Go to line, and the
//! screen that shows them.
//!
//! View moves with F/X/Z/C and the arrow keys, and Enter edits at the cursor. In Edit, keys
//! type and the arrow keys (Fn+F/X/Z/C on the device) move. In both, Ctrl+S saves, Ctrl+Z and
//! Ctrl+Y undo and redo, Ctrl+F finds, Ctrl+G goes to a line and Ctrl+Tab shows the next
//! document. Ctrl+M sets a mark: the text between it and the cursor is selected. Ctrl+X,
//! Ctrl+C and Ctrl+V cut, copy and paste it, or the whole line without a selection. What they
//! take goes on the clipboard that all apps share. In Find, Ctrl+H replaces.
//!
//! Enter keeps the indentation of the line, one level deeper after { ( [ or :, and a closing
//! bracket typed after only spaces moves its line back one level.
//!
//! Ctrl+Space switches Edit, Find and Replace between English and Pinyin. In Edit the word
//! being spelled shows at the cursor, its candidates beside it, and the chosen characters go
//! into the document as UTF-8.
//!
//! Each unsaved document is kept as a draft a few seconds after its last change. The next
//! start asks whether to recover it.
//!
//! A save never replaces what another program wrote since the file was opened: Editor asks first,
//! and saving beside it under another name is selected.

const std = @import("std");
const kit = @import("kit");
const drafts = @import("drafts.zig");
const files = @import("files.zig");
const Query = @import("find.zig").Query;
const syntax = @import("syntax.zig");
const text = @import("text.zig");

pub const max_documents = 6;
const max_path = drafts.max_path;
const max_query = 40;
const max_indent = 128;
/// One level of indentation: what Tab inserts.
const indent_step = "    ";
/// How long after the last change the drafts are written.
pub const draft_delay_ms = 3000;

const max_tabs_shown = 3;
/// The digits Go to line takes.
const max_line_digits = 7;
/// The text is a drawing of Editor's own: rows of this height, under the tabs and above the
/// fields, in the content box of the standard screen.
const row_height = 16;
const content_width = kit.widgets.content.w - kit.ui.screen_padding.left - kit.ui.screen_padding.right;
const content_height = kit.widgets.content.h - kit.ui.screen_padding.top - kit.ui.screen_padding.bottom;
const text_height = content_height - kit.ui.compact_height - kit.ui.screen_gap;
const field_room = kit.ui.field_height + kit.ui.screen_gap;
/// The cells of a message over the tabs.
const message_cells: usize = @intCast(@divTrunc(content_width - 2 * kit.ui.Space.medium.pixels(), kit.mono.advance));

/// The example of the tour, by the name that Editor is opened with for it.
pub const tour_example = "editor-find";

pub const Mode = enum {
    view,
    edit,
    find,
    replace,
    line,

    fn label(self: Mode) []const u8 {
        return switch (self) {
            .view => "View",
            .edit => "Edit",
            .find => "Find",
            .replace => "Replace",
            .line => "Line",
        };
    }
};

/// A part of the text, from one offset to another.
pub const Range = struct { from: usize, to: usize };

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
    /// Where the selection starts; it ends at the cursor. A change of the text clears it.
    mark: ?usize = null,
    /// The buffer's count of changes when the draft last matched the text.
    drafted: u64 = 0,
    /// The count of changes for which the user was told that no draft could be written.
    told: ?u64 = null,
    /// The draft that this document wrote, or that the question is about. No other is deleted.
    draft: ?drafts.Kept = null,
    /// A draft waits for the question to be answered.
    offer: bool = false,
    /// The file was saved after that draft was written.
    offer_is_older: bool = false,
    /// What the file had when it was last read or written here. Null when nobody looked, as for a
    /// text that isn't from a file.
    disk: ?files.Content = null,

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
        self.mark = null;
        self.offer = false;
        self.offer_is_older = false;
        self.told = null;
        self.draft = null;
        self.disk = null;
    }

    /// The selected text, or null when there is no mark or nothing between it and the cursor.
    pub fn selection(self: *const Document) ?Range {
        const mark = self.mark orelse return null;
        if (mark == self.cursor) return null;
        return .{ .from = @min(mark, self.cursor), .to = @max(mark, self.cursor) };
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

/// Where the text starts from the left of its area: after the line numbers and the line that
/// separates them.
fn textLeft(line_count: usize) i32 {
    return @intCast(7 + kit.mono.advance * digitsOf(line_count) + 6 + 8);
}

fn columnsFor(line_count: usize) usize {
    return @intCast(@divTrunc(content_width - textLeft(line_count), kit.mono.advance));
}

/// The bracket that pairs with the one at an offset, counting the brackets of the same kind
/// in between. Brackets in strings and comments count too.
fn partner(all: []const u8, at: usize) ?usize {
    const opening = "([{";
    const closing = ")]}";
    if (std.mem.findScalar(u8, opening, all[at])) |kind| {
        var depth: usize = 0;
        for (at + 1..all.len) |offset| {
            if (all[offset] == opening[kind]) depth += 1;
            if (all[offset] == closing[kind]) {
                if (depth == 0) return offset;
                depth -= 1;
            }
        }
        return null;
    }
    const kind = std.mem.findScalar(u8, closing, all[at]) orelse return null;
    var depth: usize = 0;
    var offset = at;
    while (offset > 0) {
        offset -= 1;
        if (all[offset] == closing[kind]) depth += 1;
        if (all[offset] == opening[kind]) {
            if (depth == 0) return offset;
            depth -= 1;
        }
    }
    return null;
}

/// The bracket at the cursor, or else the one before it, and the bracket that pairs with it.
pub fn matchingBrackets(all: []const u8, cursor: usize) ?[2]usize {
    if (cursor < all.len) if (partner(all, cursor)) |other| return .{ cursor, other };
    if (cursor > 0) if (partner(all, cursor - 1)) |other| return .{ cursor - 1, other };
    return null;
}

/// The look of a byte on the screen, besides its class. A match in Find shows over the
/// selection, and the selection over a bracket.
const Mark = enum(u8) { none, bracket, match, selected, current };

// Room for the classes and the marks of one line, as long as the longest file.
var line_classes: [text.max_bytes]syntax.Class = undefined;
var line_marks: [text.max_bytes]Mark = undefined;
// Room for a whole document: a draft that is being read, the clipboard, or the new text of a
// change of many places, which goes in as one step for undo.
var large_buffer: [drafts.max_draft]u8 = undefined;

/// The question of a save when the file isn't as Editor last read or wrote it. It is about the
/// current document.
const Conflict = struct {
    const Answer = enum { keep_both, replace, save_again, go_on };

    /// What the file has now. Replacing it replaces only this.
    seen: files.Content,
    /// The number of a free name beside it, or null when there is none.
    number: ?usize,
    /// Editor was about to save every file and leave.
    leaves: bool = false,
    /// The first answer starts selected, and it loses nothing.
    list: kit.ListState = .{},

    fn answers(self: *const Conflict) []const Answer {
        if (self.seen == .missing) return &.{ .save_again, .go_on };
        return if (self.number == null) &.{ .go_on, .replace } else &.{ .keep_both, .replace, .go_on };
    }
};

/// Pictures for the documentation besides the modes, each on the example.
pub const Scene = enum { selection, brackets, recovery, conflict };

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
    /// The question of a save about a file that another program changed, if it is open.
    conflict: ?Conflict = null,
    message_buffer: [64]u8 = undefined,
    message_len: usize = 0,
    message_is_error: bool = false,
    /// The fields of Find, Replace and Go to line. Each keeps its text and input language.
    query_field: kit.TextField = .init(max_query),
    with_field: kit.TextField = .init(max_query),
    line_field: kit.TextField = .init(max_line_digits),
    /// English or Pinyin in Edit, with the word being spelled at the cursor.
    input: kit.InputMethod = .{},
    /// Where Find or Go to line started, to return to.
    origin: Place = .{},
    /// What Ctrl+X and Ctrl+C took last. It pastes in any document, also when the clipboard of
    /// all apps didn't take it.
    copied: [text.max_bytes]u8 = undefined,
    copied_len: usize = 0,
    /// It is whole lines, which paste above the cursor's line.
    copied_lines: bool = false,
    /// Where the clipboard that all apps share is, or null to do without, as in a picture.
    environment: ?*const std.process.Environ.Map = null,
    /// After the clipboard refused the last copy: the hash of what it held then. While it still
    /// holds that, the copy is the newer one.
    refused_over: ?u64 = null,
    /// Ctrl+C has copied a line, for the example of the tour.
    line_was_copied: bool = false,
    /// Where drafts are kept, or empty when they aren't.
    draft_folder: [max_path]u8 = undefined,
    draft_folder_len: usize = 0,
    /// Time left until the drafts are written, after a change.
    draft_wait_ms: ?u32 = null,
    /// The sum of the documents' counts of changes, to notice a change.
    seen_changes: u64 = 0,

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
        self.conflict = null;
        self.message_len = 0;
        self.message_is_error = false;
        self.query_field = .init(max_query);
        self.with_field = .init(max_query);
        self.line_field = .init(max_line_digits);
        self.input = .{};
        self.origin = .{};
        self.copied_len = 0;
        self.copied_lines = false;
        self.environment = null;
        self.refused_over = null;
        self.line_was_copied = false;
        self.draft_folder_len = 0;
        self.draft_wait_ms = null;
        self.seen_changes = 0;
    }

    /// Copies to and pastes from the clipboard that all apps share.
    pub fn shareClipboard(self: *Editor, environment: *const std.process.Environ.Map) void {
        self.environment = environment;
    }

    /// Keeps drafts in a folder. Call it before opening files, so that their drafts are found.
    pub fn keepDrafts(self: *Editor, folder: []const u8) void {
        if (folder.len > self.draft_folder.len) return;
        @memcpy(self.draft_folder[0..folder.len], folder);
        self.draft_folder_len = folder.len;
    }

    fn draftFolder(self: *const Editor) ?[]const u8 {
        return if (self.draft_folder_len == 0) null else self.draft_folder[0..self.draft_folder_len];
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
            self.say("The path is too long.", .{}, true);
            return null;
        }
        if (self.count == max_documents) {
            self.say("{d} files are open already.", .{max_documents}, true);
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

    /// Notes the draft of an Editor that ended, to ask about. That of one that still runs is only
    /// named, as its text isn't lost.
    fn findDraft(self: *Editor, opened: *Document) void {
        opened.drafted = opened.buffer.changes;
        const folder = self.draftFolder() orelse return;
        const found = drafts.find(self.io, folder, opened.path(), if (opened.refusal == null) opened.bytes() else null, &large_buffer);
        if (opened.refusal != null) {
            // It can't go into a file that isn't open.
            if (found.newest) |kept| {
                kept.release(self.io);
                self.say("An unsaved draft of it is kept.", .{}, false);
            }
            return;
        }
        opened.draft = found.newest;
        opened.offer = found.newest != null;
        opened.offer_is_older = found.newest_is_older;
        if (found.in_use > 0) self.say("Another Editor has unsaved changes.", .{}, false);
    }

    /// Deletes the document's own draft, or the one that the user discarded. It lies under the
    /// path that the document had when it was written.
    fn removeDraft(self: *Editor, target: *Document, path: []const u8) void {
        const folder = self.draftFolder() orelse return;
        if (target.draft) |kept| drafts.remove(self.io, folder, path, kept);
        target.draft = null;
    }

    /// Opens a file in a new tab. A file that doesn't exist yet opens empty, and the first save
    /// creates it. Files passes the path to open as the first argument of the program.
    pub fn open(self: *Editor, path: []const u8) void {
        const opened = self.newDocument(path) orelse return;
        switch (files.load(self.io, path, &opened.buffer.bytes)) {
            .text => |loaded| {
                opened.buffer.reset(loaded.len);
                opened.crlf = loaded.crlf;
                opened.disk = loaded.content;
            },
            .missing => opened.disk = .missing,
            .refused => |refusal| opened.refusal = refusal,
        }
        detectLanguage(opened);
        self.findDraft(opened);
    }

    /// Opens text that isn't read from a file, such as for a test or a picture of the screen.
    /// A save writes it to the path.
    pub fn openText(self: *Editor, path: []const u8, content: []const u8) void {
        const opened = self.newDocument(path) orelse return;
        opened.buffer.set(content);
        detectLanguage(opened);
        opened.drafted = opened.buffer.changes;
    }

    /// Opens notes.md in a home folder: the document when no file is named.
    pub fn openNotes(self: *Editor, home: []const u8) void {
        var buffer: [max_path]u8 = undefined;
        self.open(std.fmt.bufPrint(&buffer, "{s}/notes.md", .{home}) catch "notes.md");
    }

    /// Opens the files of the tour's example: code to copy from and to search, which is written
    /// only by a save, and the notes. A file or a draft that is there already is kept.
    pub fn openTourExample(self: *Editor, home: []const u8) void {
        var buffer: [max_path]u8 = undefined;
        const count = self.count;
        self.open(std.fmt.bufPrint(&buffer, "{s}/square.zig", .{home}) catch "square.zig");
        if (self.count > count) {
            const opened = &self.documents[count];
            if (opened.bytes().len == 0 and !opened.offer and opened.refusal == null) {
                opened.buffer.set(example_code);
                opened.drafted = opened.buffer.changes;
            }
        }
        self.openNotes(home);
        self.current = 0;
    }

    /// The first document with a draft to ask about, to show first.
    pub fn firstOffer(self: *const Editor) ?usize {
        for (self.documents[0..self.count], 0..) |*each, index| if (each.offer) return index;
        return null;
    }

    fn anyModified(self: *const Editor) bool {
        for (self.documents[0..self.count]) |*each| if (each.isModified()) return true;
        return false;
    }

    /// Writes the draft of each document that changed since its last one, and deletes the
    /// draft of one that is saved again, such as after undo. What fails is tried again.
    fn writeDrafts(self: *Editor, is_leaving: bool) void {
        const folder = self.draftFolder() orelse return;
        for (self.documents[0..self.count]) |*each| {
            // The last look before Editor may be closed: a draft that has gone is written again.
            if (is_leaving and !each.offer and each.isModified()) if (each.draft) |kept| {
                if (!drafts.isThere(self.io, folder, each.path(), kept)) each.drafted = each.buffer.changes -% 1;
            };
            if (each.refusal != null or each.offer or each.drafted == each.buffer.changes) continue;
            if (!each.isModified()) {
                self.removeDraft(each, each.path());
                each.drafted = each.buffer.changes;
                continue;
            }
            each.draft = drafts.write(self.io, folder, each.path(), each.bytes(), each.disk, each.draft) catch |err| {
                // It is tried again, and said once for each change.
                self.draft_wait_ms = draft_delay_ms;
                if (each.told != each.buffer.changes) self.say("No draft is kept: {s}.", .{files.describeError(err)}, true);
                each.told = each.buffer.changes;
                continue;
            };
            each.drafted = each.buffer.changes;
        }
    }

    /// Before quitting: the drafts of documents that are saved, or whose changes were
    /// discarded, go. Those still waiting for an answer stay, and so do those of other Editors.
    fn leave(self: *Editor) void {
        for (self.documents[0..self.count]) |*each| {
            if (each.refusal == null and !each.offer) self.removeDraft(each, each.path());
        }
    }

    /// The changes stay in memory and in the draft. A new draft may not fit either, and then the
    /// old one stays whole.
    fn keepUnsaved(self: *Editor, target: *Document) void {
        const folder = self.draftFolder() orelse return;
        target.draft = drafts.write(self.io, folder, target.path(), target.bytes(), target.disk, target.draft) catch return;
        target.drafted = target.buffer.changes;
    }

    fn saySaveFailed(self: *Editor, target: *const Document, err: anyerror) void {
        const reason = files.describeError(err);
        // A long name is cut, so that the reason shows whole.
        var name_buffer: [64]u8 = undefined;
        const room = message_cells -| ("Can't save : .".len + reason.len);
        self.say("Can't save {s}: {s}.", .{ kit.fit(target.name(), @max(room, 1), .{}, &name_buffer), reason }, true);
    }

    /// The number of the first free name beside a file, which no other tab has either.
    fn freeNumber(self: *const Editor, path: []const u8) ?usize {
        var buffer: [max_path]u8 = undefined;
        next: for (2..1000) |number| {
            const beside = files.numbered(path, number, &buffer) orelse return null;
            for (self.documents[0..self.count]) |*each| if (std.mem.eql(u8, each.path(), beside)) continue :next;
            if ((files.contentAt(self.io, beside) catch continue) == .missing) return number;
        }
        return null;
    }

    /// Asks what to do with a document whose file another program wrote or deleted.
    fn ask(self: *Editor, target: *const Document) !void {
        const seen = try files.contentAt(self.io, target.path());
        self.current = target - &self.documents[0];
        self.conflict = .{ .seen = seen, .number = self.freeNumber(target.path()) };
    }

    /// Saves over what the document's file may have now. Returns false when it failed, or when
    /// there is a question to answer first.
    fn saveOver(self: *Editor, saved: *Document, over: files.Over) bool {
        saved.disk = files.save(self.io, saved.path(), "", saved.bytes(), saved.crlf, over) catch |err| {
            self.keepUnsaved(saved);
            if (err != error.Changed) self.saySaveFailed(saved, err) else self.ask(saved) catch |problem| self.saySaveFailed(saved, problem);
            return false;
        };
        saved.buffer.markSaved();
        self.removeDraft(saved, saved.path());
        saved.drafted = saved.buffer.changes;
        var name_buffer: [64]u8 = undefined;
        self.say("Saved {s}.", .{kit.fit(saved.name(), message_cells - "Saved .".len, .{}, &name_buffer)}, false);
        return true;
    }

    fn save(self: *Editor, saved: *Document) bool {
        if (saved.refusal != null) return true;
        return self.saveOver(saved, if (saved.disk) |known| .{ .content = known } else .anything);
    }

    /// Saves under a free name beside the file, and goes on with that one. The file may have been private when it was opened, so only
    /// the user can read the new one.
    fn saveBeside(self: *Editor, saved: *Document, first: usize) bool {
        var old_buffer: [max_path]u8 = undefined;
        const old = old_buffer[0..saved.path_len];
        @memcpy(old, saved.path());
        for (first..1000) |number| {
            const beside = files.numbered(old, number, &saved.path_buffer) orelse break;
            saved.path_len = beside.len;
            // Another program may have taken the name since the question came.
            saved.disk = files.saveFor(self.io, .owner, beside, "", saved.bytes(), saved.crlf, .nothing, null) catch |err| {
                if (err == error.PathAlreadyExists) continue;
                saved.path_len = old.len;
                @memcpy(saved.path_buffer[0..old.len], old);
                self.saySaveFailed(saved, err);
                return false;
            };
            saved.buffer.markSaved();
            self.removeDraft(saved, old);
            saved.drafted = saved.buffer.changes;
            var name_buffer: [64]u8 = undefined;
            self.say("Saved as {s}.", .{kit.fit(saved.name(), message_cells - "Saved as .".len, .{ .keep = .end }, &name_buffer)}, false);
            return true;
        }
        saved.path_len = old.len;
        @memcpy(saved.path_buffer[0..old.len], old);
        self.saySaveFailed(saved, error.NameTooLong);
        return false;
    }

    /// Saves every changed document, to leave then. A question stops it, and its answer goes on.
    fn saveAll(self: *Editor) bool {
        for (self.documents[0..self.count]) |*each| {
            if (!each.isModified() or self.save(each)) continue;
            if (self.conflict) |*question| question.leaves = true;
            return false;
        }
        return true;
    }

    /// Saves every changed document, and leaves once all are saved.
    fn saveAndLeave(self: *Editor) kit.Action {
        if (!self.saveAll()) return .none;
        self.leave();
        return .quit;
    }

    /// Keys while the question about a changed file is open. Esc goes on editing.
    fn answerConflict(self: *Editor, event: kit.KeyEvent) kit.Action {
        const question = &self.conflict.?;
        const answers = question.answers();
        const index = switch (question.list.handleKey(event, answers.len) orelse return .none) {
            .select => return .none,
            .cancel => {
                self.conflict = null;
                return .none;
            },
            .confirm => |index| index,
        };
        const asked = question.*;
        self.conflict = null;
        const target = &self.documents[self.current];
        const is_saved = switch (answers[index]) {
            .go_on => return .none,
            .keep_both => self.saveBeside(target, asked.number.?),
            .replace, .save_again => self.saveOver(target, .{ .content = asked.seen }),
        };
        if (!is_saved) {
            if (self.conflict) |*again| again.leaves = asked.leaves;
            return .none;
        }
        return if (asked.leaves) self.saveAndLeave() else .none;
    }

    /// The rows of text on the screen: fewer while the fields at the bottom show.
    pub fn rows(self: *const Editor) usize {
        const field_count: i32 = switch (self.mode) {
            .find, .line => 1,
            .replace => 2,
            .view, .edit => 0,
        };
        return @intCast(@divTrunc(text_height - field_count * field_room, row_height));
    }

    /// What shows of the word being spelled in Edit, at the cursor: its end, when a line is too
    /// narrow for all of it.
    fn shownSpelling(self: *const Editor) []const u8 {
        if (self.mode != .edit or !self.input.isComposing()) return "";
        return self.input.spellingEnd(columnsFor(text.lineCount(self.documents[self.current].bytes())) - 1);
    }

    fn spellingCells(self: *const Editor) usize {
        return self.shownSpelling().len;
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
        // The word being spelled shows after the cursor, and needs room too.
        const end = column + self.spellingCells();
        if (end >= shown.left + columns) shown.left = @min(column, end + 1 - columns);
    }

    /// Replaces a part of the text, and puts the cursor after the new text. Returns false
    /// when the text would grow too large.
    fn replaceRange(self: *Editor, target: *Document, range: Range, inserted: []const u8, kind: text.Kind) bool {
        target.buffer.replace(.{
            .offset = range.from,
            .removed = range.to - range.from,
            .inserted = inserted,
            .cursor_before = target.cursor,
            .cursor_after = range.from + inserted.len,
            .kind = kind,
        }) catch {
            self.say("A file can't grow past 256 KiB.", .{}, true);
            return false;
        };
        target.cursor = range.from + inserted.len;
        target.goal = null;
        target.mark = null;
        return true;
    }

    /// Types at the cursor. Typing replaces a selection.
    fn insert(self: *Editor, target: *Document, inserted: []const u8, kind: text.Kind) void {
        const range = target.selection() orelse Range{ .from = target.cursor, .to = target.cursor };
        _ = self.replaceRange(target, range, inserted, if (range.from == range.to) kind else .other);
    }

    fn remove(target: *Document, from: usize, to: usize, kind: text.Kind) void {
        const before = target.cursor;
        // Removing never makes the text too long.
        target.buffer.replace(.{ .offset = from, .removed = to - from, .cursor_before = before, .cursor_after = from, .kind = kind }) catch unreachable;
        target.cursor = from;
        target.goal = null;
        target.mark = null;
    }

    /// Backspace and Delete remove the selection, or else one character.
    fn erase(target: *Document, forward: bool) void {
        if (target.selection()) |range| return remove(target, range.from, range.to, .other);
        const all = target.bytes();
        const cursor = target.cursor;
        if (forward and cursor < all.len) remove(target, cursor, text.next(all, cursor), .delete);
        if (!forward and cursor > 0) remove(target, text.previous(all, cursor), cursor, .backspace);
    }

    /// Splits the line, and the new line starts with the indentation of the old one. After a
    /// line that opens a block, ending in { ( [ or :, it starts one level deeper.
    fn newLine(self: *Editor, target: *Document) void {
        const all = target.bytes();
        const at = if (target.selection()) |range| range.from else target.cursor;
        const start = text.lineStart(all, at);
        var end = start;
        while (end < at and end - start < max_indent and (all[end] == ' ' or all[end] == '\t')) end += 1;
        var inserted: [1 + max_indent + indent_step.len]u8 = undefined;
        inserted[0] = '\n';
        var length = 1 + end - start;
        @memcpy(inserted[1..length], all[start..end]);
        const before = std.mem.trimEnd(u8, all[start..at], " \t");
        if (before.len > 0 and std.mem.findScalar(u8, "{([:", before[before.len - 1]) != null) {
            @memcpy(inserted[length..][0..indent_step.len], indent_step);
            length += indent_step.len;
        }
        self.insert(target, inserted[0..length], .other);
    }

    /// Types a character. A closing bracket typed after nothing but spaces on its line moves
    /// the line back one level first; undo takes back both as one step.
    fn typeCharacter(self: *Editor, target: *Document, character: u8) void {
        const all = target.bytes();
        const start = target.lineStart();
        const spaces = target.cursor - start;
        const closes = std.mem.findScalar(u8, "})]", character) != null;
        if (!closes or target.selection() != null or spaces == 0 or !std.mem.allEqual(u8, all[start..target.cursor], ' '))
            return self.insert(target, &.{character}, .typing);
        const removed = @min(spaces, indent_step.len);
        _ = self.replaceRange(target, .{ .from = target.cursor - removed, .to = target.cursor }, &.{character}, .other);
    }

    /// Tab: four spaces at the cursor, or before each selected line, which stay selected.
    /// The lines are one step for undo.
    fn indent(self: *Editor, target: *Document) void {
        const range = target.selection() orelse return self.insert(target, indent_step, .other);
        const all = target.bytes();
        // A selection that ends at the start of a line leaves that line alone.
        const last = if (range.to > range.from and all[range.to - 1] == '\n') range.to - 1 else range.to;
        const starts: usize = 1 + std.mem.count(u8, all[range.from..last], "\n");
        if (all.len + starts * 4 > text.max_bytes) return self.say("A file can't grow past 256 KiB.", .{}, true);
        const mark = target.mark.?;
        const cursor = target.cursor;
        const start = text.lineStart(all, range.from);
        const end = text.lineEnd(all, last);
        const added = starts * indent_step.len;
        var writer: std.Io.Writer = .fixed(&large_buffer);
        var lines = std.mem.splitScalar(u8, all[start..end], '\n');
        while (lines.next()) |line| {
            if (writer.end > 0) writer.writeByte('\n') catch unreachable;
            writer.print("{s}{s}", .{ indent_step, line }) catch unreachable;
        }
        target.buffer.replace(.{ .offset = start, .removed = end - start, .inserted = writer.buffered(), .cursor_before = cursor, .cursor_after = cursor }) catch unreachable;
        // The first line's spaces go before the selection's start, and all of them before its end.
        target.mark = if (mark == range.from) range.from + 4 else range.to + added;
        target.cursor = if (cursor == range.from) range.from + 4 else range.to + added;
        target.goal = null;
    }

    fn undo(self: *Editor, target: *Document) void {
        if (target.buffer.undo()) |cursor| {
            target.cursor = cursor;
            target.goal = null;
            target.mark = null;
        } else self.say("There is nothing to undo.", .{}, false);
    }

    fn redo(self: *Editor, target: *Document) void {
        if (target.buffer.redo()) |cursor| {
            target.cursor = cursor;
            target.goal = null;
            target.mark = null;
        } else self.say("There is nothing to redo.", .{}, false);
    }

    /// The line at the cursor with its line break, for Ctrl+X and Ctrl+C without a selection.
    fn wholeLine(target: *const Document) Range {
        const all = target.bytes();
        const end = target.lineEnd();
        return .{ .from = target.lineStart(), .to = if (end < all.len) end + 1 else end };
    }

    fn keepCopy(self: *Editor, content: []const u8, lines: bool) void {
        @memcpy(self.copied[0..content.len], content);
        self.copied_len = content.len;
        self.copied_lines = lines;
        // A last line without a line break gets one, so that it pastes as a line.
        if (lines and (content.len == 0 or content[content.len - 1] != '\n') and content.len < self.copied.len) {
            self.copied[content.len] = '\n';
            self.copied_len += 1;
        }
    }

    /// The text on the clipboard that all apps share, in large_buffer.
    fn readClipboard(self: *Editor) ![]u8 {
        const environment = self.environment orelse return large_buffer[0..0];
        const content = try kit.clipboard.read(self.io, environment, &large_buffer);
        return large_buffer[0..content.len];
    }

    /// Puts Editor's copy on the clipboard that all apps share, and says what was done. One that
    /// the clipboard refuses, such as text that isn't UTF-8, still pastes in Editor.
    fn shareCopy(self: *Editor, done: []const u8, is_line: bool) void {
        self.refused_over = null;
        if (self.environment) |environment| {
            kit.clipboard.write(self.io, environment, self.copied[0..self.copied_len]) catch |err| {
                self.refused_over = std.hash.Wyhash.hash(0, self.readClipboard() catch "");
                return self.say("{s} here only: {s}.", .{ done, files.describeError(err) }, true);
            };
        }
        self.say("{s}{s}.", .{ done, if (is_line) " the line" else "" }, false);
    }

    /// Whether a text of the clipboard is Editor's own copy, or older than it. An empty clipboard
    /// has nothing newer, as where it can't be kept.
    fn isOwnCopy(self: *const Editor, content: []const u8) bool {
        if (content.len == 0 or std.mem.eql(u8, content, self.copied[0..self.copied_len])) return true;
        const refused_over = self.refused_over orelse return false;
        return refused_over == std.hash.Wyhash.hash(0, content);
    }

    /// Ctrl+C and Ctrl+X: the selection, or the line at the cursor.
    fn copy(self: *Editor, target: *Document, cut: bool) void {
        const all = target.bytes();
        if (target.selection()) |range| {
            self.keepCopy(all[range.from..range.to], false);
            const has_line = (range.from == target.lineStart() and range.to == target.lineEnd()) or
                std.mem.findScalar(u8, all[range.from..range.to], '\n') != null;
            if (!cut and has_line) self.line_was_copied = true;
            if (cut) remove(target, range.from, range.to, .other) else target.mark = null;
            return self.shareCopy(if (cut) "Cut" else "Copied", false);
        }
        const line = wholeLine(target);
        self.keepCopy(all[line.from..line.to], true);
        if (!cut) self.line_was_copied = true;
        if (cut) {
            // The last line takes the line break before it, so that no empty line stays.
            const from = if (line.to == all.len and line.from > 0) line.from - 1 else line.from;
            if (from < line.to) remove(target, from, line.to, .other);
            target.moveTo(target.lineStart());
        }
        self.shareCopy(if (cut) "Cut" else "Copied", true);
    }

    /// Ctrl+V: over the selection, or at the cursor. Whole lines that Editor copied go above the
    /// cursor's line.
    fn paste(self: *Editor, target: *Document) void {
        var content: []const u8 = self.copied[0..self.copied_len];
        var lines = self.copied_lines;
        if (self.readClipboard()) |shared| {
            if (!self.isOwnCopy(shared)) {
                content = text.cleanPaste(shared);
                lines = false;
            }
        } else |err| {
            self.say("The clipboard failed: {s}.", .{files.describeError(err)}, true);
            if (content.len == 0) return;
        }
        if (content.len == 0) return self.say("The clipboard is empty.", .{}, false);
        if (lines and target.selection() == null) {
            const start = target.lineStart();
            const cursor = target.cursor;
            if (self.replaceRange(target, .{ .from = start, .to = start }, content, .other)) target.cursor = cursor + content.len;
            return;
        }
        self.insert(target, content, .other);
    }

    fn toggleMark(target: *Document) void {
        target.mark = if (target.mark == null) target.cursor else null;
    }

    fn query(self: *const Editor) Query {
        return .init(self.query_field.text());
    }

    fn replacement(self: *const Editor) []const u8 {
        return self.with_field.text();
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

    /// After a replacement, Find starts again from here, since the old place may be gone.
    fn setOrigin(self: *Editor, target: *const Document) void {
        self.origin = .{ .cursor = target.cursor, .top = target.top, .left = target.left };
    }

    fn openField(self: *Editor, mode: Mode) void {
        const target = self.editable() orelse return;
        self.back_to = self.mode;
        self.mode = mode;
        self.setOrigin(target);
        self.line_field.setText("");
        target.buffer.seal();
        if (mode == .find and self.query_field.text().len > 0) self.search(target, target.cursor);
    }

    /// Enter in Replace: replaces the match at the cursor, then goes to the next one.
    fn replaceOne(self: *Editor, target: *Document) void {
        const current_query = self.query();
        if (current_query.text.len == 0) return;
        const at = target.cursor;
        if (current_query.matchesAt(target.bytes(), at)) {
            if (!self.replaceRange(target, .{ .from = at, .to = at + current_query.text.len }, self.replacement(), .other)) return;
        }
        if (current_query.next(target.bytes(), target.cursor)) |found| target.moveTo(found) else self.say("There are no more matches.", .{}, false);
        self.setOrigin(target);
    }

    /// Ctrl+A in Replace: every match, as one step for undo. The cursor stays on its text.
    fn replaceAll(self: *Editor, target: *Document) void {
        const current_query = self.query();
        if (current_query.text.len == 0) return;
        const with = self.replacement();
        const total = current_query.count(target.bytes());
        // An upper bound: matches may overlap, and then fewer are replaced.
        const growth = total * with.len -| total * current_query.text.len;
        if (total == 0) return self.say("There are no matches.", .{}, false);
        if (target.bytes().len + growth > text.max_bytes) return self.say("A file can't grow past 256 KiB.", .{}, true);
        const before = target.cursor;
        // Where the cursor's text is now, as the matches before it change length.
        var cursor = before;
        const all = target.bytes();
        const first = current_query.after(all, 0).?;
        // The text from the first match to the last, with the new words in it.
        var writer: std.Io.Writer = .fixed(&large_buffer);
        var from = first;
        var replaced: usize = 0;
        while (current_query.after(all, from)) |found| : (replaced += 1) {
            writer.writeAll(all[from..found]) catch unreachable;
            const now = first + writer.end;
            writer.writeAll(with) catch unreachable;
            from = found + current_query.text.len;
            if (from <= before) {
                cursor = before - from + now + with.len;
            } else if (found < before) cursor = now;
        }
        target.buffer.replace(.{
            .offset = first,
            .removed = from - first,
            .inserted = writer.buffered(),
            .cursor_before = before,
            .cursor_after = first + writer.end,
        }) catch unreachable;
        target.moveTo(cursor);
        target.mark = null;
        self.setOrigin(target);
        self.say("Replaced {d} match{s}.", .{ replaced, if (replaced == 1) "" else "es" }, false);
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
        const target = self.editable() orelse return;
        switch (event.key.character) {
            's' => _ = self.save(target),
            'z' => if (is_moving) self.undo(target),
            'y' => if (is_moving) self.redo(target),
            'f' => if (is_moving) self.openField(.find),
            'g' => if (is_moving) self.openField(.line),
            'm' => if (is_moving) toggleMark(target),
            'x' => if (is_moving) self.copy(target, true),
            'c' => if (is_moving) self.copy(target, false),
            'v' => if (is_moving) self.paste(target),
            'h' => switch (self.mode) {
                .find => self.mode = .replace,
                .replace => self.mode = .find,
                else => {},
            },
            'a' => if (self.mode == .replace) self.replaceAll(target),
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
            // A mark goes first, so that Esc takes back one thing at a time.
            if (self.editable()) |target| if (target.mark != null) {
                target.mark = null;
                return .none;
            };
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
            .character => |character| if (!event.alt) self.typeCharacter(target, character),
            .named => |named| switch (named) {
                .esc => {
                    self.mode = .view;
                    target.buffer.seal();
                },
                .space => self.insert(target, " ", .typing),
                .enter => self.newLine(target),
                .tab => self.indent(target),
                .backspace => erase(target, false),
                .delete => erase(target, true),
                else => _ = moveKey(target, named, self.rows()),
            },
        }
    }

    /// Keys of Find that the field didn't take: Enter goes to the next match, and Esc leaves.
    fn findKey(self: *Editor, event: kit.KeyEvent) void {
        const target = self.editable() orelse return;
        if (event.is(.enter)) {
            if (self.query_field.text().len > 0) self.search(target, target.cursor + 1);
        } else if (event.is(.esc)) {
            // On a match the cursor stays there, to edit it; without one it goes back.
            if (!self.query().matchesAt(target.bytes(), target.cursor)) self.returnToOrigin(target);
            self.mode = self.back_to;
        }
    }

    /// Keys of Replace that the field didn't take: Enter replaces one match and Down skips it.
    fn replaceKey(self: *Editor, event: kit.KeyEvent) void {
        const target = self.editable() orelse return;
        if (event.is(.enter)) {
            self.replaceOne(target);
        } else if (event.is(.down)) {
            if (self.query().next(target.bytes(), target.cursor + 1)) |found| target.moveTo(found);
        } else if (event.is(.esc)) self.mode = self.back_to;
    }

    fn lineKey(self: *Editor, event: kit.KeyEvent) void {
        const target = self.editable() orelse return;
        if (event.is(.esc)) {
            self.mode = self.back_to;
        } else if (event.is(.enter)) {
            const number = std.fmt.parseInt(usize, self.line_field.text(), 10) catch 0;
            if (number > 0) target.moveTo(text.startOfLine(target.bytes(), number - 1));
            self.mode = self.back_to;
        }
    }

    /// Go to line takes digits and the keys that edit them, and stays in English.
    fn isLineKey(event: kit.KeyEvent) bool {
        if (event.ctrl or event.alt) return false;
        return switch (event.key) {
            .character => |character| std.ascii.isDigit(character),
            .named => |named| named != .space,
        };
    }

    /// Gives a key to what types in the current mode: the input method of Edit or a field.
    /// Returns whether it took the key, so that the mode's own keys don't see it.
    fn typeKey(self: *Editor, event: kit.KeyEvent) bool {
        const target = self.editable() orelse return false;
        switch (self.mode) {
            .view => return false,
            .edit => switch (self.input.handleKey(event, text.max_bytes - target.bytes().len)) {
                .ignored => return false,
                .used => return true,
                .commit => |committed| {
                    self.insert(target, committed, .typing);
                    return true;
                },
            },
            .find => switch (self.query_field.handleKey(event)) {
                .ignored => return false,
                .used => return true,
                // Each change looks again from where Find started.
                .changed => {
                    self.search(target, self.origin.cursor);
                    return true;
                },
            },
            .replace => return self.with_field.handleKey(event) != .ignored,
            .line => return isLineKey(event) and self.line_field.handleKey(event) != .ignored,
        }
    }

    /// Puts the draft in place of the text, as one step that undo takes back. The cursor goes
    /// to the first line that differs.
    fn recover(self: *Editor, target: *Document) void {
        const folder = self.draftFolder() orelse return;
        const offered = target.draft orelse return;
        const read = drafts.read(self.io, folder, target.path(), offered.number, &large_buffer);
        if (read == null or !read.?.content.eql(offered.content)) {
            offered.release(self.io);
            target.draft = null;
            return self.say("The draft is gone.", .{}, true);
        }
        const draft = read.?;
        const recovered_text = draft.bytes;
        const same = std.mem.findDiff(u8, target.bytes(), recovered_text) orelse recovered_text.len;
        target.mark = null;
        if (!self.replaceRange(target, .{ .from = 0, .to = target.bytes().len }, recovered_text, .other)) return;
        // A save then asks when another program wrote the file while these edits were made.
        // Drafts of older versions don't say what the file had then.
        if (draft.base) |base| target.disk = base else if (draft.is_older) target.disk = .missing;
        target.moveTo(text.lineStart(target.bytes(), @min(same, recovered_text.len)));
        const others = drafts.find(self.io, folder, target.path(), target.bytes(), &large_buffer);
        const count = others.waiting + @intFromBool(others.newest != null);
        if (others.newest) |kept| kept.release(self.io);
        if (count == 0) return self.say("Recovered the unsaved edits.", .{}, false);
        self.say("Recovered. {d} more for the next start.", .{count}, false);
    }

    /// The question about a draft: Enter recovers it, Esc discards it, and Ctrl+Tab looks at
    /// the other documents first.
    fn answerOffer(self: *Editor, target: *Document, event: kit.KeyEvent) void {
        if (event.ctrl) {
            if (event.is(.tab)) self.nextDocument();
            return;
        }
        if (event.is(.enter)) {
            target.offer = false;
            self.recover(target);
        } else if (event.is(.esc)) {
            target.offer = false;
            self.removeDraft(target, target.path());
            self.say("Discarded the draft.", .{}, false);
            // Another Editor may have left one too.
            self.findDraft(target);
        } else return;
        // The next question, if there is one.
        if (self.firstOffer()) |index| self.current = index;
    }

    /// Starts the wait for the drafts after a change of any document.
    fn noteChanges(self: *Editor) void {
        var total: u64 = 0;
        for (self.documents[0..self.count]) |*each| total +%= each.buffer.changes;
        if (total == self.seen_changes) return;
        self.seen_changes = total;
        if (self.draftFolder() != null) self.draft_wait_ms = draft_delay_ms;
    }

    /// Whether Editor was opened for its example of the tour, and the result shows: Ctrl+C copied
    /// a line, and then Find found "square".
    fn exampleIsDone(self: *const Editor) bool {
        const example = kit.example.name() orelse return false;
        if (!std.mem.eql(u8, example, tour_example) or self.mode != .find or !self.line_was_copied) return false;
        const shown = &self.documents[self.current];
        return std.ascii.eqlIgnoreCase(self.query_field.text(), "square") and self.query().matchesAt(shown.bytes(), shown.cursor);
    }

    pub fn handleKey(self: *Editor, event: kit.KeyEvent) kit.Action {
        // What types takes releases too: its input method follows held keys.
        if (!event.down) {
            const waits = self.conflict != null or if (self.document()) |shown| shown.offer else false;
            if (!waits) _ = self.typeKey(event);
            return .none;
        }
        // A held Esc does one thing: it doesn't go on to discard unsaved changes.
        if (event.repeat and event.is(.esc)) return .none;
        self.message_len = 0;
        if (self.conflict != null) return self.answerConflict(event);
        if (self.document()) |shown| if (shown.offer) {
            self.answerOffer(shown, event);
            self.noteChanges();
            self.reveal();
            return .none;
        };
        if (self.warned) {
            self.warned = false;
            if (event.is(.esc) and !event.ctrl) {
                self.leave();
                return .quit;
            }
            // Save, and leave as the Esc that warned meant to.
            if (event.ctrl and event.key == .character and event.key.character == 's') return self.saveAndLeave();
        }
        var action: kit.Action = .none;
        if (self.typeKey(event)) {} else if (event.ctrl) {
            self.shortcut(event);
        } else switch (self.mode) {
            .view => action = self.viewKey(event),
            .edit => self.editKey(event),
            .find => self.findKey(event),
            .replace => self.replaceKey(event),
            .line => self.lineKey(event),
        }
        self.noteChanges();
        self.reveal();
        if (self.exampleIsDone()) kit.example.done();
        if (action == .quit) self.leave();
        return action;
    }

    pub fn tickInterval(self: *const Editor) ?u32 {
        return self.draft_wait_ms;
    }

    /// Leaving the front can end in the switcher closing Editor, so the draft is written at
    /// once instead of after the usual wait.
    pub fn focused(self: *Editor, on: bool) void {
        if (on) return;
        // An unfinished word can't wait for keys that go elsewhere.
        self.input.cancel();
        self.query_field.leave();
        self.with_field.leave();
        self.draft_wait_ms = null;
        self.writeDrafts(true);
    }

    pub fn tick(self: *Editor, elapsed_ms: u32) void {
        const wait = self.draft_wait_ms orelse return;
        if (elapsed_ms < wait) {
            self.draft_wait_ms = wait - elapsed_ms;
            return;
        }
        self.draft_wait_ms = null;
        self.writeDrafts(false);
    }

    /// The tabs of the documents: up to three, around the current one, each with a star
    /// while it has unsaved changes.
    fn tabs(self: *const Editor, ui: *kit.Ui) *kit.ui.Element {
        const shown = @min(self.count, max_tabs_shown);
        const first = @min(self.current -| 1, self.count - shown);
        const count: i32 = @intCast(shown);
        // Each tab gets an equal part of the width, less the gaps and its own padding.
        const part = @divTrunc(content_width - (count - 1) * kit.ui.Space.small.pixels(), count) - 2 * kit.ui.Space.medium.pixels();
        const cells: usize = @intCast(@divTrunc(part, kit.mono.advance));
        var labels: [max_tabs_shown][]const u8 = undefined;
        for (labels[0..shown], self.documents[first..][0..shown]) |*label, *tab| {
            var fit_buffer: [80]u8 = undefined;
            const star = if (tab.isModified()) " *" else "";
            const name = kit.fit(tab.name(), cells - star.len, .{}, &fit_buffer);
            label.* = ui.print("{s}{s}", .{ name, star });
        }
        return ui.tabs(&.{ .selected = self.current - first }, labels[0..shown], .{});
    }

    fn refusalNote(ui: *kit.Ui, refused: *const Document) *kit.ui.Element {
        var reason_buffer: [64]u8 = undefined;
        var path_buffer: [80]u8 = undefined;
        const room: usize = @intCast(@divTrunc(content_width, kit.mono.advance) - 2);
        return ui.column().padding(.medium).gap(.medium).children(.{
            ui.text("This file isn't open.").color(.highlight),
            ui.text(ui.keepBytes(refused.refusal.?.describe(&reason_buffer))).color(.name),
            ui.text(ui.keepBytes(kit.fit(refused.path(), room, .{ .keep = .end, .marker = "..." }, &path_buffer))),
        });
    }

    /// The question about a file that another program changed, with an answer on each row.
    fn conflictScreen(self: *const Editor, ui: *kit.Ui, question: *const Conflict) void {
        const shown = &self.documents[self.current];
        ui.title("Editor / Save");
        ui.hints(&.{ .{ .key = "Ent", .action = "Choose" }, .{ .key = "Esc", .action = "Go On Editing" } });
        ui.help(&.{.{ .key = "F/X", .action = "Select" }});
        var name_buffer: [80]u8 = undefined;
        var path_buffer: [max_path]u8 = undefined;
        var labels: [3][]const u8 = undefined;
        const answers = question.answers();
        for (labels[0..answers.len], answers) |*label, answer| label.* = switch (answer) {
            .keep_both => blk: {
                const beside = files.numbered(shown.path(), question.number.?, &path_buffer) orelse "";
                break :blk ui.print("Keep Both, Mine as {s}", .{kit.fit(std.fs.path.basename(beside), 14, .{ .keep = .end }, &name_buffer)});
            },
            .replace => "Replace It with Mine",
            .save_again => "Save It Again",
            .go_on => "Go On Editing",
        };
        const folder = std.fs.path.dirname(shown.path()) orelse ".";
        const label_width = 4 * kit.mono.advance;
        const room: usize = @intCast(@divTrunc(content_width - label_width, kit.mono.advance) - 4);
        ui.add(.{
            ui.column().paddingX(.small).paddingY(.medium).gap(.medium).children(.{
                ui.text(if (question.seen == .missing) "This file was deleted." else "Another program changed this file.").color(.name),
                ui.pair("Name", ui.keepBytes(shown.name()), .{ .label_width = label_width }),
                ui.pair("In", ui.keepBytes(kit.fit(folder, room, .{ .keep = .end, .marker = "..." }, &name_buffer)), .{ .label_width = label_width }),
            }),
            ui.list(&question.list, labels[0..answers.len], .{ .compact = true }),
        });
    }

    /// Marks the bytes of a line: the matches of Find and Replace, with the one at the cursor,
    /// and else the selection and the brackets that pair at the cursor.
    fn markLine(self: *const Editor, shown: *const Document, start: usize, length: usize) void {
        @memset(line_marks[0..length], .none);
        const all = shown.bytes();
        const cursor = shown.cursor;
        if (self.mode == .find or self.mode == .replace) {
            const current_query = self.query();
            for (0..length) |index| {
                if (!current_query.matchesAt(all, start + index)) continue;
                const mark: Mark = if (start + index == cursor) .current else .match;
                for (line_marks[index..@min(index + current_query.text.len, length)]) |*each| {
                    if (each.* != .current) each.* = mark;
                }
            }
            return;
        }
        if (matchingBrackets(all, cursor)) |pair| for (pair) |offset| {
            if (offset >= start and offset < start + length) line_marks[offset - start] = .bracket;
        };
        if (shown.selection()) |range| {
            const from = @max(range.from, start);
            const to = @min(range.to, start + length);
            if (from < to) @memset(line_marks[from - start .. to - start], .selected);
        }
    }

    /// The word being spelled in a line: it shows at this offset and takes these cells, and
    /// the text after it moves right to make room, as in a text field.
    const Spelling = struct { at: usize, cells: usize };

    /// Draws the visible part of a line, with the classes and marks of its characters.
    fn renderLine(canvas: *kit.Canvas, theme: *const kit.Theme, line: []const u8, x: i32, y: i32, left: usize, columns: usize, spelling: ?Spelling) void {
        var column: usize = 0;
        var index: usize = 0;
        while (index < line.len) : (index = text.next(line, index)) {
            const cells = text.width(line, index, column);
            defer column += cells;
            const shift = if (spelling) |word| (if (index >= word.at) word.cells else 0) else 0;
            const shown_column = column + shift;
            if (shown_column >= left + columns) break;
            if (shown_column + cells <= left) continue;
            const first = @max(shown_column, left);
            const cell_x = x + @as(i32, @intCast(first - left)) * kit.mono.advance;
            const shown_cells: i32 = @intCast(@min(shown_column + cells, left + columns) - first);
            const mark = line_marks[index];
            const is_strong = mark == .current or mark == .selected;
            if (mark != .none) canvas.fill(.{ .x = cell_x, .y = y, .w = shown_cells * kit.mono.advance, .h = row_height }, if (is_strong) theme.main else theme.wallpaper);
            const color = if (is_strong) theme.text_on_main else classColor(theme, line_classes[index]);
            // A character cut by an edge of the view draws only its mark.
            if (shown_column < left or shown_column + cells > left + columns or line[index] == '\t') continue;
            const length = text.next(line, index) - index;
            const code = text.codeAt(line, index) orelse 0;
            if (code >= ' ' and code != 0x7F) {
                kit.mono.draw(canvas, cell_x, y + 4, line[index..][0..length], color);
            } else {
                // A control character or a broken sequence shows as an empty box.
                canvas.stroke(.{ .x = cell_x + 1, .y = y + 3, .w = 6, .h = 10 }, 1, color);
            }
        }
    }

    fn renderCursor(self: *const Editor, canvas: *kit.Canvas, theme: *const kit.Theme, shown: *const Document, x: i32, y: i32) void {
        const column = shown.column() + self.spellingCells();
        if (column < shown.left) return;
        const cell_x = x + @as(i32, @intCast(column - shown.left)) * kit.mono.advance;
        switch (self.mode) {
            // After a word being spelled the bar starts in the next cell, clear of the word.
            .edit => canvas.fill(.{ .x = if (self.input.isComposing()) cell_x else cell_x - 1, .y = y + 1, .w = 2, .h = row_height - 2 }, theme.highlight),
            // A bracket above and below the character, as in the sketch.
            .view, .line => {
                canvas.fill(.{ .x = cell_x, .y = y + 1, .w = kit.mono.advance, .h = 1 }, theme.highlight);
                canvas.fill(.{ .x = cell_x, .y = y + row_height - 3, .w = kit.mono.advance, .h = 2 }, theme.highlight);
            },
            // The match at the cursor shows where it is.
            .find, .replace => {},
        }
    }

    /// The word being spelled, underlined at the cursor, and its candidates beside it. They
    /// cover the text, never move it.
    fn renderSpelling(self: *const Editor, canvas: *kit.Canvas, theme: *const kit.Theme, shown: *const Document, x: i32, y: i32) void {
        const column = shown.column();
        if (column < shown.left) return;
        const word = self.shownSpelling();
        const word_x = x + @as(i32, @intCast(column - shown.left)) * kit.mono.advance;
        kit.mono.draw(canvas, word_x, y + 4, word, theme.highlight);
        canvas.fill(.{ .x = word_x, .y = y + 4 + kit.mono.cap_height + 2, .w = kit.mono.measure(word), .h = 1 }, theme.highlight);
        self.input.drawCandidates(canvas, theme, word_x, y, y + row_height);
    }

    /// The text of the current document in its area: the line numbers, the cursor's line,
    /// the highlighted text and the cursor. The candidates of a word go on top, last.
    fn drawText(self: *const Editor, canvas: *kit.Canvas, area: kit.Rect, theme: *const kit.Theme) void {
        const shown = &self.documents[self.current];
        const all = shown.bytes();
        const line_count = text.lineCount(all);
        const x = area.x + textLeft(line_count);
        const columns = columnsFor(line_count);
        const visible_rows = self.rows();
        const cursor_line = text.lineOf(all, shown.cursor);
        const composing = self.mode == .edit and self.input.isComposing();
        var state: syntax.State = .{};
        var start: usize = 0;
        // The lines above the screen only carry the state, such as an open comment.
        for (0..shown.top) |_| {
            const end = text.lineEnd(all, start);
            syntax.highlight(shown.language, &state, all[start..end], null);
            start = @min(end + 1, all.len);
        }
        var cursor_y: i32 = area.y;
        for (0..visible_rows) |row| {
            const number = shown.top + row;
            if (number >= line_count) break;
            const end = text.lineEnd(all, start);
            const line = all[start..end];
            const y = area.y + @as(i32, @intCast(row)) * row_height;
            if (number == cursor_line) canvas.fill(.{ .x = area.x, .y = y, .w = area.w, .h = row_height }, theme.tile);
            var number_buffer: [12]u8 = undefined;
            const label = std.fmt.bufPrint(&number_buffer, "{d}", .{number + 1}) catch unreachable;
            kit.mono.drawRightAligned(canvas, x - 14, y + 4, label, theme.icon);
            syntax.highlight(shown.language, &state, line, &line_classes);
            self.markLine(shown, start, line.len);
            const spelling: ?Spelling = if (composing and number == cursor_line) .{ .at = shown.cursor - start, .cells = self.spellingCells() } else null;
            renderLine(canvas, theme, line, x, y, shown.left, columns, spelling);
            if (number == cursor_line) {
                self.renderCursor(canvas, theme, shown, x, y);
                cursor_y = y;
            }
            start = end + 1;
        }
        canvas.fill(.{ .x = x - 8, .y = area.y, .w = 1, .h = @as(i32, @intCast(visible_rows)) * row_height }, theme.wallpaper);
        if (composing) self.renderSpelling(canvas, theme, shown, x, cursor_y);
    }

    /// How many matches there are, and which one the cursor is on.
    fn matchCount(self: *const Editor, ui: *kit.Ui, shown: *const Document) ?[]const u8 {
        const current_query = self.query();
        if (current_query.text.len == 0) return null;
        const total = current_query.count(shown.bytes());
        if (total == 0) return "None";
        if (!current_query.matchesAt(shown.bytes(), shown.cursor)) return ui.print("{d}", .{total});
        return ui.print("{d} / {d}", .{ current_query.ordinal(shown.bytes(), shown.cursor), total });
    }

    /// A field with a note after it, such as the count of matches.
    fn fieldRow(ui: *kit.Ui, field: *kit.ui.Element, note: ?[]const u8) *kit.ui.Element {
        return ui.row().gap(.medium).alignment(.center).children(.{
            field,
            if (note) |shown| ui.text(shown).paddingRight(.small) else null,
        });
    }

    /// The find field as it shows while the replacement is typed: its query, without a cursor.
    fn quietField(ui: *kit.Ui, prompt: []const u8, typed: []const u8) *kit.ui.Element {
        return ui.row().height(kit.ui.field_height).grow().alignment(.center).paddingX(.medium).gap(.medium)
            .background(.tile).corners(.main).children(.{
            ui.text(prompt).color(.highlight),
            ui.text(typed).color(.name).grow().ellipsis(),
        });
    }

    /// The fields under the text in Find, Replace and Go to line.
    fn fields(self: *const Editor, ui: *kit.Ui, shown: *const Document) ?*kit.ui.Element {
        return switch (self.mode) {
            .view, .edit => null,
            .find => fieldRow(ui, ui.input(&self.query_field, "Find"), self.matchCount(ui, shown)),
            .replace => ui.column().gap(.px(kit.ui.screen_gap)).children(.{
                fieldRow(ui, quietField(ui, "Find", self.query_field.text()), self.matchCount(ui, shown)),
                ui.input(&self.with_field, "With"),
            }),
            .line => fieldRow(ui, ui.input(&self.line_field, "Line"), ui.print("of {d}", .{text.lineCount(shown.bytes())})),
        };
    }

    fn title(self: *const Editor, ui: *kit.Ui) []const u8 {
        const mode = self.mode.label();
        return switch (self.mode) {
            .view, .line => ui.print("Editor / {s}", .{mode}),
            .edit => ui.print("Editor / {s} {s}", .{ mode, self.input.language.label() }),
            .find => ui.print("Editor / {s} {s}", .{ mode, self.query_field.language().label() }),
            .replace => ui.print("Editor / {s} {s}", .{ mode, self.with_field.language().label() }),
        };
    }

    fn hints(self: *const Editor) []const kit.widgets.Hint {
        const shown: ?*const Document = if (self.count == 0) null else &self.documents[self.current];
        if (shown) |each| if (each.offer) return &.{
            .{ .key = "Ent", .action = "Recover" },
            .{ .key = "Esc", .action = "Discard" },
        };
        if (self.warned) return &.{
            .{ .key = "^S", .action = "Save" },
            .{ .key = "Esc", .action = "Discard" },
        };
        // While a word is spelled in Edit, its keys show.
        if (self.mode == .edit) if (self.input.hints()) |spelling| return spelling;
        const is_open = shown != null and shown.?.refusal == null;
        const is_marked = is_open and shown.?.mark != null;
        return switch (self.mode) {
            .view => if (is_marked) &.{
                .{ .key = "FXZC", .action = "Select" },
                .{ .key = "^C", .action = "Copy" },
                .{ .key = "Esc", .action = "Unmark" },
            } else if (is_open) &.{
                .{ .key = "FXZC", .action = "Move" },
                .{ .key = "Ent", .action = "Edit" },
                .{ .key = "Esc", .action = "Back" },
            } else if (self.count > 1) &.{
                .{ .key = "^Tab", .action = "Next File" },
                .{ .key = "Esc", .action = "Back" },
            } else &.{
                .{ .key = "Esc", .action = "Back" },
            },
            .edit => if (is_marked) &.{
                .{ .key = "^X", .action = "Cut" },
                .{ .key = "^C", .action = "Copy" },
                .{ .key = "^M", .action = "Unmark" },
                .{ .key = "Esc", .action = "View" },
            } else &.{
                .{ .key = "^S", .action = "Save" },
                .{ .key = "^Z", .action = "Undo" },
                .{ .key = "^M", .action = "Mark" },
                .{ .key = "Esc", .action = "View" },
            },
            .find => &.{
                .{ .key = "Ent", .action = "Next" },
                .{ .key = "^H", .action = "Replace" },
                .{ .key = "Esc", .action = "Back" },
            },
            .replace => &.{
                .{ .key = "Ent", .action = "Replace" },
                .{ .key = "^A", .action = "All" },
                .{ .key = "Esc", .action = "Back" },
            },
            .line => &.{
                .{ .key = "Ent", .action = "Go" },
                .{ .key = "Esc", .action = "Back" },
            },
        };
    }

    /// The keys that work besides those of the hint bar, for the help. A question, and a word
    /// being spelled, leave only their own.
    fn otherKeys(self: *const Editor, ui: *kit.Ui) void {
        const composing = self.input.isComposing() or self.query_field.isComposing() or self.with_field.isComposing();
        if (self.count == 0 or self.warned or composing) return;
        const shown = &self.documents[self.current];
        const next_file: kit.widgets.Hint = .{ .key = "Ctrl+Tab", .action = "Next File" };
        if (shown.offer and self.count > 1) ui.help(&.{next_file});
        if (shown.offer or shown.refusal != null) return;
        const is_marked = shown.mark != null;
        switch (self.mode) {
            .view => ui.help(if (is_marked) &.{
                .{ .key = "Ent", .action = "Edit" },
                .{ .key = "Ctrl+M", .action = "Unmark" },
                .{ .key = "Ctrl+X", .action = "Cut" },
                .{ .key = "Ctrl+S", .action = "Save" },
                .{ .key = "Ctrl+Z", .action = "Undo" },
            } else &.{
                .{ .key = "Ctrl+M", .action = "Mark" },
                .{ .key = "Ctrl+C", .action = "Copy the Line" },
                .{ .key = "Ctrl+X", .action = "Cut the Line" },
                .{ .key = "Ctrl+S", .action = "Save" },
                .{ .key = "Ctrl+Z", .action = "Undo" },
            }),
            .edit => ui.help(if (is_marked) &.{
                .{ .key = "Fn+FXZC", .action = "Select" },
                .{ .key = "Tab", .action = "Indent" },
                .{ .key = "Ctrl+S", .action = "Save" },
                .{ .key = "Ctrl+Z", .action = "Undo" },
                .{ .key = "Ctrl+Spc", .action = "Input Language" },
            } else &.{
                .{ .key = "Fn+FXZC", .action = "Move" },
                .{ .key = "Tab", .action = "Indent" },
                .{ .key = "Ctrl+C", .action = "Copy the Line" },
                .{ .key = "Ctrl+X", .action = "Cut the Line" },
                .{ .key = "Ctrl+Spc", .action = "Input Language" },
            }),
            .find => ui.help(&.{
                .{ .key = "Ctrl+S", .action = "Save" },
                .{ .key = "Ctrl+Spc", .action = "Input Language" },
            }),
            .replace => ui.help(&.{
                .{ .key = "Fn+X", .action = "Skip This Match" },
                .{ .key = "Ctrl+H", .action = "Back to Find" },
                .{ .key = "Ctrl+S", .action = "Save" },
                .{ .key = "Ctrl+Spc", .action = "Input Language" },
            }),
            .line => ui.help(&.{.{ .key = "Ctrl+S", .action = "Save" }}),
        }
        if (self.mode != .view and self.mode != .edit) return;
        ui.help(&.{
            .{ .key = "Ctrl+Y", .action = "Redo" },
            .{ .key = "Ctrl+V", .action = "Paste" },
            .{ .key = "Ctrl+F", .action = "Find" },
            .{ .key = "Ctrl+G", .action = "Go to a Line" },
            .{ .key = "Fn+L/M", .action = "Page Up or Down" },
        });
        if (self.count > 1) ui.help(&.{next_file});
    }

    /// What shows over the top: a question that waits, or how the last key went.
    fn notice(self: *const Editor, ui: *kit.Ui) ?[]const u8 {
        if (self.count > 0) {
            const shown = &self.documents[self.current];
            if (shown.offer) return ui.print("{s} Draft of {s}", .{ if (shown.offer_is_older) "Older" else "Unsaved", shown.name() });
        }
        if (self.warned) return "Unsaved Changes";
        if (self.message_len > 0) return self.message_buffer[0..self.message_len];
        return null;
    }

    pub fn view(self: *const Editor, ui: *kit.Ui) void {
        if (self.conflict) |*question| return self.conflictScreen(ui, question);
        ui.title(self.title(ui));
        ui.hints(self.hints());
        self.otherKeys(ui);
        if (self.notice(ui)) |message| ui.notification(message);
        if (self.count == 0) return ui.add(ui.emptyState("No file is open.", .{}));
        if (self.count > max_tabs_shown) ui.pages(self.count, self.current);
        const shown = &self.documents[self.current];
        if (shown.refusal != null) return ui.add(.{ self.tabs(ui), refusalNote(ui, shown) });
        ui.add(.{
            self.tabs(ui),
            ui.paint(self, drawText).grow(),
            self.fields(ui, shown),
        });
    }

    /// The whole frame, for the snapshots, which draw Editor outside the runtime.
    pub fn render(self: *const Editor, canvas: *kit.Canvas, context: kit.Context) void {
        kit.ui.draw(self, canvas, context);
    }

    /// The code in the pictures of docs/3-changing-qubix-os/4-apps/21-editor.md.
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
    /// for "square" and stands on the match in line 5, and Replace replaces it with "cube".
    /// Call it on an editor after init.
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
        if (mode == .find or mode == .replace) {
            self.query_field.setText("square");
            self.openField(.find);
            self.search(shown, line_five);
        }
        if (mode == .replace) {
            self.with_field.setText("cube");
            self.mode = .replace;
        }
        if (mode == .line) self.openField(.line);
        self.reveal();
    }

    /// Shows notes.md with a whole sentence being spelled at its end, and the words that Rime
    /// finds for it. Call it on an editor after init.
    pub fn showSentence(self: *Editor) void {
        self.showExample(.edit);
        self.current = 1;
        const shown = &self.documents[1];
        shown.moveTo(shown.bytes().len);
        self.input.showWords("yinweixiayusuoyiwomenmeiyouquxuexiaozhinengzaijiakanshu", &.{
            "因为下雨所以我们没有去学校只能在家看书",
            "因为",
            "因",
            "音",
            "阴",
            "印",
        });
        self.reveal();
    }

    /// Shows the example in View with more to see: "square(12)" selected in line 5, the cursor
    /// on the bracket that opens line 1's body with the one in line 3 marked, the question
    /// about a draft, or the one about a file that changed. Call it on an editor after init.
    pub fn showScene(self: *Editor, scene: Scene) void {
        self.showExample(.view);
        const shown = &self.documents[0];
        const all = shown.bytes();
        switch (scene) {
            .selection => {
                const line_five = text.startOfLine(all, 4);
                const from = line_five + std.mem.find(u8, all[line_five..], "square").?;
                shown.mark = from;
                shown.moveTo(from + "square(12)".len);
            },
            .brackets => shown.moveTo(std.mem.findScalar(u8, all, '{').?),
            .recovery => {
                shown.offer = true;
                shown.moveTo(0);
            },
            .conflict => self.conflict = .{ .seen = .{ .bytes = .{ .size = 0, .hash = 0 } }, .number = 2 },
        }
        self.reveal();
    }
};

var test_editor: Editor = undefined;
var probe: Editor = undefined;
var recovered: Editor = undefined;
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
    try std.testing.expectEqualStrings("Can't save main.zig: no such folder.", editor.message_buffer[0..editor.message_len]);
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
        try expectCursor(editor, 4, if (mode == .find or mode == .replace) 13 else 24);
        renderAll(editor);
    }
}

test "the end of a spelling longer than a line stays in view" {
    const editor = &test_editor;
    editor.init(std.testing.io);
    editor.showSentence();
    const columns = columnsFor(text.lineCount(editor.document().?.bytes()));
    try std.testing.expect(editor.input.spelling().len >= columns);
    try std.testing.expect(std.mem.endsWith(u8, editor.shownSpelling(), "kanshu"));
    // The letters and the cursor after them, in a short line and at the end of a long one.
    for (0..3) |_| {
        const shown = editor.document().?;
        try std.testing.expect(shown.column() - shown.left + editor.shownSpelling().len < columns);
        renderBoth(editor);
        editor.insert(shown, "a longer line than fits on the screen, ", .typing);
        editor.reveal();
    }
}

/// The rules that hold after every key: the cursor is at the start of a character in the
/// text, and on the screen, and a mark is in the text.
fn expectRules(editor: *Editor) !void {
    const shown = editor.document().?;
    const all = shown.bytes();
    try std.testing.expect(shown.cursor <= all.len);
    if (shown.mark) |mark| try std.testing.expect(mark <= all.len);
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
    // The copy leaves the drafts on the disk alone.
    probe.draft_folder_len = 0;
    // Each Esc is let go before the next: a held one belongs to a word it cancelled.
    for (0..8) |_| {
        if (press(&probe, .esc) == .quit) return;
        _ = probe.handleKey(.{ .key = .{ .named = .esc }, .down = false });
    }
    return error.EscDoesNotLeadOut;
}

test "random keys keep the cursor in the text and on the screen, drafts recover, and undo returns the original" {
    var directory = std.testing.tmpDir(.{});
    defer directory.cleanup();
    const editor = try startExample(&directory);
    var drafts_buffer: [256]u8 = undefined;
    const draft_folder = try testPath(&directory, "drafts", &drafts_buffer);
    editor.keepDrafts(draft_folder);
    // A third document with characters of several bytes, tabs and an invalid byte.
    const mixed = "caf\xC3\xA9\n\tindented\n\xE4\xB8\xAD\xE6\x96\x87 and \xFF\n";
    var path_buffer: [256]u8 = undefined;
    editor.openText(try testPath(&directory, "mixed.txt", &path_buffer), mixed);
    const originals = [_][]const u8{ Editor.example_code, Editor.example_notes, mixed };
    const theme = kit.BuiltInTheme.default.load();
    const context: kit.Context = .{ .theme = &theme, .status = .{} };
    var prng: std.Random.DefaultPrng = .init(0xed17);
    const random = prng.random();
    const characters = "fxzcaeq09 ;{}()[]\"'#/*-+";
    const named = [_]kit.NamedKey{ .enter, .esc, .tab, .space, .backspace, .delete, .up, .down, .left, .right, .home, .end, .pgup, .pgdn };
    const shortcuts = "szyfgmxcvha";
    for (0..6000) |step| {
        const choice = random.uintLessThan(u8, 24);
        const event: kit.KeyEvent = if (choice < 10)
            .{ .key = .{ .character = characters[random.uintLessThan(usize, characters.len)] }, .down = true }
        else if (choice < 18)
            .{ .key = .{ .named = named[random.uintLessThan(usize, named.len)] }, .down = true }
        else if (choice == 18)
            .{ .key = .{ .named = .tab }, .down = true, .ctrl = true }
        else if (choice == 19)
            // Switches between English and Pinyin, so that words are spelled and chosen too.
            .{ .key = .{ .named = .space }, .down = true, .ctrl = true }
        else
            .{ .key = .{ .character = shortcuts[random.uintLessThan(usize, shortcuts.len)] }, .down = true, .ctrl = true };
        // Quitting leaves the state as it is, so the keys go on.
        _ = editor.handleKey(event);
        try expectRules(editor);
        if (random.uintLessThan(u8, 20) == 0) editor.tick(random.uintLessThan(u32, draft_delay_ms + 1));
        if (step % 10 == 0) editor.render(&test_canvas, context);
        if (step % 100 == 0) try expectEscLeadsOut(editor);
    }
    // A crash now: the next start recovers each unsaved document as it was.
    editor.tick(draft_delay_ms);
    crash(editor);
    defer crash(&recovered);
    recovered.init(std.testing.io);
    recovered.keepDrafts(draft_folder);
    for (editor.documents[0..editor.count]) |*each| recovered.open(each.path());
    var recoveries: usize = 0;
    for (editor.documents[0..editor.count], recovered.documents[0..recovered.count], 0..) |*before, *after, index| {
        recovered.current = index;
        if (std.mem.eql(u8, before.bytes(), after.bytes())) {
            try std.testing.expect(!after.offer);
            continue;
        }
        try std.testing.expect(after.offer);
        _ = press(&recovered, .enter);
        try std.testing.expectEqualStrings(before.bytes(), after.bytes());
        recoveries += 1;
    }
    try std.testing.expect(recoveries > 0);
    var checked: usize = 0;
    for (editor.documents[0..editor.count], originals) |*each, original| {
        if (each.buffer.dropped) continue;
        while (each.buffer.undo()) |_| {}
        try std.testing.expectEqualStrings(original, each.bytes());
        checked += 1;
    }
    try std.testing.expectEqual(originals.len, checked);
}

/// A temporary folder's path for drafts and the file main.zig with some text, opened in a
/// fresh editor that keeps drafts.
fn startWithFile(editor: *Editor, directory: *const std.testing.TmpDir, content: []const u8, paths: *[2][256]u8) ![2][]const u8 {
    try directory.dir.writeFile(std.testing.io, .{ .sub_path = "main.zig", .data = content });
    const file_path = try testPath(directory, "main.zig", &paths[0]);
    const draft_folder = try testPath(directory, "drafts", &paths[1]);
    editor.init(std.testing.io);
    editor.keepDrafts(draft_folder);
    editor.open(file_path);
    return .{ file_path, draft_folder };
}

/// As if the program was stopped: its drafts stay on the disk, and nobody has them any more.
fn crash(editor: *Editor) void {
    for (editor.documents[0..editor.count]) |*each| {
        if (each.draft) |kept| kept.release(editor.io);
        each.draft = null;
    }
    editor.draft_folder_len = 0;
}

/// Opens a file in a fresh editor that keeps drafts.
fn startAgain(editor: *Editor, draft_folder: []const u8, file_path: []const u8) void {
    editor.init(std.testing.io);
    editor.keepDrafts(draft_folder);
    editor.open(file_path);
}

/// The full path of a test's file, after which its drafts are named.
fn absoluteOf(file_path: []const u8) ![]const u8 {
    const full = struct {
        var buffer: [max_path]u8 = undefined;
    };
    var here: [max_path]u8 = undefined;
    const length = try std.process.currentPath(std.testing.io, &here);
    return std.fmt.bufPrint(&full.buffer, "{s}/{s}", .{ here[0..length], file_path });
}

/// The draft of a file as it is on the disk, newer or not.
fn draftOf(draft_folder: []const u8, file_path: []const u8) ?[]const u8 {
    const found = struct {
        var bytes: [drafts.max_draft]u8 = undefined;
    };
    const io = std.testing.io;
    // Each test has its own folder, with at most this one draft.
    _ = file_path;
    var draft_path: [512]u8 = undefined;
    var folder = std.Io.Dir.cwd().openDir(io, draft_folder, .{ .iterate = true }) catch return null;
    defer folder.close(io);
    var entries = folder.iterate();
    const entry = (entries.next(io) catch return null) orelse return null;
    const path = std.fmt.bufPrint(&draft_path, "{s}/{s}", .{ draft_folder, entry.name }) catch return null;
    const content = std.Io.Dir.cwd().readFile(io, path, &found.bytes) catch return null;
    // The header has three lines: what it is, the file, and the file's time and size.
    var after_header: usize = 0;
    for (0..3) |_| after_header = std.mem.findScalarPos(u8, content, after_header, '\n').? + 1;
    return content[after_header..];
}

test "Ctrl+H replaces the match at the cursor and goes to the next, and undo takes it back" {
    var directory = std.testing.tmpDir(.{});
    defer directory.cleanup();
    const editor = try startExample(&directory);
    _ = pressCtrl(editor, 'f');
    typeKeys(editor, "square");
    _ = pressCtrl(editor, 'h');
    try std.testing.expectEqual(Mode.replace, editor.mode);
    typeKeys(editor, "cube");
    renderAll(editor);
    _ = press(editor, .enter);
    try std.testing.expectEqualStrings("fn cube(x: i32) i32 {", lineText(editor, 0));
    try expectCursor(editor, 4, 13);
    // Down skips a match.
    _ = press(editor, .down);
    try expectCursor(editor, 5, 11);
    _ = press(editor, .enter);
    try std.testing.expectEqualStrings("// area in cube units", lineText(editor, 5));
    try expectCursor(editor, 4, 13);
    // Ctrl+H goes back to the query; Esc leaves with the cursor on the match.
    _ = pressCtrl(editor, 'h');
    try std.testing.expectEqual(Mode.find, editor.mode);
    _ = press(editor, .esc);
    try std.testing.expectEqual(Mode.view, editor.mode);
    try expectCursor(editor, 4, 13);
    _ = pressCtrl(editor, 'z');
    _ = pressCtrl(editor, 'z');
    try std.testing.expectEqualStrings(Editor.example_code, editor.document().?.bytes());
}

test "Ctrl+A replaces every match as one step, and the cursor keeps its text" {
    var directory = std.testing.tmpDir(.{});
    defer directory.cleanup();
    const editor = try startExample(&directory);
    _ = pressCtrl(editor, 'g');
    typeKeys(editor, "6");
    _ = press(editor, .enter);
    _ = pressCtrl(editor, 'f');
    typeKeys(editor, "square");
    try expectCursor(editor, 5, 11);
    _ = pressCtrl(editor, 'h');
    typeKeys(editor, "cube");
    _ = pressCtrl(editor, 'a');
    try std.testing.expectEqualStrings("Replaced 3 matches.", editor.message_buffer[0..editor.message_len]);
    try std.testing.expectEqualStrings("fn cube(x: i32) i32 {", lineText(editor, 0));
    try std.testing.expectEqualStrings("const area = cube(12);", lineText(editor, 4));
    try expectCursor(editor, 5, 11);
    renderAll(editor);
    _ = press(editor, .esc);
    _ = pressCtrl(editor, 'z');
    try std.testing.expectEqualStrings(Editor.example_code, editor.document().?.bytes());
    _ = pressCtrl(editor, 'y');
    try std.testing.expectEqual(3, std.mem.count(u8, editor.document().?.bytes(), "cube"));
    // Nothing to replace says so.
    _ = pressCtrl(editor, 'f');
    for (0..6) |_| _ = press(editor, .backspace);
    typeKeys(editor, "cone");
    _ = pressCtrl(editor, 'h');
    _ = pressCtrl(editor, 'a');
    try std.testing.expectEqualStrings("There are no matches.", editor.message_buffer[0..editor.message_len]);
}

fn repeated(comptime part: []const u8, comptime count: usize) []const u8 {
    const parts: [count][part.len]u8 = comptime @splat(part[0..part.len].*);
    return std.mem.sliceAsBytes(&parts);
}

test "Replace all and Tab over more lines than the history has steps are one step each" {
    const editor = &test_editor;
    editor.init(std.testing.io);
    const original = comptime repeated("ab\n", 2000);
    editor.openText("many.txt", original);
    _ = pressCtrl(editor, 'f');
    typeKeys(editor, "a");
    _ = pressCtrl(editor, 'h');
    typeKeys(editor, "xyz");
    _ = pressCtrl(editor, 'a');
    try std.testing.expectEqualStrings(comptime repeated("xyzb\n", 2000), editor.document().?.bytes());
    _ = press(editor, .esc);
    _ = pressCtrl(editor, 'z');
    try std.testing.expectEqualStrings(original, editor.document().?.bytes());
    try std.testing.expect(!editor.document().?.isModified());
    // The whole text selected, from its end to its start.
    editor.document().?.moveTo(original.len);
    _ = pressCtrl(editor, 'm');
    editor.document().?.moveTo(0);
    _ = press(editor, .enter);
    _ = press(editor, .tab);
    try std.testing.expectEqualStrings(comptime repeated("    ab\n", 2000), editor.document().?.bytes());
    _ = pressCtrl(editor, 'z');
    try std.testing.expectEqualStrings(original, editor.document().?.bytes());
}

test "a held Esc warns about unsaved changes and doesn't discard them" {
    var directory = std.testing.tmpDir(.{});
    defer directory.cleanup();
    const editor = try startExample(&directory);
    _ = press(editor, .enter);
    typeKeys(editor, "a");
    _ = press(editor, .esc);
    _ = press(editor, .esc);
    for (0..3) |_| try std.testing.expectEqual(kit.Action.none, editor.handleKey(.{ .key = .{ .named = .esc }, .down = true, .repeat = true }));
    try std.testing.expect(editor.warned);
}

test "a long name in a message leaves room for the reason" {
    const editor = &test_editor;
    for ([_][]const u8{ "missing/" ++ comptime repeated("long-name-", 8), "missing/" ++ comptime repeated("\u{957f}\u{540d}\u{5b57}", 12) }) |path| {
        editor.init(std.testing.io);
        editor.openText(path, "x");
        _ = pressCtrl(editor, 's');
        const message = editor.message_buffer[0..editor.message_len];
        try std.testing.expect(std.mem.endsWith(u8, message, "~: no such folder."));
        try std.testing.expect(kit.cells(message) <= message_cells);
    }
}

test "Ctrl+M marks, moving selects, and the clipboard works between documents" {
    var directory = std.testing.tmpDir(.{});
    defer directory.cleanup();
    const editor = try startExample(&directory);
    typeKeys(editor, "xxxx");
    for (0..13) |_| typeKeys(editor, "c");
    _ = pressCtrl(editor, 'm');
    for (0..10) |_| typeKeys(editor, "c");
    const shown = editor.document().?;
    const range = shown.selection().?;
    try std.testing.expectEqualStrings("square(12)", shown.bytes()[range.from..range.to]);
    renderAll(editor);
    _ = pressCtrl(editor, 'c');
    try std.testing.expectEqual(null, shown.mark);
    // Paste into the other document, at the end of its last line.
    _ = editor.handleKey(.{ .key = .{ .named = .tab }, .down = true, .ctrl = true });
    typeKeys(editor, "xx");
    _ = press(editor, .end);
    _ = pressCtrl(editor, 'v');
    try std.testing.expectEqualStrings("- Try `Ctrl+F` to find text.square(12)", lineText(editor, 2));
    // Cut a selection in Edit; typing then replaces another.
    _ = press(editor, .enter);
    _ = press(editor, .home);
    _ = pressCtrl(editor, 'm');
    for (0..6) |_| _ = press(editor, .right);
    renderAll(editor);
    _ = pressCtrl(editor, 'x');
    try std.testing.expectEqualStrings("`Ctrl+F` to find text.square(12)", lineText(editor, 2));
    _ = pressCtrl(editor, 'm');
    for (0..8) |_| _ = press(editor, .right);
    typeKeys(editor, "F");
    try std.testing.expectEqualStrings("F to find text.square(12)", lineText(editor, 2));
    // Backspace removes a selection.
    _ = pressCtrl(editor, 'm');
    _ = press(editor, .end);
    _ = press(editor, .backspace);
    try std.testing.expectEqualStrings("F", lineText(editor, 2));
    for (0..4) |_| _ = pressCtrl(editor, 'z');
    try std.testing.expectEqualStrings(Editor.example_notes, editor.document().?.bytes());
    // Esc takes back a mark before it leaves View.
    _ = press(editor, .esc);
    _ = pressCtrl(editor, 'm');
    try std.testing.expectEqual(kit.Action.none, press(editor, .esc));
    try std.testing.expectEqual(null, editor.document().?.mark);
}

test "without a selection, Ctrl+X and Ctrl+C take the whole line, which pastes above" {
    var directory = std.testing.tmpDir(.{});
    defer directory.cleanup();
    const editor = try startExample(&directory);
    typeKeys(editor, "xc");
    _ = pressCtrl(editor, 'c');
    try std.testing.expectEqualStrings("Copied the line.", editor.message_buffer[0..editor.message_len]);
    typeKeys(editor, "xx");
    _ = pressCtrl(editor, 'v');
    try std.testing.expectEqualStrings("    return x * x;", lineText(editor, 3));
    try std.testing.expectEqualStrings("", lineText(editor, 4));
    try expectCursor(editor, 4, 0);
    _ = pressCtrl(editor, 'x');
    try std.testing.expectEqualStrings("const area = square(12);", lineText(editor, 4));
    // The last line without a line break goes whole, with the break before it.
    _ = pressCtrl(editor, 'g');
    typeKeys(editor, "99");
    _ = press(editor, .enter);
    _ = pressCtrl(editor, 'x');
    _ = pressCtrl(editor, 'z');
    _ = pressCtrl(editor, 'z');
    _ = pressCtrl(editor, 'z');
    try std.testing.expectEqualStrings(Editor.example_code, editor.document().?.bytes());
    // An empty clipboard says so.
    editor.copied_len = 0;
    _ = pressCtrl(editor, 'v');
    try std.testing.expectEqualStrings("The clipboard is empty.", editor.message_buffer[0..editor.message_len]);
}

test "Tab indents each selected line as one step, and the lines stay selected" {
    var directory = std.testing.tmpDir(.{});
    defer directory.cleanup();
    const editor = try startExample(&directory);
    _ = press(editor, .enter);
    _ = pressCtrl(editor, 'm');
    _ = press(editor, .down);
    _ = press(editor, .right);
    _ = press(editor, .tab);
    try std.testing.expectEqualStrings("    fn square(x: i32) i32 {", lineText(editor, 0));
    try std.testing.expectEqualStrings("        return x * x;", lineText(editor, 1));
    try std.testing.expectEqualStrings("}", lineText(editor, 2));
    const shown = editor.document().?;
    try std.testing.expectEqual(4, shown.selection().?.from);
    // A selection that ends at the start of a line leaves that line.
    _ = press(editor, .home);
    _ = press(editor, .tab);
    try std.testing.expectEqualStrings("        fn square(x: i32) i32 {", lineText(editor, 0));
    try std.testing.expectEqualStrings("        return x * x;", lineText(editor, 1));
    _ = pressCtrl(editor, 'z');
    _ = pressCtrl(editor, 'z');
    try std.testing.expectEqualStrings(Editor.example_code, editor.document().?.bytes());
}

test "the bracket at the cursor, or before it, pairs with its partner" {
    const code = "f(a[1], {b});";
    try std.testing.expectEqual([2]usize{ 1, 11 }, matchingBrackets(code, 1).?);
    try std.testing.expectEqual([2]usize{ 3, 5 }, matchingBrackets(code, 3).?);
    try std.testing.expectEqual([2]usize{ 5, 3 }, matchingBrackets(code, 6).?);
    try std.testing.expectEqual([2]usize{ 11, 1 }, matchingBrackets(code, 12).?);
    try std.testing.expectEqual([2]usize{ 8, 10 }, matchingBrackets(code, 9).?);
    try std.testing.expectEqual(null, matchingBrackets(code, 0));
    try std.testing.expectEqual(null, matchingBrackets("(()", 0));
    try std.testing.expectEqual(null, matchingBrackets("", 0));
    for (std.enums.values(Scene)) |scene| {
        test_editor.init(std.testing.io);
        test_editor.showScene(scene);
        renderAll(&test_editor);
    }
    // The cursor stands on the { of line 1, whose partner starts line 3.
    test_editor.init(std.testing.io);
    test_editor.showScene(.brackets);
    const example = test_editor.documents[0].bytes();
    try std.testing.expectEqual([2]usize{ 22, text.startOfLine(example, 2) }, matchingBrackets(example, test_editor.documents[0].cursor).?);
}

test "a draft is written a few seconds after the last change, and a save deletes it" {
    var directory = std.testing.tmpDir(.{});
    defer directory.cleanup();
    const editor = &test_editor;
    var paths: [2][256]u8 = undefined;
    const file_path, const draft_folder = try startWithFile(editor, &directory, "one\n", &paths);
    try std.testing.expectEqual(null, editor.tickInterval());
    _ = press(editor, .enter);
    typeKeys(editor, "a");
    try std.testing.expectEqual(draft_delay_ms, editor.tickInterval().?);
    editor.tick(1000);
    try std.testing.expectEqual(null, draftOf(draft_folder, file_path));
    typeKeys(editor, "b");
    try std.testing.expectEqual(draft_delay_ms, editor.tickInterval().?);
    editor.tick(draft_delay_ms);
    try std.testing.expectEqualStrings("abone\n", draftOf(draft_folder, file_path).?);
    try std.testing.expectEqual(null, editor.tickInterval());
    // Moving changes nothing, so it needs no draft.
    _ = press(editor, .left);
    try std.testing.expectEqual(null, editor.tickInterval());
    _ = pressCtrl(editor, 's');
    try std.testing.expectEqual(null, draftOf(draft_folder, file_path));
    // Undo back to the saved text deletes the new draft too.
    typeKeys(editor, "c");
    editor.tick(draft_delay_ms);
    try std.testing.expect(draftOf(draft_folder, file_path) != null);
    _ = pressCtrl(editor, 'z');
    editor.tick(draft_delay_ms);
    try std.testing.expectEqual(null, draftOf(draft_folder, file_path));
}

test "after a crash, the next start offers the draft; Enter recovers it as one step" {
    var directory = std.testing.tmpDir(.{});
    defer directory.cleanup();
    const editor = &test_editor;
    var paths: [2][256]u8 = undefined;
    const file_path, const draft_folder = try startWithFile(editor, &directory, "one\ntwo\nthree\n", &paths);
    typeKeys(editor, "x");
    _ = press(editor, .enter);
    _ = press(editor, .end);
    typeKeys(editor, "!");
    editor.tick(draft_delay_ms);

    crash(editor);
    startAgain(&recovered, draft_folder, file_path);
    defer crash(&recovered);
    try std.testing.expectEqual(0, recovered.firstOffer().?);
    renderAll(&recovered);
    // Other keys wait for the answer.
    typeKeys(&recovered, "x");
    _ = pressCtrl(&recovered, 's');
    try std.testing.expect(recovered.document().?.offer);
    try std.testing.expectEqual(kit.Action.none, press(&recovered, .enter));
    try std.testing.expectEqualStrings("one\ntwo!\nthree\n", recovered.document().?.bytes());
    try std.testing.expect(recovered.document().?.isModified());
    try expectCursor(&recovered, 1, 0);
    _ = pressCtrl(&recovered, 'z');
    try std.testing.expectEqualStrings("one\ntwo\nthree\n", recovered.document().?.bytes());
}

test "Esc discards the draft, and one from before a save is offered as an older one" {
    const io = std.testing.io;
    var directory = std.testing.tmpDir(.{});
    defer directory.cleanup();
    const editor = &test_editor;
    var paths: [2][256]u8 = undefined;
    const file_path, const draft_folder = try startWithFile(editor, &directory, "one\n", &paths);
    _ = press(editor, .enter);
    typeKeys(editor, "a");
    editor.tick(draft_delay_ms);
    crash(editor);

    startAgain(&recovered, draft_folder, file_path);
    _ = press(&recovered, .esc);
    try std.testing.expect(!recovered.document().?.offer);
    try std.testing.expectEqualStrings("one\n", recovered.document().?.bytes());
    try std.testing.expectEqual(null, draftOf(draft_folder, file_path));

    // Another program saves the file after the draft. The draft without a base is of an older version.
    for ([_]?files.Content{ .of("one\n"), null }) |base| {
        try directory.dir.writeFile(io, .{ .sub_path = "main.zig", .data = "one\n" });
        (try drafts.write(io, draft_folder, file_path, "older draft", base, null)).release(io);
        try directory.dir.writeFile(io, .{ .sub_path = "main.zig", .data = "newer file" });
        startAgain(&recovered, draft_folder, file_path);
        try std.testing.expect(recovered.document().?.offer_is_older);
        renderAll(&recovered);
        _ = press(&recovered, .enter);
        try std.testing.expectEqualStrings("older draft", recovered.document().?.bytes());
        // Saving it doesn't replace what came later without a question.
        _ = pressCtrl(&recovered, 's');
        try std.testing.expect(recovered.conflict != null);
        try expectFile(&directory, "main.zig", "newer file");
        recovered.conflict = null;
        recovered.leave();
        try std.testing.expectEqual(null, draftOf(draft_folder, file_path));
    }

    // One with the file's text has nothing to recover.
    if (!drafts.can_lock) return;
    (try drafts.write(io, draft_folder, file_path, "newer file", null, null)).release(io);
    startAgain(&recovered, draft_folder, file_path);
    try std.testing.expectEqual(null, recovered.firstOffer());
    try std.testing.expectEqual(null, draftOf(draft_folder, file_path));
}

test "with several drafts of a file, the answers name each that is left" {
    if (!drafts.can_lock) return error.SkipZigTest;
    const io = std.testing.io;
    var directory = std.testing.tmpDir(.{});
    defer directory.cleanup();
    var paths: [2][256]u8 = undefined;
    const file_path, const draft_folder = try startWithFile(&test_editor, &directory, "one\n", &paths);
    var kept: [3]drafts.Kept = undefined;
    for (&kept, [_][]const u8{ "first", "second", "third" }) |*each, bytes| {
        each.* = try drafts.write(io, draft_folder, file_path, bytes, null, null);
        io.sleep(.fromMilliseconds(20), .awake) catch {};
    }
    for (kept) |each| each.release(io);
    startAgain(&test_editor, draft_folder, file_path);
    defer crash(&test_editor);
    // Discarding goes on to the next one, and recovering says that there is another.
    _ = press(&test_editor, .esc);
    try std.testing.expect(test_editor.document().?.offer);
    _ = press(&test_editor, .enter);
    try std.testing.expectEqualStrings("second", test_editor.document().?.bytes());
    try std.testing.expectEqualStrings("Recovered. 1 more for the next start.", test_editor.message_buffer[0..test_editor.message_len]);
}

test "the draft of a second Editor survives whatever the first does, and is offered once the second ended" {
    if (!drafts.can_lock) return error.SkipZigTest;
    const io = std.testing.io;
    for ([_]enum { esc, undo, discard, save, after_draft }{ .esc, .undo, .discard, .save, .after_draft }) |first_does| {
        var directory = std.testing.tmpDir(.{});
        defer directory.cleanup();
        const first = &test_editor;
        var paths: [2][256]u8 = undefined;
        const file_path, const draft_folder = try startWithFile(first, &directory, "one\n", &paths);
        const second = &recovered;
        startAgain(second, draft_folder, file_path);
        if (first_does == .after_draft) {
            // The first has a draft of its own already.
            _ = press(first, .enter);
            typeKeys(first, "mine");
            first.focused(false);
        }
        _ = press(second, .enter);
        typeKeys(second, "word");
        second.focused(false);
        const kept = second.document().?.draft.?;
        switch (first_does) {
            .esc => try std.testing.expectEqual(kit.Action.quit, press(first, .esc)),
            .undo => {
                _ = press(first, .enter);
                typeKeys(first, "a");
                _ = pressCtrl(first, 'z');
                first.tick(draft_delay_ms);
            },
            .discard => {
                _ = press(first, .enter);
                typeKeys(first, "a");
                first.tick(draft_delay_ms);
                _ = press(first, .esc);
                _ = press(first, .esc);
                try std.testing.expectEqual(kit.Action.quit, press(first, .esc));
            },
            .save, .after_draft => {
                if (first_does == .save) _ = press(first, .enter);
                // After the first save the draft of the second is older than the file.
                for (0..2) |_| {
                    typeKeys(first, "a");
                    _ = pressCtrl(first, 's');
                    try std.testing.expect(!first.anyModified());
                    typeKeys(first, "b");
                    first.tick(draft_delay_ms);
                    try std.testing.expect(kept.number != first.document().?.draft.?.number);
                }
                _ = pressCtrl(first, 's');
            },
        }
        try std.testing.expect(drafts.isThere(io, draft_folder, file_path, kept));
        crash(first);
        // While the second runs, its text is named and not offered.
        startAgain(first, draft_folder, file_path);
        try std.testing.expect(!first.document().?.offer);
        try std.testing.expectEqualStrings("Another Editor has unsaved changes.", first.message_buffer[0..first.message_len]);
        crash(second);
        startAgain(first, draft_folder, file_path);
        defer crash(first);
        try std.testing.expect(first.document().?.offer);
        try std.testing.expectEqual(first_does == .save or first_does == .after_draft, first.document().?.offer_is_older);
        _ = press(first, .enter);
        try std.testing.expectEqualStrings("wordone\n", first.document().?.bytes());
    }
}

test "a draft that has gone is written again before Editor leaves the front" {
    const io = std.testing.io;
    var directory = std.testing.tmpDir(.{});
    defer directory.cleanup();
    const editor = &test_editor;
    var paths: [2][256]u8 = undefined;
    const file_path, const draft_folder = try startWithFile(editor, &directory, "one\n", &paths);
    defer crash(editor);
    _ = press(editor, .enter);
    typeKeys(editor, "a");
    editor.focused(false);
    try directory.dir.deleteTree(io, "drafts");
    editor.focused(true);
    files.simulated_room = 4;
    defer files.simulated_room = null;
    editor.focused(false);
    try std.testing.expectEqualStrings("No draft is kept: a full disk.", editor.message_buffer[0..editor.message_len]);
    // It goes on trying, though nothing was typed.
    files.simulated_room = null;
    editor.tick(editor.tickInterval().?);
    try std.testing.expectEqualStrings("aone\n", draftOf(draft_folder, file_path).?);
}

test "a draft that couldn't be written is tried again" {
    var directory = std.testing.tmpDir(.{});
    defer directory.cleanup();
    const editor = &test_editor;
    var paths: [2][256]u8 = undefined;
    const file_path, const draft_folder = try startWithFile(editor, &directory, "one\n", &paths);
    _ = press(editor, .enter);
    typeKeys(editor, "a");
    files.simulated_room = 4;
    defer files.simulated_room = null;
    editor.tick(draft_delay_ms);
    try std.testing.expectEqualStrings("No draft is kept: a full disk.", editor.message_buffer[0..editor.message_len]);
    try std.testing.expectEqual(draft_delay_ms, editor.tickInterval().?);
    // The next failure of the same change doesn't cover another message.
    editor.message_len = 0;
    editor.tick(draft_delay_ms);
    try std.testing.expectEqual(0, editor.message_len);
    files.simulated_room = null;
    editor.focused(false);
    try std.testing.expectEqualStrings("aone\n", draftOf(draft_folder, file_path).?);
    try std.testing.expectEqual(null, editor.tickInterval());
}

test "quitting without saving discards the drafts" {
    var directory = std.testing.tmpDir(.{});
    defer directory.cleanup();
    const editor = &test_editor;
    var paths: [2][256]u8 = undefined;
    const file_path, const draft_folder = try startWithFile(editor, &directory, "one\n", &paths);
    _ = press(editor, .enter);
    typeKeys(editor, "a");
    editor.tick(draft_delay_ms);
    try std.testing.expect(draftOf(draft_folder, file_path) != null);
    _ = press(editor, .esc);
    _ = press(editor, .esc);
    try std.testing.expectEqual(kit.Action.quit, press(editor, .esc));
    try std.testing.expectEqual(null, draftOf(draft_folder, file_path));
}

test "a save on a full disk keeps the original file and the draft" {
    const io = std.testing.io;
    var directory = std.testing.tmpDir(.{});
    defer directory.cleanup();
    const editor = &test_editor;
    var paths: [2][256]u8 = undefined;
    const file_path, const draft_folder = try startWithFile(editor, &directory, "original\n", &paths);
    _ = press(editor, .enter);
    typeKeys(editor, "X");
    editor.tick(draft_delay_ms);

    files.simulated_room = 4;
    defer files.simulated_room = null;
    _ = pressCtrl(editor, 's');
    try std.testing.expect(editor.message_is_error);
    try std.testing.expectEqualStrings("Can't save main.zig: a full disk.", editor.message_buffer[0..editor.message_len]);
    try std.testing.expect(editor.document().?.isModified());
    var read_buffer: [64]u8 = undefined;
    try std.testing.expectEqualStrings("original\n", try directory.dir.readFile(io, "main.zig", &read_buffer));
    try std.testing.expectEqualStrings("Xoriginal\n", draftOf(draft_folder, file_path).?);
    renderAll(editor);
    // A new draft doesn't fit either; the last one stays whole.
    typeKeys(editor, "Y");
    editor.tick(draft_delay_ms);
    try std.testing.expectEqualStrings("No draft is kept: a full disk.", editor.message_buffer[0..editor.message_len]);
    try std.testing.expectEqualStrings("Xoriginal\n", draftOf(draft_folder, file_path).?);
    // With room again, the save works and the draft goes.
    files.simulated_room = null;
    _ = pressCtrl(editor, 's');
    try std.testing.expectEqualStrings("XYoriginal\n", try directory.dir.readFile(io, "main.zig", &read_buffer));
    try std.testing.expectEqual(null, draftOf(draft_folder, file_path));
}

fn choose(editor: *Editor, keys: []const u8) kit.Action {
    typeKeys(editor, keys);
    return press(editor, .enter);
}

fn expectFile(directory: *const std.testing.TmpDir, name: []const u8, content: []const u8) !void {
    var buffer: [256]u8 = undefined;
    try std.testing.expectEqualStrings(content, try directory.dir.readFile(std.testing.io, name, &buffer));
}

test "a save asks before it replaces what another program wrote, and keeping both loses nothing" {
    const io = std.testing.io;
    var directory = std.testing.tmpDir(.{});
    defer directory.cleanup();
    const editor = &test_editor;
    var paths: [2][256]u8 = undefined;
    const file_path, const draft_folder = try startWithFile(editor, &directory, "Original", &paths);
    _ = press(editor, .enter);
    typeKeys(editor, "y");
    try directory.dir.writeFile(io, .{ .sub_path = "main.zig", .data = "Newer copy" });
    try directory.dir.writeFile(io, .{ .sub_path = "main 2.zig", .data = "another file" });
    _ = pressCtrl(editor, 's');
    try std.testing.expect(editor.conflict != null);
    renderBoth(editor);
    try expectFile(&directory, "main.zig", "Newer copy");
    try std.testing.expectEqualStrings("yOriginal", draftOf(draft_folder, file_path).?);
    // Esc, also held, only goes back to editing.
    for (0..3) |_| _ = editor.handleKey(.{ .key = .{ .named = .esc }, .down = true, .repeat = true });
    try std.testing.expect(editor.conflict != null);
    try std.testing.expectEqual(kit.Action.none, press(editor, .esc));
    try std.testing.expectEqual(null, editor.conflict);
    try std.testing.expectEqual(Mode.edit, editor.mode);
    try std.testing.expect(editor.document().?.isModified());
    // Keeping both is selected. The name is one that nobody has, and editing goes on there.
    _ = pressCtrl(editor, 's');
    try std.testing.expectEqual(kit.Action.none, choose(editor, ""));
    try std.testing.expectEqualStrings("Saved as main 3.zig.", said(editor));
    try expectFile(&directory, "main.zig", "Newer copy");
    try expectFile(&directory, "main 2.zig", "another file");
    try expectFile(&directory, "main 3.zig", "yOriginal");
    try std.testing.expectEqual(null, draftOf(draft_folder, file_path));
    typeKeys(editor, "z");
    _ = pressCtrl(editor, 's');
    try std.testing.expectEqual(null, editor.conflict);
    try expectFile(&directory, "main 3.zig", "yzOriginal");
    if (std.Io.File.Permissions.has_executable_bit) try std.testing.expectEqual(0o600, (try directory.dir.statFile(io, "main 3.zig", .{})).permissions.toMode() & 0o777);
}

test "replacing takes only what the question was about" {
    const io = std.testing.io;
    var directory = std.testing.tmpDir(.{});
    defer directory.cleanup();
    const editor = &test_editor;
    var paths: [2][256]u8 = undefined;
    _ = try startWithFile(editor, &directory, "Original", &paths);
    _ = press(editor, .enter);
    typeKeys(editor, "y");
    try directory.dir.writeFile(io, .{ .sub_path = "main.zig", .data = "second" });
    _ = pressCtrl(editor, 's');
    // It changes again while the question is open.
    try directory.dir.writeFile(io, .{ .sub_path = "main.zig", .data = "third" });
    _ = choose(editor, "x");
    try std.testing.expect(editor.conflict != null);
    try expectFile(&directory, "main.zig", "third");
    _ = choose(editor, "x");
    try std.testing.expectEqual(null, editor.conflict);
    try expectFile(&directory, "main.zig", "yOriginal");
}

test "a file that was deleted meanwhile is written again only when asked" {
    const io = std.testing.io;
    var directory = std.testing.tmpDir(.{});
    defer directory.cleanup();
    const editor = &test_editor;
    var paths: [2][256]u8 = undefined;
    _ = try startWithFile(editor, &directory, "Original", &paths);
    _ = press(editor, .enter);
    typeKeys(editor, "y");
    try directory.dir.deleteFile(io, "main.zig");
    _ = pressCtrl(editor, 's');
    try std.testing.expectEqual(files.Content.missing, editor.conflict.?.seen);
    renderBoth(editor);
    _ = choose(editor, "x");
    try std.testing.expectError(error.FileNotFound, directory.dir.access(io, "main.zig", .{}));
    _ = pressCtrl(editor, 's');
    _ = choose(editor, "");
    try expectFile(&directory, "main.zig", "yOriginal");
}

test "saving every file to leave asks about each that changed, and then leaves" {
    const io = std.testing.io;
    var directory = std.testing.tmpDir(.{});
    defer directory.cleanup();
    const editor = &test_editor;
    var paths: [2][256]u8 = undefined;
    _ = try startWithFile(editor, &directory, "a", &paths);
    var more: [2][256]u8 = undefined;
    for ([_][]const u8{ "b.txt", "c.txt" }, &more) |name, *buffer| editor.open(try testPath(&directory, name, buffer));
    for (editor.documents[0..3]) |*each| editor.insert(each, "mine", .typing);
    for ([_][]const u8{ "main.zig", "c.txt" }) |name| try directory.dir.writeFile(io, .{ .sub_path = name, .data = "theirs" });
    _ = press(editor, .esc);
    try std.testing.expectEqual(kit.Action.none, pressCtrl(editor, 's'));
    try std.testing.expectEqual(0, editor.current);
    // Going on with one of them doesn't leave.
    try std.testing.expectEqual(kit.Action.none, press(editor, .esc));
    _ = press(editor, .esc);
    try std.testing.expectEqual(kit.Action.none, pressCtrl(editor, 's'));
    try std.testing.expectEqual(kit.Action.none, choose(editor, ""));
    try std.testing.expectEqual(2, editor.current);
    try std.testing.expectEqual(kit.Action.quit, choose(editor, "x"));
    try expectFile(&directory, "main.zig", "theirs");
    try expectFile(&directory, "main 2.zig", "minea");
    try expectFile(&directory, "b.txt", "mine");
    try expectFile(&directory, "c.txt", "mine");
}

test "a recovered draft still knows that the file changed under it" {
    const io = std.testing.io;
    var directory = std.testing.tmpDir(.{});
    defer directory.cleanup();
    const editor = &test_editor;
    var paths: [2][256]u8 = undefined;
    const file_path, const draft_folder = try startWithFile(editor, &directory, "one\n", &paths);
    _ = press(editor, .enter);
    typeKeys(editor, "a");
    try directory.dir.writeFile(io, .{ .sub_path = "main.zig", .data = "newer\n" });
    editor.tick(draft_delay_ms);
    crash(editor);
    startAgain(&recovered, draft_folder, file_path);
    defer crash(&recovered);
    _ = press(&recovered, .enter);
    try std.testing.expectEqualStrings("aone\n", recovered.document().?.bytes());
    _ = pressCtrl(&recovered, 's');
    try std.testing.expect(recovered.conflict != null);
    try expectFile(&directory, "main.zig", "newer\n");
}

test "leaving the front writes the draft at once" {
    var directory = std.testing.tmpDir(.{});
    defer directory.cleanup();
    const editor = &test_editor;
    var paths: [2][256]u8 = undefined;
    const file_path, const draft_folder = try startWithFile(editor, &directory, "one\n", &paths);
    _ = editor.handleKey(.{ .key = .{ .named = .enter }, .down = true });
    typeKeys(editor, "ab");
    try std.testing.expectEqual(null, draftOf(draft_folder, file_path));
    editor.focused(false);
    try std.testing.expectEqualStrings("abone\n", draftOf(draft_folder, file_path).?);
    try std.testing.expectEqual(null, editor.tickInterval());
}

fn ctrlSpace(editor: *Editor) void {
    tap(editor, .{ .key = .{ .named = .space }, .down = true, .ctrl = true });
}

/// Presses a key and lets it go, as a hand does.
fn tap(editor: *Editor, event: kit.KeyEvent) void {
    _ = editor.handleKey(event);
    var up = event;
    up.down = false;
    _ = editor.handleKey(up);
}

fn tapKeys(editor: *Editor, keys: []const u8) void {
    for (keys) |character| tap(editor, .{ .key = .{ .character = character }, .down = true });
}

fn renderBoth(editor: *const Editor) void {
    for ([_]kit.BuiltInTheme{ .default, .orange }) |name| {
        const theme = name.load();
        editor.render(&test_canvas, .{ .theme = &theme, .status = .{} });
    }
}

test "in Edit, A, Ctrl+Space, nihao and 1, Ctrl+Space and B type A你好B into the document" {
    var directory = std.testing.tmpDir(.{});
    defer directory.cleanup();
    const editor = try startExample(&directory);
    tap(editor, .{ .key = .{ .named = .enter }, .down = true });
    _ = press(editor, .end);
    tapKeys(editor, " A");
    ctrlSpace(editor);
    try std.testing.expectEqual(kit.InputLanguage.chinese, editor.input.language);
    tapKeys(editor, "nihao");
    // The letters aren't text yet, and the document stays as it was.
    try std.testing.expectEqualStrings("fn square(x: i32) i32 { A", lineText(editor, 0));
    try std.testing.expectEqualStrings("nihao", editor.input.spelling());
    renderBoth(editor);
    tapKeys(editor, "1");
    ctrlSpace(editor);
    tapKeys(editor, "B");
    try std.testing.expectEqualSlices(u8, "fn square(x: i32) i32 { A\xe4\xbd\xa0\xe5\xa5\xbdB", lineText(editor, 0));
    const shown = editor.document().?;
    // The cursor is after B: eight bytes past the start of A, and five columns, since a
    // Chinese character takes two.
    try std.testing.expectEqual(text.lineEnd(shown.bytes(), 0), shown.cursor);
    try expectCursor(editor, 0, 30);
    // Z/C move over a Chinese character in one step.
    _ = press(editor, .left);
    _ = press(editor, .left);
    try expectCursor(editor, 0, 27);
    _ = press(editor, .left);
    try expectCursor(editor, 0, 25);
    // One undo takes back B, the next the two characters, as typing does.
    _ = pressCtrl(editor, 'z');
    _ = pressCtrl(editor, 'z');
    try std.testing.expectEqualStrings(Editor.example_code, shown.bytes());
}

test "Esc cancels a word before it leaves Edit, and spelling keeps app keys from acting" {
    var directory = std.testing.tmpDir(.{});
    defer directory.cleanup();
    const editor = try startExample(&directory);
    tap(editor, .{ .key = .{ .named = .enter }, .down = true });
    ctrlSpace(editor);
    tapKeys(editor, "shi");
    // Ctrl+S, Ctrl+Tab and Ctrl+F belong to the word: nothing is saved or switched.
    _ = pressCtrl(editor, 's');
    tap(editor, .{ .key = .{ .named = .tab }, .down = true, .ctrl = true });
    _ = pressCtrl(editor, 'f');
    try std.testing.expectEqual(0, editor.current);
    try std.testing.expectEqual(Mode.edit, editor.mode);
    try std.testing.expectEqual(0, editor.message_len);
    // Ctrl+Space mid-word keeps the word and says how to finish it.
    ctrlSpace(editor);
    try std.testing.expectEqual(kit.InputLanguage.chinese, editor.input.language);
    try std.testing.expectEqualStrings("Letters", editor.hints()[1].action);
    tap(editor, .{ .key = .{ .named = .esc }, .down = true });
    try std.testing.expectEqual(Mode.edit, editor.mode);
    try std.testing.expect(!editor.input.isComposing());
    try std.testing.expectEqualStrings(Editor.example_code, editor.document().?.bytes());
    tap(editor, .{ .key = .{ .named = .esc }, .down = true });
    try std.testing.expectEqual(Mode.view, editor.mode);
    // Enter keeps the letters as they are, and doesn't split the line.
    tap(editor, .{ .key = .{ .named = .enter }, .down = true });
    tapKeys(editor, "abc");
    tap(editor, .{ .key = .{ .named = .enter }, .down = true });
    try std.testing.expectEqualStrings("abcfn square(x: i32) i32 {", lineText(editor, 0));
    // Leaving the front drops an unfinished word.
    tapKeys(editor, "ni");
    editor.focused(false);
    try std.testing.expect(!editor.input.isComposing());
}

test "a new line keeps the indentation, across a blank line, in English and Pinyin" {
    var directory = std.testing.tmpDir(.{});
    defer directory.cleanup();
    const editor = try startExample(&directory);
    typeKeys(editor, "x");
    tap(editor, .{ .key = .{ .named = .enter }, .down = true });
    _ = press(editor, .end);
    tap(editor, .{ .key = .{ .named = .enter }, .down = true });
    tap(editor, .{ .key = .{ .named = .enter }, .down = true });
    ctrlSpace(editor);
    tapKeys(editor, "shijie");
    tap(editor, .{ .key = .{ .named = .space }, .down = true });
    try std.testing.expectEqualStrings("    \u{4e16}\u{754c}", lineText(editor, 3));
    try expectCursor(editor, 3, 8);
    renderBoth(editor);
}

/// A document with this text in Edit, the cursor at its end.
fn startEditing(directory: *const std.testing.TmpDir, name: []const u8, content: []const u8) !*Editor {
    const editor = &test_editor;
    editor.init(std.testing.io);
    var path_buffer: [256]u8 = undefined;
    editor.openText(try testPath(directory, name, &path_buffer), content);
    editor.current = 0;
    _ = press(editor, .enter);
    std.debug.assert(editor.mode == .edit);
    const shown = editor.document().?;
    shown.moveTo(shown.bytes().len);
    return editor;
}

test "a line that opens a block indents the next, and a closing bracket moves back" {
    var directory = std.testing.tmpDir(.{});
    defer directory.cleanup();
    const editor = try startEditing(&directory, "main.zig", "");
    typeKeys(editor, "fn main() {");
    tap(editor, .{ .key = .{ .named = .enter }, .down = true });
    try expectCursor(editor, 1, 4);
    typeKeys(editor, "return;");
    tap(editor, .{ .key = .{ .named = .enter }, .down = true });
    try expectCursor(editor, 2, 4);
    typeKeys(editor, "}");
    try std.testing.expectEqualStrings("fn main() {\n    return;\n}", editor.document().?.bytes());
    try expectCursor(editor, 2, 1);
    // One undo takes back the bracket and the step back together.
    _ = pressCtrl(editor, 'z');
    try std.testing.expectEqualStrings("fn main() {\n    return;\n    ", editor.document().?.bytes());
    try expectCursor(editor, 2, 4);
    _ = pressCtrl(editor, 'y');
    try std.testing.expectEqualStrings("}", lineText(editor, 2));
    // Never past column 0, and only after nothing but spaces.
    tap(editor, .{ .key = .{ .named = .enter }, .down = true });
    typeKeys(editor, "  )");
    try std.testing.expectEqualStrings(")", lineText(editor, 3));
    typeKeys(editor, "]");
    try std.testing.expectEqualStrings(")]", lineText(editor, 3));
    renderBoth(editor);
}

test "Python's if x: indents, trailing spaces too, and nested lines go one level deeper" {
    var directory = std.testing.tmpDir(.{});
    defer directory.cleanup();
    const editor = try startEditing(&directory, "main.py", "");
    typeKeys(editor, "if x:  ");
    tap(editor, .{ .key = .{ .named = .enter }, .down = true });
    try expectCursor(editor, 1, 4);
    typeKeys(editor, "for y in z:");
    tap(editor, .{ .key = .{ .named = .enter }, .down = true });
    try expectCursor(editor, 2, 8);
    typeKeys(editor, "print(y)");
    tap(editor, .{ .key = .{ .named = .enter }, .down = true });
    // A line that opens nothing keeps its indentation only.
    try expectCursor(editor, 3, 8);
    // Enter is one step for undo.
    _ = pressCtrl(editor, 'z');
    try expectCursor(editor, 2, 16);
}

test "Pinyin's Enter keeps the letters, and makes no line and no indentation" {
    var directory = std.testing.tmpDir(.{});
    defer directory.cleanup();
    const editor = try startEditing(&directory, "notes.md", "    ");
    ctrlSpace(editor);
    tapKeys(editor, "ni");
    // A closing bracket while a word is spelled belongs to the word.
    tapKeys(editor, "}");
    try std.testing.expect(editor.input.isComposing());
    try std.testing.expectEqualStrings("    ", editor.document().?.bytes());
    tap(editor, .{ .key = .{ .named = .enter }, .down = true });
    try std.testing.expectEqualStrings("    ni", editor.document().?.bytes());
    // Spelled after a colon, the word's Enter makes no indented line either.
    ctrlSpace(editor);
    typeKeys(editor, ":");
    ctrlSpace(editor);
    tapKeys(editor, "hao");
    tap(editor, .{ .key = .{ .named = .enter }, .down = true });
    try std.testing.expectEqualStrings("    ni:hao", editor.document().?.bytes());
    try expectCursor(editor, 0, 10);
}

test "every candidate and page, and the popup at the bottom and right edges" {
    var directory = std.testing.tmpDir(.{});
    defer directory.cleanup();
    const editor = try startExample(&directory);
    // The cursor on the last row in view, at the end of a long line.
    _ = pressCtrl(editor, 'g');
    typeKeys(editor, "6");
    _ = press(editor, .enter);
    tap(editor, .{ .key = .{ .named = .enter }, .down = true });
    _ = press(editor, .end);
    tapKeys(editor, " the end of a line that runs past the right edge");
    ctrlSpace(editor);
    tapKeys(editor, "shi");
    const pages = editor.input.pageCount();
    try std.testing.expect(pages > 2);
    for (0..pages) |_| {
        renderBoth(editor);
        tap(editor, .{ .key = .{ .named = .right }, .down = true });
    }
    // The last page may be incomplete: a number past its end chooses nothing.
    const last = editor.input.pageCandidates().len;
    if (last < 6) {
        tapKeys(editor, "6");
        try std.testing.expect(editor.input.isComposing());
    }
    const chosen = editor.input.pageCandidates()[last - 1].text();
    var kept: [16]u8 = undefined;
    @memcpy(kept[0..chosen.len], chosen);
    tapKeys(editor, &.{@intCast('0' + last)});
    try std.testing.expect(std.mem.endsWith(u8, lineText(editor, 5), kept[0..chosen.len]));
    // The word and the cursor stay in view.
    const shown = editor.document().?;
    try std.testing.expect(shown.left > 0);
    try expectRules(editor);
}

test "Find takes Pinyin, and Go to line takes only digits" {
    var directory = std.testing.tmpDir(.{});
    defer directory.cleanup();
    const editor = &test_editor;
    editor.init(std.testing.io);
    var path_buffer: [256]u8 = undefined;
    editor.openText(try testPath(&directory, "notes.md", &path_buffer), "hello\n\u{4f60}\u{597d}, world\n");
    _ = pressCtrl(editor, 'f');
    ctrlSpace(editor);
    tapKeys(editor, "nihao1");
    try std.testing.expectEqualStrings("\u{4f60}\u{597d}", editor.query_field.text());
    try expectCursor(editor, 1, 0);
    renderBoth(editor);
    // The replacement field has its own language, English at first.
    _ = pressCtrl(editor, 'h');
    tapKeys(editor, "hi");
    try std.testing.expectEqualStrings("hi", editor.with_field.text());
    renderBoth(editor);
    tap(editor, .{ .key = .{ .named = .enter }, .down = true });
    try std.testing.expectEqualStrings("hi, world", lineText(editor, 1));
    _ = press(editor, .esc);
    _ = pressCtrl(editor, 'g');
    ctrlSpace(editor);
    tapKeys(editor, "a2b");
    try std.testing.expectEqualStrings("2", editor.line_field.text());
    try std.testing.expectEqual(kit.InputLanguage.english, editor.line_field.language());
    _ = press(editor, .enter);
    try expectCursor(editor, 1, 0);
}

test "a held Ctrl+Space switches once, and types no space" {
    var directory = std.testing.tmpDir(.{});
    defer directory.cleanup();
    const editor = try startExample(&directory);
    tap(editor, .{ .key = .{ .named = .enter }, .down = true });
    const switch_key: kit.KeyEvent = .{ .key = .{ .named = .space }, .down = true, .ctrl = true };
    for (0..4) |_| _ = editor.handleKey(switch_key);
    // Ctrl comes up before Space: the repeats are plain Space now.
    for (0..3) |_| _ = press(editor, .space);
    _ = editor.handleKey(.{ .key = .{ .named = .space }, .down = false });
    try std.testing.expectEqual(kit.InputLanguage.chinese, editor.input.language);
    try std.testing.expectEqualStrings(Editor.example_code, editor.document().?.bytes());
    // In Find, switching submits nothing and doesn't move to the next match.
    _ = press(editor, .esc);
    _ = pressCtrl(editor, 'f');
    typeKeys(editor, "square");
    const cursor = editor.document().?.cursor;
    ctrlSpace(editor);
    try std.testing.expectEqual(cursor, editor.document().?.cursor);
    try std.testing.expectEqual(kit.InputLanguage.chinese, editor.query_field.language());
    try std.testing.expectEqualStrings("square", editor.query_field.text());
}

/// Shares the clipboard in a folder of the test with Editor, as QUBIX_HOME moves it there.
fn shareIn(directory: *const std.testing.TmpDir, environment: *std.process.Environ.Map, editor: *Editor) !void {
    var buffer: [256]u8 = undefined;
    try environment.put("QUBIX_HOME", try testPath(directory, "home", &buffer));
    editor.shareClipboard(environment);
}

fn said(editor: *const Editor) []const u8 {
    return editor.message_buffer[0..editor.message_len];
}

test "Ctrl+C and Ctrl+X put the text on the clipboard of all apps, and Ctrl+V takes another app's" {
    const io = std.testing.io;
    var directory = std.testing.tmpDir(.{});
    defer directory.cleanup();
    var environment: std.process.Environ.Map = .init(std.testing.allocator);
    defer environment.deinit();
    const editor = try startExample(&directory);
    try shareIn(&directory, &environment, editor);
    var buffer: [256]u8 = undefined;
    _ = pressCtrl(editor, 'v');
    try std.testing.expectEqualStrings("The clipboard is empty.", said(editor));

    typeKeys(editor, "x");
    _ = pressCtrl(editor, 'c');
    try std.testing.expectEqualStrings("    return x * x;\n", try kit.clipboard.read(io, &environment, &buffer));
    // Still Editor's own line, so it goes above the cursor's.
    typeKeys(editor, "xc");
    _ = pressCtrl(editor, 'v');
    try std.testing.expectEqualStrings("    return x * x;", lineText(editor, 2));
    try std.testing.expectEqualStrings("}", lineText(editor, 3));
    _ = pressCtrl(editor, 'x');
    try std.testing.expectEqualStrings("Cut the line.", said(editor));
    try std.testing.expectEqualStrings("}\n", try kit.clipboard.read(io, &environment, &buffer));

    // Another app's line goes where the cursor is, without its control characters.
    try kit.clipboard.write(io, &environment, "\x1b[1mone\r\ntwo\x07\n");
    _ = pressCtrl(editor, 'g');
    typeKeys(editor, "4");
    _ = press(editor, .enter);
    _ = press(editor, .home);
    _ = press(editor, .enter);
    typeKeys(editor, "a");
    _ = pressCtrl(editor, 'v');
    try std.testing.expectEqualStrings("a[1mone", lineText(editor, 3));
    try std.testing.expectEqualStrings("two", lineText(editor, 4));
    try expectCursor(editor, 5, 0);
}

test "a paste into a file with CRLF line ends gets them too" {
    const io = std.testing.io;
    var directory = std.testing.tmpDir(.{});
    defer directory.cleanup();
    var environment: std.process.Environ.Map = .init(std.testing.allocator);
    defer environment.deinit();
    try directory.dir.writeFile(io, .{ .sub_path = "dos.txt", .data = "one\r\n" });
    const editor = &test_editor;
    editor.init(io);
    try shareIn(&directory, &environment, editor);
    var buffer: [256]u8 = undefined;
    editor.open(try testPath(&directory, "dos.txt", &buffer));
    for ([_][]const u8{ "two\n", "three\r\n" }) |content| {
        try kit.clipboard.write(io, &environment, content);
        _ = pressCtrl(editor, 'v');
    }
    _ = pressCtrl(editor, 's');
    try std.testing.expectEqualStrings("two\r\nthree\r\none\r\n", try directory.dir.readFile(io, "dos.txt", &buffer));
}

test "what the clipboard refuses still pastes in Editor, until another app copies" {
    const io = std.testing.io;
    var directory = std.testing.tmpDir(.{});
    defer directory.cleanup();
    var environment: std.process.Environ.Map = .init(std.testing.allocator);
    defer environment.deinit();
    const editor = &test_editor;
    editor.init(io);
    try shareIn(&directory, &environment, editor);
    try kit.clipboard.write(io, &environment, "older");
    var buffer: [256]u8 = undefined;
    editor.openText(try testPath(&directory, "latin.txt", &buffer), "caf\xe9\n");
    _ = pressCtrl(editor, 'c');
    try std.testing.expectEqualStrings("Copied here only: not UTF-8.", said(editor));
    try std.testing.expect(editor.message_is_error);
    _ = pressCtrl(editor, 'v');
    try std.testing.expectEqualStrings("caf\xe9\ncaf\xe9\n", editor.document().?.bytes());
    try kit.clipboard.write(io, &environment, "newer ");
    _ = pressCtrl(editor, 'v');
    try std.testing.expectEqualStrings("caf\xe9\nnewer caf\xe9\n", editor.document().?.bytes());
}

test "a clipboard that can't be read or written says so, and Editor's own copy works" {
    if (@import("builtin").os.tag == .windows) return error.SkipZigTest;
    var directory = std.testing.tmpDir(.{});
    defer directory.cleanup();
    var environment: std.process.Environ.Map = .init(std.testing.allocator);
    defer environment.deinit();
    const editor = try startExample(&directory);
    try shareIn(&directory, &environment, editor);
    // A folder with something in it stands where the clipboard should be.
    try directory.dir.createDirPath(std.testing.io, "home/.local/state/qubix/clipboard/folder");
    _ = pressCtrl(editor, 'v');
    try std.testing.expectEqualStrings("The clipboard failed: it isn't a regular file.", said(editor));
    try std.testing.expectEqualStrings(Editor.example_code, editor.document().?.bytes());
    _ = pressCtrl(editor, 'c');
    try std.testing.expect(std.mem.startsWith(u8, said(editor), "Copied here only: "));
    _ = pressCtrl(editor, 'v');
    try std.testing.expect(std.mem.startsWith(u8, said(editor), "The clipboard failed: "));
    try std.testing.expectEqualStrings(lineText(editor, 0), lineText(editor, 1));
}

/// Opens the app for an example of the tour, or for none. Nothing is written.
fn loadExample(name: []const u8) !void {
    var environment: std.process.Environ.Map = .init(std.testing.allocator);
    defer environment.deinit();
    try environment.put("QUBIX_EXAMPLE", name);
    kit.example.load(null, &environment);
}

test "the tour's example is done by a copied line and then square found, and only in the example" {
    defer loadExample("") catch unreachable;
    var directory = std.testing.tmpDir(.{});
    defer directory.cleanup();
    for ([_][]const u8{ tour_example, "", "camera-zoom" }) |name| {
        try loadExample(name);
        const editor = try startExample(&directory);
        // Find alone doesn't finish it, nor does a cut, nor a copy of less than a line.
        _ = pressCtrl(editor, 'f');
        typeKeys(editor, "square");
        try std.testing.expect(!editor.exampleIsDone());
        _ = press(editor, .esc);
        _ = pressCtrl(editor, 'm');
        typeKeys(editor, "c");
        _ = pressCtrl(editor, 'c');
        try std.testing.expect(!editor.line_was_copied);
        // The steps of the tour: edit, mark, select down, copy, look at the other file, find.
        _ = press(editor, .enter);
        _ = pressCtrl(editor, 'm');
        _ = press(editor, .down);
        _ = pressCtrl(editor, 'x');
        try std.testing.expect(!editor.line_was_copied);
        _ = pressCtrl(editor, 'z');
        _ = pressCtrl(editor, 'm');
        _ = press(editor, .down);
        _ = pressCtrl(editor, 'c');
        for (0..2) |_| _ = editor.handleKey(.{ .key = .{ .named = .tab }, .down = true, .ctrl = true });
        _ = pressCtrl(editor, 'f');
        for (0..6) |_| _ = press(editor, .backspace);
        typeKeys(editor, "squar");
        try std.testing.expect(!editor.exampleIsDone());
        typeKeys(editor, "e");
        try std.testing.expectEqual(std.mem.eql(u8, name, tour_example), editor.exampleIsDone());
        // A word that isn't there is not found.
        typeKeys(editor, "s");
        try std.testing.expect(!editor.exampleIsDone());
    }
}

test "the tour's example has code to find beside the notes, and keeps a file that is there" {
    const io = std.testing.io;
    var directory = std.testing.tmpDir(.{});
    defer directory.cleanup();
    var buffer: [256]u8 = undefined;
    const home = try testPath(&directory, "", &buffer);
    const editor = &test_editor;
    editor.init(io);
    editor.openTourExample(std.mem.trimEnd(u8, home, "/\\"));
    try std.testing.expectEqual(2, editor.count);
    try std.testing.expectEqualStrings(Editor.example_code, editor.document().?.bytes());
    try std.testing.expect(!editor.anyModified());
    try std.testing.expectError(error.FileNotFound, directory.dir.access(io, "square.zig", .{}));

    try directory.dir.writeFile(io, .{ .sub_path = "square.zig", .data = "mine\n" });
    editor.init(io);
    editor.openTourExample(std.mem.trimEnd(u8, home, "/\\"));
    try std.testing.expectEqualStrings("mine\n", editor.document().?.bytes());
}

/// Whether the help of the screen has the key beside the hints. Fails when a key is there
/// twice; the hint bar writes Ctrl+S as ^S.
fn helpHas(editor: *const Editor, key: []const u8) !bool {
    const theme = kit.BuiltInTheme.default.load();
    var ui: kit.Ui = .begin(&test_canvas, .{ .theme = &theme, .status = .{} });
    editor.view(&ui);
    ui.end();
    const others = ui.help_buffer[0..ui.help_count];
    var found = false;
    for (others, 0..) |each, index| {
        for (ui.hint_buffer[0..ui.hint_count]) |hint| {
            const same = if (hint.key[0] == '^') std.mem.eql(u8, hint.key[1..], std.mem.cutPrefix(u8, each.key, "Ctrl+") orelse "") else std.mem.eql(u8, hint.key, each.key);
            try std.testing.expect(!same);
        }
        for (others[0..index]) |before| try std.testing.expect(!std.mem.eql(u8, before.key, each.key));
        if (std.mem.eql(u8, each.key, key)) found = true;
    }
    return found;
}

test "the help lists the keys that no hint names, each once, in every mode" {
    var directory = std.testing.tmpDir(.{});
    defer directory.cleanup();
    const editor = try startExample(&directory);
    try std.testing.expect(try helpHas(editor, "Ctrl+S"));
    try std.testing.expect(try helpHas(editor, "Ctrl+Tab"));
    _ = pressCtrl(editor, 'm');
    try std.testing.expect(try helpHas(editor, "Ctrl+X"));
    _ = press(editor, .enter);
    try std.testing.expect(!try helpHas(editor, "Ctrl+X"));
    _ = pressCtrl(editor, 'm');
    try std.testing.expect(try helpHas(editor, "Ctrl+Spc"));
    try std.testing.expect(!try helpHas(editor, "Ctrl+S"));
    _ = pressCtrl(editor, 'f');
    try std.testing.expect(try helpHas(editor, "Ctrl+S"));
    _ = pressCtrl(editor, 'h');
    try std.testing.expect(try helpHas(editor, "Ctrl+H"));
    _ = press(editor, .esc);
    _ = pressCtrl(editor, 'g');
    try std.testing.expect(try helpHas(editor, "Ctrl+S"));
    _ = press(editor, .esc);
    // A word being spelled, and a question, have only their own keys.
    _ = editor.handleKey(.{ .key = .{ .named = .space }, .down = true, .ctrl = true });
    _ = editor.handleKey(.{ .key = .{ .named = .space }, .down = false, .ctrl = true });
    typeKeys(editor, "n");
    try std.testing.expect(!try helpHas(editor, "Ctrl+V"));
    _ = press(editor, .esc);
    editor.document().?.offer = true;
    try std.testing.expect(!try helpHas(editor, "Ctrl+V"));
    try std.testing.expect(try helpHas(editor, "Ctrl+Tab"));
}
