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

/// The gap between bars: the medium gap, or less where many values share the width, so that
/// every bar keeps at least a pixel.
fn gapFor(count: usize, width: i32) i32 {
    var gap = elements.Space.medium.pixels();
    while (gap > 0 and @divTrunc(width + gap, @as(i32, @intCast(count))) - gap < 1) gap -= 1;
    return gap;
}

/// The values of a group of samples that share a column of pixels: the lowest and highest
/// taken, and whether the cursor or the threshold lights it. Null when none was taken.
const Group = struct { low: i32, high: i32, lit: bool };

fn groupOf(data: *const Data, from: usize, to: usize) ?Group {
    const options = data.options;
    var group: ?Group = null;
    for (data.values[from..to], from..) |value, index| {
        if (value == missing) continue;
        // The threshold is checked against each sample, not against what the column shows.
        const reached = if (options.threshold) |threshold| value >= threshold else false;
        const lit = options.cursor == index or reached;
        if (group) |*found| {
            found.low = @min(found.low, value);
            found.high = @max(found.high, value);
            found.lit = found.lit or lit;
        } else group = .{ .low = value, .high = value, .lit = lit };
    }
    return group;
}

fn draw(data: Data, canvas: *Canvas, rect: Rect, theme: *const Theme) void {
    const options = data.options;
    const muted = elements.Role.muted.of(theme);
    const room = rect.h - 1;
    const bottom = rect.y + room;
    const count = data.count;
    const width: usize = @intCast(@max(0, rect.w));
    if (count > 0 and count <= width) {
        // Each value has a slot; a bar fills its slot but for the gap to the next.
        const gap = gapFor(count, rect.w);
        const slot = @divTrunc(rect.w + gap, @as(i32, @intCast(count)));
        for (0..count) |index| {
            const group = groupOf(&data, index, index + 1) orelse continue;
            const color = if (options.disabled) muted else if (group.lit) theme.highlight else theme.main;
            const x = rect.x + @as(i32, @intCast(index)) * slot;
            const height = heightOf(group.high, options, room);
            const size = @min(point_size, slot - gap);
            switch (options.style) {
                .bars => canvas.fill(.{ .x = x, .y = bottom - height, .w = slot - gap, .h = height }, color),
                .points => canvas.fill(.{ .x = x + @divTrunc(slot - gap - size, 2), .y = bottom - height - @divTrunc(size, 2), .w = size, .h = size }, color),
            }
        }
    } else if (count > width) {
        // More values than columns: each column shows the lowest and highest of its samples,
        // and a column whose samples are all missing stays empty.
        for (0..width) |column| {
            const group = groupOf(&data, column * count / width, (column + 1) * count / width) orelse continue;
            const color = if (options.disabled) muted else if (group.lit) theme.highlight else theme.main;
            const high = heightOf(group.high, options, room);
            const low = if (options.style == .bars) 0 else heightOf(group.low, options, room);
            const x = rect.x + @as(i32, @intCast(column));
            canvas.fill(.{ .x = x, .y = bottom - high, .w = 1, .h = @max(1, high - low) }, color);
        }
    }
    // The baseline is a quiet line, not a disabled part.
    canvas.fill(.{ .x = rect.x, .y = rect.y + rect.h - 1, .w = rect.w, .h = 1 }, theme.wallpaper);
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
    // A point sits on its value, in the disabled colour, and the cursor isn't lit.
    try std.testing.expectEqual(theme.disabled, at(points.rect.x + 30, points.rect.y));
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

/// Whether a bar or a point is drawn in a column of pixels, just above the baseline.
fn isLit(x: i32, rect: Rect, theme: *const Theme) bool {
    const color = at(x, rect.y + rect.h - 2);
    return std.meta.eql(color, theme.main) or std.meta.eql(color, theme.highlight);
}

test "dense charts keep every bar, narrowing the gap and then grouping by column" {
    const theme = themes.BuiltIn.default.load();
    var values: [max_values]i32 = undefined;
    for (&values, 0..) |*value, index| value.* = 10 + @as(i32, @intCast(index % 7));
    for ([_]usize{ 1, 35, 36, 128 }) |count| {
        for ([_]i32{ 312, 40 }) |width| {
            var ui: Ui = .begin(&test_canvas, .{ .theme = &theme, .status = .{} });
            test_canvas.clear(theme.background);
            const shown = chart(&ui, values[0..count], .{ .low = 0, .high = 20 });
            ui.add(ui.box().size(width, 41).child(shown));
            ui.end();
            const rect = shown.rect;
            if (count > @as(usize, @intCast(width))) {
                // Every column holds a group of samples.
                for (0..@intCast(width)) |column| try std.testing.expect(isLit(rect.x + @as(i32, @intCast(column)), rect, &theme));
                continue;
            }
            // Each value has a bar at the start of its slot.
            const gap = gapFor(count, width);
            const slot = @divTrunc(width + gap, @as(i32, @intCast(count)));
            try std.testing.expect(slot - gap >= 1);
            for (0..count) |index| try std.testing.expect(isLit(rect.x + @as(i32, @intCast(index)) * slot, rect, &theme));
        }
    }
    try std.testing.expectEqual(8, gapFor(4, 64));
    try std.testing.expectEqual(0, gapFor(312, 312));
    try std.testing.expect(gapFor(36, 312) < 8);
}

test "a grouped chart leaves a column of missing samples empty and lights the threshold of any sample" {
    const theme = themes.BuiltIn.default.load();
    var values: [max_values]i32 = @splat(5);
    // The columns of samples 0 to 3 have nothing; one sample of the last column reaches 18.
    for (values[0..4]) |*value| value.* = missing;
    values[max_values - 1] = 18;
    var ui: Ui = .begin(&test_canvas, .{ .theme = &theme, .status = .{} });
    test_canvas.clear(theme.background);
    const shown = chart(&ui, &values, .{ .low = 0, .high = 20, .threshold = 15 });
    ui.add(ui.box().size(32, 41).child(shown));
    ui.end();
    const rect = shown.rect;
    const bottom = rect.y + rect.h - 2;
    try std.testing.expect(!isLit(rect.x, rect, &theme));
    try std.testing.expectEqual(theme.main, at(rect.x + 1, bottom));
    try std.testing.expectEqual(theme.highlight, at(rect.x + 31, bottom));
}
