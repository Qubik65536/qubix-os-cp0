//! Invite: find a guest by typing part of the name, then write a note and the number of guests,
//! in English or in Pinyin. Enter checks both and asks before sending; Edit goes back to the same
//! field with the draft as it was. Built with kit.Form, kit.Confirmation, a text field and a list.
const std = @import("std");
const kit = @import("kit");

/// The guests that search finds, in English and in Chinese.
pub const guests = [_][]const u8{ "Ana Silva", "Ben Okafor", "Chen Jie", "Lena Wolf", "Li Lei", "李雷", "王芳", "张伟" };
/// The most guests one invitation may bring.
pub const max_guests = 4;

/// The guests whose name contains the query, whatever the case of its letters, in list order.
/// An empty query finds everyone.
fn matching(query: []const u8, found: *[guests.len][]const u8) []const []const u8 {
    var count: usize = 0;
    for (guests) |guest| {
        if (std.ascii.findIgnoreCase(guest, query) == null) continue;
        found[count] = guest;
        count += 1;
    }
    return found[0..count];
}

pub const Invite = struct {
    pub const Draft = kit.Form(.{
        .note = kit.field("Note", kit.TextField.init(30)),
        .guests = kit.field("Guests", kit.TextField.init(2)),
    });

    /// The search, and the matches under it. Letters type, so only the arrows move.
    query: kit.TextField = .init(24),
    /// The room under the field and the count line, in whole rows: three.
    found: kit.ListState = .{
        .typing = true,
        .rows = kit.ui.rowsThatFit(kit.ui.roomLeft(&.{ kit.ui.field_height, kit.mono.lineHeight() }), kit.ui.row_height),
    },
    /// The guest whose invitation is being written. Null while searching.
    writing: ?[]const u8 = null,
    draft: Draft = .{},
    /// Why the invitation can't be sent yet. It shows until a field changes.
    problem: ?[]const u8 = null,
    question: ?kit.Confirmation = null,
    /// Invitations sent since the screen opened. This example keeps no file.
    sent: usize = 0,

    const draft_keys = kit.Bindings(enum { send, back }).init(.{
        .send = .press(.enter, "Send"),
        .back = .press(.esc, "Back"),
    });

    fn open(self: *Invite, guest: []const u8) void {
        self.writing = guest;
        self.draft = .{};
        self.problem = null;
    }

    /// The field gets every key first, releases too, so a word spelled in Pinyin keeps Enter and
    /// Esc. A changed query starts the list again from its first match.
    fn findKey(self: *Invite, event: kit.KeyEvent) kit.Action {
        switch (self.query.handleKey(event)) {
            .changed => {
                self.found.reset();
                return .none;
            },
            .used => return .none,
            .ignored => {},
        }
        var buffer: [guests.len][]const u8 = undefined;
        const found = matching(self.query.text(), &buffer);
        switch (self.found.handleKey(event, found.len) orelse return .none) {
            .select => {},
            .confirm => |row| self.open(found[row]),
            .cancel => return .back,
        }
        return .none;
    }

    /// Checks the draft before the question: a field that is wrong gets the focus and a mark.
    fn check(self: *Invite) void {
        if (std.mem.trim(u8, self.draft.value(.note), " ").len == 0) {
            self.problem = "Write a note.";
            return self.draft.reject(.note);
        }
        const count = std.fmt.parseInt(u8, self.draft.value(.guests), 10) catch 0;
        if (count < 1 or count > max_guests) {
            self.problem = std.fmt.comptimePrint("Type a number of guests from 1 to {d}.", .{max_guests});
            return self.draft.reject(.guests);
        }
        self.question = .init(.{
            .message = "Send this invitation?",
            .confirm_label = "Send",
            .cancel_label = "Edit",
            .default_choice = .confirm,
            .order = .confirm_first,
        });
    }

    fn draftKey(self: *Invite, event: kit.KeyEvent) void {
        if (self.question) |*question| {
            switch (question.handleKey(event)) {
                .pending => return,
                // The question never touched the draft or its focus, so Edit finds both as they were.
                .cancelled => {},
                .confirmed => {
                    self.sent += 1;
                    self.writing = null;
                },
            }
            self.question = null;
            return;
        }
        switch (self.draft.handleKey(event)) {
            .changed => {
                self.problem = null;
                return;
            },
            .used => return,
            .ignored => {},
        }
        switch (draft_keys.match(event) orelse return) {
            .send => self.check(),
            // Back to the search, with its query and selection as they were.
            .back => self.writing = null,
        }
    }

    pub fn handleKey(self: *Invite, event: kit.KeyEvent) kit.Action {
        if (self.writing == null) return self.findKey(event);
        self.draftKey(event);
        return .none;
    }

    fn findView(self: *const Invite, b: kit.Builder) kit.Screen {
        var buffer: [guests.len][]const u8 = undefined;
        const found = matching(self.query.text(), &buffer);
        return .{
            .title = b.format("Find {s}", .{self.query.language().label()}),
            .focus = &self.query,
            .body = b.column(.{
                b.input(&self.query, "~$"),
                b.textf("{d} of {d} Guests, {d} Invited", .{ found.len, guests.len, self.sent }).paddingX(.small),
                if (found.len == 0)
                    b.emptyState("No guest matches.", .{ .detail = "Backspace widens the search." })
                else
                    b.list(&self.found, found, .{}),
            }).gap(.screen),
            .hints = self.found.hints(found.len),
        };
    }

    fn draftView(self: *const Invite, b: kit.Builder, guest: []const u8) kit.Screen {
        const typing = self.draft.textFocus();
        const status = if (self.problem) |problem| b.text(problem).color(.highlight) else b.text("Enter checks it, then asks.");
        return .{
            .title = if (typing) |field| b.format("Invite {s}", .{field.language().label()}) else "Invite",
            .focus = typing,
            .body = b.column(.{
                b.textf("To {s}", .{guest}).color(.name).paddingX(.small),
                self.draft.view(b),
                b.spacer(),
                status.paddingX(.small),
            }).gap(.screen),
            .hints = self.draft.hints().concat(draft_keys.hints()),
            .modal = if (self.question) |*question| b.dialog(question) else null,
        };
    }

    pub fn view(self: *const Invite, b: kit.Builder) kit.Screen {
        return if (self.writing) |guest| self.draftView(b, guest) else self.findView(b);
    }
};

/// Sends a line as the emulator does, such as "key down ctrl+space".
fn send(invite: *Invite, line: []const u8) !kit.Action {
    const event = try kit.Event.parse(line);
    return invite.handleKey(event.key);
}

/// A press and its release.
fn tap(invite: *Invite, comptime key: []const u8) !void {
    _ = try send(invite, "key down " ++ key);
    _ = try send(invite, "key up " ++ key);
}

fn typeText(invite: *Invite, comptime text: []const u8) !void {
    inline for (text) |character| try tap(invite, if (character == ' ') "space" else &.{character});
}

// Too large for the stack.
var canvas: kit.Canvas = .{};
var frame: kit.Ui = undefined;
var theme: kit.Theme = undefined;

/// Draws the screen as the runtime would, checks that it built without a problem, and gives
/// the hints of its bar as "key action" pairs.
fn hintsOf(invite: *const Invite, buffer: []u8) ![]const u8 {
    theme = kit.BuiltInTheme.default.load();
    canvas.clear(theme.background);
    frame = .begin(&canvas, .{ .theme = &theme, .status = .{} });
    kit.ui.build(&frame, invite);
    frame.end();
    try std.testing.expectEqual(null, frame.problem);
    var length: usize = 0;
    for (frame.fittingHints()) |hint| {
        const written = try std.fmt.bufPrint(buffer[length..], "{s}{s} {s}", .{ if (length > 0) " " else "", hint.key, hint.action });
        length += written.len;
    }
    return buffer[0..length];
}

fn expectFound(invite: *const Invite, expected: []const []const u8) !void {
    var buffer: [guests.len][]const u8 = undefined;
    const found = matching(invite.query.text(), &buffer);
    try std.testing.expectEqual(expected.len, found.len);
    for (expected, found) |want, got| try std.testing.expectEqualStrings(want, got);
}

/// The rows the last frame shows.
fn rows(buffer: []kit.Ui.RowView) []kit.Ui.RowView {
    return frame.listedRows(buffer);
}

test "typing filters the list; no match shows the empty state and no Open hint" {
    var invite: Invite = .{};
    var hints: [128]u8 = undefined;
    var shown: [8]kit.Ui.RowView = undefined;
    try std.testing.expectEqualStrings("Fn+F/X Select Ent Open Esc Back", try hintsOf(&invite, &hints));
    // Three rows fit under the field and the count; the others scroll.
    try std.testing.expectEqual(3, rows(&shown).len);
    try typeText(&invite, "LE");
    try expectFound(&invite, &.{ "Lena Wolf", "Li Lei" });
    _ = try hintsOf(&invite, &hints);
    try std.testing.expectEqual(2, rows(&shown).len);
    try std.testing.expectEqualStrings("Lena Wolf", rows(&shown)[0].label);
    try std.testing.expect(rows(&shown)[0].selected);
    try typeText(&invite, "q");
    try expectFound(&invite, &.{});
    try std.testing.expectEqualStrings("Esc Back", try hintsOf(&invite, &hints));
    try std.testing.expectEqual(0, rows(&shown).len);
    // Enter on no match opens nothing; Backspace brings the matches back.
    try tap(&invite, "enter");
    try std.testing.expectEqual(null, invite.writing);
    try tap(&invite, "backspace");
    try expectFound(&invite, &.{ "Lena Wolf", "Li Lei" });
}

test "a changed query starts the list again from its first match" {
    var invite: Invite = .{};
    try tap(&invite, "down");
    try tap(&invite, "down");
    try std.testing.expectEqual(2, invite.found.selected);
    try typeText(&invite, "e");
    try std.testing.expectEqual(0, invite.found.selected);
    // Plain letters type, so X is text and not a move.
    try typeText(&invite, "x");
    try std.testing.expectEqualStrings("ex", invite.query.text());
}

test "Ctrl+Space types Pinyin into the search, twice back to English" {
    var invite: Invite = .{};
    try tap(&invite, "ctrl+space");
    try std.testing.expectEqual(kit.InputLanguage.chinese, invite.query.language());
    try typeText(&invite, "wang");
    try std.testing.expect(invite.query.isComposing());
    // 王 is the second candidate for wang.
    try tap(&invite, "2");
    try expectFound(&invite, &.{"王芳"});
    try tap(&invite, "ctrl+space");
    try std.testing.expectEqual(kit.InputLanguage.english, invite.query.language());
}

test "a wrong number of guests is rejected with the focus on it, then corrected" {
    var invite: Invite = .{};
    try tap(&invite, "enter");
    try std.testing.expectEqualStrings("Ana Silva", invite.writing.?);
    // An empty note comes first.
    try tap(&invite, "enter");
    try std.testing.expectEqualStrings("Write a note.", invite.problem.?);
    try std.testing.expectEqual(.note, invite.draft.focus);
    try tap(&invite, "ctrl+space");
    try typeText(&invite, "nihao");
    try tap(&invite, "1");
    try tap(&invite, "ctrl+space");
    try typeText(&invite, " Ana");
    try std.testing.expectEqualStrings("你好 Ana", invite.draft.value(.note));
    try std.testing.expectEqual(null, invite.problem);
    try tap(&invite, "down");
    try typeText(&invite, "9");
    try tap(&invite, "enter");
    try std.testing.expectEqualStrings("Type a number of guests from 1 to 4.", invite.problem.?);
    try std.testing.expectEqual(.guests, invite.draft.focus);
    try std.testing.expect(invite.draft.invalid.contains(.guests));
    try std.testing.expectEqual(null, invite.question);
    try tap(&invite, "backspace");
    try typeText(&invite, "2");
    try std.testing.expect(!invite.draft.invalid.contains(.guests));
    try tap(&invite, "enter");
    try std.testing.expect(invite.question != null);
}

/// Opens Ana's invitation and fills it in, with the focus left on Guests.
fn fill(invite: *Invite) !void {
    try tap(invite, "enter");
    try typeText(invite, "Dinner at 7");
    try tap(invite, "down");
    try typeText(invite, "2");
}

test "Edit and Esc close the question with the focus and the draft where they were" {
    var invite: Invite = .{};
    try fill(&invite);
    try tap(&invite, "enter");
    try tap(&invite, "c");
    try tap(&invite, "enter");
    try std.testing.expectEqual(null, invite.question);
    try std.testing.expectEqual(.guests, invite.draft.focus);
    try std.testing.expectEqualStrings("Dinner at 7", invite.draft.value(.note));
    try std.testing.expectEqualStrings("2", invite.draft.value(.guests));
    try std.testing.expectEqual(0, invite.sent);
    try tap(&invite, "enter");
    try tap(&invite, "esc");
    try std.testing.expectEqual(null, invite.question);
    try std.testing.expectEqualStrings("Ana Silva", invite.writing.?);
    try std.testing.expectEqual(.guests, invite.draft.focus);
    // The field has the keys again: a fresh digit types.
    try tap(&invite, "backspace");
    try typeText(&invite, "3");
    try std.testing.expectEqualStrings("3", invite.draft.value(.guests));
}

test "Send counts the invitation and returns to the search as it was" {
    var invite: Invite = .{};
    try typeText(&invite, "e");
    try tap(&invite, "down");
    try fill(&invite);
    try std.testing.expectEqualStrings("Chen Jie", invite.writing.?);
    var hints: [128]u8 = undefined;
    _ = try hintsOf(&invite, &hints);
    try tap(&invite, "enter");
    try std.testing.expect(std.mem.indexOf(u8, try hintsOf(&invite, &hints), "Send") == null);
    try tap(&invite, "enter");
    try std.testing.expectEqual(null, invite.writing);
    try std.testing.expectEqual(1, invite.sent);
    try std.testing.expectEqualStrings("e", invite.query.text());
    try std.testing.expectEqual(1, invite.found.selected);
    var shown: [8]kit.Ui.RowView = undefined;
    _ = try hintsOf(&invite, &hints);
    try std.testing.expectEqualStrings("Chen Jie", rows(&shown)[1].label);
    try std.testing.expect(rows(&shown)[1].selected);
}

test "a held Enter opens the invitation once and doesn't send it" {
    var invite: Invite = .{};
    _ = try send(&invite, "key down enter");
    _ = try send(&invite, "key repeat enter");
    _ = try send(&invite, "key repeat enter");
    _ = try send(&invite, "key up enter");
    try std.testing.expectEqualStrings("Ana Silva", invite.writing.?);
    try std.testing.expectEqual(null, invite.problem);
    try std.testing.expectEqual(null, invite.question);
}

test "Esc leaves the invitation, then the search ends the app" {
    var invite: Invite = .{};
    try fill(&invite);
    try std.testing.expectEqual(kit.Action.none, try send(&invite, "key down esc"));
    _ = try send(&invite, "key up esc");
    try std.testing.expectEqual(null, invite.writing);
    try std.testing.expectEqual(kit.Action.back, try send(&invite, "key down esc"));
}

test "both screens and the question draw in both themes" {
    for ([_]kit.BuiltInTheme{ .default, .orange }) |name| {
        theme = name.load();
        var invite: Invite = .{};
        kit.ui.draw(&invite, &canvas, .{ .theme = &theme, .status = .{} });
        try fill(&invite);
        kit.ui.draw(&invite, &canvas, .{ .theme = &theme, .status = .{} });
        try tap(&invite, "enter");
        kit.ui.draw(&invite, &canvas, .{ .theme = &theme, .status = .{} });
    }
}
