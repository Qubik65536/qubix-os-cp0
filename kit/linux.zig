//! Linux as the host: the framebuffer, the keyboard, and the state of the device.
//!
//! This is what the kit uses on the device. It also works with the emulator of the stock
//! system, which provides a file and a pipe in place of the two device files.
//!
//! An app that Qubix OS opens reads the keyboard itself, but the system still tells it when it
//! leaves and comes back to the front: "focus off" and "focus on" on its standard input. The
//! system sets QUBIX_CONTROL to its own process ID, so that only its own children read their
//! input that way. A program that a shell in Terminal runs has another parent.

const builtin = @import("builtin");
const std = @import("std");
const canvases = @import("canvas.zig");
const events = @import("event.zig");
const keyboard = @import("keyboard.zig");
const Date = @import("date.zig").Date;
const Input = @import("input.zig").Input;

const Dir = std.Io.Dir;
const Event = events.Event;

const default_framebuffers = [_][]const u8{ "/dev/fb_lcd", "/dev/fb0" };
const default_keyboard = "/dev/input/by-path/platform-3f804000.i2c-event";

/// How often the battery and Wi-Fi are read. Linux doesn't report a charger by itself.
const state_interval_ms = 5000;

/// Whether the system can tell its apps about the focus: Windows has no poll for pipes.
pub const has_control = builtin.os.tag != .windows;

/// One `struct input_event` on 64-bit Linux: a time of 16 bytes, type, code and value.
const record_size = 24;
const key_type = 1;

/// Reads a small text file, such as those in /sys.
fn readText(io: std.Io, dir: Dir, path: []const u8, buffer: []u8) ?[]const u8 {
    const text = dir.readFile(io, path, buffer) catch return null;
    return std.mem.trim(u8, text, " \n");
}

fn readNumber(io: std.Io, dir: Dir, path: []const u8) ?usize {
    var buffer: [32]u8 = undefined;
    const text = readText(io, dir, path, &buffer) orelse return null;
    return std.fmt.parseInt(usize, text, 10) catch null;
}

const Framebuffer = struct {
    file: std.Io.File,
    /// Bytes from one row to the next.
    stride: usize,

    const row_size = canvases.width * 2;

    fn open(io: std.Io, environment: *const std.process.Environ.Map) !Framebuffer {
        const cwd = Dir.cwd();
        const given = environment.get("CARDPUTER_FB") orelse environment.get("LV_LINUX_FBDEV_DEVICE");
        const file = if (given) |path|
            try cwd.openFile(io, path, .{ .mode = .read_write })
        else for (default_framebuffers) |path| {
            break cwd.openFile(io, path, .{ .mode = .read_write }) catch |err| switch (err) {
                error.FileNotFound => continue,
                else => return err,
            };
        } else return error.NoFramebuffer;
        errdefer file.close(io);

        // /dev/fb_lcd is a link to a name such as fb0. Linux describes it under that name.
        var path_buffer: [std.Io.Dir.max_path_bytes]u8 = undefined;
        const length = file.realPath(io, &path_buffer) catch 0;
        const name = std.fs.path.basename(path_buffer[0..length]);
        var sys_buffer: [300]u8 = undefined;
        const sys_path = std.fmt.bufPrint(&sys_buffer, "/sys/class/graphics/{s}", .{name}) catch return error.NoFramebuffer;
        var sys = cwd.openDir(io, sys_path, .{}) catch return .{ .file = file, .stride = row_size };
        defer sys.close(io);
        const bits = readNumber(io, sys, "bits_per_pixel") orelse 16;
        const stride = readNumber(io, sys, "stride") orelse row_size;
        if (bits != 16 or stride < row_size) {
            std.log.err("{s} has {d} bits per pixel and {d} bytes per row. It needs 16 and at least {d}.", .{ name, bits, stride, row_size });
            return error.UnsupportedFramebuffer;
        }
        return .{ .file = file, .stride = stride };
    }

    fn present(self: Framebuffer, io: std.Io, frame: []const u8) !void {
        if (self.stride == row_size) return self.file.writePositionalAll(io, frame, 0);
        var rows = std.mem.window(u8, frame, row_size, row_size);
        var offset: usize = 0;
        while (rows.next()) |row| : (offset += self.stride) try self.file.writePositionalAll(io, row, offset);
    }
};

/// What Linux knows about the device.
const State = struct {
    battery: u8 = 100,
    charging: bool = false,
    wifi: u3 = 0,
    clock: [2]u8 = .{ 0, 0 },
    date: Date = .{},
    uptime: u32 = 0,

    /// Brings `self` one step closer to `current` and returns that step as an event.
    fn nextChange(self: *State, current: State) ?Event {
        inline for (comptime std.meta.fieldNames(State)) |field| {
            const value = @field(current, field);
            if (!std.meta.eql(@field(self, field), value)) {
                @field(self, field) = value;
                return @unionInit(Event, field, value);
            }
        }
        return null;
    }
};

fn readBattery(io: std.Io, supplies: Dir, state: *State) !void {
    var entries = supplies.iterate();
    while (try entries.next(io)) |entry| {
        var supply = supplies.openDir(io, entry.name, .{}) catch continue;
        defer supply.close(io);
        var buffer: [32]u8 = undefined;
        const kind = readText(io, supply, "type", &buffer) orelse continue;
        if (!std.mem.eql(u8, kind, "Battery")) continue;
        state.battery = @intCast(@min(readNumber(io, supply, "capacity") orelse continue, 100));
        const status = readText(io, supply, "status", &buffer) orelse "";
        // A full battery counts as charging as long as the cable is plugged in.
        state.charging = std.mem.eql(u8, status, "Charging") or std.mem.eql(u8, status, "Full");
        return;
    }
}

/// Bars for the signal in /proc/net/wireless, whose fourth column is the level in dBm.
fn parseSignal(table: []const u8) u3 {
    var lines = std.mem.tokenizeScalar(u8, table, '\n');
    while (lines.next()) |line| {
        const colon = std.mem.indexOfScalar(u8, line, ':') orelse continue;
        var columns = std.mem.tokenizeScalar(u8, line[colon + 1 ..], ' ');
        _ = columns.next(); // status
        _ = columns.next(); // link quality
        const level = std.fmt.parseFloat(f32, columns.next() orelse continue) catch continue;
        if (level >= -55) return 4;
        if (level >= -65) return 3;
        if (level >= -75) return 2;
        return 1;
    }
    return 0;
}

/// Seconds between local time and UTC at a moment.
fn utcOffset(zone: std.Tz, seconds: i64) i64 {
    var offset: i64 = zone.timetypes[0].offset;
    for (zone.transitions) |transition| {
        if (transition.ts > seconds) break;
        offset = transition.timetype.offset;
    }
    return offset;
}

fn setTime(state: *State, zone: ?std.Tz, seconds: i64) void {
    const local = seconds + if (zone) |known| utcOffset(known, seconds) else 0;
    const of_day = @mod(local, std.time.s_per_day);
    state.clock = .{ @intCast(@divTrunc(of_day, 3600)), @intCast(@divTrunc(@mod(of_day, 3600), 60)) };
    state.date = .fromDays(@intCast(@max(@divFloor(local, std.time.s_per_day), 0)));
}

/// Minutes from /proc/uptime, which starts with seconds such as "11520.35".
fn parseUptime(text: []const u8) u32 {
    const seconds = std.fmt.parseInt(u32, std.mem.sliceTo(text, '.'), 10) catch return 0;
    return seconds / 60;
}

/// This program's process ID, which its children's QUBIX_CONTROL names.
fn ownId() std.posix.pid_t {
    return if (builtin.os.tag == .linux) std.os.linux.getpid() else std.c.getpid();
}

/// Whether the parent of this program is the system that QUBIX_CONTROL names.
fn isControlled(environment: *const std.process.Environ.Map) bool {
    if (!has_control) return false;
    const named = environment.get("QUBIX_CONTROL") orelse return false;
    const id = std.fmt.parseInt(std.posix.pid_t, named, 10) catch return false;
    return id == std.posix.getppid();
}

/// The environment of a program this one runs, which names this one as its system.
fn controlEnvironment(gpa: std.mem.Allocator, environment: *const std.process.Environ.Map) !std.process.Environ.Map {
    var map = try environment.clone(gpa);
    errdefer map.deinit();
    var buffer: [24]u8 = undefined;
    try map.put("QUBIX_CONTROL", std.fmt.bufPrint(&buffer, "{d}", .{ownId()}) catch unreachable);
    return map;
}

/// The first of up to two files that has something to read, or its end, or null when the time
/// is up first. The order says which one wins when both have.
fn firstReady(files: []const std.Io.File, timeout_ms: i64) !?usize {
    if (!has_control) return null;
    var polled: [2]std.posix.pollfd = undefined;
    for (files, polled[0..files.len]) |file, *entry| entry.* = .{ .fd = file.handle, .events = std.posix.POLL.IN, .revents = 0 };
    const wait: i32 = @intCast(std.math.clamp(timeout_ms, 0, std.math.maxInt(i32)));
    if (try std.posix.poll(polled[0..files.len], wait) == 0) return null;
    const ready = std.posix.POLL.IN | std.posix.POLL.HUP | std.posix.POLL.ERR;
    for (polled[0..files.len], 0..) |entry, index| if (entry.revents & ready != 0) return index;
    return null;
}

fn loadTimeZone(io: std.Io, gpa: std.mem.Allocator) !std.Tz {
    const file = try Dir.cwd().openFile(io, "/etc/localtime", .{});
    defer file.close(io);
    var buffer: [1024]u8 = undefined;
    var reader = file.reader(io, &buffer);
    return std.Tz.parse(gpa, &reader.interface);
}

pub const Linux = struct {
    framebuffer: Framebuffer,
    input: Input,
    decoder: keyboard.Decoder,
    zone: ?std.Tz,
    /// The system's lines on standard input, when the system opened this program.
    control: ?Input = null,
    /// The environment of the programs this one opens, which names this one as their system.
    child_environment: ?std.process.Environ.Map = null,
    reported: State = .{},
    current: State = .{},
    /// When the state is read again, in milliseconds of the real clock.
    read_at: i64 = 0,

    pub fn open(io: std.Io, gpa: std.mem.Allocator, environment: *const std.process.Environ.Map) !Linux {
        const simulated = environment.get("CARDPUTER_INPUT");
        const path = simulated orelse environment.get("LV_LINUX_KEYBOARD_DEVICE") orelse default_keyboard;
        const framebuffer = try Framebuffer.open(io, environment);
        errdefer framebuffer.file.close(io);
        return .{
            .framebuffer = framebuffer,
            .input = .{ .file = try Dir.cwd().openFile(io, path, .{}) },
            .decoder = .{ .layout = if (simulated == null) .device else .us },
            // Without a time zone the clock shows UTC.
            .zone = loadTimeZone(io, gpa) catch null,
            .control = if (isControlled(environment)) .{ .file = std.Io.File.stdin() } else null,
            .child_environment = if (has_control) controlEnvironment(gpa, environment) catch null else null,
        };
    }

    pub fn close(self: *Linux, io: std.Io) void {
        if (self.child_environment) |*map| map.deinit();
        if (self.zone) |*zone| zone.deinit();
        self.input.file.close(io);
        self.framebuffer.file.close(io);
    }

    pub fn present(self: *Linux, io: std.Io, frame: []const u8) !void {
        try self.framebuffer.present(io, frame);
    }

    fn readState(self: *Linux, io: std.Io, now_ms: i64) void {
        const cwd = Dir.cwd();
        if (cwd.openDir(io, "/sys/class/power_supply", .{ .iterate = true })) |opened| {
            var supplies = opened;
            defer supplies.close(io);
            readBattery(io, supplies, &self.current) catch {};
        } else |_| {}
        var buffer: [1024]u8 = undefined;
        self.current.wifi = parseSignal(cwd.readFile(io, "/proc/net/wireless", &buffer) catch "");
        self.current.uptime = parseUptime(cwd.readFile(io, "/proc/uptime", &buffer) catch "");
        setTime(&self.current, self.zone, @divTrunc(now_ms, 1000));
        // Wake up at the full minute at the latest, so that the clock is never late.
        self.read_at = now_ms + @min(state_interval_ms, 60_000 - @mod(now_ms, 60_000));
    }

    pub fn hasPending(self: *const Linux) bool {
        const has_line = if (self.control) |*control| std.mem.indexOfScalar(u8, control.unread(), '\n') != null else false;
        return has_line or self.input.unread().len >= record_size or !std.meta.eql(self.reported, self.current);
    }

    /// Drops the keys that have arrived and not been read: they were meant for another app.
    fn dropKeys(self: *Linux, io: std.Io) void {
        self.input.skip(self.input.unread().len);
        // A few reads at most: the keyboard sends little.
        for (0..16) |_| {
            if (firstReady(&.{self.input.file}, 0) catch null == null) break;
            if (!(self.input.fill(io, .none) catch false)) break;
            self.input.skip(self.input.unread().len);
        }
    }

    /// The next of the system's lines that has arrived whole, as an event.
    fn controlEvent(self: *Linux, io: std.Io) ?Event {
        const control = &(self.control orelse return null);
        while (std.mem.indexOfScalar(u8, control.unread(), '\n')) |length| {
            const line = control.unread()[0..length];
            control.skip(length + 1);
            const event = Event.parse(line) catch continue;
            if (event == .focus and event.focus) self.dropKeys(io);
            return event;
        }
        return null;
    }

    /// The next event, or nothing if there was none until `timeout_ms` or the next look at the
    /// state of the device.
    pub fn next(self: *Linux, io: std.Io, timeout_ms: ?i64) !?Event {
        const now_ms = std.Io.Clock.real.now(io).toMilliseconds();
        // Also when the clock was set back.
        if (now_ms >= self.read_at or self.read_at - now_ms > state_interval_ms) self.readState(io, now_ms);
        if (self.reported.nextChange(self.current)) |event| return event;
        if (self.controlEvent(io)) |event| return event;

        if (self.input.unread().len < record_size) {
            const wait = @min(timeout_ms orelse state_interval_ms, self.read_at - now_ms);
            if (self.control) |*control| {
                // The system's lines go first: "focus off" must come before the keys it hides.
                const ready = try firstReady(&.{ control.file, self.input.file }, wait) orelse return null;
                if (ready == 0) {
                    // The end of the system's lines ends this app, as in the emulator.
                    _ = try control.fill(io, .none);
                    return self.controlEvent(io);
                }
            }
            if (!try self.input.fill(io, .{ .duration = .{ .raw = .fromMilliseconds(wait), .clock = .awake } })) return null;
            if (self.input.unread().len < record_size) return null;
        }
        const record = self.input.unread()[0..record_size];
        const kind = std.mem.readInt(u16, record[16..18], .little);
        const code = std.mem.readInt(u16, record[18..20], .little);
        const value = std.mem.readInt(i32, record[20..24], .little);
        self.input.skip(record_size);
        if (kind != key_type) return null;
        return .{ .key = self.decoder.decode(code, value) orelse return null };
    }
};

test "the battery is found among the power supplies" {
    const io = std.testing.io;
    var supplies = std.testing.tmpDir(.{ .iterate = true });
    defer supplies.cleanup();
    const files = [_][2][]const u8{
        .{ "usb/type", "USB\n" },          .{ "bq27220-0/type", "Battery\n" },
        .{ "bq27220-0/capacity", "63\n" }, .{ "bq27220-0/status", "Charging\n" },
    };
    for ([_][]const u8{ "usb", "bq27220-0" }) |name| try supplies.dir.createDirPath(io, name);
    for (files) |file| try supplies.dir.writeFile(io, .{ .sub_path = file[0], .data = file[1] });

    var state: State = .{};
    try readBattery(io, supplies.dir, &state);
    try std.testing.expectEqual(63, state.battery);
    try std.testing.expect(state.charging);
}

test "the signal becomes bars" {
    const header = "Inter-| sta-|   Quality        |\n face | tus | link level noise |\n";
    try std.testing.expectEqual(0, parseSignal(header));
    try std.testing.expectEqual(4, parseSignal(header ++ " wlan0: 0000   70.  -40.  -256        0\n"));
    try std.testing.expectEqual(3, parseSignal(header ++ " wlan0: 0000   50.  -60.  -256        0\n"));
    try std.testing.expectEqual(1, parseSignal(header ++ " wlan0: 0000   10.  -90.  -256        0\n"));
}

test "the clock follows the time zone and its changes" {
    var winter: std.tz.Timetype = .{ .offset = 3600, .flags = 0, .name_data = undefined };
    var summer: std.tz.Timetype = .{ .offset = 7200, .flags = 1, .name_data = undefined };
    const zone: std.Tz = .{
        .allocator = std.testing.allocator,
        .transitions = &.{ .{ .ts = 1000, .timetype = &summer }, .{ .ts = 100_000, .timetype = &winter } },
        .timetypes = &.{ winter, summer },
        .leapseconds = &.{},
        .footer = null,
    };
    var state: State = .{};
    for ([_]struct { i64, [2]u8, u8 }{
        .{ 60, .{ 1, 1 }, 1 }, .{ 3600, .{ 3, 0 }, 1 }, .{ 100_000, .{ 4, 46 }, 2 }, .{ 86_000, .{ 1, 53 }, 2 },
    }) |expected| {
        setTime(&state, zone, expected[0]);
        try std.testing.expectEqual(expected[1], state.clock);
        try std.testing.expectEqual(expected[2], state.date.day);
    }
}

test "the uptime" {
    try std.testing.expectEqual(192, parseUptime("11520.35 40000.10\n"));
    try std.testing.expectEqual(0, parseUptime(""));
}

test "the system's lines become events, and only the system's children read them" {
    if (!has_control) return error.SkipZigTest;
    const io = std.testing.io;
    var directory = std.testing.tmpDir(.{});
    defer directory.cleanup();
    try directory.dir.writeFile(io, .{ .sub_path = "control", .data = "focus off\nhello\nfocus on\n" });
    try directory.dir.writeFile(io, .{ .sub_path = "keys", .data = "" });
    const control = try directory.dir.openFile(io, "control", .{});
    defer control.close(io);
    const keys = try directory.dir.openFile(io, "keys", .{});
    defer keys.close(io);
    var linux: Linux = .{
        .framebuffer = undefined,
        .input = .{ .file = keys },
        .decoder = .{ .layout = .us },
        .zone = null,
        .control = .{ .file = control },
    };
    _ = try linux.control.?.fill(io, .none);
    try std.testing.expect(linux.hasPending());
    try std.testing.expectEqual(Event{ .focus = false }, linux.controlEvent(io).?);
    // A line that is no event is skipped.
    try std.testing.expectEqual(Event{ .focus = true }, linux.controlEvent(io).?);
    try std.testing.expect(linux.controlEvent(io) == null);

    var environment: std.process.Environ.Map = .init(std.testing.allocator);
    defer environment.deinit();
    try std.testing.expect(!isControlled(&environment));
    var buffer: [24]u8 = undefined;
    try environment.put("QUBIX_CONTROL", try std.fmt.bufPrint(&buffer, "{d}", .{std.posix.getppid()}));
    try std.testing.expect(isControlled(&environment));
    var children = try controlEnvironment(std.testing.allocator, &environment);
    defer children.deinit();
    try std.testing.expectEqualStrings(try std.fmt.bufPrint(&buffer, "{d}", .{ownId()}), children.get("QUBIX_CONTROL").?);
}

test "changes are reported one by one" {
    var reported: State = .{};
    const current: State = .{ .battery = 40, .wifi = 2 };
    try std.testing.expectEqual(Event{ .battery = 40 }, reported.nextChange(current).?);
    try std.testing.expectEqual(Event{ .wifi = 2 }, reported.nextChange(current).?);
    try std.testing.expect(reported.nextChange(current) == null);
}
