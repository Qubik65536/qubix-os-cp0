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
var settings_text: [kit.settings.max_file_size + 1]u8 = undefined;
var state_path: [1024]u8 = undefined;
var named_address: [1][]const u8 = undefined;

fn readSettings(io: std.Io, environment: *const std.process.Environ.Map) ?[]const u8 {
    const path = kit.settings.path(environment, &settings_path) orelse return null;
    return kit.settings.readLines(io, path, &settings_text) catch null;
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
    const apps = kit.paths.installedApps(gpa, environment);
    // An install or a removal that was interrupted finishes first, so the lists are right.
    if (apps) |path| Folders.init(init.io, path).recover();
    store.init(init.io, source, apps);
    const state = kit.paths.state(environment, "store", &state_path);
    store.addOfficial(try officialOptions(gpa, environment, state), if (state) |folder| try std.fs.path.join(gpa, &.{ folder, "catalogue" }) else null);
    defer store.close();
    try kit.run(init, &store);
}

test "an address that is cut off in a long settings file is no address" {
    const io = std.testing.io;
    var directory = std.testing.tmpDir(.{});
    defer directory.cleanup();
    var path: [128]u8 = undefined;
    var environment: std.process.Environ.Map = .init(std.testing.allocator);
    defer environment.deinit();
    try environment.put("QUBIX_SETTINGS", try std.fmt.bufPrint(&path, ".zig-cache/tmp/{s}/settings.conf", .{directory.sub_path}));
    try std.testing.expect(Source.choose(&environment, readSettings(io, &environment)) == .none);
    const address = "http://example.org/index";
    const line = "\nstore-url " ++ address;
    // The file just fits, with and without the end of its line, and then the line goes on.
    for ([_]struct { []const u8, []const u8, bool }{ .{ line, "", true }, .{ line, "\n", true }, .{ line, "-of-another-one\n", false } }) |case| {
        const start, const rest, const is_whole = case;
        const fits = if (is_whole) start.len + rest.len else start.len;
        var text: [kit.settings.max_file_size + 32]u8 = @splat('#');
        const at = kit.settings.max_file_size - fits;
        @memcpy(text[at..][0..start.len], start);
        @memcpy(text[at + start.len ..][0..rest.len], rest);
        try directory.dir.writeFile(io, .{ .sub_path = "settings.conf", .data = text[0 .. at + start.len + rest.len] });
        const source = Source.choose(&environment, readSettings(io, &environment));
        if (is_whole) try std.testing.expectEqualStrings(address, source.web) else try std.testing.expect(source == .none);
    }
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
    _ = @import("home.zig");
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
