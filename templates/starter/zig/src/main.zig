//! Opens the Counter screen first. To open a menu instead, change the root here.
const std = @import("std");
const kit = @import("kit");
const Counter = @import("screens/counter.zig").Counter;

// zig build test runs the tests of the files named here.
test {
    _ = @import("model/count.zig");
    _ = @import("screens/counter.zig");
}

pub fn main(init: std.process.Init) !void {
    var counter: Counter = .{};
    try kit.run(init, &counter);
}
