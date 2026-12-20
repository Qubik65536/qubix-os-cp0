//! Trace: connect the three contacts of a circuit board with one trace, around the chips.

const std = @import("std");
const kit = @import("kit");
const Trace = @import("screen.zig").Trace;

var trace: Trace = .{};

pub fn main(init: std.process.Init) !void {
    try kit.run(init, &trace);
}

test {
    _ = @import("board.zig");
    _ = @import("screen.zig");
}
