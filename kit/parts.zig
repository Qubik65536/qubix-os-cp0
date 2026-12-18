//! The parts screens are built from: the two bars, and tiles.

const std = @import("std");
const font = @import("font.zig");
const icons = @import("icon.zig");
const screens = @import("screen.zig");
const themes = @import("theme.zig");

const Rect = screens.Rect;
const Screen = screens.Screen;
const Theme = themes.Theme;
const text = font.text;

/// The space between the two bars, free for the screen itself.
pub const middle: Rect = .{ .x = 0, .y = 19, .w = screens.width, .h = 134 };

/// What the title bar shows about the device.
pub const Status = struct {
    battery: u8 = 100,
    charging: bool = false,
    wifi: u3 = 0,
    clock: [2]u8 = .{ 0, 0 },
};

/// A key and what it does, for the bar at the bottom.
pub const Hint = struct { key: []const u8, does: []const u8 };

/// Which page is showing, for the dots at the bottom right.
pub const Pages = struct { count: usize, current: usize };

const bar_height = 18;
const bottom_bar = middle.y + middle.h;

fn signal(screen: *Screen, theme: *const Theme, x: i32, bottom: i32, bars: u3) void {
    for (0..4) |index| {
        const step: i32 = @intCast(index);
        const tall = 3 + step * 2;
        const color = if (index < bars) theme.text else theme.wallpaper;
        screen.fill(.{ .x = x + step * 4, .y = bottom - tall, .w = 3, .h = tall }, color);
    }
}

/// The bar at the top: a title on the left, signal, time and battery on the right.
pub fn titleBar(screen: *Screen, theme: *const Theme, title: []const u8, status: Status) void {
    screen.fill(.{ .x = 0, .y = 0, .w = screens.width, .h = bar_height }, theme.background);
    screen.fill(.{ .x = 0, .y = bar_height, .w = screens.width, .h = 1 }, theme.main);

    const top = @divTrunc(bar_height - text.capital, 2);
    text.write(screen, 5, top, title, theme.highlight);

    // "100%" is the widest battery text, so the time never moves.
    const right = screens.width - 4;
    var buffer: [8]u8 = undefined;
    const battery = std.fmt.bufPrint(&buffer, "{d}{s}", .{ status.battery, if (status.charging) "+" else "%" }) catch unreachable;
    text.writeEndingAt(screen, right, top, battery, theme.text);

    const clock_right = right - text.advance * 4 - 8;
    var clock_buffer: [5]u8 = undefined;
    const clock = std.fmt.bufPrint(&clock_buffer, "{d:0>2}:{d:0>2}", .{ status.clock[0], status.clock[1] }) catch unreachable;
    text.writeEndingAt(screen, clock_right, top, clock, theme.text);
    signal(screen, theme, clock_right - text.widthOf(clock) - 24, top + text.capital, status.wifi);
}

/// The bar at the bottom: what the keys do, and which page this is.
pub fn hintBar(screen: *Screen, theme: *const Theme, hints: []const Hint, pages: ?Pages) void {
    screen.fill(.{ .x = 0, .y = bottom_bar, .w = screens.width, .h = screens.height - bottom_bar }, theme.background);
    screen.fill(.{ .x = 0, .y = bottom_bar, .w = screens.width, .h = 1 }, theme.main);

    const badge_top = bottom_bar + 2;
    const badge_height = text.capital + 4;
    const letters_top = badge_top + 1; // one pixel less than below, where g and p need room
    var x: i32 = 4;
    for (hints) |hint| {
        const badge = text.widthOf(hint.key) + 8;
        screen.fill(.{ .x = x, .y = badge_top, .w = badge, .h = badge_height }, theme.main);
        text.write(screen, x + 4, letters_top, hint.key, theme.text_on_main);
        x += badge + 5;
        text.write(screen, x, letters_top, hint.does, theme.text);
        x += text.widthOf(hint.does) + 10;
    }

    const shown = pages orelse return;
    for (0..shown.count) |page| {
        const from_right: i32 = @intCast((shown.count - page) * 8);
        const color = if (page == shown.current) theme.highlight else theme.main;
        screen.fill(.{ .x = screens.width - 2 - from_right, .y = bottom_bar + 8, .w = 4, .h = 4 }, color);
    }
}

/// A tile with an icon and a name.
pub fn tile(screen: *Screen, theme: *const Theme, area: Rect, icon: icons.Icon, name: []const u8, selected: bool) void {
    const icon_x = area.x + 8;
    const icon_y = area.y + 8;
    const name_y = area.y + 44;

    if (!selected) {
        screen.fill(area, theme.tile);
        screen.corners(area, 4, theme.main);
        icon.draw(screen, icon_x, icon_y, theme.icon);
        text.write(screen, area.x + 9, name_y, name, theme.name);
        return;
    }
    screen.fill(area, theme.selected_tile);
    switch (theme.selected) {
        .fill => {
            screen.corners(area, 4, theme.highlight);
            icon.draw(screen, icon_x, icon_y, theme.text_on_main);
            text.write(screen, area.x + 9, name_y, name, theme.text_on_main);
        },
        .frame => {
            screen.frame(area, 2, theme.main);
            screen.fill(.{ .x = icon_x - 2, .y = icon_y - 2, .w = icons.size + 4, .h = icons.size + 4 }, theme.main);
            icon.draw(screen, icon_x, icon_y, theme.text_on_main);
            text.write(screen, area.x + 9, name_y, name, theme.name);
        },
    }
}
