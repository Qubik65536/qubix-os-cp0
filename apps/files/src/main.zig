//! Files: browse the folders of your home folder, open files in Editor, and create, rename,
//! copy, move and delete files and folders inside it.

const std = @import("std");
const kit = @import("kit");
const Files = @import("files.zig").Files;

// Too large for the stack, with a folder's entries and the paths.
var files: Files = undefined;

pub fn main(init: std.process.Init) !void {
    const environment = init.environ_map;
    const start = environment.get("QUBIX_HOME") orelse environment.get("HOME") orelse "/";
    // Editor lies beside Files, as every built-in app lies beside the system.
    const editor_folder = std.process.executableDirPathAlloc(init.io, init.arena.allocator()) catch null;
    files.init(init.io, start, editor_folder);
    defer files.close();
    try kit.run(init, &files);
}

test {
    _ = @import("files.zig");
    _ = @import("listing.zig");
    _ = @import("paste.zig");
    _ = @import("paths.zig");
}
