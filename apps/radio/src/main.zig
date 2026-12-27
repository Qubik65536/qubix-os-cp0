//! Radio: listens to FM broadcast, narrow FM and AM with a USB receiver of the RTL2832U kind, and shows
//! the band around the station. It only receives.
//!
//! rtl_tcp from the Debian package rtl-sdr runs the receiver, and this app makes the sound and the picture
//! from its samples. `qubix-radio --check` says line by line what it finds of the receiver.
//!
//! QUBIX_SDR=sample plays an invented band, which the emulator also does. QUBIX_RTL_TCP names a program
//! for rtl_tcp. The emulator leaves a real receiver alone, unless QUBIX_HARDWARE is "real".

const std = @import("std");
const kit = @import("kit");
const chains = @import("chain.zig");
const dsp = @import("dsp.zig");
const screens = @import("screen.zig");
const Tuner = @import("tuner.zig").Tuner;

// Too large for the stack.
var radio: screens.Radio = undefined;
var tuner: Tuner = undefined;
var path_buffer: [std.Io.Dir.max_path_bytes]u8 = undefined;

/// How stations raise high notes: 75 microseconds in the Americas and South Korea, 50 elsewhere. The time
/// zone says where the user is. Without one it is 50, and the sound is a little brighter than it should be.
fn emphasis(zone: []const u8) u32 {
    for ([_][]const u8{ "America/", "US/", "Canada/", "Asia/Seoul" }) |name| if (std.mem.indexOf(u8, zone, name) != null) return 75;
    return 50;
}

fn zoneOf(io: std.Io, environment: *const std.process.Environ.Map, buffer: []u8) []const u8 {
    if (environment.get("TZ")) |zone| return zone;
    const length = std.Io.Dir.cwd().readLink(io, "/etc/localtime", buffer) catch return "";
    return buffer[0..length];
}

/// The variable that names a program for rtl_tcp.
const stand_in = "QUBIX_RTL_TCP";

/// Where the samples come from: "sample", or nothing for the receiver. An app that may not use the
/// hardware never gets the receiver by itself.
fn sourceName(environment: *const std.process.Environ.Map) []const u8 {
    const asked = environment.get("QUBIX_SDR") orelse "";
    if (asked.len > 0) return asked;
    return if (kit.rtl_sdr.mayStart(environment, stand_in)) "" else "sample";
}

/// Listens for five seconds. It says how much came and how strong the station is.
fn check(io: std.Io, environment: *const std.process.Environ.Map) void {
    const out: kit.caps.Check = .init(io);
    if (!kit.rtl_sdr.mayStart(environment, stand_in)) return out.line("receiver", "not used here. QUBIX_HARDWARE=real allows it", .{});
    out.line("program", "{s}", .{tuner.program});
    tuner.start();
    defer tuner.stop();
    var buffer: [dsp.block_bytes]u8 = undefined;
    var sound: [dsp.audio_block]i16 = undefined;
    var filled: usize = 0;
    var bytes: u64 = 0;
    var first_ms: ?i64 = null;
    var last_ms: i64 = 0;
    const started = std.Io.Clock.awake.now(io).toMilliseconds();
    while (true) {
        io.sleep(.fromMilliseconds(20), .awake) catch break;
        last_ms = std.Io.Clock.awake.now(io).toMilliseconds();
        tuner.tick(20);
        while (true) {
            const count = tuner.read(buffer[filled..]);
            if (count == 0) break;
            // The first piece came before its time was taken.
            if (first_ms == null) first_ms = last_ms else bytes += count;
            filled += count;
            if (filled < buffer.len) continue;
            filled = 0;
            _ = radio.chain.run(&buffer, &sound);
        }
        if (tuner.receiver.problem != null or last_ms - started > 15_000) break;
        if (first_ms) |first| if (last_ms - first >= 5000) break;
    }
    if (tuner.receiver.problem) |problem| {
        out.line("receiver", "{s}", .{problem.message()});
        return out.line("to do", "{s}", .{problem.advice(screens.antenna_band)});
    }
    const first = first_ms orelse return out.line("receiver", "no samples in 15 s", .{});
    out.line("receiver", "works", .{});
    const rate = @as(f64, @floatFromInt(bytes)) / 2 / @as(f64, @floatFromInt(@max(last_ms - first, 1))) / 1000;
    out.line("data", "{d:.2} million samples a second, of {d:.2}", .{ rate, @as(f64, dsp.input_rate) / 1e6 });
    out.line("signal", "{d:.0} dB above the noise at 98.5 MHz", .{radio.chain.signal() orelse 0});
}

pub fn main(init: std.process.Init) !void {
    const io = init.io;
    const environment = init.environ_map;
    var zone_buffer: [256]u8 = undefined;
    radio.init(.init(io, environment, dsp.audio_rate, ""), emphasis(zoneOf(io, environment, &zone_buffer)));
    const program = environment.get(stand_in) orelse "";
    tuner.init(io, if (program.len > 0) program else "rtl_tcp", radio.tuned_hz);
    tuner.receiver.share(environment, "radio");
    if (try kit.caps.Check.isAsked(init)) return check(io, environment);
    if (kit.paths.config(environment, "radio.conf", &path_buffer)) |path| {
        radio.system = .{ .io = io, .path = path };
        radio.load();
    }
    const source = sourceName(environment);
    if (std.mem.eql(u8, source, "sample")) {
        radio.source = .{ .sample = .{} };
    } else if (source.len == 0) {
        tuner.wanted_hz = radio.tuned_hz;
        tuner.correction = radio.settings.correction;
        radio.tuned_hz = 0;
        radio.source = .{ .tuner = &tuner };
        radio.listen();
    }
    defer radio.stop();
    defer _ = radio.save();
    try kit.run(init, &radio);
}

test "the time zone says how high notes are raised" {
    try std.testing.expectEqual(75, emphasis("/usr/share/zoneinfo/America/New_York"));
    try std.testing.expectEqual(75, emphasis("Asia/Seoul"));
    try std.testing.expectEqual(50, emphasis("../usr/share/zoneinfo/Europe/Paris"));
    try std.testing.expectEqual(50, emphasis(""));
}

test "only the device takes the receiver by itself" {
    var environment: std.process.Environ.Map = .init(std.testing.allocator);
    defer environment.deinit();
    try std.testing.expectEqualStrings("", sourceName(&environment));
    try environment.put("QUBIX_HARDWARE", "none");
    try std.testing.expectEqualStrings("sample", sourceName(&environment));
    try environment.put(stand_in, "./rtl_tcp");
    try std.testing.expectEqualStrings("", sourceName(&environment));
    try environment.put("QUBIX_SDR", "sample");
    try std.testing.expectEqualStrings("sample", sourceName(&environment));
}

test {
    _ = chains;
    _ = dsp;
    _ = screens;
    _ = @import("samples.zig");
    _ = @import("seek.zig");
    _ = @import("speaker.zig");
    _ = @import("spectrum.zig");
    _ = @import("stations.zig");
    _ = @import("tuner.zig");
}
