//! NFC: read tags, make and edit messages, and share them by writing a tag or by standing in for
//! one, with the NFC chip of the CC1101 cap.
//!
//! QUBIX_NFC_SIM names a folder of tag images for a simulated reader, such as sample/tags.
//! QUBIX_MUSIC names the music library: by default the user's Music folder, as kit.paths.music
//! finds it.
//! QUBIX_OPENER names the program that opens web links, xdg-open by default.
//! The emulator leaves a cap alone, unless QUBIX_HARDWARE is "real".
//! `qubix-nfc --check` says line by line what it finds, without a screen: of the chip, or of the sample tags when
//! QUBIX_NFC_SIM names some. It leaves the field off.

const std = @import("std");
const kit = @import("kit");
const readers = @import("reader.zig");
const st25r3916 = @import("st25r3916.zig");
const type2 = @import("type2.zig");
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
fn problemOf(io: std.Io, err: anyerror) screen.Problem {
    std.log.info("no NFC chip: {t}, identity 0x{X:0>2}", .{ err, identity });
    return switch (err) {
        error.Unsupported => .{},
        error.NoPower => if (power.needsPassword())
            .{ .title = "The cap isn't set up yet.", .advice = "The chip needs an overlay, which root loads. Open NFC, and it asks for your password." }
        else
            .{ .title = "The cap has no power.", .advice = power.problem().? },
        error.NotFound => .{
            // Without a chip the wire stays low or high.
            .title = if (identity == 0x00 or identity == 0xFF) "The CC1101 Cap isn't there." else "This isn't the CC1101 Cap.",
            .detail = std.fmt.bufPrint(&problem_buffer, "The chip answers 0x{X:0>2}, not 0x2A.", .{identity}) catch unreachable,
        },
        error.OtherField => .{ .title = "Another reader is near.", .advice = "Its field is here. Move away from it and open NFC again." },
        error.NoOscillator, error.NoField => .{
            .title = "The NFC chip doesn't start.",
            .advice = "Turn the device off, and push the CC1101 Cap on firmly.",
            .detail = std.fmt.bufPrint(&problem_buffer, "The chip answers, and then: {t}.", .{err}) catch unreachable,
        },
        else => .{ .title = "The cap can't be reached.", .advice = kit.caps.deviceProblem(io, st25r3916.default_path, "Run sudo dtoverlay " ++ st25r3916.overlay ++ " and open NFC again.", &problem_buffer) },
    };
}

/// What to say in place of asking for a password, when an app has found the LoRa Cap since the device started. That cap has no
/// NFC chip, so the password would change nothing. A cap is only changed while the device is off.
fn otherCap(seen: ?kit.cap_record.Seen) ?screen.Problem {
    const found = seen orelse return null;
    return if (found.is_now and found.cap == .lora) .{ .title = "The LoRa Cap has no NFC." } else null;
}

/// What the folder named by QUBIX_NFC_SIM has, so that nobody takes it for the chip.
fn checkSamples(out: kit.caps.Check, folder: []const u8, may_use_chip: bool) void {
    simulator = .{};
    simulator.load(out.io, folder);
    out.line("samples", "{s}, not the chip", .{folder});
    if (simulator.problem()) |problem| out.line("problem", "{s}", .{problem});
    // With a problem these are the reason, and without one the other tags show.
    if (simulator.unread > 0) out.line("left out", "{d} that can't be read. The first is {s}", .{ simulator.unread, simulator.firstUnread() });
    if (simulator.long_names > 0) out.line("left out", "{d} with a name longer than 64 bytes", .{simulator.long_names});
    if (simulator.too_many > 0) out.line("left out", "{d}, because only {d} fit", .{ simulator.too_many, readers.max_tags });
    for (simulator.images[0..simulator.count]) |*image| {
        const memory = image.memory[0..image.len];
        if (type2.read(memory)) |layout| out.line("tag", "{s}: {s}", .{ image.name(), layout.chip.name() }) else |err| out.line("tag", "{s}: {t}", .{ image.name(), err });
    }
    out.line("chip", "not looked for. That takes an empty QUBIX_NFC_SIM{s}", .{if (may_use_chip) "" else " and QUBIX_HARDWARE=real"});
}

/// Says what the app would use in place of the chip. Returns false when that is the chip itself.
fn checkSource(out: kit.caps.Check, environment: *const std.process.Environ.Map) bool {
    switch (sourceOf(environment)) {
        .samples => |folder| checkSamples(out, folder, kit.hardware.mayUse(environment)),
        .none => out.line("chip", "not used here. QUBIX_HARDWARE=real allows it", .{}),
        .chip => return false,
    }
    return true;
}

fn check(io: std.Io, environment: *const std.process.Environ.Map) void {
    const out: kit.caps.Check = .init(io);
    if (checkSource(out, environment)) return;
    variables = environment;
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
            if (otherCap(kit.cap_record.read(init.io, environment))) |problem| {
                nfc.problem = problem;
            } else {
                nfc.open_cap = openCap;
                nfc.askPassword(.{});
            }
        } else {
            nfc.problem = problemOf(init.io, err);
        },
        .none => nfc.problem = .{ .title = "There is no NFC reader here.", .advice = "The emulator uses no cap. QUBIX_NFC_SIM names a folder of sample tags to try it." },
    }
    nfc.library = kit.paths.music(init.io, environment, &library_buffer) orelse "";
    try kit.run(init, &nfc);
}

test "NFC asks for no password for a cap that has no NFC" {
    const problem = otherCap(.{ .cap = .lora, .is_now = true }).?;
    try std.testing.expectEqualStrings("The LoRa Cap has no NFC.", problem.title);
    try std.testing.expect(std.mem.find(u8, problem.advice, "Cap-CC1101") != null);
    // Another cap may be on since the last start, and nobody has found one yet.
    for ([_]?kit.cap_record.Seen{ null, .{ .cap = .lora, .is_now = false }, .{ .cap = .cc1101, .is_now = true }, .{ .cap = .none, .is_now = true } }) |seen|
        try std.testing.expectEqual(null, otherCap(seen));
}

test "the check looks at the samples that are named, and then not at the chip" {
    const io = std.testing.io;
    var directory = std.testing.tmpDir(.{});
    defer directory.cleanup();
    var path_buffer: [std.fs.max_path_bytes]u8 = undefined;
    const home = path_buffer[0..try directory.dir.realPath(io, &path_buffer)];
    const samples = if (std.Io.Dir.cwd().access(io, "sample/tags", .{})) "sample/tags" else |_| "apps/nfc/sample/tags";
    for ([_]struct { []const u8, []const u8, ?[]const u8 }{
        // On the device, and also when the hardware is allowed on purpose.
        .{ samples, "", "01-note.tag: NTAG" },
        .{ samples, "real", "01-note.tag: NTAG" },
        .{ home, "real", "The folder has no .tag file." },
        // A wrong path never falls back to the chip.
        .{ "no-such-folder", "real", "The folder isn't there." },
        .{ "", "none", "not used here" },
        // An empty name asks for the chip.
        .{ "", "real", null },
    }) |case| {
        const folder, const hardware, const words = case;
        var environment: std.process.Environ.Map = .init(std.testing.allocator);
        defer environment.deinit();
        try environment.put("QUBIX_NFC_SIM", folder);
        if (hardware.len > 0) try environment.put("QUBIX_HARDWARE", hardware);
        const file = try directory.dir.createFile(io, "said", .{});
        const is_done = checkSource(.{ .io = io, .out = file }, &environment);
        file.close(io);
        var buffer: [4096]u8 = undefined;
        const said = try directory.dir.readFile(io, "said", &buffer);
        errdefer std.debug.print("{s}\n", .{said});
        // Only without these the check goes on to the power, the overlay, the chip and the record of the cap.
        try std.testing.expectEqual(words != null, is_done);
        try std.testing.expect(std.mem.indexOf(u8, said, words orelse "") != null);
    }
}

test "the check says everything that it takes to look for the chip" {
    const io = std.testing.io;
    var directory = std.testing.tmpDir(.{});
    defer directory.cleanup();
    for ([_]struct { []const u8, []const u8, bool }{
        .{ "QUBIX_HARDWARE", "", true },
        .{ "QUBIX_HARDWARE", "real", true },
        .{ "QUBIX_HARDWARE", "none", false },
        .{ "QUBIX_FRAMEBUFFER", "frame", false },
    }) |case| {
        const name, const value, const is_enough = case;
        var environment: std.process.Environ.Map = .init(std.testing.allocator);
        defer environment.deinit();
        try environment.put(name, value);
        try environment.put("QUBIX_NFC_SIM", "no-such-folder");
        const file = try directory.dir.createFile(io, "said", .{});
        const is_done = checkSource(.{ .io = io, .out = file }, &environment);
        file.close(io);
        try std.testing.expect(is_done);
        var buffer: [4096]u8 = undefined;
        const said = try directory.dir.readFile(io, "said", &buffer);
        try std.testing.expect(std.mem.indexOf(u8, said, "an empty QUBIX_NFC_SIM") != null);
        try std.testing.expectEqual(!is_enough, std.mem.indexOf(u8, said, "and QUBIX_HARDWARE=real") != null);
        // Whoever follows the advice gets the chip.
        try environment.put("QUBIX_NFC_SIM", "");
        if (!is_enough) try environment.put("QUBIX_HARDWARE", "real");
        try std.testing.expectEqual(Source.chip, sourceOf(&environment));
    }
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
