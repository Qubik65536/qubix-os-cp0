//! Runs other programs in front of this app, such as the apps that Qubix OS opens from Home.
//!
//! The program in front gets the display and the keyboard. In our emulator the events still
//! come here first and are passed on, so this app keeps the device state, and the program gets
//! that state when it starts. On Linux both read the keyboard.
//!
//! An app that keeps programs open, as Qubix OS does, has a `left` function. Then holding Esc
//! goes home, holding Tab locks and Fn+Tab opens the app switcher, and each of them pauses the
//! program in front instead of ending it: SIGSTOP to its process group, so that the programs it
//! runs stop too. A copy of its last frame is kept for the switcher. Opening the same program
//! with the same argument brings it back: SIGCONT continues it, and it draws again with the
//! device state it missed. In the emulator a held Esc or Tab never reaches the program: it
//! gets a tap only when the key comes up in time.
//!
//! On Linux the program reads the keyboard itself, so this app grabs the keyboard
//! (EVIOCGRAB) while the program is paused. Otherwise the keys of the lock screen or the
//! switcher would wait in the program's queue and act when it continues. The program draws
//! again at its next event, so its last frame is put back first. Windows has no signals:
//! there programs run one at a time, and holding Esc ends the one in front.
//!
//! Other apps run one program at a time. Holding Esc ends it, as the sticker on the device says.

const builtin = @import("builtin");
const std = @import("std");
const canvases = @import("canvas.zig");
const Environment = @import("app.zig").Environment;
const Event = @import("event.zig").Event;
const KeyEvent = @import("event.zig").KeyEvent;
const NamedKey = @import("event.zig").NamedKey;
const Program = @import("app.zig").Program;
const Host = @import("host.zig").Host;

/// How long Esc or Tab must be down to count as held.
pub const hold_ms = 600;
/// How many programs stay open. Opening one more ends the one used longest ago.
pub const max_open = 8;
/// A frame at render scale 1 in RGB565: the size of a preview.
pub const preview_size = canvases.width * canvases.height * 2;
/// How long a program may take to quit after it was asked to.
const quit_ms = 1000;
/// How often this app looks whether the program has quit.
const poll_ms = 50;
/// The longest path or argument that is kept for an open program.
const max_text = 512;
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
};

const Watch = struct {
    child: std.process.Child,
    done: std.atomic.Value(bool) = .init(false),

    fn wait(self: *Watch, io: std.Io) void {
        _ = self.child.wait(io) catch {};
        self.done.store(true, .release);
    }
};

const Slot = struct {
    id: u32,
    watch: Watch,
    waiting: ?std.Io.Future(void) = null,
    pipe: ?std.Io.File,
    /// Whether it runs in a process group of its own, which is paused as a whole.
    own_group: bool,
    paused: bool = false,
    /// When it was last in front, to find the one used longest ago.
    used: u64 = 0,
    path: [max_text]u8 = undefined,
    path_length: usize = 0,
    argument: [max_text]u8 = undefined,
    argument_length: ?usize = null,
    has_preview: bool = false,
    memory_kib: ?u32 = null,

    fn pathText(self: *const Slot) []const u8 {
        return self.path[0..self.path_length];
    }

    fn argumentText(self: *const Slot) ?[]const u8 {
        return if (self.argument_length) |length| self.argument[0..length] else null;
    }

    fn isProgram(self: *const Slot, program: Program) bool {
        const argument = self.argumentText();
        if (!std.mem.eql(u8, self.pathText(), program.path)) return false;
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

/// Pauses the program in front and keeps a copy of its last frame.
fn pause(io: std.Io, host: *Host, slot: *Slot) void {
    grabKeyboard(host, true);
    signal(slot.watch.child.id, slot.own_group, .stop);
    slot.paused = true;
    slot.has_preview = readScreen(io, host, &previews[indexOf(slot)]);
    slot.memory_kib = readMemory(io, slot.watch.child.id);
}

/// Continues a paused program, which draws again with the state it missed.
fn proceed(io: std.Io, host: *Host, environment: *const Environment, slot: *Slot) void {
    uses += 1;
    slot.used = uses;
    if (!slot.paused) return;
    grabKeyboard(host, false);
    if (slot.has_preview) restoreScreen(io, host, &previews[indexOf(slot)]);
    signal(slot.watch.child.id, slot.own_group, .@"continue");
    slot.paused = false;
    var state: [256]u8 = undefined;
    pass(io, slot.pipe, environment.stateLines(&state));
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

fn start(io: std.Io, host: *const Host, environment: *const Environment, program: Program, keeps_open: bool) !*Slot {
    const index = freeSlot(io);
    const own_group = can_pause and keeps_open;
    // On Linux the program reads the keyboard itself.
    const passes_events = host.* == .emulator;
    const with_argument = [_][]const u8{ program.path, program.argument orelse "" };
    slots[index] = .{
        .id = next_id,
        .watch = .{ .child = undefined },
        .pipe = null,
        .own_group = own_group,
    };
    const slot = &slots[index].?;
    errdefer slots[index] = null;
    slot.path_length = try copyText(&slot.path, program.path);
    if (program.argument) |argument| slot.argument_length = try copyText(&slot.argument, argument);
    slot.watch.child = try std.process.spawn(io, .{
        .argv = if (program.argument != null) &with_argument else with_argument[0..1],
        .stdin = if (passes_events) .pipe else .inherit,
        .pgid = if (own_group) 0 else null,
    });
    next_id += 1;
    // This app closes the pipe, so that the program can be asked to quit while it is waited for.
    slot.pipe = slot.watch.child.stdin;
    slot.watch.child.stdin = null;
    var state: [256]u8 = undefined;
    pass(io, slot.pipe, environment.stateLines(&state));
    slot.waiting = io.concurrent(Watch.wait, .{ &slot.watch, io }) catch null;
    return slot;
}

/// Plain Esc or Tab: held, they mean home and lock.
fn holdKey(event: KeyEvent) ?NamedKey {
    if (event.ctrl or event.alt or event.function) return null;
    return if (event.is(.esc)) .esc else if (event.is(.tab)) .tab else null;
}

fn isSwitchKey(event: KeyEvent) bool {
    return event.function and !event.ctrl and !event.alt and event.is(.tab);
}

/// Whether the event is Esc going down (true), coming up (false), or something else (null).
fn escChange(event: Event) ?bool {
    if (event != .key or !event.key.is(.esc)) return null;
    return event.key.down;
}

/// Gives the program the screen and the keys until it quits, or, when this app keeps programs
/// open, until a key pauses it. Returns error.EndOfStream when the host of this app has gone.
fn front(io: std.Io, host: *Host, environment: *Environment, slot: *Slot, keeps_open: bool) !Leave {
    const pid = slot.watch.child.id;
    // The keys are the program's again, also when another one was paused last.
    grabKeyboard(host, false);
    // Without a task that waits, nothing would notice the end: run it on its own.
    if (slot.waiting == null) {
        slot.watch.wait(io);
        finish(io, slot);
        return .quit;
    }
    // Esc or Tab while it is down, kept from the program until it is a tap.
    var held: ?struct { key: NamedKey, at: i64 } = null;
    var esc_down_at: ?i64 = null;
    var quit_by: ?i64 = null;
    while (!slot.watch.done.load(.acquire)) {
        const now = std.Io.Clock.awake.now(io).toMilliseconds();
        if (quit_by) |deadline| if (now >= deadline) {
            signal(pid, false, .kill);
            quit_by = std.math.maxInt(i64);
        };
        if (held) |key| if (now - key.at >= hold_ms) {
            pause(io, host, slot);
            return if (key.key == .esc) .home else .lock;
        };
        if (esc_down_at) |at| if (quit_by == null and now - at >= hold_ms) {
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
                if (!kept) {
                    pass(io, slot.pipe, line);
                    pass(io, slot.pipe, "\n");
                }
                break :event event;
            },
            .linux => |*linux| try linux.next(io, poll_ms) orelse continue,
        };
        environment.apply(event);
        if (!keeps_open) {
            if (escChange(event)) |down| esc_down_at = if (!down) null else esc_down_at orelse now;
            continue;
        }
        if (event != .key) continue;
        if (isSwitchKey(event.key)) {
            if (!event.key.down) continue;
            pause(io, host, slot);
            return .switcher;
        }
        const key = holdKey(event.key) orelse continue;
        if (event.key.down) {
            if (held == null or held.?.key != key) held = .{ .key = key, .at = now };
        } else if (held != null and held.?.key == key) {
            held = null;
            // Up in time: the program gets the tap it was kept from.
            pass(io, slot.pipe, if (key == .esc) "key down esc\nkey up esc\n" else "key down tab\nkey up tab\n");
        }
    }
    finish(io, slot);
    return .quit;
}

/// What happened to a program in front: why it left, and which one it was.
pub const Outcome = struct { leave: Leave, id: u32 };

/// Brings a paused program back to the front.
fn bringBack(io: std.Io, host: *Host, environment: *Environment, slot: *Slot) !Outcome {
    const id = slot.id;
    proceed(io, host, environment, slot);
    return .{ .leave = try front(io, host, environment, slot, true), .id = id };
}

/// Runs a program in front of this app. When this app keeps programs open, the same program
/// with the same argument continues instead, and one with another argument starts over.
pub fn open(io: std.Io, host: *Host, environment: *Environment, program: Program, keeps_open: bool) !Outcome {
    for (&slots) |*entry| if (entry.*) |*slot| {
        if (!std.mem.eql(u8, slot.pathText(), program.path)) continue;
        if (slot.isProgram(program)) return bringBack(io, host, environment, slot);
        end(io, slot);
    };
    const slot = try start(io, host, environment, program, keeps_open and can_pause);
    uses += 1;
    slot.used = uses;
    const id = slot.id;
    return .{ .leave = try front(io, host, environment, slot, keeps_open and can_pause), .id = id };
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

test "the memory comes from the VmRSS line" {
    try std.testing.expectEqual(18432, parseMemory("Name:\tqubix-editor\nVmPeak:\t  30000 kB\nVmRSS:\t   18432 kB\n").?);
    try std.testing.expectEqual(null, parseMemory("Name:\tqubix-editor\n"));
}

test "held keys and the switch key are told apart from modified ones" {
    try std.testing.expectEqual(NamedKey.tab, holdKey(.{ .key = .{ .named = .tab }, .down = true }).?);
    try std.testing.expectEqual(null, holdKey(.{ .key = .{ .named = .tab }, .down = true, .ctrl = true }));
    try std.testing.expectEqual(null, holdKey(.{ .key = .{ .named = .tab }, .down = true, .function = true }));
    try std.testing.expect(isSwitchKey(.{ .key = .{ .named = .tab }, .down = true, .function = true }));
    try std.testing.expect(!isSwitchKey(.{ .key = .{ .named = .space }, .down = true, .function = true }));
}
