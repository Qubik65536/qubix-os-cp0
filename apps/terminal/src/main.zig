//! Terminal: the user's shell, in a 40-column view that wraps or an 80-column view to pan.

const std = @import("std");
const kit = @import("kit");
const ptys = @import("pty.zig");
const Terminal = @import("terminal.zig").Terminal;

// Too large for the stack, with its scrollback.
var terminal: Terminal = .{};

pub fn main(init: std.process.Init) !void {
    const command = if (ptys.supported) try ptys.Command.prepare(init.arena.allocator(), init.environ_map) else null;
    terminal.setUp(command);
    try kit.run(init, &terminal);
}

test {
    _ = @import("grid.zig");
    _ = @import("keys.zig");
    _ = @import("pty.zig");
    _ = @import("terminal.zig");
}
