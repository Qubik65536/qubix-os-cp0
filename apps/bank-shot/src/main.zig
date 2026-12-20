//! Bank Shot: drive a rover and bounce its beam off mirrors to light both receivers.

const std = @import("std");
const kit = @import("kit");
const BankShot = @import("screen.zig").BankShot;

// Too large for the stack, with the cells of the beam.
var bank_shot: BankShot = .{};

pub fn main(init: std.process.Init) !void {
    try kit.run(init, &bank_shot);
}

test {
    _ = @import("arena.zig");
    _ = @import("screen.zig");
}
