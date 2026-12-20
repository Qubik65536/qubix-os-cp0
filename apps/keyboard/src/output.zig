//! The reports on their way to the computer, and what the computer holds down because of them,
//! so that everything can be let go of when a session ends or changes.

const std = @import("std");
const hid = @import("hid.zig");
const transports = @import("transport.zig");

pub const Output = struct {
    transport: transports.Transport,
    /// The time of this app, for the records of the simulated computer.
    clock_ms: u64 = 0,
    keyboard: hid.KeyboardReport = .{},
    buttons: hid.Buttons = .{},
    consumer: u16 = 0,
    /// A report didn't go out: the connection is gone.
    failed: bool = false,
    /// Reports sent since the start, for tests that check that browsing sends nothing.
    sent: usize = 0,

    pub fn send(self: *Output, report: hid.Report) void {
        if (self.failed) return;
        self.transport.send(report, self.clock_ms) catch {
            self.failed = true;
            return;
        };
        self.sent += 1;
        switch (report) {
            .keyboard => |keyboard| self.keyboard = keyboard,
            .mouse => |mouse| self.buttons = mouse.buttons,
            .consumer => |consumer| self.consumer = consumer.usage,
        }
    }

    /// Presses keys and lets go of them at once, as a tap does.
    pub fn tapKeys(self: *Output, report: hid.KeyboardReport) void {
        self.send(.{ .keyboard = report });
        self.send(.{ .keyboard = .{} });
    }

    pub fn tapMedia(self: *Output, media: hid.Media) void {
        self.send(.{ .consumer = .{ .usage = @backingInt(media) } });
        self.send(.{ .consumer = .{} });
    }

    pub fn setButtons(self: *Output, buttons: hid.Buttons) void {
        if (std.meta.eql(buttons, self.buttons)) return;
        self.send(.{ .mouse = .{ .buttons = buttons } });
    }

    /// Movement and scrolling, with the buttons as they are.
    pub fn move(self: *Output, x: i32, y: i32, wheel: i8) void {
        var left_x = x;
        var left_y = y;
        var report: hid.MouseReport = .{ .buttons = self.buttons, .wheel = wheel };
        while (true) {
            report.x = @intCast(std.math.clamp(left_x, -127, 127));
            report.y = @intCast(std.math.clamp(left_y, -127, 127));
            self.send(.{ .mouse = report });
            left_x -= report.x;
            left_y -= report.y;
            report.wheel = 0;
            if (left_x == 0 and left_y == 0) return;
        }
    }

    /// Lets go of every key and button that is down. Sends nothing when nothing is.
    pub fn releaseAll(self: *Output) void {
        if (!self.keyboard.isEmpty()) self.send(.{ .keyboard = .{} });
        if (!self.buttons.isEmpty()) self.send(.{ .mouse = .{} });
        if (self.consumer != 0) self.send(.{ .consumer = .{} });
    }

    /// The connection has gone, and the computer let go by itself.
    pub fn forget(self: *Output) void {
        self.keyboard = .{};
        self.buttons = .{};
        self.consumer = 0;
    }

    pub fn isIdle(self: *const Output) bool {
        return self.keyboard.isEmpty() and self.buttons.isEmpty() and self.consumer == 0;
    }

    /// The simulated computer, when there is one.
    pub fn simulated(self: *Output) ?*transports.Simulated {
        return if (self.transport == .simulated) &self.transport.simulated else null;
    }
};

// Too large for the stack.
var test_output: Output = .{ .transport = .{ .simulated = .{} } };

test "letting go sends only what is needed" {
    test_output = .{ .transport = .{ .simulated = .{ .delay_ms = 0 } } };
    const out = &test_output;
    out.transport.start(.usb);
    out.releaseAll();
    try std.testing.expectEqual(0, out.sent);
    out.send(.{ .keyboard = .{ .keys = .{ 4, 0, 0, 0, 0, 0 } } });
    out.setButtons(.{ .left = true });
    out.releaseAll();
    try std.testing.expectEqual(4, out.sent);
    try std.testing.expect(out.simulated().?.computer.isIdle());
}

test "a long move is split into reports the descriptor allows" {
    test_output = .{ .transport = .{ .simulated = .{ .delay_ms = 0 } } };
    const out = &test_output;
    out.transport.start(.usb);
    out.move(300, -5, 1);
    try std.testing.expectEqual(3, out.sent);
    const simulated = out.simulated().?;
    try std.testing.expectEqual(127, simulated.recent(2).?.report.mouse.x);
    try std.testing.expectEqual(1, simulated.recent(2).?.report.mouse.wheel);
    try std.testing.expectEqual(46, simulated.recent(0).?.report.mouse.x);
    try std.testing.expectEqual(0, simulated.recent(0).?.report.mouse.wheel);
}

test "a failed send marks the output and sends no more" {
    test_output = .{ .transport = .{ .simulated = .{ .delay_ms = 1000 } } };
    const out = &test_output;
    out.transport.start(.usb);
    out.tapMedia(.mute);
    try std.testing.expect(out.failed);
    try std.testing.expectEqual(0, out.sent);
}
