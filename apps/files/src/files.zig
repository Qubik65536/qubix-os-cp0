//! The file browser: a folder's entries, opened with Enter and left with Esc. Folders open in
//! place, pictures show on the whole screen, and other files open in Editor. Each folder keeps its
//! selection while you browse.
//!
//! N creates a file, M a folder, R renames the selected entry and D deletes it after a
//! question. Ctrl+C or Ctrl+X takes the selected entry and Ctrl+V pastes it into the folder in
//! view, as in Editor. Tab shows these keys in the hint bar. The name field takes English or
//! Pinyin, switched with Ctrl+Space. Changes stay inside the home folder: an entry whose real
//! place is outside it, through a link, is left alone.

const std = @import("std");
const builtin = @import("builtin");
const kit = @import("kit");
const identity = @import("identity.zig");
const listing = @import("listing.zig");
const pastes = @import("paste.zig");
const paths = @import("paths.zig");
const previews = @import("preview.zig");

const Identity = identity.Identity;
const Listing = listing.Listing;

/// The content box of the standard screen: the rows of the list fill it.
const content_width = kit.widgets.content.w - kit.ui.screen_padding.left - kit.ui.screen_padding.right;
const content_height = kit.widgets.content.h - kit.ui.screen_padding.top - kit.ui.screen_padding.bottom;
/// Compact rows, for more entries at once: seven in the content box.
const visible_rows: usize = @intCast(@divTrunc(content_height, kit.ui.compact_height));
/// Characters of a name in a dialog, which wraps the rest of its question.
const dialog_name_room = 24;
const editor_name = "qubix-editor" ++ (if (builtin.os.tag == .windows) ".exe" else "");
const max_remembered = 32;
const max_name = 256;
/// The longest name Linux allows.
const max_new_name = pastes.max_name;
/// Cells of a name in a message, which is one line.
const message_name_room = 18;
/// A paste that takes no longer than this shows no progress, only its result.
const progress_after_ms = 300;

/// The example of the system's tour that this app reports done; see kit/example.zig.
const example_name = "files-rename";

/// What a form does: create a file or a folder, rename the selected entry or delete it.
pub const Form = enum { new_file, new_folder, rename, delete };

/// What the hint bar shows: Tab goes from one to the next.
const KeySet = enum { browse, change, copy };

/// The entry that Ctrl+C or Ctrl+X took, for Ctrl+V.
const Taken = struct {
    folder: pastes.Path,
    name: pastes.Name,
    is_folder: bool,
    is_cut: bool,
    /// What a cut is about. Nothing else is moved. A copy loses nothing, so it takes what has the name.
    seen: ?Identity,
};

/// The question when the name of a paste is taken.
const Conflict = struct {
    const Answer = enum { keep_both, replace, cancel };

    /// The name that the entry gets beside the one that is there.
    free: pastes.Name,
    in_the_way: pastes.Conflict,
    /// What the question is about. Replace acts on that alone.
    seen: ?Identity = null,
    /// It is asked again, as the file system can't say whether the entry is still the same.
    is_doubtful: bool = false,
    /// Keep both starts selected: it loses nothing.
    list: kit.ListState = .{},

    fn answers(self: *const Conflict) []const Answer {
        return switch (self.in_the_way) {
            .taken, .taken_by_folder => &.{ .keep_both, .replace, .cancel },
            else => &.{ .keep_both, .cancel },
        };
    }
};

/// Whether a name has a Chinese character, as Pinyin types them.
fn hasChinese(name: []const u8) bool {
    var at: usize = 0;
    while (at < name.len) {
        const decoded = kit.utf8.decode(name, at);
        if (decoded.code >= 0x4E00 and decoded.code <= 0x9FFF) return true;
        at += decoded.length;
    }
    return false;
}

/// The selection of a folder that was left, found again by name when the folder is entered.
const Remembered = struct {
    path_hash: u64 = 0,
    name: [max_name]u8 = undefined,
    name_len: usize = 0,
    /// When it was stored, to replace the oldest when all are used. 0 is unused.
    stamp: u64 = 0,
};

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
    /// The selected entry as a picture, in front of the list.
    preview: previews.Preview = .{},
    /// Shown over the top of the list, or under the field of a form, until the next key.
    message: ?[]const u8 = null,
    message_buffer: [160]u8 = undefined,
    /// Editor's program, or "" when there is no folder to look in.
    editor: [paths.max_path]u8 = undefined,
    editor_len: usize = 0,
    /// The file for Editor. The runtime uses it after handleKey returns, so it lives here.
    argument: [paths.max_path]u8 = undefined,
    argument_len: usize = 0,
    remembered: [max_remembered]Remembered = @splat(.{}),
    stamp: u64 = 0,
    /// The form in front of the list, if one is open.
    form: ?Form = null,
    /// The name typed in the form, in English or Pinyin.
    name_field: kit.TextField = .init(max_new_name),
    /// The question before deleting, while the delete form is open. Delete starts selected, so
    /// that D and Enter delete, and Esc or Keep leave the entry.
    question: kit.Confirmation = undefined,
    /// What the open form is about. Nothing else is deleted or renamed.
    seen: ?Identity = null,
    /// The question's text, with the entry's name: the question shows it from here.
    question_text: [4 * dialog_name_room + 64]u8 = undefined,
    /// The keys that are down, so that the one that opened a form doesn't type in it.
    held: kit.HeldKeys = .{},
    key_set: KeySet = .browse,
    /// Where a paste keeps its records, or "" for none.
    records: pastes.Path = .{},
    /// It stays after a paste of a copy, so that Ctrl+V can paste it again elsewhere.
    taken: ?Taken = null,
    /// The question about a taken name, if it is open.
    conflict: ?Conflict = null,
    paste: pastes.Paste = .{},
    paste_ms: u32 = 0,
    /// How far the paste is, once it has taken long enough to show it.
    progress: ?pastes.Progress = null,
    /// Esc has asked the paste to stop.
    is_cancelling: bool = false,
    /// The result of the tour's example was seen, for the tests.
    example_reached: bool = false,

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
        const total = self.entries.count + self.entries.left_out;
        if (self.entries.left_out > 0) self.message = std.fmt.bufPrint(&self.message_buffer, "Only {d} of {d} entries fit here.", .{ self.entries.count, total }) catch unreachable;
    }

    /// Reads the folder again, keeping the selection on the same entry.
    fn reread(self: *Files) void {
        self.read(self.selectedName());
    }

    /// Reads it again when something else may have changed it. A picture that is gone makes way for the list.
    fn refresh(self: *Files) void {
        const before = std.hash.Wyhash.hash(0, self.selectedName() orelse "");
        self.reread();
        self.preview.search = null;
        if (before != std.hash.Wyhash.hash(0, self.selectedName() orelse "")) self.preview.close();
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
            self.message = "The path is too long.";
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
        self.message = "Can't open this folder.";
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
            self.message = if (entry.kind == .folder) "Can't open this folder." else "Can't read this file.";
            return .none;
        }
        if (entry.kind == .folder) {
            _ = self.enter(name);
            return .none;
        }
        if (previews.isPicture(self.io, self.folder(), name)) {
            self.openPreview();
            return .none;
        }
        if (!self.editorIsInstalled()) {
            self.message = "Editor isn't installed.";
            return .none;
        }
        @memcpy(self.argument[0..self.path_len], self.folder());
        self.argument_len = paths.join(&self.argument, self.path_len, name) orelse {
            self.message = "The path is too long.";
            return .none;
        };
        return .{ .open = .{ .path = self.editor[0..self.editor_len], .argument = self.argument[0..self.argument_len] } };
    }

    /// Shows the selected entry, which is a picture.
    fn openPreview(self: *Files) void {
        var path: [paths.max_path]u8 = undefined;
        @memcpy(path[0..self.path_len], self.folder());
        // It was just read under this path.
        const length = paths.join(&path, self.path_len, self.selectedName().?) orelse return;
        self.preview.open(self.io, path[0..length]);
    }

    fn previewKey(self: *Files, event: kit.KeyEvent, letter: u8) void {
        if (event.is(.esc) or event.is(.backspace)) return self.preview.close();
        const is_next = event.is(.right) or letter == 'c';
        if (!is_next and !event.is(.left) and letter != 'z') return;
        self.preview.look(&self.entries, self.selected, is_next);
        self.lookFurther();
    }

    /// Goes to the next picture once it is found.
    fn lookFurther(self: *Files) void {
        switch (self.preview.lookFurther(self.io, self.folder(), &self.entries)) {
            .nothing_yet => {},
            .none => self.message = "There is no other picture here.",
            .entry => |index| {
                self.selected = index;
                self.showSelected();
                self.openPreview();
            },
        }
    }

    /// Whether a real path is the home folder or inside it.
    fn isInsideHome(self: *const Files, real: []const u8) bool {
        return pastes.isInside(real, self.home());
    }

    /// Whether this folder may change: its real place, past any link, is inside home.
    fn mayChange(self: *const Files) bool {
        var real: [paths.max_path]u8 = undefined;
        const length = std.Io.Dir.cwd().realPathFile(self.io, self.folder(), &real) catch return false;
        return self.isInsideHome(real[0..length]);
    }

    fn isSelectedFolder(self: *const Files) bool {
        return self.selectedName() != null and self.entries.entries[self.selected].kind == .folder;
    }

    fn identify(self: *const Files, name: []const u8) !Identity {
        var parent = try std.Io.Dir.cwd().openDir(self.io, self.folder(), .{});
        defer parent.close(self.io);
        return .of(self.io, parent, name);
    }

    /// Writes the question before deleting, with the selected entry's name, into its text. It says
    /// what the entry is now, which the list may not know yet.
    fn deleteQuestion(self: *Files, is_doubtful: bool) []const u8 {
        var name: [4 * dialog_name_room]u8 = undefined;
        const is_link = self.seen.?.kind == .sym_link;
        const is_folder = self.seen.?.kind == .directory or (is_link and self.isSelectedFolder());
        const shown = kit.fit(self.selectedName().?, dialog_name_room, .{ .suffix = if (is_folder) "/" else "" }, &name);
        // The text has room for the longest name the question shows.
        if (is_doubtful) return std.fmt.bufPrint(&self.question_text, "{s} may be another one now. Delete it{s}?", .{ shown, if (is_folder) " and all it holds" else "" }) catch unreachable;
        if (is_link) return std.fmt.bufPrint(&self.question_text, "Delete the link {s}? What it points to stays.", .{shown}) catch unreachable;
        return std.fmt.bufPrint(&self.question_text, "Delete {s}{s}? It can't be undone.", .{ shown, if (is_folder) " and all it holds" else "" }) catch unreachable;
    }

    /// Asks before deleting. In doubt whether the entry is still the same, Keep starts selected.
    fn askToDelete(self: *Files, is_doubtful: bool) void {
        self.question = .init(.{
            .message = self.deleteQuestion(is_doubtful),
            .confirm_label = "Delete",
            .cancel_label = "Keep",
            .default_choice = if (is_doubtful) .cancel else .confirm,
        });
    }

    fn openForm(self: *Files, form: Form) void {
        if (form == .rename or form == .delete) if (self.selectedName() == null) return;
        if (self.entries.failed) return;
        if (!self.mayChange()) {
            self.message = "This folder is outside home.";
            return;
        }
        if (form == .rename or form == .delete) self.seen = self.identify(self.selectedName().?) catch |err| {
            self.message = describeError(err);
            if (err == error.FileNotFound) self.read(null);
            return;
        };
        self.form = form;
        _ = self.held.handOver();
        if (form == .delete) self.askToDelete(false);
        // The field keeps its input language from one form to the next.
        self.name_field.setText(if (form == .rename) self.selectedName().? else "");
    }

    fn closeForm(self: *Files) void {
        self.form = null;
        self.name_field.leave();
    }

    fn typedName(self: *const Files) []const u8 {
        return self.name_field.text();
    }

    /// Why a name can't be used, or null when it can.
    fn checkName(name: []const u8) ?[]const u8 {
        if (name.len == 0) return "Type a name.";
        if (std.mem.eql(u8, name, ".") or std.mem.eql(u8, name, "..")) return "That name is taken.";
        if (std.mem.findScalar(u8, name, '/') != null) return "A name can't have /.";
        if (std.mem.findScalar(u8, name, 0) != null) return "A name can't have NUL.";
        return null;
    }

    /// Words for the errors that changing files meets most often.
    fn describeError(err: anyerror) []const u8 {
        return switch (err) {
            error.PathAlreadyExists => "That name is taken.",
            error.AccessDenied, error.PermissionDenied => "You have no permission here.",
            error.NoSpaceLeft, error.DiskQuota => "The disk is full.",
            error.ReadOnlyFileSystem => "The storage is read-only.",
            error.NameTooLong => "The name is too long.",
            error.FileNotFound => "It is gone.",
            error.DirNotEmpty => "The folder isn't empty.",
            error.FileBusy => "It is in use.",
            error.InputOutput => "The disk has an error.",
            error.IntoItself => "A folder can't go into itself.",
            error.TooDeep => "It has too many folders in folders.",
            error.Cancelled => "Cancelled. Nothing changed.",
            error.Changed => "It has changed, so it stays.",
            error.Unsure => "It may be another one. Ent renames it.",
            error.ConcurrencyUnavailable => "The system is busy. Close some apps.",
            else => "It didn't work.",
        };
    }

    /// Creates or renames as the form says. Returns the error that stopped it.
    fn applyName(self: *Files, form: Form, name: []const u8) !void {
        var parent = try std.Io.Dir.cwd().openDir(self.io, self.folder(), .{});
        defer parent.close(self.io);
        switch (form) {
            .new_file => (try parent.createFile(self.io, name, .{ .exclusive = true })).close(self.io),
            .new_folder => try parent.createDir(self.io, name, .default_dir),
            .rename => {
                const old = self.selectedName().?;
                const found: Identity = try .of(self.io, parent, old);
                switch (self.seen.?.compare(found)) {
                    .same => try pastes.renameEntry(self.io, parent, old, parent, name),
                    .other => return error.Changed,
                    .unsure => {
                        // The next Enter is about what is there now.
                        self.seen = found;
                        return error.Unsure;
                    },
                }
            },
            .delete => unreachable,
        }
    }

    /// A folder was renamed to a name with a Chinese character. Only when the system's tour opened
    /// the app for this example.
    fn reachExample(self: *Files) void {
        if (!std.mem.eql(u8, kit.example.name() orelse return, example_name)) return;
        self.example_reached = true;
        kit.example.done();
    }

    /// Enter in a form that takes a name. On success the new entry is selected.
    fn submitName(self: *Files, form: Form) void {
        var kept: [max_new_name]u8 = undefined;
        const name = kept[0..self.typedName().len];
        @memcpy(name, self.typedName());
        if (checkName(name)) |problem| {
            self.message = problem;
            return;
        }
        if (form == .rename and std.mem.eql(u8, name, self.selectedName().?)) return self.closeForm();
        const is_renamed_folder = form == .rename and self.isSelectedFolder();
        self.applyName(form, name) catch |err| {
            self.message = describeError(err);
            if (err == error.Changed) {
                self.closeForm();
                self.reread();
            }
            return;
        };
        self.closeForm();
        // A new hidden entry shows, so that it can be selected.
        if (listing.isHidden(name)) self.show_hidden = true;
        self.read(name);
        if (is_renamed_folder and hasChinese(name)) self.reachExample();
    }

    /// Deletes the selected entry. A link goes, not what it points to; a folder goes with
    /// everything in it, but only when its real place is inside home and isn't home itself.
    fn deleteSelected(self: *Files) void {
        const name = self.selectedName() orelse return;
        if (!self.mayChange()) {
            self.message = "This folder is outside home.";
            return;
        }
        var parent = std.Io.Dir.cwd().openDir(self.io, self.folder(), .{}) catch |err| {
            self.message = describeError(err);
            return;
        };
        defer parent.close(self.io);
        const found = Identity.of(self.io, parent, name) catch |err| {
            self.message = describeError(err);
            // Something else deleted it, so the list is old.
            if (err == error.FileNotFound) self.read(null);
            return;
        };
        switch (self.seen.?.compare(found)) {
            .same => {},
            .other => {
                self.message = describeError(error.Changed);
                return self.reread();
            },
            .unsure => {
                self.seen = found;
                self.form = .delete;
                return self.askToDelete(true);
            },
        }
        if (found.kind == .directory) {
            var real: [paths.max_path]u8 = undefined;
            const length = parent.realPathFile(self.io, name, &real) catch |err| {
                self.message = describeError(err);
                return;
            };
            if (!self.isInsideHome(real[0..length]) or length <= self.home_len) {
                self.message = "The home folder can't be deleted.";
                return;
            }
            parent.deleteTree(self.io, name) catch |err| {
                self.message = describeError(err);
                return;
            };
        } else parent.deleteFile(self.io, name) catch |err| {
            self.message = describeError(err);
            return;
        };
        // The row stays, and shows the entry after the one that went.
        self.read(null);
    }

    /// Keys in a form. The field has them first: letters type the name, in English or Pinyin,
    /// and a word being spelled keeps Enter and Esc. Then Enter confirms and Esc goes back.
    fn formKey(self: *Files, form: Form, event: kit.KeyEvent) void {
        if (form == .delete) {
            switch (self.question.handleKey(event)) {
                .pending => {},
                .cancelled => self.form = null,
                .confirmed => {
                    self.form = null;
                    self.deleteSelected();
                },
            }
            return;
        }
        if (self.name_field.handleKey(event) != .ignored or !event.down) return;
        if (event.is(.esc)) return self.closeForm();
        if (event.is(.enter)) self.submitName(form);
    }

    /// Shows a message with a name in it, which is cut to leave the words whole.
    fn say(self: *Files, comptime format: []const u8, name: []const u8) void {
        var buffer: [4 * message_name_room]u8 = undefined;
        self.message = std.fmt.bufPrint(&self.message_buffer, format, .{kit.fit(name, message_name_room, .{}, &buffer)}) catch unreachable;
    }

    /// Ctrl+C or Ctrl+X: remembers the entry. Nothing changes before Ctrl+V.
    fn take(self: *Files, is_cut: bool) void {
        const name = self.selectedName() orelse return;
        if (is_cut and !self.mayChange()) {
            self.message = "This folder is outside home.";
            return;
        }
        const seen: ?Identity = if (!is_cut) null else self.identify(name) catch |err| {
            self.message = describeError(err);
            if (err == error.FileNotFound) self.read(null);
            return;
        };
        self.taken = .{ .folder = .{}, .name = .{}, .is_folder = self.isSelectedFolder(), .is_cut = is_cut, .seen = seen };
        // Both fit: the listing and the path have the same limits.
        self.taken.?.folder.set(self.folder()) catch unreachable;
        self.taken.?.name.set(name) catch unreachable;
        if (is_cut) self.say("Ctrl+V moves {s}.", name) else self.say("Ctrl+V pastes {s}.", name);
    }

    fn startPaste(self: *Files, name: []const u8, replaces: ?Identity) void {
        const taken = &self.taken.?;
        self.paste.start(self.io, .{
            .source_folder = taken.folder.slice(),
            .target_folder = self.folder(),
            .name = taken.name.slice(),
            .target_name = name,
            .is_move = taken.is_cut,
            .source = taken.seen,
            .replaces = replaces,
            .records_folder = self.records.slice(),
        }) catch |err| {
            self.message = describeError(err);
            return;
        };
        self.paste_ms = 0;
        self.is_cancelling = false;
    }

    /// Something else has the name of what was cut, so it stays, and has to be taken itself.
    fn dropTaken(self: *Files) void {
        self.say("{s} changed. Take it again.", self.taken.?.name.slice());
        self.taken = null;
    }

    /// Whether what was cut is still there. In doubt the next Ctrl+V says that it is.
    fn hasTaken(self: *Files) !bool {
        const taken = &self.taken.?;
        const seen = taken.seen orelse return true;
        var folder_of = try std.Io.Dir.cwd().openDir(self.io, taken.folder.slice(), .{});
        defer folder_of.close(self.io);
        const found: Identity = try .of(self.io, folder_of, taken.name.slice());
        switch (seen.compare(found)) {
            .same => return true,
            .other => self.dropTaken(),
            .unsure => {
                taken.seen = found;
                self.say("Is it still {s}? ^V moves it.", taken.name.slice());
            },
        }
        return false;
    }

    /// Ctrl+V: pastes into this folder, after a question when the name is taken.
    fn pasteHere(self: *Files) void {
        const taken = if (self.taken) |*entry| entry else {
            self.message = "First take a file with Ctrl+C.";
            return;
        };
        if (self.entries.failed) return;
        if (!self.mayChange()) {
            self.message = "This folder is outside home.";
            return;
        }
        const name = taken.name.slice();
        const has_taken = self.hasTaken() catch |err| {
            if (err == error.FileNotFound) self.say("{s} is gone.", name) else self.message = describeError(err);
            return;
        };
        if (!has_taken) return;
        const conflict = pastes.check(self.io, taken.folder.slice(), name, self.folder()) catch |err| {
            if (err == error.FileNotFound) self.say("{s} is gone.", name) else self.message = describeError(err);
            return;
        };
        if (conflict == .none) return self.startPaste(name, null);
        if (conflict == .itself and taken.is_cut) {
            self.say("{s} is already here.", name);
            return;
        }
        const seen = self.identify(name) catch |err| {
            self.message = describeError(err);
            return;
        };
        var question: Conflict = .{ .free = .{}, .in_the_way = conflict, .seen = seen };
        // It may have changed since the line before, and the answers name its kind.
        if (conflict == .taken or conflict == .taken_by_folder) question.in_the_way = if (seen.kind == .directory) .taken_by_folder else .taken;
        const free = pastes.freeName(self.io, self.folder(), name, taken.is_folder, &question.free.bytes) catch |err| {
            self.message = describeError(err);
            return;
        };
        question.free.length = free.len;
        self.conflict = question;
        _ = self.held.handOver();
    }

    /// Keys while the question about a taken name is open.
    fn conflictKey(self: *Files, event: kit.KeyEvent) void {
        const question = &self.conflict.?;
        const answers = question.answers();
        switch (question.list.handleKey(event, answers.len) orelse return) {
            .select => {},
            .cancel => self.conflict = null,
            .confirm => |index| {
                const free = question.free;
                const seen = question.seen;
                self.conflict = null;
                switch (answers[index]) {
                    .keep_both => self.startPaste(free.slice(), null),
                    .replace => self.startPaste(self.taken.?.name.slice(), seen),
                    .cancel => {},
                }
            },
        }
    }

    /// Keys while a paste runs: only Esc does something. Once a move deletes the original it is
    /// too late to go back.
    fn pasteKey(self: *Files, event: kit.KeyEvent) void {
        if (!event.is(.esc) or !event.down or event.repeat) return;
        if (self.paste.progress().phase == .removing) return;
        self.is_cancelling = true;
        self.paste.cancel();
    }

    /// The paste has ended: selects the new entry, or says why there is none.
    fn finishPaste(self: *Files) void {
        self.progress = null;
        self.paste.result catch |err| {
            const trouble = self.paste.trouble.slice();
            if (err == error.SourceChanged) {
                self.dropTaken();
                return self.reread();
            }
            // The question comes again, about what is there now.
            if (err == error.Unsure) {
                self.pasteHere();
                if (self.conflict) |*question| question.is_doubtful = true;
                return;
            }
            if (trouble.len == 0) {
                self.message = describeError(err);
            } else switch (err) {
                error.AccessDenied, error.PermissionDenied => self.say("You may not use {s}.", trouble),
                error.FileNotFound => self.say("{s} is gone.", trouble),
                error.SpecialFile => self.say("{s} isn't a file.", trouble),
                else => self.say("Can't read {s}.", trouble),
            }
            return self.reread();
        };
        const name = self.paste.target_name.slice();
        if (listing.isHidden(name)) self.show_hidden = true;
        self.read(name);
        if (!self.paste.is_move) return;
        self.taken = null;
        if (self.paste.original_stays) |err| {
            std.log.info("can't delete the original: {t}", .{err});
            self.message = if (self.paste.removed == 0) "Copied, but the original stays." else "Copied. Part of the original stays.";
        }
    }

    pub fn tickInterval(self: *const Files) ?u32 {
        if (!self.paste.isRunning()) return self.preview.interval();
        // A short paste shows its result at once.
        return if (self.paste_ms < progress_after_ms) 20 else 100;
    }

    pub fn tick(self: *Files, elapsed_ms: u32) void {
        if (!self.paste.isRunning()) {
            self.lookFurther();
            return self.preview.tick(elapsed_ms);
        }
        self.paste_ms +|= elapsed_ms;
        if (self.paste.finished()) return self.finishPaste();
        if (self.paste_ms >= progress_after_ms) self.progress = self.paste.progress();
    }

    /// Before the app ends: a paste that runs is cancelled and leaves nothing half done.
    pub fn close(self: *Files) void {
        self.paste.close();
        self.preview.end();
        self.progress = null;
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

    /// Keeps the records of running copies in a folder, so that the next paste after a crash can
    /// delete what is left of them.
    pub fn keepRecords(self: *Files, records: []const u8) void {
        // Without room for the path there are no records, and nothing is deleted.
        self.records.set(records) catch {};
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
        self.refresh();
    }

    /// Back in front, such as from Terminal in the app switcher: the folder may have changed. A
    /// form keeps the entry it is about, and a paste reads the folder when it ends.
    pub fn focused(self: *Files, on: bool) void {
        if (on and self.form == null and !self.paste.isRunning()) self.refresh();
    }

    /// Puts a form in front, such as for a picture: `form` for the selected entry, with the
    /// name typed so far.
    pub fn showForm(self: *Files, form: Form, typed: []const u8) void {
        self.openForm(form);
        if (self.form == null) return;
        self.name_field.setText(typed);
    }

    /// Puts a paste of the selected entry on the screen for a picture, without doing it: the
    /// question about a taken name, or how far a copy into `target` is.
    pub fn showPaste(self: *Files, state: enum { question, copying }) void {
        self.take(false);
        self.message = null;
        switch (state) {
            .question => {
                self.conflict = .{ .free = .{}, .in_the_way = .taken };
                self.conflict.?.free.set("notes 2.md") catch unreachable;
            },
            .copying => {
                const size = 1024 * 1024;
                self.progress = .{ .phase = .copying, .bytes = 41 * size, .total_bytes = 118 * size, .entries = 12, .total_entries = 30 };
            },
        }
    }

    pub fn handleKey(self: *Files, given: kit.KeyEvent) kit.Action {
        const event = self.held.filter(given) orelse return .none;
        const in_list = self.form == null and self.conflict == null;
        // Shift doesn't change what a letter does in the list.
        const letter = if (event.key == .character) std.ascii.toLower(event.key.character) else 0;
        // There a held key moves, but opens, goes up and changes the view only once.
        const moves = switch (letter) {
            'f', 'x', 'z', 'c' => !event.ctrl,
            else => event.is(.up) or event.is(.down) or event.is(.left) or event.is(.right),
        };
        if (in_list and event.repeat and !moves) return .none;
        if (self.paste.isRunning()) {
            self.pasteKey(event);
            return .none;
        }
        if (event.down) self.message = null;
        if (self.conflict != null) {
            self.conflictKey(event);
            return .none;
        }
        // A form takes releases too: the field's input method follows held keys.
        if (self.form) |form| {
            self.formKey(form, event);
            return .none;
        }
        if (!event.down) return .none;
        if (self.preview.is_open) {
            if (!event.ctrl and !event.alt) self.previewKey(event, letter);
            return .none;
        }
        if (event.ctrl and !event.alt) switch (letter) {
            'c' => self.take(false),
            'x' => self.take(true),
            'v' => self.pasteHere(),
            else => {},
        };
        if (event.ctrl or event.alt) return .none;
        switch (event.key) {
            .character => switch (letter) {
                'f' => self.move(false),
                'x' => self.move(true),
                'z' => self.page(false),
                'c' => self.page(true),
                '.' => {
                    self.show_hidden = !self.show_hidden;
                    self.reread();
                },
                'n' => self.openForm(.new_file),
                'm' => self.openForm(.new_folder),
                'r' => self.openForm(.rename),
                'd' => self.openForm(.delete),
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
                .tab => self.key_set = switch (self.key_set) {
                    .browse => .change,
                    .change => .copy,
                    .copy => .browse,
                },
                else => {},
            },
        }
        return .none;
    }

    /// The rows in view: each name, a folder's ending in a slash, and a file's size or why an
    /// entry can't be opened.
    fn rows(self: *const Files, ui: *kit.Ui) *kit.ui.Element {
        const state: kit.ListState = .{ .selected = self.selected, .rows = visible_rows, .scroll = .as_needed, .top = self.top };
        const first = state.first(self.entries.count);
        const last = @min(first + visible_rows, self.entries.count);
        var items: [visible_rows]kit.ui.ListItem = undefined;
        for (items[0 .. last - first], first..) |*item, index| {
            const entry = self.entries.entries[index];
            var size: [16]u8 = undefined;
            const detail = if (!entry.readable) "No Access" else if (entry.kind == .file) ui.keepBytes(listing.formatSize(entry.size, &size)) else "";
            // The row's padding and the gaps around the value, on the spacing scale.
            const spare = 2 * kit.ui.Space.medium.pixels() + 2 * kit.ui.Space.large.pixels();
            const room: usize = @intCast(@divTrunc(content_width - spare - kit.mono.measure(detail), kit.mono.advance));
            var name: [max_name + 1]u8 = undefined;
            const shown = kit.fit(self.entries.name(index), room, .{ .suffix = if (entry.kind == .folder) "/" else "" }, &name);
            item.* = .{ .label = ui.keepBytes(shown), .value = if (detail.len > 0) detail else null };
        }
        return ui.listWindow(&state, items[0 .. last - first], self.entries.count, .{ .compact = true, .scroll_bar = true });
    }

    /// What the folder shows: its entries, or why there are none.
    fn folderContent(self: *const Files, ui: *kit.Ui) *kit.ui.Element {
        if (self.entries.failed) return ui.emptyState("Can't read this folder.", .{ .detail = "It may be gone, or not yours." });
        if (self.entries.count == 0 and self.entries.hidden > 0 and !self.show_hidden) {
            return ui.emptyState("It has only hidden entries.", .{ .detail = "Press . to show them." });
        }
        if (self.entries.count == 0) return ui.emptyState("This folder is empty.", .{});
        return self.rows(ui);
    }

    /// A form in front of the list: what it does, the entry or folder, and the name field,
    /// with why a name can't be used below it.
    fn formScreen(self: *const Files, ui: *kit.Ui, form: Form) void {
        const is_folder = form == .new_folder or (form == .rename and self.isSelectedFolder());
        const heading = switch (form) {
            .new_file => "New File",
            .new_folder => "New Folder",
            .rename => if (is_folder) "Rename Folder" else "Rename File",
            .delete => unreachable,
        };
        // The pair ends a long value in dots, so it stays whole here.
        var value_buffer: [paths.max_path + 2]u8 = undefined;
        const value = switch (form) {
            .new_file, .new_folder => paths.title(self.folder(), self.home(), &value_buffer),
            else => self.selectedName().?,
        };
        var title_buffer: [32]u8 = undefined;
        ui.title(ui.keepBytes(self.name_field.title(switch (form) {
            .new_file => "Files / New File",
            .new_folder => "Files / New Folder",
            else => "Files / Rename",
        }, &title_buffer)));
        ui.hint("Ent", if (form == .rename) "Rename" else "Create");
        ui.hint("Esc", "Back");
        ui.help(&.{.{ .key = "Ctrl+Spc", .action = "Input Language" }});
        ui.add(.{
            ui.column().paddingX(.small).paddingY(.medium).gap(.medium).children(.{
                ui.text(heading).color(.name),
                ui.pair(if (form == .rename) "Current Name" else "In", ui.keepBytes(value), .{}),
            }),
            ui.input(&self.name_field, "Name"),
            if (self.message) |problem| ui.text(problem).color(.highlight).paddingX(.small).paddingY(.small) else null,
        });
    }

    /// The question about a taken name, with an answer on each row.
    fn conflictScreen(self: *const Files, ui: *kit.Ui, question: *const Conflict) void {
        const taken = &self.taken.?;
        var folder_buffer: [paths.max_path + 2]u8 = undefined;
        var free_buffer: [4 * 20]u8 = undefined;
        ui.title("Files / Paste");
        ui.hints(&.{ .{ .key = "Ent", .action = "Choose" }, .{ .key = "Esc", .action = "Don't Paste" } });
        ui.help(&.{.{ .key = "F/X", .action = "Select" }});
        var labels: [3][]const u8 = undefined;
        const answers = question.answers();
        for (labels[0..answers.len], answers) |*label, answer| label.* = switch (answer) {
            .keep_both => ui.print("Keep Both, as {s}", .{kit.fit(question.free.slice(), 20, .{}, &free_buffer)}),
            .replace => if (question.in_the_way == .taken_by_folder) "Replace the Folder and All in It" else "Replace the One That Is Here",
            .cancel => "Don't Paste",
        };
        ui.add(.{
            ui.column().paddingX(.small).paddingY(.medium).gap(.medium).children(.{
                ui.text(if (question.is_doubtful) "It may be another one now." else "This name is taken.").color(.name),
                ui.pair("Name", ui.keepBytes(taken.name.slice()), .{ .label_width = 4 * kit.mono.advance }),
                ui.pair("In", ui.keepBytes(paths.title(self.folder(), self.home(), &folder_buffer)), .{ .label_width = 4 * kit.mono.advance }),
            }),
            ui.list(&question.list, labels[0..answers.len], .{ .compact = true }),
        });
    }

    /// How far a paste is that takes a while: a bar for the bytes, and the entries below it.
    fn progressScreen(self: *const Files, ui: *kit.Ui, progress: pastes.Progress) void {
        const taken = &self.taken.?;
        var folder_buffer: [paths.max_path + 2]u8 = undefined;
        var sizes: [2][16]u8 = undefined;
        ui.title(if (taken.is_cut) "Files / Moving" else "Files / Copying");
        const can_cancel = progress.phase != .removing and !self.is_cancelling;
        ui.hints(if (can_cancel) &.{.{ .key = "Esc", .action = "Cancel" }} else &.{});
        const caption = if (self.is_cancelling) "Cancelling" else switch (progress.phase) {
            .counting => ui.print("Counting: {d}", .{progress.total_entries}),
            .copying => ui.print("{s} of {s}", .{ listing.formatSize(progress.bytes, &sizes[0]), listing.formatSize(progress.total_bytes, &sizes[1]) }),
            .finishing => "Waiting for the Disk",
            .removing => "Deleting the Original",
        };
        // The files may grow while they are copied.
        const percent: u8 = switch (progress.phase) {
            .counting => 0,
            .copying => @intCast(@min(100, 100 * @as(u128, progress.bytes) / @max(1, progress.total_bytes))),
            .finishing, .removing => 100,
        };
        ui.add(.{
            ui.column().paddingX(.small).paddingY(.medium).gap(.medium).children(.{
                ui.pair("Name", ui.keepBytes(taken.name.slice()), .{ .label_width = 4 * kit.mono.advance }),
                ui.pair("To", ui.keepBytes(paths.title(self.folder(), self.home(), &folder_buffer)), .{ .label_width = 4 * kit.mono.advance }),
            }),
            ui.column().paddingX(.small).paddingY(.medium).gap(.medium).children(.{
                ui.progress(percent, .{ .caption = caption }),
                if (progress.phase != .counting and progress.total_entries > 1) ui.textf("{d} of {d} Files and Folders", .{ progress.entries, progress.total_entries }) else null,
            }),
        });
    }

    /// The keys don't fit in one bar, so Tab goes through three sets of them.
    fn listHints(self: *const Files, ui: *kit.Ui) void {
        switch (self.key_set) {
            .browse => {
                ui.hints(&.{ .{ .key = "Ent", .action = "Open" }, .{ .key = "Esc", .action = "Back" } });
                // Once an entry is taken, the next step is to paste it.
                if (self.taken) |taken| {
                    ui.hint("^V", if (taken.is_cut) "Move" else "Paste");
                } else ui.hint(".", if (self.show_hidden) "Hide" else "Hidden");
                ui.hint("Tab", "More");
            },
            .change => ui.hints(&.{
                .{ .key = "N", .action = "File" },
                .{ .key = "M", .action = "Folder" },
                .{ .key = "R", .action = "Rename" },
                .{ .key = "D", .action = "Delete" },
            }),
            .copy => ui.hints(&.{
                .{ .key = "^C", .action = "Copy" },
                .{ .key = "^X", .action = "Cut" },
                .{ .key = "^V", .action = "Paste" },
                .{ .key = "Tab", .action = "Back" },
            }),
        }
    }

    /// The keys of the list that the hint bar doesn't show, for the help: also those that Tab
    /// would bring there.
    fn listHelp(self: *const Files, ui: *kit.Ui) void {
        const has_entries = self.entries.count > 0;
        if (self.entries.count > 1) ui.help(&.{.{ .key = "F/X", .action = "Select" }});
        if (self.entries.count > visible_rows) ui.help(&.{.{ .key = "Z/C", .action = "Page" }});
        if (self.path_len > self.home_len) ui.help(&.{.{ .key = "Bksp", .action = "Parent Folder" }});
        if (self.key_set != .browse and has_entries) ui.help(&.{.{ .key = "Ent", .action = "Open" }});
        if (self.key_set != .browse or self.taken != null) ui.help(&.{.{ .key = ".", .action = if (self.show_hidden) "Hide" else "Hidden" }});
        if (self.entries.failed) return;
        if (self.key_set != .change) {
            ui.help(&.{ .{ .key = "N", .action = "New File" }, .{ .key = "M", .action = "New Folder" } });
            if (has_entries) ui.help(&.{ .{ .key = "R", .action = "Rename" }, .{ .key = "D", .action = "Delete" } });
        }
        if (self.key_set == .copy) return;
        if (has_entries) ui.help(&.{ .{ .key = "Ctrl+C", .action = "Copy" }, .{ .key = "Ctrl+X", .action = "Cut" } });
        if (self.key_set == .change or self.taken == null) ui.help(&.{.{ .key = "Ctrl+V", .action = "Paste" }});
    }

    fn previewScreen(self: *const Files, ui: *kit.Ui) void {
        ui.title(ui.keepBytes(self.selectedName() orelse ""));
        self.preview.view(ui);
        if (self.message) |message| ui.notification(message);
        ui.hints(&.{ .{ .key = "Z/C", .action = "Browse" }, .{ .key = "Esc", .action = "Back" } });
    }

    pub fn view(self: *const Files, ui: *kit.Ui) void {
        if (self.preview.is_open) return self.previewScreen(ui);
        if (self.progress) |progress| return self.progressScreen(ui, progress);
        if (self.conflict) |*question| return self.conflictScreen(ui, question);
        if (self.form) |form| if (form != .delete) return self.formScreen(ui, form);
        // The title bar cuts a long path at its start, so the folder's own name shows.
        var title: [paths.max_path + 2]u8 = undefined;
        ui.titleWith(ui.keepBytes(paths.title(self.folder(), self.home(), &title)), .{ .keep = .end });
        ui.add(self.folderContent(ui));
        if (self.form == .delete) {
            ui.confirmation(&self.question);
            return;
        }
        if (self.message) |message| ui.notification(message);
        self.listHints(ui);
        self.listHelp(ui);
    }

    /// The whole frame, for the snapshots, which draw Files outside the runtime.
    pub fn render(self: *const Files, canvas: *kit.Canvas, context: kit.Context) void {
        kit.ui.draw(self, canvas, context);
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
        var text: [paths.max_path + 2]u8 = undefined;
    };
    return paths.title(files.folder(), files.home(), &buffer.text);
}

fn startInSample(editor_folder: ?[]const u8) *Files {
    test_files.init(std.testing.io, listing.samplePath(&sample_path), editor_folder);
    return &test_files;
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

/// A temporary folder with an empty file named as Editor, and its absolute path.
fn fakeEditor(directory: *std.testing.TmpDir, buffer: []u8) ![]const u8 {
    try directory.dir.writeFile(std.testing.io, .{ .sub_path = editor_name, .data = "" });
    return buffer[0..try directory.dir.realPathFile(std.testing.io, ".", buffer)];
}

test "a long name is cut to fit, and a folder keeps its slash" {
    var buffer: [64]u8 = undefined;
    try std.testing.expectEqualStrings("notes.md", kit.fit("notes.md", 10, .{}, &buffer));
    try std.testing.expectEqualStrings("a-long-~/", kit.fit("a-long-folder", 9, .{ .suffix = "/" }, &buffer));
    try std.testing.expectEqualStrings("a-long-f~", kit.fit("a-long-file", 9, .{}, &buffer));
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

test "a deep folder's title is whole, and the title bar keeps its last folder" {
    const io = std.testing.io;
    var home = std.testing.tmpDir(.{});
    defer home.cleanup();
    try home.dir.createDirPath(io, "projects/qubix/apps/files/src");
    var home_buffer: [paths.max_path]u8 = undefined;
    test_files.init(io, home_buffer[0..try home.dir.realPathFile(io, ".", &home_buffer)], null);
    const files = &test_files;
    try files.goTo("projects/qubix/apps/files/src", null);
    const theme = kit.BuiltInTheme.default.load();
    var ui: kit.Ui = .begin(&test_canvas, .{ .theme = &theme, .status = .{} });
    files.view(&ui);
    try std.testing.expectEqualStrings("~/projects/qubix/apps/files/src/", ui.title_text.?);
    ui.end();
    var cut: [4 * kit.ui.title_room]u8 = undefined;
    try std.testing.expectEqualStrings("...bix/apps/files/src/", kit.widgets.fittedTitle(ui.title_text.?, ui.title_fit, &cut));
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

test "without Editor a message shows until the next key" {
    const files = startInSample("/no/such/folder");
    try files.goTo("", "todo.txt");
    try std.testing.expectEqual(kit.Action.none, files.handleKey(namedKey(.enter)));
    try std.testing.expectEqualStrings("Editor isn't installed.", files.message.?);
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

/// A home folder in a temporary folder, as the sample is, and a folder outside it with a file.
/// Home has a link to that folder and a link to itself. Returns home's real path.
fn makeHome(directory: *std.testing.TmpDir, buffer: []u8) ![]const u8 {
    const io = std.testing.io;
    try directory.dir.createDirPath(io, "home/photos");
    try directory.dir.createDirPath(io, "home/projects/hello");
    try directory.dir.writeFile(io, .{ .sub_path = "home/notes.md", .data = "# Notes\n" });
    try directory.dir.writeFile(io, .{ .sub_path = "home/todo.txt", .data = "- milk\n" });
    try directory.dir.writeFile(io, .{ .sub_path = "home/projects/hello/main.zig", .data = "pub fn main() void {}\n" });
    try directory.dir.createDirPath(io, "outside/inner");
    try directory.dir.writeFile(io, .{ .sub_path = "outside/keep.txt", .data = "keep" });
    try directory.dir.symLink(io, "../outside", "home/elsewhere", .{ .is_directory = true });
    try directory.dir.symLink(io, ".", "home/me", .{ .is_directory = true });
    return buffer[0..try directory.dir.realPathFile(io, "home", buffer)];
}

/// The folder outside home is whole.
fn expectOutsideKept(directory: *const std.testing.TmpDir) !void {
    const io = std.testing.io;
    var read_buffer: [8]u8 = undefined;
    try std.testing.expectEqualStrings("keep", try directory.dir.readFile(io, "outside/keep.txt", &read_buffer));
    _ = try directory.dir.statFile(io, "outside/inner", .{});
    _ = try directory.dir.statFile(io, "home", .{});
}

fn typeName(files: *Files, typed: []const u8) void {
    for (typed) |character| _ = files.handleKey(if (character == ' ') namedKey(.space) else letterKey(character));
}

test "N and M create a file and a folder, and select the new entry" {
    // Files builds paths with "/" and checks real paths against home, as on Linux, where it
    // runs. Windows writes paths with a backslash, so these checks refuse every change there.
    if (builtin.os.tag == .windows) return error.SkipZigTest;
    const io = std.testing.io;
    var directory = std.testing.tmpDir(.{});
    defer directory.cleanup();
    var home_buffer: [paths.max_path]u8 = undefined;
    test_files.init(io, try makeHome(&directory, &home_buffer), null);
    const files = &test_files;
    _ = files.handleKey(letterKey('n'));
    try std.testing.expectEqual(Form.new_file, files.form.?);
    typeName(files, "plan.txt");
    _ = files.handleKey(namedKey(.enter));
    try std.testing.expectEqual(null, files.form);
    try std.testing.expectEqualStrings("plan.txt", files.selectedName().?);
    _ = try directory.dir.statFile(io, "home/plan.txt", .{});
    _ = files.handleKey(letterKey('m'));
    typeName(files, "drafts");
    _ = files.handleKey(namedKey(.enter));
    try std.testing.expectEqualStrings("drafts", files.selectedName().?);
    try std.testing.expectEqual(listing.Kind.folder, files.entries.entries[files.selected].kind);
    // A taken name, an empty one or one with a slash says why, and the form stays.
    _ = files.handleKey(letterKey('n'));
    typeName(files, "notes.md");
    _ = files.handleKey(namedKey(.enter));
    try std.testing.expectEqualStrings("That name is taken.", files.message.?);
    try std.testing.expectEqual(Form.new_file, files.form.?);
    for (0..8) |_| _ = files.handleKey(namedKey(.backspace));
    _ = files.handleKey(namedKey(.enter));
    try std.testing.expectEqualStrings("Type a name.", files.message.?);
    typeName(files, "a/b");
    _ = files.handleKey(namedKey(.enter));
    try std.testing.expectEqualStrings("A name can't have /.", files.message.?);
    _ = files.handleKey(namedKey(.esc));
    try std.testing.expectEqual(null, files.form);
    try std.testing.expectEqualStrings("drafts", files.selectedName().?);
    // A hidden name shows the hidden entries, so that it can be selected.
    _ = files.handleKey(letterKey('n'));
    typeName(files, ".secret");
    _ = files.handleKey(namedKey(.enter));
    try std.testing.expect(files.show_hidden);
    try std.testing.expectEqualStrings(".secret", files.selectedName().?);
}

test "R renames the selected entry, which stays selected" {
    // Files builds paths with "/" and checks real paths against home, as on Linux, where it
    // runs. Windows writes paths with a backslash, so these checks refuse every change there.
    if (builtin.os.tag == .windows) return error.SkipZigTest;
    const io = std.testing.io;
    var directory = std.testing.tmpDir(.{});
    defer directory.cleanup();
    var home_buffer: [paths.max_path]u8 = undefined;
    test_files.init(io, try makeHome(&directory, &home_buffer), null);
    const files = &test_files;
    try files.goTo("", "photos");
    _ = files.handleKey(letterKey('r'));
    // The field starts with the current name.
    try std.testing.expectEqualStrings("photos", files.typedName());
    for (0..6) |_| _ = files.handleKey(namedKey(.backspace));
    typeName(files, "Hello");
    _ = files.handleKey(namedKey(.enter));
    try std.testing.expectEqualStrings("Hello", files.selectedName().?);
    try std.testing.expectError(error.FileNotFound, directory.dir.statFile(io, "home/photos", .{}));
    // Renaming onto another entry is refused, and both stay.
    try files.goTo("", "todo.txt");
    _ = files.handleKey(letterKey('r'));
    for (0..8) |_| _ = files.handleKey(namedKey(.backspace));
    typeName(files, "notes.md");
    _ = files.handleKey(namedKey(.enter));
    try std.testing.expectEqualStrings("That name is taken.", files.message.?);
    _ = files.handleKey(namedKey(.esc));
    var read_buffer: [16]u8 = undefined;
    try std.testing.expectEqualStrings("- milk\n", try directory.dir.readFile(io, "home/todo.txt", &read_buffer));
    try std.testing.expectEqualStrings("# Notes\n", try directory.dir.readFile(io, "home/notes.md", &read_buffer));
}

test "D asks first; Esc keeps the entry, Enter deletes it, and the row stays" {
    // Files builds paths with "/" and checks real paths against home, as on Linux, where it
    // runs. Windows writes paths with a backslash, so these checks refuse every change there.
    if (builtin.os.tag == .windows) return error.SkipZigTest;
    const io = std.testing.io;
    var directory = std.testing.tmpDir(.{});
    defer directory.cleanup();
    var home_buffer: [paths.max_path]u8 = undefined;
    test_files.init(io, try makeHome(&directory, &home_buffer), null);
    const files = &test_files;
    try files.goTo("", "projects");
    const row = files.selected;
    _ = files.handleKey(letterKey('d'));
    try std.testing.expectEqual(Form.delete, files.form.?);
    // Letters don't delete; only Enter does.
    typeName(files, "xyz");
    _ = files.handleKey(namedKey(.esc));
    _ = try directory.dir.statFile(io, "home/projects/hello/main.zig", .{});
    _ = files.handleKey(letterKey('d'));
    _ = files.handleKey(namedKey(.enter));
    try std.testing.expectError(error.FileNotFound, directory.dir.statFile(io, "home/projects", .{}));
    try std.testing.expectEqual(row, files.selected);
    // The last entry goes, and the selection moves up to the new last one.
    files.selected = files.entries.count - 1;
    const before_last = files.entries.name(files.selected - 1);
    var kept: [32]u8 = undefined;
    @memcpy(kept[0..before_last.len], before_last);
    _ = files.handleKey(letterKey('d'));
    _ = files.handleKey(namedKey(.enter));
    try std.testing.expectEqualStrings(kept[0..before_last.len], files.selectedName().?);
}

test "an entry that takes the name while the question is open is neither deleted nor replaced" {
    if (builtin.os.tag == .windows) return error.SkipZigTest;
    const io = std.testing.io;
    var directory = std.testing.tmpDir(.{});
    defer directory.cleanup();
    var home_buffer: [paths.max_path]u8 = undefined;
    test_files.init(io, try makeHome(&directory, &home_buffer), null);
    const files = &test_files;
    const dir = directory.dir;
    var buffer: [16]u8 = undefined;
    try files.goTo("", "todo.txt");
    _ = files.handleKey(letterKey('d'));
    try dir.rename("home/todo.txt", dir, "home/moved.txt", io);
    try dir.createDir(io, "home/todo.txt", .default_dir);
    try dir.writeFile(io, .{ .sub_path = "home/todo.txt/personal.md", .data = "mine" });
    files.focused(false);
    files.focused(true);
    _ = files.handleKey(namedKey(.enter));
    try std.testing.expectEqualStrings("mine", try dir.readFile(io, "home/todo.txt/personal.md", &buffer));
    try std.testing.expectEqualStrings("It has changed, so it stays.", files.message.?);
    try std.testing.expectEqual(null, files.form);
    // The list shows the folder now, and the next question is about it.
    try std.testing.expect(files.isSelectedFolder());
    _ = files.handleKey(letterKey('d'));
    try std.testing.expect(std.mem.indexOf(u8, files.question_text[0..], "all it holds") != null);
    _ = files.handleKey(namedKey(.esc));
    // The same for Replace.
    try dir.writeFile(io, .{ .sub_path = "home/photos/notes.md", .data = "older" });
    try files.goTo("", "notes.md");
    tap(files, ctrlKey('c'));
    try files.goTo("photos", null);
    tap(files, ctrlKey('v'));
    tap(files, letterKey('x'));
    try dir.deleteFile(io, "home/photos/notes.md");
    try dir.createDir(io, "home/photos/notes.md", .default_dir);
    try dir.writeFile(io, .{ .sub_path = "home/photos/notes.md/personal.md", .data = "mine" });
    tap(files, namedKey(.enter));
    settle(files);
    try std.testing.expectEqualStrings("mine", try dir.readFile(io, "home/photos/notes.md/personal.md", &buffer));
    try std.testing.expectEqualStrings("It has changed, so it stays.", files.message.?);
    // An entry that is gone brings no question.
    try dir.deleteTree(io, "home/photos/notes.md");
    try files.goTo("", "notes.md");
    _ = files.handleKey(letterKey('d'));
    try std.testing.expectEqual(null, files.form);
    try std.testing.expectEqualStrings("It is gone.", files.message.?);
}

/// Another entry gets the name and the time of the first one, as after a restore.
fn takeOver(dir: std.Io.Dir, comptime path: []const u8, data: []const u8) !void {
    const io = std.testing.io;
    const old = try dir.statFile(io, path, .{});
    try dir.rename(path, dir, path ++ ".aside", io);
    try dir.writeFile(io, .{ .sub_path = path, .data = data });
    try dir.setTimestamps(io, path, .{ .modify_timestamp = .init(old.mtime) });
}

test "a file with the size and the time of the first one is another file all the same" {
    if (builtin.os.tag == .windows) return error.SkipZigTest;
    const io = std.testing.io;
    var directory = std.testing.tmpDir(.{});
    defer directory.cleanup();
    var home_buffer: [paths.max_path]u8 = undefined;
    test_files.init(io, try makeHome(&directory, &home_buffer), null);
    const files = &test_files;
    const dir = directory.dir;
    var buffer: [16]u8 = undefined;
    try files.goTo("", "todo.txt");
    tap(files, letterKey('d'));
    try takeOver(dir, "home/todo.txt", "- eggs\n");
    tap(files, namedKey(.enter));
    try std.testing.expectEqualStrings("- eggs\n", try dir.readFile(io, "home/todo.txt", &buffer));
    try std.testing.expectEqualStrings("It has changed, so it stays.", files.message.?);
    // The same for Replace.
    try dir.writeFile(io, .{ .sub_path = "home/photos/notes.md", .data = "older" });
    try pasteInto(files, "notes.md", 'c', "photos");
    try takeOver(dir, "home/photos/notes.md", "other");
    tap(files, letterKey('x'));
    tap(files, namedKey(.enter));
    settle(files);
    try std.testing.expectEqualStrings("other", try dir.readFile(io, "home/photos/notes.md", &buffer));
    try std.testing.expectEqualStrings("It has changed, so it stays.", files.message.?);
}

test "Rename and Cut leave an entry alone that got the name later" {
    if (builtin.os.tag == .windows) return error.SkipZigTest;
    const io = std.testing.io;
    var directory = std.testing.tmpDir(.{});
    defer directory.cleanup();
    var home_buffer: [paths.max_path]u8 = undefined;
    test_files.init(io, try makeHome(&directory, &home_buffer), null);
    const files = &test_files;
    const dir = directory.dir;
    try files.goTo("", "todo.txt");
    tap(files, letterKey('r'));
    try dir.rename("home/todo.txt", dir, "home/aside.txt", io);
    try dir.createDir(io, "home/todo.txt", .default_dir);
    try dir.writeFile(io, .{ .sub_path = "home/todo.txt/personal.md", .data = "mine" });
    typeName(files, "2");
    tap(files, namedKey(.enter));
    _ = try dir.statFile(io, "home/todo.txt/personal.md", .{});
    try std.testing.expectEqual(null, files.form);
    try std.testing.expectEqualStrings("It has changed, so it stays.", files.message.?);
    // The list shows the folder now.
    try std.testing.expect(files.isSelectedFolder());
    // The same for a cut, whether or not something has the name in the other folder.
    for ([_]bool{ false, true }) |is_taken| {
        if (is_taken) try dir.writeFile(io, .{ .sub_path = "home/photos/notes.md", .data = "older" });
        try files.goTo("", "notes.md");
        tap(files, ctrlKey('x'));
        try dir.deleteFile(io, "home/notes.md");
        try dir.createDir(io, "home/notes.md", .default_dir);
        try dir.writeFile(io, .{ .sub_path = "home/notes.md/personal.md", .data = "mine" });
        try files.goTo("photos", null);
        tap(files, ctrlKey('v'));
        settle(files);
        _ = try dir.statFile(io, "home/notes.md/personal.md", .{});
        try std.testing.expectEqual(null, files.conflict);
        try std.testing.expectEqualStrings("notes.md changed. Take it again.", files.message.?);
        try std.testing.expectEqual(null, files.taken);
        try dir.deleteTree(io, "home/notes.md");
        try dir.writeFile(io, .{ .sub_path = "home/notes.md", .data = "# Notes\n" });
        leaveToHome(files);
        files.reread();
    }
    // A file that was written meanwhile is the same one, with new words in it.
    try files.goTo("", "notes.md");
    tap(files, ctrlKey('x'));
    try dir.writeFile(io, .{ .sub_path = "home/notes.md", .data = "# More Notes\n" });
    try files.goTo("projects", null);
    tap(files, ctrlKey('v'));
    settle(files);
    var buffer: [16]u8 = undefined;
    try std.testing.expectEqualStrings("# More Notes\n", try dir.readFile(io, "home/projects/notes.md", &buffer));
}

test "where the file system can't tell two files apart, the question comes again" {
    if (builtin.os.tag == .windows) return error.SkipZigTest;
    const io = std.testing.io;
    var directory = std.testing.tmpDir(.{});
    defer directory.cleanup();
    var home_buffer: [paths.max_path]u8 = undefined;
    test_files.init(io, try makeHome(&directory, &home_buffer), null);
    const files = &test_files;
    const dir = directory.dir;
    var buffer: [16]u8 = undefined;
    identity.is_trial_without_numbers = true;
    defer identity.is_trial_without_numbers = false;
    // Delete asks with Keep selected.
    try files.goTo("", "todo.txt");
    tap(files, letterKey('d'));
    try takeOver(dir, "home/todo.txt", "- eggs\n");
    tap(files, namedKey(.enter));
    try std.testing.expectEqual(Form.delete, files.form.?);
    try std.testing.expect(std.mem.startsWith(u8, &files.question_text, "todo.txt may be another one now."));
    tap(files, namedKey(.enter));
    try std.testing.expectEqual(null, files.form);
    try std.testing.expectEqualStrings("- eggs\n", try dir.readFile(io, "home/todo.txt", &buffer));
    // Rename keeps the name that was typed, and the next Enter is the answer.
    tap(files, letterKey('r'));
    try dir.deleteFile(io, "home/todo.txt.aside");
    try takeOver(dir, "home/todo.txt", "- figs\n");
    typeName(files, "2");
    tap(files, namedKey(.enter));
    try std.testing.expectEqual(Form.rename, files.form.?);
    try std.testing.expectEqualStrings("It may be another one. Ent renames it.", files.message.?);
    tap(files, namedKey(.enter));
    try std.testing.expectEqualStrings("- figs\n", try dir.readFile(io, "home/todo.txt2", &buffer));
    // Cut waits for one more Ctrl+V.
    try files.goTo("", "notes.md");
    tap(files, ctrlKey('x'));
    try takeOver(dir, "home/notes.md", "# Other\n");
    try dir.writeFile(io, .{ .sub_path = "home/photos/notes.md", .data = "older" });
    try files.goTo("photos", null);
    tap(files, ctrlKey('v'));
    try std.testing.expectEqualStrings("Is it still notes.md? ^V moves it.", files.message.?);
    try std.testing.expectEqual(null, files.conflict);
    tap(files, ctrlKey('v'));
    // Replace asks about what is there now.
    try takeOver(dir, "home/photos/notes.md", "other");
    tap(files, letterKey('x'));
    tap(files, namedKey(.enter));
    settle(files);
    try std.testing.expect(files.conflict.?.is_doubtful);
    try std.testing.expectEqualStrings("other", try dir.readFile(io, "home/photos/notes.md", &buffer));
    tap(files, letterKey('x'));
    tap(files, namedKey(.enter));
    settle(files);
    try std.testing.expectEqualStrings("# Other\n", try dir.readFile(io, "home/photos/notes.md", &buffer));
}

test "nothing outside home is deleted: a link goes and not its folder, and a folder seen through a link can't change" {
    // Files builds paths with "/" and checks real paths against home, as on Linux, where it
    // runs. Windows writes paths with a backslash, so these checks refuse every change there.
    if (builtin.os.tag == .windows) return error.SkipZigTest;
    const io = std.testing.io;
    var directory = std.testing.tmpDir(.{});
    defer directory.cleanup();
    var home_buffer: [paths.max_path]u8 = undefined;
    test_files.init(io, try makeHome(&directory, &home_buffer), null);
    const files = &test_files;
    // Inside the link to the outside folder, nothing can be created, renamed or deleted.
    try files.goTo("elsewhere", "keep.txt");
    for ("nmrd") |key| {
        _ = files.handleKey(letterKey(key));
        try std.testing.expectEqual(null, files.form);
        try std.testing.expectEqualStrings("This folder is outside home.", files.message.?);
    }
    _ = files.handleKey(namedKey(.esc));
    // Deleting the link deletes the link only.
    try files.goTo("", "elsewhere");
    _ = files.handleKey(letterKey('d'));
    _ = files.handleKey(namedKey(.enter));
    try std.testing.expectEqual(null, files.entries.find("elsewhere"));
    try expectOutsideKept(&directory);
    // So does a link to home itself.
    try files.goTo("", "me");
    _ = files.handleKey(letterKey('d'));
    _ = files.handleKey(namedKey(.enter));
    try std.testing.expectEqual(null, files.entries.find("me"));
    try std.testing.expectEqualStrings("photos", files.entries.name(0));
    // Home itself and places beside it are never inside home.
    try std.testing.expect(files.isInsideHome(files.home()));
    var path_buffer: [paths.max_path]u8 = undefined;
    const sibling = try std.fmt.bufPrint(&path_buffer, "{s}2", .{files.home()});
    try std.testing.expect(!files.isInsideHome(sibling));
    try std.testing.expect(!files.isInsideHome(files.home()[0..paths.parentLength(files.home())]));
}

test "Tab swaps the key hints, and every form renders in both themes" {
    const io = std.testing.io;
    var directory = std.testing.tmpDir(.{});
    defer directory.cleanup();
    var home_buffer: [paths.max_path]u8 = undefined;
    const home_path = try makeHome(&directory, &home_buffer);
    for ([_]kit.BuiltInTheme{ .default, .orange }) |name| {
        const theme = name.load();
        const context: kit.Context = .{ .theme = &theme, .status = .{} };
        test_files.init(io, home_path, null);
        const files = &test_files;
        for ([_]KeySet{ .change, .copy, .browse }) |set| {
            _ = files.handleKey(namedKey(.tab));
            try std.testing.expectEqual(set, files.key_set);
            files.render(&test_canvas, context);
        }
        for (std.enums.values(Form)) |form| {
            files.showForm(form, "Hello");
            try std.testing.expectEqual(form, files.form.?);
            files.render(&test_canvas, context);
            _ = files.handleKey(namedKey(.esc));
        }
        // A form with a message, and a name too long to show whole.
        files.showForm(.new_file, "a-name-that-is-much-longer-than-the-field-on-the-screen");
        _ = files.handleKey(namedKey(.enter));
        files.showForm(.new_file, "");
        _ = files.handleKey(namedKey(.enter));
        files.render(&test_canvas, context);
        _ = files.handleKey(namedKey(.esc));
    }
}

/// A key that is held, as the keyboard sends it again.
fn heldKey(event: kit.KeyEvent) kit.KeyEvent {
    var again = event;
    again.repeat = true;
    return again;
}

test "a held key moves, but opens, goes up and shows hidden entries only once" {
    const files = startInSample(null);
    _ = files.handleKey(letterKey('X'));
    try std.testing.expectEqualStrings("projects", files.selectedName().?);
    _ = files.handleKey(namedKey(.enter));
    _ = files.handleKey(heldKey(namedKey(.enter)));
    try std.testing.expectEqualStrings("~/projects/", titleOf(files));
    _ = files.handleKey(namedKey(.enter));
    _ = files.handleKey(namedKey(.backspace));
    _ = files.handleKey(heldKey(namedKey(.backspace)));
    try std.testing.expectEqualStrings("~/projects/", titleOf(files));
    _ = files.handleKey(letterKey('.'));
    _ = files.handleKey(heldKey(letterKey('.')));
    try std.testing.expect(files.show_hidden);
    _ = files.handleKey(letterKey('.'));
    _ = files.handleKey(namedKey(.esc));
    _ = files.handleKey(letterKey('x'));
    _ = files.handleKey(heldKey(letterKey('x')));
    try std.testing.expectEqualStrings("todo.txt", files.selectedName().?);
}

test "the held key that opened a form types nothing in it, and Enter there opens nothing after it" {
    // Files refuses every change on Windows, as the tests above say.
    if (builtin.os.tag == .windows) return error.SkipZigTest;
    const io = std.testing.io;
    var directory = std.testing.tmpDir(.{});
    defer directory.cleanup();
    var home_buffer: [paths.max_path]u8 = undefined;
    test_files.init(io, try makeHome(&directory, &home_buffer), null);
    const files = &test_files;
    _ = files.handleKey(letterKey('m'));
    for (0..5) |_| _ = files.handleKey(heldKey(letterKey('m')));
    try std.testing.expectEqualStrings("", files.typedName());
    // A key pressed in the form repeats there.
    typeName(files, "zo");
    _ = files.handleKey(heldKey(letterKey('o')));
    try std.testing.expectEqualStrings("zoo", files.typedName());
    _ = files.handleKey(namedKey(.enter));
    _ = files.handleKey(heldKey(namedKey(.enter)));
    try std.testing.expectEqualStrings("~/", titleOf(files));
    try std.testing.expectEqualStrings("zoo", files.selectedName().?);
}

test "the question before deleting a link says that only the link goes" {
    // Files refuses every change on Windows, as the tests above say.
    if (builtin.os.tag == .windows) return error.SkipZigTest;
    var directory = std.testing.tmpDir(.{});
    defer directory.cleanup();
    var home_buffer: [paths.max_path]u8 = undefined;
    test_files.init(std.testing.io, try makeHome(&directory, &home_buffer), null);
    const files = &test_files;
    try files.goTo("", "elsewhere");
    _ = files.handleKey(letterKey('d'));
    try std.testing.expectEqualStrings("Delete the link elsewhere/? What it points to stays.", files.question.message);
    _ = files.handleKey(namedKey(.esc));
    try files.goTo("", "photos");
    _ = files.handleKey(letterKey('d'));
    try std.testing.expectEqualStrings("Delete photos/ and all it holds? It can't be undone.", files.question.message);
}

test "back in front, the folder is read again, and an entry that is gone leaves the list" {
    // Files refuses every change on Windows, as the tests above say.
    if (builtin.os.tag == .windows) return error.SkipZigTest;
    const io = std.testing.io;
    var directory = std.testing.tmpDir(.{});
    defer directory.cleanup();
    var home_buffer: [paths.max_path]u8 = undefined;
    test_files.init(io, try makeHome(&directory, &home_buffer), null);
    const files = &test_files;
    try files.goTo("", "notes.md");
    try directory.dir.writeFile(io, .{ .sub_path = "home/added.txt", .data = "" });
    files.focused(true);
    try std.testing.expect(files.entries.find("added.txt") != null);
    try std.testing.expectEqualStrings("notes.md", files.selectedName().?);
    _ = files.handleKey(letterKey('d'));
    try directory.dir.deleteFile(io, "home/notes.md");
    // The question stays about the entry it named.
    files.focused(true);
    try std.testing.expectEqualStrings("notes.md", files.selectedName().?);
    _ = files.handleKey(namedKey(.enter));
    try std.testing.expectEqualStrings("It is gone.", files.message.?);
    try std.testing.expectEqual(null, files.entries.find("notes.md"));
}

test "a folder with more entries than fit says so" {
    const io = std.testing.io;
    var home = std.testing.tmpDir(.{});
    defer home.cleanup();
    for (0..listing.max_entries + 2) |number| {
        var name: [16]u8 = undefined;
        try home.dir.writeFile(io, .{ .sub_path = try std.fmt.bufPrint(&name, "{d}", .{number}), .data = "" });
    }
    var home_buffer: [paths.max_path]u8 = undefined;
    test_files.init(io, home_buffer[0..try home.dir.realPathFile(io, ".", &home_buffer)], null);
    try std.testing.expectEqualStrings("Only 2048 of 2050 entries fit here.", test_files.message.?);
}

fn ctrlSpace() kit.KeyEvent {
    return .{ .key = .{ .named = .space }, .down = true, .ctrl = true };
}

/// Presses a key and lets it go, as a hand does.
fn tap(files: *Files, event: kit.KeyEvent) void {
    _ = files.handleKey(event);
    var up = event;
    up.down = false;
    _ = files.handleKey(up);
}

test "a name typed with Ctrl+Space and Pinyin renames to exact UTF-8" {
    // Files builds paths with "/" and checks real paths against home, as on Linux, where it
    // runs. Windows writes paths with a backslash, so these checks refuse every change there.
    if (builtin.os.tag == .windows) return error.SkipZigTest;
    const io = std.testing.io;
    var directory = std.testing.tmpDir(.{});
    defer directory.cleanup();
    var home_buffer: [paths.max_path]u8 = undefined;
    test_files.init(io, try makeHome(&directory, &home_buffer), null);
    const files = &test_files;
    try files.goTo("", "todo.txt");
    tap(files, letterKey('r'));
    for (0.."todo.txt".len) |_| tap(files, namedKey(.backspace));
    tap(files, letterKey('A'));
    tap(files, ctrlSpace());
    try std.testing.expectEqual(kit.InputLanguage.chinese, files.name_field.language());
    for ("nihao") |letter| tap(files, letterKey(letter));
    // While a word is spelled, Enter keeps the letters for the field and submits nothing.
    try std.testing.expect(files.name_field.isComposing());
    const theme = kit.BuiltInTheme.orange.load();
    files.render(&test_canvas, .{ .theme = &theme, .status = .{} });
    tap(files, letterKey('1'));
    tap(files, ctrlSpace());
    tap(files, letterKey('B'));
    try std.testing.expectEqualSlices(u8, "A\xe4\xbd\xa0\xe5\xa5\xbdB", files.typedName());
    try std.testing.expectEqual(8, files.name_field.cursor);
    tap(files, namedKey(.enter));
    try std.testing.expectEqual(null, files.form);
    try std.testing.expectEqualStrings("A\u{4f60}\u{597d}B", files.selectedName().?);
    var read_buffer: [16]u8 = undefined;
    try std.testing.expectEqualStrings("- milk\n", try directory.dir.readFile(io, "home/A\u{4f60}\u{597d}B", &read_buffer));
    // The title shows the name whole, and a long one is cut on a character.
    var buffer: [64]u8 = undefined;
    try std.testing.expectEqualStrings("A\u{4f60}\u{597d}B", kit.fit(files.selectedName().?, 6, .{}, &buffer));
    try std.testing.expectEqualStrings("A\u{4f60}~", kit.fit(files.selectedName().?, 5, .{}, &buffer));
}

/// Renames the entry with the keys of the tour: to 你好 when the word is chosen, or to nihao.
fn renameInPinyin(files: *Files, entry: []const u8, is_chosen: bool) !void {
    try files.goTo("", entry);
    tap(files, letterKey('r'));
    for (0..entry.len) |_| tap(files, namedKey(.backspace));
    if (is_chosen) tap(files, ctrlSpace());
    for ("nihao") |letter| tap(files, letterKey(letter));
    if (is_chosen) {
        tap(files, letterKey('1'));
        tap(files, ctrlSpace());
    }
    try std.testing.expect(!files.example_reached);
    tap(files, namedKey(.enter));
    try std.testing.expectEqual(null, files.form);
}

test "the tour's example is done when a folder is renamed in Chinese, and only then" {
    // As above, Windows refuses every change here.
    if (builtin.os.tag == .windows) return error.SkipZigTest;
    defer setExample("") catch {};
    const Case = struct { example: []const u8, entry: []const u8, is_chosen: bool, done: bool };
    for ([_]Case{
        .{ .example = example_name, .entry = "photos", .is_chosen = true, .done = true },
        .{ .example = example_name, .entry = "photos", .is_chosen = false, .done = false },
        .{ .example = example_name, .entry = "todo.txt", .is_chosen = true, .done = false },
        .{ .example = "store-code", .entry = "photos", .is_chosen = true, .done = false },
        .{ .example = "", .entry = "photos", .is_chosen = true, .done = false },
    }) |case| {
        try setExample(case.example);
        var directory = std.testing.tmpDir(.{});
        defer directory.cleanup();
        var home_buffer: [paths.max_path]u8 = undefined;
        test_files.init(std.testing.io, try makeHome(&directory, &home_buffer), null);
        try renameInPinyin(&test_files, case.entry, case.is_chosen);
        try std.testing.expectEqual(case.done, test_files.example_reached);
    }
}

test "the help on Fn+H has the keys that the hints leave out" {
    const files = startInSample(null);
    try expectHelp(files, "F/X");
    try expectHelp(files, "R");
    _ = files.handleKey(namedKey(.tab));
    try expectHelp(files, ".");
    try expectHelp(files, "Ctrl+X");
    _ = files.handleKey(namedKey(.tab));
    try expectHelp(files, "R");
    try files.goTo("projects", null);
    try expectHelp(files, "Bksp");
    if (builtin.os.tag == .windows) return;
    files.showForm(.new_file, "");
    try expectHelp(files, "Ctrl+Spc");
}

test "Esc cancels a word before it leaves the form, and the next form starts clean" {
    const files = startInSample(null);
    try files.goTo("", "notes.md");
    tap(files, letterKey('n'));
    tap(files, ctrlSpace());
    for ("shi") |letter| tap(files, letterKey(letter));
    tap(files, namedKey(.esc));
    try std.testing.expectEqual(Form.new_file, files.form.?);
    try std.testing.expect(!files.name_field.isComposing());
    try std.testing.expectEqualStrings("", files.typedName());
    tap(files, namedKey(.esc));
    try std.testing.expectEqual(null, files.form);
    // Ctrl+Space in the list does nothing, and letters browse again.
    tap(files, ctrlSpace());
    tap(files, letterKey('x'));
    try std.testing.expectEqualStrings("todo.txt", files.selectedName().?);
}

test "Z moves the question's focus to Keep, and Enter then keeps the entry" {
    if (builtin.os.tag == .windows) return error.SkipZigTest;
    const io = std.testing.io;
    var directory = std.testing.tmpDir(.{});
    defer directory.cleanup();
    var home_buffer: [paths.max_path]u8 = undefined;
    test_files.init(io, try makeHome(&directory, &home_buffer), null);
    const files = &test_files;
    try files.goTo("", "notes.md");
    tap(files, letterKey('d'));
    try std.testing.expectEqual(.confirm, files.question.selected);
    tap(files, letterKey('z'));
    try std.testing.expectEqual(.cancel, files.question.selected);
    tap(files, namedKey(.enter));
    try std.testing.expectEqual(null, files.form);
    _ = try directory.dir.statFile(io, "home/notes.md", .{});
    // The question opens with Delete focused again.
    tap(files, letterKey('d'));
    try std.testing.expectEqual(.confirm, files.question.selected);
}

test "Delete starts selected: a fresh Enter deletes, Esc keeps, and a held key gives nothing" {
    if (builtin.os.tag == .windows) return error.SkipZigTest;
    const io = std.testing.io;
    var directory = std.testing.tmpDir(.{});
    defer directory.cleanup();
    var home_buffer: [paths.max_path]u8 = undefined;
    test_files.init(io, try makeHome(&directory, &home_buffer), null);
    const files = &test_files;
    try files.goTo("", "notes.md");
    tap(files, letterKey('d'));
    tap(files, namedKey(.esc));
    try std.testing.expectEqual(null, files.form);
    _ = try directory.dir.statFile(io, "home/notes.md", .{});
    // The D that opened the question, and an Enter held from before, answer nothing.
    _ = files.handleKey(letterKey('d'));
    var held = letterKey('d');
    held.repeat = true;
    _ = files.handleKey(held);
    var enter = namedKey(.enter);
    enter.repeat = true;
    _ = files.handleKey(enter);
    _ = files.handleKey(.{ .key = .{ .named = .enter }, .down = false });
    // Keys that browse or quit stay with the question.
    tap(files, namedKey(.down));
    tap(files, letterKey('q'));
    try std.testing.expectEqual(Form.delete, files.form.?);
    try std.testing.expectEqualStrings("notes.md", files.selectedName().?);
    tap(files, namedKey(.enter));
    try std.testing.expectEqual(null, files.form);
    try std.testing.expectError(error.FileNotFound, directory.dir.statFile(io, "home/notes.md", .{}));
}

fn ctrlKey(letter: u8) kit.KeyEvent {
    return .{ .key = .{ .character = letter }, .down = true, .ctrl = true };
}

/// Lets time pass until the paste has ended.
fn settle(files: *Files) void {
    while (files.tickInterval()) |interval| {
        files.tick(interval);
        std.testing.io.sleep(.fromMilliseconds(1), .awake) catch {};
    }
}

/// Takes an entry of home with Ctrl+C or Ctrl+X and pastes it in a folder below home.
fn pasteInto(files: *Files, entry: []const u8, letter: u8, folder: []const u8) !void {
    try files.goTo("", entry);
    tap(files, ctrlKey(letter));
    try files.goTo(folder, null);
    tap(files, ctrlKey('v'));
    settle(files);
}

fn leaveToHome(files: *Files) void {
    while (files.path_len > files.home_len) tap(files, namedKey(.esc));
}

test "Ctrl+C and Ctrl+V copy as often as wanted, and Ctrl+X moves once" {
    // As above, Windows refuses every change here.
    if (builtin.os.tag == .windows) return error.SkipZigTest;
    const io = std.testing.io;
    var directory = std.testing.tmpDir(.{});
    defer directory.cleanup();
    var home_buffer: [paths.max_path]u8 = undefined;
    test_files.init(io, try makeHome(&directory, &home_buffer), null);
    const files = &test_files;
    tap(files, ctrlKey('v'));
    try std.testing.expectEqualStrings("First take a file with Ctrl+C.", files.message.?);
    try pasteInto(files, "notes.md", 'c', "photos");
    try std.testing.expectEqualStrings("notes.md", files.selectedName().?);
    leaveToHome(files);
    try files.goTo("projects", null);
    tap(files, ctrlKey('v'));
    settle(files);
    leaveToHome(files);
    var buffer: [16]u8 = undefined;
    for ([_][]const u8{ "home/notes.md", "home/photos/notes.md", "home/projects/notes.md" }) |path| {
        try std.testing.expectEqualStrings("# Notes\n", try directory.dir.readFile(io, path, &buffer));
    }
    // A folder with what it holds. The second Ctrl+V has nothing left to move.
    try pasteInto(files, "projects", 'x', "photos");
    try std.testing.expectEqualStrings("projects", files.selectedName().?);
    _ = try directory.dir.statFile(io, "home/photos/projects/hello/main.zig", .{});
    try std.testing.expectError(error.FileNotFound, directory.dir.statFile(io, "home/projects", .{}));
    try std.testing.expectEqual(null, files.taken);
    // The message says what the next Ctrl+V does, until the next key.
    tap(files, ctrlKey('x'));
    try std.testing.expectEqualStrings("Ctrl+V moves projects.", files.message.?);
}

test "a taken name asks: keep both, replace or don't paste" {
    if (builtin.os.tag == .windows) return error.SkipZigTest;
    const io = std.testing.io;
    var directory = std.testing.tmpDir(.{});
    defer directory.cleanup();
    var home_buffer: [paths.max_path]u8 = undefined;
    test_files.init(io, try makeHome(&directory, &home_buffer), null);
    const files = &test_files;
    try directory.dir.writeFile(io, .{ .sub_path = "home/photos/notes.md", .data = "older" });
    try pasteInto(files, "notes.md", 'c', "photos");
    try std.testing.expectEqual(3, files.conflict.?.answers().len);
    try expectHelp(files, "F/X");
    for ([_]kit.BuiltInTheme{ .default, .orange }) |name| {
        const theme = name.load();
        files.render(&test_canvas, .{ .theme = &theme, .status = .{} });
    }
    // Esc changes nothing, and neither does a held key.
    _ = files.handleKey(heldKey(namedKey(.enter)));
    tap(files, namedKey(.esc));
    try std.testing.expectEqual(null, files.conflict);
    var buffer: [16]u8 = undefined;
    try std.testing.expectEqualStrings("older", try directory.dir.readFile(io, "home/photos/notes.md", &buffer));
    // Enter keeps both.
    tap(files, ctrlKey('v'));
    tap(files, namedKey(.enter));
    settle(files);
    try std.testing.expectEqualStrings("notes 2.md", files.selectedName().?);
    try std.testing.expectEqualStrings("older", try directory.dir.readFile(io, "home/photos/notes.md", &buffer));
    try std.testing.expectEqualStrings("# Notes\n", try directory.dir.readFile(io, "home/photos/notes 2.md", &buffer));
    // The second answer replaces.
    tap(files, ctrlKey('v'));
    tap(files, letterKey('x'));
    tap(files, namedKey(.enter));
    settle(files);
    try std.testing.expectEqualStrings("notes.md", files.selectedName().?);
    try std.testing.expectEqualStrings("# Notes\n", try directory.dir.readFile(io, "home/photos/notes.md", &buffer));
    // A copy beside the original can't replace it, and there is nowhere to move it to.
    leaveToHome(files);
    try files.goTo("", "notes.md");
    tap(files, ctrlKey('c'));
    tap(files, ctrlKey('v'));
    try std.testing.expectEqual(2, files.conflict.?.answers().len);
    tap(files, letterKey('x'));
    tap(files, namedKey(.enter));
    try std.testing.expectEqual(null, files.conflict);
    try std.testing.expect(!files.paste.isRunning());
    tap(files, ctrlKey('x'));
    tap(files, ctrlKey('v'));
    try std.testing.expectEqualStrings("notes.md is already here.", files.message.?);
}

test "a paste says why it can't be: into itself, outside home, or nothing there" {
    if (builtin.os.tag == .windows) return error.SkipZigTest;
    const io = std.testing.io;
    var directory = std.testing.tmpDir(.{});
    defer directory.cleanup();
    var home_buffer: [paths.max_path]u8 = undefined;
    test_files.init(io, try makeHome(&directory, &home_buffer), null);
    const files = &test_files;
    for ("cx") |letter| {
        try pasteInto(files, "projects", letter, "projects/hello");
        try std.testing.expectEqualStrings("A folder can't go into itself.", files.message.?);
        leaveToHome(files);
        // Through a link out of home: nothing goes out.
        try pasteInto(files, "notes.md", letter, "elsewhere");
        try std.testing.expectEqualStrings("This folder is outside home.", files.message.?);
        leaveToHome(files);
    }
    try expectOutsideKept(&directory);
    try std.testing.expectError(error.FileNotFound, directory.dir.statFile(io, "outside/notes.md", .{}));
    // What is outside can't be cut, but a copy of it can come in.
    try files.goTo("elsewhere", "keep.txt");
    tap(files, ctrlKey('x'));
    try std.testing.expectEqualStrings("This folder is outside home.", files.message.?);
    tap(files, ctrlKey('c'));
    leaveToHome(files);
    tap(files, ctrlKey('v'));
    settle(files);
    try std.testing.expectEqualStrings("keep.txt", files.selectedName().?);
    try expectOutsideKept(&directory);
    // A link is copied as a link.
    try pasteInto(files, "elsewhere", 'c', "photos");
    var link_buffer: [32]u8 = undefined;
    const link_length = try directory.dir.readLink(io, "home/photos/elsewhere", &link_buffer);
    try std.testing.expectEqualStrings("../outside", link_buffer[0..link_length]);
    leaveToHome(files);
    try files.goTo("", "todo.txt");
    tap(files, ctrlKey('c'));
    try directory.dir.deleteFile(io, "home/todo.txt");
    try files.goTo("photos", null);
    tap(files, ctrlKey('v'));
    try std.testing.expectEqualStrings("todo.txt is gone.", files.message.?);
}

test "a long paste shows its progress, Esc cancels it, and other keys do nothing" {
    if (builtin.os.tag == .windows) return error.SkipZigTest;
    const io = std.testing.io;
    var directory = std.testing.tmpDir(.{});
    defer directory.cleanup();
    var home_buffer: [paths.max_path]u8 = undefined;
    test_files.init(io, try makeHome(&directory, &home_buffer), null);
    const files = &test_files;
    for ([_]bool{ true, false }) |is_cancelled| {
        files.paste.trial.holds.store(true, .release);
        try files.goTo("", "notes.md");
        tap(files, ctrlKey('c'));
        try files.goTo("photos", null);
        tap(files, ctrlKey('v'));
        try std.testing.expect(files.paste.isRunning());
        files.tick(20);
        try std.testing.expectEqual(null, files.progress);
        while (files.paste.progress().bytes == 0) io.sleep(.fromMilliseconds(1), .awake) catch {};
        files.tick(progress_after_ms);
        try std.testing.expectEqual(8, files.progress.?.bytes);
        for ([_]kit.BuiltInTheme{ .default, .orange }) |name| {
            const theme = name.load();
            files.render(&test_canvas, .{ .theme = &theme, .status = .{} });
        }
        for ([_]kit.KeyEvent{ letterKey('d'), namedKey(.enter), letterKey('n'), ctrlKey('v') }) |event| tap(files, event);
        try std.testing.expectEqual(null, files.form);
        if (is_cancelled) {
            try std.testing.expectEqual(kit.Action.none, files.handleKey(namedKey(.esc)));
            _ = files.handleKey(.{ .key = .{ .named = .esc }, .down = false });
            settle(files);
            try std.testing.expectEqualStrings("Cancelled. Nothing changed.", files.message.?);
        } else {
            // The system closes the app meanwhile.
            files.close();
        }
        try std.testing.expectEqual(null, files.progress);
        try std.testing.expectError(error.FileNotFound, directory.dir.statFile(io, "home/photos/notes.md", .{}));
        files.reread();
        try std.testing.expectEqual(0, files.entries.count + files.entries.hidden);
        leaveToHome(files);
    }
}

test "a paste that fails says why and names the file" {
    if (builtin.os.tag == .windows) return error.SkipZigTest;
    const io = std.testing.io;
    var directory = std.testing.tmpDir(.{});
    defer directory.cleanup();
    var home_buffer: [paths.max_path]u8 = undefined;
    test_files.init(io, try makeHome(&directory, &home_buffer), null);
    const files = &test_files;
    files.paste.trial.room = 3;
    try pasteInto(files, "notes.md", 'c', "photos");
    try std.testing.expectEqualStrings("The disk is full.", files.message.?);
    try std.testing.expectEqual(0, files.entries.count);
    const Case = struct { trouble: []const u8, err: anyerror, message: []const u8 };
    for ([_]Case{
        .{ .trouble = "secret.txt", .err = error.AccessDenied, .message = "You may not use secret.txt." },
        .{ .trouble = "", .err = error.AccessDenied, .message = "You have no permission here." },
        .{ .trouble = "pipe", .err = error.SpecialFile, .message = "pipe isn't a file." },
        .{ .trouble = "a-name-that-is-longer-than-its-room.txt", .err = error.FileNotFound, .message = "a-name-that-is-lo~ is gone." },
    }) |case| {
        try files.paste.trouble.set(case.trouble);
        files.paste.result = case.err;
        files.finishPaste();
        try std.testing.expectEqualStrings(case.message, files.message.?);
        // A notification is one line of the content box.
        try std.testing.expect(kit.mono.measure(case.message) <= content_width - 2 * kit.ui.Space.medium.pixels());
    }
}

test "a move whose original can't go says whether all of it stays" {
    if (builtin.os.tag == .windows) return error.SkipZigTest;
    const io = std.testing.io;
    for ([_][]const u8{ "Copied, but the original stays.", "Copied. Part of the original stays." }, 0..) |message, removals| {
        var directory = std.testing.tmpDir(.{});
        defer directory.cleanup();
        var home_buffer: [paths.max_path]u8 = undefined;
        const home = try makeHome(&directory, &home_buffer);
        try directory.dir.createDirPath(io, "home/plan/more");
        try directory.dir.writeFile(io, .{ .sub_path = "home/plan/one", .data = "one" });
        test_files.init(io, home, null);
        const files = &test_files;
        files.paste.trial.is_other_disk = true;
        files.paste.trial.removals = removals;
        try pasteInto(files, "plan", 'x', "photos");
        try std.testing.expectEqualStrings(message, files.message.?);
        try std.testing.expect(kit.mono.measure(message) <= content_width - 2 * kit.ui.Space.medium.pixels());
        var buffer: [8]u8 = undefined;
        try std.testing.expectEqualStrings("one", try directory.dir.readFile(io, "home/photos/plan/one", &buffer));
        _ = try directory.dir.statFile(io, "home/plan", .{});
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
    // Each Esc is let go before the next: a held one belongs to a word it cancelled.
    for (0..64) |_| {
        if (escape_files.handleKey(namedKey(.esc)) == .quit) return;
        _ = escape_files.handleKey(.{ .key = .{ .named = .esc }, .down = false });
    }
    return error.EscapeNeverQuits;
}

test "thousands of random keys keep every rule, and change nothing outside home" {
    // Files builds paths with "/" and checks real paths against home, as on Linux, where it
    // runs. Windows writes paths with a backslash, so these checks refuse every change there.
    if (builtin.os.tag == .windows) return error.SkipZigTest;
    const io = std.testing.io;
    var directory = std.testing.tmpDir(.{});
    defer directory.cleanup();
    var buffer: [paths.max_path]u8 = undefined;
    var home_buffer: [paths.max_path]u8 = undefined;
    // A copy of the sample, since the keys create, rename and delete.
    const home_path = try makeHome(&directory, &home_buffer);
    for ([_][]const u8{ "home/photo.png", "home/projects/a.png", "home/projects/b.png" }) |path| try writePicture(directory.dir, path, 300, 200);
    test_files.init(io, home_path, try fakeEditor(&directory, &buffer));
    const files = &test_files;
    defer files.close();
    const home = files.home();
    const theme = kit.BuiltInTheme.default.load();
    const context: kit.Context = .{ .theme = &theme, .status = .{} };
    const keys = [_]kit.KeyEvent{
        letterKey('f'),                                                letterKey('x'),                                  letterKey('z'),       letterKey('c'),
        letterKey('.'),                                                letterKey('q'),                                  namedKey(.up),        namedKey(.down),
        namedKey(.left),                                               namedKey(.right),                                namedKey(.enter),     namedKey(.enter),
        namedKey(.enter),                                              namedKey(.esc),                                  namedKey(.backspace), namedKey(.tab),
        .{ .key = .{ .character = 'x' }, .down = true, .ctrl = true }, .{ .key = .{ .named = .enter }, .down = false }, letterKey('n'),       letterKey('m'),
        letterKey('r'),                                                letterKey('d'),                                  letterKey('d'),       namedKey(.space),
        letterKey('/'),                                                ctrlSpace(),                                     letterKey('1'),       ctrlKey('c'),
        ctrlKey('x'),                                                  ctrlKey('v'),                                    ctrlKey('v'),
    };
    var prng: std.Random.DefaultPrng = .init(0xf11e5);
    const random = prng.random();
    var quits: usize = 0;
    var opens: usize = 0;
    var pictures: usize = 0;
    for (0..4000) |step| {
        switch (files.handleKey(keys[random.uintLessThan(usize, keys.len)])) {
            .none => {},
            .quit => {
                quits += 1;
                try std.testing.expectEqualStrings(home, files.folder());
            },
            // Files keeps no programs open, so it ends none, and it has one screen, so it
            // ends with quit.
            .end, .back => unreachable,
            .open => |program| {
                opens += 1;
                try std.testing.expect(std.mem.endsWith(u8, program.path, editor_name));
                try std.testing.expect(std.mem.startsWith(u8, program.argument.?, home));
                try std.Io.Dir.cwd().access(io, program.argument.?, .{ .read = true });
            },
        }
        settle(files);
        if (files.preview.is_open) pictures += 1;
        try expectRules(files, home);
        try expectOutsideKept(&directory);
        files.render(&test_canvas, context);
        if (step % 50 == 0) try expectEscapeQuits(files);
    }
    try std.testing.expect(quits > 0 and opens > 0 and pictures > 0);
}

var test_encoder: kit.png.Encoder(1640) = .{};
var test_picture: [kit.png.maxEncodedSize(1640, 1232)]u8 = undefined;

/// A picture of one colour from the theme, as PNG.
fn writePicture(dir: std.Io.Dir, path: []const u8, w: usize, h: usize) !void {
    const Plain = struct {
        colour: kit.Color,

        pub fn row(self: @This(), _: usize, rgb: []u8) void {
            for (0..rgb.len / 3) |x| rgb[x * 3 ..][0..3].* = .{ self.colour.r, self.colour.g, self.colour.b };
        }
    };
    const plain: Plain = .{ .colour = kit.BuiltInTheme.default.load().highlight };
    try dir.writeFile(std.testing.io, .{ .sub_path = path, .data = try test_encoder.encode(w, h, plain, &test_picture) });
}

test "Enter shows a picture whatever its name, Z and C go around the pictures of the folder, and Esc goes back to the list" {
    if (builtin.os.tag == .windows) return error.SkipZigTest;
    var directory = std.testing.tmpDir(.{});
    defer directory.cleanup();
    var home_buffer: [paths.max_path]u8 = undefined;
    const home = try makeHome(&directory, &home_buffer);
    // As large as a photo of Camera, and two small ones. What only looks like a picture, can't be read or is a folder is left out.
    try writePicture(directory.dir, "home/a photo", 1640, 1232);
    try writePicture(directory.dir, "home/b.png", 40, 20);
    try writePicture(directory.dir, "home/z.png", 100, 300);
    try directory.dir.writeFile(std.testing.io, .{ .sub_path = "home/c.png", .data = "no picture" });
    try directory.dir.symLink(std.testing.io, "nowhere", "home/d.png", .{});
    try directory.dir.createDirPath(std.testing.io, "home/e.png");
    test_files.init(std.testing.io, home, null);
    const files = &test_files;
    defer files.close();
    try files.goTo("", "a photo");
    for ([_]struct { kit.KeyEvent, []const u8, [2]i32 }{
        .{ namedKey(.enter), "a photo", .{ 178, 134 } },
        .{ letterKey('c'), "b.png", .{ 40, 20 } },
        .{ namedKey(.right), "z.png", .{ 45, 134 } },
        .{ heldKey(letterKey('c')), "a photo", .{ 178, 134 } },
        .{ letterKey('z'), "z.png", .{ 45, 134 } },
        .{ namedKey(.left), "b.png", .{ 40, 20 } },
    }) |case| {
        const key, const name, const size = case;
        try std.testing.expectEqual(kit.Action.none, files.handleKey(key));
        settle(files);
        try std.testing.expect(files.preview.is_open and files.preview.state() == .ready);
        try std.testing.expectEqualStrings(name, files.selectedName().?);
        // It is in the middle, whole, with the background around it.
        for ([_]kit.BuiltInTheme{ .default, .orange }) |theme_name| {
            const theme = theme_name.load();
            test_canvas.setScale(1);
            var ui: kit.Ui = .begin(&test_canvas, .{ .theme = &theme, .status = .{} });
            kit.ui.build(&ui, files);
            try std.testing.expectEqualStrings(name, ui.title_text.?);
            files.render(&test_canvas, .{ .theme = &theme, .status = .{} });
            var shown: [2]i32 = .{ 0, 0 };
            const colour = kit.BuiltInTheme.default.load().highlight;
            for (0..kit.width) |x| shown[0] += @intFromBool(std.meta.eql(colour, test_canvas.pixels[(19 + 67) * kit.width + x]));
            for (19..19 + 134) |y| shown[1] += @intFromBool(std.meta.eql(colour, test_canvas.pixels[y * kit.width + 160]));
            try std.testing.expectEqual(size, shown);
            try std.testing.expectEqual(theme.background, test_canvas.pixels[(19 + 67) * kit.width + 2]);
        }
    }
    // Other keys of the list do nothing here.
    for ([_]kit.KeyEvent{ letterKey('d'), letterKey('n'), letterKey('.'), ctrlKey('x'), namedKey(.enter), namedKey(.tab) }) |key| _ = files.handleKey(key);
    try std.testing.expect(files.preview.is_open and files.form == null and files.taken == null and !files.show_hidden);
    _ = files.handleKey(namedKey(.esc));
    try std.testing.expect(!files.preview.is_open);
    try std.testing.expectEqualStrings("b.png", files.selectedName().?);
    try std.testing.expectEqual(null, files.tickInterval());
}

test "a picture that is damaged, alone or gone says so, and the keys never wait" {
    if (builtin.os.tag == .windows) return error.SkipZigTest;
    const io = std.testing.io;
    var directory = std.testing.tmpDir(.{});
    defer directory.cleanup();
    var home_buffer: [paths.max_path]u8 = undefined;
    const home = try makeHome(&directory, &home_buffer);
    // Alone among more files than one tick looks into.
    try writePicture(directory.dir, "home/photos/photo.png", 1640, 1232);
    for (0..40) |index| {
        var name: [32]u8 = undefined;
        try directory.dir.writeFile(io, .{ .sub_path = try std.fmt.bufPrint(&name, "home/photos/note-{d}.md", .{index}), .data = "# Notes" });
    }
    test_files.init(io, home, null);
    const files = &test_files;
    defer files.close();
    try files.goTo("photos", "photo.png");
    _ = files.handleKey(namedKey(.enter));
    _ = files.handleKey(letterKey('c'));
    try std.testing.expect(files.preview.search != null and files.message == null);
    settle(files);
    try std.testing.expectEqualStrings("There is no other picture here.", files.message.?);
    try std.testing.expectEqual(.ready, files.preview.state());
    // Esc while it is read, and the same one at once after it.
    _ = files.handleKey(namedKey(.esc));
    _ = files.handleKey(namedKey(.enter));
    _ = files.handleKey(namedKey(.esc));
    try std.testing.expect(!files.preview.is_open);
    _ = files.handleKey(namedKey(.enter));
    settle(files);
    try std.testing.expectEqual(.ready, files.preview.state());
    // Another app adds one, which Z finds: back in front the list is read again.
    try writePicture(directory.dir, "home/photos/second.png", 90, 60);
    files.focused(true);
    try std.testing.expect(files.preview.is_open);
    _ = files.handleKey(letterKey('c'));
    settle(files);
    try std.testing.expectEqualStrings("second.png", files.selectedName().?);
    // Cut short, as after a power cut.
    try directory.dir.writeFile(io, .{ .sub_path = "home/photos/second.png", .data = test_picture[0..60] });
    _ = files.handleKey(namedKey(.esc));
    _ = files.handleKey(namedKey(.enter));
    settle(files);
    try std.testing.expectEqual(.failed, files.preview.state());
    const theme = kit.BuiltInTheme.default.load();
    files.render(&test_canvas, .{ .theme = &theme, .status = .{} });
    // Another app removes it.
    try directory.dir.deleteFile(io, "home/photos/second.png");
    files.focused(true);
    try std.testing.expect(!files.preview.is_open);
}
