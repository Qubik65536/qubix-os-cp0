//! The Counter screen: a count that Z and C change, and a question before Enter resets it.
const std = @import("std");
const kit = @import("kit");
const Count = @import("../model/count.zig").Count;

pub const Counter = struct {
    count: Count = .{},
    /// The reset question while it is open. It takes every key until it is answered.
    question: ?kit.Confirmation = null,

    const keys = kit.Bindings(enum { less, more, reset, back }).init(.{
        .less = .repeatable(.left, "-"),
        .more = .repeatable(.right, "+"),
        .reset = .press(.enter, "Reset"),
        .back = .press(.esc, "Back"),
    }).group(.less, .more, "Count");

    pub fn handleKey(self: *Counter, event: kit.KeyEvent) kit.Action {
        if (self.question) |*question| {
            switch (question.handleKey(event)) {
                .pending => return .none,
                .cancelled => {},
                .confirmed => self.count.reset(),
            }
            // The Esc that closes the question can't also leave the counter.
            self.question = null;
            return .none;
        }
        switch (keys.match(event) orelse return .none) {
            .less => self.count.less(),
            .more => self.count.more(),
            .reset => self.question = .init(.{
                .message = "Reset the count to 0?",
                .confirm_label = "Reset",
                .cancel_label = "Keep",
                // Keep starts selected, so a second Enter keeps the count.
                .default_choice = .cancel,
            }),
            .back => return .back,
        }
        return .none;
    }

    pub fn view(self: *const Counter, b: kit.Builder) kit.Screen {
        return .{
            .title = "Counter",
            .body = b.column(.{
                b.textf("{d}", .{self.count.value}).font(.clock),
                b.text("Count").color(.muted),
            }).gap(.medium).center().grow(),
            .hints = keys.hints(),
            .modal = if (self.question) |*question| b.dialog(question) else null,
        };
    }
};

/// Presses a key as the emulator sends it, such as "c" or "enter".
fn press(counter: *Counter, comptime key: []const u8) !kit.Action {
    const event = try kit.Event.parse("key down " ++ key);
    return counter.handleKey(event.key);
}

test "C adds one and Z takes one away" {
    var counter: Counter = .{};
    _ = try press(&counter, "c");
    try std.testing.expectEqual(8, counter.count.value);
    _ = try press(&counter, "z");
    try std.testing.expectEqual(7, counter.count.value);
}

test "Right and Left do the same" {
    var counter: Counter = .{};
    _ = try press(&counter, "right");
    try std.testing.expectEqual(8, counter.count.value);
    _ = try press(&counter, "left");
    try std.testing.expectEqual(7, counter.count.value);
}

test "Enter asks first, and Keep is the starting answer" {
    var counter: Counter = .{};
    _ = try press(&counter, "enter");
    _ = try press(&counter, "enter");
    try std.testing.expect(counter.question == null and counter.count.value == 7);
    _ = try press(&counter, "enter");
    _ = try press(&counter, "c");
    _ = try press(&counter, "enter");
    try std.testing.expectEqual(0, counter.count.value);
}

test "Esc closes the question, then goes back" {
    var counter: Counter = .{};
    _ = try press(&counter, "enter");
    try std.testing.expectEqual(.none, try press(&counter, "esc"));
    try std.testing.expectEqual(.back, try press(&counter, "esc"));
}
