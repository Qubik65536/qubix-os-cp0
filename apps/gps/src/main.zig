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
const screen = @import("screen.zig");
const Gps = screen.Gps;
const Problem = screen.Problem;

// Too large for the stack: the track keeps thousands of points.
var gps: Gps = undefined;
/// A file that is played, up to its limit. One byte more tells that there is more.
const longest_file = 1 << 20;
var recorded: [longest_file + 1]u8 = undefined;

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
const hardware_off: Problem = .{ .title = "There is no GPS here.", .advice = "Real hardware is off. QUBIX_GPS can name a file to play." };
const port_in_use: Problem = .{ .title = "The GPS is in use.", .advice = "Another app reads the GPS. Quit it in the App Switcher, and try again." };
const port_missing = "Put enable_uart=1 in /boot/firmware/config.txt and restart.";

/// The step that watches over the settings of the port, and the longest wait for it.
const watch_step = "port";
const longest_watch_ms = 1000;

/// The port or file that QUBIX_GPS names, if it does.
var chosen: ?[]const u8 = null;
var power: kit.caps.Power = .{};
/// How the port was set before this app took it, for as long as it has it.
var before: if (has_termios) ?std.posix.termios else ?void = null;
/// Puts the settings back when this app can't, as after a crash.
var watcher: kit.helper.Helper = .{};
var is_watched = false;
var no_power: kit.Text(100) = .{};
var problem_buffer: [200]u8 = undefined;
var fix_path: [std.Io.Dir.max_path_bytes]u8 = undefined;
var drafts_path: [std.Io.Dir.max_path_bytes]u8 = undefined;

/// Whether the kernel writes its messages to a serial port. `device` is the name behind the link
/// /dev/serial0, which the firmware puts into the command line in place of "serial0".
fn isConsole(command_line: []const u8, device: []const u8) bool {
    const option = "console=";
    var words = std.mem.tokenizeAny(u8, command_line, " \n");
    while (words.next()) |word| {
        if (!std.mem.startsWith(u8, word, option)) continue;
        const name = std.mem.sliceTo(word[option.len..], ',');
        if (std.mem.eql(u8, name, "serial0") or std.mem.eql(u8, name, device)) return true;
    }
    return false;
}

fn portIsConsole(io: std.Io) bool {
    var words: [4096]u8 = undefined;
    const command_line = std.Io.Dir.cwd().readFile(io, "/proc/cmdline", &words) catch return false;
    var target: [std.Io.Dir.max_path_bytes]u8 = undefined;
    const length = std.Io.Dir.cwd().readLink(io, default_port, &target) catch 0;
    return isConsole(command_line, if (length > 0) std.Io.Dir.path.basename(target[0..length]) else "ttyS0");
}

/// The settings of a port that only listens. By default a serial port is set up for a person at
/// a terminal: it echoes what arrives, so every sentence would go back to the receiver. Every
/// byte is taken as it comes, and a read waits for one byte, whatever another program had set.
/// The speed stays as the system has set it.
fn listening(settings: std.posix.termios) std.posix.termios {
    var quiet = settings;
    quiet.lflag.ECHO = false;
    quiet.lflag.ECHONL = false;
    quiet.lflag.ICANON = false;
    quiet.lflag.ISIG = false;
    quiet.lflag.IEXTEN = false;
    quiet.iflag = .{};
    quiet.cc[@backingInt(std.posix.V.MIN)] = 1;
    quiet.cc[@backingInt(std.posix.V.TIME)] = 0;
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

/// Opens a port for this program alone. Two that read one port each get only some of the bytes, so
/// a second GPS app would spoil a recording.
fn claim(io: std.Io, path: []const u8) !std.Io.File {
    return std.Io.Dir.cwd().openFile(io, path, .{ .lock = .exclusive, .lock_nonblocking = true });
}

/// The step of the helper: remembers how the port is set, and puts that back once the app has gone, also after a
/// crash. An app that has locked the port since needs its own settings.
fn watchPort(keeper: *kit.helper.Keeper) void {
    if (!has_termios) return keeper.failed("This system can't do that.", .{});
    const port = std.Io.Dir.cwd().openFile(keeper.io, keeper.environment.get("QUBIX_GPS") orelse default_port, .{}) catch |err| return keeper.failed("{t}", .{err});
    defer port.close(keeper.io);
    const settings = std.posix.tcgetattr(port.handle) catch |err| return keeper.failed("{t}", .{err});
    keeper.ready("", .{});
    keeper.hold();
    // Of an app that was killed, the pipe can close before its lock ends.
    for (0..50) |_| {
        if (port.tryLock(keeper.io, .exclusive) catch return) return std.posix.tcsetattr(port.handle, .FLUSH, settings) catch {};
        keeper.io.sleep(.fromMilliseconds(10), .awake) catch return;
    }
}

/// Waits a moment until the watcher has looked at the port, or until it has ended.
fn awaitWatcher(io: std.Io, state: kit.helper.State) void {
    var waited: u32 = 0;
    while (watcher.poll() == state and waited < longest_watch_ms) : (waited += 5) io.sleep(.fromMilliseconds(5), .awake) catch return;
}

/// Sets a port for this app. What is no serial port, such as a named pipe, gives an error.
fn takeOver(io: std.Io, port: std.Io.File, wanted: *const fn (std.posix.termios) std.posix.termios) !void {
    const settings = try std.posix.tcgetattr(port.handle);
    if (is_watched) {
        watcher.start(io, watch_step, .{});
        awaitWatcher(io, .working);
    }
    before = settings;
    try std.posix.tcsetattr(port.handle, .NOW, wanted(settings));
}

/// Lets go of a port as it was. The receiver is off first, if no other app needs it: with the echo on, the
/// port would send back what the receiver says.
fn letGo(io: std.Io, port: std.Io.File) void {
    if (has_termios) if (before) |settings| {
        power.offAndWait(io);
        std.posix.tcsetattr(port.handle, .FLUSH, settings) catch |err| std.log.info("the port keeps its new settings: {t}", .{err});
    };
    before = null;
    port.close(io);
    // Until it has ended, it could take the port for a moment.
    watcher.end();
    awaitWatcher(io, .ending);
}

/// Opens the port of the receiver and powers it. The port comes first, so that nothing changes
/// while another app uses it.
fn openPort(io: std.Io) anyerror!std.Io.File {
    if (builtin.os.tag != .linux) return error.Unsupported;
    const port = try claim(io, default_port);
    errdefer letGo(io, port);
    // Before the receiver starts, so that nothing goes back to it. What it sent until its power was
    // steady is thrown away.
    try takeOver(io, port, listeningFast);
    power.on(io, need);
    if (power.problem()) |reason| {
        no_power.set(reason);
        return error.NoPower;
    }
    try std.posix.tcsetattr(port.handle, .FLUSH, listeningFast(before.?));
    return port;
}

/// Why the port didn't open, and what to do.
fn problemOf(io: std.Io, err: anyerror) ?Problem {
    std.log.info("no GPS on {s}: {t}", .{ default_port, err });
    return switch (err) {
        error.Unsupported => null,
        error.WouldBlock, error.DeviceBusy => port_in_use,
        error.NoPower => .{ .title = "The receiver has no power.", .advice = no_power.get() },
        else => .{ .title = "The port of the GPS can't be used.", .advice = kit.caps.deviceProblem(io, default_port, port_missing, &problem_buffer) },
    };
}

/// The names of the sentences that have come, each once, for `--check`.
const Names = struct {
    seen: [16][6]u8 = undefined,
    count: usize = 0,

    /// Whether a sentence, such as "$GNGGA,...", is the first with its name.
    fn isNew(self: *Names, sentence: []const u8) bool {
        if (sentence.len < 6 or self.count == self.seen.len) return false;
        const name = sentence[0..6];
        for (self.seen[0..self.count]) |*known| if (std.mem.eql(u8, known, name)) return false;
        self.seen[self.count] = name.*;
        self.count += 1;
        return true;
    }
};

/// Reads for a few seconds. It says which sentences came, not where the device is.
fn check(io: std.Io, environment: *const std.process.Environ.Map) void {
    const out: kit.caps.Check = .init(io);
    if (!kit.hardware.mayUse(environment)) return out.line("hardware", "off in the emulator and with QUBIX_HARDWARE=none", .{});
    out.node("port", default_port);
    out.line("console", "{s}", .{if (portIsConsole(io)) "the kernel writes to this port, see console= in /boot/firmware/cmdline.txt" else "not on this port"});
    const port = openPort(io) catch |err| return switch (err) {
        error.NoPower => out.line("power", "{s}", .{no_power.get()}),
        error.WouldBlock, error.DeviceBusy => out.line("open", "another app uses the port, so quit it first", .{}),
        else => out.line("open", "{t}", .{err}),
    };
    defer letGo(io, port);
    out.powered(&power);
    var bytes: usize = 0;
    var valid: usize = 0;
    var damaged: usize = 0;
    var names: Names = .{};
    var reading: nmea.Reading = .{};
    var pending: [1024]u8 = undefined;
    var length: usize = 0;
    const start = std.Io.Clock.awake.now(io);
    while (start.durationTo(std.Io.Clock.awake.now(io)).toMilliseconds() < 5000) {
        if (length == pending.len) length = 0;
        const timeout: std.Io.Timeout = .{ .duration = .{ .raw = .fromMilliseconds(100), .clock = .awake } };
        const result = io.operateTimeout(.{ .file_read_streaming = .{ .file = port, .data = &.{pending[length..]} } }, timeout) catch continue;
        const count = result.file_read_streaming catch break;
        bytes += count;
        length += count;
        while (std.mem.indexOfScalar(u8, pending[0..length], '\n')) |end| {
            const sentence = std.mem.trim(u8, pending[0..end], " \r");
            if (nmea.apply(sentence, &reading) != .invalid) {
                valid += 1;
                if (names.isNew(sentence)) out.line("sentence", "{s}", .{sentence[0..6]});
            } else if (valid > 0) damaged += 1; // the first line was cut in two
            std.mem.copyForwards(u8, &pending, pending[end + 1 .. length]);
            length -= end + 1;
        }
    }
    out.line("data", "{d} bytes in 5 s, {d} sentences, {d} damaged", .{ bytes, valid, damaged });
    const fix = if (!reading.has_fix) "no fix yet" else switch (reading.dimensions orelse 0) {
        2 => "with a 2D fix",
        3 => "with a 3D fix",
        else => "with a fix",
    };
    out.line("satellites", "{d} in view, {d} used, {s}", .{ reading.inView() orelse 0, reading.used orelse 0, fix });
}

fn keepPower(keeper: *kit.helper.Keeper) void {
    kit.caps.hold(keeper, need);
}

/// The lines of a file, up to its limit.
fn readRecording(io: std.Io, path: []const u8) !struct { text: []const u8, is_cut: bool } {
    const text = try kit.paths.readFile(io, .cwd(), path, &recorded);
    if (text.len <= longest_file) return .{ .text = text, .is_cut = false };
    // Without a line that isn't whole.
    return .{ .text = text[0 .. std.mem.lastIndexOfScalar(u8, text[0..longest_file], '\n') orelse 0], .is_cut = true };
}

fn openSource(app: *Gps, path: []const u8) !screen.Source {
    const io = app.io;
    const cwd = std.Io.Dir.cwd();
    const stat = try cwd.statFile(io, path, .{});
    if (stat.kind == .file) {
        const recording = try readRecording(io, path);
        if (recording.is_cut) app.say("Only the first 1 MiB is played.", .{});
        return .{ .replay = .{ .text = recording.text } };
    }
    if (stat.kind == .directory) return error.IsDir;
    const port = claim(io, path) catch |err| switch (err) {
        // Such as a named pipe on some systems, which no other GPS app takes for a port.
        error.FileLocksUnsupported => try cwd.openFile(io, path, .{}),
        else => return err,
    };
    errdefer letGo(io, port);
    // A named pipe has nothing to set.
    if (has_termios) takeOver(io, port, listening) catch |err| if (before != null) return err;
    return .{ .device = port };
}

/// Why the file or port of QUBIX_GPS can't be read.
fn chosenProblem(path: []const u8, err: anyerror) Problem {
    const text = switch (err) {
        error.WouldBlock, error.DeviceBusy => return port_in_use,
        error.FileNotFound, error.NotDir, error.NoDevice => std.fmt.bufPrint(&problem_buffer, "QUBIX_GPS names {s}, which isn't there.", .{path}),
        else => std.fmt.bufPrint(&problem_buffer, "QUBIX_GPS names {s}, which can't be read.", .{path}),
    };
    return .{ .advice = text catch "The file that QUBIX_GPS names can't be read." };
}

/// Opens the receiver for the screen, or says why there is none.
fn connect(app: *Gps) void {
    if (chosen) |path| {
        app.source = openSource(app, path) catch |err| {
            std.log.info("can't read {s}: {t}", .{ path, err });
            app.problem = chosenProblem(path, err);
            return;
        };
        return;
    }
    // Off first, so that a receiver that hangs starts anew.
    power.offAndWait(app.io);
    const port = openPort(app.io) catch |err| {
        app.problem = problemOf(app.io, err);
        return;
    };
    app.source = .{ .device = port };
    app.port = default_port;
    app.is_console = portIsConsole(app.io);
}

pub fn main(init: std.process.Init) !void {
    if (try kit.helper.serve(init, &.{ .{ .name = kit.caps.step_name, .run = keepPower }, .{ .name = watch_step, .run = watchPort } })) return;
    is_watched = true;
    if (try kit.caps.Check.isAsked(init)) return check(init.io, init.environ_map);
    defer power.off();
    gps = .{ .io = init.io, .let_go = letGo, .home = kit.paths.home(init.environ_map) orelse "", .zone = .load(init.io, init.environ_map) };
    gps.fixes.path = kit.place.fixPath(init.environ_map, &fix_path) orelse "";
    gps.drafts = kit.paths.state(init.environ_map, "gps", &drafts_path) orelse "";
    gps.recoverDrafts();
    defer gps.close();
    chosen = init.environ_map.get("QUBIX_GPS");
    if (chosen != null or kit.hardware.mayUse(init.environ_map)) {
        gps.connect = connect;
        connect(&gps);
    } else gps.problem = hardware_off;
    try kit.run(init, &gps);
}

test "a port that listens echoes nothing and takes no byte as a command" {
    if (!has_termios) return error.SkipZigTest;
    var settings = std.mem.zeroes(std.posix.termios);
    settings.lflag = .{ .ECHO = true, .ECHONL = true, .ICANON = true, .ISIG = true, .IEXTEN = true };
    settings.iflag = .{ .IXON = true, .IXOFF = true, .ICRNL = true, .BRKINT = true, .ISTRIP = true };
    settings.cc[@backingInt(std.posix.V.MIN)] = 255;
    const quiet = listening(settings);
    try std.testing.expectEqual(@TypeOf(quiet.lflag){}, quiet.lflag);
    try std.testing.expectEqual(@TypeOf(quiet.iflag){}, quiet.iflag);
    try std.testing.expectEqual(1, quiet.cc[@backingInt(std.posix.V.MIN)]);
    try std.testing.expectEqual(settings.cflag, quiet.cflag);
}

test "the port of the receiver runs at 115200 bits a second, 8N1" {
    if (!has_termios) return error.SkipZigTest;
    const fast = listeningFast(std.mem.zeroes(std.posix.termios));
    if (builtin.os.tag == .linux) {
        try std.testing.expectEqual(0x18B2, @as(u32, @bitCast(fast.cflag)));
    } else try std.testing.expectEqual(.B115200, fast.ispeed);
}

test "the console of the kernel is found on the port" {
    try std.testing.expect(isConsole("console=serial0,115200 console=tty1 root=/dev/x\n", "ttyS0"));
    try std.testing.expect(isConsole("root=/dev/x console=ttyAMA0,115200", "ttyAMA0"));
    try std.testing.expect(isConsole("console=ttyS0\n", "ttyS0"));
    for ([_][]const u8{ "", "console=tty1 root=/dev/x", "console=ttyS01", "console=ttyAMA10,115200", "noconsole=ttyS0" }) |line| {
        try std.testing.expect(!isConsole(line, "ttyS0"));
    }
}

test "a port that is read can't be claimed a second time" {
    if (builtin.os.tag == .windows) return error.SkipZigTest;
    const io = std.testing.io;
    var directory = std.testing.tmpDir(.{});
    defer directory.cleanup();
    try directory.dir.writeFile(io, .{ .sub_path = "port", .data = "" });
    var buffer: [std.Io.Dir.max_path_bytes]u8 = undefined;
    const path = buffer[0..try directory.dir.realPathFile(io, "port", &buffer)];
    const first = try claim(io, path);
    try std.testing.expectError(error.WouldBlock, claim(io, path));
    try std.testing.expectEqualStrings(port_in_use.title, problemOf(io, error.WouldBlock).?.title);
    first.close(io);
    (try claim(io, path)).close(io);
}

test "a chosen port is claimed too, and a chosen file only has to be there" {
    if (builtin.os.tag == .windows) return error.SkipZigTest;
    const io = std.testing.io;
    var directory = std.testing.tmpDir(.{});
    defer directory.cleanup();
    var buffer: [std.Io.Dir.max_path_bytes]u8 = undefined;
    const folder = buffer[0..try directory.dir.realPathFile(io, ".", &buffer)];
    var file_buffer: [std.Io.Dir.max_path_bytes]u8 = undefined;
    const file_path = try std.fmt.bufPrint(&file_buffer, "{s}/walk", .{folder});
    chosen = file_path;
    defer chosen = null;
    gps = .{ .io = io, .connect = connect };
    connect(&gps);
    try std.testing.expect(gps.source == .none);
    try std.testing.expectStringEndsWith(gps.problem.?.advice, "/walk, which isn't there.");
    // Two may play the same file, and Enter finds one that came later.
    try directory.dir.writeFile(io, .{ .sub_path = "walk", .data = screen.sample });
    const reader = try claim(io, file_path);
    defer reader.close(io);
    _ = gps.handleKey(.{ .key = .{ .named = .enter }, .down = true });
    try std.testing.expect(gps.source == .replay and gps.problem == null);

    // Of a longer file only whole lines are played, and the screen says that there is more.
    try std.testing.expectEqual(0, gps.notice_left_ms);
    {
        const long = try directory.dir.createFile(io, "walk", .{});
        defer long.close(io);
        for (0..longest_file / screen.sample.len + 1) |_| try long.writeStreamingAll(io, screen.sample);
    }
    gps = .{ .io = io, .connect = connect };
    connect(&gps);
    try std.testing.expect(gps.source.replay.text.len <= longest_file and gps.source.replay.text.len > longest_file - 100);
    try std.testing.expectEqual('\n', recorded[gps.source.replay.text.len]);
    try std.testing.expectEqualStrings("Only the first 1 MiB is played.", gps.notice[0..gps.notice_len]);

    chosen = folder;
    gps = .{ .io = io, .connect = connect };
    connect(&gps);
    try std.testing.expect(gps.source == .none);
    try std.testing.expectStringEndsWith(gps.problem.?.advice, ", which can't be read.");

    var pipe_buffer: [std.Io.Dir.max_path_bytes]u8 = undefined;
    const pipe_path = try std.fmt.bufPrint(&pipe_buffer, "{s}/port", .{folder});
    var maker = std.process.spawn(io, .{ .argv = &.{ "mkfifo", pipe_path } }) catch return error.SkipZigTest;
    _ = try maker.wait(io);
    // Both ends are open, so that no opening waits for the other one.
    const both = try directory.dir.openFile(io, "port", .{ .mode = .read_write });
    defer both.close(io);
    const other = claim(io, pipe_path) catch |err| switch (err) {
        error.FileLocksUnsupported => return error.SkipZigTest,
        else => return err,
    };
    chosen = pipe_path;
    gps = .{ .io = io, .connect = connect };
    connect(&gps);
    try std.testing.expect(gps.source == .none);
    try std.testing.expectEqualStrings(port_in_use.title, gps.problem.?.title);
    other.close(io);
    _ = gps.handleKey(.{ .key = .{ .named = .enter }, .down = true });
    try std.testing.expect(gps.source == .device and gps.problem == null);
    try std.testing.expectError(error.WouldBlock, claim(io, pipe_path));
    gps.source.device.close(io);
}

/// A pseudoterminal in place of a serial port, held open so that it keeps its settings.
const TestPort = struct {
    // The standard library doesn't declare them for macOS.
    extern "c" fn posix_openpt(flags: c_int) c_int;
    extern "c" fn grantpt(master: c_int) c_int;
    extern "c" fn unlockpt(master: c_int) c_int;
    extern "c" fn ptsname(master: c_int) ?[*:0]const u8;

    master: std.Io.File,
    port: std.Io.File,
    path_buffer: [64]u8 = undefined,
    path: []const u8 = "",

    fn open(self: *TestPort) !void {
        const io = std.testing.io;
        self.master = try std.Io.Dir.cwd().openFile(io, "/dev/ptmx", .{ .mode = .read_write });
        errdefer self.master.close(io);
        if (builtin.os.tag == .linux) {
            const linux = std.os.linux;
            var lock: c_int = 0;
            var number: c_uint = 0;
            for ([_]usize{ linux.ioctl(self.master.handle, linux.T.IOCSPTLCK, @intFromPtr(&lock)), linux.ioctl(self.master.handle, linux.T.IOCGPTN, @intFromPtr(&number)) }) |result| {
                if (linux.errno(result) != .SUCCESS) return error.SkipZigTest;
            }
            self.path = try std.fmt.bufPrint(&self.path_buffer, "/dev/pts/{d}", .{number});
        } else {
            if (grantpt(self.master.handle) != 0 or unlockpt(self.master.handle) != 0) return error.SkipZigTest;
            self.path = try std.fmt.bufPrint(&self.path_buffer, "{s}", .{std.mem.span(ptsname(self.master.handle) orelse return error.SkipZigTest)});
        }
        self.port = try std.Io.Dir.cwd().openFile(io, self.path, .{ .mode = .read_write });
    }

    fn close(self: *TestPort) void {
        self.port.close(std.testing.io);
        self.master.close(std.testing.io);
    }

    fn settings(self: *TestPort) !std.posix.termios {
        return std.posix.tcgetattr(self.port.handle);
    }

    fn isRaw(self: *TestPort) !bool {
        const now = try self.settings();
        return !now.lflag.ECHO and !now.lflag.ICANON;
    }
};

test "a port gets back its settings when the app ends, after an error and before it is opened again" {
    if (!has_termios) return error.SkipZigTest;
    const io = std.testing.io;
    var terminal: TestPort = undefined;
    try terminal.open();
    defer terminal.close();
    const old = try terminal.settings();
    try std.testing.expect(old.lflag.ECHO and old.lflag.ICANON);
    chosen = terminal.path;
    defer chosen = null;
    gps = .{ .io = io, .connect = connect, .let_go = letGo };
    connect(&gps);
    try std.testing.expect(gps.source == .device and try terminal.isRaw());
    // Nothing comes, so Enter lets go of the port and takes it again.
    gps.port = "/dev/serial0";
    gps.silent_ms = 5000;
    _ = gps.handleKey(.{ .key = .{ .named = .enter }, .down = true });
    try std.testing.expect(gps.source == .device and try terminal.isRaw());
    gps.close();
    try std.testing.expectEqual(old, try terminal.settings());
    try std.testing.expect(gps.source == .none);
    // The lock is gone too. An error after the port was set, as when the receiver has no power.
    const port = try claim(io, terminal.path);
    try takeOver(io, port, listeningFast);
    try std.testing.expect(try terminal.isRaw());
    letGo(io, port);
    try std.testing.expectEqual(old, try terminal.settings());
    gps.close();
}

test "the watcher puts a port right after a crash, and leaves it to an app that has it" {
    if (!has_termios) return error.SkipZigTest;
    const io = std.testing.io;
    var terminal: TestPort = undefined;
    try terminal.open();
    defer terminal.close();
    const old = try terminal.settings();
    var environment: std.process.Environ.Map = .init(std.testing.allocator);
    defer environment.deinit();
    try environment.put("QUBIX_GPS", terminal.path);
    for ([_]bool{ true, false }) |is_open| {
        const ends = try std.Io.Threaded.pipe2(.{});
        const said = try std.Io.Threaded.pipe2(.{});
        const files: [4]std.Io.File = .{ .{ .handle = ends[0], .flags = .{ .nonblocking = false } }, .{ .handle = ends[1], .flags = .{ .nonblocking = false } }, .{ .handle = said[0], .flags = .{ .nonblocking = false } }, .{ .handle = said[1], .flags = .{ .nonblocking = false } } };
        defer for ([_]usize{ 0, 2, 3 }) |index| files[index].close(io);
        var keeper: kit.helper.Keeper = .{ .io = io, .environment = &environment, .input = files[0], .output = files[3] };
        const watching = try std.Thread.spawn(.{}, watchPort, .{&keeper});
        // It has looked at the port once it is ready.
        var answer: [16]u8 = undefined;
        const length = try files[2].readStreaming(io, &.{&answer});
        try std.testing.expectStringStartsWith(answer[0..length], "ready");
        const port = try claim(io, terminal.path);
        try std.posix.tcsetattr(port.handle, .NOW, listening(old));
        // Without its lock, as after a crash.
        if (!is_open) port.close(io);
        files[1].close(io);
        watching.join();
        try std.testing.expectEqual(is_open, try terminal.isRaw());
        if (is_open) {
            try std.posix.tcsetattr(port.handle, .FLUSH, old);
            port.close(io);
        }
    }
    try std.testing.expectEqual(old, try terminal.settings());
}

test "--check names each kind of sentence once" {
    var names: Names = .{};
    try std.testing.expect(names.isNew("$GNGGA,120000.00"));
    try std.testing.expect(names.isNew("$GNRMC,120000.00"));
    try std.testing.expect(!names.isNew("$GNGGA,120001.00"));
    try std.testing.expect(!names.isNew("$GN"));
    // However many there are, it ends.
    for (0..40) |number| {
        var name: [6]u8 = undefined;
        _ = names.isNew(try std.fmt.bufPrint(&name, "$GP{d:0>3}", .{number}));
    }
    try std.testing.expectEqual(names.seen.len, names.count);
}

test {
    _ = @import("gpx.zig");
    _ = @import("nmea.zig");
    _ = @import("screen.zig");
    _ = @import("track.zig");
}
