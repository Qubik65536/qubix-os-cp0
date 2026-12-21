//! Confirmation: a question with two answers, such as "Reset the count?" with Keep and Reset.
//! While it is open it has every key, so nothing reaches the screen behind it. It says which
//! answer was given by name, so the meaning stays when the buttons change places or language.
//!
//!     question: ?kit.Confirmation = null,
//!
//!     if (self.question) |*question| {
//!         switch (question.handleKey(event)) {
//!             .pending => return .none,
//!             .cancelled => {},
//!             .confirmed => self.count = 0,
//!         }
//!         self.question = null;
//!         return .none;
//!     }
//!
//! Every caller names the answer that starts selected, so a reader sees what a fresh Enter does.
//! Z and C move between the answers, Enter gives the selected one and Esc cancels. Only a key
//! pressed while the question is open counts: a key held from before, such as the Enter that
//! opened it, gives nothing until it is pressed again.

const std = @import("std");
const events = @import("../event.zig");
const HeldKeys = @import("../held_keys.zig").HeldKeys;
const utf8 = @import("../utf8.zig");
const bindings = @import("bindings.zig");

const KeyEvent = events.KeyEvent;
const Hints = bindings.Hints;

pub const Confirmation = struct {
    /// An answer: the one that does the thing asked about, or the one that leaves it.
    pub const Choice = enum { confirm, cancel };
    /// What a key did: the question stays open, or the user cancelled or confirmed.
    pub const Outcome = enum { pending, cancelled, confirmed };
    /// Which answer is on the left.
    pub const Order = enum { cancel_first, confirm_first };
    pub const Keys = bindings.Bindings(enum { previous, next, choose, cancel });

    /// Z/C move, Enter chooses and Esc cancels. Esc's hint names the cancel answer, such as
    /// "esc keep".
    pub const default_keys: Keys = Keys.init(.{
        .previous = .repeatable(.left, ""),
        .next = .repeatable(.right, ""),
        .choose = .press(.enter, "choose"),
        .cancel = .press(.esc, ""),
    }).group(.previous, .next, "move");

    pub const Options = struct {
        message: []const u8,
        confirm_label: []const u8,
        cancel_label: []const u8,
        /// The answer that starts selected, and so what a fresh Enter gives. There is no
        /// default: each caller says which.
        default_choice: Choice,
        order: Order = .cancel_first,
        keys: Keys = default_keys,
        /// The confirm answer shows but can't be given, such as Apply before every choice is
        /// made. Enter on it keeps the question open; the screen says why.
        confirm_disabled: bool = false,
    };

    message: []const u8,
    confirm_label: []const u8,
    cancel_label: []const u8,
    order: Order,
    keys: Keys,
    selected: Choice,
    confirm_disabled: bool = false,
    /// The keys pressed while the question is open: only theirs repeat and release here.
    held: HeldKeys = .{},
    /// The cancel answer in small letters, for Esc's hint.
    cancel_hint: [16]u8 = undefined,
    cancel_hint_length: u8 = 0,

    /// The labels and the message must last as long as the question: constant text or text in
    /// the app's state.
    pub fn init(options: Options) Confirmation {
        var question: Confirmation = .{
            .message = options.message,
            .confirm_label = options.confirm_label,
            .cancel_label = options.cancel_label,
            .order = options.order,
            .keys = options.keys,
            .selected = options.default_choice,
            .confirm_disabled = options.confirm_disabled,
        };
        const hint = utf8.cut(options.cancel_label, question.cancel_hint.len);
        for (question.cancel_hint[0..hint.len], hint) |*small, letter| small.* = std.ascii.toLower(letter);
        question.cancel_hint_length = @intCast(hint.len);
        return question;
    }

    /// The answers in the order they show, left to right.
    pub fn answers(self: *const Confirmation) [2]Choice {
        return switch (self.order) {
            .cancel_first => .{ .cancel, .confirm },
            .confirm_first => .{ .confirm, .cancel },
        };
    }

    pub fn label(self: *const Confirmation, choice: Choice) []const u8 {
        return switch (choice) {
            .confirm => self.confirm_label,
            .cancel => self.cancel_label,
        };
    }

    /// Where the selected answer shows: 0 on the left, 1 on the right.
    pub fn selectedIndex(self: *const Confirmation) usize {
        return if (self.answers()[0] == self.selected) 0 else 1;
    }

    /// Takes every key while the question is open. A key it doesn't use, or one held from
    /// before, keeps the question open and reaches nothing else.
    pub fn handleKey(self: *Confirmation, event: KeyEvent) Outcome {
        const own = self.held.filter(event) orelse return .pending;
        switch (self.keys.match(own) orelse return .pending) {
            .previous => self.selected = self.answers()[0],
            .next => self.selected = self.answers()[1],
            .choose => return if (self.selected == .cancel) .cancelled else if (self.confirm_disabled) .pending else .confirmed,
            .cancel => return .cancelled,
        }
        return .pending;
    }

    /// The hints while the question is open. They last as long as the question.
    pub fn hints(self: *const Confirmation) Hints {
        var shown = self.keys;
        if (shown.get(.cancel).label.len == 0) shown = shown.relabel(.cancel, self.cancel_hint[0..self.cancel_hint_length]);
        // A disabled answer offers no Enter.
        if (self.confirm_disabled and self.selected == .confirm) shown = shown.relabel(.choose, "");
        return shown.hints();
    }
};

fn press(key: events.Key) KeyEvent {
    return .{ .key = key, .down = true };
}

fn release(key: events.Key) KeyEvent {
    return .{ .key = key, .down = false };
}

const enter: events.Key = .{ .named = .enter };
const esc: events.Key = .{ .named = .esc };
const left: events.Key = .{ .character = 'z' };
const right: events.Key = .{ .character = 'c' };

fn reset(default_choice: Confirmation.Choice, order: Confirmation.Order) Confirmation {
    return .init(.{ .message = "Reset the count?", .confirm_label = "Reset", .cancel_label = "Keep", .default_choice = default_choice, .order = order });
}

test "a disabled confirm answer can be selected but not given" {
    var question: Confirmation = .init(.{ .message = "Apply?", .confirm_label = "Apply", .cancel_label = "Review", .default_choice = .confirm, .confirm_disabled = true });
    try std.testing.expectEqual(.pending, question.handleKey(press(enter)));
    // No "ent choose" while the disabled answer is selected.
    try std.testing.expectEqual(2, question.hints().len);
    _ = question.handleKey(release(enter));
    _ = question.handleKey(press(left));
    try std.testing.expectEqual(3, question.hints().len);
    try std.testing.expectEqual(.cancelled, question.handleKey(press(enter)));
}

test "Enter gives the answer that starts selected, whichever side it is on" {
    for ([_]Confirmation.Order{ .cancel_first, .confirm_first }) |order| {
        var keep = reset(.cancel, order);
        try std.testing.expectEqual(.cancelled, keep.handleKey(press(enter)));
        var confirm = reset(.confirm, order);
        try std.testing.expectEqual(.confirmed, confirm.handleKey(press(enter)));
    }
}

test "moving keeps the question open, and the answer keeps its meaning on either side" {
    var question = reset(.cancel, .cancel_first);
    try std.testing.expectEqual(0, question.selectedIndex());
    try std.testing.expectEqual(.pending, question.handleKey(press(right)));
    try std.testing.expectEqual(.confirm, question.selected);
    try std.testing.expectEqual(.pending, question.handleKey(release(right)));
    try std.testing.expectEqual(.confirmed, question.handleKey(press(enter)));
    var flipped = reset(.cancel, .confirm_first);
    try std.testing.expectEqual(1, flipped.selectedIndex());
    _ = flipped.handleKey(press(left));
    try std.testing.expectEqual(.confirm, flipped.selected);
    try std.testing.expectEqualStrings("Reset", flipped.label(flipped.answers()[0]));
}

test "Esc cancels with either answer selected" {
    var question = reset(.confirm, .cancel_first);
    try std.testing.expectEqual(.cancelled, question.handleKey(press(esc)));
}

test "a key held from before the question gives nothing until it is pressed again" {
    var question = reset(.confirm, .cancel_first);
    var held = press(enter);
    held.repeat = true;
    try std.testing.expectEqual(.pending, question.handleKey(held));
    try std.testing.expectEqual(.pending, question.handleKey(release(enter)));
    // A Z held on the screen behind doesn't move the answer.
    var moving = press(left);
    moving.repeat = true;
    try std.testing.expectEqual(.pending, question.handleKey(moving));
    try std.testing.expectEqual(.confirm, question.selected);
    try std.testing.expectEqual(.confirmed, question.handleKey(press(enter)));
}

test "every other key stays with the question" {
    var question = reset(.confirm, .cancel_first);
    var shortcut = press(.{ .character = 'c' });
    shortcut.ctrl = true;
    for ([_]KeyEvent{ press(.{ .character = 'q' }), shortcut, press(.{ .named = .tab }) }) |event| {
        try std.testing.expectEqual(.pending, question.handleKey(event));
    }
    try std.testing.expectEqual(.confirm, question.selected);
}

test "the hints name the cancel answer, and follow a remap" {
    var buffer: [16]u8 = undefined;
    const question = reset(.cancel, .cancel_first);
    const hints = question.hints();
    try std.testing.expectEqualStrings("z/c", bindings.badge(hints.slice()[0].keys, &buffer));
    try std.testing.expectEqualStrings("choose", hints.slice()[1].action);
    try std.testing.expectEqualStrings("keep", hints.slice()[2].action);
    var remapped: Confirmation = .init(.{ .message = "Apply?", .confirm_label = "Apply", .cancel_label = "Review", .default_choice = .confirm, .keys = Confirmation.default_keys.remap(.choose, .space) });
    try std.testing.expectEqualStrings("spc", remapped.hints().slice()[1].keys.one.badge());
    try std.testing.expectEqual(.pending, remapped.handleKey(press(enter)));
    try std.testing.expectEqual(.confirmed, remapped.handleKey(press(.{ .named = .space })));
}
