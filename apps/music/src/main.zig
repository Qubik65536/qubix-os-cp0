//! Music: plays the songs in the user's Music folder, and what another device sends over Bluetooth.
//!
//! The folder is the one that kit.paths.music finds: QUBIX_MUSIC names another one. ffmpeg decodes
//! the songs and QUBIX_AUDIO_OUT chooses the player, see kit/audio.zig. The list of songs is kept in
//! ~/.local/state/qubix/music, and the look in ~/.config/qubix/music.conf.
//!
//! In the emulator the other device is an invented one, and so are the songs when the folder has
//! none. DBUS_SYSTEM_BUS_ADDRESS names a bus to use even there. QUBIX_HEADPHONES names a file that
//! stands for the headphone jack, and QUBIX_WPCTL a program for wpctl.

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

pub fn main(init: std.process.Init) !void {
    const io = init.io;
    const environment = init.environ_map;
    const may_use = kit.hardware.mayUse(environment);
    // An invented device plays where the radio must not be used.
    const is_sample = !may_use and environment.get("DBUS_SYSTEM_BUS_ADDRESS") == null;
    const root = kit.paths.music(io, environment, &paths[4]) orelse "";
    var settings_buffer: [512]u8 = undefined;
    const settings_path = kit.settings.path(environment, &settings_buffer);
    const is_device = builtin.os.tag == .linux and may_use;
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
