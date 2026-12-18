//! The lock screen: time, date, the state of the device, and a cube that solves itself.

const std = @import("std");
const kit = @import("kit");
const Cube = @import("cube.zig").Cube;

const panel: kit.Rect = .{ .x = 4, .y = 13, .w = 185, .h = 144 };
const left = panel.x + 8;

fn drawTime(canvas: *kit.Canvas, context: kit.Context) void {
    const theme = context.theme;
    const status = context.status;
    const top = panel.y + 11;
    var clock_buffer: [5]u8 = undefined;
    const clock = std.fmt.bufPrint(&clock_buffer, "{d:0>2}:{d:0>2}", .{ status.clock[0], status.clock[1] }) catch unreachable;
    kit.clock.draw(canvas, left - 1, top, clock, theme.name);

    // The two lines of the date are as high as the clock, plus a pixel above and below. Any
    // closer, and the y of "Friday" would touch the line below.
    const line_height = 12;
    const date_left = left + kit.clock.measure(clock) + 5;
    const day_top = top + @divTrunc(kit.clock.cap_height - kit.small.cap_height - line_height, 2);
    var date_buffer: [12]u8 = undefined;
    kit.small.draw(canvas, date_left, day_top, status.date.weekday(), theme.name);
    kit.small.draw(canvas, date_left, day_top + line_height, status.date.print(&date_buffer), theme.text);
}

fn printUptime(buffer: []u8, minutes: u32) []const u8 {
    const hours = minutes / 60;
    const days = hours / 24;
    return (if (days > 0)
        std.fmt.bufPrint(buffer, "{d}d {d}h", .{ days, hours % 24 })
    else
        std.fmt.bufPrint(buffer, "{d}h {d}m", .{ hours, minutes % 60 })) catch unreachable;
}

fn drawStatus(canvas: *kit.Canvas, context: kit.Context) void {
    const status = context.status;
    var battery_buffer: [16]u8 = undefined;
    const charging = if (status.charging) " charging" else "";
    var uptime_buffer: [16]u8 = undefined;
    const lines = [_][2][]const u8{
        .{ "bat", std.fmt.bufPrint(&battery_buffer, "{d}%{s}", .{ status.battery, charging }) catch unreachable },
        .{ "net", if (status.wifi == 0) "off" else "wi-fi" },
        .{ "cap", switch (status.cap) {
            .none => "none",
            .lora => "lora + gps",
            .cc1101 => "radio + nfc",
        } },
        .{ "up", printUptime(&uptime_buffer, status.uptime) },
    };
    for (lines, 0..) |line, index| {
        const y = panel.y + 50 + @as(i32, @intCast(index)) * 16;
        kit.mono.draw(canvas, left, y, line[0], context.theme.icon);
        kit.mono.draw(canvas, left + 36, y, line[1], context.theme.text);
    }
}

pub const Lock = struct {
    cube: Cube = .{},
    /// Whether Tab was the last key, so that Enter unlocks.
    is_ready: bool = false,

    /// Returns true when the key unlocks. It takes two keys, so that a pocket can't do it.
    pub fn handleKey(self: *Lock, event: kit.KeyEvent) bool {
        if (!event.down) return false;
        if (event.is(.enter) and self.is_ready) return true;
        self.is_ready = event.is(.tab);
        return false;
    }

    pub fn render(self: *const Lock, canvas: *kit.Canvas, context: kit.Context) void {
        const theme = context.theme;
        canvas.fill(panel, theme.tile);
        canvas.strokeCorners(panel, 4, theme.main);
        drawTime(canvas, context);
        drawStatus(canvas, context);
        const prompt_top = panel.y + panel.h - 18;
        kit.mono.draw(canvas, left, prompt_top, "$", theme.highlight);
        kit.mono.draw(canvas, left + 16, prompt_top, if (self.is_ready) "now enter" else "tab, then enter", theme.name);
        self.cube.draw(canvas, theme, .{ 254, 85 });
    }
};

test "only tab and then enter unlocks" {
    var lock: Lock = .{};
    const tab: kit.KeyEvent = .{ .key = .{ .named = .tab }, .down = true };
    const enter: kit.KeyEvent = .{ .key = .{ .named = .enter }, .down = true };
    const letter: kit.KeyEvent = .{ .key = .{ .character = 'a' }, .down = true };
    try std.testing.expect(!lock.handleKey(enter));
    try std.testing.expect(!lock.handleKey(tab));
    try std.testing.expect(!lock.handleKey(letter));
    try std.testing.expect(!lock.handleKey(enter)); // a key in between starts over
    try std.testing.expect(!lock.handleKey(tab));
    try std.testing.expect(lock.handleKey(enter));
}

test "the uptime is short" {
    var buffer: [16]u8 = undefined;
    try std.testing.expectEqualStrings("3h 12m", printUptime(&buffer, 192));
    try std.testing.expectEqualStrings("2d 3h", printUptime(&buffer, 2 * 24 * 60 + 190));
}
