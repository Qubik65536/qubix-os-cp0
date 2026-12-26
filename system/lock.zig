//! The lock screen: time, date, the state of the device, and a cube that solves itself.
//!
//! After the screen timeout of the settings without a key, the screen goes dark: it shows only
//! the background, and the cube stops, so the system asks for no more frames. On the device the
//! backlight goes off then, as it does over every other screen (see device_controls.zig in the kit), and
//! this screen follows it. Two clocks could disagree, and leave a blank screen that is lit.
//! The first key only wakes it.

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

/// How often the cap is looked up again while the screen is locked. An app that works in the background can find it then.
const cap_ms = 1000;

/// What is known about the cap.
pub const CapNote = union(enum) {
    /// The status has it, as in the emulator, whose panel has the cap.
    status,
    /// What the apps have written down: which one, and whether that was since the last start. Both come from one look, or they could
    /// contradict each other. Null when no app has looked.
    record: ?kit.cap_record.Seen,
};

fn nameOf(cap: kit.cap_record.Cap) []const u8 {
    return switch (cap) {
        .none => "None",
        .lora => "LoRa + GPS",
        .cc1101 => "Radio + NFC",
    };
}

fn describeCap(buffer: *[value_room]u8, cap: kit.cap_record.Cap, note: CapNote) []const u8 {
    const seen = switch (note) {
        .status => return nameOf(cap),
        .record => |record| record orelse return "Not Checked",
    };
    if (seen.is_now) return nameOf(seen.cap);
    // Someone may have plugged one in since.
    if (seen.cap == .none) return "Not Checked";
    return std.fmt.bufPrint(buffer, "Was {s}", .{nameOf(seen.cap)}) catch unreachable;
}

/// The room for a value beside its label, in characters of the mono font.
const value_room = @divTrunc(panel.x + panel.w - 8 - (left + 36), kit.mono.advance);

fn drawStatus(canvas: *kit.Canvas, context: kit.Context, network: []const u8, note: CapNote) void {
    const status = context.status;
    var network_buffer: [value_room]u8 = undefined;
    var battery_buffer: [16]u8 = undefined;
    const charging = if (status.charging) " Charging" else if (status.plugged) " Plugged In" else "";
    var cap_buffer: [value_room]u8 = undefined;
    var uptime_buffer: [16]u8 = undefined;
    const lines = [_][2][]const u8{
        .{ "Bat", if (status.battery_unknown) "Unknown" else std.fmt.bufPrint(&battery_buffer, "{d}%{s}", .{ status.battery, charging }) catch unreachable },
        .{ "Net", if (status.wifi == 0) "Off" else if (network.len > 0) kit.fit(network, value_room, .{}, &network_buffer) else "Wi-Fi" },
        .{ "Cap", describeCap(&cap_buffer, status.cap, note) },
        .{ "Up", printUptime(&uptime_buffer, status.uptime) },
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
    /// The name of the Wi-Fi network, when the system knows it.
    network_buffer: [32]u8 = undefined,
    network_len: usize = 0,
    cap: CapNote = .status,
    cap_age_ms: u32 = 0,
    /// How long the screen stays lit without a key. Null for never, and when the backlight decides.
    timeout_ms: ?u32 = null,
    /// Time since the last key.
    idle_ms: u32 = 0,
    dark: bool = false,

    pub fn init(timeout: kit.settings.ScreenTimeout, network_name: []const u8) Lock {
        var lock: Lock = .{ .timeout_ms = if (timeout.seconds()) |seconds| seconds * std.time.ms_per_s else null };
        lock.network_len = @min(network_name.len, lock.network_buffer.len);
        @memcpy(lock.network_buffer[0..lock.network_len], network_name[0..lock.network_len]);
        return lock;
    }

    pub fn network(self: *const Lock) []const u8 {
        return self.network_buffer[0..self.network_len];
    }

    /// Lights the screen up again, without a key.
    pub fn wake(self: *Lock) void {
        self.idle_ms = 0;
        self.dark = false;
        self.is_ready = false;
    }

    /// Returns true when the key unlocks. It takes two keys, so that a pocket can't do it.
    pub fn handleKey(self: *Lock, event: kit.KeyEvent) bool {
        if (!event.down) return false;
        self.idle_ms = 0;
        if (self.dark) {
            self.wake();
            return false;
        }
        if (event.is(.enter) and self.is_ready) return true;
        self.is_ready = event.is(.tab);
        return false;
    }

    pub fn tick(self: *Lock, elapsed_ms: u32) void {
        if (self.dark) return;
        self.cube.tick(elapsed_ms);
        self.idle_ms +|= elapsed_ms;
        if (self.timeout_ms) |timeout| self.dark = self.idle_ms >= timeout;
    }

    /// Whether to look up the cap again. What was found while the screen was dark counts as soon as it is lit.
    pub fn wantsCap(self: *Lock, elapsed_ms: u32) bool {
        self.cap_age_ms +|= elapsed_ms;
        if (self.dark or self.cap_age_ms < cap_ms) return false;
        self.cap_age_ms = 0;
        return true;
    }

    /// The cube's next frame, or the moment the screen goes dark. Nothing once it is dark.
    pub fn tickInterval(self: *const Lock) ?u32 {
        if (self.dark) return null;
        const until_dark = if (self.timeout_ms) |timeout| timeout -| self.idle_ms else std.math.maxInt(u32);
        return @min(self.cube.tickInterval(), until_dark);
    }

    pub fn render(self: *const Lock, canvas: *kit.Canvas, context: kit.Context) void {
        const theme = context.theme;
        if (self.dark) return canvas.clear(theme.background);
        canvas.fill(panel, theme.tile);
        canvas.strokeCorners(panel, 4, theme.main);
        drawTime(canvas, context);
        drawStatus(canvas, context, self.network(), self.cap);
        const prompt_top = panel.y + panel.h - 18;
        kit.mono.draw(canvas, left, prompt_top, "$", theme.highlight);
        kit.mono.draw(canvas, left + 16, prompt_top, if (self.is_ready) "Now Enter" else "Tab, Then Enter", theme.name);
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

test "the key that turned the backlight on lights the screen up, and unlocks nothing" {
    var lock: Lock = .init(.@"30s", "");
    try std.testing.expect(!lock.handleKey(.{ .key = .{ .named = .tab }, .down = true }));
    lock.tick(31_000);
    try std.testing.expect(lock.dark);
    lock.wake();
    try std.testing.expect(!lock.dark);
    try std.testing.expect(!lock.handleKey(.{ .key = .{ .named = .enter }, .down = true }));
}

test "the uptime is short" {
    var buffer: [16]u8 = undefined;
    try std.testing.expectEqualStrings("3h 12m", printUptime(&buffer, 192));
    try std.testing.expectEqualStrings("2d 3h", printUptime(&buffer, 2 * 24 * 60 + 190));
}

test "the screen goes dark after the timeout, and the first key only wakes it" {
    var lock: Lock = .init(.@"30s", "home");
    try std.testing.expectEqualStrings("home", lock.network());
    lock.tick(20_000);
    _ = lock.handleKey(.{ .key = .{ .character = 'a' }, .down = true });
    lock.tick(20_000);
    try std.testing.expect(!lock.dark);
    try std.testing.expect(lock.tickInterval().? <= 10_000);
    lock.tick(10_000);
    try std.testing.expect(lock.dark);
    try std.testing.expectEqual(null, lock.tickInterval());
    const tab: kit.KeyEvent = .{ .key = .{ .named = .tab }, .down = true };
    const enter: kit.KeyEvent = .{ .key = .{ .named = .enter }, .down = true };
    try std.testing.expect(!lock.handleKey(tab));
    try std.testing.expect(!lock.handleKey(enter));
    try std.testing.expect(!lock.dark);
    try std.testing.expect(!lock.handleKey(tab));
    try std.testing.expect(lock.handleKey(enter));
    // Never: it stays lit.
    var lit: Lock = .init(.never, "");
    lit.tick(24 * 3600 * 1000);
    try std.testing.expect(!lit.dark and lit.tickInterval() != null);
}

test "the cap is the one that an app has found, and says when that isn't known for this start" {
    var buffer: [value_room]u8 = undefined;
    const Case = struct { ?kit.cap_record.Seen, []const u8 };
    for ([_]Case{
        .{ null, "Not Checked" },
        .{ .{ .cap = .lora, .is_now = true }, "LoRa + GPS" },
        .{ .{ .cap = .cc1101, .is_now = true }, "Radio + NFC" },
        .{ .{ .cap = .none, .is_now = true }, "None" },
        .{ .{ .cap = .none, .is_now = false }, "Not Checked" },
        .{ .{ .cap = .cc1101, .is_now = false }, "Was Radio + NFC" },
        .{ .{ .cap = .lora, .is_now = false }, "Was LoRa + GPS" },
    }) |case| for (std.enums.values(kit.cap_record.Cap)) |status| {
        // The status is read at another time, and never mixes in.
        try std.testing.expectEqualStrings(case[1], describeCap(&buffer, status, .{ .record = case[0] }));
    };
    try std.testing.expectEqualStrings("Radio + NFC", describeCap(&buffer, .cc1101, .status));
    try std.testing.expectEqualStrings("None", describeCap(&buffer, .none, .status));
}

test "a long network name is cut to fit" {
    var buffer: [value_room]u8 = undefined;
    try std.testing.expectEqualStrings("home", kit.fit("home", value_room, .{}, &buffer));
    const cut = kit.fit("a-network-with-a-very-long-name", value_room, .{}, &buffer);
    try std.testing.expectEqual(value_room, cut.len);
    try std.testing.expectEqual('~', cut[cut.len - 1]);
}
