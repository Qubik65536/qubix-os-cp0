//! Editor: a text editor with tabs, syntax highlighting, undo and find.
//!
//!     editor [file ...]
//!
//! Each file named on the command line opens in a tab; Files passes one, an absolute path, as
//! the first argument. Without any, notes.md in QUBIX_HOME, or else HOME, opens. A file that
//! doesn't exist yet opens empty, and the first save creates it.

const std = @import("std");
const kit = @import("kit");
const Editor = @import("editor.zig").Editor;

// Too large for the stack: each document holds up to 256 KiB and its history.
var editor: Editor = undefined;

pub fn main(init: std.process.Init) !void {
    editor.init(init.io);
    const arguments = try init.minimal.args.toSlice(init.arena.allocator());
    if (arguments.len > 1) {
        for (arguments[1..]) |path| editor.open(path);
        // The first file shows first.
        editor.current = 0;
    } else {
        editor.openNotes(init.environ_map.get("QUBIX_HOME") orelse init.environ_map.get("HOME") orelse ".");
    }
    try kit.run(init, &editor);
}

test {
    _ = @import("editor.zig");
    _ = @import("files.zig");
    _ = @import("find.zig");
    _ = @import("syntax.zig");
    _ = @import("text.zig");
}
