//! Runs another program in front of this app, such as an app that Qubix OS opens from Home.
//!
//! The program gets the display and the keyboard until it quits. In our emulator the events
//! still come here first and are passed on, so this app keeps the device state, and the program
//! gets that state when it starts. On Linux both read the keyboard. Holding Esc ends the
//! program, as the sticker on the device says.

const builtin = @import("builtin");
const std = @import("std");
const Environment = @import("app.zig").Environment;
const Program = @import("app.zig").Program;
const Host = @import("host.zig").Host;

/// How long Esc must be down to end the program.
pub const hold_ms = 600;
/// How long a program may take to quit after it was asked to.
const quit_ms = 1000;
/// How often this app looks whether the program has quit.
const poll_ms = 50;

const Watch = struct {
    child: std.process.Child,
    done: std.atomic.Value(bool) = .init(false),

    fn wait(self: *Watch, io: std.Io) void {
        _ = self.child.wait(io) catch {};
        self.done.store(true, .release);
    }
};

/// Writes to the program. One that has quit reads no more, and that is no error here.
fn pass(io: std.Io, pipe: ?std.Io.File, text: []const u8) void {
    const file = pipe orelse return;
    file.writeStreamingAll(io, text) catch {};
}

/// Asks the program to end, or with `force` ends it. Windows has no signals: there the program
/// ends when its input closes, as every kit app does.
const signal = if (builtin.os.tag == .windows) struct {
    fn send(_: ?std.process.Child.Id, _: bool) void {}
}.send else struct {
    fn send(pid: ?std.process.Child.Id, force: bool) void {
        std.posix.kill(pid orelse return, if (force) .KILL else .TERM) catch {};
    }
}.send;

/// Whether the event is Esc going down (true), coming up (false), or something else (null).
fn escChange(event: @import("event.zig").Event) ?bool {
    if (event != .key or !event.key.is(.esc)) return null;
    return event.key.down;
}

/// Runs the program until it quits. Returns error.EndOfStream when the host of this app has gone.
pub fn run(io: std.Io, host: *Host, environment: *Environment, program: Program) !void {
    const passes_events = host.* == .emulator;
    const with_argument = [_][]const u8{ program.path, program.argument orelse "" };
    var watch: Watch = .{ .child = try std.process.spawn(io, .{
        .argv = if (program.argument != null) &with_argument else with_argument[0..1],
        .stdin = if (passes_events) .pipe else .inherit,
    }) };
    const pid = watch.child.id;
    // This app closes the pipe, so that the program can be asked to quit while it is waited for.
    var pipe = watch.child.stdin;
    watch.child.stdin = null;
    defer if (pipe) |file| file.close(io);

    var state: [256]u8 = undefined;
    pass(io, pipe, environment.stateLines(&state));

    var waiting = io.concurrent(Watch.wait, .{ &watch, io }) catch {
        // Without a second task the program runs on its own: it gets no more events from here.
        watch.wait(io);
        return;
    };
    defer waiting.await(io);

    var esc_down_at: ?i64 = null;
    var quit_by: ?i64 = null;
    while (!watch.done.load(.acquire)) {
        const now = std.Io.Clock.awake.now(io).toMilliseconds();
        if (quit_by) |deadline| if (now >= deadline) {
            signal(pid, true);
            quit_by = std.math.maxInt(i64);
        };
        if (esc_down_at) |at| if (quit_by == null and now - at >= hold_ms) {
            // A kit app quits at the end of its input.
            if (pipe) |file| file.close(io) else signal(pid, false);
            pipe = null;
            quit_by = now + quit_ms;
        };
        switch (host.*) {
            .emulator => |*emulator| {
                const line = emulator.nextLine(io, poll_ms) catch |err| switch (err) {
                    error.EndOfStream => {
                        if (pipe) |file| file.close(io);
                        pipe = null;
                        return err;
                    },
                    else => return err,
                } orelse continue;
                pass(io, pipe, line);
                pass(io, pipe, "\n");
                const event = @import("event.zig").Event.parse(line) catch continue;
                environment.apply(event);
                if (escChange(event)) |down| esc_down_at = if (!down) null else esc_down_at orelse now;
            },
            .linux => |*linux| {
                const event = try linux.next(io, poll_ms) orelse continue;
                environment.apply(event);
                if (escChange(event)) |down| esc_down_at = if (!down) null else esc_down_at orelse now;
            },
        }
    }
}
