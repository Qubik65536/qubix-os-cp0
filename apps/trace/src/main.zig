//! Trace: connect all contacts of a circuit board with one trace, around the chips. There is one board made by hand, and
//! thousands from a generator. What was done is kept in trace.conf, in the configuration folder of the kit.

const std = @import("std");
const kit = @import("kit");
const Trace = @import("screen.zig").Trace;

// Too large for the stack, with the field for a code.
var trace: Trace = .{};
var path_buffer: [1024]u8 = undefined;

pub fn main(init: std.process.Init) !void {
    if (kit.paths.config(init.environ_map, "trace.conf", &path_buffer)) |path| trace.load(.{ .io = init.io, .path = path });
    try kit.run(init, &trace);
}

test {
    _ = @import("levels.zig");
    _ = @import("board.zig");
    _ = @import("generator.zig");
    _ = @import("guide.zig");
    _ = @import("menu.zig");
    _ = @import("screen.zig");
}
