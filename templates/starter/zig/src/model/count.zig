//! The count and its rules. It draws nothing and knows no keys, so its tests need no screen.
const std = @import("std");

pub const Count = struct {
    value: u16 = 7,

    /// One less, down to 0.
    pub fn less(self: *Count) void {
        self.value -|= 1;
    }

    /// One more, up to 65535, the most that a u16 holds.
    pub fn more(self: *Count) void {
        self.value +|= 1;
    }

    pub fn reset(self: *Count) void {
        self.value = 0;
    }
};

test "a count starts at 7 and goes up and down by one" {
    var count: Count = .{};
    try std.testing.expectEqual(7, count.value);
    count.more();
    try std.testing.expectEqual(8, count.value);
    count.less();
    try std.testing.expectEqual(7, count.value);
}

test "a count stays between 0 and 65535" {
    var count: Count = .{ .value = 0 };
    count.less();
    try std.testing.expectEqual(0, count.value);
    count.value = 65535;
    count.more();
    try std.testing.expectEqual(65535, count.value);
}

test "a reset sets the count to 0" {
    var count: Count = .{};
    count.reset();
    try std.testing.expectEqual(0, count.value);
}
