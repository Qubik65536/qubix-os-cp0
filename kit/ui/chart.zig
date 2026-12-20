//! Chart: values as bars or points over a baseline, one of them marked by a cursor. A sample
//! that wasn't taken leaves a gap, and values that reach a threshold stand out.

const std = @import("std");
const canvases = @import("../canvas.zig");
const themes = @import("../theme.zig");
const elements = @import("element.zig");
const Ui = @import("ui.zig").Ui;

const Canvas = canvases.Canvas;
const Rect = canvases.Rect;
const Theme = themes.Theme;
const Element = elements.Element;

pub const ChartStyle = enum { bars, points };

/// The most values a chart shows. They are copied into the frame.
pub const max_values = 128;
/// The side of a point.
const point_size = 5;
/// A sample that wasn't taken, such as a second in which a receiver didn't listen: its slot
/// stays empty, so the chart shows a gap instead of a value that was never measured.
pub const missing = std.math.minInt(i32);

pub const ChartOptions = struct {
    /// The values at the baseline and at the top. Values outside are drawn at the edge.
    low: i32,
    high: i32,
    /// The value marked in the highlight colour, such as the one a readout shows.
    cursor: ?usize = null,
    /// Values at or above it are drawn in the highlight colour too, such as levels that reach
    /// a trigger.
    threshold: ?i32 = null,
    style: ChartStyle = .bars,
    disabled: bool = false,
};

const Data = struct {
    values: [max_values]i32,
    count: usize,
    options: ChartOptions,
};

/// The height of a value above the baseline, in a chart this high.
fn heightOf(value: i32, options: ChartOptions, room: i32) i32 {
    if (options.high <= options.low) return 0;
    const clamped = std.math.clamp(value, options.low, options.high);
    return @divTrunc((clamped - options.low) * room, options.high - options.low);
}

fn draw(data: Data, canvas: *Canvas, rect: Rect, theme: *const Theme) void {
    const options = data.options;
    const muted = elements.Role.muted.of(theme);
    if (data.count > 0) {
        // Each value has a slot; a bar fills its slot but for the gap to the next.
        const gap = elements.Space.medium.pixels();
        const slot = @divTrunc(rect.w + gap, @as(i32, @intCast(data.count)));
        const room = rect.h - 1;
        const bottom = rect.y + room;
        for (data.values[0..data.count], 0..) |value, index| {
            if (value == missing) continue;
            const reached = if (options.threshold) |threshold| value >= threshold else false;
            const lit = (options.cursor == index or reached) and !options.disabled;
            const color = if (options.disabled) muted else if (lit) theme.highlight else theme.main;
            const x = rect.x + @as(i32, @intCast(index)) * slot;
            const height = heightOf(value, options, room);
            switch (options.style) {
                .bars => canvas.fill(.{ .x = x, .y = bottom - height, .w = slot - gap, .h = height }, color),
                .points => canvas.fill(.{ .x = x + @divTrunc(slot - gap - point_size, 2), .y = bottom - height - @divTrunc(point_size, 2), .w = point_size, .h = point_size }, color),
            }
        }
    }
    canvas.fill(.{ .x = rect.x, .y = rect.y + rect.h - 1, .w = rect.w, .h = 1 }, muted);
}

/// Values over time, such as the strength of a signal. It grows to the room it is given.
pub fn chart(ui: *Ui, values: []const i32, options: ChartOptions) *Element {
    var data: Data = .{ .values = undefined, .count = @min(values.len, max_values), .options = options };
    @memcpy(data.values[0..data.count], values[0..data.count]);
    return ui.paint(data, draw).grow();
}

// Too large for the stack.
var test_canvas: Canvas = .{};

fn at(x: i32, y: i32) canvases.Color {
    return test_canvas.pixels[@intCast(y * canvases.width + x)];
}

test "a chart draws values to scale, marks the cursor and mutes when disabled" {
    for ([_]themes.BuiltIn{ .default, .orange }) |name| {
        const theme = name.load();
        var ui: Ui = .begin(&test_canvas, .{ .theme = &theme, .status = .{} });
        test_canvas.clear(theme.background);
        // Out of range values stop at the edges.
        const shown = chart(&ui, &.{ -80, -60, -40, 0 }, .{ .low = -80, .high = -40, .cursor = 1 });
        ui.add(ui.box().size(64, 41).child(shown));
        ui.end();
        const rect = shown.rect;
        const bottom = rect.y + rect.h - 1;
        try std.testing.expectEqual(theme.wallpaper, at(rect.x, bottom));
        // Four slots of 18: bars of 10 and gaps of 8. The second is half as high as the room.
        try std.testing.expectEqual(theme.background, at(rect.x + 2, bottom - 1));
        try std.testing.expectEqual(theme.highlight, at(rect.x + 18, bottom - 20));
        try std.testing.expectEqual(theme.background, at(rect.x + 18, bottom - 21));
        try std.testing.expectEqual(theme.main, at(rect.x + 36, rect.y));
        try std.testing.expectEqual(theme.main, at(rect.x + 54, rect.y));
        try std.testing.expectEqual(theme.background, at(rect.x + 28, bottom - 1));
    }
    const theme = themes.BuiltIn.default.load();
    var ui: Ui = .begin(&test_canvas, .{ .theme = &theme, .status = .{} });
    test_canvas.clear(theme.background);
    const points = chart(&ui, &.{ -80, -40 }, .{ .low = -80, .high = -40, .cursor = 0, .style = .points, .disabled = true });
    ui.add(ui.box().size(40, 41).child(points));
    ui.end();
    // A point sits on its value, in the muted colour, and the cursor isn't lit.
    try std.testing.expectEqual(theme.wallpaper, at(points.rect.x + 30, points.rect.y));
    try std.testing.expectEqual(theme.background, at(points.rect.x + 30, points.rect.y + 20));
}

test "a missing sample leaves a gap, and values at the threshold are lit" {
    const theme = themes.BuiltIn.default.load();
    var ui: Ui = .begin(&test_canvas, .{ .theme = &theme, .status = .{} });
    test_canvas.clear(theme.background);
    const shown = chart(&ui, &.{ -50, missing, -70, -60 }, .{ .low = -80, .high = -40, .threshold = -60 });
    ui.add(ui.box().size(64, 41).child(shown));
    ui.end();
    const rect = shown.rect;
    const bottom = rect.y + rect.h - 1;
    // Slots of 18: the first and the last reach the threshold, the second has nothing, and the
    // third is below it. The baseline runs under the gap all the same.
    try std.testing.expectEqual(theme.highlight, at(rect.x + 2, bottom - 1));
    try std.testing.expectEqual(theme.background, at(rect.x + 20, bottom - 1));
    try std.testing.expectEqual(theme.wallpaper, at(rect.x + 20, bottom));
    try std.testing.expectEqual(theme.main, at(rect.x + 38, bottom - 1));
    try std.testing.expectEqual(theme.highlight, at(rect.x + 56, bottom - 1));
}
