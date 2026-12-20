//! Qubix OS, the part you see.

const std = @import("std");
const kit = @import("kit");
const Installed = @import("installed.zig").Installed;
const System = @import("system.zig").System;
const walkthrough = @import("walkthrough.zig");
const wifi = @import("wifi.zig");
const Database = @import("zones.zig").Database;
const Simulation = @import("setup.zig").Simulation;

// The apps live as long as the system; too large for the stack.
var installed: Installed = .{};
var settings_path: [512]u8 = undefined;
var walkthrough_path: [512]u8 = undefined;
var simulation: Simulation = undefined;
var database: Database = undefined;
var zone_folder: [512]u8 = undefined;
var scan_path: [512]u8 = undefined;
// What reading the installed apps again needs, kept from the start.
var started: std.process.Init = undefined;

/// The Wi-Fi network this device is on, from the sample scan. The system doesn't ask Linux
/// for it yet.
fn networkName(buffer: *[32]u8) []const u8 {
    const path = simulation.scan_path orelse return "";
    const scan = wifi.readFile(started.io, path) catch return "";
    const network = scan.associated() orelse return "";
    const name = network.name();
    @memcpy(buffer[0..name.len], name);
    return buffer[0..name.len];
}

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
    var system: System = .{ .home = .{ .pages = installed.pages() }, .open_at_start = init.environ_map.get("QUBIX_OPEN"), .reload_apps = reloadApps, .network_name = networkName };
    simulation = .{ .io = init.io, .path = "", .scan_path = wifi.samplePath(init.environ_map, &scan_path) };
    const settings = kit.settings.path(init.environ_map, &settings_path);
    if (settings) |path| {
        system.saved = .{ .io = init.io, .path = path };
        system.values = kit.settings.load(init.io, path);
    }
    // The greeting on the first launch, OS setup on a fresh image, and the tour's offer until
    // it is answered.
    if (walkthrough.statePath(init.environ_map, settings, &walkthrough_path)) |path| {
        system.walkthrough_saved = .{ .io = init.io, .path = path };
        // OS setup is simulated: it scans a sample and writes what it would do beside the state
        // file. Its places come from the time zone database.
        const state_folder = std.fs.path.dirname(path) orelse ".";
        simulation.path = try std.fs.path.join(arena, &.{ state_folder, "os-setup.conf" });
        const fresh_image = walkthrough.isFreshImage(init.io, init.environ_map);
        const root = init.environ_map.get("QUBIX_LINUX_ROOT") orelse "";
        const has_database = fresh_image and database.load(init.io, root, &zone_folder);
        system.walkthrough = .atLaunch(.load(init.io, path), fresh_image, .{
            .linux = simulation.linux(),
            .database = if (has_database) &database else null,
        });
    }
    try kit.run(init, &system);
}

test {
    _ = .{ @import("cube.zig"), @import("home.zig"), @import("lessons.zig"), @import("greeting.zig"), @import("tour.zig"), @import("walkthrough.zig"), @import("setup.zig"), @import("installed.zig"), @import("lock.zig"), @import("wifi.zig"), @import("zones.zig"), @import("quick.zig"), @import("search.zig"), @import("switcher.zig"), System };
}
