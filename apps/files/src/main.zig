//! Files: browse the folders of your home folder, look at pictures, open other files in Editor,
//! and create, rename, copy, move and delete files and folders inside it.

const std = @import("std");
const kit = @import("kit");
const Files = @import("files.zig").Files;

// Too large for the stack, with a folder's entries and the paths.
var files: Files = undefined;

pub fn main(init: std.process.Init) !void {
    const environment = init.environ_map;
    const start = kit.paths.home(environment) orelse "/";
    // Editor lies beside Files, as every built-in app lies beside the system.
    const editor_folder = std.process.executableDirPathAlloc(init.io, init.arena.allocator()) catch null;
    files.init(init.io, start, editor_folder);
    var records: [std.Io.Dir.max_path_bytes]u8 = undefined;
    if (kit.paths.state(environment, "files", &records)) |folder| files.keepRecords(folder);
    defer files.close();
    try kit.run(init, &files);
}

test {
    _ = @import("files.zig");
    _ = @import("identity.zig");
    _ = @import("listing.zig");
    _ = @import("paste.zig");
    _ = @import("paths.zig");
    _ = @import("preview.zig");
}
