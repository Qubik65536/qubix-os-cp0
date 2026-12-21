//! Counter: a number that Z and C change, and a question before Enter resets it.
const std = @import("std");
const kit = @import("kit");

pub const Counter = struct {
    value: u16 = 7,
    /// The reset question while it is open. It takes every key until it is answered.
    question: ?kit.Confirmation = null,

    const keys = kit.Bindings(enum { less, more, reset, back }).init(.{
        .less = .repeatable(.left, "-"),
        .more = .repeatable(.right, "+"),
        .reset = .press(.enter, "reset"),
        .back = .press(.esc, "back"),
    }).group(.less, .more, "count");

    pub fn handleKey(self: *Counter, event: kit.KeyEvent) kit.Action {
        if (self.question) |*question| {
            switch (question.handleKey(event)) {
                .pending => return .none,
                .cancelled => {},
                .confirmed => self.value = 0,
            }
            // The Esc that closes the question can't also leave the counter.
            self.question = null;
            return .none;
        }
        switch (keys.match(event) orelse return .none) {
            .less => self.value -|= 1,
            .more => self.value +|= 1,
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
            .title = "counter",
            .body = b.column(.{
                b.textf("{d}", .{self.value}).font(.clock),
                b.text("count").color(.muted),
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
    try std.testing.expectEqual(8, counter.value);
    _ = try press(&counter, "z");
    try std.testing.expectEqual(7, counter.value);
}

test "the count stays between 0 and 65535" {
    var counter: Counter = .{ .value = 0 };
    _ = try press(&counter, "left");
    try std.testing.expectEqual(0, counter.value);
    _ = try press(&counter, "right");
    try std.testing.expectEqual(1, counter.value);
    counter.value = 65535;
    _ = try press(&counter, "right");
    try std.testing.expectEqual(65535, counter.value);
}

test "Enter asks first, and Keep is the starting answer" {
    var counter: Counter = .{};
    _ = try press(&counter, "enter");
    _ = try press(&counter, "enter");
    try std.testing.expect(counter.question == null and counter.value == 7);
    _ = try press(&counter, "enter");
    _ = try press(&counter, "c");
    _ = try press(&counter, "enter");
    try std.testing.expectEqual(0, counter.value);
}

test "Esc closes the question, then goes back" {
    var counter: Counter = .{};
    _ = try press(&counter, "enter");
    try std.testing.expectEqual(.none, try press(&counter, "esc"));
    try std.testing.expectEqual(.back, try press(&counter, "esc"));
}
