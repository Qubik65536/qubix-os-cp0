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
//! This app never waits for a program that reads nothing, or one that hangs would stop the whole system. Lines that find no room in the
//! pipe wait here in order, and go on when there is some: see Waiting. Such a program can be left and closed as any other.
//!
//! Alt+F4 ends the program in front, also one that has frozen: it is asked first, so that a healthy one
//! saves, and after a second it is killed with all it runs.
//!
//! The orange keys for the volume and the brightness are the system's too, also while a program is
//! in front (see device_controls.zig): it gets a "level volume 60" line for its notice instead of
//! the key. One program may keep the volume keys for itself (`Program.takes_volume`): it gets
//! QUBIX_VOLUME_KEYS=app, by which its kit knows on Linux, where it reads the keyboard itself.
//! The keys for the music are the front program's, and the programs in the background get "media play"
//! lines for them, unless the one in front keeps the volume keys.
//! Fn+J is the system's as well: it saves what the screen shows (see screenshot.zig), and the program
//! gets a "screenshot saved" line.
//!
//! After the screen timeout the backlight goes off, whatever is in front, unless the program was
//! opened with `Program.keeps_screen_on`, as Camera is. It goes on working. The first key turns the
//! backlight on, and the program doesn't get that key.
//!
//! On Linux the program reads the keyboard itself, so this app grabs the keyboard
//! (EVIOCGRAB) while no program is in front. Otherwise the keys of the lock screen or the
//! switcher would wait in a program's queue and act when it continues. A program in the
//! background reads the keys of the one in front, and drops them until it is in front again.
//! Its input is a pipe with what the system tells it, such as the focus, holds, the battery and its
//! warnings (see linux.zig). The program draws again at its next event, so its last frame is put
//! back first. Windows has no signals: there programs run one at a time, and holding Esc ends the
//! one in front.
//!
//! A foreign program (`Program.foreign`), such as an official app, isn't a kit app. It reads the
//! keyboard and draws by itself, gets no pipe, and can't show a notice or drop a key. So
//! `frontForeign` has rules of its own: holding Esc ends it, holding Tab and Fn+Tab pause it. While
//! it is paused behind another app, the keys typed there would wait in its queue and act when it
//! continues. So opening any other program ends it, before that one goes on. Behind the lock screen and
//! the switcher this app has grabbed the keyboard, and nothing waits.
//!
//! No program ends for one that can't start. So the new one starts first, and is stopped at once until those that
//! end for it have gone: see `open`. For that moment one more is there than may stay open.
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
const commands = @import("command.zig");
const device_controls = @import("device_controls.zig");
const DeviceControls = device_controls.DeviceControls;
const DeviceStatus = @import("widgets.zig").DeviceStatus;
const Environment = @import("app.zig").Environment;
const events = @import("event.zig");
const Event = events.Event;
const KeyEvent = @import("event.zig").KeyEvent;
const NamedKey = @import("event.zig").NamedKey;
const Program = @import("app.zig").Program;
const Variable = @import("app.zig").Variable;
const example = @import("example.zig");
const stays = @import("front.zig");
const screenshot = @import("screenshot.zig");
const Host = @import("host.zig").Host;
const Key = events.Key;
const PressNames = @import("held_keys.zig").PressNames;
const sameKey = @import("held_keys.zig").sameKey;

/// How many programs stay open. Opening one more ends the one used longest ago.
pub const max_open = 8;
/// A frame at render scale 1 in RGB565: the size of a preview.
pub const preview_size = canvases.width * canvases.height * 2;
/// How long a program may take to quit after it was asked to.
const quit_ms = 1000;
/// How long all of them may take together, when this app ends. Linux waits longer for this app: see
/// packaging/qubix.service.
const quit_all_ms = 5000;
/// How often this app looks whether the program has quit.
const poll_ms = 50;
/// How long a program that keeps running may take to finish a frame it was drawing when it
/// left the front, so that this app's frame lands after it.
const settle_ms = 20;
/// The longest path or argument that is kept for an open program.
const max_text = 512;
/// The longest name of an example that is kept.
const max_example = 64;
/// A foreign program that ends with an error this soon after its start has failed.
const failed_ms = 2000;
/// How many `Program.arguments` a program can have.
pub const max_arguments = 32;
/// How long Esc or Tab is held over a foreign program. Only tests change it.
var foreign_hold_ms: i64 = events.hold_ms;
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
    /// The battery is empty, and the system has to turn the device off or to show the count. The program is paused.
    battery,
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
    /// See Program.name and Program.foreign.
    name: ?[]const u8 = null,
    foreign: bool = false,
    /// See Program.practice.
    practises: bool = false,
};

/// Why a program didn't work.
pub const Failure = union(enum) {
    /// It couldn't start.
    start,
    /// It ended at once with this exit code.
    exit: u8,
    /// A signal ended it at once, as in a crash.
    signal: u32,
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
    /// How it ended. Valid once `done` is set.
    term: ?std.process.Child.Term = null,

    fn wait(self: *Watch, io: std.Io) void {
        // Its output ends with it: a kit app never passes its own on (see command.zig).
        if (self.child.stdout) |output| readOutput(io, output, &self.example_done);
        self.term = self.child.wait(io) catch null;
        self.done.store(true, .release);
    }
};

/// The lines for a program that its pipe has no room for. It gets them in order when it reads again.
///
/// There is a limit, and a program that is slow must not go on repeating long after a key came up. So equal repeats in a row are one, and
/// ticks in a row become one with the whole time. Beyond `most_lines` no key goes down any more, and a state takes the place of the older
/// one of its kind. A release, the focus and the end always come.
const Waiting = struct {
    const Line = struct {
        text: [max_line]u8 = undefined,
        length: usize = 0,
        /// What the line says. Null for more than one line, and for one that this app doesn't know.
        event: ?Event = null,

        fn textOf(self: *const Line) []const u8 {
            return self.text[0..self.length];
        }
    };

    /// The longest is the whole state of the device: see Environment.stateLines.
    const max_line = 256;
    const most_lines = 64;
    /// With the last state of each kind, and the releases.
    const room = 2 * most_lines;

    lines: [room]Line = undefined,
    count: usize = 0,
    /// The keys whose press found no room. Their repeats and their release go nowhere either.
    lost: [8]?Key = @splat(null),

    fn findLost(self: *Waiting, key: Key) ?*?Key {
        for (&self.lost) |*slot| if (slot.*) |lost| if (sameKey(lost, key)) return slot;
        return null;
    }

    /// Whether a key goes to the program.
    fn takes(self: *Waiting, key: KeyEvent) bool {
        const lost = self.findLost(key.key);
        const has_room = self.count < most_lines;
        switch (key.phase()) {
            .press => {
                if (has_room) {
                    if (lost) |slot| slot.* = null;
                } else if (lost == null) for (&self.lost) |*slot| if (slot.* == null) {
                    slot.* = key.key;
                    break;
                };
                return has_room;
            },
            .repeat => return has_room and lost == null,
            .release => {
                if (lost) |slot| slot.* = null;
                return lost == null;
            },
        }
    }

    fn remove(self: *Waiting, index: usize) void {
        std.mem.copyForwards(Line, self.lines[index .. self.count - 1], self.lines[index + 1 .. self.count]);
        self.count -= 1;
    }

    /// Whether the line became part of the last one.
    fn join(self: *Waiting, event: Event) bool {
        if (self.count == 0) return false;
        const last = &self.lines[self.count - 1];
        const before = last.event orelse return false;
        switch (event) {
            .key => |key| return before == .key and key.phase() == .repeat and std.meta.eql(before.key, key),
            .tick => |elapsed_ms| {
                if (before != .tick) return false;
                const together = before.tick +| elapsed_ms;
                last.event = .{ .tick = together };
                last.length = (std.fmt.bufPrint(&last.text, "tick {d}\n", .{together}) catch unreachable).len;
                return true;
            },
            else => return false,
        }
    }

    fn add(self: *Waiting, text: []const u8, event: ?Event) void {
        if (text.len > max_line) return;
        if (event) |known| {
            if (self.join(known)) return;
            if (self.count >= most_lines and known != .key and known != .focus and known != .sync) {
                var index: usize = self.count;
                while (index > 0) {
                    index -= 1;
                    if (self.lines[index].event) |older| if (std.meta.activeTag(older) == std.meta.activeTag(known)) self.remove(index);
                }
            }
        }
        // Only a program that reads nothing while it is opened and left again and again gets here.
        if (self.count == room) self.remove(0);
        const line = &self.lines[self.count];
        line.length = text.len;
        line.event = event;
        @memcpy(line.text[0..text.len], text);
        self.count += 1;
    }
};

fn isSameText(one: ?[]const u8, other: ?[]const u8) bool {
    if (one == null or other == null) return one == null and other == null;
    return std.mem.eql(u8, one.?, other.?);
}

const Slot = struct {
    id: u32,
    watch: Watch,
    waiting: ?std.Io.Future(void) = null,
    pipe: ?std.Io.File,
    /// Its input ends when the lines that wait are written.
    ends_input: bool = false,
    /// Whether it gets every event through its pipe, as in the emulator. On Linux it reads the
    /// keyboard itself, and its pipe only says when it leaves and comes back to the front.
    gets_events: bool,
    /// Whether it runs in a process group of its own, which is paused as a whole.
    own_group: bool,
    /// Whether it keeps running out of the front.
    background: bool = false,
    /// Whether the volume keys go to it.
    takes_volume: bool = false,
    keeps_screen_on: bool = false,
    /// It isn't a kit app: see frontForeign.
    foreign: bool = false,
    /// It practises, for this lesson.
    practises: bool = false,
    lesson: ?u32 = null,
    /// Its process, also after it has ended, for what is left of its group.
    pid: ?std.process.Child.Id = null,
    /// When it started, in milliseconds.
    started_ms: i64 = 0,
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
    name: [max_text]u8 = undefined,
    name_length: ?usize = null,
    has_preview: bool = false,
    /// It came back to the front behind the count of Turn Off, so its last frame isn't on the display yet.
    wants_frame: bool = false,
    /// It was asked to quit.
    asked: bool = false,
    memory_kib: ?u32 = null,

    fn pathText(self: *const Slot) []const u8 {
        return self.path[0..self.path_length];
    }

    fn argumentText(self: *const Slot) ?[]const u8 {
        return if (self.argument_length) |length| self.argument[0..length] else null;
    }

    fn nameText(self: *const Slot) ?[]const u8 {
        return if (self.name_length) |length| self.name[0..length] else null;
    }

    /// Whether it runs the same file under the same name, whatever its argument. Only one of
    /// these is open at a time, and one that practises.
    fn isSameApp(self: *const Slot, program: Program) bool {
        return self.practises == (program.practice != null) and std.mem.eql(u8, self.pathText(), program.path) and isSameText(self.nameText(), program.name);
    }

    /// Whether opening the program brings this one back: the same program and argument, and
    /// the same example when it is opened for one.
    fn isProgram(self: *const Slot, program: Program) bool {
        if (!self.isSameApp(program)) return false;
        if (program.example) |name| if (!std.mem.eql(u8, self.example[0..self.example_length], name)) return false;
        return isSameText(self.argumentText(), program.argument);
    }

    /// Whether it ends when this program opens: a foreign one would get the keys of the new one later, one that
    /// practises belongs to another lesson, and an app is open only once.
    fn givesWay(self: *const Slot, program: Program) bool {
        if (self.practises and (program.lesson == null or self.lesson != program.lesson)) return true;
        return if (self.isSameApp(program)) !self.isProgram(program) else self.foreign;
    }

    /// Whether signals go to its whole group also when it ends. A kit app ends the programs it
    /// runs by itself; what a foreign one leaves running could still draw.
    fn endsAsGroup(self: *const Slot) bool {
        return self.foreign and self.own_group;
    }
};

/// One more than stay open, for a new program while another one ends for it.
const max_slots = max_open + 1;

// The open programs, their previews, and room to read a whole frame: too large for the stack.
var slots: [max_slots]?Slot = @splat(null);
var previews: [max_slots][preview_size]u8 = undefined;
var frame: [canvases.max_frame_size]u8 = undefined;
var listed: [max_slots]OpenProgram = undefined;
var waitings: [max_slots]Waiting = @splat(.{});
var next_id: u32 = 1;
var uses: u64 = 0;

fn indexOf(slot: *const Slot) usize {
    for (&slots, 0..) |*entry, index| if (entry.*) |*each| if (each == slot) return index;
    unreachable;
}

/// The most that one write takes: a pipe that says it has room has at least this much.
const most_at_once = 512;

/// Writes the lines that wait for a program, as far as it has room. One that has quit reads no more, and that is no error here.
fn flushTo(io: std.Io, slot: *Slot) void {
    const pipe = slot.pipe orelse return;
    const waiting = &waitings[indexOf(slot)];
    while (waiting.count > 0) {
        switch (commands.roomIn(pipe)) {
            .full => return,
            .closed => {
                waiting.count = 0;
                break;
            },
            .ready => {},
        }
        var buffer: [most_at_once]u8 = undefined;
        var length: usize = 0;
        var taken: usize = 0;
        while (taken < waiting.count and length + waiting.lines[taken].length <= buffer.len) : (taken += 1) {
            const text = waiting.lines[taken].textOf();
            @memcpy(buffer[length..][0..text.len], text);
            length += text.len;
        }
        pipe.writeStreamingAll(io, buffer[0..length]) catch {};
        std.mem.copyForwards(Waiting.Line, waiting.lines[0 .. waiting.count - taken], waiting.lines[taken..waiting.count]);
        waiting.count -= taken;
    }
    if (!slot.ends_input) return;
    pipe.close(io);
    slot.pipe = null;
}

/// Writes the lines that wait for any program. Returns whether some still wait.
pub fn flush(io: std.Io) bool {
    var waits = false;
    for (&slots, &waitings) |*entry, *waiting| if (entry.*) |*slot| {
        flushTo(io, slot);
        if (slot.pipe != null and waiting.count > 0) waits = true;
    };
    return waits;
}

/// Gives the program lines, now or when it has room: this never waits.
fn passLines(io: std.Io, slot: *Slot, text: []const u8, event: ?Event) void {
    const pipe = slot.pipe orelse return;
    if (slot.ends_input or text.len == 0) return;
    flushTo(io, slot);
    const waiting = &waitings[indexOf(slot)];
    if (event) |known| if (known == .key and !waiting.takes(known.key)) return;
    if (waiting.count == 0 and text.len <= most_at_once) switch (commands.roomIn(pipe)) {
        .ready => return pipe.writeStreamingAll(io, text) catch {},
        .closed => return,
        .full => {},
    };
    waiting.add(text, event);
}

fn pass(io: std.Io, slot: *Slot, text: []const u8) void {
    passLines(io, slot, text, null);
}

fn passEvent(io: std.Io, slot: *Slot, event: Event) void {
    var buffer: [32]u8 = undefined;
    passLines(io, slot, event.print(&buffer), event);
}

/// Ends the input of the program after the lines that wait, and with it every kit app.
fn endInput(io: std.Io, slot: *Slot) void {
    slot.ends_input = true;
    flushTo(io, slot);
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

/// Whether this app may pause and end a foreign program. One that runs as root can't be, and
/// waiting for its end would block this app for as long as it runs.
fn canSignal(slot: *const Slot) bool {
    if (!can_pause) return false;
    const pid = slot.watch.child.id orelse return false;
    if (!slot.own_group) return false;
    std.posix.kill(-pid, .CONT) catch return false;
    return true;
}

/// Asks Linux to give the keys to this app alone, or to everyone again.
fn grabKeyboard(host: *Host, grab: bool) void {
    if (builtin.os.tag != .linux) return;
    switch (host.*) {
        .linux => |*linux| _ = std.os.linux.ioctl(linux.input.file.handle, grab_request, @intFromBool(grab)),
        .emulator => {},
    }
}

/// The render scale of a frame of some bytes.
fn scaleOf(length: usize) ?usize {
    return for (1..canvases.max_scale + 1) |scale| {
        if (length == preview_size * scale * scale) break scale;
    } else null;
}

/// Saves what the screen shows now. Returns whether that worked.
fn takeScreenshot(io: std.Io, host: *Host, controls: *const DeviceControls) bool {
    const environment = controls.environment orelse return false;
    switch (host.*) {
        .emulator => |*emulator| {
            const length = emulator.framebuffer.readPositionalAll(io, &frame, 0) catch return false;
            return screenshot.save(io, environment, frame[0..length], scaleOf(length) orelse return false);
        },
        .linux => {
            if (!readScreen(io, host, frame[0..preview_size])) return false;
            return screenshot.save(io, environment, frame[0..preview_size], 1);
        },
    }
}

/// Does what a key of the system asks, for the app that owns them. Returns what the program in front
/// shows of it, if anything.
pub fn useSystemKey(io: std.Io, host: *Host, controls: *DeviceControls, key: KeyEvent) ?Event {
    if (key.is(.screenshot)) return if (key.phase() == .press) .{ .screenshot = takeScreenshot(io, host, controls) } else null;
    return .{ .level = controls.handleKey(key) orelse return null };
}

/// Whether a program holds something that must not stay anywhere, such as a password that was typed.
/// Its kit then keeps it out of core dumps (see password.zig), and Linux lets no other program of the
/// user look into it either.
fn isPrivate(io: std.Io, pid: ?std.process.Child.Id) bool {
    if (builtin.os.tag != .linux) return false;
    var buffer: [48]u8 = undefined;
    const path = std.fmt.bufPrint(&buffer, "/proc/{d}/environ", .{pid orelse return false}) catch return false;
    const file = std.Io.Dir.cwd().openFile(io, path, .{}) catch |err| return err == error.AccessDenied or err == error.PermissionDenied;
    file.close(io);
    return false;
}

/// Keeps the last frame of a program for the switcher, unless the frame may show a secret. While the count of Turn Off has the display,
/// the frame there is the count's. Then an older one of the program stays, if there is one.
fn keepPreview(io: std.Io, host: *Host, slot: *Slot) void {
    const had_preview = slot.has_preview;
    slot.has_preview = false;
    if (isPrivate(io, slot.watch.child.id)) return;
    const display_is = host.share(io);
    defer host.unshare(io, display_is);
    slot.has_preview = if (display_is == .covered) had_preview else readScreen(io, host, &previews[indexOf(slot)]);
}

/// Copies what the screen shows now, at render scale 1. Returns false when it can't be read.
fn readScreen(io: std.Io, host: *Host, preview: *[preview_size]u8) bool {
    const row_size = canvases.width * 2;
    switch (host.*) {
        .emulator => |*emulator| {
            const length = emulator.framebuffer.readPositionalAll(io, &frame, 0) catch return false;
            const scale = scaleOf(length) orelse return false;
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

/// Puts the last frame of a program back on Linux's display, where it would only draw at its next event. Behind the count of Turn Off
/// that has to wait: a kit app draws by itself when the count has gone, and frontForeign asks again for the others.
fn restoreScreen(io: std.Io, host: *Host, slot: *Slot) void {
    slot.wants_frame = false;
    if (!slot.has_preview) return;
    const display_is = host.share(io);
    defer host.unshare(io, display_is);
    if (display_is == .covered) {
        slot.wants_frame = slot.foreign;
        return;
    }
    const preview = &previews[indexOf(slot)];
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

/// Waits for the end of the program and frees its place.
fn finish(io: std.Io, slot: *Slot) void {
    if (slot.waiting) |*waiting| waiting.await(io);
    if (slot.endsAsGroup()) signal(slot.pid, true, .kill);
    if (slot.pipe) |file| file.close(io);
    waitings[indexOf(slot)] = .{};
    slots[indexOf(slot)] = null;
}

/// Gives the program the device state it missed, where it gets events through its pipe.
fn passState(io: std.Io, slot: *Slot, environment: *const Environment) void {
    if (!slot.gets_events) return;
    var state: [256]u8 = undefined;
    pass(io, slot, environment.stateLines(&state));
}

/// An event as the line that passes it on to programs in the background: the time and the
/// device state. Keys, "sync" and the focus are for the program in front alone.
fn sharedLine(event: Event, buffer: *[32]u8) []const u8 {
    return switch (event) {
        .key, .sync, .focus, .hold, .level, .screenshot, .modifiers, .media, .low_battery => "",
        .tick => |ms| std.fmt.bufPrint(buffer, "tick {d}\n", .{ms}) catch "",
        else => event.print(buffer),
    };
}

/// Passes the time and the device state on to the programs that run in the background, as
/// the emulator sends them. On Linux they read both themselves.
///
/// They get the keys for the music everywhere, unless the program in front keeps them, as Keyboard
/// does for the connected computer. On Linux they can't tell that from the keys that they read.
pub fn share(io: std.Io, host: *const Host, event: Event, keeps_media: bool) void {
    if (event == .key and !keeps_media) if (events.Media.of(event.key)) |key| {
        for (&slots) |*entry| if (entry.*) |*slot| if (slot.hidden) passEvent(io, slot, .{ .media = key });
        return;
    };
    if (host.* != .emulator) return;
    var buffer: [32]u8 = undefined;
    const line = sharedLine(event, &buffer);
    if (line.len == 0) return;
    for (&slots) |*entry| if (entry.*) |*slot| if (slot.hidden) passLines(io, slot, line, event);
}

/// Asks a program to quit, paused or not: it gets the end of its input. One in front hears first that
/// it leaves the front, so that Editor writes its draft.
fn ask(io: std.Io, slot: *Slot) void {
    if (slot.asked) return;
    slot.asked = true;
    const pid = slot.watch.child.id;
    if (slot.pipe != null) {
        if (!slot.paused and !slot.hidden) passEvent(io, slot, .{ .focus = false });
        endInput(io, slot);
    } else signal(pid, slot.endsAsGroup(), .terminate);
    if (slot.paused) signal(pid, slot.own_group, .@"continue");
}

/// Waits until a program that was asked has quit, and kills it when the time is up. `waited` goes on, so
/// that several programs can share one limit.
fn awaitEnd(io: std.Io, slot: *Slot, waited: *i64, limit_ms: i64) void {
    while (!slot.watch.done.load(.acquire)) : (waited.* += poll_ms) {
        _ = flush(io);
        if (waited.* >= limit_ms) {
            signal(slot.watch.child.id, slot.endsAsGroup(), .kill);
            break;
        }
        io.sleep(.fromMilliseconds(poll_ms), .awake) catch break;
    }
    finish(io, slot);
}

/// Ends a program, and kills it if it doesn't quit in time.
fn end(io: std.Io, slot: *Slot) void {
    ask(io, slot);
    var waited: i64 = 0;
    awaitEnd(io, slot, &waited, quit_ms);
}

/// Takes the program out of the front and keeps a copy of its last frame. It is paused, or keeps
/// running when it works in the background. After a hold the copy is the one from before the
/// notice, which would show in the switcher otherwise.
///
/// A Turn Off or Restart that a paused one hasn't sent yet is never sent after this. One that it has sent is found among what runs, but
/// only by a look that comes after this too.
fn pause(io: std.Io, host: *Host, slot: *Slot, has_copy: bool) void {
    grabKeyboard(host, true);
    passEvent(io, slot, .{ .focus = false });
    if (slot.background) {
        slot.hidden = true;
        io.sleep(.fromMilliseconds(settle_ms), .awake) catch {};
    } else {
        signal(slot.watch.child.id, slot.own_group, .stop);
        slot.paused = true;
        stays.end(io);
    }
    if (!has_copy) keepPreview(io, host, slot);
    slot.memory_kib = readMemory(io, slot.watch.child.id);
}

/// Brings a program back to the front, which draws again with the state it missed.
fn proceed(io: std.Io, host: *Host, environment: *const Environment, slot: *Slot) void {
    uses += 1;
    slot.used = uses;
    if (!slot.paused and !slot.hidden) return;
    grabKeyboard(host, false);
    restoreScreen(io, host, slot);
    if (slot.paused) signal(slot.watch.child.id, slot.own_group, .@"continue");
    slot.paused = false;
    slot.hidden = false;
    passState(io, slot, environment);
    passEvent(io, slot, .{ .focus = true });
}

/// Which programs end when this one opens. For a new one that is also the one used longest ago, when too many would stay.
fn leaving(program: Program, is_new: bool) [max_slots]bool {
    var leaves: [max_slots]bool = @splat(false);
    var staying: usize = 0;
    var oldest: usize = 0;
    for (&slots, &leaves, 0..) |*entry, *leaves_now, index| if (entry.*) |*slot| {
        leaves_now.* = slot.givesWay(program);
        if (leaves_now.*) continue;
        if (staying == 0 or slot.used < slots[oldest].?.used) oldest = index;
        staying += 1;
    };
    if (is_new and staying >= max_open) leaves[oldest] = true;
    return leaves;
}

/// Ends these programs. All are asked at once, so that the new one waits no longer for several than for one.
fn endThese(io: std.Io, leaves: *const [max_slots]bool) void {
    for (&slots, leaves) |*entry, leaves_now| if (leaves_now) ask(io, &entry.*.?);
    var waited: i64 = 0;
    for (&slots, leaves) |*entry, leaves_now| if (leaves_now) awaitEnd(io, &entry.*.?, &waited, quit_ms);
}

fn copyText(buffer: *[max_text]u8, text: []const u8) !usize {
    if (text.len > max_text) return error.NameTooLong;
    @memcpy(buffer[0..text.len], text);
    return text.len;
}

/// The environment that the programs of this app get. Null only in a test, where they inherit its own.
fn environmentMap(host: *Host) !?*std.process.Environ.Map {
    return switch (host.*) {
        .linux => |*linux| try linux.childEnvironment(),
        .emulator => |*emulator| emulator.environment,
    };
}

/// Takes out what is meant for one program alone.
fn clearOwn(map: *std.process.Environ.Map) void {
    for ([_][]const u8{ "QUBIX_EXAMPLE", "QUBIX_VOLUME_KEYS" }) |name| _ = map.swapRemove(name);
}

/// Puts in what is meant for one program alone: QUBIX_EXAMPLE only for one opened for an example, and
/// QUBIX_VOLUME_KEYS only for one that takes these keys, so that the programs it opens in turn
/// don't get them. `start` takes them out again.
fn setOwn(map: *std.process.Environ.Map, program: Program) void {
    clearOwn(map);
    if (program.example) |name| map.put("QUBIX_EXAMPLE", name) catch {};
    if (program.takes_volume) map.put("QUBIX_VOLUME_KEYS", "app") catch {};
}

/// The environment of a program that practises: a copy, as its variables stand in for the ones that
/// other programs get.
fn practiceEnvironment(allocator: std.mem.Allocator, from: *const std.process.Environ.Map, variables: []const Variable) !std.process.Environ.Map {
    var map = try from.clone(allocator);
    for (variables) |variable| try map.put(variable.name, variable.value);
    // Last, so that nothing above allows more.
    try map.put("QUBIX_HARDWARE", "none");
    return map;
}

/// Starts a program in a free place. `is_held` stops it at once, until `open` lets it go on.
fn start(io: std.Io, host: *Host, environment: *const Environment, program: Program, keeps_open: bool, is_held: bool) !*Slot {
    const shared_environment = try environmentMap(host);
    // Without variables it would use the real hardware.
    if (program.practice != null and shared_environment == null) return error.NoPractice;
    const index = for (slots, 0..) |entry, index| {
        if (entry == null) break index;
    } else return error.NoRoom;
    const own_group = can_pause and keeps_open;
    // On Linux the program reads the keyboard itself, and its input says only where it is.
    const gets_events = host.* == .emulator;
    if (shared_environment) |map| setOwn(map, program);
    defer if (shared_environment) |map| clearOwn(map);
    var arena: std.heap.ArenaAllocator = .init(std.heap.page_allocator);
    defer arena.deinit();
    var own: std.process.Environ.Map = undefined;
    const child_environment = if (program.practice) |variables| own: {
        own = try practiceEnvironment(arena.allocator(), shared_environment.?, variables);
        break :own &own;
    } else shared_environment;
    // Its report comes through its output, which only a program opened for an example needs,
    // and only one that gets QUBIX_EXAMPLE can make.
    const reports = program.example != null and child_environment != null;
    var arguments: [max_arguments + 2][]const u8 = undefined;
    arguments[0] = program.path;
    var count: usize = 1;
    if (program.argument) |argument| {
        arguments[count] = argument;
        count += 1;
    }
    if (program.arguments.len > max_arguments) return error.TooManyArguments;
    @memcpy(arguments[count..][0..program.arguments.len], program.arguments);
    count += program.arguments.len;
    slots[index] = .{
        .id = next_id,
        .watch = .{ .child = undefined },
        .pipe = null,
        .gets_events = gets_events,
        .own_group = own_group,
        .background = program.background and own_group,
        .takes_volume = program.takes_volume,
        .keeps_screen_on = program.keeps_screen_on,
        .foreign = program.foreign,
        .practises = program.practice != null,
        .lesson = program.lesson,
        .started_ms = std.Io.Clock.awake.now(io).toMilliseconds(),
    };
    const slot = &slots[index].?;
    errdefer slots[index] = null;
    slot.path_length = try copyText(&slot.path, program.path);
    if (program.argument) |argument| slot.argument_length = try copyText(&slot.argument, argument);
    if (program.name) |name| slot.name_length = try copyText(&slot.name, name);
    // Also when it can't report: opening it for the same example must find it.
    if (program.example) |name| {
        if (name.len > max_example) return error.NameTooLong;
        @memcpy(slot.example[0..name.len], name);
        slot.example_length = name.len;
    }
    slot.watch.child = try std.process.spawn(io, .{
        .argv = arguments[0..count],
        .cwd = if (program.folder) |folder| .{ .path = folder } else .inherit,
        .stdin = if (program.foreign) .ignore else if (gets_events or child_environment != null) .pipe else .inherit,
        // The emulator reads this app's output, where a foreign program has nothing to say. What it
        // writes to its standard error still goes to the log.
        .stdout = if (program.foreign) .ignore else if (reports) .pipe else .inherit,
        .pgid = if (own_group) 0 else null,
        .environ_map = child_environment,
    });
    slot.pid = slot.watch.child.id;
    // Before anything else: it has only begun to load, and hasn't drawn, read a key or opened a file of the one that ends for it.
    if (is_held) signal(slot.pid, own_group, .stop);
    next_id += 1;
    // This app closes the pipe, so that the program can be asked to quit while it is waited for.
    slot.pipe = slot.watch.child.stdin;
    slot.watch.child.stdin = null;
    slot.waiting = io.concurrent(Watch.wait, .{ &slot.watch, io }) catch |err| {
        // Without a task that waits, nothing would notice its end, and waiting here would stop the whole system.
        signal(slot.pid, own_group, .kill);
        if (slot.pipe) |pipe| pipe.close(io);
        slot.watch.child.kill(io);
        return err;
    };
    passState(io, slot, environment);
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

/// Alt+F4, which ends the program in front.
pub fn isEndKey(event: KeyEvent) bool {
    return event.alt and !event.ctrl and !event.shift and event.is(.f4);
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

/// What happened to a program in front: why it left, which one it was, whether it reported its
/// example done, and why it failed if it did.
pub const Outcome = struct { leave: Leave, id: u32, example_done: bool = false, failure: ?Failure = null };

fn outcomeOf(slot: *const Slot, leave: Leave) Outcome {
    return .{ .leave = leave, .id = slot.id, .example_done = slot.watch.example_done.load(.acquire) };
}

/// Why a foreign program that has ended failed, or null when it ran for a while or ended well. A
/// kit app shows its errors itself.
fn failureOf(io: std.Io, slot: *const Slot) ?Failure {
    if (!slot.foreign or std.Io.Clock.awake.now(io).toMilliseconds() - slot.started_ms > failed_ms) return null;
    return switch (slot.watch.term orelse return null) {
        .exited => |code| if (code == 0) null else .{ .exit = code },
        .signal => |number| .{ .signal = @intCast(@backingInt(number)) },
        .stopped, .unknown => null,
    };
}

/// The program has quit: its place is freed, after what it said is kept.
fn quit(io: std.Io, slot: *Slot) Outcome {
    var outcome = outcomeOf(slot, .quit);
    outcome.failure = failureOf(io, slot);
    finish(io, slot);
    return outcome;
}

/// Ends a program for Alt+F4. What it runs may have frozen with it, or be what has frozen, so nothing of
/// its group stays.
fn stop(io: std.Io, slot: *Slot) Outcome {
    const outcome = outcomeOf(slot, .quit);
    const pid = slot.pid;
    const own_group = slot.own_group;
    end(io, slot);
    if (own_group) signal(pid, true, .kill);
    return outcome;
}

/// Whether a key only turns the screen on after the screen timeout. While the screen is dark this app
/// has grabbed the keyboard, so that a program on Linux doesn't see that key either.
fn wakesScreen(host: *Host, controls: ?*DeviceControls, event: Event, now: i64) bool {
    const owned = controls orelse return false;
    if (event != .key or !owned.wakes(event.key, now)) return false;
    if (!owned.is_dark and owned.waking == null) grabKeyboard(host, false);
    return true;
}

/// Whether an event is a key for the volume, the brightness or a screenshot that the system takes.
fn isSystemsKey(slot: *const Slot, event: Event) bool {
    if (event != .key or !device_controls.isSystemKey(event.key)) return false;
    return !(slot.takes_volume and device_controls.isVolumeKey(event.key));
}

/// Follows the screen timeout while a program is in front.
fn followIdle(host: *Host, controls: *DeviceControls, keep_on: bool, now: i64) void {
    const was_dark = controls.is_dark;
    if (controls.followIdle(now, keep_on)) return grabKeyboard(host, true);
    // An earlier try to turn it on had failed. The key of that try can still be down, and gives the keyboard back when it comes up.
    if (was_dark and !controls.is_dark and controls.waking == null) grabKeyboard(host, false);
}

/// What a program in front was told about the battery. A new one doesn't know anything yet.
const Told = struct { status: ?DeviceStatus = null, warning: events.LowBattery = .none };

/// Says what is new about the battery, all in one write: a program draws no frame between the lines, so a warning never stands beside a
/// charge or a charger of another moment.
fn tellBattery(io: std.Io, slot: *Slot, status: DeviceStatus, warning: events.LowBattery, told: *Told) void {
    var buffer: [128]u8 = undefined;
    var length: usize = 0;
    // In the emulator the program gets the device state with the other lines.
    if (!slot.gets_events) {
        const before = told.status;
        for (Event.ofBattery(if (status.battery_unknown) null else status.battery, status.charging, status.plugged)) |event| {
            const is_new = if (before) |known| switch (event) {
                .battery => known.battery != status.battery or known.battery_unknown != status.battery_unknown,
                .charging => |on| known.charging != on,
                .plugged => |on| known.plugged != on,
                else => unreachable,
            } else true;
            if (is_new) length += event.print(buffer[length..]).len;
        }
    }
    if (!std.meta.eql(told.warning, warning)) length += (Event{ .low_battery = warning }).print(buffer[length..]).len;
    told.* = .{ .status = status, .warning = warning };
    pass(io, slot, buffer[0..length]);
}

/// Follows the battery while a program is in front. A kit app shows each change itself. Returns whether the program has to leave the
/// front: the battery is empty, or a foreign program, which can't show the count, would hide it.
fn followBattery(io: std.Io, host: *Host, slot: *Slot, controls: *DeviceControls, status: DeviceStatus, told: *Told, now: i64) bool {
    const was_dark = controls.is_dark;
    const warning = controls.followBattery(status, now);
    if (was_dark and !controls.is_dark and controls.waking == null) grabKeyboard(host, false);
    if (slot.foreign) {
        if (warning == .count and canSignal(slot)) return true;
    } else tellBattery(io, slot, status, warning, told);
    return controls.isBatteryEmpty(now);
}

/// Gives a foreign program the screen until it quits or a key takes it out of the front. It has the
/// keyboard itself, and gets a tap and every other key from there. All that the system's keys do to
/// one is here, as they may change:
///
/// - Esc, held: ends it, and goes Home. A tap is the program's own.
/// - Tab, held: pauses it behind the lock screen.
/// - Fn+Tab: pauses it behind the switcher. Opening another program ends it: see `open`.
/// - Alt+F4: ends it, frozen or not.
/// - The keys for the volume and the brightness act, without a notice: the program can't show one.
/// - Fn+J saves a screenshot, and the backlight blinks.
/// - After the screen timeout the backlight goes off, and the first key only turns it on.
/// - The count of an empty battery pauses it, as it can't show one.
fn frontForeign(io: std.Io, host: *Host, environment: *Environment, slot: *Slot, controls: ?*DeviceControls) !Outcome {
    var held: ?Hold = null;
    var told: Told = .{};
    while (!slot.watch.done.load(.acquire)) {
        const now = std.Io.Clock.awake.now(io).toMilliseconds();
        // The battery and the screen timeout go by the clock of the main loop, which behaves the same for all that is in front.
        const system_now = environment.now(io);
        if (slot.wants_frame) restoreScreen(io, host, slot);
        if (controls) |owned| {
            owned.poll();
            followIdle(host, owned, slot.keeps_screen_on, system_now);
            if (followBattery(io, host, slot, owned, environment.status, &told, system_now)) {
                pause(io, host, slot, false);
                return outcomeOf(slot, .battery);
            }
        }
        if (held) |key| if (now - key.at >= foreign_hold_ms) {
            // One hold acts once, also when the program can't be reached.
            held = null;
            if (!canSignal(slot)) continue;
            if (key.key == .tab) {
                pause(io, host, slot, false);
                return outcomeOf(slot, .lock);
            }
            const outcome = outcomeOf(slot, .home);
            end(io, slot);
            return outcome;
        };
        const event = try host.next(io, poll_ms) orelse continue;
        environment.apply(event);
        if (event == .key and wakesScreen(host, controls, event, system_now)) continue;
        share(io, host, event, false);
        if (event != .key) continue;
        if (device_controls.isSystemKey(event.key)) {
            const owned = controls orelse continue;
            const shown = useSystemKey(io, host, owned, event.key) orelse continue;
            if (shown == .screenshot and shown.screenshot) {
                owned.blink(system_now);
                if (owned.is_dark) grabKeyboard(host, true);
            }
        } else if (isSwitchKey(event.key)) {
            if (event.key.phase() != .press or !canSignal(slot)) continue;
            pause(io, host, slot, false);
            return outcomeOf(slot, .switcher);
        } else if (isEndKey(event.key)) {
            if (event.key.phase() == .press and canSignal(slot)) return stop(io, slot);
        } else _ = Hold.follow(&held, event.key, now);
    }
    return quit(io, slot);
}

/// Gives the program the screen and the keys until it quits, or, when this app keeps programs
/// open, until a key pauses it. An app with `controls` sets the volume and the brightness
/// meanwhile. Returns error.EndOfStream when the host of this app has gone.
fn front(io: std.Io, host: *Host, environment: *Environment, slot: *Slot, keeps_open: bool, controls: ?*DeviceControls) !Outcome {
    const pid = slot.watch.child.id;
    // The keys are the program's again, also when another one was paused last.
    grabKeyboard(host, false);
    if (slot.foreign) return frontForeign(io, host, environment, slot, controls);
    var held: ?Hold = null;
    // The keys that are down already, such as an arrow that moved in the app switcher. The program doesn't get their release: it would
    // take that of Up for the one of F.
    var older: PressNames = if (host.* == .emulator) host.emulator.names else .{};
    // When the program was last told of the hold, for its notice.
    var told_at: ?i64 = null;
    var esc_down_at: ?i64 = null;
    var quit_by: ?i64 = null;
    // What the program shows about the battery.
    var told: Told = .{};
    // An app that opens another one passes on what the system told it. On Linux the loop does.
    if (controls == null and slot.gets_events and environment.low_battery != .none) passEvent(io, slot, .{ .low_battery = environment.low_battery });
    while (!slot.watch.done.load(.acquire)) {
        _ = flush(io);
        const now = std.Io.Clock.awake.now(io).toMilliseconds();
        // The battery and the screen timeout go by the clock of the main loop, which behaves the same for all that is in front.
        const system_now = environment.now(io);
        if (controls) |owned| {
            owned.poll();
            followIdle(host, owned, slot.keeps_screen_on, system_now);
            if (followBattery(io, host, slot, owned, environment.status, &told, system_now)) {
                pause(io, host, slot, false);
                return outcomeOf(slot, .battery);
            }
            // Only when all that has come is taken, or half of one message would go on.
        } else if (!slot.gets_events and !host.hasPending()) tellBattery(io, slot, environment.status, environment.low_battery, &told);
        if (quit_by) |deadline| if (now >= deadline) {
            signal(pid, false, .kill);
            quit_by = std.math.maxInt(i64);
        };
        if (held) |key| if (now - key.at >= events.hold_ms) {
            pause(io, host, slot, told_at != null);
            return outcomeOf(slot, if (key.key == .esc) .home else .lock);
        } else if (now - key.at >= events.tap_ms and now - (told_at orelse 0) >= poll_ms) {
            if (told_at == null) keepPreview(io, host, slot);
            told_at = now;
            passEvent(io, slot, .{ .hold = .{ .key = if (key.key == .esc) .esc else .tab, .ms = @intCast(now - key.at) } });
        };
        if (esc_down_at) |at| if (quit_by == null and now - at >= events.hold_ms) {
            // A kit app quits at the end of its input.
            if (slot.pipe != null) endInput(io, slot) else signal(pid, false, .terminate);
            quit_by = now + quit_ms;
        };
        const event: Event = switch (host.*) {
            .emulator => |*emulator| event: {
                const line = emulator.nextLine(io, poll_ms) catch |err| {
                    // The program's input ends here too, before "focus off": it still shows what the last lines changed. See app.zig.
                    if (err == error.EndOfStream and !slot.asked) {
                        slot.asked = true;
                        endInput(io, slot);
                    }
                    return err;
                } orelse continue;
                var whole: [most_at_once]u8 = undefined;
                const text = std.fmt.bufPrint(&whole, "{s}\n", .{line}) catch continue;
                const event = emulator.read(line) catch {
                    pass(io, slot, text);
                    continue;
                };
                if (wakesScreen(host, controls, event, system_now)) continue;
                const kept = keeps_open and event == .key and (isSwitchKey(event.key) or holdKey(event.key) != null or (isEndKey(event.key) and !slot.takes_volume));
                const is_release = event == .key and event.key.phase() == .release;
                // A key that goes down anew is the program's, also when its last release never came.
                const is_older = event == .key and event.key.phase() != .repeat and older.take(event.key.key) and is_release;
                // Only a release can have another name than its line.
                var named: [64]u8 = undefined;
                if (!kept and !is_older and !isSystemsKey(slot, event)) passLines(io, slot, if (is_release) event.key.print(&named) else text, event);
                break :event event;
            },
            .linux => |*linux| event: {
                const event = try linux.next(io, poll_ms) orelse continue;
                if (wakesScreen(host, controls, event, system_now)) continue;
                break :event event;
            },
        };
        environment.apply(event);
        share(io, host, event, slot.takes_volume);
        // On Linux a program opened by an app has no other way to hear of a hold or a level.
        if ((event == .hold or event == .level or event == .screenshot) and !slot.gets_events) passEvent(io, slot, event);
        if (isSystemsKey(slot, event)) {
            if (controls) |owned| if (useSystemKey(io, host, owned, event.key)) |shown| passEvent(io, slot, shown);
            continue;
        }
        if (!keeps_open) {
            if (escChange(event)) |down| esc_down_at = if (!down) null else esc_down_at orelse now;
            continue;
        }
        if (event != .key) continue;
        // The program closes its reminder by itself.
        if (told.warning == .reminder and event.key.is(.enter) and event.key.phase() == .press) if (controls) |owned| owned.battery.dismiss();
        if (isSwitchKey(event.key)) {
            if (!event.key.down) continue;
            pause(io, host, slot, false);
            return outcomeOf(slot, .switcher);
        }
        // Keyboard sends it to the computer that it is connected to.
        if (isEndKey(event.key) and !slot.takes_volume) {
            if (event.key.phase() != .press) continue;
            return stop(io, slot);
        }
        // Up in time: the program gets the tap it was kept from. On Linux it read the key
        // itself, and its kit held it back (see linux.zig).
        const down_at = if (held) |key| key.at else now;
        const tapped = Hold.follow(&held, event.key, now);
        // The key came up, or another one went down: the notice goes, and nothing happens.
        if (told_at != null and (held == null or held.?.at != down_at)) {
            passEvent(io, slot, .{ .hold = null });
            told_at = null;
        }
        if (tapped == null or now - down_at >= events.tap_ms) continue;
        if (slot.gets_events) pass(io, slot, if (tapped.? == .esc) "key down esc\nkey up esc\n" else "key down tab\nkey up tab\n");
    }
    return quit(io, slot);
}

/// Ends the programs that practise, except those of a lesson that goes on. Returns the last one ended.
pub fn endPractice(io: std.Io, lesson: ?u32) ?u32 {
    var ended: ?u32 = null;
    for (&slots) |*entry| if (entry.*) |*slot| {
        if (!slot.practises or (lesson != null and slot.lesson == lesson)) continue;
        ended = slot.id;
        end(io, slot);
    };
    return ended;
}

/// Brings a paused program back to the front.
fn bringBack(io: std.Io, host: *Host, environment: *Environment, slot: *Slot, controls: ?*DeviceControls) !Outcome {
    proceed(io, host, environment, slot);
    return front(io, host, environment, slot, true, controls);
}

/// Copies of the texts of a program to open. They may be those of an open program, whose place goes to another one here.
const Asked = struct {
    path: [max_text]u8 = undefined,
    argument: [max_text]u8 = undefined,
    name: [max_text]u8 = undefined,

    fn copy(self: *Asked, program: Program) !Program {
        var own = program;
        own.path = self.path[0..try copyText(&self.path, program.path)];
        if (program.argument) |text| own.argument = self.argument[0..try copyText(&self.argument, text)];
        if (program.name) |text| own.name = self.name[0..try copyText(&self.name, text)];
        return own;
    }
};

/// Refuses a program that can't start, as far as that shows before. The error of the start itself says less about a folder.
fn checkProgram(io: std.Io, program: Program) !void {
    if (program.arguments.len > max_arguments) return error.TooManyArguments;
    // Windows has no such permission, and a name alone is looked up in PATH.
    if (!can_pause or !std.fs.path.isAbsolute(program.path)) return;
    const found = try std.Io.Dir.cwd().statFile(io, program.path, .{});
    if (found.kind != .file) return error.NotAFile;
    try std.Io.Dir.cwd().access(io, program.path, .{ .execute = true });
}

/// Runs a program in front of this app. When this app keeps programs open, the same program
/// with the same argument continues instead, and one with another argument starts over, as
/// does one opened for another example (see Slot.isProgram). A paused foreign program ends when
/// any other one opens, before that one gets the keys. `controls` belong to an app that
/// takes the keys for the volume and the brightness.
///
/// Whether a program starts is only known when it has, such as one whose interpreter is missing. So the others end after that. The new
/// one is stopped meanwhile: it takes hardly any memory, and draws or reads nothing while one of the others still ends.
pub fn open(io: std.Io, host: *Host, environment: *Environment, wanted: Program, keeps_open: bool, controls: ?*DeviceControls) !Outcome {
    var asked: Asked = .{};
    const program = try asked.copy(wanted);
    // One that has ended by itself can't come back, and its place is free.
    _ = reap(io);
    const is_open: ?*Slot = for (&slots) |*entry| {
        if (entry.*) |*slot| if (slot.isProgram(program) and !slot.givesWay(program)) break slot;
    } else null;
    const leaves = leaving(program, is_open == null);
    if (is_open) |slot| {
        endThese(io, &leaves);
        return bringBack(io, host, environment, slot, controls);
    }
    try checkProgram(io, program);
    const is_held = std.mem.indexOfScalar(bool, &leaves, true) != null;
    const slot = try start(io, host, environment, program, keeps_open and can_pause, is_held);
    uses += 1;
    slot.used = uses;
    if (is_held) {
        endThese(io, &leaves);
        // It runs only from here on, and one that fails soon after its start says so.
        slot.started_ms = std.Io.Clock.awake.now(io).toMilliseconds();
        signal(slot.pid, slot.own_group, .@"continue");
    }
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
            .name = slot.nameText(),
            .foreign = slot.foreign,
            .practises = slot.practises,
        };
        last = slot.id;
        count += 1;
    }
    return listed[0..count];
}

/// Asks every open program to quit, all at once.
pub fn askAll(io: std.Io) void {
    for (&slots) |*entry| if (entry.*) |*slot| ask(io, slot);
}

/// Ends every open program, as when this app quits.
pub fn endAll(io: std.Io) void {
    askAll(io);
    var waited: i64 = 0;
    for (&slots) |*entry| if (entry.*) |*slot| awaitEnd(io, slot, &waited, quit_all_ms);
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

/// Frees the places of programs that ended by themselves out of the front, such as Terminal when its shell
/// ended, or a paused one that Linux ended for its memory. Returns whether there were any.
pub fn reap(io: std.Io) bool {
    var has_ended = false;
    for (&slots) |*entry| if (entry.*) |*slot| {
        if (!(slot.hidden or slot.paused) or !slot.watch.done.load(.acquire)) continue;
        finish(io, slot);
        has_ended = true;
    };
    return has_ended;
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
    try std.testing.expect(isEndKey((try Event.parse("key down alt+f4")).key));
    for ([_][]const u8{ "key down f4", "key down alt+4", "key down ctrl+alt+f4", "key down alt+shift+f4" }) |other| try std.testing.expect(!isEndKey((try Event.parse(other)).key));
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
    // Without an environment for its programs they inherit this app's, get no QUBIX_EXAMPLE and can't report.
    var host: Host = .{ .emulator = .{ .framebuffer = undefined, .input = undefined } };
    var environment: Environment = .init();
    const program: Program = .{ .path = "/bin/sh", .argument = script, .example = "camera-zoom" };
    const slot = try start(io, &host, &environment, program, true, false);
    defer end(io, slot);
    try std.testing.expect(slot.isProgram(program));
    try std.testing.expect(!slot.isProgram(.{ .path = "/bin/sh", .argument = script, .example = "files-rename" }));
}

/// A folder with stand-ins for foreign programs, and a host that sends this app events and has a
/// frame on its display.
const Bench = if (!builtin.is_test) void else struct {
    const io = std.testing.io;

    directory: std.testing.TmpDir,
    folder_buffer: [std.fs.max_path_bytes]u8 = undefined,
    folder: []const u8 = "",
    framebuffer: std.Io.File,
    input: std.Io.File,
    writer: std.Io.File,
    host: Host,
    environment: Environment,

    fn init(self: *Bench) !void {
        // A program that kept the writing end would keep the host alive.
        const ends = try std.Io.Threaded.pipe2(.{ .CLOEXEC = true });
        self.* = .{
            .directory = std.testing.tmpDir(.{}),
            .framebuffer = undefined,
            .input = .{ .handle = ends[0], .flags = .{ .nonblocking = false } },
            .writer = .{ .handle = ends[1], .flags = .{ .nonblocking = false } },
            .host = undefined,
            .environment = .init(),
        };
        self.folder = self.folder_buffer[0..try self.directory.dir.realPathFile(io, ".", &self.folder_buffer)];
        self.framebuffer = try self.directory.dir.createFile(io, "frame", .{ .read = true });
        const picture: [preview_size]u8 = @splat(0x5A);
        try self.framebuffer.writePositionalAll(io, &picture, 0);
        self.host = .{ .emulator = .{ .framebuffer = self.framebuffer, .input = .{ .file = self.input } } };
        foreign_hold_ms = 150;
    }

    fn deinit(self: *Bench) void {
        endAll(io);
        foreign_hold_ms = events.hold_ms;
        self.framebuffer.close(io);
        self.input.close(io);
        self.writer.close(io);
        self.directory.cleanup();
    }

    /// Writes a script. The arguments run it with sh in the folder, as a foreign program.
    fn script(self: *Bench, name: []const u8, text: []const u8, arguments: *[1][]const u8) !Program {
        try self.directory.dir.writeFile(io, .{ .sub_path = name, .data = text });
        arguments.* = .{name};
        return .{ .path = "/bin/sh", .arguments = arguments, .folder = self.folder, .name = name, .foreign = true };
    }

    fn send(self: *Bench, lines: []const u8) !void {
        try self.writer.writeStreamingAll(io, lines);
    }

    fn run(self: *Bench, program: Program) !Outcome {
        return open(io, &self.host, &self.environment, program, true, null);
    }

    fn size(self: *Bench, name: []const u8) usize {
        var buffer: [4096]u8 = undefined;
        return (self.directory.dir.readFile(io, name, &buffer) catch return 0).len;
    }

    /// Waits until a script has written to a file.
    fn waitFor(self: *Bench, name: []const u8) !void {
        for (0..1000) |_| {
            if (self.size(name) > 0) return;
            try io.sleep(.fromMilliseconds(10), .awake);
        }
        return error.Timeout;
    }

    fn expectText(self: *Bench, name: []const u8, wanted: []const u8) !void {
        var buffer: [4096]u8 = undefined;
        try std.testing.expectEqualStrings(wanted, try self.directory.dir.readFile(io, name, &buffer));
    }

    /// Whether a script goes on writing to a file.
    fn grows(self: *Bench, name: []const u8) !bool {
        const before = self.size(name);
        try io.sleep(.fromMilliseconds(200), .awake);
        return self.size(name) != before;
    }

    /// Starts a program and waits for the script to say that it runs.
    fn begin(self: *Bench, program: Program, sign: []const u8) !*Slot {
        const slot = try start(io, &self.host, &self.environment, program, true, false);
        errdefer end(io, slot);
        try self.waitFor(sign);
        return slot;
    }

    fn inFront(self: *Bench, slot: *Slot) !Outcome {
        return front(io, &self.host, &self.environment, slot, true, null);
    }
};

/// A stand-in for an official app: it writes a beat until it is asked to end, and says so.
const beating =
    \\exec 2>/dev/null
    \\trap 'echo ended >> ended; exit 0' TERM
    \\while [ ! -e stop ]; do echo beat >> beats; sleep 0.02; done
    \\
;

test "a foreign program gets its arguments and its folder, and no pipe" {
    if (!can_pause) return error.SkipZigTest;
    var bench: Bench = undefined;
    try bench.init();
    defer bench.deinit();
    var arguments: [1][]const u8 = undefined;
    _ = try bench.script("app.sh", "{ pwd; cat; for word in \"$@\"; do echo \"[$word]\"; done; } > said\n", &arguments);
    const outcome = try bench.run(.{ .path = "/bin/sh", .arguments = &.{ "app.sh", "two words", "" }, .folder = bench.folder, .name = "app", .foreign = true });
    try std.testing.expectEqual(Leave.quit, outcome.leave);
    try std.testing.expectEqual(null, outcome.failure);
    try std.testing.expectEqual(0, list().len);
    var buffer: [std.fs.max_path_bytes + 32]u8 = undefined;
    try bench.expectText("said", try std.fmt.bufPrint(&buffer, "{s}\n[two words]\n[]\n", .{bench.folder}));
}

test "a foreign program that fails at once says how, and a kit app doesn't" {
    if (!can_pause) return error.SkipZigTest;
    var bench: Bench = undefined;
    try bench.init();
    defer bench.deinit();
    var arguments: [1][]const u8 = undefined;
    try std.testing.expectEqual(Failure{ .exit = 3 }, (try bench.run(try bench.script("exit.sh", "exit 3\n", &arguments))).failure.?);
    try std.testing.expectEqual(Failure{ .signal = 9 }, (try bench.run(try bench.script("crash.sh", "kill -9 $$\n", &arguments))).failure.?);
    var program = try bench.script("exit.sh", "exit 3\n", &arguments);
    program.foreign = false;
    try std.testing.expectEqual(null, (try bench.run(program)).failure);
    // One that ran for a while has shown what it had to say.
    const slot = try bench.begin(try bench.script("late.sh", "echo runs > late\nexit 3\n", &arguments), "late");
    slot.started_ms -= failed_ms + 1;
    try std.testing.expectEqual(null, (try bench.inFront(slot)).failure);
}

test "holding Esc ends a foreign program with all it runs, and a tap leaves it alone" {
    if (!can_pause) return error.SkipZigTest;
    var bench: Bench = undefined;
    try bench.init();
    defer bench.deinit();
    var arguments: [1][]const u8 = undefined;
    // Taps, and a hold with a modifier. The program ends by itself after them.
    try bench.send("key down esc\nkey up esc\nkey down tab\nkey up tab\nkey down fn+esc\n");
    var slot = try bench.begin(try bench.script("app.sh", beating, &arguments), "beats");
    try bench.directory.dir.writeFile(Bench.io, .{ .sub_path = "stop", .data = "" });
    try std.testing.expectEqual(Leave.quit, (try bench.inFront(slot)).leave);
    try std.testing.expectEqual(0, bench.size("ended"));
    try bench.directory.dir.deleteFile(Bench.io, "stop");

    slot = try bench.begin(try bench.script("app.sh", beating, &arguments), "beats");
    const id = slot.id;
    try bench.send("key down esc\n");
    const outcome = try bench.inFront(slot);
    try std.testing.expectEqual(Leave.home, outcome.leave);
    try std.testing.expectEqual(id, outcome.id);
    try std.testing.expectEqual(null, outcome.failure);
    try bench.expectText("ended", "ended\n");
    try std.testing.expectEqual(0, list().len);

    // One that doesn't listen is killed, together with the program it runs.
    slot = try bench.begin(try bench.script("deaf.sh", "exec 2>/dev/null\ntrap '' TERM\nwhile :; do echo beat >> inner; sleep 0.02; done &\nwhile :; do sleep 0.02; done\n", &arguments), "inner");
    try bench.send("key down esc\n");
    try std.testing.expectEqual(Leave.home, (try bench.inFront(slot)).leave);
    try std.testing.expect(!try bench.grows("inner"));
}

test "holding Tab pauses a foreign program, and opening it again goes on where it was" {
    if (!can_pause) return error.SkipZigTest;
    var bench: Bench = undefined;
    try bench.init();
    defer bench.deinit();
    var arguments: [1][]const u8 = undefined;
    const program = try bench.script("app.sh", beating, &arguments);
    const slot = try bench.begin(program, "beats");
    const id = slot.id;
    try bench.send("key down tab\n");
    try std.testing.expectEqual(Outcome{ .leave = .lock, .id = id }, try bench.inFront(slot));
    try std.testing.expect(!try bench.grows("beats"));
    const kept = list()[0];
    try std.testing.expect(kept.foreign);
    try std.testing.expectEqualStrings("app.sh", kept.name.?);
    try std.testing.expectEqual(0x5A, kept.preview.?[preview_size - 1]);
    // Unlocked. It takes a moment to see that it should stop.
    try bench.directory.dir.writeFile(Bench.io, .{ .sub_path = "stop", .data = "" });
    try std.testing.expectEqual(Outcome{ .leave = .quit, .id = id }, try bench.run(program));
    try std.testing.expectEqual(0, bench.size("ended"));
}

test "a warning comes with the charge and the charger that it is about, in one write" {
    const io = std.testing.io;
    var directory = std.testing.tmpDir(.{});
    defer directory.cleanup();
    // A file in place of the pipe, so that a line that is missing fails and doesn't wait.
    const file = try directory.dir.createFile(io, "told", .{ .read = true });
    defer file.close(io);
    const Heard = struct {
        var read: usize = 0;
        var buffer: [512]u8 = undefined;

        fn next(from: std.Io.File) ![]const u8 {
            const length = try from.readPositionalAll(io, &buffer, 0);
            defer read = length;
            return buffer[read..length];
        }
    };
    Heard.read = 0;
    slots[0] = .{ .id = 1, .watch = .{ .child = undefined }, .pipe = file, .gets_events = false, .own_group = false };
    defer slots[0] = null;
    const slot = &slots[0].?;
    var told: Told = .{};
    // The first line says everything, also that nothing is wrong.
    tellBattery(io, slot, .{ .battery = 21 }, .none, &told);
    try std.testing.expectEqualStrings("battery 21\ncharging off\nplugged off\n", try Heard.next(file));
    tellBattery(io, slot, .{ .battery = 20 }, .{ .reminder = 20 }, &told);
    try std.testing.expectEqualStrings("battery 20\nlow_battery reminder 20\n", try Heard.next(file));
    tellBattery(io, slot, .{ .battery = 3 }, .{ .count = 15 }, &told);
    try std.testing.expectEqualStrings("battery 3\nlow_battery count 15\n", try Heard.next(file));
    // Nothing is said twice, and another part of the state is no news.
    tellBattery(io, slot, .{ .battery = 3, .wifi = 2 }, .{ .count = 15 }, &told);
    tellBattery(io, slot, .{ .battery = 3, .charging = true, .plugged = true }, .none, &told);
    try std.testing.expectEqualStrings("plugged on\ncharging on\nlow_battery none\n", try Heard.next(file));
    tellBattery(io, slot, .{ .battery = 3, .battery_unknown = true, .charging = true, .plugged = true }, .none, &told);
    try std.testing.expectEqualStrings("battery unknown\n", try Heard.next(file));
    // The charger goes after the current, and the new charge is told while it is still there.
    tellBattery(io, slot, .{ .battery = 4 }, .none, &told);
    try std.testing.expectEqualStrings("battery 4\ncharging off\nplugged off\n", try Heard.next(file));
    // In the emulator the charge comes with the other lines of the host.
    slot.gets_events = true;
    tellBattery(io, slot, .{ .battery = 4 }, .low, &told);
    try std.testing.expectEqualStrings("low_battery low\n", try Heard.next(file));
}

test "a kit app in front hears of a low battery, and leaves the front when the count is over" {
    if (!can_pause) return error.SkipZigTest;
    var bench: Bench = undefined;
    try bench.init();
    defer bench.deinit();
    var arguments: [1][]const u8 = undefined;
    var program = try bench.script("app.sh",
        \\echo ready > ready
        \\while read -r line; do
        \\  case "$line" in low_battery*|focus*) echo "$line" >> heard;; esac
        \\done
        \\
    , &arguments);
    program.foreign = false;
    const slot = try bench.begin(program, "ready");
    const id = slot.id;
    var controls: DeviceControls = .{ .io = Bench.io, .processes = "/nowhere" };
    // Enter closes the reminder, and the rest comes in its order.
    try bench.send("battery 15\nkey down enter\nkey up enter\nbattery 14\nbattery 4\nbattery 3\n");
    const Later = struct {
        /// The count that the app shows began long ago.
        fn empty(running: *Bench, watch: *@FieldType(DeviceControls, "battery")) void {
            var buffer: [4096]u8 = undefined;
            for (0..1000) |_| {
                const heard = running.directory.dir.readFile(Bench.io, "heard", &buffer) catch "";
                if (std.mem.indexOf(u8, heard, "count") != null) break;
                Bench.io.sleep(.fromMilliseconds(10), .awake) catch {};
            }
            @atomicStore(i64, &watch.counts_from, 0, .seq_cst);
        }
    };
    const thread = try std.Thread.spawn(.{}, Later.empty, .{ &bench, &controls.battery });
    defer thread.join();
    const outcome = try front(Bench.io, &bench.host, &bench.environment, slot, true, &controls);
    try std.testing.expectEqual(Outcome{ .leave = .battery, .id = id }, outcome);
    try std.testing.expect(controls.battery.isOver() and slot.paused);
    // It was paused before it read the last lines.
    try std.testing.expect(endProgram(Bench.io, id));
    try bench.expectText("heard", "low_battery reminder 15\nlow_battery none\nlow_battery low\nlow_battery count 15\nlow_battery count 0\nfocus off\n");
}

test "where tick events are the clock, the count goes on in front of a program as on Home, and real time doesn't" {
    if (!can_pause) return error.SkipZigTest;
    var bench: Bench = undefined;
    try bench.init();
    defer bench.deinit();
    var arguments: [1][]const u8 = undefined;
    var program = try bench.script("app.sh", "echo ready > ready\nwhile read -r line; do :; done\n", &arguments);
    program.foreign = false;
    const slot = try bench.begin(program, "ready");
    var controls: DeviceControls = .{ .io = Bench.io, .processes = "/nowhere" };
    // 10 seconds went by on Home.
    bench.environment.manual_ms = 0;
    bench.environment.apply(.{ .battery = 3 });
    _ = controls.followBattery(bench.environment.status, bench.environment.now(Bench.io));
    bench.environment.apply(.{ .tick = 10_000 });
    try bench.send("tick 4000\nkey down fn+tab\n");
    try std.testing.expectEqual(Leave.switcher, (try front(Bench.io, &bench.host, &bench.environment, slot, true, &controls)).leave);
    try std.testing.expectEqual(events.LowBattery{ .count = 1 }, controls.followBattery(bench.environment.status, bench.environment.now(Bench.io)));
    try bench.send("key up fn+tab\ntick 1000\n");
    try std.testing.expectEqual(Leave.battery, (try open(Bench.io, &bench.host, &bench.environment, program, true, &controls)).leave);
    try std.testing.expectEqual(15_000, bench.environment.manual_ms.?);
}

test "the count of an empty battery takes a foreign program out of the front at once, and a warning doesn't" {
    if (!can_pause) return error.SkipZigTest;
    var bench: Bench = undefined;
    try bench.init();
    defer bench.deinit();
    var arguments: [1][]const u8 = undefined;
    const program = try bench.script("app.sh", beating, &arguments);
    const slot = try bench.begin(program, "beats");
    const id = slot.id;
    var controls: DeviceControls = .{ .io = Bench.io, .processes = "/nowhere" };
    // The Enter is the program's own: the reminder waits for Home.
    bench.environment.status.battery = 15;
    try bench.send("key down enter\nkey up enter\nkey down fn+tab\n");
    try std.testing.expectEqual(Leave.switcher, (try front(Bench.io, &bench.host, &bench.environment, slot, true, &controls)).leave);
    try std.testing.expectEqual(events.LowBattery{ .reminder = 15 }, controls.battery.warning);

    bench.environment.status.battery = 3;
    const outcome = try open(Bench.io, &bench.host, &bench.environment, program, true, &controls);
    try std.testing.expectEqual(Outcome{ .leave = .battery, .id = id }, outcome);
    try std.testing.expect(controls.battery.warning == .count and controls.battery.warning.count > 0);
    try std.testing.expect(!try bench.grows("beats"));
}

test "Fn+Tab pauses a foreign program, and it ends before another one opens" {
    if (!can_pause) return error.SkipZigTest;
    var bench: Bench = undefined;
    try bench.init();
    defer bench.deinit();
    var arguments: [1][]const u8 = undefined;
    const slot = try bench.begin(try bench.script("app.sh", beating, &arguments), "beats");
    try bench.send("key down fn+tab\n");
    try std.testing.expectEqual(Leave.switcher, (try bench.inFront(slot)).leave);
    try std.testing.expect(!try bench.grows("beats"));
    try std.testing.expectEqual(1, list().len);
    // Any other program, foreign or not, starts after it has ended.
    var other = try bench.script("other.sh", "cat ended > seen\n", &arguments);
    other.foreign = false;
    try std.testing.expectEqual(Leave.quit, (try bench.run(other)).leave);
    try bench.expectText("seen", "ended\n");
    try std.testing.expectEqual(0, list().len);
}

test "Alt+F4 lets a program save, and kills a frozen one with all it runs" {
    if (!can_pause) return error.SkipZigTest;
    var bench: Bench = undefined;
    try bench.init();
    defer bench.deinit();
    var arguments: [1][]const u8 = undefined;
    // A healthy one hears that it leaves, and has the time to save.
    const saving = "cd \"$(dirname \"$0\")\" || exit 1\necho up > up\nwhile read -r line; do echo \"$line\" >> heard; done\nsleep 0.2\necho saved > saved\n";
    // One that has frozen reads nothing, and neither does what it runs.
    const frozen = "cd \"$(dirname \"$0\")\" || exit 1\nexec 2>/dev/null\ntrap '' TERM\nwhile :; do echo beat >> inner; sleep 0.02; done &\nwhile :; do sleep 0.02; done\n";
    var path_buffer: [std.fs.max_path_bytes]u8 = undefined;
    for ([_]struct { []const u8, []const u8, []const u8 }{ .{ "saving", saving, "up" }, .{ "frozen", frozen, "inner" } }) |case| {
        try bench.directory.dir.writeFile(Bench.io, .{ .sub_path = case[0], .data = case[1] });
        const path = try std.fmt.bufPrint(&path_buffer, "{s}/{s}", .{ bench.folder, case[0] });
        const slot = try bench.begin(.{ .path = "/bin/sh", .argument = path }, case[2]);
        const id = slot.id;
        // The key held before it, and its own release, do nothing.
        try bench.send("key up alt+f4\nkey down alt+f4\n");
        try std.testing.expectEqual(Outcome{ .leave = .quit, .id = id }, try bench.inFront(slot));
        try std.testing.expectEqual(0, list().len);
    }
    var heard: [256]u8 = undefined;
    const text = try bench.directory.dir.readFile(Bench.io, "heard", &heard);
    try std.testing.expect(std.mem.endsWith(u8, text, "focus off\n"));
    try std.testing.expectEqual(null, std.mem.indexOf(u8, text, "f4"));
    try bench.expectText("saved", "saved\n");
    try std.testing.expect(!try bench.grows("inner"));

    // An official app too.
    const slot = try bench.begin(try bench.script("deaf.sh", "exec 2>/dev/null\ntrap '' TERM\nwhile :; do echo beat >> other; sleep 0.02; done &\nwhile :; do sleep 0.02; done\n", &arguments), "other");
    try bench.send("key down alt+f4\n");
    try std.testing.expectEqual(Leave.quit, (try bench.inFront(slot)).leave);
    try std.testing.expect(!try bench.grows("other"));
}

test "when the host goes, the program in front still has the time to save" {
    if (!can_pause) return error.SkipZigTest;
    const io = std.testing.io;
    var bench: Bench = undefined;
    try bench.init();
    defer bench.deinit();
    const saving = "cd \"$(dirname \"$0\")\" || exit 1\necho up > up\nwhile read -r line; do echo \"$line\" >> heard; done\nsleep 0.3\necho saved > saved\n";
    try bench.directory.dir.writeFile(io, .{ .sub_path = "saving", .data = saving });
    var path_buffer: [std.fs.max_path_bytes]u8 = undefined;
    const slot = try bench.begin(.{ .path = "/bin/sh", .argument = try std.fmt.bufPrint(&path_buffer, "{s}/saving", .{bench.folder}) }, "up");
    // The emulator closes its end. The writer is only replaced, for deinit.
    bench.writer.close(io);
    bench.writer = try bench.directory.dir.createFile(io, "unused", .{});
    try std.testing.expectError(error.EndOfStream, bench.inFront(slot));
    endAll(io);
    try bench.expectText("saved", "saved\n");
}

test "when the host goes, the program in front may still draw, and one behind it may not" {
    if (!can_pause) return error.SkipZigTest;
    const io = std.testing.io;
    var bench: Bench = undefined;
    try bench.init();
    defer bench.deinit();
    const listening = "cd \"$(dirname \"$0\")\" || exit 1\necho up > \"$1.up\"\nwhile read -r line; do echo \"$line\" >> \"$1.heard\"; done\n";
    try bench.directory.dir.writeFile(io, .{ .sub_path = "listening", .data = listening });
    var path_buffer: [std.fs.max_path_bytes]u8 = undefined;
    const path = try std.fmt.bufPrint(&path_buffer, "{s}/listening", .{bench.folder});
    // One that works on in the background, one that is paused, and one in front.
    for ([_][]const u8{ "hidden", "paused" }) |name| {
        var up: [16]u8 = undefined;
        const slot = try bench.begin(.{ .path = "/bin/sh", .argument = path, .arguments = &.{name}, .name = name, .background = name[0] == 'h' }, try std.fmt.bufPrint(&up, "{s}.up", .{name}));
        try bench.send("key down fn+tab\n");
        try std.testing.expectEqual(Leave.switcher, (try bench.inFront(slot)).leave);
    }
    const slot = try bench.begin(.{ .path = "/bin/sh", .argument = path, .arguments = &.{"front"}, .name = "front" }, "front.up");
    try bench.send("key down a\nsync\n");
    bench.writer.close(io);
    bench.writer = try bench.directory.dir.createFile(io, "unused", .{});
    try std.testing.expectError(error.EndOfStream, bench.inFront(slot));
    endAll(io);
    for ([_][]const u8{ "hidden", "paused", "front" }, [_][]const u8{ "focus off\n", "focus off\n", "key down a\nsync\n" }) |name, last| {
        var file: [16]u8 = undefined;
        var heard: [4096]u8 = undefined;
        const text = try bench.directory.dir.readFile(io, try std.fmt.bufPrint(&file, "{s}.heard", .{name}), &heard);
        try std.testing.expect(std.mem.endsWith(u8, text, last));
    }
}

test "a program in front hears its keys come up, also under the name of a system key, and no key of another program" {
    if (!can_pause) return error.SkipZigTest;
    var bench: Bench = undefined;
    try bench.init();
    defer bench.deinit();
    var arguments: [1][]const u8 = undefined;
    var program = try bench.script("keys.sh", "echo up > up; while read -r line; do case $line in key*) echo \"$line\" >> heard;; esac; done\n", &arguments);
    program.foreign = false;
    const slot = try bench.begin(program, "up");
    // Fn goes down while A and Ctrl+D are held, and comes up while the volume key is.
    try bench.send("key down a\nkey up mute\nkey down ctrl+d\nkey up louder\nkey down quieter\nkey up s\nkey down up\nkey down fn+tab\n");
    try std.testing.expectEqual(Leave.switcher, (try bench.inFront(slot)).leave);
    // Up is still down when the program comes back, and Left went down in between. Neither ends F or Z.
    proceed(Bench.io, &bench.host, &bench.environment, slot);
    _ = try bench.host.emulator.read("key down left");
    try bench.send("key down f\nkey down z\nkey up up\nkey up left\nkey repeat f\nkey up f\nkey up left\nkey down fn+tab\n");
    try std.testing.expectEqual(Leave.switcher, (try bench.inFront(slot)).leave);
    // It ends when it has read all.
    endAll(Bench.io);
    try bench.expectText("heard", "key down a\nkey up a\nkey down ctrl+d\nkey up ctrl+d\nkey down up\n" ++
        "key down f\nkey down z\nkey repeat f\nkey up f\nkey up z\n");
}

test "a program that takes the volume keys gets Alt+F4 too" {
    if (!can_pause) return error.SkipZigTest;
    var bench: Bench = undefined;
    try bench.init();
    defer bench.deinit();
    const script = "cd \"$(dirname \"$0\")\" || exit 1\nwhile read -r line; do case $line in *f4) echo \"$line\" > heard; exit;; esac; done\n";
    try bench.directory.dir.writeFile(Bench.io, .{ .sub_path = "keyboard", .data = script });
    var path_buffer: [std.fs.max_path_bytes]u8 = undefined;
    try bench.send("key down alt+f4\n");
    const path = try std.fmt.bufPrint(&path_buffer, "{s}/keyboard", .{bench.folder});
    try std.testing.expectEqual(Leave.quit, (try bench.run(.{ .path = "/bin/sh", .argument = path, .takes_volume = true })).leave);
    try bench.expectText("heard", "key down alt+f4\n");
}

test "a named program is open beside another with the same path" {
    if (!can_pause) return error.SkipZigTest;
    var bench: Bench = undefined;
    try bench.init();
    defer bench.deinit();
    // As the shell in Terminal, and the command of an app there. Both read their lines to the end.
    try bench.directory.dir.writeFile(Bench.io, .{ .sub_path = "shell.sh", .data = "while read -r line; do :; done\n" });
    try bench.directory.dir.writeFile(Bench.io, .{ .sub_path = "app.sh", .data = "exit 0\n" });
    var buffers: [2][std.fs.max_path_bytes]u8 = undefined;
    const shell = try start(Bench.io, &bench.host, &bench.environment, .{ .path = "/bin/sh", .argument = try std.fmt.bufPrint(&buffers[0], "{s}/shell.sh", .{bench.folder}) }, true, false);
    _ = try bench.run(.{ .path = "/bin/sh", .argument = try std.fmt.bufPrint(&buffers[1], "{s}/app.sh", .{bench.folder}), .name = "app" });
    try std.testing.expectEqual(1, list().len);
    try std.testing.expectEqual(shell.id, list()[0].id);
}

test "a program that practises has variables of its own, and ends with its lesson" {
    if (!can_pause) return error.SkipZigTest;
    const io = std.testing.io;
    var bench: Bench = undefined;
    try bench.init();
    defer bench.deinit();
    var map: std.process.Environ.Map = .init(std.testing.allocator);
    defer map.deinit();
    // As someone who tries the real hardware in the emulator.
    try map.put("QUBIX_HARDWARE", "real");
    try map.put("QUBIX_HOME", "/home/ada");
    bench.host.emulator.environment = &map;
    const script = "cd \"$(dirname \"$0\")\" || exit 1\necho \"$QUBIX_HARDWARE $QUBIX_HOME $QUBIX_GPS\" >> said\nwhile read -r line; do :; done\n";
    try bench.directory.dir.writeFile(io, .{ .sub_path = "gps", .data = script });
    var path_buffer: [std.fs.max_path_bytes]u8 = undefined;
    const path = try std.fmt.bufPrint(&path_buffer, "{s}/gps", .{bench.folder});
    const plain: Program = .{ .path = "/bin/sh", .argument = path };
    var practising = plain;
    practising.practice = &.{ .{ .name = "QUBIX_HOME", .value = "/practice" }, .{ .name = "QUBIX_GPS", .value = "walk" }, .{ .name = "QUBIX_HARDWARE", .value = "real" } };
    practising.lesson = 1;

    const real = try bench.begin(plain, "said");
    try bench.expectText("said", "real /home/ada \n");
    try bench.directory.dir.deleteFile(io, "said");
    const practice = try bench.begin(practising, "said");
    try bench.expectText("said", "none /practice walk\n");
    // The next program gets what it got before.
    try std.testing.expectEqualStrings("real", map.get("QUBIX_HARDWARE").?);
    try std.testing.expectEqualStrings("/home/ada", map.get("QUBIX_HOME").?);
    try std.testing.expectEqual(null, map.get("QUBIX_GPS"));
    // Both are open, and neither stands in for the other.
    try std.testing.expect(practice.isProgram(practising) and !practice.isProgram(plain));
    try std.testing.expect(real.isProgram(plain) and !real.isProgram(practising));
    try std.testing.expect(!list()[0].practises and list()[1].practises);

    // During its lesson another app opens beside it. The next lesson, and an app after all of them,
    // end it.
    try std.testing.expectEqual(null, endPractice(io, 1));
    const id = practice.id;
    try std.testing.expectEqual(id, endPractice(io, 2).?);
    try std.testing.expectEqual(1, list().len);
    _ = try bench.begin(practising, "said");
    try std.testing.expect(endPractice(io, null) != null);
    try std.testing.expectEqual(real.id, list()[0].id);

    // Without an environment to change it can't practise, and never runs for real instead.
    bench.host.emulator.environment = null;
    try std.testing.expectError(error.NoPractice, bench.begin(practising, "said"));
}

test "on Linux no program opens without its own environment, and the next try opens it" {
    if (!can_pause) return error.SkipZigTest;
    const io = Bench.io;
    var bench: Bench = undefined;
    try bench.init();
    defer bench.deinit();
    var arguments: [1][]const u8 = undefined;
    for (0..max_open) |_| _ = try bench.begin(try bench.script("app.sh", beating, &arguments), "beats");
    var environment: std.process.Environ.Map = .init(std.testing.allocator);
    defer environment.deinit();
    try environment.put("PATH", "/usr/bin:/bin");
    var memory: std.testing.FailingAllocator = .init(std.testing.allocator, .{ .fail_index = 0 });
    var host: Host = .{ .linux = .{
        .framebuffer = .{ .file = bench.framebuffer, .stride = canvases.width * 2 },
        .input = .{ .file = bench.input },
        .decoder = .{ .layout = .device },
        .zone = .utc,
        .gpa = memory.allocator(),
        .environment = &environment,
    } };
    defer if (host.linux.child_environment) |*map| map.deinit();
    var own_arguments: [1][]const u8 = undefined;
    var program = try bench.script("own.sh", "printenv QUBIX_CONTROL > told; read -r line; echo \"$line\" >> told; exec sleep 20\n", &own_arguments);
    program.foreign = false;
    for (0..2) |_| {
        try std.testing.expectError(error.OutOfMemory, start(io, &host, &bench.environment, program, true, false));
        try std.testing.expectEqual(max_open, list().len);
    }
    memory.fail_index = std.math.maxInt(usize);
    const slot = try start(io, &host, &bench.environment, program, true, false);
    // It hears from this program, and knows from whom.
    try std.testing.expect(slot.pipe != null);
    passEvent(io, slot, .{ .focus = false });
    var buffer: [100]u8 = undefined;
    var expected: [100]u8 = undefined;
    const wanted = try std.fmt.bufPrint(&expected, "{d}\n", .{if (@import("builtin").os.tag == .linux) std.os.linux.getpid() else std.c.getpid()});
    for (0..2000) |_| {
        const told = bench.directory.dir.readFile(io, "told", &buffer) catch "";
        if (std.mem.count(u8, told, "\n") == 2) break;
        try io.sleep(.fromMilliseconds(5), .awake);
    }
    const told = try bench.directory.dir.readFile(io, "told", &buffer);
    try std.testing.expect(std.mem.startsWith(u8, told, wanted));
    end(io, slot);
}

test "on Linux a foreign program finds its picture again after the lock screen drew over it" {
    if (!can_pause) return error.SkipZigTest;
    var bench: Bench = undefined;
    try bench.init();
    defer bench.deinit();
    var arguments: [1][]const u8 = undefined;
    const slot = try bench.begin(try bench.script("app.sh", beating, &arguments), "beats");
    var host: Host = .{ .linux = .{
        .framebuffer = .{ .file = bench.framebuffer, .stride = canvases.width * 2 },
        .input = .{ .file = bench.input },
        .decoder = .{ .layout = .device },
        .zone = .utc,
    } };
    pause(Bench.io, &host, slot, false);
    const other: [preview_size]u8 = @splat(0x11);
    try bench.framebuffer.writePositionalAll(Bench.io, &other, 0);
    proceed(Bench.io, &host, &bench.environment, slot);
    var shown: [preview_size]u8 = undefined;
    _ = try bench.framebuffer.readPositionalAll(Bench.io, &shown, 0);
    try std.testing.expect(std.mem.allEqual(u8, &shown, 0x5A));
    try std.testing.expect(try bench.grows("beats"));
}

test "a program that is paused has a new stay in front when it comes back, and one that works in the background goes on with its own" {
    if (!can_pause) return error.SkipZigTest;
    const io = Bench.io;
    var bench: Bench = undefined;
    try bench.init();
    defer bench.deinit();
    var environment: std.process.Environ.Map = .init(std.testing.allocator);
    defer environment.deinit();
    try environment.put("XDG_RUNTIME_DIR", bench.folder);
    try stays.begin(io, &environment);
    defer stays.finish(io);
    var arguments: [1][]const u8 = undefined;
    const slot = try bench.begin(try bench.script("app.sh", beating, &arguments), "beats");
    for ([_]bool{ false, false, true }, [_]u64{ 1, 2, 2 }) |is_background, number| {
        slot.background = is_background;
        pause(io, &bench.host, slot, false);
        try std.testing.expectEqual(number, stays.Stay.now(io, &environment).number);
        proceed(io, &bench.host, &bench.environment, slot);
        try std.testing.expectEqual(number, stays.Stay.now(io, &environment).number);
    }
}

test "behind the count of Turn Off no picture of a program is taken or put back, and a foreign one gets its own afterwards" {
    if (!can_pause) return error.SkipZigTest;
    const io = Bench.io;
    var bench: Bench = undefined;
    try bench.init();
    defer bench.deinit();
    var arguments: [1][]const u8 = undefined;
    const slot = try bench.begin(try bench.script("app.sh", beating, &arguments), "beats");
    var host: Host = .{ .linux = .{
        .framebuffer = .{ .file = bench.framebuffer, .stride = canvases.width * 2 },
        .input = .{ .file = bench.input },
        .decoder = .{ .layout = .device },
        .zone = .utc,
    } };
    const number: [preview_size]u8 = @splat(0x11);
    var shown: [preview_size]u8 = undefined;
    // The count opens the display for itself.
    const count = try bench.directory.dir.openFile(io, "frame", .{ .mode = .read_write });
    defer count.close(io);
    try std.testing.expect(try count.tryLock(io, .exclusive));
    // It came before anything was kept: there is no picture rather than one of the count.
    pause(io, &host, slot, false);
    try std.testing.expect(!slot.has_preview);
    proceed(io, &host, &bench.environment, slot);
    count.unlock(io);
    pause(io, &host, slot, false);
    try std.testing.expect(slot.has_preview);

    try std.testing.expect(try count.tryLock(io, .exclusive));
    try count.writePositionalAll(io, &number, 0);
    for ([_]bool{ false, true }) |is_foreign| {
        slot.foreign = is_foreign;
        proceed(io, &host, &bench.environment, slot);
        // A kit app draws by itself, and a late picture would hide what it has drawn.
        try std.testing.expectEqual(is_foreign, slot.wants_frame);
        // It leaves again while the count is still there, and keeps the picture from before.
        pause(io, &host, slot, false);
        try std.testing.expect(slot.has_preview);
    }
    proceed(io, &host, &bench.environment, slot);
    _ = try bench.framebuffer.readPositionalAll(io, &shown, 0);
    try std.testing.expect(std.mem.allEqual(u8, &shown, 0x11));
    count.unlock(io);
    restoreScreen(io, &host, slot);
    _ = try bench.framebuffer.readPositionalAll(io, &shown, 0);
    try std.testing.expect(std.mem.allEqual(u8, &shown, 0x5A) and !slot.wants_frame);
}

/// Fills the pipe of a program that reads nothing, and then some.
fn flood(io: std.Io, slot: *Slot) !void {
    const event = try Event.parse("key repeat x");
    for (0..200_000) |_| {
        passLines(io, slot, "key repeat x\n", event);
        if (waitings[indexOf(slot)].count > 0) return;
    }
    return error.NeverFull;
}

test "a program that reads nothing keeps nobody waiting, can be left and closed, and hears all in order when it reads again" {
    if (!can_pause) return error.SkipZigTest;
    const io = Bench.io;
    var bench: Bench = undefined;
    try bench.init();
    defer bench.deinit();
    var arguments: [1][]const u8 = undefined;
    var program = try bench.script("busy.sh", "echo up > up; while [ ! -e go ]; do sleep 0.05; done; grep -v 'key repeat' > heard; echo done > done\n", &arguments);
    program.foreign = false;
    program.background = true;
    for ([_]bool{ true, false }) |reads_again| {
        bench.directory.dir.deleteFile(io, "up") catch {};
        const slot = try bench.begin(program, "up");
        const id = slot.id;
        const before = std.Io.Clock.awake.now(io).toMilliseconds();
        passLines(io, slot, "key down x\n", try Event.parse("key down x"));
        try flood(io, slot);
        for (0..1000) |_| passLines(io, slot, "key repeat x\n", try Event.parse("key repeat x"));
        try std.testing.expectEqual(1, waitings[indexOf(slot)].count);
        passLines(io, slot, "key up x\n", try Event.parse("key up x"));
        try bench.send("key down fn+tab\n");
        try std.testing.expectEqual(Leave.switcher, (try bench.inFront(slot)).leave);
        // The time goes on for it in the background, in one line.
        for (0..1000) |_| share(io, &bench.host, .{ .tick = 10 }, false);
        try std.testing.expect(std.Io.Clock.awake.now(io).toMilliseconds() - before < 5000);
        if (reads_again) {
            proceed(io, &bench.host, &bench.environment, slot);
            try bench.directory.dir.writeFile(io, .{ .sub_path = "go", .data = "" });
            ask(io, slot);
            var waited: i64 = 0;
            awaitEnd(io, slot, &waited, 60_000);
            var buffer: [4096]u8 = undefined;
            const heard = try bench.directory.dir.readFile(io, "heard", &buffer);
            const first = "key down x\nkey up x\nfocus off\ntick 10000\n";
            const from = std.mem.indexOf(u8, heard, "key down") orelse return error.NoPress;
            try std.testing.expectStringStartsWith(heard[from..], first);
            try std.testing.expect(std.mem.endsWith(u8, heard, "focus on\nfocus off\n"));
            try bench.directory.dir.deleteFile(io, "go");
        } else {
            const asked = std.Io.Clock.awake.now(io).toMilliseconds();
            try std.testing.expect(endProgram(io, id));
            try std.testing.expect(std.Io.Clock.awake.now(io).toMilliseconds() - asked < 5 * quit_ms);
            try std.testing.expectEqual(0, list().len);
        }
    }
}

test "what waits for a program has a limit, and loses no release and no last state" {
    var waiting: Waiting = .{};
    const Give = struct {
        fn all(to: *Waiting, line: []const u8) !void {
            const event = try Event.parse(line);
            if (event == .key and !to.takes(event.key)) return;
            var buffer: [64]u8 = undefined;
            to.add(try std.fmt.bufPrint(&buffer, "{s}\n", .{line}), event);
        }

        fn count(of: *const Waiting, line: []const u8) usize {
            var found: usize = 0;
            for (of.lines[0..of.count]) |*each| found += @intFromBool(std.mem.eql(u8, std.mem.trimEnd(u8, each.textOf(), "\n"), line));
            return found;
        }
    };
    try Give.all(&waiting, "key down x");
    for (0..200) |index| {
        try Give.all(&waiting, "key down a");
        try Give.all(&waiting, "key up a");
        var buffer: [32]u8 = undefined;
        try Give.all(&waiting, try std.fmt.bufPrint(&buffer, "uptime {d}", .{index}));
        try Give.all(&waiting, "wifi 3");
    }
    try Give.all(&waiting, "key up x");
    try Give.all(&waiting, "focus off");
    try std.testing.expect(waiting.count < Waiting.room);
    // Each press that is there has its release.
    try std.testing.expectEqual(Give.count(&waiting, "key down a"), Give.count(&waiting, "key up a"));
    try std.testing.expectEqual(1, Give.count(&waiting, "key up x"));
    try std.testing.expectEqual(1, Give.count(&waiting, "uptime 199"));
    try std.testing.expectEqual(1, Give.count(&waiting, "wifi 3"));
    try std.testing.expectEqualStrings("focus off\n", waiting.lines[waiting.count - 1].textOf());
}

test "no other program ends for one that can't start, and a path stays whole when its program ends for the new one" {
    if (!can_pause) return error.SkipZigTest;
    const io = Bench.io;
    var bench: Bench = undefined;
    try bench.init();
    defer bench.deinit();
    var names: [max_open][1]u8 = undefined;
    for (&names, 0..) |*name, index| {
        name[0] = '1' + @as(u8, @intCast(index));
        var arguments: [1][]const u8 = undefined;
        var program = try bench.script(name, "echo up > \"$0.up\"; while read -r line; do :; done\n", &arguments);
        program.foreign = false;
        var sign: [8]u8 = undefined;
        const slot = try bench.begin(program, try std.fmt.bufPrint(&sign, "{s}.up", .{name}));
        uses += 1;
        slot.used = uses;
    }
    var path_buffer: [std.fs.max_path_bytes]u8 = undefined;
    try bench.directory.dir.writeFile(io, .{ .sub_path = "plain", .data = "no program\n" });
    const plain = try std.fmt.bufPrint(&path_buffer, "{s}/plain", .{bench.folder});
    try std.testing.expectError(error.AccessDenied, bench.run(.{ .path = plain }));
    try std.testing.expectError(error.FileNotFound, bench.run(.{ .path = "/no/such/program" }));
    try std.testing.expectError(error.NotAFile, bench.run(.{ .path = bench.folder }));
    try std.testing.expectEqual(max_open, list().len);
    // Linux sees only at the start that what runs it isn't there.
    try bench.directory.dir.writeFile(io, .{ .sub_path = "broken", .data = "#!/no/such/program\n", .flags = .{ .permissions = .fromMode(0o755) } });
    var broken_buffer: [std.fs.max_path_bytes]u8 = undefined;
    const broken = try std.fmt.bufPrint(&broken_buffer, "{s}/broken", .{bench.folder});
    for ([_]bool{ false, true }) |is_foreign| try std.testing.expectError(error.FileNotFound, bench.run(.{ .path = broken, .foreign = is_foreign }));
    // Each of the eight is still there and comes to the front.
    try std.testing.expectEqual(max_open, list().len);
    for (&names, 1..) |*name, count| {
        const kept = list()[count - 1];
        try std.testing.expectEqualStrings(name, kept.name.?);
        try bench.send("key down fn+tab\n");
        try std.testing.expectEqual(Outcome{ .leave = .switcher, .id = kept.id }, try bench.run(.{ .path = "/bin/sh", .name = name }));
    }
    // The path is that of the program used longest ago, whose place this one gets.
    const outcome = try bench.run(.{ .path = list()[0].path, .arguments = &.{ "-c", "exit 0" }, .name = "new", .foreign = true });
    try std.testing.expectEqual(Leave.quit, outcome.leave);
    try std.testing.expectEqual(max_open - 1, list().len);
}

test "an open app and a paused foreign program stay when what would end them can't start" {
    if (!can_pause) return error.SkipZigTest;
    const io = Bench.io;
    var bench: Bench = undefined;
    try bench.init();
    defer bench.deinit();
    const Script = struct {
        fn write(to: *Bench, name: []const u8, text: []const u8) !void {
            try to.directory.dir.writeFile(io, .{ .sub_path = name, .data = text, .flags = .{ .permissions = .fromMode(0o755) } });
        }
    };
    var path_buffer: [std.fs.max_path_bytes]u8 = undefined;
    const path = try std.fmt.bufPrint(&path_buffer, "{s}/own", .{bench.folder});
    // The same app for another file, after an update took away what runs it.
    try Script.write(&bench, "own", "#!/bin/sh\necho up > \"$0.up\"\nwhile read -r line; do :; done\n");
    const first = (try bench.begin(.{ .path = path, .argument = "one" }, "own.up")).id;
    try Script.write(&bench, "own", "#!/no/such/program\n");
    try bench.send("key down fn+tab\n");
    try std.testing.expectEqual(Leave.switcher, (try bench.run(.{ .path = path, .argument = "one" })).leave);
    try std.testing.expectError(error.FileNotFound, bench.run(.{ .path = path, .argument = "two" }));
    try std.testing.expectEqual(1, list().len);
    try std.testing.expectEqualStrings("one", list()[0].argument.?);
    try bench.send("key down fn+tab\n");
    try std.testing.expectEqual(Outcome{ .leave = .switcher, .id = first }, try bench.run(.{ .path = path, .argument = "one" }));

    // Any other program that opens ends a foreign one, but only when it runs.
    var arguments: [1][]const u8 = undefined;
    const foreign = try bench.begin(try bench.script("app.sh", beating, &arguments), "beats");
    const second = foreign.id;
    pause(io, &bench.host, foreign, false);
    try std.testing.expectError(error.FileNotFound, bench.run(.{ .path = path, .argument = "two" }));
    try std.testing.expectEqual(0, bench.size("ended"));
    try bench.send("key down tab\n");
    try std.testing.expectEqual(Outcome{ .leave = .lock, .id = second }, try bench.run(.{ .path = "/bin/sh", .name = "app.sh", .foreign = true }));
}

test "a ninth program does nothing until the one that ends for it has gone, also when that one hangs" {
    if (!can_pause) return error.SkipZigTest;
    const io = Bench.io;
    var bench: Bench = undefined;
    try bench.init();
    defer bench.deinit();
    var arguments: [1][]const u8 = undefined;
    // The first saves for a while, and the second reads nothing.
    for ([_][]const u8{ "0", "1", "2", "3", "4", "5", "6", "7" }) |name| {
        var program = try bench.script("wait.sh", "echo up > up; while read -r line; do :; done; sleep 0.3; echo saved > saved\n", &arguments);
        if (name[0] == '1') program = try bench.script("hang.sh", "echo $$ > hangs; echo up > up; while :; do sleep 0.05; done\n", &arguments);
        program.name = name;
        program.foreign = false;
        const slot = try bench.begin(program, "up");
        try bench.directory.dir.deleteFile(io, "up");
        uses += 1;
        slot.used = uses;
        pause(io, &bench.host, slot, false);
    }
    var ninth = try bench.script("new.sh", "cat saved > seen; while read -r line; do :; done\n", &arguments);
    ninth.foreign = false;
    try bench.send("key down fn+tab\n");
    try std.testing.expectEqual(Leave.switcher, (try bench.run(ninth)).leave);
    try std.testing.expectEqual(max_open, list().len);
    try std.testing.expectEqualStrings("1", list()[0].name.?);

    var tenth = try bench.script("newer.sh", "kill -0 $(cat hangs) 2> /dev/null; echo $? > gone; while read -r line; do :; done\n", &arguments);
    tenth.foreign = false;
    const before = std.Io.Clock.awake.now(io).toMilliseconds();
    try bench.send("key down fn+tab\n");
    try std.testing.expectEqual(Leave.switcher, (try bench.run(tenth)).leave);
    try std.testing.expect(std.Io.Clock.awake.now(io).toMilliseconds() - before < 5 * quit_ms);
    try std.testing.expectEqual(max_open, list().len);
    try std.testing.expectEqualStrings("2", list()[0].name.?);
    // They were asked to leave as soon as they went on, so what they saw may come only now.
    endAll(io);
    try bench.expectText("seen", "saved\n");
    try bench.expectText("gone", "1\n");
}

test "without a task that waits for it no program opens, none ends for it, and the next try opens it" {
    if (!can_pause) return error.SkipZigTest;
    var bench: Bench = undefined;
    try bench.init();
    defer bench.deinit();
    var threaded: std.Io.Threaded = .init(std.testing.allocator, .{ .concurrent_limit = .limited(0) });
    defer threaded.deinit();
    const none = threaded.io();
    var arguments: [1][]const u8 = undefined;
    for ([_][]const u8{ "0", "1", "2", "3", "4", "5", "6", "7" }) |name| {
        var program = try bench.script("wait.sh", "echo up > up; while read -r line; do :; done\n", &arguments);
        program.name = name;
        program.foreign = false;
        _ = try bench.begin(program, "up");
        try bench.directory.dir.deleteFile(Bench.io, "up");
    }
    var program = try bench.script("slow.sh", "sleep 1.6; echo late > late\n", &arguments);
    for ([_]bool{ false, true }) |is_foreign| {
        program.foreign = is_foreign;
        const before = std.Io.Clock.awake.now(none).toMilliseconds();
        try std.testing.expectError(error.ConcurrencyUnavailable, open(none, &bench.host, &bench.environment, program, true, null));
        try std.testing.expect(std.Io.Clock.awake.now(none).toMilliseconds() - before < 1000);
        try std.testing.expectEqual(max_open, list().len);
    }
    try std.testing.expectEqual(0, bench.size("late"));
    try std.testing.expectEqual(Leave.quit, (try bench.run(program)).leave);
    try std.testing.expect(bench.size("late") > 0);
}

test "all programs are asked to quit at once, and the one in front hears that it leaves" {
    if (!can_pause) return error.SkipZigTest;
    const io = std.testing.io;
    var bench: Bench = undefined;
    try bench.init();
    defer bench.deinit();
    // Each writes down what it hears, and needs a while to save.
    const saving =
        \\cd "$(dirname "$0")" || exit 1
        \\echo up > "$1.up"
        \\while read -r line; do echo "$line" >> "$1.heard"; done
        \\sleep 0.6
        \\echo saved > "$1.saved"
        \\
    ;
    try bench.directory.dir.writeFile(io, .{ .sub_path = "saving", .data = saving });
    var path_buffer: [std.fs.max_path_bytes]u8 = undefined;
    const path = try std.fmt.bufPrint(&path_buffer, "{s}/saving", .{bench.folder});
    for ([_][]const u8{ "one", "two", "three" }) |name| {
        var up: [16]u8 = undefined;
        _ = try bench.begin(.{ .path = "/bin/sh", .argument = path, .arguments = &.{name}, .name = name }, try std.fmt.bufPrint(&up, "{s}.up", .{name}));
    }
    const before = std.Io.Clock.awake.now(io).toMilliseconds();
    endAll(io);
    try std.testing.expect(std.Io.Clock.awake.now(io).toMilliseconds() - before < 1500);
    for ([_][]const u8{ "one", "two", "three" }) |name| {
        var file: [16]u8 = undefined;
        try bench.expectText(try std.fmt.bufPrint(&file, "{s}.saved", .{name}), "saved\n");
        var heard: [4096]u8 = undefined;
        const text = try bench.directory.dir.readFile(io, try std.fmt.bufPrint(&file, "{s}.heard", .{name}), &heard);
        try std.testing.expect(std.mem.endsWith(u8, text, "focus off\n"));
    }
}
