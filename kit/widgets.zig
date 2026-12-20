//! Widgets that screens are composed of: the title bar, the hint bar and tiles.

const std = @import("std");
const canvases = @import("canvas.zig");
const events = @import("event.zig");
const font = @import("font.zig");
const Date = @import("date.zig").Date;
const icons = @import("icon.zig");
const themes = @import("theme.zig");
const utf8 = @import("utf8.zig");

const Canvas = canvases.Canvas;
const Rect = canvases.Rect;
const Theme = themes.Theme;
const mono = font.mono;

/// The content area between the two bars.
pub const content: Rect = .{ .x = 0, .y = 19, .w = canvases.width, .h = 134 };

const title_bar_height = 18;
const hint_bar_top = content.y + content.h;

/// Where the title starts, and where the device status ends: the battery field, as wide as
/// "100%" so that the clock never moves, the clock left of it, and the signal strength.
const title_x = 5;
const status_right = canvases.width - 4;
const clock_right = status_right - mono.advance * 4 - 8;
const signal_x = clock_right - mono.advance * 5 - 24;
/// Characters of a title that fit before the device status, a medium gap of 8 pixels away.
/// A longer title is cut, and ends in ~.
pub const title_room: usize = @intCast(@divTrunc(signal_x - 8 - title_x, mono.advance));

/// The state of the device that screens can show.
pub const DeviceStatus = struct {
    battery: u8 = 100,
    charging: bool = false,
    wifi: u3 = 0,
    clock: [2]u8 = .{ 0, 0 },
    date: Date = .{},
    /// Minutes since the start.
    uptime: u32 = 0,
    cap: events.Cap = .none,
};

/// A key and its action, for the hint bar.
pub const Hint = struct { key: []const u8, action: []const u8 };

/// The page indicator at the right end of the hint bar.
pub const PageIndicator = struct { count: usize, current: usize };

fn drawSignalStrength(canvas: *Canvas, theme: *const Theme, x: i32, bottom: i32, strength: u3) void {
    for (0..4) |index| {
        const step: i32 = @intCast(index);
        const height = 3 + step * 2;
        const color = if (index < strength) theme.text else theme.wallpaper;
        canvas.fill(.{ .x = x + step * 4, .y = bottom - height, .w = 3, .h = height }, color);
    }
}

/// A title that fits before the device status. A longer one is cut where title_room ends and
/// ends in ~, as a name on a tile does; a Chinese character that would cross the cut is left out.
pub fn fittedTitle(title: []const u8, buffer: *[4 * title_room]u8) []const u8 {
    if (font.cells(title) <= title_room) return title;
    var index: usize = 0;
    var used: usize = 0;
    while (index < title.len) {
        const decoded = utf8.decode(title, index);
        const width = font.cellsOf(decoded.code);
        if (used + width > title_room - 1) break;
        used += width;
        index += decoded.length;
    }
    @memcpy(buffer[0..index], title[0..index]);
    buffer[index] = '~';
    return buffer[0 .. index + 1];
}

/// Title on the left, cut before the device status; signal strength, time and battery on the
/// right.
pub fn drawTitleBar(canvas: *Canvas, theme: *const Theme, title: []const u8, status: DeviceStatus) void {
    canvas.fill(.{ .x = 0, .y = 0, .w = canvases.width, .h = title_bar_height }, theme.background);
    canvas.fill(.{ .x = 0, .y = title_bar_height, .w = canvases.width, .h = 1 }, theme.main);

    const top = @divTrunc(title_bar_height - mono.cap_height, 2);
    var title_buffer: [4 * title_room]u8 = undefined;
    mono.draw(canvas, title_x, top, fittedTitle(title, &title_buffer), theme.highlight);

    var battery_buffer: [8]u8 = undefined;
    const unit = if (status.charging) "+" else "%";
    const battery = std.fmt.bufPrint(&battery_buffer, "{d}{s}", .{ status.battery, unit }) catch unreachable;
    mono.drawRightAligned(canvas, status_right, top, battery, theme.text);

    var clock_buffer: [5]u8 = undefined;
    const clock = std.fmt.bufPrint(&clock_buffer, "{d:0>2}:{d:0>2}", .{ status.clock[0], status.clock[1] }) catch unreachable;
    mono.drawRightAligned(canvas, clock_right, top, clock, theme.text);
    drawSignalStrength(canvas, theme, signal_x, top + mono.cap_height, status.wifi);
}

/// The keys of this screen and their actions, and the page indicator.
pub fn drawHintBar(canvas: *Canvas, theme: *const Theme, hints: []const Hint, pages: ?PageIndicator) void {
    const height = canvases.height - hint_bar_top;
    canvas.fill(.{ .x = 0, .y = hint_bar_top, .w = canvases.width, .h = height }, theme.background);
    canvas.fill(.{ .x = 0, .y = hint_bar_top, .w = canvases.width, .h = 1 }, theme.main);

    const badge_top = hint_bar_top + 2;
    const badge_height = mono.cap_height + 5;
    const text_top = badge_top + 2;
    var x: i32 = 4;
    for (hints) |hint| {
        const badge_width = mono.measure(hint.key) + 8;
        canvas.fill(.{ .x = x, .y = badge_top, .w = badge_width, .h = badge_height }, theme.main);
        mono.draw(canvas, x + 4, text_top, hint.key, theme.text_on_main);
        x += badge_width + 5;
        mono.draw(canvas, x, text_top, hint.action, theme.text);
        x += mono.measure(hint.action) + 10;
    }

    const indicator = pages orelse return;
    for (0..indicator.count) |page| {
        const from_right: i32 = @intCast((indicator.count - page) * 8);
        const color = if (page == indicator.current) theme.highlight else theme.main;
        canvas.fill(.{ .x = canvases.width - 2 - from_right, .y = hint_bar_top + 8, .w = 4, .h = 4 }, color);
    }
}

/// A name that fits a tile. A longer one is cut and ends in ~, as short file names once did.
fn fitted(name: []const u8, width: i32, buffer: []u8) []const u8 {
    const room: usize = @intCast(@max(1, @divTrunc(width - 13, mono.advance)));
    if (name.len <= room) return name;
    const kept = @min(room - 1, buffer.len - 1);
    @memcpy(buffer[0..kept], name[0..kept]);
    buffer[kept] = '~';
    return buffer[0 .. kept + 1];
}

/// A tile with an icon read at run time, such as that of an installed app.
pub fn drawTileWith(
    canvas: *Canvas,
    theme: *const Theme,
    rect: Rect,
    icon: *const icons.Bitmap,
    name: []const u8,
    is_selected: bool,
) void {
    const icon_x = rect.x + 8;
    const icon_y = rect.y + 8;
    const name_x = rect.x + 9;
    const name_y = rect.y + 44;
    var buffer: [32]u8 = undefined;
    const shown = fitted(name, rect.w, &buffer);

    if (!is_selected) {
        canvas.fill(rect, theme.tile);
        canvas.strokeCorners(rect, 4, theme.main);
        icon.draw(canvas, icon_x, icon_y, theme.icon);
        mono.draw(canvas, name_x, name_y, shown, theme.name);
        return;
    }
    canvas.fill(rect, theme.selected_tile);
    switch (theme.selected) {
        .fill => {
            canvas.strokeCorners(rect, 4, theme.highlight);
            icon.draw(canvas, icon_x, icon_y, theme.text_on_main);
            mono.draw(canvas, name_x, name_y, shown, theme.text_on_main);
        },
        .frame => {
            const padding = 2;
            const side = icons.size + 2 * padding;
            canvas.stroke(rect, 2, theme.main);
            canvas.fill(.{ .x = icon_x - padding, .y = icon_y - padding, .w = side, .h = side }, theme.main);
            icon.draw(canvas, icon_x, icon_y, theme.text_on_main);
            mono.draw(canvas, name_x, name_y, shown, theme.name);
        },
    }
}

/// A tile with an icon and a name.
pub fn drawTile(
    canvas: *Canvas,
    theme: *const Theme,
    rect: Rect,
    icon: icons.Icon,
    name: []const u8,
    is_selected: bool,
) void {
    drawTileWith(canvas, theme, rect, &icon.bitmap(), name, is_selected);
}

/// One line of a list: an optional icon and a name. Without an icon the name moves left.
pub fn drawListItemWith(
    canvas: *Canvas,
    theme: *const Theme,
    rect: Rect,
    icon: ?*const icons.Bitmap,
    name: []const u8,
    is_selected: bool,
) void {
    const icon_y = rect.y + @divTrunc(rect.h - icons.size, 2);
    const name_y = rect.y + @divTrunc(rect.h - mono.cap_height, 2);
    const is_filled = is_selected and theme.selected == .fill;
    canvas.fill(rect, if (is_selected) theme.selected_tile else theme.tile);
    if (is_selected and !is_filled) canvas.stroke(rect, 1, theme.main);
    if (icon) |shown| shown.draw(canvas, rect.x + 8, icon_y, if (is_filled) theme.text_on_main else theme.icon);
    const name_x: i32 = if (icon == null) 9 else 42;
    mono.draw(canvas, rect.x + name_x, name_y, name, if (is_filled) theme.text_on_main else theme.name);
}

/// A list line with one of the kit's icons, or none.
pub fn drawListItem(
    canvas: *Canvas,
    theme: *const Theme,
    rect: Rect,
    icon: ?icons.Icon,
    name: []const u8,
    is_selected: bool,
) void {
    const bitmap = if (icon) |shown| shown.bitmap() else null;
    drawListItemWith(canvas, theme, rect, if (bitmap) |*shown| shown else null, name, is_selected);
}

/// A text field: a prompt, the text and the cursor.
pub fn drawTextField(canvas: *Canvas, theme: *const Theme, rect: Rect, prompt: []const u8, text: []const u8) void {
    canvas.fill(rect, theme.tile);
    canvas.strokeCorners(rect, 4, theme.main);
    const top = rect.y + @divTrunc(rect.h - mono.cap_height, 2);
    var x = rect.x + 8;
    mono.draw(canvas, x, top, prompt, theme.highlight);
    x += mono.measure(prompt) + mono.advance;
    mono.draw(canvas, x, top, text, theme.name);
    x += mono.measure(text) + 1;
    canvas.fill(.{ .x = x, .y = top - 2, .w = mono.advance - 1, .h = mono.cap_height + 4 }, theme.highlight);
}

test "a long title is cut before the device status, and ends in ~" {
    var buffer: [4 * title_room]u8 = undefined;
    try std.testing.expectEqual(24, title_room);
    const whole = "files / ~/projects/qubix";
    try std.testing.expectEqualStrings(whole, fittedTitle(whole, &buffer));
    try std.testing.expectEqualStrings("files / ~/projects/qubi~", fittedTitle(whole ++ "x", &buffer));
    // A Chinese character takes two cells, and one that would cross the cut is left out.
    const word = "\u{4f60}\u{597d}\u{4f60}\u{597d}\u{4f60}\u{597d}\u{4f60}";
    try std.testing.expectEqualStrings("notes / " ++ word ++ "~", fittedTitle("notes / " ++ word ++ "\u{597d}\u{4f60}", &buffer));
    // The longest title ends at least a medium gap before the signal strength; one more
    // character would not.
    const room: i32 = title_room;
    try std.testing.expect(title_x + mono.advance * room <= signal_x - 8);
    try std.testing.expect(title_x + mono.advance * (room + 1) > signal_x - 8);
}

test "a long name is cut to fit its tile" {
    var buffer: [32]u8 = undefined;
    try std.testing.expectEqualStrings("settings", fitted("settings", 102, &buffer));
    try std.testing.expectEqualStrings("christmas-~", fitted("christmas-tree", 102, &buffer));
}
