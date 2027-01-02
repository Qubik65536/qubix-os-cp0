//! Bank Shot: drive a rover and bounce its beam off mirrors to light all receivers. There is one arena made by hand, and
//! thousands from a generator. What was done is kept in bank-shot.conf, in the configuration folder of the kit.

const std = @import("std");
const kit = @import("kit");
const BankShot = @import("screen.zig").BankShot;

// Too large for the stack, with the cells of the beam.
var bank_shot: BankShot = .{};
var path_buffer: [1024]u8 = undefined;

pub fn main(init: std.process.Init) !void {
    if (kit.paths.config(init.environ_map, "bank-shot.conf", &path_buffer)) |path| bank_shot.load(.{ .io = init.io, .path = path });
    try kit.run(init, &bank_shot);
}

test {
    _ = @import("levels.zig");
    _ = @import("arena.zig");
    _ = @import("generator.zig");
    _ = @import("guide.zig");
    _ = @import("menu.zig");
    _ = @import("screen.zig");
}
