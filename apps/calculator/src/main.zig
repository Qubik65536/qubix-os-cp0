//! Calculator: expressions, variables, functions, complex numbers, bases, units and graphs,
//! with a history to reuse.

const std = @import("std");
const kit = @import("kit");
const Calculator = @import("calculator.zig").Calculator;

// Too large for the stack: the history keeps 32 lines.
var calculator: Calculator = .{};

pub fn main(init: std.process.Init) !void {
    try kit.run(init, &calculator);
}

test {
    _ = @import("calculator.zig");
    _ = @import("expression.zig");
    _ = @import("number.zig");
    _ = @import("units.zig");
    _ = @import("graph.zig");
    _ = @import("tools.zig");
}
