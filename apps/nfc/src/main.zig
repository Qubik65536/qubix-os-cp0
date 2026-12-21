//! NFC: read tags, share what they hold, and play albums from music cards, with the NFC chip of
//! the CC1101 cap.
//!
//! QUBIX_NFC_SIM names a folder of tag images for a simulated reader, such as sample/tags.
//! QUBIX_MUSIC names the music library, ~/Music by default: Music in QUBIX_HOME, else in HOME.
//! QUBIX_OPENER names the program that opens web links, xdg-open by default.

const std = @import("std");
const kit = @import("kit");
const readers = @import("reader.zig");
const st25r3916 = @import("st25r3916.zig");
const screen = @import("screen.zig");
const Nfc = screen.Nfc;

// Too large for the stack: tag images and messages.
var nfc: Nfc = undefined;
var simulator: readers.Simulator = .{};
var device: st25r3916.Device = undefined;
var library_buffer: [1024]u8 = undefined;

pub fn main(init: std.process.Init) !void {
    const environment = init.environ_map;
    nfc = .{ .io = init.io, .opener = environment.get("QUBIX_OPENER") orelse screen.default_opener };
    if (environment.get("QUBIX_NFC_SIM")) |folder| {
        simulator.load(init.io, folder);
        nfc.reader = .{ .simulated = &simulator };
    } else if (st25r3916.Device.open(st25r3916.default_path)) |opened| {
        device = opened;
        nfc.reader = .{ .device = &device };
    } else |err| std.log.info("no NFC chip: {t}", .{err});
    nfc.library = environment.get("QUBIX_MUSIC") orelse if (kit.paths.home(environment)) |home|
        std.fmt.bufPrint(&library_buffer, "{s}/Music", .{home}) catch ""
    else
        "";
    try kit.run(init, &nfc);
}

test {
    _ = @import("contentline.zig");
    _ = @import("content.zig");
    _ = @import("geo.zig");
    _ = @import("icalendar.zig");
    _ = @import("music.zig");
    _ = @import("ndef.zig");
    _ = @import("reader.zig");
    _ = @import("screen.zig");
    _ = @import("st25r3916.zig");
    _ = @import("type2.zig");
    _ = @import("vcard.zig");
}
