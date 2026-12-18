//! Qubix OS, the part you see. It starts with the home screen.

const std = @import("std");
const kit = @import("kit");
const Home = @import("home.zig").Home;

pub fn main(init: std.process.Init) !void {
    var home: Home = .{};
    try kit.run(init, &home);
}

test {
    _ = Home;
}
