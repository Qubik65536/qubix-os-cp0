//! Key Lab: type a letter or digit to light its key and see its ASCII code, then replay the
//! last eight presses.

const std = @import("std");
const kit = @import("kit");
const KeyLab = @import("screen.zig").KeyLab;

var key_lab: KeyLab = .{};

pub fn main(init: std.process.Init) !void {
    try kit.run(init, &key_lab);
}

test {
    _ = @import("history.zig");
    _ = @import("screen.zig");
}
