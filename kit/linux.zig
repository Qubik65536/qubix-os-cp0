//! Linux as the host: the framebuffer, the keyboard, and the state of the device.
//!
//! This is what the kit uses on the device. It also works with the emulator of the stock
//! system, which provides a file and a pipe in place of the two device files.
//!
//! An app that Qubix OS opens reads the keyboard itself, but the system still tells it when it
//! leaves and comes back to the front: "focus off" and "focus on" on its standard input. The
//! system sets QUBIX_CONTROL to its own process ID, so that only its own children read their
//! input that way. A program that a shell in Terminal runs has another parent.
//!
//! The system times Esc and Tab on the same keyboard: holding one goes Home or locks. So an app
//! that the system opened holds a plain Esc or Tab back until it comes up, and gets it as a tap
//! only when it came up before the hold time. Fn+Tab, the app switcher, never reaches it.

const builtin = @import("builtin");
const std = @import("std");
const battery = @import("battery.zig");
const cover = @import("cover.zig");
const canvases = @import("canvas.zig");
const cap_record = @import("cap_record.zig");
const events = @import("event.zig");
const child = @import("child.zig");
const keyboard = @import("keyboard.zig");
const settings = @import("settings.zig");
const stopping = @import("stopping.zig");
const Date = @import("date.zig").Date;
const Input = @import("input.zig").Input;
const Zone = @import("time.zig").Zone;

const Dir = std.Io.Dir;
const Event = events.Event;
const KeyEvent = events.KeyEvent;

const default_framebuffers = [_][]const u8{ "/dev/fb_lcd", "/dev/fb0" };

/// How often the battery and Wi-Fi are read. Linux doesn't report a charger by itself.
const state_interval_ms = 5000;

/// Whether the system can tell its apps about the focus: Windows has no poll for pipes.
pub const has_control = builtin.os.tag != .windows;

/// How long a key is down before it repeats, and the time between its repeats: 30 a second.
const repeat_delay_ms = 400;
const repeat_interval_ms = 33;

/// One `struct input_event` on 64-bit Linux: a time of 16 bytes, type, code and value.
const record_size = 24;
const key_type = 1;

/// EVIOCGKEY of input.h: which keys are down now.
const keys_down_request = 0x8000_4518 | @as(u32, @sizeOf(keyboard.KeysDown)) << 16;

/// EVIOCSCLOCKID of input.h: which clock gives the times of the keys. Linux takes the one that the network can set otherwise.
const clock_request = 0x4004_45a0;

/// Asks the keyboard for times on the awake clock. False where the input is no keyboard of Linux.
fn useAwakeClock(file: std.Io.File) bool {
    if (builtin.os.tag != .linux) return false;
    const linux = std.os.linux;
    const clock: c_int = @intCast(@backingInt(linux.CLOCK.MONOTONIC));
    return linux.errno(linux.ioctl(file.handle, clock_request, @intFromPtr(&clock))) == .SUCCESS;
}

/// The keys that are down now, or null where the input is no keyboard of Linux, such as a pipe.
fn keysDown(file: std.Io.File) ?keyboard.KeysDown {
    if (builtin.os.tag != .linux) return null;
    const linux = std.os.linux;
    var keys: keyboard.KeysDown = @splat(0);
    if (linux.errno(linux.ioctl(file.handle, keys_down_request, @intFromPtr(&keys))) != .SUCCESS) return null;
    return keys;
}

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

const governor_path = "/sys/devices/system/cpu/cpufreq/policy0/scaling_governor";

/// Undoes how the stock launcher saves power while the display is off: it switches the panel off
/// and keeps the processor at its lowest speed. Stopped at that moment, it leaves both like that.
fn wakeDisplay(io: std.Io, display: std.Io.File) void {
    if (builtin.os.tag != .linux) return;
    const linux = std.os.linux;
    const set_blank = 0x4611; // FBIOBLANK in linux/fb.h; 0 is on
    const code = linux.errno(linux.ioctl(display.handle, set_blank, 0));
    if (code != .SUCCESS) std.log.info("can't switch the panel on: {t}", .{code});
    var buffer: [32]u8 = undefined;
    const governor = readText(io, Dir.cwd(), governor_path, &buffer) orelse return;
    if (!std.mem.eql(u8, governor, "powersave")) return;
    // Only root may write it, unless the stock launcher has opened it to the group gpio.
    Dir.cwd().writeFile(io, .{ .sub_path = governor_path, .data = "ondemand", .flags = .{ .truncate = false } }) catch |err|
        std.log.info("the processor stays at its lowest speed: {t}", .{err});
}

/// The display. A program that only draws, without keys, needs no more than this.
pub const Framebuffer = struct {
    file: std.Io.File,
    /// Bytes from one row to the next.
    stride: usize,

    const row_size = canvases.width * 2;

    pub fn open(io: std.Io, environment: *const std.process.Environ.Map) !Framebuffer {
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
        if (given == null) wakeDisplay(io, file);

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

    /// What the display shows now, whoever drew it. What can't be read is black.
    pub fn read(self: Framebuffer, io: std.Io, frame: []u8) !void {
        @memset(frame, 0);
        if (self.stride == row_size) {
            _ = try self.file.readPositionalAll(io, frame, 0);
            return;
        }
        var at: usize = 0;
        var offset: usize = 0;
        while (at + row_size <= frame.len) : (at += row_size) {
            _ = try self.file.readPositionalAll(io, frame[at..][0..row_size], offset);
            offset += self.stride;
        }
    }

    pub fn present(self: Framebuffer, io: std.Io, frame: []const u8) !void {
        if (self.stride == row_size) return self.file.writePositionalAll(io, frame, 0);
        var rows = std.mem.window(u8, frame, row_size, row_size);
        var offset: usize = 0;
        while (rows.next()) |row| : (offset += self.stride) try self.file.writePositionalAll(io, row, offset);
    }
};

/// What Linux knows about the device.
const State = struct {
    charging: bool = false,
    plugged: bool = false,
    /// Null while nobody knows it.
    battery: ?u8 = 100,
    wifi: u3 = 0,
    cap: events.Cap = .none,
    clock: [2]u8 = .{ 0, 0 },
    date: Date = .{},
    uptime: u32 = 0,

    /// Brings `self` one step closer to `current` and returns that step as an event.
    fn nextChange(self: *State, current: State) ?Event {
        for (Event.ofBattery(current.battery, current.charging, current.plugged)) |event| switch (event) {
            inline .battery, .charging, .plugged => |value, name| {
                const known = &@field(self, @tagName(name));
                if (std.meta.eql(known.*, value)) continue;
                known.* = value;
                return event;
            },
            else => unreachable,
        };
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

/// Takes what the battery says. One that is silent once keeps its last charge, and then nobody knows it: a charge of long ago could
/// turn the device off, or say that all is well.
fn takeBattery(state: *State, missed: *u8, found: ?battery.Reading) void {
    if (found) |reading| {
        missed.* = 0;
        state.battery = reading.percent;
        state.charging = reading.charging;
        state.plugged = reading.plugged;
        return;
    }
    missed.* +|= 1;
    if (missed.* > 1) state.battery = null;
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

fn setTime(state: *State, zone: *const Zone, seconds: i64) void {
    const local = zone.local(seconds);
    state.clock = .{ local.hour, local.minute };
    state.date = local.date();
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

/// The first of up to three files that has something to read, or its end, or null when the time
/// is up first. The order says which one wins when both have.
fn firstReady(files: []const std.Io.File, timeout_ms: i64) !?usize {
    if (!has_control) return null;
    var polled: [3]std.posix.pollfd = undefined;
    for (files, polled[0..files.len]) |file, *entry| entry.* = .{ .fd = file.handle, .events = std.posix.POLL.IN, .revents = 0 };
    const wait: i32 = @intCast(std.math.clamp(timeout_ms, 0, std.math.maxInt(i32)));
    if (try std.posix.poll(polled[0..files.len], wait) == 0) return null;
    const ready = std.posix.POLL.IN | std.posix.POLL.HUP | std.posix.POLL.ERR;
    for (polled[0..files.len], 0..) |entry, index| if (entry.revents & ready != 0) return index;
    return null;
}

/// When Linux saw a key event, in milliseconds, or null for a file that has no times.
fn recordTime(record: *const [record_size]u8) ?i64 {
    const seconds = std.mem.readInt(i64, record[0..8], .little);
    const microseconds = std.mem.readInt(i64, record[8..16], .little);
    if (seconds == 0 and microseconds == 0) return null;
    return seconds * 1000 + @divTrunc(microseconds, 1000);
}

/// Makes the repeats of a held key. The keyboard driver of the device sends none, so held keys
/// would never scroll or delete more than once. Only the last key pressed repeats.
const Repeater = struct {
    /// Key repeat in the settings.
    enabled: bool = true,
    /// The keyboard has sent a repeat of its own, so none are made.
    keyboard_repeats: bool = false,
    held: ?struct { code: u16, event: KeyEvent, due_ms: i64 } = null,

    /// Holding Esc or Tab goes Home or locks, which the system times. Modifiers never get here.
    fn repeats(event: KeyEvent) bool {
        return !event.is(.esc) and !event.is(.tab);
    }

    fn setEnabled(self: *Repeater, on: bool) void {
        self.enabled = on;
        if (!on) self.held = null;
    }

    /// Follows a code and value of Linux, with the event the decoder made of it. Returns
    /// whether that event goes on: a repeat of the keyboard doesn't while key repeat is off.
    fn follow(self: *Repeater, code: u16, value: i32, event: ?KeyEvent, now_ms: i64) bool {
        switch (value) {
            0 => if (self.held) |held| {
                if (held.code == code) self.held = null;
            },
            1 => {
                // Another key went down, a modifier too, so the held one repeats no more.
                self.held = null;
                const pressed = event orelse return true;
                if (!self.enabled or self.keyboard_repeats or !repeats(pressed)) return true;
                var repeat = pressed;
                repeat.repeat = true;
                self.held = .{ .code = code, .event = repeat, .due_ms = now_ms + repeat_delay_ms };
            },
            else => {
                self.keyboard_repeats = true;
                self.held = null;
                return self.enabled;
            },
        }
        return true;
    }

    /// Milliseconds until the next repeat, or null while no key is held.
    fn dueIn(self: *const Repeater, now_ms: i64) ?i64 {
        const held = self.held orelse return null;
        return @max(held.due_ms - now_ms, 0);
    }

    /// The repeat that is due, if any. It is the press as it went down, with `repeat` set.
    fn take(self: *Repeater, now_ms: i64) ?KeyEvent {
        const held = if (self.held) |*held| held else return null;
        if (now_ms < held.due_ms) return null;
        held.due_ms += repeat_interval_ms;
        // After a long wait, such as a slow frame, the next comes in time rather than all at once.
        if (held.due_ms <= now_ms) held.due_ms = now_ms + repeat_interval_ms;
        return held.event;
    }
};

/// Keeps a plain Esc or Tab from an app that the system opened, until it is known to be a tap.
/// Held for the hold time, it is the system's, and the app gets nothing of it: no press, no
/// repeat and no release. Keys are matched by their code, since a tapped modifier may be down
/// by the time the key comes up.
const HoldBack = struct {
    /// A plain Esc or Tab that is down, and when it went down.
    pending: ?struct { code: u16, press: KeyEvent, at_ms: i64 } = null,
    /// Fn+Tab while it is down: its repeats and its release are dropped too.
    switch_code: ?u16 = null,
    /// The release of a tap, which the app gets right after its press.
    release: ?KeyEvent = null,

    /// The event the app gets now, if any. `at_ms` is when the key changed.
    fn filter(self: *HoldBack, code: u16, event: KeyEvent, at_ms: i64) ?KeyEvent {
        if (event.phase() == .press) {
            if (child.isSwitchKey(event)) {
                self.switch_code = code;
                return null;
            }
            if (child.holdKey(event) == null) return event;
            self.pending = .{ .code = code, .press = event, .at_ms = at_ms };
            return null;
        }
        if (self.switch_code == code) {
            if (!event.down) self.switch_code = null;
            return null;
        }
        const pending = self.pending orelse return event;
        if (pending.code != code) return event;
        if (event.down) return null;
        self.pending = null;
        if (at_ms - pending.at_ms >= events.tap_ms) return null;
        self.release = event;
        return pending.press;
    }

    fn takeRelease(self: *HoldBack) ?KeyEvent {
        defer self.release = null;
        return self.release;
    }
};

/// Where the settings file is. One host per program, so it can live here.
var settings_buffer: [512]u8 = undefined;

pub const Linux = struct {
    framebuffer: Framebuffer,
    input: Input,
    decoder: keyboard.Decoder,
    /// The modifiers that the app was told about, or null when it has to hear them again.
    told_modifiers: ?events.Modifiers = .{},
    zone: Zone,
    /// Where the time zone is looked up again each minute, as Settings may have changed it.
    environment: ?*const std.process.Environ.Map = null,
    zone_minute: i64 = 0,
    /// The system's lines on standard input, when the system opened this program.
    control: ?Input = null,
    gpa: ?std.mem.Allocator = null,
    /// The environment of the programs this one opens, which names this one as their system. Null until the first one opens.
    child_environment: ?std.process.Environ.Map = null,
    reported: State = .{},
    current: State = .{},
    /// When the state is read again, in milliseconds of the real clock.
    read_at: i64 = 0,
    /// The system says what the battery has while this app is in front, so that its warnings and the charge beside them are of the same
    /// moment. Two looks of their own can be 5 seconds apart, with a charger that came in between.
    is_told_battery: bool = false,
    /// How often in a row the battery didn't answer. The first look has no charge from before to keep.
    missed_readings: u8 = 1,
    /// The presses until this moment do nothing, on the awake clock, as long as the keyboard has had more to read since then.
    ignored_until: ?i64 = null,
    /// When the key of the last event went down, on the awake clock. Null for a release, a repeat and a file without times.
    pressed_at: ?i64 = null,
    /// The keyboard gives its times on the awake clock, and not on the one that the network sets.
    has_awake_times: bool = false,
    repeater: Repeater = .{},
    /// Only in an app that the system opened, which times Esc and Tab on the same keyboard.
    hold_back: ?HoldBack = null,
    /// The settings file, which says whether held keys repeat.
    settings_path: ?[]const u8 = null,

    pub fn open(io: std.Io, gpa: std.mem.Allocator, environment: *const std.process.Environ.Map) !Linux {
        const simulated = environment.get("CARDPUTER_INPUT");
        const path = simulated orelse keyboard.devicePath(environment);
        const framebuffer = try Framebuffer.open(io, environment);
        errdefer framebuffer.file.close(io);
        const controlled = isControlled(environment);
        var linux: Linux = .{
            .framebuffer = framebuffer,
            .input = .{ .file = try Dir.cwd().openFile(io, path, .{}) },
            .decoder = .{ .layout = if (simulated == null) .device else .us },
            // Without a time zone the clock shows UTC.
            .zone = .load(io, environment),
            .environment = environment,
            .control = if (controlled) .{ .file = std.Io.File.stdin() } else null,
            .hold_back = if (controlled) .{} else null,
            .gpa = gpa,
            .settings_path = settings.path(environment, &settings_buffer),
        };
        linux.has_awake_times = useAwakeClock(linux.input.file);
        linux.readSettings(io);
        return linux;
    }

    /// Reads whether held keys repeat: at the start, and when Settings may have changed it.
    pub fn readSettings(self: *Linux, io: std.Io) void {
        const path = self.settings_path orelse return;
        self.repeater.setEnabled(settings.load(io, path).key_repeat);
    }

    /// The environment of a program that this one opens. A program that got the one of this program instead wouldn't know that it is
    /// paused and brought back, and could act on an old key. So without memory for a copy it doesn't open, and the next try makes one.
    pub fn childEnvironment(self: *Linux) !*std.process.Environ.Map {
        if (!has_control) return error.NoControl;
        if (self.child_environment == null) self.child_environment = try controlEnvironment(self.gpa orelse return error.NoEnvironment, self.environment orelse return error.NoEnvironment);
        return &self.child_environment.?;
    }

    pub fn close(self: *Linux, io: std.Io) void {
        if (self.child_environment) |*map| map.deinit();
        self.input.file.close(io);
        self.framebuffer.file.close(io);
    }

    pub fn present(self: *Linux, io: std.Io, frame: []const u8) !void {
        try self.framebuffer.present(io, frame);
    }

    fn readState(self: *Linux, io: std.Io, now_ms: i64) void {
        const cwd = Dir.cwd();
        if (!self.is_told_battery) {
            const reading = if (cwd.openDir(io, battery.folder, .{ .iterate = true })) |opened| reading: {
                var supplies = opened;
                defer supplies.close(io);
                break :reading battery.read(io, supplies);
            } else |_| null;
            takeBattery(&self.current, &self.missed_readings, reading);
        }
        var buffer: [1024]u8 = undefined;
        self.current.wifi = parseSignal(cwd.readFile(io, "/proc/net/wireless", &buffer) catch "");
        self.current.uptime = parseUptime(cwd.readFile(io, "/proc/uptime", &buffer) catch "");
        if (self.environment) |environment| {
            const seen = cap_record.read(io, environment);
            self.current.cap = if (seen) |found| (if (found.is_now) found.cap else .none) else .none;
        }
        const minute = @divTrunc(now_ms, 60_000);
        if (self.environment) |environment| if (minute != self.zone_minute) {
            self.zone = .load(io, environment);
            self.zone_minute = minute;
        };
        setTime(&self.current, &self.zone, @divTrunc(now_ms, 1000));
        // Wake up at the full minute at the latest, so that the clock is never late.
        self.read_at = now_ms + @min(state_interval_ms, 60_000 - @mod(now_ms, 60_000));
    }

    pub fn hasPending(self: *const Linux) bool {
        const has_line = if (self.control) |*control| std.mem.indexOfScalar(u8, control.unread(), '\n') != null else false;
        const has_release = if (self.hold_back) |back| back.release != null else false;
        return has_line or has_release or self.input.unread().len >= record_size or !std.meta.eql(self.reported, self.current);
    }

    /// Whether the keyboard or the system has more for this app that isn't read yet, or this app was asked to end.
    pub fn isReady(self: *const Linux) bool {
        if (stopping.isAsked()) return true;
        if (self.control) |*control| if (control.isReady()) return true;
        return self.input.isReady();
    }

    /// Drops the keys that have been read and not used. A modifier among them still counts.
    fn dropRead(self: *Linux) void {
        while (self.input.unread().len >= record_size) : (self.input.skip(record_size)) {
            const record = self.input.unread()[0..record_size];
            if (std.mem.readInt(u16, record[16..18], .little) != key_type) continue;
            _ = self.decoder.decode(std.mem.readInt(u16, record[18..20], .little), std.mem.readInt(i32, record[20..24], .little));
        }
    }

    /// Drops the keys that have arrived and not been read: they were meant for another app. Then takes
    /// the modifiers from Linux, as some may have changed while the system had the keyboard for itself.
    fn dropKeys(self: *Linux, io: std.Io) void {
        self.ignored_until = null;
        self.dropRead();
        // A few reads at most: the keyboard sends little.
        for (0..16) |_| {
            if (firstReady(&.{self.input.file}, 0) catch null == null) break;
            if (!(self.input.fill(io, .none) catch false)) break;
            self.dropRead();
        }
        if (keysDown(self.input.file)) |keys| self.decoder.follow(&keys);
        self.told_modifiers = null;
    }

    /// Lets the presses that have arrived do nothing: they were meant for what has just gone from the screen. Their releases, and those
    /// of keys from before, still come, so that nothing looks held.
    pub fn ignorePresses(self: *Linux, io: std.Io) void {
        self.ignored_until = std.Io.Clock.awake.now(io).toMilliseconds();
        // An Esc or Tab that is held back comes at its release, and is a press from before too.
        if (self.hold_back) |*back| back.pending = null;
    }

    /// The time of a record on the awake clock.
    fn awakeTime(self: *const Linux, io: std.Io, at_ms: ?i64) ?i64 {
        const time = at_ms orelse return null;
        if (self.has_awake_times) return time;
        const awake_ms = std.Io.Clock.awake.now(io).toMilliseconds();
        return fromReal(time, awake_ms, std.Io.Clock.real.now(io).toMilliseconds());
    }

    /// Never later than it was, or a press from before a moment would count as one after it. The two clocks are cut to milliseconds at
    /// different points, and the awake one has to be read first.
    fn fromReal(time_ms: i64, awake_ms: i64, real_ms: i64) i64 {
        return awake_ms - (real_ms + 1 - time_ms);
    }

    /// Whether the count had the display when the key of the last event went down.
    pub fn wasCovered(self: *const Linux, io: std.Io) bool {
        const at_ms = self.pressed_at orelse return false;
        return cover.has(io, self.environment, at_ms);
    }

    /// Keeps what the system says about the battery. It isn't reported a second time.
    fn takeTold(self: *Linux, event: Event) void {
        for ([_]*State{ &self.reported, &self.current }) |state| switch (event) {
            .battery => |charge| state.battery = charge,
            .charging => |on| state.charging = on,
            .plugged => |on| state.plugged = on,
            else => return,
        };
        self.is_told_battery = true;
    }

    /// The next of the system's lines that has arrived whole, as an event.
    fn controlEvent(self: *Linux, io: std.Io) ?Event {
        const control = &(self.control orelse return null);
        while (std.mem.indexOfScalar(u8, control.unread(), '\n')) |length| {
            const line = control.unread()[0..length];
            control.skip(length + 1);
            const event = Event.parse(line) catch continue;
            // The keys come from the keyboard. One from here too would act twice.
            if (event == .key) continue;
            if (event == .focus) {
                // A key held before is not this app's to repeat, nor to tap.
                self.repeater.held = null;
                if (self.hold_back) |*back| back.* = .{};
                if (event.focus) {
                    self.dropKeys(io);
                    self.readSettings(io);
                } else {
                    // Behind another app nobody says it, so it looks by itself again.
                    self.is_told_battery = false;
                    self.read_at = 0;
                }
            }
            self.takeTold(event);
            return event;
        }
        return null;
    }

    /// The event the app gets of a key event, which a plain Esc or Tab may be held back from.
    fn holdBack(self: *Linux, code: u16, event: KeyEvent, at_ms: i64) ?KeyEvent {
        const back = if (self.hold_back) |*back| back else return event;
        return back.filter(code, event, at_ms);
    }

    /// The key event of a code and value, with the repeats it starts or stops.
    fn keyEvent(self: *Linux, code: u16, value: i32, now_ms: i64) ?KeyEvent {
        const event = self.decoder.decode(code, value);
        if (!self.repeater.follow(code, value, event, now_ms)) return null;
        return event;
    }

    /// The modifiers, if the app doesn't know them yet.
    fn modifiersEvent(self: *Linux) ?Event {
        const modifiers = self.decoder.modifiers();
        if (self.told_modifiers) |told| if (std.meta.eql(told, modifiers)) return null;
        self.told_modifiers = modifiers;
        return .{ .modifiers = modifiers };
    }

    /// The next event, or nothing if there was none until `timeout_ms`, the next repeat of a
    /// held key or the next look at the state of the device.
    pub fn next(self: *Linux, io: std.Io, timeout_ms: ?i64) !?Event {
        if (stopping.isAsked()) return error.EndOfStream;
        self.pressed_at = null;
        if (self.hold_back) |*back| if (back.takeRelease()) |release| return .{ .key = release };
        const now_ms = std.Io.Clock.real.now(io).toMilliseconds();
        // Also when the clock was set back.
        if (now_ms >= self.read_at or self.read_at - now_ms > state_interval_ms) self.readState(io, now_ms);
        if (self.reported.nextChange(self.current)) |event| return event;
        if (self.controlEvent(io)) |event| return event;
        if (self.modifiersEvent()) |event| return event;

        if (self.input.unread().len == 0 and self.ignored_until != null and firstReady(&.{self.input.file}, 0) catch null == null) self.ignored_until = null;
        if (self.input.unread().len < record_size) {
            const awake_ms = std.Io.Clock.awake.now(io).toMilliseconds();
            // An app that was busy, such as while it saved a file, may find the release of the key
            // it takes for held still waiting, or a line of the system, such as the end that
            // quits it. Both go before a repeat, or a slow app would only ever see repeats.
            const is_waiting = self.repeater.dueIn(awake_ms) == 0 and
                (if (self.control) |control| try firstReady(&.{ control.file, self.input.file }, 0) else try firstReady(&.{self.input.file}, 0)) != null;
            if (!is_waiting) if (self.repeater.take(awake_ms)) |repeat| return .{ .key = repeat };
            var wait = @min(timeout_ms orelse state_interval_ms, self.read_at - now_ms);
            // Only while a key is held: otherwise the wait is as long as before.
            if (self.repeater.dueIn(awake_ms)) |due| wait = @min(wait, due);
            if (self.control != null or stopping.file() != null) {
                // The system's lines go before the keys: "focus off" must come before those it hides.
                var files: [3]std.Io.File = undefined;
                var count: usize = 0;
                for ([_]?std.Io.File{ stopping.file(), if (self.control) |control| control.file else null, self.input.file }) |file| if (file) |waited| {
                    files[count] = waited;
                    count += 1;
                };
                const ready = files[try firstReady(files[0..count], wait) orelse return null];
                if (stopping.file()) |asked| if (ready.handle == asked.handle) return error.EndOfStream;
                if (self.control) |*control| if (ready.handle == control.file.handle) {
                    // The end of the system's lines ends this app, as in the emulator.
                    _ = try control.fill(io, .none);
                    return self.controlEvent(io);
                };
            }
            if (!try self.input.fill(io, .{ .duration = .{ .raw = .fromMilliseconds(wait), .clock = .awake } })) return null;
            if (self.input.unread().len < record_size) return null;
        }
        const record = self.input.unread()[0..record_size];
        const kind = std.mem.readInt(u16, record[16..18], .little);
        const code = std.mem.readInt(u16, record[18..20], .little);
        const value = std.mem.readInt(i32, record[20..24], .little);
        const at_ms = recordTime(record);
        self.input.skip(record_size);
        if (kind != key_type) return null;
        const awake_ms = std.Io.Clock.awake.now(io).toMilliseconds();
        // Without times, all that waited is read before the first moment with nothing to read.
        if (self.ignored_until) |until| if ((self.awakeTime(io, at_ms) orelse until) > until) {
            self.ignored_until = null;
        };
        const is_ignored = self.ignored_until != null;
        const event = self.keyEvent(code, value, awake_ms) orelse return self.modifiersEvent();
        if (is_ignored and event.down) return null;
        const pending = if (self.hold_back) |back| back.pending else null;
        // The time Linux gave the key, so that a slow frame can't make a tap look held.
        const given = self.holdBack(code, event, at_ms orelse awake_ms) orelse return null;
        // An Esc or Tab that was held back comes at its release, and went down before.
        self.pressed_at = if (given.phase() != .press) null else self.awakeTime(io, if (event.down) at_ms else if (pending) |held| held.at_ms else null);
        return .{ .key = given };
    }
};

test "a battery that is silent twice in a row has no charge, and none from the start" {
    var state: State = .{};
    var missed: u8 = 1;
    takeBattery(&state, &missed, null);
    try std.testing.expectEqual(null, state.battery);
    const low: battery.Reading = .{ .percent = 3, .charging = false, .plugged = false };
    takeBattery(&state, &missed, low);
    try std.testing.expectEqual(3, state.battery);
    takeBattery(&state, &missed, null);
    try std.testing.expectEqual(3, state.battery);
    takeBattery(&state, &missed, low);
    takeBattery(&state, &missed, null);
    try std.testing.expectEqual(3, state.battery);
    takeBattery(&state, &missed, null);
    try std.testing.expectEqual(null, state.battery);
    // The charger counts as before, or its end would look like a battery without one.
    takeBattery(&state, &missed, .{ .percent = 15, .charging = true, .plugged = true });
    for (0..2) |_| takeBattery(&state, &missed, null);
    try std.testing.expect(state.battery == null and state.plugged);
}

test "no step from one reading to the next looks like an empty battery, or charges without a charger" {
    const low_battery = @import("low_battery.zig");
    const charges = [_]?u8{ null, 2, 3, 4, 5, 60 };
    for (charges) |before| for (charges) |after| for ([_][2]bool{ .{ false, false }, .{ false, true }, .{ true, true } }) |was| for ([_][2]bool{ .{ false, false }, .{ false, true }, .{ true, true } }) |is| {
        var reported: State = .{ .battery = before, .charging = was[0], .plugged = was[1] };
        const current: State = .{ .battery = after, .charging = is[0], .plugged = is[1] };
        const isEmpty = struct {
            fn check(state: State) bool {
                return low_battery.isEmpty(state.battery orelse 100, state.charging or state.plugged);
            }
        }.check;
        const is_allowed = isEmpty(reported) or isEmpty(current);
        while (reported.nextChange(current)) |_| {
            try std.testing.expect(is_allowed or !isEmpty(reported));
            try std.testing.expect(reported.plugged or !reported.charging);
        }
        try std.testing.expectEqual(current, reported);
    };
}

test "the signal becomes bars" {
    const header = "Inter-| sta-|   Quality        |\n face | tus | link level noise |\n";
    try std.testing.expectEqual(0, parseSignal(header));
    try std.testing.expectEqual(4, parseSignal(header ++ " wlan0: 0000   70.  -40.  -256        0\n"));
    try std.testing.expectEqual(3, parseSignal(header ++ " wlan0: 0000   50.  -60.  -256        0\n"));
    try std.testing.expectEqual(1, parseSignal(header ++ " wlan0: 0000   10.  -90.  -256        0\n"));
}

test "the clock follows the time zone and its changes" {
    var zone: Zone = .{ .first_offset = 3600, .count = 2 };
    zone.times[0..2].* = .{ 1000, 100_000 };
    zone.offsets[0..2].* = .{ 7200, 3600 };
    var state: State = .{};
    for ([_]struct { i64, [2]u8, u8 }{
        .{ 60, .{ 1, 1 }, 1 }, .{ 3600, .{ 3, 0 }, 1 }, .{ 100_000, .{ 4, 46 }, 2 }, .{ 86_000, .{ 1, 53 }, 2 },
    }) |expected| {
        setTime(&state, &zone, expected[0]);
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
        .zone = .utc,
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

test "an app takes the battery from the system while it is in front, and looks by itself behind another one" {
    if (!has_control) return error.SkipZigTest;
    const io = std.testing.io;
    var directory = std.testing.tmpDir(.{});
    defer directory.cleanup();
    try directory.dir.writeFile(io, .{ .sub_path = "control", .data = "battery 4\ncharging off\nplugged off\nlow_battery low\nbattery unknown\nfocus off\n" });
    const control = try directory.dir.openFile(io, "control", .{});
    defer control.close(io);
    // It has just looked by itself: a full battery on the charger, of which nothing was reported yet.
    var linux: Linux = .{
        .framebuffer = undefined,
        .input = undefined,
        .decoder = .{ .layout = .us },
        .zone = .utc,
        .control = .{ .file = control },
        .current = .{ .battery = 6, .charging = true, .plugged = true },
        .reported = .{ .battery = 6, .charging = true },
        .read_at = std.math.maxInt(i64),
    };
    _ = try linux.control.?.fill(io, .none);
    for ([_]Event{ .{ .battery = 4 }, .{ .charging = false }, .{ .plugged = false }, .{ .low_battery = .low } }) |wanted| {
        try std.testing.expectEqual(wanted, linux.controlEvent(io).?);
        try std.testing.expect(linux.is_told_battery);
    }
    // Neither its own look nor the next one says anything else.
    try std.testing.expectEqual(null, linux.reported.nextChange(linux.current));
    const read_at = linux.read_at;
    linux.readState(io, 0);
    try std.testing.expectEqual(4, linux.current.battery);
    linux.read_at = read_at;
    try std.testing.expectEqual(Event{ .battery = null }, linux.controlEvent(io).?);
    try std.testing.expectEqual(null, linux.current.battery);
    _ = linux.controlEvent(io);
    try std.testing.expect(!linux.is_told_battery and linux.read_at == 0);
}

test "changes are reported one by one" {
    var reported: State = .{};
    const current: State = .{ .battery = 40, .wifi = 2 };
    try std.testing.expectEqual(Event{ .battery = 40 }, reported.nextChange(current).?);
    try std.testing.expectEqual(Event{ .wifi = 2 }, reported.nextChange(current).?);
    try std.testing.expect(reported.nextChange(current) == null);
}

/// A host with the keyboard of the device and nothing else, for the tests of repeats.
fn deviceKeyboard() Linux {
    return .{ .framebuffer = undefined, .input = undefined, .decoder = .{ .layout = .device }, .zone = .utc };
}

test "a held key repeats after 400 ms, then 30 times a second, as it went down" {
    var linux = deviceKeyboard();
    _ = linux.keyEvent(42, 1, 0); // Shift
    try std.testing.expect(!linux.keyEvent(30, 1, 0).?.repeat);
    _ = linux.keyEvent(42, 0, 10);
    try std.testing.expect(linux.repeater.take(399) == null);
    try std.testing.expectEqual(1, linux.repeater.dueIn(399).?);
    for ([_]i64{ 400, 433, 466 }) |due| {
        try std.testing.expect(linux.repeater.take(due - 1) == null);
        const repeat = linux.repeater.take(due).?;
        try std.testing.expect(repeat.repeat and repeat.down and repeat.shift and repeat.key.character == 'A');
    }
    // After a long wait, one repeat comes at once and the next in time.
    try std.testing.expect(linux.repeater.take(1000) != null);
    try std.testing.expect(linux.repeater.take(1000) == null);
    try std.testing.expectEqual(33, linux.repeater.dueIn(1000).?);
}

test "a release or another key stops a repeat, and Esc, Tab and the modifiers never repeat" {
    var linux = deviceKeyboard();
    _ = linux.keyEvent(30, 1, 0);
    _ = linux.keyEvent(30, 0, 200);
    try std.testing.expect(linux.repeater.dueIn(200) == null);
    try std.testing.expect(linux.repeater.take(1000) == null);
    // The last key pressed takes over, and the release of the first doesn't stop it.
    _ = linux.keyEvent(30, 1, 1000);
    _ = linux.keyEvent(14, 1, 1100); // Backspace
    _ = linux.keyEvent(30, 0, 1200);
    try std.testing.expect(linux.repeater.take(1499) == null);
    try std.testing.expect(linux.repeater.take(1500).?.is(.backspace));
    // A modifier that goes down stops it too.
    _ = linux.keyEvent(29, 1, 1510);
    try std.testing.expect(linux.repeater.dueIn(1510) == null);
    _ = linux.keyEvent(29, 0, 1520);
    // Esc, Tab, Shift, Ctrl, Alt, Sym and Fn.
    for ([_]u16{ 1, 15, 42, 29, 56, 383, 389 }) |code| {
        _ = linux.keyEvent(code, 1, 2000);
        try std.testing.expect(linux.repeater.dueIn(2000) == null);
        try std.testing.expect(linux.repeater.take(3000) == null);
        _ = linux.keyEvent(code, 0, 3000);
    }
}

/// A key event as Linux writes it, at a time in milliseconds.
fn keyRecord(ms: i64, code: u16, value: i32) [record_size]u8 {
    var bytes: [record_size]u8 = undefined;
    std.mem.writeInt(i64, bytes[0..8], @divTrunc(ms, 1000), .little);
    std.mem.writeInt(i64, bytes[8..16], @mod(ms, 1000) * 1000, .little);
    std.mem.writeInt(u16, bytes[16..18], key_type, .little);
    std.mem.writeInt(u16, bytes[18..20], code, .little);
    std.mem.writeInt(i32, bytes[20..24], value, .little);
    return bytes;
}

/// The next key event, past the changes of the device's state that come first.
fn nextKey(linux: *Linux, io: std.Io) !KeyEvent {
    for (0..32) |_| if (try linux.next(io, 0)) |event| if (event == .key) return event.key;
    return error.NoKey;
}

test "a key let go while the app was busy gets its release, not a repeat" {
    if (!has_control) return error.SkipZigTest;
    const io = std.testing.io;
    var directory = std.testing.tmpDir(.{});
    defer directory.cleanup();
    const press = keyRecord(1_700_000_000_000, 28, 1);
    try directory.dir.writeFile(io, .{ .sub_path = "keys", .data = &press });
    const keys = try directory.dir.openFile(io, "keys", .{});
    defer keys.close(io);
    var linux = deviceKeyboard();
    linux.input = .{ .file = keys };
    try std.testing.expectEqual(.press, (try nextKey(&linux, io)).phase());
    // Enter saves a photo for two seconds. The release waits in the keyboard's file meanwhile.
    try directory.dir.writeFile(io, .{ .sub_path = "keys", .data = &(press ++ keyRecord(1_700_000_000_030, 28, 0)) });
    linux.repeater.held.?.due_ms = 0;
    try std.testing.expectEqual(.release, (try nextKey(&linux, io)).phase());
    try std.testing.expect(linux.repeater.held == null);
}

test "a line of the system comes before a repeat, so a slow app still hears it" {
    if (!has_control) return error.SkipZigTest;
    const io = std.testing.io;
    var directory = std.testing.tmpDir(.{});
    defer directory.cleanup();
    const press = keyRecord(1_700_000_000_000, 28, 1);
    try directory.dir.writeFile(io, .{ .sub_path = "keys", .data = &press });
    const keys = try directory.dir.openFile(io, "keys", .{});
    defer keys.close(io);
    var linux = deviceKeyboard();
    linux.input = .{ .file = keys };
    try std.testing.expectEqual(.press, (try nextKey(&linux, io)).phase());
    // Opened only now: a file is always ready, where the system's pipe waits for a line.
    try directory.dir.writeFile(io, .{ .sub_path = "control", .data = "focus off\n" });
    const control = try directory.dir.openFile(io, "control", .{});
    defer control.close(io);
    linux.control = .{ .file = control };
    linux.repeater.held.?.due_ms = 0;
    try std.testing.expectEqual(Event{ .focus = false }, (try linux.next(io, 0)).?);
    try std.testing.expect(linux.repeater.held == null);
}

test "a time of the other clock never comes out later than it was" {
    // In microseconds: when the key went down, how much later it is read, and how far the clocks are apart.
    for ([_]i64{ 0, 400, 999 }) |pressed_us| for ([_]i64{ 0, 1, 700, 5000 }) |later_us| for ([_]i64{ 0, 300, 999 }) |apart_us| {
        const now_us = pressed_us + later_us;
        const found = Linux.fromReal(@divFloor(pressed_us + apart_us, 1000), @divFloor(now_us, 1000), @divFloor(now_us + apart_us, 1000));
        try std.testing.expect(found <= @divFloor(pressed_us, 1000) and found >= @divFloor(pressed_us, 1000) - 2);
    };
}

test "a press that is ignored does nothing, and the next one does" {
    if (!has_control) return error.SkipZigTest;
    const io = std.testing.io;
    var directory = std.testing.tmpDir(.{});
    defer directory.cleanup();
    const at = 1_700_000_000_000;
    const before = keyRecord(at, 30, 1);
    const waiting = keyRecord(at, 15, 1) ++ keyRecord(at, 28, 1) ++ keyRecord(at, 30, 0) ++ keyRecord(at, 15, 0);
    try directory.dir.writeFile(io, .{ .sub_path = "keys", .data = &before });
    const keys = try directory.dir.openFile(io, "keys", .{});
    defer keys.close(io);
    var linux = deviceKeyboard();
    linux.input = .{ .file = keys };
    linux.hold_back = .{};
    try std.testing.expectEqual(.press, (try nextKey(&linux, io)).phase());
    try directory.dir.writeFile(io, .{ .sub_path = "keys", .data = &(before ++ waiting) });
    linux.ignorePresses(io);
    // The A from before comes up. Tab is no tap, as its press did nothing.
    try std.testing.expectEqual(.release, (try nextKey(&linux, io)).phase());
    try std.testing.expectEqual(.release, (try nextKey(&linux, io)).phase());
    // A key that is pressed after that counts, also when it waits behind them.
    const later = std.Io.Clock.real.now(io).toMilliseconds() + 1000;
    try directory.dir.writeFile(io, .{ .sub_path = "keys", .data = &(before ++ waiting ++ keyRecord(at, 28, 1) ++ keyRecord(at, 28, 0) ++ keyRecord(later, 28, 1)) });
    try std.testing.expectEqual(.release, (try nextKey(&linux, io)).phase());
    const enter = try nextKey(&linux, io);
    try std.testing.expect(enter.is(.enter) and enter.phase() == .press);
}

test "with key repeat off nothing repeats, not even the keyboard's own repeats" {
    var linux = deviceKeyboard();
    linux.repeater.setEnabled(false);
    _ = linux.keyEvent(30, 1, 0);
    try std.testing.expect(linux.repeater.dueIn(0) == null);
    try std.testing.expect(linux.repeater.take(5000) == null);
    try std.testing.expect(linux.keyEvent(30, 2, 250) == null);
    try std.testing.expect(!linux.keyEvent(30, 0, 5000).?.down);
}

test "a keyboard that repeats by itself gets no repeats made" {
    var linux = deviceKeyboard();
    _ = linux.keyEvent(30, 1, 0);
    try std.testing.expect(linux.keyEvent(30, 2, 250).?.repeat);
    try std.testing.expect(linux.repeater.take(400) == null);
    _ = linux.keyEvent(31, 1, 1000);
    try std.testing.expect(linux.repeater.dueIn(1000) == null);
}

test "key repeat follows the settings, read again when the app comes back to the front" {
    if (!has_control) return error.SkipZigTest;
    const io = std.testing.io;
    var directory = std.testing.tmpDir(.{});
    defer directory.cleanup();
    try directory.dir.writeFile(io, .{ .sub_path = "settings.conf", .data = "key-repeat off\n" });
    try directory.dir.writeFile(io, .{ .sub_path = "control", .data = "focus off\nfocus on\n" });
    try directory.dir.writeFile(io, .{ .sub_path = "keys", .data = "" });
    var folder_buffer: [std.fs.max_path_bytes]u8 = undefined;
    const folder = folder_buffer[0..try directory.dir.realPathFile(io, ".", &folder_buffer)];
    var path_buffer: [std.fs.max_path_bytes]u8 = undefined;
    const path = try std.fmt.bufPrint(&path_buffer, "{s}/settings.conf", .{folder});
    const control = try directory.dir.openFile(io, "control", .{});
    defer control.close(io);
    const keys = try directory.dir.openFile(io, "keys", .{});
    defer keys.close(io);
    var linux = deviceKeyboard();
    linux.input = .{ .file = keys };
    linux.control = .{ .file = control };
    linux.settings_path = path;

    linux.readSettings(io);
    try std.testing.expect(!linux.repeater.enabled);
    // Turned on in Settings while the app was out of the front.
    try directory.dir.writeFile(io, .{ .sub_path = "settings.conf", .data = "key-repeat on\n" });
    _ = try linux.control.?.fill(io, .none);
    try std.testing.expectEqual(Event{ .focus = false }, linux.controlEvent(io).?);
    try std.testing.expect(!linux.repeater.enabled);
    try std.testing.expectEqual(Event{ .focus = true }, linux.controlEvent(io).?);
    try std.testing.expect(linux.repeater.enabled);
}

/// A key of the device as an app that the system opened gets it, at a time in milliseconds.
fn heldBack(linux: *Linux, code: u16, value: i32, ms: i64) ?KeyEvent {
    const event = linux.keyEvent(code, value, ms) orelse return null;
    return linux.holdBack(code, event, ms);
}

test "an app that the system opened gets a tapped Esc or Tab as a tap, and nothing of a held one" {
    var linux = deviceKeyboard();
    linux.hold_back = .{};
    for ([_]struct { u16, events.NamedKey }{ .{ 1, .esc }, .{ 15, .tab } }) |key| {
        try std.testing.expect(heldBack(&linux, key[0], 1, 0) == null);
        const press = heldBack(&linux, key[0], 0, events.tap_ms - 1).?;
        try std.testing.expect(press.is(key[1]) and press.phase() == .press);
        const release = linux.hold_back.?.takeRelease().?;
        try std.testing.expect(release.is(key[1]) and release.phase() == .release);
        try std.testing.expect(linux.hold_back.?.takeRelease() == null);
        // Held: no press, no repeat, not even the keyboard's own, and no release.
        try std.testing.expect(heldBack(&linux, key[0], 1, 1000) == null);
        try std.testing.expect(linux.repeater.dueIn(1000) == null);
        try std.testing.expect(heldBack(&linux, key[0], 2, 1300) == null);
        try std.testing.expect(heldBack(&linux, key[0], 0, 1000 + events.tap_ms) == null);
        try std.testing.expect(linux.hold_back.?.takeRelease() == null);
    }
    // Other keys go on while Esc is down, and a Shift tapped meanwhile leaves it a tap.
    _ = heldBack(&linux, 1, 1, 2000);
    try std.testing.expectEqual('a', heldBack(&linux, 30, 1, 2100).?.key.character);
    _ = heldBack(&linux, 42, 1, 2200);
    try std.testing.expect(heldBack(&linux, 1, 0, 2300).?.is(.esc));
}

test "Fn+Tab never reaches an app that the system opened, and other modified keys go at once" {
    var linux = deviceKeyboard();
    linux.hold_back = .{};
    // A tapped Fn is latched: Fn down, Tab down and up, then Fn up.
    _ = heldBack(&linux, 389, 1, 0);
    try std.testing.expect(heldBack(&linux, 15, 1, 0) == null);
    try std.testing.expect(heldBack(&linux, 15, 0, 100) == null);
    _ = heldBack(&linux, 389, 0, 100);
    // Fn let go before Tab.
    _ = heldBack(&linux, 389, 1, 200);
    try std.testing.expect(heldBack(&linux, 15, 1, 200) == null);
    _ = heldBack(&linux, 389, 0, 300);
    try std.testing.expect(heldBack(&linux, 15, 0, 400) == null);
    // Ctrl+Tab, Fn+Esc and Shift+Tab come down and up as they happen, also when held long.
    for ([_][2]u16{ .{ 29, 15 }, .{ 389, 1 }, .{ 42, 15 } }) |keys| {
        _ = heldBack(&linux, keys[0], 1, 1000);
        const press = heldBack(&linux, keys[1], 1, 1000).?;
        try std.testing.expect(press.down and (press.ctrl or press.function or press.shift));
        try std.testing.expect(!heldBack(&linux, keys[1], 0, 1000 + events.tap_ms).?.down);
        _ = heldBack(&linux, keys[0], 0, 1000 + events.tap_ms);
    }
    try std.testing.expect(linux.hold_back.?.takeRelease() == null);
}

test "a held Esc is forgotten when the app leaves the front, and the system's lines say so" {
    if (!has_control) return error.SkipZigTest;
    const io = std.testing.io;
    var directory = std.testing.tmpDir(.{});
    defer directory.cleanup();
    try directory.dir.writeFile(io, .{ .sub_path = "control", .data = "focus off\nfocus on\n" });
    try directory.dir.writeFile(io, .{ .sub_path = "keys", .data = "" });
    const control = try directory.dir.openFile(io, "control", .{});
    defer control.close(io);
    const keys = try directory.dir.openFile(io, "keys", .{});
    defer keys.close(io);
    var linux = deviceKeyboard();
    linux.input = .{ .file = keys };
    linux.control = .{ .file = control };
    linux.hold_back = .{};

    try std.testing.expect(heldBack(&linux, 1, 1, 0) == null);
    _ = try linux.control.?.fill(io, .none);
    try std.testing.expectEqual(Event{ .focus = false }, linux.controlEvent(io).?);
    try std.testing.expectEqual(Event{ .focus = true }, linux.controlEvent(io).?);
    // Up in time, but the press went to the system: the release alone goes on, and the runtime
    // drops it, as it never passed the press (see held_keys.zig).
    const release = heldBack(&linux, 1, 0, 100).?;
    try std.testing.expect(!release.down);
    try std.testing.expect(linux.hold_back.?.takeRelease() == null);
}

test "Fn let go behind the app switcher isn't held when the app comes back" {
    if (!has_control) return error.SkipZigTest;
    const io = std.testing.io;
    var directory = std.testing.tmpDir(.{});
    defer directory.cleanup();
    const press = keyRecord(1_700_000_000_000, keyboard.function_code, 1);
    try directory.dir.writeFile(io, .{ .sub_path = "keys", .data = &press });
    try directory.dir.writeFile(io, .{ .sub_path = "control", .data = "focus off\nfocus on\n" });
    const keys = try directory.dir.openFile(io, "keys", .{});
    defer keys.close(io);
    const control = try directory.dir.openFile(io, "control", .{});
    defer control.close(io);
    var linux = deviceKeyboard();
    linux.input = .{ .file = keys };
    for (0..32) |_| if (try linux.next(io, 0)) |event| if (event == .modifiers) break;
    try std.testing.expect(linux.decoder.modifiers().function);

    // Fn comes up and a letter is typed while another app has the front. Then this one is back.
    const missed = keyRecord(1_700_000_000_100, keyboard.function_code, 0) ++ keyRecord(1_700_000_000_200, 30, 1);
    try directory.dir.writeFile(io, .{ .sub_path = "keys", .data = &(press ++ missed) });
    linux.control = .{ .file = control };
    _ = try linux.control.?.fill(io, .none);
    try std.testing.expectEqual(Event{ .focus = false }, linux.controlEvent(io).?);
    try std.testing.expectEqual(Event{ .focus = true }, linux.controlEvent(io).?);
    // The app hears that no modifier is down, and the next letter is a plain one.
    try std.testing.expectEqual(Event{ .modifiers = .{} }, linux.modifiersEvent().?);
    try std.testing.expect(linux.modifiersEvent() == null);
    const letter = linux.keyEvent(31, 1, 300).?;
    try std.testing.expect(letter.key.character == 's' and !letter.function);
}

test "a tap and a hold are told apart by the times Linux gave the keys" {
    const io = std.testing.io;
    var directory = std.testing.tmpDir(.{});
    defer directory.cleanup();
    // A tap of Esc, read all at once as after a slow frame, then a hold of Tab.
    const start_ms = 1_700_000_000_000;
    const data = keyRecord(start_ms, 1, 1) ++ keyRecord(start_ms + 150, 1, 0) ++
        keyRecord(start_ms + 1000, 15, 1) ++ keyRecord(start_ms + 1000 + events.tap_ms, 15, 0);
    try directory.dir.writeFile(io, .{ .sub_path = "keys", .data = &data });
    const keys = try directory.dir.openFile(io, "keys", .{});
    defer keys.close(io);
    var linux = deviceKeyboard();
    linux.input = .{ .file = keys };
    linux.hold_back = .{};
    var heard: [4]KeyEvent = undefined;
    var count: usize = 0;
    _ = try linux.input.fill(io, .none);
    // The state of the device comes first, a change at a time: skip it. The end of the file
    // ends the keys.
    for (0..32) |_| {
        const event = linux.next(io, 0) catch break orelse continue;
        if (event == .key) {
            heard[count] = event.key;
            count += 1;
        }
    }
    try std.testing.expectEqual(2, count);
    try std.testing.expect(heard[0].is(.esc) and heard[0].phase() == .press);
    try std.testing.expect(heard[1].is(.esc) and heard[1].phase() == .release);
}
