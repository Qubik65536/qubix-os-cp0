//! Slides mode: previous, next and blank for a presentation, and a local timer that counts up or
//! down. V cycles through the three views. The timer never sends a key.

const std = @import("std");
const hid = @import("hid.zig");
const Output = @import("output.zig").Output;
const Press = @import("keys.zig").Press;

pub const View = enum {
    controls,
    elapsed,
    countdown,

    pub fn next(self: View) View {
        return switch (self) {
            .controls => .elapsed,
            .elapsed => .countdown,
            .countdown => .controls,
        };
    }

    pub fn label(self: View) []const u8 {
        return switch (self) {
            .controls => "Controls",
            .elapsed => "Elapsed",
            .countdown => "Countdown",
        };
    }
};

/// What the presentation gets. Presentation remotes send Page Up, Page Down and B.
pub const Command = enum {
    previous,
    next,
    blank,

    fn report(self: Command) hid.KeyboardReport {
        const key: u8 = switch (self) {
            .previous => hid.usage.pgup,
            .next => hid.usage.pgdn,
            .blank => 0x05, // B
        };
        return .{ .keys = .{ key, 0, 0, 0, 0, 0 } };
    }
};

pub const min_minutes = 1;
pub const max_minutes = 180;
/// How long Countdown shows Time up before it counts overtime.
pub const time_up_ms = 5000;

fn command(press: Press) ?Command {
    if (press.is(.backspace) or press.isLetter('z')) return .previous;
    if (press.is(.space) or press.is(.enter) or press.isLetter('c')) return .next;
    if (press.isLetter('b')) return .blank;
    return null;
}

pub const Countdown = struct {
    /// Time left, or time over once overtime.
    ms: u64,
    overtime: bool,
};

pub const Slides = struct {
    view: View = .controls,
    elapsed_ms: u64 = 0,
    running: bool = false,
    minutes: u16 = 10,
    /// The last command sent, for the screen to show.
    last: ?Command = null,

    pub fn countdown(self: *const Slides) Countdown {
        const total: u64 = @as(u64, self.minutes) * 60_000;
        if (self.elapsed_ms < total) return .{ .ms = total - self.elapsed_ms, .overtime = false };
        return .{ .ms = self.elapsed_ms - total, .overtime = true };
    }

    /// "Time up", "Overtime" or "Time left", for Countdown.
    pub fn countdownLabel(self: *const Slides) []const u8 {
        const left = self.countdown();
        if (!left.overtime) return "Time left";
        return if (left.ms < time_up_ms) "Time up" else "Overtime";
    }

    /// What T does next.
    pub fn timerAction(self: *const Slides) []const u8 {
        if (self.running) return "Pause";
        return if (self.elapsed_ms == 0) "Start" else "Resume";
    }

    pub fn handle(self: *Slides, out: *Output, press: Press) void {
        if (!press.down) return;
        if (command(press)) |chosen| {
            if (press.repeat) return;
            out.tapKeys(chosen.report());
            self.last = chosen;
            return;
        }
        if (press.isLetter('v')) {
            if (!press.repeat) self.view = self.view.next();
            return;
        }
        if (self.view == .controls) return;
        if (press.isLetter('t') and !press.repeat) self.running = !self.running;
        if (press.isLetter('r') and !press.repeat) {
            self.elapsed_ms = 0;
            self.running = false;
        }
        if (self.view != .countdown) return;
        if (press.isLetter('f') or press.is(.up)) self.minutes = @min(self.minutes + 1, max_minutes);
        if (press.isLetter('x') or press.is(.down)) self.minutes = @max(self.minutes - 1, min_minutes);
    }

    pub fn tick(self: *Slides, elapsed_ms: u32) void {
        if (self.running) self.elapsed_ms += elapsed_ms;
    }

    /// Until the shown second changes, while the timer runs.
    pub fn tickInterval(self: *const Slides) ?u32 {
        if (!self.running) return null;
        return @intCast(1000 - self.elapsed_ms % 1000);
    }
};

/// Minutes and seconds, such as "08:00". Time left rounds up, so a countdown reaches 00:00 only
/// when the time is up.
pub fn formatClock(ms: u64, round_up: bool, buffer: *[12]u8) []const u8 {
    const seconds = if (round_up) (ms + 999) / 1000 else ms / 1000;
    return std.fmt.bufPrint(buffer, "{d:0>2}:{d:0>2}", .{ seconds / 60, seconds % 60 }) catch unreachable;
}

// Too large for the stack.
var test_output: Output = .{ .transport = .{ .simulated = .{} } };

fn startOutput() *Output {
    test_output = .{ .transport = .{ .simulated = .{ .delay_ms = 0 } } };
    test_output.transport.start(.usb);
    return &test_output;
}

fn letter(value: u8, repeat: bool) Press {
    return .{ .key = .{ .character = value }, .down = true, .repeat = repeat };
}

test "V cycles through the views once per press" {
    const out = startOutput();
    var slides: Slides = .{};
    slides.handle(out, letter('v', false));
    for (0..5) |_| slides.handle(out, letter('v', true));
    try std.testing.expectEqual(View.elapsed, slides.view);
    slides.handle(out, letter('v', false));
    try std.testing.expectEqual(View.countdown, slides.view);
    slides.handle(out, letter('V', false));
    try std.testing.expectEqual(View.controls, slides.view);
    try std.testing.expectEqual(0, out.sent);
}

test "previous, next and blank send one tap each" {
    const out = startOutput();
    var slides: Slides = .{};
    slides.handle(out, letter('c', false));
    slides.handle(out, letter('c', true));
    try std.testing.expectEqual(2, out.sent);
    try std.testing.expectEqual(hid.usage.pgdn, out.simulated().?.recent(1).?.report.keyboard.keys[0]);
    slides.handle(out, .{ .key = .{ .named = .backspace }, .down = true });
    try std.testing.expectEqual(hid.usage.pgup, out.simulated().?.recent(1).?.report.keyboard.keys[0]);
    slides.handle(out, letter('b', false));
    try std.testing.expectEqual(0x05, out.simulated().?.recent(1).?.report.keyboard.keys[0]);
    try std.testing.expect(out.simulated().?.computer.isIdle());
    try std.testing.expectEqual(Command.blank, slides.last.?);
}

test "eight minutes into a ten-minute talk, and one minute over" {
    const out = startOutput();
    var slides: Slides = .{ .view = .elapsed };
    slides.handle(out, letter('t', false));
    slides.tick(8 * 60_000);
    var buffer: [12]u8 = undefined;
    try std.testing.expectEqualStrings("08:00", formatClock(slides.elapsed_ms, false, &buffer));
    try std.testing.expectEqualStrings("02:00", formatClock(slides.countdown().ms, true, &buffer));
    try std.testing.expectEqualStrings("Time left", slides.countdownLabel());
    slides.tick(2 * 60_000);
    try std.testing.expectEqualStrings("Time up", slides.countdownLabel());
    slides.tick(60_000);
    try std.testing.expectEqualStrings("Overtime", slides.countdownLabel());
    try std.testing.expectEqualStrings("01:00", formatClock(slides.countdown().ms, false, &buffer));
    // Changing views keeps the timer as it is.
    slides.handle(out, letter('v', false));
    slides.handle(out, letter('v', false));
    slides.handle(out, letter('v', false));
    try std.testing.expect(slides.running);
    try std.testing.expectEqual(11 * 60_000, slides.elapsed_ms);
    try std.testing.expectEqual(0, out.sent);
}

test "T pauses and resumes, R resets, F and X change the length" {
    const out = startOutput();
    var slides: Slides = .{ .view = .countdown };
    try std.testing.expectEqualStrings("Start", slides.timerAction());
    slides.handle(out, letter('t', false));
    slides.tick(1500);
    try std.testing.expectEqual(500, slides.tickInterval().?);
    slides.handle(out, letter('t', false));
    try std.testing.expectEqualStrings("Resume", slides.timerAction());
    slides.tick(1000);
    try std.testing.expectEqual(1500, slides.elapsed_ms);
    slides.handle(out, letter('f', false));
    slides.handle(out, letter('f', true));
    try std.testing.expectEqual(12, slides.minutes);
    for (0..20) |_| slides.handle(out, letter('x', true));
    try std.testing.expectEqual(min_minutes, slides.minutes);
    slides.handle(out, letter('r', false));
    try std.testing.expectEqual(0, slides.elapsed_ms);
    try std.testing.expectEqual(0, out.sent);
}
