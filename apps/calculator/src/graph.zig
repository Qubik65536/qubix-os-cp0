//! Graphs: the view of a plot, the cursor that traces the curve, the keys that pan and zoom,
//! and the drawing. The view is kept in the plot's own coordinates, so its maths doesn't
//! depend on the size of the screen.

const std = @import("std");
const kit = @import("kit");
const expression = @import("expression.zig");
const number = @import("number.zig");

const Session = expression.Session;

/// About this many grid lines across, and up.
const lines_across = 8;
const lines_up = 5;
/// The cursor moves a fifth of a grid square, so its x stays a round number.
const steps_per_line = 5;
/// The view zooms by halves and doubles, and no further than this.
const smallest_span = 1e-9;
const largest_span = 1e12;
/// Nor finer than this part of its numbers, where neighbouring points would become one.
const finest_span = 1e-12;
/// Values beyond this don't stretch the y range, so that its size stays a number.
const largest_fit = 1e300;
/// Labels keep at least this many pixels apart.
const label_gap_x = 56;
const label_gap_y = 28;

/// A round distance between grid lines: 1, 2 or 5 times a power of ten, for about `count`
/// lines over the span.
pub fn gridStep(span: f64, count: f64) f64 {
    const raw = span / count;
    const power = std.math.pow(f64, 10, @floor(@log10(raw)));
    const fraction = raw / power;
    const nice: f64 = if (fraction < 1.5) 1 else if (fraction < 3.5) 2 else if (fraction < 7.5) 5 else 10;
    return nice * power;
}

fn snap(value: f64, step: f64) f64 {
    return @round(value / step) * step;
}

/// The plain real value of a result, or null where the curve has none.
fn realValue(value: number.Value) ?f64 {
    if (value.hasUnits() or value.im != 0) return null;
    if (!std.math.isFinite(value.re)) return null;
    return value.re;
}

pub const Graph = struct {
    body: [expression.max_body]u8 = undefined,
    body_len: usize = 0,
    x: [2]f64 = expression.default_range,
    y: [2]f64 = .{ -1, 1 },
    /// The x of the cursor, which shows the value of the curve there.
    cursor: f64 = 0,

    /// The graph of a plot line, with the y range that it gives or that fits the curve.
    pub fn open(session: *const Session, plot: expression.Plot) Graph {
        var graph: Graph = .{ .body_len = plot.body.len, .x = plot.x };
        @memcpy(graph.body[0..plot.body.len], plot.body);
        graph.y = plot.y orelse graph.fit(session);
        graph.cursor = std.math.clamp(snap((plot.x[0] + plot.x[1]) / 2, graph.step()), plot.x[0], plot.x[1]);
        return graph;
    }

    pub fn bodyText(self: *const Graph) []const u8 {
        return self.body[0..self.body_len];
    }

    /// The value of the curve at x, or null where it has no real value.
    pub fn at(self: *const Graph, session: *const Session, x: f64) ?f64 {
        return realValue(session.evaluateAt(self.bodyText(), x) catch return null);
    }

    /// A y range with all of the curve over the x range, and a tenth more above and below.
    fn fit(self: *const Graph, session: *const Session) [2]f64 {
        var low = std.math.inf(f64);
        var high = -std.math.inf(f64);
        const samples = 128;
        for (0..samples + 1) |index| {
            const x = self.x[0] + (self.x[1] - self.x[0]) * @as(f64, @floatFromInt(index)) / samples;
            const y = self.at(session, x) orelse continue;
            low = @min(low, @max(y, -largest_fit));
            high = @max(high, @min(y, largest_fit));
        }
        if (low > high) return .{ -1, 1 };
        const size = @max(@abs(low), @abs(high));
        if (high - low < 1e-9 * @max(1, size)) {
            // A flat curve lies in the middle.
            const room = @max(1, size / 10);
            return .{ low - room, high + room };
        }
        const margin = (high - low) / 10;
        return .{ low - margin, high + margin };
    }

    /// Whether a range of this size is as small, or as large, as the view may get.
    fn atLimit(range: [2]f64, span: f64, in: bool) bool {
        if (!in) return span > largest_span and span > range[1] - range[0];
        return span < @max(@abs(range[0]), @abs(range[1])) * finest_span;
    }

    pub fn step(self: *const Graph) f64 {
        return gridStep(self.x[1] - self.x[0], lines_across) / steps_per_line;
    }

    /// Moves the cursor a step along the curve. The view follows it past an edge.
    pub fn trace(self: *Graph, direction: f64) void {
        const size = self.step();
        self.cursor = snap(self.cursor + direction * size, size);
        if (self.cursor > self.x[1]) self.shiftX(self.cursor - self.x[1]);
        if (self.cursor < self.x[0]) self.shiftX(self.cursor - self.x[0]);
    }

    fn shiftX(self: *Graph, by: f64) void {
        self.x = .{ self.x[0] + by, self.x[1] + by };
    }

    /// Moves the view a quarter of its size. A cursor that leaves it comes back to the edge.
    pub fn pan(self: *Graph, across: f64, up: f64) void {
        self.shiftX(across * (self.x[1] - self.x[0]) / 4);
        const rise = up * (self.y[1] - self.y[0]) / 4;
        self.y = .{ self.y[0] + rise, self.y[1] + rise };
        const size = self.step();
        if (self.cursor < self.x[0]) self.cursor = @ceil(self.x[0] / size) * size;
        if (self.cursor > self.x[1]) self.cursor = @floor(self.x[1] / size) * size;
    }

    /// Halves or doubles the view around the cursor, so the point under it stays in place.
    pub fn zoom(self: *Graph, session: *const Session, in: bool) void {
        const factor: f64 = if (in) 0.5 else 2;
        const span = (self.x[1] - self.x[0]) * factor;
        if (in and span < smallest_span) return;
        if (atLimit(self.x, span, in) or (in and atLimit(self.y, (self.y[1] - self.y[0]) * factor, in))) return;
        if (!in and self.y[1] - self.y[0] > largest_fit) return;
        const centre_y = if (self.at(session, self.cursor)) |y| std.math.clamp(y, self.y[0], self.y[1]) else (self.y[0] + self.y[1]) / 2;
        self.x = .{ self.cursor + (self.x[0] - self.cursor) * factor, self.cursor + (self.x[1] - self.cursor) * factor };
        self.y = .{ centre_y + (self.y[0] - centre_y) * factor, centre_y + (self.y[1] - centre_y) * factor };
    }

    /// Whether the curve runs on between two points far apart, rather than jumps, as at an
    /// asymptote. The part where it moves most is halved again and again: that part of a steep
    /// curve gets small, and a jump stays as high.
    fn runsOn(self: *const Graph, session: *const Session, from: [2]f64, to: [2]f64) bool {
        var a = from;
        var b = to;
        for (0..10) |_| {
            const x = (a[0] + b[0]) / 2;
            const y = self.at(session, x) orelse return false;
            if (@abs(y - a[1]) > @abs(b[1] - y)) b = .{ x, y } else a = .{ x, y };
        }
        return @abs(b[1] - a[1]) < @abs(to[1] - from[1]) / 2;
    }

    /// Where a point of the plot is drawn in a rect, in pixels.
    pub fn toScreen(self: *const Graph, rect: kit.Rect, x: f64, y: f64) [2]f32 {
        const w: f64 = @floatFromInt(rect.w - 1);
        const h: f64 = @floatFromInt(rect.h - 1);
        return .{
            @floatCast(@as(f64, @floatFromInt(rect.x)) + (x - self.x[0]) / (self.x[1] - self.x[0]) * w),
            @floatCast(@as(f64, @floatFromInt(rect.y)) + (self.y[1] - y) / (self.y[1] - self.y[0]) * h),
        };
    }
};

/// A line of the curve, as a thin quad so that it is smooth at any slope.
fn drawSegment(canvas: *kit.Canvas, from: [2]f32, to: [2]f32, color: kit.Color) void {
    const dx = to[0] - from[0];
    const dy = to[1] - from[1];
    const length = @sqrt(dx * dx + dy * dy);
    if (length == 0) return;
    const half = 0.8;
    const nx = -dy / length * half;
    const ny = dx / length * half;
    canvas.fillPolygon(&.{
        .{ from[0] + nx, from[1] + ny },
        .{ to[0] + nx, to[1] + ny },
        .{ to[0] - nx, to[1] - ny },
        .{ from[0] - nx, from[1] - ny },
    }, color);
}

/// A point far off the screen, such as the origin after zooming in, stays far off it, within
/// what a pixel's number holds.
fn pixel(value: f32) i32 {
    return @intFromFloat(@round(std.math.clamp(value, -10_000, 10_000)));
}

/// The part of a line between two heights, or null when none of it is.
fn clipped(from: [2]f32, to: [2]f32, top: f32, bottom: f32) ?[2][2]f32 {
    if (@max(from[1], to[1]) < top or @min(from[1], to[1]) > bottom) return null;
    var ends = [2][2]f32{ from, to };
    for (&ends) |*end| {
        const y = std.math.clamp(end[1], top, bottom);
        // Far ends are too large to divide by, and there the line is as good as upright.
        if (y != end[1]) end.* = .{ from[0] + (to[0] - from[0]) * std.math.clamp((y - from[1]) / (to[1] - from[1]), 0, 1), y };
    }
    return ends;
}

/// Grid lines and their labels along one axis.
fn drawGrid(graph: *const Graph, canvas: *kit.Canvas, rect: kit.Rect, theme: *const kit.Theme, vertical: bool) void {
    const range = if (vertical) graph.x else graph.y;
    const grid = gridStep(range[1] - range[0], if (vertical) lines_across else lines_up);
    const size: f64 = @floatFromInt(if (vertical) rect.w else rect.h);
    const pixels_per_line = size / ((range[1] - range[0]) / grid);
    const gap: f64 = if (vertical) label_gap_x else label_gap_y;
    const label_every = @max(1, @as(i64, @intFromFloat(@ceil(gap / pixels_per_line))));
    // Labels sit along the other axis where it shows, or else at the edge.
    const origin = graph.toScreen(rect, 0, 0);
    var line = @as(i64, @intFromFloat(@ceil(range[0] / grid)));
    const last = @as(i64, @intFromFloat(@floor(range[1] / grid)));
    while (line <= last) : (line += 1) {
        const value = @as(f64, @floatFromInt(line)) * grid;
        const at = graph.toScreen(rect, value, value);
        if (vertical) {
            canvas.fill(.{ .x = pixel(at[0]), .y = rect.y, .w = 1, .h = rect.h }, theme.wallpaper);
        } else canvas.fill(.{ .x = rect.x, .y = pixel(at[1]), .w = rect.w, .h = 1 }, theme.wallpaper);
        if (@mod(line, label_every) != 0 or (!vertical and line == 0)) continue;
        var buffer: [32]u8 = undefined;
        const label = number.format(if (line == 0) 0 else value, &buffer);
        const room = kit.small.cap_height + 3;
        if (vertical) {
            const y = std.math.clamp(pixel(origin[1]) - room, rect.y + 2, rect.y + rect.h - room);
            kit.small.draw(canvas, pixel(at[0]) + 3, y, label, theme.text);
        } else {
            const x = std.math.clamp(pixel(origin[0]) + 3, rect.x + 2, rect.x + rect.w - kit.small.measure(label) - 2);
            kit.small.draw(canvas, x, pixel(at[1]) + 3, label, theme.text);
        }
    }
}

/// Every other pixel of a line, for the guides from the cursor to the axes.
fn drawDotted(canvas: *kit.Canvas, from: [2]i32, to: [2]i32, color: kit.Color) void {
    if (from[0] == to[0]) {
        var y = @min(from[1], to[1]);
        while (y <= @max(from[1], to[1])) : (y += 2) canvas.fill(.{ .x = from[0], .y = y, .w = 1, .h = 1 }, color);
    } else {
        var x = @min(from[0], to[0]);
        while (x <= @max(from[0], to[0])) : (x += 2) canvas.fill(.{ .x = x, .y = from[1], .w = 1, .h = 1 }, color);
    }
}

fn drawCurve(graph: *const Graph, session: *const Session, canvas: *kit.Canvas, rect: kit.Rect, theme: *const kit.Theme) void {
    // The last point, in the plot's coordinates.
    var previous: ?[2]f64 = null;
    const height: f32 = @floatFromInt(rect.h);
    const top: f32 = @floatFromInt(rect.y - 2);
    for (0..@intCast(rect.w)) |column| {
        const x = graph.x[0] + (graph.x[1] - graph.x[0]) * @as(f64, @floatFromInt(column)) / @as(f64, @floatFromInt(rect.w - 1));
        const point: ?[2]f64 = if (graph.at(session, x)) |y| .{ x, y } else null;
        defer previous = point;
        const to = point orelse continue;
        const from = previous orelse continue;
        const end = graph.toScreen(rect, to[0], to[1]);
        const start = graph.toScreen(rect, from[0], from[1]);
        const part = clipped(start, end, top, top + height + 4) orelse continue;
        // A jump, as at an asymptote, isn't joined; a small step is.
        if (@abs(end[1] - start[1]) >= height / 4 and !graph.runsOn(session, from, to)) continue;
        drawSegment(canvas, part[0], part[1], theme.name);
    }
}

fn drawCursor(graph: *const Graph, session: *const Session, canvas: *kit.Canvas, rect: kit.Rect, theme: *const kit.Theme) void {
    const y = graph.at(session, graph.cursor) orelse return;
    const point = graph.toScreen(rect, graph.cursor, y);
    const origin = graph.toScreen(rect, 0, 0);
    const px = pixel(point[0]);
    const py = pixel(point[1]);
    const axis_x = std.math.clamp(pixel(origin[0]), rect.x, rect.x + rect.w - 1);
    const axis_y = std.math.clamp(pixel(origin[1]), rect.y, rect.y + rect.h - 1);
    drawDotted(canvas, .{ px, py }, .{ px, axis_y }, theme.text);
    drawDotted(canvas, .{ px, py }, .{ axis_x, py }, theme.text);
    const box: kit.Rect = .{ .x = px - 3, .y = py - 3, .w = 7, .h = 7 };
    canvas.fill(box, theme.tile);
    canvas.stroke(box, 2, theme.highlight);
}

/// What the drawing needs: the graph, and the session for the functions it calls.
pub const Drawing = struct { graph: *const Graph, session: *const Session };

/// The plot in its rect: the grid, the axes, the curve and the cursor.
pub fn draw(drawing: Drawing, canvas: *kit.Canvas, rect: kit.Rect, theme: *const kit.Theme) void {
    const graph = drawing.graph;
    canvas.fill(rect, theme.tile);
    const saved = canvas.setClip(rect.intersect(canvas.clip));
    defer _ = canvas.setClip(saved);
    drawGrid(graph, canvas, rect, theme, true);
    drawGrid(graph, canvas, rect, theme, false);
    const origin = graph.toScreen(rect, 0, 0);
    if (graph.y[0] <= 0 and graph.y[1] >= 0) canvas.fill(.{ .x = rect.x, .y = pixel(origin[1]), .w = rect.w, .h = 1 }, theme.main);
    if (graph.x[0] <= 0 and graph.x[1] >= 0) canvas.fill(.{ .x = pixel(origin[0]), .y = rect.y, .w = 1, .h = rect.h }, theme.main);
    drawCurve(graph, drawing.session, canvas, rect, theme);
    drawCursor(graph, drawing.session, canvas, rect, theme);
}

fn opened(session: *Session, line: []const u8) !Graph {
    return .open(session, (try session.run(line)).plot);
}

test "round grid steps" {
    try std.testing.expectEqual(1, gridStep(10, 8));
    try std.testing.expectEqual(2, gridStep(20, 8));
    try std.testing.expectEqual(0.5, gridStep(5, 8));
    try std.testing.expectApproxEqRel(0.05, gridStep(0.4, 8), 1e-12);
    try std.testing.expectEqual(5, gridStep(30, 5));
}

test "a plot opens on its range, fits the curve and puts the cursor in the middle" {
    var session: Session = .{};
    _ = try session.run("square(x) = x^2");
    const graph = try opened(&session, "plot(square(x))");
    try std.testing.expectEqualStrings("square(x)", graph.bodyText());
    try std.testing.expectEqual(expression.default_range, graph.x);
    try std.testing.expectApproxEqAbs(-2.5, graph.y[0], 1e-9);
    try std.testing.expectApproxEqAbs(27.5, graph.y[1], 1e-9);
    try std.testing.expectEqual(0, graph.cursor);
    try std.testing.expectApproxEqAbs(0.2, graph.step(), 1e-15);
    const given = try opened(&session, "plot(x, 0, 4, -1, 1)");
    try std.testing.expectEqual([2]f64{ -1, 1 }, given.y);
    try std.testing.expectEqual(2, given.cursor);
}

test "the cursor traces a user-defined function, then keeps its coordinates through pan and zoom" {
    var session: Session = .{};
    _ = try session.run("square(x) = x^2");
    var graph = try opened(&session, "plot(square(x))");
    for (0..10) |_| graph.trace(1);
    try std.testing.expectApproxEqAbs(2, graph.cursor, 1e-12);
    try std.testing.expectApproxEqAbs(4, graph.at(&session, graph.cursor).?, 1e-12);
    // Panning right by a quarter keeps the cursor, which is still in view.
    graph.pan(1, 0);
    try std.testing.expectApproxEqAbs(-2.5, graph.x[0], 1e-12);
    try std.testing.expectApproxEqAbs(7.5, graph.x[1], 1e-12);
    try std.testing.expectApproxEqAbs(2, graph.cursor, 1e-12);
    // Zooming in halves the view around the cursor, and the steps get finer.
    graph.zoom(&session, true);
    try std.testing.expectApproxEqAbs(-0.25, graph.x[0], 1e-12);
    try std.testing.expectApproxEqAbs(4.75, graph.x[1], 1e-12);
    try std.testing.expectApproxEqAbs(0.1, graph.step(), 1e-15);
    graph.trace(1);
    try std.testing.expectApproxEqAbs(2.1, graph.cursor, 1e-12);
    try std.testing.expectApproxEqAbs(4.41, graph.at(&session, graph.cursor).?, 1e-12);
    // Panning the cursor out of view brings it back to the edge.
    graph.pan(-1, 0);
    graph.pan(-1, 0);
    graph.pan(-1, 0);
    try std.testing.expectApproxEqAbs(-4, graph.x[0], 1e-12);
    try std.testing.expectApproxEqAbs(1, graph.x[1], 1e-12);
    try std.testing.expectApproxEqAbs(1, graph.cursor, 1e-12);
    // Zooming out doubles it again; tracing past the edge moves the view along.
    graph.zoom(&session, false);
    try std.testing.expectApproxEqAbs(-9, graph.x[0], 1e-12);
    for (0..10) |_| graph.trace(1);
    try std.testing.expectApproxEqAbs(3, graph.cursor, 1e-12);
    try std.testing.expectApproxEqAbs(3, graph.x[1], 1e-12);
    // Up and down pan the y range.
    const low = graph.y[0];
    graph.pan(0, 1);
    try std.testing.expect(graph.y[0] > low);
}

test "a curve without a real value has no cursor value, and zoom has limits" {
    var session: Session = .{};
    var graph = try opened(&session, "plot(sqrt(x), -4, -1)");
    try std.testing.expectEqual(null, graph.at(&session, graph.cursor));
    try std.testing.expectEqual([2]f64{ -1, 1 }, graph.y);
    for (0..200) |_| graph.zoom(&session, true);
    try std.testing.expect(graph.x[1] - graph.x[0] >= smallest_span);
    for (0..200) |_| graph.zoom(&session, false);
    try std.testing.expect(graph.x[1] - graph.x[0] <= largest_span);
    // A range wider than the limit still zooms in.
    var wide = try opened(&session, "plot(x, -1e13, 1e13)");
    wide.zoom(&session, true);
    try std.testing.expectEqual(1e13, wide.x[1] - wide.x[0]);
}

var test_canvas: kit.Canvas = .{};

const test_rect: kit.Rect = .{ .x = 4, .y = 40, .w = 312, .h = 111 };

fn drawTest(graph: *const Graph, session: *const Session) kit.Theme {
    const theme = kit.BuiltInTheme.default.load();
    test_canvas.setScale(1);
    test_canvas.clear(theme.background);
    draw(.{ .graph = graph, .session = session }, &test_canvas, test_rect, &theme);
    return theme;
}

test "any plot draws, however far it zooms and pans" {
    var session: Session = .{};
    for ([_][]const u8{
        "plot(1/x)",     "plot(tan(x))",                  "plot(1e20)",               "plot(1e17 + x)",
        "plot(1e308*x)", "plot(-1e308*x)",                "plot(1/(x - 1)^30)",       "plot(x, 1e299, 1e300)",
        "plot(1/0)",     "plot(1e-300*x)",                "plot(x, 0, 1, 0, 1e-300)", "plot(x, -5, 5, -1e300, 1e300)",
        "plot(5 m)",     "plot(x^9, -5, 5, -1e-9, 1e-9)", "plot(1/x, -5, 5, -1, 1)",
    }) |line| {
        var graph = try opened(&session, line);
        _ = drawTest(&graph, &session);
        for (0..3) |_| graph.trace(1);
        for (0..50) |_| graph.zoom(&session, true);
        _ = drawTest(&graph, &session);
        for (0..5) |_| graph.pan(1, 1);
        _ = drawTest(&graph, &session);
        for (0..200) |_| graph.zoom(&session, false);
        _ = drawTest(&graph, &session);
        for (0..5) |_| graph.pan(-1, -1);
        graph.trace(-1);
        _ = drawTest(&graph, &session);
    }
}

/// How many pixels of a column show something over the tile and the grid, such as the curve.
fn curvePixels(column: i32, theme: *const kit.Theme) usize {
    var count: usize = 0;
    for (@intCast(test_rect.y)..@intCast(test_rect.y + test_rect.h)) |y| {
        const shown = test_canvas.pixels[y * kit.width + @as(usize, @intCast(column))];
        if (!std.meta.eql(shown, theme.tile) and !std.meta.eql(shown, theme.wallpaper)) count += 1;
    }
    return count;
}

test "a steep curve is joined, and an asymptote or a jump isn't" {
    var session: Session = .{};
    // The line crosses the whole view within a pixel of x = 0.3.
    var graph = try opened(&session, "plot(1000*(x - 0.3), -5, 5, -1, 1)");
    graph.cursor = 5;
    var theme = drawTest(&graph, &session);
    const crossing = graph.toScreen(test_rect, 0.3, 0)[0];
    var steep: usize = 0;
    for (0..3) |near| steep += curvePixels(pixel(crossing) - 1 + @as(i32, @intCast(near)), &theme);
    try std.testing.expect(steep > 80);
    for ([_][]const u8{ "plot(1/(x - 0.3), -5, 5, -1, 1)", "plot(9*floor(x - 0.3), -5, 5, -1, 1)" }) |line| {
        graph = try opened(&session, line);
        graph.cursor = 5;
        theme = drawTest(&graph, &session);
        steep = 0;
        for (0..3) |near| steep += curvePixels(pixel(crossing) - 1 + @as(i32, @intCast(near)), &theme);
        try std.testing.expect(steep < 40);
    }
    // At pi/2 the points on both sides are in view, less than the height apart.
    graph = try opened(&session, "plot(tan(x))");
    theme = drawTest(&graph, &session);
    const asymptote = graph.toScreen(test_rect, std.math.pi / 2.0, 0);
    try std.testing.expect(curvePixels(pixel(asymptote[0]), &theme) < 60);
}

test "the drawing marks the cursor on the curve in both themes" {
    var session: Session = .{};
    _ = try session.run("square(x) = x^2");
    var graph = try opened(&session, "plot(square(x))");
    for (0..10) |_| graph.trace(1);
    const rect: kit.Rect = .{ .x = 4, .y = 40, .w = 312, .h = 111 };
    for ([_]kit.BuiltInTheme{ .default, .orange }) |name| {
        const theme = name.load();
        test_canvas.setScale(1);
        test_canvas.clear(theme.background);
        draw(.{ .graph = &graph, .session = &session }, &test_canvas, rect, &theme);
        const point = graph.toScreen(rect, 2, 4);
        const x = pixel(point[0]);
        const y = pixel(point[1]);
        // The frame of the cursor, and the tile inside it.
        try std.testing.expectEqual(theme.highlight, test_canvas.pixels[@intCast((y - 3) * kit.width + x)]);
        try std.testing.expectEqual(theme.tile, test_canvas.pixels[@intCast(y * kit.width + x)]);
        // Nothing outside the rect.
        try std.testing.expectEqual(theme.background, test_canvas.pixels[@intCast((rect.y - 1) * kit.width + x)]);
    }
}
