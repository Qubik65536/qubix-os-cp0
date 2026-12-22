//! Aircraft: those nearby, from the messages that they send on 1090 MHz, with a USB receiver of the
//! RTL2832U kind. It only receives, and asks no server.
//!
//! rtl_adsb from the Debian package rtl-sdr runs the receiver, and this app decodes what it hears. The
//! place in the middle of the radar comes from kit/place.zig. `qubix-aircraft --check` says line by
//! line what it finds of the receiver.
//!
//! QUBIX_ADSB names a file of messages to play, in the format of rtl_adsb, or "sample" for invented
//! aircraft, which the emulator also shows. QUBIX_RTL_ADSB names a program for rtl_adsb.

const std = @import("std");
const kit = @import("kit");
const mode_s = @import("mode_s.zig");
const Radar = @import("screen.zig").Radar;

// Too large for the stack.
var radar: Radar = .{};
var recorded: [1 << 20]u8 = undefined;
var receiver: kit.rtl_sdr.Receiver = undefined;
var arguments: [1][]const u8 = .{"rtl_adsb"};

/// Listens for ten seconds. It says how much came, not where anything is.
fn check(io: std.Io) void {
    const out: kit.caps.Check = .init(io);
    out.line("program", "{s}", .{arguments[0]});
    receiver.start();
    defer receiver.stop();
    var buffer: [4096]u8 = undefined;
    var lines: usize = 0;
    var messages: usize = 0;
    var pending: [64]u8 = undefined;
    var length: usize = 0;
    for (0..100) |_| {
        io.sleep(.fromMilliseconds(100), .awake) catch break;
        receiver.tick(100);
        while (true) {
            const count = receiver.read(&buffer);
            if (count == 0) break;
            for (buffer[0..count]) |byte| {
                if (byte == '\n') {
                    lines += 1;
                    if (mode_s.parseLine(pending[0..length])) |frame| messages += @intFromBool(mode_s.decode(&frame) != null);
                    length = 0;
                } else if (length < pending.len) {
                    pending[length] = byte;
                    length += 1;
                }
            }
        }
        if (receiver.problem != null) break;
    }
    if (receiver.problem) |problem| {
        out.line("receiver", "{s}", .{problem.message()});
        return out.line("to do", "{s}", .{problem.advice()});
    }
    out.line("receiver", "works", .{});
    out.line("data", "{d} lines in 10 s, {d} with a right checksum", .{ lines, messages });
}

pub fn main(init: std.process.Init) !void {
    const io = init.io;
    const environment = init.environ_map;
    if (environment.get("QUBIX_RTL_ADSB")) |program| arguments[0] = program;
    receiver = .init(io, &arguments);
    receiver.share(environment, "aircraft");
    if (try kit.caps.Check.isAsked(init)) return check(io);
    defer receiver.stop();
    const is_emulated = environment.get("QUBIX_FRAMEBUFFER") != null;
    radar.system = .{ .io = io, .environment = environment };
    radar.places = .load(io, environment);
    if (is_emulated) radar.places.sample = kit.place.sample;
    const source = environment.get("QUBIX_ADSB") orelse if (is_emulated and environment.get("QUBIX_RTL_ADSB") == null) "sample" else "";
    if (std.mem.eql(u8, source, "sample")) {
        radar.source = .{ .sample = .{} };
    } else if (source.len > 0) {
        if (std.Io.Dir.cwd().readFile(io, source, &recorded)) |text| {
            radar.source = .{ .file = .{ .text = text } };
        } else |err| std.log.info("can't read {s}: {t}", .{ source, err });
    } else {
        radar.source = .{ .receiver = &receiver };
        receiver.start();
    }
    try kit.run(init, &radar);
}

test {
    _ = @import("cpr.zig");
    _ = @import("mode_s.zig");
    _ = @import("samples.zig");
    _ = @import("screen.zig");
    _ = @import("traffic.zig");
}
