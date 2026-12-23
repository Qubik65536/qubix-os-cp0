//! GPS: position, speed and a recorded track, from the receiver on the LoRa cap, or a GPS unit
//! in the Grove port. Both are on the same serial port, so only one of them can be plugged in.
//!
//! QUBIX_GPS names another place that the sentences come from: a serial port, whose speed stays
//! as the system has set it, or a file of NMEA sentences to play back, such as src/walk.nmea in
//! the emulator. `qubix-gps --check` says line by line what it finds of the receiver.
//!
//! In the emulator, and with QUBIX_HARDWARE=none, GPS neither switches power nor opens the port by
//! itself. Naming a port in QUBIX_GPS is a choice, so that one is opened. Its power stays as it is.

const builtin = @import("builtin");
const std = @import("std");
const kit = @import("kit");
const nmea = @import("nmea.zig");
const Gps = @import("screen.zig").Gps;

// Too large for the stack: the track keeps thousands of points.
var gps: Gps = undefined;
var recorded: [1 << 20]u8 = undefined;

const has_termios = builtin.os.tag == .linux or builtin.os.tag == .macos;

/// The serial port on GPIO14 and 15, which the header and the Grove port share.
const default_port = "/dev/serial0";
/// What a receiver needs while the app runs: the 5 V of the header for the cap, and that of the
/// Grove port with its wires on the serial port instead of I2C for a unit there.
const need: []const kit.caps.Item = &.{
    .{ .switched = .{ .name = "grove_fun", .on = false, .optional = true } },
    .{ .switched = .{ .name = "grove_5v_out", .optional = true } },
    .power,
};
const hardware_off = "Real hardware is off here. QUBIX_GPS can name a file to play.";
const port_missing = "Put enable_uart=1 in /boot/firmware/config.txt and restart.";

var power: kit.caps.Power = .{};
var problem_buffer: [200]u8 = undefined;
var fix_path: [std.Io.Dir.max_path_bytes]u8 = undefined;
var drafts_path: [std.Io.Dir.max_path_bytes]u8 = undefined;

/// The settings of a port that only listens. By default a serial port is set up for a person at
/// a terminal: it echoes what arrives, so every sentence would go back to the receiver. The
/// speed stays as the system has set it.
fn listening(settings: std.posix.termios) std.posix.termios {
    var quiet = settings;
    quiet.lflag.ECHO = false;
    quiet.lflag.ECHONL = false;
    quiet.lflag.ICANON = false;
    quiet.lflag.ISIG = false;
    quiet.lflag.IEXTEN = false;
    quiet.iflag.IXON = false;
    quiet.iflag.IXOFF = false;
    return quiet;
}

/// The same, at the speed of the receivers for this device: 115200 bits a second, 8 data bits,
/// no parity, 1 stop bit and no flow control.
fn listeningFast(settings: std.posix.termios) std.posix.termios {
    var fast = listening(settings);
    if (builtin.os.tag == .linux) {
        // From termbits.h: Linux keeps the speed in the same word as the rest.
        const speed_bits = 0x100F;
        const b115200 = 0x1002;
        const cs8 = 0x30;
        const cstopb = 0x40;
        const cread = 0x80;
        const parenb = 0x100;
        const clocal = 0x800;
        const crtscts = 0x8000_0000;
        var flags: u32 = @bitCast(fast.cflag);
        flags &= ~@as(u32, speed_bits | cstopb | parenb | crtscts);
        flags |= b115200 | cs8 | cread | clocal;
        fast.cflag = @bitCast(flags);
    } else {
        fast.ispeed = .B115200;
        fast.ospeed = .B115200;
    }
    return fast;
}

/// Powers a receiver and opens the port that it sends on.
fn openPort(io: std.Io) !std.Io.File {
    if (builtin.os.tag != .linux) return error.Unsupported;
    power.on(io, need);
    if (power.problem() != null) return error.NoPower;
    const port = try std.Io.Dir.cwd().openFile(io, default_port, .{});
    errdefer port.close(io);
    try std.posix.tcsetattr(port.handle, .FLUSH, listeningFast(try std.posix.tcgetattr(port.handle)));
    return port;
}

/// Why the port didn't open, and what to do.
fn problemOf(io: std.Io, err: anyerror) ?[]const u8 {
    std.log.info("no GPS on {s}: {t}", .{ default_port, err });
    return switch (err) {
        error.Unsupported => null,
        error.NoPower => std.fmt.bufPrint(&problem_buffer, "The receiver has no power. {s}", .{power.problem().?}) catch null,
        else => kit.caps.deviceProblem(io, default_port, port_missing, &problem_buffer),
    };
}

/// Reads for a few seconds. It says which sentences came, not where the device is.
fn check(io: std.Io, environment: *const std.process.Environ.Map) void {
    const out: kit.caps.Check = .init(io);
    if (!kit.hardware.mayUse(environment)) return out.line("hardware", "off in the emulator and with QUBIX_HARDWARE=none", .{});
    out.node("port", default_port);
    var words: [1024]u8 = undefined;
    const kernel = std.Io.Dir.cwd().readFile(io, "/proc/cmdline", &words) catch "";
    const has_console = std.mem.indexOf(u8, kernel, "console=serial0") != null or std.mem.indexOf(u8, kernel, "console=ttyS0") != null;
    out.line("console", "{s}", .{if (has_console) "the kernel writes to this port, see console= in /boot/firmware/cmdline.txt" else "not on this port"});
    const opened = openPort(io);
    defer power.off();
    out.powered(&power);
    const port = opened catch |err| return out.line("open", "{t}", .{err});
    defer port.close(io);
    var bytes: usize = 0;
    var valid: usize = 0;
    var reading: nmea.Reading = .{};
    var pending: [1024]u8 = undefined;
    var length: usize = 0;
    for (0..50) |_| {
        if (length == pending.len) length = 0;
        const timeout: std.Io.Timeout = .{ .duration = .{ .raw = .fromMilliseconds(100), .clock = .awake } };
        const result = io.operateTimeout(.{ .file_read_streaming = .{ .file = port, .data = &.{pending[length..]} } }, timeout) catch continue;
        const count = result.file_read_streaming catch break;
        bytes += count;
        length += count;
        while (std.mem.indexOfScalar(u8, pending[0..length], '\n')) |end| {
            const sentence = std.mem.trim(u8, pending[0..end], " \r");
            const kind = nmea.apply(sentence, &reading);
            if (kind != .invalid) {
                valid += 1;
                if (valid <= 5) out.line("sentence", "{s}", .{sentence[0..@min(6, sentence.len)]});
            }
            std.mem.copyForwards(u8, &pending, pending[end + 1 .. length]);
            length -= end + 1;
        }
    }
    out.line("data", "{d} bytes in 5 s, {d} sentences", .{ bytes, valid });
    out.line("satellites", "{d} in view, {s}", .{ reading.inView() orelse 0, if (reading.has_fix) "with a fix" else "no fix yet" });
}

fn keepPower(keeper: *kit.helper.Keeper) void {
    kit.caps.hold(keeper, need);
}

fn openSource(io: std.Io, path: []const u8) !@import("screen.zig").Source {
    const cwd = std.Io.Dir.cwd();
    const stat = try cwd.statFile(io, path, .{});
    if (stat.kind == .file) return .{ .replay = .{ .text = try cwd.readFile(io, path, &recorded) } };
    const port = try cwd.openFile(io, path, .{});
    if (has_termios) {
        // Not a serial port, such as a named pipe: there is nothing to set.
        if (std.posix.tcgetattr(port.handle)) |settings| try std.posix.tcsetattr(port.handle, .NOW, listening(settings)) else |_| {}
    }
    return .{ .device = port };
}

pub fn main(init: std.process.Init) !void {
    if (try kit.helper.serve(init, &.{.{ .name = kit.caps.step_name, .run = keepPower }})) return;
    if (try kit.caps.Check.isAsked(init)) return check(init.io, init.environ_map);
    defer power.off();
    gps = .{ .io = init.io, .home = kit.paths.home(init.environ_map) orelse "", .zone = .load(init.io, init.environ_map) };
    gps.fixes.path = kit.place.fixPath(init.environ_map, &fix_path) orelse "";
    gps.drafts = kit.paths.state(init.environ_map, "gps", &drafts_path) orelse "";
    gps.recoverDrafts();
    defer gps.close();
    if (init.environ_map.get("QUBIX_GPS")) |path| {
        gps.source = openSource(init.io, path) catch |err| blk: {
            std.log.info("can't read {s}: {t}", .{ path, err });
            break :blk .none;
        };
    } else if (!kit.hardware.mayUse(init.environ_map)) {
        gps.problem = hardware_off;
    } else if (openPort(init.io)) |port| {
        gps.source = .{ .device = port };
        gps.port = default_port;
    } else |err| gps.problem = problemOf(init.io, err);
    try kit.run(init, &gps);
}

test "a port that listens echoes nothing and takes no byte as a command" {
    if (!has_termios) return error.SkipZigTest;
    var settings = std.mem.zeroes(std.posix.termios);
    settings.lflag = .{ .ECHO = true, .ECHONL = true, .ICANON = true, .ISIG = true, .IEXTEN = true };
    settings.iflag = .{ .IXON = true, .IXOFF = true, .ICRNL = true };
    const quiet = listening(settings);
    try std.testing.expectEqual(@TypeOf(quiet.lflag){}, quiet.lflag);
    try std.testing.expect(!quiet.iflag.IXON and !quiet.iflag.IXOFF);
    try std.testing.expectEqual(settings.cflag, quiet.cflag);
}

test "the port of the receiver runs at 115200 bits a second, 8N1" {
    if (!has_termios) return error.SkipZigTest;
    const fast = listeningFast(std.mem.zeroes(std.posix.termios));
    if (builtin.os.tag == .linux) {
        try std.testing.expectEqual(0x18B2, @as(u32, @bitCast(fast.cflag)));
    } else try std.testing.expectEqual(.B115200, fast.ispeed);
}

test {
    _ = @import("gpx.zig");
    _ = @import("nmea.zig");
    _ = @import("screen.zig");
    _ = @import("track.zig");
}
