//! Widgets that screens are composed of: the title bar, the hint bar and tiles.

const std = @import("std");
const canvases = @import("canvas.zig");
const events = @import("event.zig");
const font = @import("font.zig");
const Date = @import("date.zig").Date;
const fitting = @import("fit.zig");
const icons = @import("icon.zig");
const marquees = @import("marquee.zig");
const pictures = @import("picture.zig");
const themes = @import("theme.zig");

const Canvas = canvases.Canvas;
const Rect = canvases.Rect;
const Theme = themes.Theme;
const mono = font.mono;

/// The content area between the two bars.
pub const content: Rect = .{ .x = 0, .y = 19, .w = canvases.width, .h = 134 };

pub const title_bar_height = 18;
const hint_bar_top = content.y + content.h;

/// Where the title starts, and where the device status ends: the battery field, as wide as
/// "100%" so that the clock never moves, the clock left of it, and the signal strength.
const title_x = 5;
const status_right = canvases.width - 4;
const clock_right = status_right - mono.advance * 4 - 8;
const signal_x = clock_right - mono.advance * 5 - 24;
/// Cells of a title: a fixed share of the bar, a little over half, so that the title keeps a
/// clear space before the device status. A longer title is cut, and ends in ~.
pub const title_room: usize = 22;

/// The state of the device that screens can show.
pub const DeviceStatus = struct {
    /// The charge in percent. While it is unknown, this number says nothing: it is an old one, or 100 when none has come yet.
    battery: u8 = 100,
    /// The battery doesn't answer. Look at this first.
    battery_unknown: bool = false,
    /// Current flows into the battery.
    charging: bool = false,
    /// On the charger, also when a full battery takes no current.
    plugged: bool = false,
    wifi: u3 = 0,
    clock: [2]u8 = .{ 0, 0 },
    date: Date = .{},
    /// Minutes since the start.
    uptime: u32 = 0,
    cap: events.Cap = .none,
};

/// A key and its action, for the hint bar.
pub const Hint = struct { key: []const u8, action: []const u8 };

/// The gaps of a hint bar: before an action, after it, and from one page dot to the next.
pub const BarSpacing = struct {
    action: i32 = 5,
    hint: i32 = 10,
    dot: usize = dot_advance,

    /// For a bar with much in it, as on Home.
    pub const tight: BarSpacing = .{ .action = 4, .hint = 6, .dot = 6 };
};

/// The room a hint takes in the hint bar: its badge, a gap, its action and a wider gap.
pub fn hintWidthWith(hint: Hint, spacing: BarSpacing) i32 {
    return mono.measure(hint.key) + 8 + spacing.action + mono.measure(hint.action) + spacing.hint;
}

pub fn hintWidth(hint: Hint) i32 {
    return hintWidthWith(hint, .{});
}

/// Past this many pages the page dots would be hard to count.
const max_dots = 12;
const dot_advance = 8;

/// The page indicator at the right end of the hint bar: a dot for each page, or "7/18" when
/// there are many or the hints leave too little room.
pub const PageIndicator = struct {
    count: usize,
    current: usize,
    /// From one dot to the next.
    step: usize = dot_advance,

    fn text(self: PageIndicator, buffer: *[16]u8) []const u8 {
        return std.fmt.bufPrint(buffer, "{d}/{d}", .{ self.current + 1, self.count }) catch "";
    }

    /// Whether the dots fit, with this much room at the right end of the hint bar.
    fn hasDots(self: PageIndicator, room: i32) bool {
        return self.count <= max_dots and @as(i32, @intCast(self.count * self.step)) + 4 <= room;
    }

    /// The width it takes, its margin included, with this much room. The number is as wide as
    /// that of the last page, so the hints beside it don't depend on the page.
    pub fn width(self: PageIndicator, room: i32) i32 {
        if (self.hasDots(room)) return @intCast(self.count * self.step + 4);
        var buffer: [16]u8 = undefined;
        const last: PageIndicator = .{ .count = self.count, .current = self.count -| 1 };
        return mono.measure(last.text(&buffer)) + 8;
    }
};

fn roomForPagesWith(hints: []const Hint, spacing: BarSpacing) i32 {
    var used: i32 = 4;
    for (hints) |hint| used += hintWidthWith(hint, spacing);
    return canvases.width - used;
}

/// The room right of the hints for the page indicator.
pub fn roomForPages(hints: []const Hint) i32 {
    return roomForPagesWith(hints, .{});
}

fn drawSignalStrength(canvas: *Canvas, theme: *const Theme, x: i32, bottom: i32, strength: u3) void {
    for (0..4) |index| {
        const step: i32 = @intCast(index);
        const height = 3 + step * 2;
        const color = if (index < strength) theme.text else theme.wallpaper;
        canvas.fill(.{ .x = x + step * 4, .y = bottom - height, .w = 3, .h = height }, color);
    }
}

/// A lightning bolt in the place of the percent sign, for a device on the charger.
fn drawBolt(canvas: *Canvas, x: i32, top: i32, color: canvases.Color) void {
    const bolt = [_][]const u8{
        "....##.",
        "...##..",
        "..###..",
        ".###...",
        "#######",
        "...###.",
        "..###..",
        "..##...",
        ".##....",
        ".#.....",
    };
    for (bolt, 0..) |row, y| for (row, 0..) |dot, column| {
        if (dot == '#') canvas.fill(.{ .x = x + @as(i32, @intCast(column)), .y = top + @as(i32, @intCast(y)), .w = 1, .h = 1 }, color);
    };
}

/// How a long title is cut: a name keeps its start and ends in ~; a path keeps its end, after
/// "...", so a deep folder shows its last name. A suffix, such as the input language, stays
/// whole after the cut.
pub const TitleFit = struct {
    keep: fitting.Keep = .start,
    suffix: []const u8 = "",
    /// How far a long title has scrolled to the left. See marquee.zig.
    moved: i32 = 0,

    fn options(self: TitleFit) fitting.Options {
        return .{ .keep = self.keep, .suffix = self.suffix, .marker = if (self.keep == .end) "..." else "~" };
    }
};

/// How many pixels of a title don't fit, for a Marquee.
pub fn titleOverflow(title: []const u8) i32 {
    return marquees.Marquee.overflow(title, title_room * mono.advance);
}

/// From this charge down, in percent, its number has the highlight colour.
const low_battery = @import("low_battery.zig").reminder_from;

/// A title, and its suffix, in title_room cells.
pub fn fittedTitle(title: []const u8, how: TitleFit, buffer: *[4 * title_room]u8) []const u8 {
    return fitting.fit(title, title_room, how.options(), buffer);
}

/// The charge at the right end of the title bar.
fn drawBattery(canvas: *Canvas, theme: *const Theme, status: DeviceStatus) void {
    const top = @divTrunc(title_bar_height - mono.cap_height, 2);
    var buffer: [4]u8 = undefined;
    const on_charger = !status.battery_unknown and (status.charging or status.plugged);
    const is_low = !on_charger and !status.battery_unknown and status.battery <= low_battery;
    const battery = if (status.battery_unknown) "--%" else std.fmt.bufPrint(&buffer, "{d}{s}", .{ status.battery, if (on_charger) "" else "%" }) catch unreachable;
    mono.drawRightAligned(canvas, status_right - if (on_charger) mono.advance else 0, top, battery, if (is_low) theme.highlight else theme.text);
    // In the highlight colour while the battery takes current, and muted when it is full.
    if (on_charger) drawBolt(canvas, status_right - mono.advance + 1, top, if (status.charging) theme.highlight else theme.icon);
}

/// Title on the left, cut before the device status; signal strength, time and battery on the
/// right.
pub fn drawTitleBar(canvas: *Canvas, theme: *const Theme, title: []const u8, status: DeviceStatus) void {
    drawTitleBarWith(canvas, theme, title, .{}, status);
}

/// The title bar, with a title that keeps its end or a suffix when it is cut.
pub fn drawTitleBarWith(canvas: *Canvas, theme: *const Theme, title: []const u8, how: TitleFit, status: DeviceStatus) void {
    canvas.fill(.{ .x = 0, .y = 0, .w = canvases.width, .h = title_bar_height }, theme.background);
    canvas.fill(.{ .x = 0, .y = title_bar_height, .w = canvases.width, .h = 1 }, theme.main);

    const top = @divTrunc(title_bar_height - mono.cap_height, 2);
    if (how.moved > 0) {
        marquees.drawLine(canvas, title_x, top, title_room * mono.advance, title, how.moved, theme.highlight);
    } else {
        var title_buffer: [4 * title_room]u8 = undefined;
        mono.draw(canvas, title_x, top, fittedTitle(title, how, &title_buffer), theme.highlight);
    }

    drawBattery(canvas, theme, status);

    var clock_buffer: [5]u8 = undefined;
    const clock = std.fmt.bufPrint(&clock_buffer, "{d:0>2}:{d:0>2}", .{ status.clock[0], status.clock[1] }) catch unreachable;
    mono.drawRightAligned(canvas, clock_right, top, clock, theme.text);
    drawSignalStrength(canvas, theme, signal_x, top + mono.cap_height, status.wifi);
}

const notice: Rect = .{ .x = 8, .y = hint_bar_top - 38, .w = canvases.width - 16, .h = 34 };
/// The room of the text and the bar of a notice.
const notice_left = notice.x + 8;
const notice_right = notice.x + notice.w - 8;
const notice_text_top = notice.y + 8;
/// Cells of the text of a message.
pub const message_room: usize = @intCast(@divTrunc(notice_right - notice_left, mono.advance));

/// The empty box of a notice over the bottom of the screen.
fn drawNoticeBox(canvas: *Canvas, theme: *const Theme) void {
    canvas.fill(notice, theme.main);
    canvas.fill(.{ .x = notice.x + 1, .y = notice.y + 1, .w = notice.w - 2, .h = notice.h - 2 }, theme.tile);
}

/// The box of a notice, with a bar of which `part` of `whole` is filled.
fn drawNotice(canvas: *Canvas, theme: *const Theme, part: u32, whole: u32, color: canvases.Color) void {
    drawNoticeBox(canvas, theme);
    const track: Rect = .{ .x = notice_left, .y = notice.y + notice.h - 9, .w = notice_right - notice_left, .h = 3 };
    canvas.fill(track, theme.background);
    const filled = @divTrunc(track.w * @as(i32, @intCast(part)), @as(i32, @intCast(whole)));
    canvas.fill(.{ .x = track.x, .y = track.y, .w = filled, .h = track.h }, color);
}

/// What a held Esc or Tab is about to do, with a bar that fills until it does.
pub fn drawHoldNotice(canvas: *Canvas, theme: *const Theme, hold: events.Hold) void {
    const ms = std.math.clamp(hold.ms, events.tap_ms, events.hold_ms);
    drawNotice(canvas, theme, ms - events.tap_ms, events.hold_ms - events.tap_ms, theme.highlight);
    const key = if (hold.key == .esc) "Esc" else "Tab";
    const badge_width = mono.measure(key) + 8;
    canvas.fill(.{ .x = notice_left, .y = notice_text_top - 2, .w = badge_width, .h = mono.cap_height + 5 }, theme.main);
    mono.draw(canvas, notice_left + 4, notice_text_top, key, theme.text_on_main);
    mono.draw(canvas, notice_left + badge_width + 5, notice_text_top, if (hold.key == .esc) "Hold to Go Home" else "Hold to Lock", theme.text);
    var buffer: [8]u8 = undefined;
    const seconds = std.fmt.bufPrint(&buffer, "{d} s", .{std.math.divCeil(u32, events.hold_ms - ms, 1000) catch unreachable}) catch unreachable;
    mono.drawRightAligned(canvas, notice_right, notice_text_top, seconds, theme.highlight);
}

/// A message of one line, of at most `message_room` cells.
pub fn drawMessage(canvas: *Canvas, theme: *const Theme, text: []const u8) void {
    drawNoticeBox(canvas, theme);
    mono.draw(canvas, notice_left, notice.y + @divTrunc(notice.h - mono.cap_height, 2), text, theme.text);
}

const warning_box: Rect = .{ .x = 20, .y = content.y + 32, .w = canvases.width - 40, .h = 70 };
/// Cells of a line in the box of a battery warning.
const warning_room: usize = @intCast(@divTrunc(warning_box.w - 20, mono.advance));
/// It takes the place of the title, so that it can stay without covering what the app shows. The clock stays too.
const low_battery_text = "Connect the charger.";

/// Cells of the widest charge: 100%, or 100 and the bolt.
const charge_room = 4;

/// The seconds until an empty battery turns the device off, with room for two digits.
const empty_battery_text = "Off in {d} s. Connect the charger.";
const empty_battery_room = std.fmt.comptimePrint(empty_battery_text, .{15}).len;

/// What the system says about a low battery. Only the reminder has a box, as it takes the keys. The others let the app have them, so
/// they stay in the title bar: nobody may choose something behind them that can't be seen. The charge beside them is the one of the
/// device: an app can draw a title bar of its own, with a charge that it made up.
pub fn drawBatteryWarning(canvas: *Canvas, theme: *const Theme, warning: events.LowBattery, status: DeviceStatus) void {
    if (warning == .none) return;
    // The clock begins under the count, and would look cut.
    const charge_x = if (warning == .count) 0 else status_right - charge_room * mono.advance;
    canvas.fill(.{ .x = charge_x, .y = 0, .w = canvases.width - charge_x, .h = title_bar_height }, theme.background);
    drawBattery(canvas, theme, status);
    if (warning == .low) {
        // The title can be longer than the strip.
        canvas.fill(.{ .x = 0, .y = 0, .w = title_x + title_room * mono.advance, .h = title_bar_height }, theme.background);
        canvas.fill(.{ .x = 0, .y = 0, .w = title_x + mono.measure(low_battery_text) + title_x, .h = title_bar_height }, theme.highlight);
        return mono.draw(canvas, title_x, @divTrunc(title_bar_height - mono.cap_height, 2), low_battery_text, theme.background);
    }
    if (warning == .count) {
        const width = title_x + @as(i32, empty_battery_room) * mono.advance + title_x;
        canvas.fill(.{ .x = 0, .y = 0, .w = width, .h = title_bar_height }, theme.highlight);
        var buffer: [empty_battery_room + 1]u8 = undefined;
        const text = std.fmt.bufPrint(&buffer, empty_battery_text, .{warning.count}) catch unreachable;
        return mono.draw(canvas, title_x, @divTrunc(title_bar_height - mono.cap_height, 2), text, theme.background);
    }
    canvas.fill(warning_box, theme.tile);
    canvas.stroke(warning_box, 1, theme.highlight);
    const x = warning_box.x + 10;
    var buffer: [warning_room]u8 = undefined;
    const lines: [2][]const u8 = switch (warning) {
        .reminder => |percent| .{ std.fmt.bufPrint(&buffer, "{d}% is left.", .{percent}) catch unreachable, low_battery_text },
        .none, .low, .count => unreachable,
    };
    mono.draw(canvas, x, warning_box.y + 11, "Low Battery", theme.highlight);
    for (lines, 0..) |line, row| mono.draw(canvas, x, warning_box.y + 31 + 17 * @as(i32, @intCast(row)), line, if (row == 0) theme.name else theme.text);
    if (warning == .reminder) drawHintBar(canvas, theme, &.{.{ .key = "Ent", .action = "Close" }}, null);
}

/// The volume or the brightness that an orange key has just set. Without sound the bar is
/// quieter: it shows the volume that comes back.
pub fn drawLevelNotice(canvas: *Canvas, theme: *const Theme, level: events.Level) void {
    drawNotice(canvas, theme, level.percent, 100, if (level.kind == .muted) theme.icon else theme.highlight);
    mono.draw(canvas, notice_left, notice_text_top, switch (level.kind) {
        .volume => "Volume",
        .muted => "Muted",
        .brightness => "Brightness",
    }, theme.text);
    var buffer: [8]u8 = undefined;
    const percent = std.fmt.bufPrint(&buffer, "{d}%", .{level.percent}) catch unreachable;
    mono.drawRightAligned(canvas, notice_right, notice_text_top, percent, if (level.kind == .muted) theme.text else theme.highlight);
}

/// The keys of this screen and their actions, and the page indicator.
pub fn drawHintBar(canvas: *Canvas, theme: *const Theme, hints: []const Hint, pages: ?PageIndicator) void {
    drawHintBarWith(canvas, theme, hints, pages, .{});
}

/// The hint bar with gaps of its own.
pub fn drawHintBarWith(canvas: *Canvas, theme: *const Theme, hints: []const Hint, pages: ?PageIndicator, spacing: BarSpacing) void {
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
        mono.draw(canvas, x + badge_width + spacing.action, text_top, hint.action, theme.text);
        x += hintWidthWith(hint, spacing);
    }

    var indicator = pages orelse return;
    indicator.step = spacing.dot;
    if (!indicator.hasDots(roomForPagesWith(hints, spacing))) {
        var buffer: [16]u8 = undefined;
        return mono.drawRightAligned(canvas, canvases.width - 4, text_top, indicator.text(&buffer), theme.highlight);
    }
    for (0..indicator.count) |page| {
        const from_right: i32 = @intCast((indicator.count - 1 - page) * indicator.step);
        const color = if (page == indicator.current) theme.highlight else theme.main;
        canvas.fill(.{ .x = canvases.width - 10 - from_right, .y = hint_bar_top + 8, .w = 4, .h = 4 }, color);
    }
}

/// The room for the name of a tile, whole letters of it.
fn nameRoom(width: i32) i32 {
    return @divTrunc(width - 13, mono.advance) * mono.advance;
}

/// How many pixels of a name don't fit its tile, for a Marquee.
pub fn tileOverflow(width: i32, name: []const u8) i32 {
    return marquees.Marquee.overflow(name, nameRoom(width));
}

/// What a tile shows above its name: an icon in one colour, or a picture in those of the theme.
pub const TileIcon = union(enum) {
    bitmap: *const icons.Bitmap,
    picture: *const pictures.Picture,
};

/// A tile with an icon read at run time, such as that of an installed app. A name that doesn't
/// fit is cut and ends in ~, as short file names once did, until it has moved to the left.
pub fn drawTileWith(
    canvas: *Canvas,
    theme: *const Theme,
    rect: Rect,
    icon: TileIcon,
    name: []const u8,
    is_selected: bool,
    moved: i32,
) void {
    const icon_x = rect.x + 8;
    const icon_y = rect.y + 8;
    // A picture is larger than an icon, and fills more of the corner.
    const picture_x = rect.x + 7;
    const picture_y = rect.y + 7;
    const name_x = rect.x + 9;
    const name_y = rect.y + 44;
    const name_room = nameRoom(rect.w);

    if (!is_selected) {
        canvas.fill(rect, theme.tile);
        canvas.strokeCorners(rect, 4, theme.main);
        switch (icon) {
            .bitmap => |bitmap| bitmap.draw(canvas, icon_x, icon_y, theme.icon),
            .picture => |picture| picture.draw(canvas, picture_x, picture_y, .on(theme, .tile)),
        }
        marquees.drawLine(canvas, name_x, name_y, name_room, name, moved, theme.name);
        return;
    }
    canvas.fill(rect, theme.selected_tile);
    switch (theme.selected) {
        .fill => {
            canvas.strokeCorners(rect, 4, theme.highlight);
            switch (icon) {
                .bitmap => |bitmap| bitmap.draw(canvas, icon_x, icon_y, theme.text_on_main),
                .picture => |picture| picture.draw(canvas, picture_x, picture_y, .on(theme, .selected)),
            }
            marquees.drawLine(canvas, name_x, name_y, name_room, name, moved, theme.text_on_main);
        },
        .frame => {
            const padding = 2;
            const side = icons.size + 2 * padding;
            canvas.stroke(rect, 2, theme.main);
            switch (icon) {
                .bitmap => |bitmap| {
                    canvas.fill(.{ .x = icon_x - padding, .y = icon_y - padding, .w = side, .h = side }, theme.main);
                    bitmap.draw(canvas, icon_x, icon_y, theme.text_on_main);
                },
                // It has tones of its own, which a square behind it would hide.
                .picture => |picture| picture.draw(canvas, picture_x, picture_y, .on(theme, .selected)),
            }
            marquees.drawLine(canvas, name_x, name_y, name_room, name, moved, theme.name);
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
    drawTileWith(canvas, theme, rect, .{ .bitmap = &icon.bitmap() }, name, is_selected, 0);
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

test "a title has a fixed share of the bar, ends in ~ when cut, and leaves a clear space" {
    var buffer: [4 * title_room]u8 = undefined;
    const whole = "files / ~/projects/qub";
    try std.testing.expectEqualStrings(whole, fittedTitle(whole, .{}, &buffer));
    try std.testing.expectEqualStrings("files / ~/projects/qu~", fittedTitle(whole ++ "x", .{}, &buffer));
    // A Chinese character takes two cells, and one that would cross the cut is left out.
    const word = "\u{4f60}\u{597d}\u{4f60}\u{597d}\u{4f60}\u{597d}";
    try std.testing.expectEqualStrings("notes / " ++ word ++ "~", fittedTitle("notes / " ++ word ++ "\u{597d}\u{4f60}", .{}, &buffer));
    // The longest title ends three cells before the signal strength, and more before the clock.
    const room: i32 = title_room;
    try std.testing.expect(title_x + mono.advance * (room + 3) <= signal_x);
}

test "the warning at 4% leaves nothing of a title, however long that is" {
    for ([_]themes.BuiltIn{ .default, .orange }) |built_in| {
        const test_theme = built_in.load();
        const long = "ABCDEFGHIJKLMNOPQRSTUVWXYZ";
        for ([_]struct { []const u8, i32 }{ .{ "Notes", 0 }, .{ long[0..title_room], 0 }, .{ long, 0 }, .{ long, 7 } }) |title| {
            expected.clear(test_theme.background);
            drawTitleBar(&expected, &test_theme, "", .{});
            drawBatteryWarning(&expected, &test_theme, .low, .{});
            drawn.clear(test_theme.background);
            drawTitleBarWith(&drawn, &test_theme, title[0], .{ .moved = title[1] }, .{});
            drawBatteryWarning(&drawn, &test_theme, .low, .{});
            try std.testing.expect(samePart(.{ .x = 0, .y = 0, .w = canvases.width, .h = canvases.height }));
        }
    }
}

test "the count of an empty battery stays in the title bar, with the charge beside it" {
    for ([_]themes.BuiltIn{ .default, .orange }) |built_in| {
        const test_theme = built_in.load();
        const charge: Rect = .{ .x = canvases.width - title_x - 2 * mono.advance, .y = 0, .w = title_x + 2 * mono.advance, .h = title_bar_height };
        for ([_]u8{ 15, 9, 0 }) |seconds| {
            for ([_][]const u8{ "", "ABCDEFGHIJKLMNOPQRSTUVWXYZ" }, [_]*Canvas{ &expected, &drawn }) |title, canvas| {
                canvas.clear(test_theme.tile);
                drawTitleBar(canvas, &test_theme, title, .{ .battery = 3 });
            }
            // Behind it an app may ask something, and its keys work.
            drawBatteryWarning(&drawn, &test_theme, .{ .count = seconds }, .{ .battery = 3 });
            try std.testing.expect(samePart(.{ .x = 0, .y = title_bar_height, .w = canvases.width, .h = canvases.height - title_bar_height }));
            try std.testing.expect(samePart(charge));
            // Nothing of the title or the clock is left.
            drawBatteryWarning(&expected, &test_theme, .{ .count = seconds }, .{ .battery = 3 });
            try std.testing.expect(samePart(.{ .x = 0, .y = 0, .w = canvases.width, .h = canvases.height }));
        }
    }
}

test "beside a warning stands the charge of the device, also when the app shows one that it made up" {
    for ([_]themes.BuiltIn{ .default, .orange }) |built_in| {
        const test_theme = built_in.load();
        for ([_]struct { events.LowBattery, u8 }{ .{ .{ .reminder = 20 }, 20 }, .{ .low, 4 }, .{ .{ .count = 15 }, 3 } }) |case| {
            const status: DeviceStatus = .{ .battery = case[1] };
            expected.clear(test_theme.background);
            drawTitleBar(&expected, &test_theme, "", status);
            drawBatteryWarning(&expected, &test_theme, case[0], status);
            // It is there, and looks as without a warning.
            drawn.clear(test_theme.background);
            drawTitleBar(&drawn, &test_theme, "", status);
            try std.testing.expect(samePart(.{ .x = status_right - charge_room * mono.advance, .y = 0, .w = charge_room * mono.advance + 4, .h = title_bar_height }));
            for ([_]DeviceStatus{ .{ .battery = 82 }, .{ .battery = 100, .charging = true, .plugged = true }, .{ .battery = 100, .plugged = true }, .{ .battery = 100 }, .{ .battery_unknown = true } }) |made_up| {
                var other = made_up;
                // The count leaves nothing of the clock either.
                if (case[0] == .count) other.clock = .{ 23, 58 };
                drawn.clear(test_theme.background);
                drawTitleBar(&drawn, &test_theme, "", other);
                drawBatteryWarning(&drawn, &test_theme, case[0], status);
                try std.testing.expect(samePart(.{ .x = 0, .y = 0, .w = canvases.width, .h = canvases.height }));
            }
        }
    }
}

test "a path in the title keeps its end, and a suffix stays whole" {
    var buffer: [4 * title_room]u8 = undefined;
    try std.testing.expectEqualStrings("...bix/apps/files/src/", fittedTitle("~/projects/qubix/apps/files/src/", .{ .keep = .end }, &buffer));
    try std.testing.expectEqualStrings("...b/c/d/e/f/g/h 40 EN", fittedTitle("~/a/b/c/d/e/f/g/h", .{ .keep = .end, .suffix = " 40 EN" }, &buffer));
    try std.testing.expectEqualStrings("calc rad real EN", fittedTitle("calc rad real", .{ .suffix = " EN" }, &buffer));
}

// Too large for the stack.
var drawn: Canvas = .{};
var expected: Canvas = .{};

/// Whether a part of the screen is the same in both canvases.
fn samePart(part: Rect) bool {
    const scale: usize = drawn.scale;
    for (0..canvases.height * scale) |y| for (0..canvases.width * scale) |x| {
        if (!part.contains(@intCast(x / scale), @intCast(y / scale))) continue;
        const index = y * canvases.width * scale + x;
        if (!std.meta.eql(drawn.pixels[index], expected.pixels[index])) return false;
    };
    return true;
}

test "a long name is cut to fit its tile, and scrolled it shows its end" {
    const test_theme = themes.BuiltIn.default.load();
    const tile: Rect = .{ .x = 4, .y = 22, .w = 102, .h = 62 };
    try std.testing.expectEqual(0, tileOverflow(tile.w, "field-notes"));
    const overflow = tileOverflow(tile.w, "christmas-tree");
    try std.testing.expectEqual(3 * mono.advance, overflow);
    const icon = icons.Icon.apps.bitmap();
    drawn.clear(test_theme.background);
    expected.clear(test_theme.background);
    drawTileWith(&drawn, &test_theme, tile, .{ .bitmap = &icon }, "christmas-tree", true, 0);
    drawTileWith(&expected, &test_theme, tile, .{ .bitmap = &icon }, "christmas-~", true, 0);
    try std.testing.expect(samePart(.{ .x = 0, .y = 0, .w = canvases.width, .h = canvases.height }));
    drawTileWith(&drawn, &test_theme, tile, .{ .bitmap = &icon }, "christmas-tree", true, overflow);
    drawTileWith(&expected, &test_theme, tile, .{ .bitmap = &icon }, "istmas-tree", true, 0);
    // The letter before the first one leans a pixel into the room.
    try std.testing.expect(samePart(.{ .x = 0, .y = 0, .w = canvases.width, .h = canvases.height }));
}

test "many pages show as a number, and so do dots that would reach the hints" {
    const test_theme = themes.BuiltIn.default.load();
    const hints = [_]Hint{ .{ .key = "Ent", .action = "Open" }, .{ .key = "Tab", .action = "Menu" }, .{ .key = "Spc", .action = "Find" } };
    const room = roomForPages(&hints);
    try std.testing.expect((PageIndicator{ .count = 9, .current = 0 }).hasDots(room));
    try std.testing.expect(!(PageIndicator{ .count = 10, .current = 0 }).hasDots(room));
    try std.testing.expect((PageIndicator{ .count = 12, .current = 0 }).hasDots(canvases.width));
    try std.testing.expect(!(PageIndicator{ .count = 13, .current = 0 }).hasDots(canvases.width));
    var buffer: [16]u8 = undefined;
    const many: PageIndicator = .{ .count = 18, .current = 6 };
    try std.testing.expectEqualStrings("7/18", many.text(&buffer));
    // The number stays clear of Home's hints, also on the last of the most pages.
    try std.testing.expect((PageIndicator{ .count = 32, .current = 0 }).width(room) < room);
    drawn.clear(test_theme.background);
    drawHintBar(&drawn, &test_theme, &hints, many);
    expected.clear(test_theme.background);
    drawHintBar(&expected, &test_theme, &hints, null);
    try std.testing.expect(samePart(.{ .x = 0, .y = 0, .w = canvases.width - many.width(room), .h = canvases.height }));
    try std.testing.expect(!samePart(.{ .x = 0, .y = 0, .w = canvases.width, .h = canvases.height }));
}

test "Home's four hints leave room for six dots, or for the longest page number" {
    const test_theme = themes.BuiltIn.default.load();
    const hints = [_]Hint{ .{ .key = "Ent", .action = "Open" }, .{ .key = "Tab", .action = "Menu" }, .{ .key = "Spc", .action = "Find" }, .{ .key = "A", .action = "All" } };
    const last: PageIndicator = .{ .count = 32, .current = 31 };
    for ([_]PageIndicator{ .{ .count = 1, .current = 0 }, .{ .count = 6, .current = 5 }, .{ .count = 7, .current = 6 }, .{ .count = 14, .current = 11 }, last }) |pages| {
        drawn.clear(test_theme.background);
        drawHintBarWith(&drawn, &test_theme, &hints, pages, .tight);
        expected.clear(test_theme.background);
        drawHintBarWith(&expected, &test_theme, &hints, null, .tight);
        // The hints are whole, with a clear space after them, and the pages show.
        const hints_right = canvases.width - roomForPagesWith(&hints, .tight);
        try std.testing.expect(samePart(.{ .x = 0, .y = 0, .w = hints_right, .h = canvases.height }));
        try std.testing.expect(!samePart(.{ .x = hints_right, .y = 0, .w = canvases.width - hints_right, .h = canvases.height }));
        // The last pixels of the bar stay empty too: nothing is cut there.
        try std.testing.expect(samePart(.{ .x = canvases.width - 3, .y = 0, .w = 3, .h = canvases.height }));
    }
    const room = roomForPagesWith(&hints, .tight);
    try std.testing.expect((PageIndicator{ .count = 6, .current = 0, .step = BarSpacing.tight.dot }).hasDots(room));
    try std.testing.expect(!(PageIndicator{ .count = 7, .current = 0, .step = BarSpacing.tight.dot }).hasDots(room));
}
