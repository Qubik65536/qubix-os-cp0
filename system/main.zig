//! Qubix OS, the part you see.

const std = @import("std");
const kit = @import("kit");
const System = @import("system.zig").System;

pub fn main(init: std.process.Init) !void {
    var system: System = .{};
    try kit.run(init, &system);
}

test {
    _ = .{ @import("cube.zig"), @import("home.zig"), @import("lock.zig"), @import("search.zig"), System };
}
