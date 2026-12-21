//! Terminal: the user's shell, in a 40-column view that wraps or an 80-column view to pan.
//!
//!     qubix-terminal                          the user's shell, or fish with the Qubix profile
//!                                             when terminal.conf chooses it; Terminal quits
//!                                             when it ends
//!     qubix-terminal 'python3 convert.py'     one argument: a command line for /bin/sh -c
//!     qubix-terminal ssh -p 22 demo@host      several: a program and its arguments, unchanged
//!
//! A command runs in the home folder, as the shell does. When it ends, its screen stays with
//! its exit status until a key. One argument is how kit apps pass a command, since a program
//! they open takes one argument: they quote each word for the shell, with single quotes.

const std = @import("std");
const kit = @import("kit");
const profiles = @import("profile.zig");
const ptys = @import("pty.zig");
const Terminal = @import("terminal.zig").Terminal;

// Too large for the stack, with its scrollback. setUp gives it its values, so that the program
// file doesn't hold a megabyte of nothing.
var terminal: Terminal = undefined;

pub fn main(init: std.process.Init) !void {
    const arena = init.arena.allocator();
    const arguments = try init.minimal.args.toSlice(arena);
    const command = if (ptys.supported) try profiles.prepare(arena, init.io, init.environ_map, arguments[1..]) else null;
    terminal.setUp(command);
    terminal.shareClipboard(init.io, init.environ_map);
    try kit.run(init, &terminal);
}

test {
    _ = @import("grid.zig");
    _ = @import("keys.zig");
    _ = @import("profile.zig");
    _ = @import("pty.zig");
    _ = @import("terminal.zig");
}
