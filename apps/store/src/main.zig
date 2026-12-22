//! Store: install, update and remove apps from a catalogue.
//!
//! QUBIX_STORE names a folder with a catalogue, such as sample/store. QUBIX_STORE_URL, or
//! `store-url` in the settings file, names a catalogue on a web server. No public one exists
//! yet, so none is set by default. Apps go into QUBIX_APPS, or else ~/.local/share/qubix/apps,
//! where Home finds them.

const std = @import("std");
const kit = @import("kit");
const Folders = @import("installed.zig").Folders;
const Source = @import("source.zig").Source;
const Store = @import("store.zig").Store;

// Too large for the stack, with the catalogue and its index.
var store: Store = undefined;
var settings_path: [1024]u8 = undefined;
var settings_text: [4096]u8 = undefined;

/// The apps folder, as Home finds it.
fn appsFolder(gpa: std.mem.Allocator, environment: *const std.process.Environ.Map) ?[]const u8 {
    if (environment.get("QUBIX_APPS")) |folder| return folder;
    const home = environment.get("HOME") orelse environment.get("USERPROFILE") orelse return null;
    return std.fs.path.join(gpa, &.{ home, ".local", "share", "qubix", "apps" }) catch null;
}

fn readSettings(io: std.Io, environment: *const std.process.Environ.Map) ?[]const u8 {
    const path = kit.settings.path(environment, &settings_path) orelse return null;
    return std.Io.Dir.cwd().readFile(io, path, &settings_text) catch null;
}

pub fn main(init: std.process.Init) !void {
    const environment = init.environ_map;
    const source = Source.choose(environment, readSettings(init.io, environment));
    const apps = appsFolder(init.arena.allocator(), environment);
    // An install or a removal that was interrupted finishes first, so the lists are right.
    if (apps) |path| Folders.init(init.io, path).recover();
    store.init(init.io, source, apps);
    defer store.close();
    try kit.run(init, &store);
}

test {
    _ = @import("apt.zig");
    _ = @import("catalogue.zig");
    _ = @import("debian.zig");
    _ = @import("installed.zig");
    _ = @import("job.zig");
    _ = @import("lists.zig");
    _ = @import("official.zig");
    _ = @import("package.zig");
    _ = @import("shelf.zig");
    _ = @import("source.zig");
    _ = @import("store.zig");
    _ = @import("text.zig");
    _ = @import("version.zig");
}
