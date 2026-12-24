//! NFC: read tags, make and edit messages, and share them by writing a tag or by standing in for
//! one, with the NFC chip of the CC1101 cap.
//!
//! QUBIX_NFC_SIM names a folder of tag images for a simulated reader, such as sample/tags.
//! QUBIX_MUSIC names the music library: by default the user's Music folder, as kit.paths.music
//! finds it.
//! QUBIX_OPENER names the program that opens web links, xdg-open by default.
//! The emulator leaves a cap alone, unless QUBIX_HARDWARE is "real".
//! `qubix-nfc --check` says line by line what it finds of the chip, without a screen. It
//! leaves the field off.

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
var power: kit.caps.Power = .{};
var problem_buffer: [200]u8 = undefined;
/// For the record of the cap.
var variables: ?*const std.process.Environ.Map = null;
/// What answered in place of the chip's identity.
var identity: u8 = 0;

fn keepPower(keeper: *kit.helper.Keeper) void {
    kit.caps.hold(keeper, st25r3916.need);
}

/// Starts the chip, once the cap is on and the overlay of its SPI device is loaded.
fn startChip(io: std.Io) !st25r3916.Device {
    if (power.problem() != null) return error.NoPower;
    var opened = for (0..20) |_| {
        break st25r3916.open(st25r3916.default_path, &identity) catch |err| {
            // A device that has just appeared is root's until udev has given it to its group.
            if (err != error.CantOpen) return err;
            io.sleep(.fromMilliseconds(50), .awake) catch {};
            continue;
        };
    } else return error.CantOpen;
    errdefer st25r3916.close(&opened);
    // It answered, whether it starts or not.
    if (variables) |environment| kit.cap_record.note(io, environment, .cc1101);
    try opened.start();
    return opened;
}

/// Where tags come from.
const Source = union(enum) {
    /// A folder of tag images.
    samples: []const u8,
    chip,
    /// This program may not use the hardware.
    none,
};

fn sourceOf(environment: *const std.process.Environ.Map) Source {
    const folder = environment.get("QUBIX_NFC_SIM") orelse "";
    if (folder.len > 0) return .{ .samples = folder };
    return if (kit.hardware.mayUse(environment)) .chip else .none;
}

/// Turns the cap on, loads the overlay and starts the chip. It never asks for a password.
fn openChip(io: std.Io) !st25r3916.Device {
    power.on(io, st25r3916.need);
    return startChip(io);
}

/// Why the chip didn't open, and what to do.
fn problemOf(io: std.Io, err: anyerror) ?[]const u8 {
    std.log.info("no NFC chip: {t}, identity 0x{X:0>2}", .{ err, identity });
    return switch (err) {
        error.Unsupported => null,
        error.NoPower => if (power.needsPassword())
            "The chip needs an overlay, which root loads. Open NFC, and it asks for your password."
        else
            std.fmt.bufPrint(&problem_buffer, "The cap has no power. {s}", .{power.problem().?}) catch null,
        error.NotFound => std.fmt.bufPrint(&problem_buffer, "The chip answers 0x{X:0>2}, not 0x2A. Turn the device off, push the CC1101 cap on and start again.", .{identity}) catch null,
        error.OtherField => "Another reader's field is here. Move away from it and open NFC again.",
        error.NoOscillator, error.NoField => std.fmt.bufPrint(&problem_buffer, "The chip answers but doesn't start ({t}).", .{err}) catch null,
        else => kit.caps.deviceProblem(io, st25r3916.default_path, "Run sudo dtoverlay " ++ st25r3916.overlay ++ " and open NFC again.", &problem_buffer),
    };
}

fn check(io: std.Io, environment: *const std.process.Environ.Map) void {
    variables = environment;
    const out: kit.caps.Check = .init(io);
    if (!kit.hardware.mayUse(environment)) return out.line("chip", "not used here. QUBIX_HARDWARE=real allows it", .{});
    out.node("node", st25r3916.default_path);
    out.node("overlay", "/boot/firmware/overlays/" ++ st25r3916.overlay ++ ".dtbo");
    const opened = openChip(io);
    defer power.off();
    out.powered(&power);
    if (opened) |found| {
        device = found;
        defer st25r3916.close(&device);
        out.line("chip", "ST25R3916, identity 0x{X:0>2}", .{identity});
        out.line("supply", "{d} mV", .{@as(u32, device.supply) * 234 / 10});
        out.line("field", "off, open the app to look for a tag", .{});
    } else |err| out.line("chip", "{t}, identity 0x{X:0>2}, 0x2A is an ST25R3916", .{ err, identity });
}

/// Takes the chip for the app, with its field on.
fn useChip(chip: anyerror!st25r3916.Device) !readers.Reader {
    device = try chip;
    errdefer st25r3916.close(&device);
    try device.turnFieldOn();
    return .{ .device = &device };
}

/// Sets up the cap again after the user gave the password: the first call starts it.
fn openCap(io: std.Io, is_first: bool) ?screen.Opened {
    if (is_first) power.start(io, st25r3916.need, true);
    if (power.isStarting()) return null;
    return if (useChip(startChip(io))) |reader| .{ .reader = reader } else |err| .{ .problem = problemOf(io, err) };
}

pub fn main(init: std.process.Init) !void {
    if (try kit.helper.serve(init, &.{.{ .name = kit.caps.step_name, .run = keepPower }})) return;
    if (try kit.caps.Check.isAsked(init)) return check(init.io, init.environ_map);
    // After the chip's field is off.
    defer power.off();
    defer nfc.password.close();
    defer if (nfc.reader == .device) st25r3916.close(&device);
    const environment = init.environ_map;
    variables = environment;
    nfc = .{ .io = init.io, .zone = .load(init.io, environment), .opener = environment.get("QUBIX_OPENER") orelse screen.default_opener };
    switch (sourceOf(environment)) {
        .samples => |folder| {
            simulator.load(init.io, folder);
            nfc.reader = .{ .simulated = &simulator };
        },
        .chip => if (useChip(openChip(init.io))) |reader| {
            nfc.reader = reader;
        } else |err| if (power.needsPassword()) {
            nfc.open_cap = openCap;
            nfc.askPassword(.{});
        } else {
            nfc.problem = problemOf(init.io, err);
        },
        .none => nfc.problem = "The emulator uses no cap. QUBIX_NFC_SIM names a folder of sample tags to try it.",
    }
    nfc.library = kit.paths.music(init.io, environment, &library_buffer) orelse "";
    try kit.run(init, &nfc);
}

test "only the device takes the chip by itself" {
    var environment: std.process.Environ.Map = .init(std.testing.allocator);
    defer environment.deinit();
    try std.testing.expectEqual(Source.chip, sourceOf(&environment));
    try environment.put("QUBIX_FRAMEBUFFER", "frame");
    try std.testing.expectEqual(Source.none, sourceOf(&environment));
    try environment.put("QUBIX_NFC_SIM", "sample/tags");
    try std.testing.expectEqualStrings("sample/tags", sourceOf(&environment).samples);
    try environment.put("QUBIX_NFC_SIM", "");
    try environment.put("QUBIX_HARDWARE", "real");
    try std.testing.expectEqual(Source.chip, sourceOf(&environment));
}

test {
    _ = @import("contentline.zig");
    _ = @import("content.zig");
    _ = @import("draft.zig");
    _ = @import("editor.zig");
    _ = @import("geo.zig");
    _ = @import("icalendar.zig");
    _ = @import("music.zig");
    _ = @import("ndef.zig");
    _ = @import("phone.zig");
    _ = @import("reader.zig");
    _ = @import("screen.zig");
    _ = @import("st25r3916.zig");
    _ = @import("type2.zig");
    _ = @import("type4.zig");
    _ = @import("vcard.zig");
}
