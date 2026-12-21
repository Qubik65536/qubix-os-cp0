//! Editor: a text editor with tabs, syntax highlighting, undo, find and replace, and drafts
//! that recover unsaved edits after a crash.
//!
//!     editor [file ...]
//!
//! Each file named on the command line opens in a tab; Files passes one, an absolute path, as
//! the first argument. Without any, notes.md in QUBIX_HOME, or else HOME, opens. A file that
//! doesn't exist yet opens empty, and the first save creates it.

const std = @import("std");
const kit = @import("kit");
const drafts = @import("drafts.zig");
const editors = @import("editor.zig");
const Editor = editors.Editor;

// Too large for the stack: each document holds up to 256 KiB and its history.
var editor: Editor = undefined;

pub fn main(init: std.process.Init) !void {
    editor.init(init.io);
    editor.shareClipboard(init.environ_map);
    var folder_buffer: [drafts.max_path]u8 = undefined;
    if (kit.paths.state(init.environ_map, "editor", &folder_buffer)) |folder| editor.keepDrafts(folder);
    const arguments = try init.minimal.args.toSlice(init.arena.allocator());
    if (arguments.len > 1) {
        for (arguments[1..]) |path| editor.open(path);
        // The first file shows first.
        editor.current = 0;
    } else {
        const home = kit.paths.home(init.environ_map) orelse ".";
        // The kit reads the example's name only when it runs the app.
        const example = init.environ_map.get("QUBIX_EXAMPLE") orelse "";
        if (std.mem.eql(u8, example, editors.tour_example)) editor.openTourExample(home) else editor.openNotes(home);
    }
    // A draft to recover asks first.
    if (editor.firstOffer()) |index| editor.current = index;
    try kit.run(init, &editor);
}

test {
    _ = @import("drafts.zig");
    _ = @import("editor.zig");
    _ = @import("files.zig");
    _ = @import("find.zig");
    _ = @import("syntax.zig");
    _ = @import("text.zig");
}
