//! Opens the counter as the root screen. To open a menu instead, change the root here.
const std = @import("std");
const kit = @import("kit");
const Counter = @import("counter.zig").Counter;

test {
    _ = @import("counter.zig");
}

pub fn main(init: std.process.Init) !void {
    var counter: Counter = .{};
    try kit.run(init, &counter);
}
