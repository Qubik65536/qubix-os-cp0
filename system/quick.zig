//! Quick Controls: the first six settings of the saved order, changed in place from Home.

const std = @import("std");
const kit = @import("kit");
const everywhere = @import("home.zig").everywhere;

const settings = kit.settings;
const Control = settings.Control;
const Values = settings.Values;

const row_left = 4;
const row_top = 21;
const row_step = 22;
const row_height = 20;
const label_left = 14;
const value_right = kit.width - 15;
const switch_left = 225;
const switch_width = 25;
const switch_height = 11;
const knob_width = 9;
const track_left = 122;
const track_width = 129;
const track_height = 5;
const slider_knob_width = 4;
const slider_knob_height = 9;

/// What a key does here. Fn+F/X/Z/C arrive as the arrow keys.
const Key = enum { up, down, lower, raise };

fn keyOf(event: kit.KeyEvent) ?Key {
    return switch (event.key) {
        .named => |named| switch (named) {
            .up => .up,
            .down => .down,
            .left => .lower,
            .right => .raise,
            else => null,
        },
        .character => |character| switch (character) {
            'f' => .up,
            'x' => .down,
            'z' => .lower,
            'c' => .raise,
            else => null,
        },
    };
}

/// The colours of a row, which depend on whether it is selected and how the theme shows a
/// selection: text and the knob of a slider, and the filled part of its track.
const Ink = struct { text: kit.Color, fill: kit.Color };

fn inkOf(theme: *const kit.Theme, is_selected: bool) Ink {
    const filled = is_selected and theme.selected == .fill;
    return .{ .text = if (filled) theme.text_on_main else theme.name, .fill = if (is_selected) theme.highlight else theme.icon };
}

fn drawSwitch(canvas: *kit.Canvas, theme: *const kit.Theme, top: i32, on: bool) void {
    const rect: kit.Rect = .{ .x = switch_left, .y = top + 4, .w = switch_width, .h = switch_height };
    canvas.fill(rect, theme.background);
    const knob_left = if (on) rect.x + rect.w - knob_width - 2 else rect.x + 2;
    canvas.fill(.{ .x = knob_left, .y = rect.y + 2, .w = knob_width, .h = rect.h - 4 }, if (on) theme.highlight else theme.text);
}

fn drawSlider(canvas: *kit.Canvas, theme: *const kit.Theme, top: i32, percent: u8, ink: Ink) void {
    const track: kit.Rect = .{ .x = track_left, .y = top + 8, .w = track_width, .h = track_height };
    canvas.fill(track, theme.background);
    const filled = @divTrunc(track_width * @as(i32, percent), 100);
    canvas.fill(.{ .x = track.x, .y = track.y, .w = filled, .h = track.h }, ink.fill);
    const knob_left = std.math.clamp(track.x + filled - slider_knob_width / 2, track.x, track.x + track.w - slider_knob_width);
    canvas.fill(.{ .x = knob_left, .y = top + 6, .w = slider_knob_width, .h = slider_knob_height }, ink.text);
}

/// Lower case, as the names on Home.
fn lower(text: []const u8, buffer: []u8) []const u8 {
    return std.ascii.lowerString(buffer[0..text.len], text);
}

fn drawRow(canvas: *kit.Canvas, theme: *const kit.Theme, values: *const Values, control: Control, index: usize, is_selected: bool) void {
    const top = row_top + @as(i32, @intCast(index)) * row_step;
    const rect: kit.Rect = .{ .x = row_left, .y = top, .w = kit.width - 2 * row_left, .h = row_height };
    if (!is_selected) {
        canvas.fill(rect, theme.tile);
        canvas.strokeCorners(rect, 4, theme.main);
    } else {
        canvas.fill(rect, theme.selected_tile);
        switch (theme.selected) {
            .fill => canvas.strokeCorners(rect, 4, theme.highlight),
            .frame => canvas.stroke(rect, 2, theme.main),
        }
    }
    const ink = inkOf(theme, is_selected);
    const text_top = top + @divTrunc(row_height - kit.mono.cap_height, 2);
    var label: [16]u8 = undefined;
    kit.mono.draw(canvas, label_left, text_top, lower(control.label(), &label), ink.text);
    var value_buffer: [8]u8 = undefined;
    var shown: [8]u8 = undefined;
    kit.mono.drawRightAligned(canvas, value_right, text_top, lower(values.describe(control, &value_buffer), &shown), ink.text);
    switch (control) {
        .brightness => drawSlider(canvas, theme, top, values.brightness, ink),
        .volume => drawSlider(canvas, theme, top, values.volume, ink),
        inline else => |switch_control| drawSwitch(canvas, theme, top, @field(values, @tagName(switch_control))),
    }
}

pub const Quick = struct {
    selected: usize = 0,

    /// Moves, or changes the selected value. Returns whether a value changed, so that it can
    /// be saved.
    pub fn handleKey(self: *Quick, event: kit.KeyEvent, values: *Values) bool {
        if (!event.down or event.ctrl or event.alt) return false;
        switch (keyOf(event) orelse return false) {
            .up => self.selected -|= 1,
            .down => self.selected = @min(self.selected + 1, settings.panel_rows - 1),
            .lower, .raise => |key| {
                const before = values.*;
                values.change(values.quick_controls[self.selected], key == .raise);
                return !std.meta.eql(before, values.*);
            },
        }
        return false;
    }

    pub fn render(self: *const Quick, canvas: *kit.Canvas, context: kit.Context, values: *const Values) void {
        const theme = context.theme;
        for (values.quick_controls[0..settings.panel_rows], 0..) |control, index| drawRow(canvas, theme, values, control, index, index == self.selected);
        kit.widgets.drawTitleBar(canvas, theme, "quick controls", context.status);
        const hints = [_]kit.widgets.Hint{
            .{ .key = "f/x", .action = "move" },
            .{ .key = "z/c", .action = "adjust" },
            .{ .key = "esc", .action = "back" },
        };
        kit.help.offer(context, &hints, &everywhere);
        kit.widgets.drawHintBar(canvas, theme, &hints, null);
    }
};

fn press(quick: *Quick, values: *Values, keys: []const u8) void {
    for (keys) |character| _ = quick.handleKey(.{ .key = .{ .character = character }, .down = true }, values);
}

test "the panel moves over six rows and changes values in place" {
    var quick: Quick = .{};
    var values: Values = .{};
    press(&quick, &values, "fxxxxxxxx");
    try std.testing.expectEqual(settings.panel_rows - 1, quick.selected);
    // The sixth row of the default order is volume.
    press(&quick, &values, "cc");
    try std.testing.expectEqual(70, values.volume);
    press(&quick, &values, "fz");
    try std.testing.expectEqual(60, values.brightness);
    press(&quick, &values, "fffc");
    try std.testing.expect(values.bluetooth);
}

test "a custom order shows its first six" {
    var quick: Quick = .{};
    var values: Values = .{};
    std.mem.swap(Control, &values.quick_controls[0], &values.quick_controls[6]);
    press(&quick, &values, "c");
    try std.testing.expect(values.ext_power);
    try std.testing.expect(!quick.handleKey(.{ .key = .{ .character = 'c' }, .down = true }, &values));
    try std.testing.expect(quick.handleKey(.{ .key = .{ .named = .left }, .down = true }, &values));
    try std.testing.expect(!values.ext_power);
}

var test_canvas: kit.Canvas = .{};

test "every control renders in both themes" {
    for ([_]kit.BuiltInTheme{ .default, .orange }) |name| {
        const theme = name.load();
        var values: Values = .{ .brightness = 10, .volume = 100, .mute = true };
        for (0..2) |_| {
            for (0..settings.panel_rows) |row| (Quick{ .selected = row }).render(&test_canvas, .{ .theme = &theme, .status = .{} }, &values);
            std.mem.reverse(Control, &values.quick_controls);
        }
    }
}
