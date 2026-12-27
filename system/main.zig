//! Qubix OS, the part you see.

const builtin = @import("builtin");
const std = @import("std");
const kit = @import("kit");
const Installed = @import("installed.zig").Installed;
const appsFolder = @import("installed.zig").appsFolder;
const ExternalKeyboards = @import("external_keyboards.zig").ExternalKeyboards;
const layouts = @import("layout.zig");
const leaving = @import("leaving.zig");
const max_prompt = @import("home.zig").max_prompt;
const promptOf = @import("home.zig").promptOf;
const Power = @import("power.zig").Power;
const Practice = @import("practice.zig").Practice;
const Removing = @import("removing.zig").Removing;
const seasons = @import("season.zig");
const userOf = @import("home.zig").userOf;
const System = @import("system.zig").System;
const walkthrough = @import("walkthrough.zig");
const wifi = @import("wifi.zig");
const Database = kit.zones.Database;
const Simulation = @import("setup.zig").Simulation;

// The apps live as long as the system; too large for the stack.
var installed: Installed = .{};
var settings_path: [512]u8 = undefined;
var controls: kit.DeviceControls = undefined;
var removing: Removing = undefined;
var power: Power = undefined;
var external_keyboards: ExternalKeyboards = .{};
var order_path: [512]u8 = undefined;
var walkthrough_path: [512]u8 = undefined;
var simulation: Simulation = undefined;
var database: Database = undefined;
var zone_folder: [512]u8 = undefined;
var practice: Practice = undefined;
var practice_folder: [512]u8 = undefined;
var scan_path: [512]u8 = undefined;
var prompt: [max_prompt]u8 = undefined;
// What reading the installed apps again needs, kept from the start.
var started: std.process.Init = undefined;

/// The Wi-Fi network this device is on: from the sample scan when there is one, or else from
/// Linux. In the emulator it stays unnamed, so that its pictures don't depend on the computer.
fn networkName(buffer: *[32]u8) []const u8 {
    const path = simulation.scan_path orelse
        return if (!kit.hardware.isEmulated(started.environ_map)) wifi.connectedName(started.io, buffer) else "";
    const scan = wifi.readFile(started.io, path) catch return "";
    const network = scan.associated() orelse return "";
    const name = network.name();
    @memcpy(buffer[0..name.len], name);
    return buffer[0..name.len];
}

/// The title of Home on the device: who it runs as, and the name of the device. In the emulator
/// it stays the sample, so that its pictures don't depend on the computer.
fn readPrompt(io: std.Io, environment: *const std.process.Environ.Map) ?[]const u8 {
    if (builtin.os.tag != .linux or kit.hardware.isEmulated(environment)) return null;
    var name_buffer: [80]u8 = undefined;
    const host = std.Io.Dir.cwd().readFile(io, "/proc/sys/kernel/hostname", &name_buffer) catch return null;
    var passwd_buffer: [16 * 1024]u8 = undefined;
    const passwd = std.Io.Dir.cwd().readFile(io, "/etc/passwd", &passwd_buffer) catch return null;
    const user = userOf(passwd, std.os.linux.getuid()) orelse return null;
    return promptOf(user, std.mem.trim(u8, host, " \n"), &prompt);
}

/// Reads the installed apps again, such as after the Store installed one.
fn reloadApps() []const @import("apps.zig").App {
    installed.load(started.arena.allocator(), started.io, started.environ_map);
    return installed.all();
}

fn capSeen() ?kit.cap_record.Seen {
    return kit.cap_record.read(started.io, started.environ_map);
}

fn beginKeyboards() bool {
    return external_keyboards.begin();
}

pub fn main(init: std.process.Init) !void {
    const arguments = try init.minimal.args.toSlice(init.arena.allocator());
    // Only Linux ends the device around this program, and Windows can't wait for its signal.
    if (builtin.os.tag != .windows) {
        if (arguments.len == 3 and std.mem.eql(u8, arguments[1], leaving.flag)) return leaving.run(init, arguments[2]);
    }
    started = init;
    // Removing an app runs apt, which only the device may.
    kit.apt.guard(init.environ_map);
    const arena = init.arena.allocator();
    // For the apps it opens, which look for programs such as yaegi and whisper-cli.
    if (try kit.paths.withUserPrograms(arena, init.environ_map)) |path| try init.environ_map.put("PATH", path);
    // The apps that come with the system lie beside it.
    const folder = std.process.executableDirPathAlloc(init.io, arena) catch null;
    installed.findBundled(arena, init.io, folder);
    // So does the Pinyin program, which installed apps start from their own folders.
    if (folder) |beside| try init.environ_map.put("QUBIX_PINYIN", try std.fs.path.join(arena, &.{ beside, "qubix-pinyin" }));
    // The apps that it pauses learn from this which stay in front they are in.
    try kit.front.begin(init.io, init.environ_map);
    installed.load(arena, init.io, init.environ_map);
    var system: System = .{ .home = .init(installed.all()), .open_at_start = init.environ_map.get("QUBIX_OPEN"), .reload_apps = reloadApps, .season_date = seasons.asked(init.environ_map), .network_name = networkName };
    if (readPrompt(init.io, init.environ_map)) |read| system.home.prompt = read;
    simulation = .{ .io = init.io, .path = "", .scan_path = wifi.samplePath(init.environ_map, &scan_path) };
    const settings = kit.settings.path(init.environ_map, &settings_path);
    if (settings) |path| {
        system.saved = .{ .io = init.io, .path = path };
        system.loadValues();
        if (layouts.pathBeside(path, &order_path)) |order| system.loadOrder(installed.all(), .{ .io = init.io, .path = order });
    }
    removing = .{ .place = .{ .io = init.io, .environment = init.environ_map, .apps_folder = appsFolder(arena, init.environ_map) } };
    // In the emulator nothing touches the computer's own packages.
    const may_use_hardware = kit.hardware.mayUse(init.environ_map);
    if (!may_use_hardware) removing.place.tools.is_device = false;
    if (may_use_hardware) system.cap_seen = capSeen;
    removing.start();
    system.removing = &removing;
    system.all.removed = removing.removed();
    // Nor does it turn the computer off, whatever else it may use there.
    power = .{ .io = init.io };
    if (!kit.hardware.mayTurnOff(init.environ_map)) power.program = null;
    system.power = &power;
    // The panel shows the volume and the brightness that the device has, whatever was stored.
    controls = .init(init.io, init.environ_map, settings, &system.values);
    controls.lightUp();
    controls.refresh();
    controls.levels.put(&system.values);
    system.controls = &controls;
    // The greeting on the first launch, OS setup on a fresh image, and the tour's offer until
    // it is answered.
    if (walkthrough.statePath(init.environ_map, settings, &walkthrough_path)) |path| if (walkthrough.State.load(init.io, path)) |state| {
        system.walkthrough_saved = .{ .io = init.io, .path = path };
        // OS setup is simulated: it scans a sample and writes what it would do beside the state
        // file. Its places come from the time zone database.
        const state_folder = std.fs.path.dirname(path) orelse ".";
        simulation.path = try std.fs.path.join(arena, &.{ state_folder, "os-setup.conf" });
        const fresh_image = walkthrough.isFreshImage(init.io, init.environ_map);
        const root = init.environ_map.get("QUBIX_LINUX_ROOT") orelse "";
        const has_database = fresh_image and database.load(init.io, root, &zone_folder);
        system.walkthrough = .atLaunch(state, fresh_image, .{
            .linux = simulation.linux(),
            .database = if (has_database) &database else null,
        });
    } else |err| std.log.info("can't read {s}: {t}", .{ path, err });
    // The lessons of the tour work with samples, in a folder of their own.
    if (kit.paths.state(init.environ_map, "practice", &practice_folder)) |place| {
        practice = .{ .io = init.io, .folder = place, .settings_path = settings };
        practice.clear();
        system.practice = &practice;
    }
    // An emulator has the keyboard of its computer.
    if (settings) |path| if (!kit.hardware.isEmulated(init.environ_map)) {
        if (!external_keyboards.start(init.io, kit.keyboard.devicePath(init.environ_map), path)) system.start_later = beginKeyboards;
    };
    defer external_keyboards.stop();
    try kit.run(init, &system);
    // A change made just before the end still reaches the device.
    controls.finish();
    removing.stop();
}

test {
    _ = .{ @import("all.zig"), @import("cube.zig"), @import("home.zig"), @import("layout.zig"), @import("leaving.zig"), @import("lessons.zig"), @import("greeting.zig"), @import("tour.zig"), @import("walkthrough.zig"), @import("setup.zig"), @import("installed.zig"), @import("desktop.zig"), @import("strings.zig"), @import("external_keyboards.zig"), @import("removal.zig"), @import("repack.zig"), @import("removing.zig"), @import("lock.zig"), @import("power.zig"), @import("practice.zig"), @import("wifi.zig"), @import("quick.zig"), @import("search.zig"), @import("season.zig"), @import("switcher.zig"), System };
}
