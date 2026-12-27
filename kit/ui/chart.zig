//! Chart: values as bars or points over a baseline, one of them marked by a cursor. A sample
//! that wasn't taken leaves a gap, and values that reach a threshold stand out. Guide lines
//! with labels at the left say what a height means.

const std = @import("std");
const canvases = @import("../canvas.zig");
const fonts = @import("../font.zig");
const themes = @import("../theme.zig");
const elements = @import("element.zig");
const Ui = @import("ui.zig").Ui;

const Canvas = canvases.Canvas;
const Rect = canvases.Rect;
const Theme = themes.Theme;
const Element = elements.Element;
const Role = elements.Role;
const Space = elements.Space;

pub const ChartStyle = enum { bars, points };

/// The most values a chart shows. They are copied into the frame.
pub const max_values = 128;
/// The most guide lines a chart draws; the others are left out.
pub const max_guides = 4;
/// The side of a point.
const point_size = 5;
/// The dots of a guide line, and from one to the next.
const dot_width = 2;
const dot_step = 6;
/// A sample that wasn't taken, such as a second in which a receiver didn't listen: its slot
/// stays empty, so the chart shows a gap instead of a value that was never measured.
pub const missing = std.math.minInt(i32);

/// A quiet dotted line across the plot at a value, with a short label at its left, such as
/// "-70". Without a label it is only a line. A value outside the chart has no line.
pub const Guide = struct { value: i32, label: []const u8 = "" };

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
    /// Between bars: .tiny lets 30 or more bars fit, .small is for some 20, and .medium is for a
    /// few. Bars that still don't fit narrow it.
    gap: Space = .medium,
    /// Up to four lines. The widest label takes its room from the plot, so no bar covers one.
    guides: []const Guide = &.{},
    /// The colour of the values that neither the cursor nor the threshold lights.
    unlit: Role = .main,
    disabled: bool = false,
};

const Data = struct {
    values: [max_values]i32,
    count: usize,
    /// The guides are copied, as the values are; options.guides isn't read while drawing.
    guides: [max_guides]Guide,
    guide_count: usize,
    options: ChartOptions,
};

/// The height of a value above the baseline, in a chart this high.
fn heightOf(value: i32, options: ChartOptions, room: i32) i32 {
    if (options.high <= options.low) return 0;
    // As wide as the whole range of an i32 times a height, such as for a count of bytes.
    const low: i64 = options.low;
    const above = std.math.clamp(value, options.low, options.high) - low;
    return @intCast(@divTrunc(above * room, options.high - low));
}

/// The gap between bars: the one asked for, or less where many values share the width, so that
/// every bar keeps at least a pixel.
fn gapFor(count: usize, width: i32, wanted: Space) i32 {
    var gap = @max(0, wanted.pixels());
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

/// Draws the guide lines and their labels, and returns the plot: the room right of the labels.
fn drawGuides(data: *const Data, canvas: *Canvas, rect: Rect, theme: *const Theme) Rect {
    const options = data.options;
    const font = fonts.mono;
    var labels: i32 = 0;
    for (data.guides[0..data.guide_count]) |guide| labels = @max(labels, font.measure(guide.label));
    if (labels > 0) labels += Space.small.pixels();
    const plot: Rect = .{ .x = rect.x + labels, .y = rect.y, .w = @max(0, rect.w - labels), .h = rect.h };
    for (data.guides[0..data.guide_count]) |guide| {
        if (guide.value < options.low or guide.value > options.high) continue;
        const y = rect.y + rect.h - 1 - heightOf(guide.value, options, rect.h - 1);
        // Beside its line, but inside the chart where the line is at its edge.
        const top = std.math.clamp(y - @divTrunc(font.cap_height, 2), rect.y, @max(rect.y, rect.y + rect.h - font.cap_height));
        font.draw(canvas, rect.x, top, guide.label, if (options.disabled) Role.muted.of(theme) else theme.text);
        var x: i32 = 0;
        while (x < plot.w) : (x += dot_step) canvas.fill(.{ .x = plot.x + x, .y = y, .w = @min(dot_width, plot.w - x), .h = 1 }, theme.wallpaper);
    }
    return plot;
}

fn draw(data: Data, canvas: *Canvas, whole: Rect, theme: *const Theme) void {
    const options = data.options;
    const muted = Role.muted.of(theme);
    const unlit = options.unlit.of(theme);
    // The lines come first, so that the bars are in front of them.
    const rect = drawGuides(&data, canvas, whole, theme);
    const room = rect.h - 1;
    const bottom = rect.y + room;
    const count = data.count;
    const width: usize = @intCast(@max(0, rect.w));
    if (count > 0 and count <= width) {
        // Each value has a slot; a bar fills its slot but for the gap to the next.
        const gap = gapFor(count, rect.w, options.gap);
        const slot = @divTrunc(rect.w + gap, @as(i32, @intCast(count)));
        for (0..count) |index| {
            const group = groupOf(&data, index, index + 1) orelse continue;
            const color = if (options.disabled) muted else if (group.lit) theme.highlight else unlit;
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
            const color = if (options.disabled) muted else if (group.lit) theme.highlight else unlit;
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
    var data: Data = .{
        .values = undefined,
        .count = @min(values.len, max_values),
        .guides = undefined,
        .guide_count = @min(options.guides.len, max_guides),
        .options = options,
    };
    @memcpy(data.values[0..data.count], values[0..data.count]);
    for (data.guides[0..data.guide_count], options.guides[0..data.guide_count]) |*kept, guide|
        kept.* = .{ .value = guide.value, .label = ui.keepBytes(guide.label) };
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
            const gap = gapFor(count, width, .medium);
            const slot = @divTrunc(width + gap, @as(i32, @intCast(count)));
            try std.testing.expect(slot - gap >= 1);
            for (0..count) |index| try std.testing.expect(isLit(rect.x + @as(i32, @intCast(index)) * slot, rect, &theme));
        }
    }
    try std.testing.expectEqual(8, gapFor(4, 64, .medium));
    try std.testing.expectEqual(0, gapFor(312, 312, .medium));
    try std.testing.expect(gapFor(36, 312, .medium) < 8);
    // The smaller gaps hold without narrowing, and narrow too when they must.
    try std.testing.expectEqual(2, gapFor(30, 270, .tiny));
    try std.testing.expectEqual(4, gapFor(30, 270, .small));
    try std.testing.expect(gapFor(200, 270, .tiny) < 2);
    try std.testing.expectEqual(0, gapFor(4, 64, .px(-3)));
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

test "a chart takes a smaller gap and another colour for the values nothing lights" {
    for ([_]themes.BuiltIn{ .default, .orange }) |name| {
        const theme = name.load();
        const values: [30]i32 = @splat(-50);
        var ui: Ui = .begin(&test_canvas, .{ .theme = &theme, .status = .{} });
        test_canvas.clear(theme.background);
        const shown = chart(&ui, &values, .{ .low = -80, .high = -40, .cursor = 29, .gap = .tiny, .unlit = .icon });
        const muted = chart(&ui, &values, .{ .low = -80, .high = -40, .gap = .tiny, .unlit = .icon, .disabled = true });
        ui.add(ui.box().size(270, 41).child(shown));
        ui.add(ui.box().size(270, 41).child(muted));
        ui.end();
        const y = shown.rect.y + shown.rect.h - 2;
        // Bars of 7 and gaps of 2, thirty times.
        for (0..29) |index| {
            const x = shown.rect.x + @as(i32, @intCast(index)) * 9;
            try std.testing.expectEqual(theme.icon, at(x, y));
            try std.testing.expectEqual(theme.icon, at(x + 6, y));
            try std.testing.expectEqual(theme.background, at(x + 7, y));
            try std.testing.expectEqual(theme.background, at(x + 8, y));
        }
        try std.testing.expectEqual(theme.highlight, at(shown.rect.x + 29 * 9, y));
        try std.testing.expectEqual(theme.disabled, at(muted.rect.x, muted.rect.y + muted.rect.h - 2));
    }
}

test "guide lines run behind the bars, and their labels have room that no bar takes" {
    const theme = themes.BuiltIn.default.load();
    var printed: [4]u8 = "-100".*;
    const guides = [_]Guide{
        .{ .value = -40, .label = "-40" },
        .{ .value = -70, .label = "-70" },
        .{ .value = -100, .label = &printed },
        .{ .value = -20, .label = "-20" }, // outside
        .{ .value = -50, .label = "a fifth is left out" },
    };
    for ([_]usize{ 4, max_values }) |count| {
        const values: [max_values]i32 = @splat(-40);
        var ui: Ui = .begin(&test_canvas, .{ .theme = &theme, .status = .{} });
        test_canvas.clear(theme.background);
        // The second value is missing, so its slot shows the lines.
        var some = values;
        some[1] = missing;
        const shown = chart(&ui, some[0..count], .{ .low = -100, .high = -40, .guides = &guides });
        ui.add(ui.box().size(120, 61).child(shown));
        // The labels are copied, so they may be printed into a buffer that is used again.
        printed = "????".*;
        ui.end();
        const rect = shown.rect;
        const plot = rect.x + fonts.mono.measure("-100") + 4;
        // The label's column holds text only, up to the first bar.
        var text: usize = 0;
        for (0..61) |row| {
            var x = rect.x;
            while (x < plot) : (x += 1) {
                const color = at(x, rect.y + @as(i32, @intCast(row)));
                try std.testing.expect(!std.meta.eql(color, theme.main) and !std.meta.eql(color, theme.highlight));
                if (std.meta.eql(color, theme.text)) text += 1;
            }
        }
        try std.testing.expect(text > 0);
        try std.testing.expectEqual(theme.main, at(plot, rect.y + 1));
        if (count > 4) continue;
        // In the gap of the missing value the line at -70 has dots, half way up, and nothing
        // is drawn between two lines.
        const slot = @divTrunc(rect.x + rect.w - plot + 8, 4);
        var dots: usize = 0;
        var x = plot + slot;
        while (x < plot + 2 * slot - 8) : (x += 1) {
            if (std.meta.eql(at(x, rect.y + 30), theme.wallpaper)) dots += 1;
            try std.testing.expectEqual(theme.background, at(x, rect.y + 20));
        }
        try std.testing.expect(dots > 0 and dots < slot - 8);
    }
}

test "labels wider than the chart leave no plot and no crash" {
    const theme = themes.BuiltIn.default.load();
    var ui: Ui = .begin(&test_canvas, .{ .theme = &theme, .status = .{} });
    test_canvas.clear(theme.background);
    const shown = chart(&ui, &.{ 1, 2 }, .{ .low = 0, .high = 2, .guides = &.{.{ .value = 1, .label = "far too long" }} });
    ui.add(ui.box().size(20, 5).child(shown));
    ui.end();
}

test "a chart of large values draws what one of small values does" {
    const theme = themes.BuiltIn.default.load();
    const least = missing + 1;
    const most = std.math.maxInt(i32);
    const Scale = struct { low: i32, high: i32, guide: i32, values: [3]i32 };
    // The same heights three times: small, as counts of bytes, and over the whole range.
    const scales = [_]Scale{
        .{ .low = 0, .high = 64, .guide = 32, .values = .{ 0, 32, 64 } },
        .{ .low = 0, .high = 64_000_000, .guide = 32_000_000, .values = .{ 1_000, 32_000_000, 64_000_000 } },
        .{ .low = least, .high = most, .guide = 0, .values = .{ least, 0, most } },
    };
    var expected: [128 * 71]canvases.Color = undefined;
    for (scales, 0..) |scale, number| {
        var ui: Ui = .begin(&test_canvas, .{ .theme = &theme, .status = .{} });
        test_canvas.clear(theme.background);
        const shown = chart(&ui, &scale.values, .{ .low = scale.low, .high = scale.high, .guides = &.{.{ .value = scale.guide }} });
        ui.add(ui.box().size(128, 71).child(shown));
        ui.end();
        for (0..71) |y| for (0..128) |x| {
            const color = at(shown.rect.x + @as(i32, @intCast(x)), shown.rect.y + @as(i32, @intCast(y)));
            if (number == 0) expected[y * 128 + x] = color else try std.testing.expectEqual(expected[y * 128 + x], color);
        };
    }
    // Without a range every value is at the baseline.
    const flat: ChartOptions = .{ .low = most, .high = most };
    try std.testing.expectEqual(0, heightOf(most, flat, 70));
}
