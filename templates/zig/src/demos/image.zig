//! Image: a picture with a name, and the name alone when the picture is missing.

const std = @import("std");
const kit = @import("kit");
const Demo = @import("../demo.zig").Demo;
const Reply = @import("../demo.zig").Reply;
const ui = @import("../ui.zig");
const control = @import("../control.zig");

const states = [_][]const u8{ "Normal", "Missing", "Disabled" };
const covers = [_][]const u8{ "Platforms", "Harbour", "River" };

var state: usize = 0;
var chosen: usize = 0;
var result: []const u8 = "";

fn handleKey(event: kit.KeyEvent) Reply {
    if (!event.down) return .stay;
    if (event.is(.esc)) return .leave;
    if (control.changeState(&state, states.len, event)) {
        result = "";
        return .stay;
    }
    if (control.step(event) == 0) return .stay;
    if (state == 2) {
        result = control.disabled_result;
        return .stay;
    }
    chosen = control.cycle(chosen, covers.len, event);
    return .stay;
}

/// Mixes two colours, `at` of `last` of the way from `from` to `to`. Whole numbers only, so
/// that every language gets the same pixels.
fn mix(from: kit.Color, to: kit.Color, at: u32, last: u32) [3]u8 {
    const channel = struct {
        fn of(a: u8, b: u8, step: u32, steps: u32) u8 {
            return @intCast((@as(u32, a) * (steps - step) + @as(u32, b) * step) / steps);
        }
    }.of;
    return .{ channel(from.r, to.r, at, last), channel(from.g, to.g, at, last), channel(from.b, to.b, at, last) };
}

/// Picture pixels, one RGB triple each, for a cover of 70 by 70.
var pixels: [70 * 70 * 3]u8 = undefined;

/// A cover, different for each album: a gradient as a picture, with a shape on it.
fn drawCover(canvas: *kit.Canvas, theme: *const kit.Theme, rect: kit.Rect, index: usize) void {
    const ends = [_][2]kit.Color{ .{ theme.main, theme.highlight }, .{ theme.icon, theme.main }, .{ theme.tile, theme.highlight } };
    const from = ends[index][0];
    const to = ends[index][1];
    for (0..70) |row| for (0..70) |column| {
        // Down, across, or along the diagonal.
        const at: u32 = @intCast(switch (index) {
            0 => row,
            1 => column,
            else => (row + column) / 2,
        });
        pixels[(row * 70 + column) * 3 ..][0..3].* = mix(from, to, at, 69);
    };
    canvas.image(rect, &pixels);
    const x: f32 = @floatFromInt(rect.x);
    const y: f32 = @floatFromInt(rect.y);
    switch (index) {
        0 => canvas.fillPolygon(&.{ .{ x + 10, y + 60 }, .{ x + 35, y + 15 }, .{ x + 60, y + 60 } }, theme.tile),
        1 => canvas.fillPolygon(&.{ .{ x + 10, y + 40 }, .{ x + 60, y + 30 }, .{ x + 60, y + 60 }, .{ x + 10, y + 60 } }, theme.tile),
        else => canvas.fillPolygon(&.{ .{ x + 35, y + 10 }, .{ x + 60, y + 35 }, .{ x + 35, y + 60 }, .{ x + 10, y + 35 } }, theme.background),
    }
}

fn render(canvas: *kit.Canvas, context: kit.Context) void {
    const theme = context.theme;
    const rect: kit.Rect = .{ .x = 125, .y = 46, .w = 70, .h = 70 };
    if (state == 1) {
        canvas.stroke(rect, 1, theme.main);
        kit.mono.draw(canvas, rect.x + @divTrunc(rect.w - kit.mono.measure(covers[chosen]), 2), 77, covers[chosen], theme.name);
    } else drawCover(canvas, theme, rect, chosen);
    kit.mono.draw(canvas, 210, 77, covers[chosen], theme.text);
    control.frame(canvas, context, .{ .title = "Image", .states = &states, .state = state, .result = result, .hints = &.{.{ .key = "z/c", .action = "cover" }} });
}

pub const demo: Demo = .{
    .info = .{
        .name = "Image",
        .category = .views,
        .terms = &.{ "picture", "cover", "album art", "thumbnail", "Canvas.image", "pixels" },
        .use = "A picture, such as album art, with its name beside it.",
        .keys = "Z/C chooses a cover. F/X: Normal, Missing and Disabled.",
        .result = "Missing art shows the name in its place. The layout stays.",
    },
    .file = "image",
    .handleKey = handleKey,
    .render = render,
};
