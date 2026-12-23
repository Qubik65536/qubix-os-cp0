//! Store: install, update and remove apps from a catalogue.
//!
//! QUBIX_STORE names a folder with a catalogue, such as sample/store. QUBIX_STORE_URL, or
//! `store-url` in the settings file, names a catalogue on a web server. No public one exists
//! yet, so none is set by default. Apps go into QUBIX_APPS, or else ~/.local/share/qubix/apps,
//! where Home finds them.
//!
//! Beside it is the official catalogue of the device, whose apps are Debian packages.
//! QUBIX_STORE_OFFICIAL names another registry, by a web address or as a file such as
//! sample/official/registry.json. The Store shows where such a catalogue comes from, and doesn't call
//! it official.
//!
//! In an emulator the Store installs no Debian package, unless QUBIX_HARDWARE is "real".

const std = @import("std");
const kit = @import("kit");
const Folders = @import("installed.zig").Folders;
const Source = @import("source.zig").Source;
const isWebAddress = @import("catalogue.zig").isWebAddress;
const stores = @import("store.zig");

// Too large for the stack, with the catalogue and its index.
var store: stores.Store = undefined;
var settings_path: [1024]u8 = undefined;
var settings_text: [kit.settings.max_file_size]u8 = undefined;
var state_path: [1024]u8 = undefined;
var named_address: [1][]const u8 = undefined;

/// The apps folder, as Home finds it.
fn appsFolder(gpa: std.mem.Allocator, environment: *const std.process.Environ.Map) ?[]const u8 {
    if (environment.get("QUBIX_APPS")) |folder| if (folder.len > 0) return folder;
    const home = environment.get("HOME") orelse environment.get("USERPROFILE") orelse return null;
    return std.fs.path.join(gpa, &.{ home, ".local", "share", "qubix", "apps" }) catch null;
}

fn readSettings(io: std.Io, environment: *const std.process.Environ.Map) ?[]const u8 {
    const path = kit.settings.path(environment, &settings_path) orelse return null;
    return std.Io.Dir.cwd().readFile(io, path, &settings_text) catch null;
}

/// Where the official catalogue is and what it needs. A registry that the variable names is not
/// kept, so the real one never mixes with it.
fn officialOptions(gpa: std.mem.Allocator, environment: *const std.process.Environ.Map, state: ?[]const u8) !stores.OfficialOptions {
    var options: stores.OfficialOptions = .{ .work_folder = state };
    // An arm64 computer with Linux could run these packages too, but a trial must not change it.
    if (!kit.hardware.mayUse(environment)) options.tools.is_device = false;
    if (environment.get("QUBIX_LINUX_ROOT")) |root| if (root.len > 0) {
        options.shelf.dpkg_status = try std.fs.path.join(gpa, &.{ root, "var", "lib", "dpkg", "status" });
        // With files that stand in for the system's, the real apt stays out.
        options.tools.is_device = false;
    };
    // In the emulator nothing asks for the computer's own password.
    options.tools.asks = !kit.hardware.isEmulated(environment);
    const named = environment.get("QUBIX_STORE_OFFICIAL") orelse "";
    if (isWebAddress(named)) {
        named_address = .{named};
        options.shelf.addresses = &named_address;
    } else if (named.len > 0) {
        options.shelf.file = named;
    } else if (state) |folder| options.shelf.cache = try std.fs.path.join(gpa, &.{ folder, "registry.json" });
    return options;
}

pub fn main(init: std.process.Init) !void {
    const environment = init.environ_map;
    kit.apt.guard(environment);
    const source = Source.choose(environment, readSettings(init.io, environment));
    const gpa = init.arena.allocator();
    const apps = appsFolder(gpa, environment);
    // An install or a removal that was interrupted finishes first, so the lists are right.
    if (apps) |path| Folders.init(init.io, path).recover();
    store.init(init.io, source, apps);
    const state = kit.paths.state(environment, "store", &state_path);
    store.addOfficial(try officialOptions(gpa, environment, state), if (state) |folder| try std.fs.path.join(gpa, &.{ folder, "catalogue" }) else null);
    defer store.close();
    try kit.run(init, &store);
}

test "an empty QUBIX_APPS is the usual folder" {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    var environment: std.process.Environ.Map = .init(arena.allocator());
    try environment.put("HOME", "home");
    const usual = appsFolder(arena.allocator(), &environment).?;
    try environment.put("QUBIX_APPS", "");
    try std.testing.expectEqualStrings(usual, appsFolder(arena.allocator(), &environment).?);
    try environment.put("QUBIX_APPS", "try/apps");
    try std.testing.expectEqualStrings("try/apps", appsFolder(arena.allocator(), &environment).?);
}

test "the Store installs packages on the device, and never in an emulator" {
    var environment: std.process.Environ.Map = .init(std.testing.allocator);
    defer environment.deinit();
    const on_device = (stores.OfficialOptions{}).tools.is_device;
    try std.testing.expectEqual(on_device, (try officialOptions(std.testing.allocator, &environment, null)).tools.is_device);
    for ([_][]const u8{ "QUBIX_FRAMEBUFFER", "CARDPUTER_FB" }) |name| {
        try environment.put(name, "frame");
        const options = try officialOptions(std.testing.allocator, &environment, null);
        try std.testing.expect(!options.tools.is_device and !options.tools.asks);
        _ = environment.swapRemove(name);
    }
}

test {
    _ = @import("apt.zig");
    _ = @import("catalogue.zig");
    _ = @import("installed.zig");
    _ = @import("job.zig");
    _ = @import("lists.zig");
    _ = @import("official.zig");
    _ = @import("official_screen.zig");
    _ = @import("package.zig");
    _ = @import("page.zig");
    _ = @import("shelf.zig");
    _ = @import("source.zig");
    _ = @import("store.zig");
    _ = @import("version.zig");
}
