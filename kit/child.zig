//! Runs other programs in front of this app, such as the apps that Qubix OS opens from Home.
//!
//! The program in front gets the display and the keyboard. In our emulator the events still
//! come here first and are passed on, so this app keeps the device state, and the program gets
//! that state when it starts. On Linux both read the keyboard.
//!
//! An app that keeps programs open, as Qubix OS does, has a `left` function. Then holding Esc
//! goes home, holding Tab locks and Fn+Tab opens the app switcher, and each of them takes the
//! program out of the front instead of ending it. It gets "focus off" and is paused: SIGSTOP to
//! its process group, so that the programs it runs stop too. A program that works in the
//! background, such as GPS while it records, keeps running instead: it doesn't draw, gets no
//! keys, and in the emulator still gets the ticks and the device state. A copy of its last frame
//! is kept for the switcher. Opening the same program with the same argument brings it back:
//! SIGCONT continues a paused one, and "focus on" makes it draw again with the device state it
//! missed. In the emulator a held Esc or Tab never reaches the program: it gets a tap only when
//! the key comes up in time. On Linux the program's kit holds them back itself (see linux.zig).
//! Between a tap and the full hold the program is told with "hold esc 900" lines, and its kit
//! shows a notice. `end` closes an open program from the switcher.
//!
//! The orange keys for the volume and the brightness are the system's too, also while a program is
//! in front (see device_controls.zig): it gets a "level volume 60" line for its notice instead of
//! the key. One program may keep the volume keys for itself (`Program.takes_volume`): it gets
//! QUBIX_VOLUME_KEYS=app, by which its kit knows on Linux, where it reads the keyboard itself.
//!
//! On Linux the program reads the keyboard itself, so this app grabs the keyboard
//! (EVIOCGRAB) while no program is in front. Otherwise the keys of the lock screen or the
//! switcher would wait in a program's queue and act when it continues. A program in the
//! background reads the keys of the one in front, and drops them until it is in front again.
//! Its input is a pipe that carries only the focus and holds (see linux.zig). The
//! program draws again at its next event, so its last frame is put back first. Windows has no
//! signals: there programs run one at a time, and holding Esc ends the one in front.
//!
//! Other apps run one program at a time. Holding Esc ends it, as the sticker on the device says.
//!
//! A program opened for an example of the tour gets QUBIX_EXAMPLE, and its standard output
//! comes through a pipe to this app: "example done" says that it showed the example's result
//! (see example.zig), and every other line goes on to this app's standard output, where the
//! emulator reads the answers to "sync". Opening it for the same example brings it back; for
//! another example, or one opened before without it, it starts over. Opened without an
//! example, as from the switcher, any copy of it comes back.

const builtin = @import("builtin");
const std = @import("std");
const canvases = @import("canvas.zig");
const device_controls = @import("device_controls.zig");
const DeviceControls = device_controls.DeviceControls;
const Environment = @import("app.zig").Environment;
const events = @import("event.zig");
const Event = events.Event;
const KeyEvent = @import("event.zig").KeyEvent;
const NamedKey = @import("event.zig").NamedKey;
const Program = @import("app.zig").Program;
const example = @import("example.zig");
const Host = @import("host.zig").Host;

/// How many programs stay open. Opening one more ends the one used longest ago.
pub const max_open = 8;
/// A frame at render scale 1 in RGB565: the size of a preview.
pub const preview_size = canvases.width * canvases.height * 2;
/// How long a program may take to quit after it was asked to.
const quit_ms = 1000;
/// How often this app looks whether the program has quit.
const poll_ms = 50;
/// How long a program that keeps running may take to finish a frame it was drawing when it
/// left the front, so that this app's frame lands after it.
const settle_ms = 20;
/// The longest path or argument that is kept for an open program.
const max_text = 512;
/// The longest name of an example that is kept.
const max_example = 64;
/// Linux's request to read a keyboard alone: _IOW('E', 0x90, int).
const grab_request = 0x40044590;

/// Programs can be paused where there are signals.
pub const can_pause = builtin.os.tag != .windows;

/// Why the program in front left it.
pub const Leave = enum {
    /// It has quit, by itself or because it was ended.
    quit,
    /// Esc was held. The program is paused.
    home,
    /// Tab was held. The program is paused.
    lock,
    /// Fn+Tab was pressed. The program is paused.
    switcher,
};

/// An open program, as the app that keeps it sees it.
pub const OpenProgram = struct {
    id: u32,
    path: []const u8,
    argument: ?[]const u8,
    /// Its last frame at render scale 1, in RGB565. Null when it couldn't be read.
    preview: ?*const [preview_size]u8,
    /// Its resident memory in KiB, where Linux reports it.
    memory_kib: ?u32,
    /// It keeps running out of the front, rather than being paused.
    background: bool = false,
};

/// Where the lines of a program's output go that are not for this app: its standard output.
/// Tests give a file, since the test runner's standard output carries its own protocol.
pub var forward_to: ?std.Io.File = null;

fn forward(io: std.Io, text: []const u8) void {
    (forward_to orelse std.Io.File.stdout()).writeStreamingAll(io, text) catch {};
}

/// Reads a program's standard output to its end: "example done" sets `example_done`, and every
/// other line goes on.
fn readOutput(io: std.Io, output: std.Io.File, example_done: *std.atomic.Value(bool)) void {
    var buffer: [256]u8 = undefined;
    var length: usize = 0;
    while (true) {
        length += output.readStreaming(io, &.{buffer[length..]}) catch break;
        while (std.mem.indexOfScalar(u8, buffer[0..length], '\n')) |last| {
            const line = buffer[0 .. last + 1];
            if (std.mem.eql(u8, std.mem.trimEnd(u8, line, "\r\n"), example.line)) example_done.store(true, .release) else forward(io, line);
            std.mem.copyForwards(u8, &buffer, buffer[last + 1 .. length]);
            length -= last + 1;
        }
        // A line longer than the buffer is no report: it goes on in parts.
        if (length == buffer.len) {
            forward(io, &buffer);
            length = 0;
        }
    }
    forward(io, buffer[0..length]);
}

const Watch = struct {
    child: std.process.Child,
    done: std.atomic.Value(bool) = .init(false),
    /// The program said "example done" on its standard output.
    example_done: std.atomic.Value(bool) = .init(false),

    fn wait(self: *Watch, io: std.Io) void {
        // Its output ends with it: a kit app never passes its own on (see command.zig).
        if (self.child.stdout) |output| readOutput(io, output, &self.example_done);
        _ = self.child.wait(io) catch {};
        self.done.store(true, .release);
    }
};

const Slot = struct {
    id: u32,
    watch: Watch,
    waiting: ?std.Io.Future(void) = null,
    pipe: ?std.Io.File,
    /// Whether it gets every event through its pipe, as in the emulator. On Linux it reads the
    /// keyboard itself, and its pipe only says when it leaves and comes back to the front.
    gets_events: bool,
    /// Whether it runs in a process group of its own, which is paused as a whole.
    own_group: bool,
    /// Whether it keeps running out of the front.
    background: bool = false,
    /// Whether the volume keys go to it.
    takes_volume: bool = false,
    /// Out of the front and stopped.
    paused: bool = false,
    /// Out of the front and running: a program that works in the background.
    hidden: bool = false,
    /// When it was last in front, to find the one used longest ago.
    used: u64 = 0,
    path: [max_text]u8 = undefined,
    path_length: usize = 0,
    argument: [max_text]u8 = undefined,
    argument_length: ?usize = null,
    example: [max_example]u8 = undefined,
    example_length: usize = 0,
    has_preview: bool = false,
    memory_kib: ?u32 = null,

    fn pathText(self: *const Slot) []const u8 {
        return self.path[0..self.path_length];
    }

    fn argumentText(self: *const Slot) ?[]const u8 {
        return if (self.argument_length) |length| self.argument[0..length] else null;
    }

    /// Whether opening the program brings this one back: the same program and argument, and
    /// the same example when it is opened for one.
    fn isProgram(self: *const Slot, program: Program) bool {
        const argument = self.argumentText();
        if (!std.mem.eql(u8, self.pathText(), program.path)) return false;
        if (program.example) |name| if (!std.mem.eql(u8, self.example[0..self.example_length], name)) return false;
        if (argument == null or program.argument == null) return argument == null and program.argument == null;
        return std.mem.eql(u8, argument.?, program.argument.?);
    }
};

// The open programs, their previews, and room to read a whole frame: too large for the stack.
var slots: [max_open]?Slot = @splat(null);
var previews: [max_open][preview_size]u8 = undefined;
var frame: [canvases.max_frame_size]u8 = undefined;
var listed: [max_open]OpenProgram = undefined;
var next_id: u32 = 1;
var uses: u64 = 0;

/// Writes to the program. One that has quit reads no more, and that is no error here.
fn pass(io: std.Io, pipe: ?std.Io.File, text: []const u8) void {
    const file = pipe orelse return;
    file.writeStreamingAll(io, text) catch {};
}

fn passEvent(io: std.Io, pipe: ?std.Io.File, event: Event) void {
    var buffer: [32]u8 = undefined;
    pass(io, pipe, event.print(&buffer));
}

/// Sends a signal to the program, or to its whole group. Windows has no signals: there a
/// program ends when its input closes, as every kit app does.
const signal = if (!can_pause) struct {
    fn send(_: ?std.process.Child.Id, _: bool, _: enum { stop, @"continue", terminate, kill }) void {}
}.send else struct {
    fn send(pid: ?std.process.Child.Id, group: bool, which: enum { stop, @"continue", terminate, kill }) void {
        const id = pid orelse return;
        const sig: std.posix.SIG = switch (which) {
            .stop => .STOP,
            .@"continue" => .CONT,
            .terminate => .TERM,
            .kill => .KILL,
        };
        std.posix.kill(if (group) -id else id, sig) catch {};
    }
}.send;

/// Asks Linux to give the keys to this app alone, or to everyone again.
fn grabKeyboard(host: *Host, grab: bool) void {
    if (builtin.os.tag != .linux) return;
    switch (host.*) {
        .linux => |*linux| _ = std.os.linux.ioctl(linux.input.file.handle, grab_request, @intFromBool(grab)),
        .emulator => {},
    }
}

/// Copies what the screen shows now, at render scale 1. Returns false when it can't be read.
fn readScreen(io: std.Io, host: *Host, preview: *[preview_size]u8) bool {
    const row_size = canvases.width * 2;
    switch (host.*) {
        .emulator => |*emulator| {
            const length = emulator.framebuffer.readPositionalAll(io, &frame, 0) catch return false;
            const scale = for (1..canvases.max_scale + 1) |scale| {
                if (length == preview_size * scale * scale) break scale;
            } else return false;
            for (0..canvases.height) |y| for (0..canvases.width) |x| {
                const from = ((y * scale) * canvases.width * scale + x * scale) * 2;
                const to = (y * canvases.width + x) * 2;
                preview[to..][0..2].* = frame[from..][0..2].*;
            };
        },
        .linux => |*linux| for (0..canvases.height) |y| {
            const read = linux.framebuffer.file.readPositionalAll(io, preview[y * row_size ..][0..row_size], y * linux.framebuffer.stride) catch return false;
            if (read != row_size) return false;
        },
    }
    return true;
}

/// Puts a frame back on Linux's display, where the program would only draw at its next event.
fn restoreScreen(io: std.Io, host: *Host, preview: *const [preview_size]u8) void {
    const row_size = canvases.width * 2;
    switch (host.*) {
        .linux => |*linux| for (0..canvases.height) |y| {
            linux.framebuffer.file.writePositionalAll(io, preview[y * row_size ..][0..row_size], y * linux.framebuffer.stride) catch return;
        },
        .emulator => {},
    }
}

/// The VmRSS line of /proc/<pid>/status, in KiB.
fn parseMemory(status: []const u8) ?u32 {
    var lines = std.mem.tokenizeScalar(u8, status, '\n');
    while (lines.next()) |line| {
        const rest = std.mem.cutPrefix(u8, line, "VmRSS:") orelse continue;
        var words = std.mem.tokenizeAny(u8, rest, " \t");
        return std.fmt.parseInt(u32, words.next() orelse return null, 10) catch null;
    }
    return null;
}

/// The memory a program uses, from Linux. Other systems have no /proc, and give none.
fn readMemory(io: std.Io, pid: ?std.process.Child.Id) ?u32 {
    if (builtin.os.tag != .linux) return null;
    var path: [32]u8 = undefined;
    const status_path = std.fmt.bufPrint(&path, "/proc/{d}/status", .{pid orelse return null}) catch return null;
    var buffer: [4096]u8 = undefined;
    return parseMemory(std.Io.Dir.cwd().readFile(io, status_path, &buffer) catch return null);
}

fn indexOf(slot: *const Slot) usize {
    for (&slots, 0..) |*entry, index| if (entry.*) |*each| if (each == slot) return index;
    unreachable;
}

/// Waits for the end of the program and frees its place.
fn finish(io: std.Io, slot: *Slot) void {
    if (slot.waiting) |*waiting| waiting.await(io);
    if (slot.pipe) |file| file.close(io);
    slots[indexOf(slot)] = null;
}

/// Gives the program the device state it missed, where it gets events through its pipe.
fn passState(io: std.Io, slot: *const Slot, environment: *const Environment) void {
    if (!slot.gets_events) return;
    var state: [256]u8 = undefined;
    pass(io, slot.pipe, environment.stateLines(&state));
}

/// An event as the line that passes it on to programs in the background: the time and the
/// device state. Keys, "sync" and the focus are for the program in front alone.
fn sharedLine(event: Event, buffer: *[32]u8) []const u8 {
    return switch (event) {
        .key, .sync, .focus, .hold, .level => "",
        .tick => |ms| std.fmt.bufPrint(buffer, "tick {d}\n", .{ms}) catch "",
        else => event.print(buffer),
    };
}

/// Passes the time and the device state on to the programs that run in the background, as
/// the emulator sends them. On Linux they read both themselves.
pub fn share(io: std.Io, host: *const Host, event: Event) void {
    if (host.* != .emulator) return;
    var buffer: [32]u8 = undefined;
    const line = sharedLine(event, &buffer);
    if (line.len == 0) return;
    for (&slots) |*entry| if (entry.*) |*slot| if (slot.hidden) pass(io, slot.pipe, line);
}

/// Ends a program, paused or not: it gets the end of its input, and is killed if it doesn't
/// quit in time.
fn end(io: std.Io, slot: *Slot) void {
    const pid = slot.watch.child.id;
    if (slot.pipe) |file| file.close(io) else signal(pid, false, .terminate);
    slot.pipe = null;
    if (slot.paused) signal(pid, slot.own_group, .@"continue");
    var waited: i64 = 0;
    while (!slot.watch.done.load(.acquire)) : (waited += poll_ms) {
        if (waited >= quit_ms) {
            signal(pid, false, .kill);
            break;
        }
        io.sleep(.fromMilliseconds(poll_ms), .awake) catch break;
    }
    finish(io, slot);
}

/// Takes the program out of the front and keeps a copy of its last frame. It is paused, or keeps
/// running when it works in the background. After a hold the copy is the one from before the
/// notice, which would show in the switcher otherwise.
fn pause(io: std.Io, host: *Host, slot: *Slot, has_copy: bool) void {
    grabKeyboard(host, true);
    pass(io, slot.pipe, "focus off\n");
    if (slot.background) {
        slot.hidden = true;
        io.sleep(.fromMilliseconds(settle_ms), .awake) catch {};
    } else {
        signal(slot.watch.child.id, slot.own_group, .stop);
        slot.paused = true;
    }
    if (!has_copy) slot.has_preview = readScreen(io, host, &previews[indexOf(slot)]);
    slot.memory_kib = readMemory(io, slot.watch.child.id);
}

/// Brings a program back to the front, which draws again with the state it missed.
fn proceed(io: std.Io, host: *Host, environment: *const Environment, slot: *Slot) void {
    uses += 1;
    slot.used = uses;
    if (!slot.paused and !slot.hidden) return;
    grabKeyboard(host, false);
    if (slot.has_preview) restoreScreen(io, host, &previews[indexOf(slot)]);
    if (slot.paused) signal(slot.watch.child.id, slot.own_group, .@"continue");
    slot.paused = false;
    slot.hidden = false;
    passState(io, slot, environment);
    pass(io, slot.pipe, "focus on\n");
}

/// Makes room for one more program by ending the one used longest ago.
fn freeSlot(io: std.Io) usize {
    for (slots, 0..) |entry, index| if (entry == null) return index;
    var oldest: usize = 0;
    for (slots, 0..) |entry, index| if (entry.?.used < slots[oldest].?.used) {
        oldest = index;
    };
    end(io, &slots[oldest].?);
    return oldest;
}

fn copyText(buffer: *[max_text]u8, text: []const u8) !usize {
    if (text.len > max_text) return error.NameTooLong;
    @memcpy(buffer[0..text.len], text);
    return text.len;
}

/// The environment that the programs of this app get, or null where they inherit its own.
fn environmentMap(host: *Host) ?*std.process.Environ.Map {
    return switch (host.*) {
        .linux => |*linux| if (linux.child_environment) |*map| map else null,
        .emulator => |*emulator| emulator.environment,
    };
}

/// Takes out what is meant for one program alone.
fn clearOwn(map: *std.process.Environ.Map) void {
    for ([_][]const u8{ "QUBIX_EXAMPLE", "QUBIX_VOLUME_KEYS" }) |name| _ = map.swapRemove(name);
}

/// The environment of a program: QUBIX_EXAMPLE only for one opened for an example, and
/// QUBIX_VOLUME_KEYS only for one that takes these keys, so that the programs it opens in turn
/// don't get them. `start` takes them out again.
fn environmentOf(host: *Host, program: Program) ?*const std.process.Environ.Map {
    const map = environmentMap(host) orelse return null;
    clearOwn(map);
    if (program.example) |name| map.put("QUBIX_EXAMPLE", name) catch {};
    if (program.takes_volume) map.put("QUBIX_VOLUME_KEYS", "app") catch {};
    return map;
}

fn start(io: std.Io, host: *Host, environment: *const Environment, program: Program, keeps_open: bool) !*Slot {
    const index = freeSlot(io);
    const own_group = can_pause and keeps_open;
    // On Linux the program reads the keyboard itself, and its input says only where it is.
    const gets_events = host.* == .emulator;
    const child_environment = environmentOf(host, program);
    // Its report comes through its output, which only a program opened for an example needs,
    // and only one that gets QUBIX_EXAMPLE can make.
    const reports = program.example != null and child_environment != null;
    const with_argument = [_][]const u8{ program.path, program.argument orelse "" };
    slots[index] = .{
        .id = next_id,
        .watch = .{ .child = undefined },
        .pipe = null,
        .gets_events = gets_events,
        .own_group = own_group,
        .background = program.background and own_group,
        .takes_volume = program.takes_volume,
    };
    const slot = &slots[index].?;
    errdefer slots[index] = null;
    slot.path_length = try copyText(&slot.path, program.path);
    if (program.argument) |argument| slot.argument_length = try copyText(&slot.argument, argument);
    // Also when it can't report: opening it for the same example must find it.
    if (program.example) |name| {
        if (name.len > max_example) return error.NameTooLong;
        @memcpy(slot.example[0..name.len], name);
        slot.example_length = name.len;
    }
    slot.watch.child = try std.process.spawn(io, .{
        .argv = if (program.argument != null) &with_argument else with_argument[0..1],
        .stdin = if (gets_events or child_environment != null) .pipe else .inherit,
        .stdout = if (reports) .pipe else .inherit,
        .pgid = if (own_group) 0 else null,
        .environ_map = child_environment,
    });
    if (environmentMap(host)) |map| clearOwn(map);
    next_id += 1;
    // This app closes the pipe, so that the program can be asked to quit while it is waited for.
    slot.pipe = slot.watch.child.stdin;
    slot.watch.child.stdin = null;
    passState(io, slot, environment);
    slot.waiting = io.concurrent(Watch.wait, .{ &slot.watch, io }) catch null;
    return slot;
}

/// Plain Esc or Tab: held, they mean home and lock. With any modifier, Shift and Sym too, they
/// are other keys, such as Shift+Tab in a form, and reach the program at once.
pub fn holdKey(event: KeyEvent) ?NamedKey {
    if (event.ctrl or event.alt or event.function or event.shift or event.sym) return null;
    return if (event.is(.esc)) .esc else if (event.is(.tab)) .tab else null;
}

/// Fn+Tab, which opens the app switcher.
pub fn isSwitchKey(event: KeyEvent) bool {
    return event.function and !event.ctrl and !event.alt and event.is(.tab);
}

/// Whether the event is a plain Esc going down (true), any Esc coming up (false), or something
/// else (null). Fn+Esc is a key of its own, and holding it ends nothing.
fn escChange(event: Event) ?bool {
    if (event != .key or !event.key.is(.esc)) return null;
    if (event.key.down and holdKey(event.key) == null) return null;
    return event.key.down;
}

/// Esc or Tab while it is down, kept from the program until it is a tap.
const Hold = struct {
    key: NamedKey,
    at: i64,

    /// Follows a key event at a time in milliseconds. Returns the key that
    /// came up; it is a tap when that was in time. The release ends the hold also when a
    /// modifier, such as a tapped Shift, went down since.
    fn follow(hold: *?Hold, event: KeyEvent, now: i64) ?NamedKey {
        if (!event.down) {
            const key = (hold.* orelse return null).key;
            if (!event.is(key)) return null;
            hold.* = null;
            return key;
        }
        const key = holdKey(event) orelse return null;
        if (hold.* == null or hold.*.?.key != key) hold.* = .{ .key = key, .at = now };
        return null;
    }
};

/// What happened to a program in front: why it left, which one it was, and whether it reported
/// its example done.
pub const Outcome = struct { leave: Leave, id: u32, example_done: bool = false };

fn outcomeOf(slot: *const Slot, leave: Leave) Outcome {
    return .{ .leave = leave, .id = slot.id, .example_done = slot.watch.example_done.load(.acquire) };
}

/// The program has quit: its place is freed, after what it said is kept.
fn quit(io: std.Io, slot: *Slot) Outcome {
    const outcome = outcomeOf(slot, .quit);
    finish(io, slot);
    return outcome;
}

/// Whether an event is a key for the volume or the brightness that the system takes.
fn isSystemsLevelKey(slot: *const Slot, event: Event) bool {
    if (event != .key or !device_controls.isLevelKey(event.key)) return false;
    return !(slot.takes_volume and device_controls.isVolumeKey(event.key));
}

/// Gives the program the screen and the keys until it quits, or, when this app keeps programs
/// open, until a key pauses it. An app with `controls` sets the volume and the brightness
/// meanwhile. Returns error.EndOfStream when the host of this app has gone.
fn front(io: std.Io, host: *Host, environment: *Environment, slot: *Slot, keeps_open: bool, controls: ?*DeviceControls) !Outcome {
    const pid = slot.watch.child.id;
    // The keys are the program's again, also when another one was paused last.
    grabKeyboard(host, false);
    // Without a task that waits, nothing would notice the end: run it on its own.
    if (slot.waiting == null) {
        slot.watch.wait(io);
        return quit(io, slot);
    }
    var held: ?Hold = null;
    // When the program was last told of the hold, for its notice.
    var told_at: ?i64 = null;
    var esc_down_at: ?i64 = null;
    var quit_by: ?i64 = null;
    while (!slot.watch.done.load(.acquire)) {
        const now = std.Io.Clock.awake.now(io).toMilliseconds();
        if (controls) |owned| owned.poll();
        if (quit_by) |deadline| if (now >= deadline) {
            signal(pid, false, .kill);
            quit_by = std.math.maxInt(i64);
        };
        if (held) |key| if (now - key.at >= events.hold_ms) {
            pause(io, host, slot, told_at != null);
            return outcomeOf(slot, if (key.key == .esc) .home else .lock);
        } else if (now - key.at >= events.tap_ms and now - (told_at orelse 0) >= poll_ms) {
            if (told_at == null) slot.has_preview = readScreen(io, host, &previews[indexOf(slot)]);
            told_at = now;
            passEvent(io, slot.pipe, .{ .hold = .{ .key = if (key.key == .esc) .esc else .tab, .ms = @intCast(now - key.at) } });
        };
        if (esc_down_at) |at| if (quit_by == null and now - at >= events.hold_ms) {
            // A kit app quits at the end of its input.
            if (slot.pipe) |file| file.close(io) else signal(pid, false, .terminate);
            slot.pipe = null;
            quit_by = now + quit_ms;
        };
        const event: Event = switch (host.*) {
            .emulator => |*emulator| event: {
                const line = emulator.nextLine(io, poll_ms) catch |err| {
                    if (slot.pipe) |file| file.close(io);
                    slot.pipe = null;
                    return err;
                } orelse continue;
                const event = Event.parse(line) catch {
                    pass(io, slot.pipe, line);
                    pass(io, slot.pipe, "\n");
                    continue;
                };
                const kept = keeps_open and event == .key and (isSwitchKey(event.key) or holdKey(event.key) != null);
                if (!kept and !isSystemsLevelKey(slot, event)) {
                    pass(io, slot.pipe, line);
                    pass(io, slot.pipe, "\n");
                }
                break :event event;
            },
            .linux => |*linux| try linux.next(io, poll_ms) orelse continue,
        };
        environment.apply(event);
        share(io, host, event);
        // On Linux a program opened by an app has no other way to hear of a hold or a level.
        if ((event == .hold or event == .level) and !slot.gets_events) passEvent(io, slot.pipe, event);
        if (isSystemsLevelKey(slot, event)) {
            if (controls) |owned| if (owned.handleKey(event.key)) |level| passEvent(io, slot.pipe, .{ .level = level });
            continue;
        }
        if (!keeps_open) {
            if (escChange(event)) |down| esc_down_at = if (!down) null else esc_down_at orelse now;
            continue;
        }
        if (event != .key) continue;
        if (isSwitchKey(event.key)) {
            if (!event.key.down) continue;
            pause(io, host, slot, false);
            return outcomeOf(slot, .switcher);
        }
        // Up in time: the program gets the tap it was kept from. On Linux it read the key
        // itself, and its kit held it back (see linux.zig).
        const down_at = if (held) |key| key.at else now;
        const tapped = Hold.follow(&held, event.key, now);
        // The key came up, or another one went down: the notice goes, and nothing happens.
        if (told_at != null and (held == null or held.?.at != down_at)) {
            passEvent(io, slot.pipe, .{ .hold = null });
            told_at = null;
        }
        if (tapped == null or now - down_at >= events.tap_ms) continue;
        if (slot.gets_events) pass(io, slot.pipe, if (tapped.? == .esc) "key down esc\nkey up esc\n" else "key down tab\nkey up tab\n");
    }
    return quit(io, slot);
}

/// Brings a paused program back to the front.
fn bringBack(io: std.Io, host: *Host, environment: *Environment, slot: *Slot, controls: ?*DeviceControls) !Outcome {
    proceed(io, host, environment, slot);
    return front(io, host, environment, slot, true, controls);
}

/// Runs a program in front of this app. When this app keeps programs open, the same program
/// with the same argument continues instead, and one with another argument starts over, as
/// does one opened for another example (see Slot.isProgram). `controls` belong to an app that
/// takes the keys for the volume and the brightness.
pub fn open(io: std.Io, host: *Host, environment: *Environment, program: Program, keeps_open: bool, controls: ?*DeviceControls) !Outcome {
    for (&slots) |*entry| if (entry.*) |*slot| {
        if (!std.mem.eql(u8, slot.pathText(), program.path)) continue;
        if (slot.isProgram(program)) return bringBack(io, host, environment, slot, controls);
        end(io, slot);
    };
    const slot = try start(io, host, environment, program, keeps_open and can_pause);
    uses += 1;
    slot.used = uses;
    return front(io, host, environment, slot, keeps_open and can_pause, controls);
}

/// The open programs, in the order they were opened. Valid until the next open or end.
pub fn list() []const OpenProgram {
    var count: usize = 0;
    var last: u32 = 0;
    // Few enough to pick the next by id each time.
    while (true) {
        var found: ?usize = null;
        for (slots, 0..) |entry, index| if (entry) |slot| if (slot.id > last and (found == null or slot.id < slots[found.?].?.id)) {
            found = index;
        };
        const index = found orelse break;
        const slot = &slots[index].?;
        listed[count] = .{
            .id = slot.id,
            .path = slot.pathText(),
            .argument = slot.argumentText(),
            .preview = if (slot.has_preview) &previews[index] else null,
            .memory_kib = slot.memory_kib,
            .background = slot.hidden,
        };
        last = slot.id;
        count += 1;
    }
    return listed[0..count];
}

/// Ends every open program, as when this app quits.
pub fn endAll(io: std.Io) void {
    for (&slots) |*entry| if (entry.*) |*slot| end(io, slot);
}

/// Ends one open program, such as one closed in the app switcher. A kit app quits as at the end
/// of its input, so Editor keeps its unsaved work as a draft. Returns false when no open program
/// has that id.
pub fn endProgram(io: std.Io, id: u32) bool {
    for (&slots) |*entry| if (entry.*) |*slot| if (slot.id == id) {
        end(io, slot);
        return true;
    };
    return false;
}

/// Frees the places of programs that quit by themselves while they ran in the background, such
/// as Terminal when its shell ended.
pub fn reap(io: std.Io) void {
    for (&slots) |*entry| if (entry.*) |*slot| if (slot.hidden and slot.watch.done.load(.acquire)) finish(io, slot);
}

test "programs in the background get the time and the device state, never keys" {
    var buffer: [32]u8 = undefined;
    try std.testing.expectEqualStrings("tick 1000\n", sharedLine(.{ .tick = 1000 }, &buffer));
    try std.testing.expectEqualStrings("battery 40\n", sharedLine(.{ .battery = 40 }, &buffer));
    for ([_]Event{ .{ .key = .{ .key = .{ .named = .enter }, .down = true } }, .sync, .{ .focus = true }, .{ .level = .{ .kind = .volume, .percent = 60 } } }) |event| {
        try std.testing.expectEqualStrings("", sharedLine(event, &buffer));
    }
}

test "the memory comes from the VmRSS line" {
    try std.testing.expectEqual(18432, parseMemory("Name:\tqubix-editor\nVmPeak:\t  30000 kB\nVmRSS:\t   18432 kB\n").?);
    try std.testing.expectEqual(null, parseMemory("Name:\tqubix-editor\n"));
}

test "held keys and the switch key are told apart from modified ones" {
    try std.testing.expectEqual(NamedKey.tab, holdKey(.{ .key = .{ .named = .tab }, .down = true }).?);
    try std.testing.expectEqual(null, holdKey(.{ .key = .{ .named = .tab }, .down = true, .ctrl = true }));
    try std.testing.expectEqual(null, holdKey(.{ .key = .{ .named = .tab }, .down = true, .function = true }));
    try std.testing.expectEqual(null, holdKey(.{ .key = .{ .named = .tab }, .down = true, .shift = true }));
    try std.testing.expectEqual(null, holdKey(.{ .key = .{ .named = .esc }, .down = true, .sym = true }));
    try std.testing.expect(isSwitchKey(.{ .key = .{ .named = .tab }, .down = true, .function = true }));
    try std.testing.expect(!isSwitchKey(.{ .key = .{ .named = .space }, .down = true, .function = true }));
}

test "a tapped Esc or Tab is a tap also when a modifier went down before it came up" {
    var held: ?Hold = null;
    try std.testing.expectEqual(null, Hold.follow(&held, .{ .key = .{ .named = .tab }, .down = true }, 0));
    try std.testing.expectEqual(null, Hold.follow(&held, .{ .key = .{ .named = .tab }, .down = true, .repeat = true }, 300));
    try std.testing.expectEqual(0, held.?.at);
    // Shift was tapped while Tab was down, and the driver keeps it down until the next key.
    try std.testing.expectEqual(NamedKey.tab, Hold.follow(&held, .{ .key = .{ .named = .tab }, .down = false, .shift = true }, 400).?);
    try std.testing.expectEqual(null, held);
    // Shift+Tab is a key of its own.
    try std.testing.expectEqual(null, Hold.follow(&held, .{ .key = .{ .named = .tab }, .down = true, .shift = true }, 500));
    try std.testing.expectEqual(null, held);
    // A held Fn+Esc ends nothing; its release still ends a plain hold of Esc.
    try std.testing.expectEqual(null, escChange(.{ .key = .{ .key = .{ .named = .esc }, .down = true, .function = true } }));
    try std.testing.expectEqual(true, escChange(.{ .key = .{ .key = .{ .named = .esc }, .down = true } }).?);
    try std.testing.expectEqual(false, escChange(.{ .key = .{ .key = .{ .named = .esc }, .down = false, .function = true } }).?);
}

test "a program opened for an example comes back only when opened for the same one" {
    var slot: Slot = .{ .id = 1, .watch = .{ .child = undefined }, .pipe = null, .gets_events = true, .own_group = false };
    slot.path_length = try copyText(&slot.path, "/bin/qubix-camera");
    @memcpy(slot.example[0.."camera-zoom".len], "camera-zoom");
    slot.example_length = "camera-zoom".len;
    // Opened without an example, as from the switcher, it comes back as it is.
    try std.testing.expect(slot.isProgram(.{ .path = "/bin/qubix-camera" }));
    try std.testing.expect(slot.isProgram(.{ .path = "/bin/qubix-camera", .example = "camera-zoom" }));
    try std.testing.expect(!slot.isProgram(.{ .path = "/bin/qubix-camera", .example = "files-rename" }));
    slot.example_length = 0;
    try std.testing.expect(!slot.isProgram(.{ .path = "/bin/qubix-camera", .example = "camera-zoom" }));
}

test "a program opened for an example comes back for it also when it can't report" {
    if (!can_pause) return error.SkipZigTest;
    const io = std.testing.io;
    var directory = std.testing.tmpDir(.{});
    defer directory.cleanup();
    try directory.dir.writeFile(io, .{ .sub_path = "quiet.sh", .data = "exit 0\n" });
    var folder_buffer: [std.fs.max_path_bytes]u8 = undefined;
    const folder = folder_buffer[0..try directory.dir.realPathFile(io, ".", &folder_buffer)];
    var script_buffer: [std.fs.max_path_bytes]u8 = undefined;
    const script = try std.fmt.bufPrint(&script_buffer, "{s}/quiet.sh", .{folder});
    // No environment for its programs, as on Linux when it couldn't be made: they inherit this
    // app's, get no QUBIX_EXAMPLE and can't report.
    var host: Host = .{ .emulator = .{ .framebuffer = undefined, .input = undefined } };
    var environment: Environment = .init();
    const program: Program = .{ .path = "/bin/sh", .argument = script, .example = "camera-zoom" };
    const slot = try start(io, &host, &environment, program, true);
    defer end(io, slot);
    try std.testing.expect(slot.isProgram(program));
    try std.testing.expect(!slot.isProgram(.{ .path = "/bin/sh", .argument = script, .example = "files-rename" }));
}
