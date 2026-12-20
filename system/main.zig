//! Qubix OS, the part you see.

const std = @import("std");
const kit = @import("kit");
const Installed = @import("installed.zig").Installed;
const System = @import("system.zig").System;

// The apps live as long as the system; too large for the stack.
var installed: Installed = .{};
var settings_path: [512]u8 = undefined;
// What reading the installed apps again needs, kept from the start.
var started: std.process.Init = undefined;

/// Reads the installed apps again, such as after the Store installed one.
fn reloadApps() @import("apps.zig").Pages {
    installed.reload(started.arena.allocator(), started.io, started.environ_map);
    return installed.pages();
}

pub fn main(init: std.process.Init) !void {
    started = init;
    const arena = init.arena.allocator();
    // The built-in apps lie beside the system.
    const folder = std.process.executableDirPathAlloc(init.io, arena) catch null;
    installed.findBuiltIn(arena, init.io, folder);
    installed.load(arena, init.io, init.environ_map);
    var system: System = .{ .home = .{ .pages = installed.pages() }, .open_at_start = init.environ_map.get("QUBIX_OPEN"), .reload_apps = reloadApps };
    if (kit.settings.path(init.environ_map, &settings_path)) |path| {
        system.saved = .{ .io = init.io, .path = path };
        system.values = kit.settings.load(init.io, path);
    }
    try kit.run(init, &system);
}

test {
    _ = .{ @import("cube.zig"), @import("home.zig"), @import("installed.zig"), @import("lock.zig"), @import("quick.zig"), @import("search.zig"), @import("switcher.zig"), System };
}
