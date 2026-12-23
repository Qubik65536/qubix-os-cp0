//! Music: plays the songs in the user's Music folder, and what another device sends over Bluetooth.
//!
//! The folder is the one that kit.paths.music finds: QUBIX_MUSIC names another one. ffmpeg decodes
//! the songs and QUBIX_AUDIO_OUT chooses the player, see kit/audio.zig. The list of songs is kept in
//! ~/.local/state/qubix/music, and the look in ~/.config/qubix/music.conf.
//!
//! In the emulator the other device is an invented one, and so are the songs when the folder has
//! none. With QUBIX_HARDWARE=real it uses the Bluetooth of the computer, or of the bus that
//! DBUS_SYSTEM_BUS_ADDRESS names. QUBIX_HEADPHONES names a file that stands for the headphone jack, and
//! QUBIX_WPCTL a program for wpctl.

const builtin = @import("builtin");
const std = @import("std");
const kit = @import("kit");
const covers = @import("cover.zig");
const library = @import("library.zig");
const Music = @import("screen.zig").Music;

// Too large for the stack.
var music: Music = undefined;
var library_storage: library.Storage = undefined;
var covers_storage: covers.Storage = undefined;
/// The settings file, the look, the list of songs, the Bluetooth settings, the folder, and the covers of
/// a phone.
var paths: [6][std.Io.Dir.max_path_bytes]u8 = undefined;

/// Whether another device is an invented one: everywhere where the hardware must not be used. Music changes who may see and
/// pair with this device, also while it starts, when it was stopped before it could change that back.
fn inventsDevice(environment: *const std.process.Environ.Map) bool {
    return !kit.hardware.mayUse(environment);
}

pub fn main(init: std.process.Init) !void {
    const io = init.io;
    const environment = init.environ_map;
    const is_sample = inventsDevice(environment);
    const root = kit.paths.music(io, environment, &paths[4]) orelse "";
    var settings_buffer: [512]u8 = undefined;
    const settings_path = kit.settings.path(environment, &settings_buffer);
    const is_device = builtin.os.tag == .linux and kit.hardware.mayUse(environment);
    music.init(.{
        .io = io,
        .library = .{ .io = io, .storage = &library_storage, .root = root, .cache_path = kit.paths.state(environment, "music/songs", &paths[2]) },
        .covers = .{ .io = io, .storage = &covers_storage, .root = root },
        .playback = .init(.init(io, environment, 48000, "")),
        .receiver = .{
            .io = io,
            .is_sample = is_sample,
            .state_path = kit.paths.state(environment, "music/bluetooth", &paths[3]),
        },
        .phone_covers_path = kit.paths.runtime(environment, "phone-cover", &paths[5]),
        .headphones = .init(io, environment),
        .mute = .{ .io = io, .wpctl = environment.get("QUBIX_WPCTL") orelse if (is_device) "wpctl" else null, .is_sample = is_sample and environment.get("QUBIX_WPCTL") == null },
        .config_path = kit.paths.config(environment, "music.conf", &paths[1]),
        .settings_path = settings_path,
        .controls = .init(io, environment, null, &.{}),
        .may_invent = kit.hardware.isEmulated(environment),
    });
    music.begin(environment);
    // The programs end with the app, and Bluetooth gets its settings back.
    defer music.close();
    try kit.run(init, &music);
}

test "the address of a bus is no permission to use Bluetooth" {
    var environment: std.process.Environ.Map = .init(std.testing.allocator);
    defer environment.deinit();
    try environment.put("QUBIX_FRAMEBUFFER", "frame");
    // A desktop may have set it for every program that it starts.
    try environment.put("DBUS_SYSTEM_BUS_ADDRESS", "unix:path=/run/dbus/system_bus_socket");
    for ([_][]const u8{ "", "none", "reel" }) |wanted| {
        try environment.put("QUBIX_HARDWARE", wanted);
        try std.testing.expect(inventsDevice(&environment));
    }
    try environment.put("QUBIX_HARDWARE", "real");
    try std.testing.expect(!inventsDevice(&environment));
    // The device uses its own, unless a lesson of the tour forbids it.
    _ = environment.swapRemove("QUBIX_FRAMEBUFFER");
    try environment.put("QUBIX_HARDWARE", "");
    try std.testing.expect(!inventsDevice(&environment));
    try environment.put("QUBIX_HARDWARE", "none");
    try std.testing.expect(inventsDevice(&environment));
}

test {
    _ = @import("cassette.zig");
    _ = @import("cover.zig");
    _ = @import("headphones.zig");
    _ = @import("library.zig");
    _ = @import("look.zig");
    _ = @import("minimal.zig");
    _ = @import("phone_cover.zig");
    _ = @import("playback.zig");
    _ = @import("receiver.zig");
    _ = @import("record.zig");
    _ = @import("sample_art.zig");
    _ = @import("sample_tune.zig");
    _ = @import("screen.zig");
    _ = @import("stream_mute.zig");
    _ = @import("tags.zig");
}
