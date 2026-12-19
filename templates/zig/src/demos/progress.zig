//! Progress: how much of a known amount of work is done.

const std = @import("std");
const kit = @import("kit");
const Demo = @import("../demo.zig").Demo;
const Reply = @import("../demo.zig").Reply;
const ui = @import("../ui.zig");
const control = @import("../control.zig");

const states = [_][]const u8{ "Normal", "Paused", "Disabled" };

var state: usize = 0;
var done: i32 = 60;
var result: []const u8 = "";

fn handleKey(event: kit.KeyEvent) Reply {
    if (!event.down) return .stay;
    if (event.is(.esc)) return .leave;
    if (control.changeState(&state, states.len, event)) {
        result = "";
        return .stay;
    }
    if (control.step(event) == 0) return .stay;
    if (state != 0) {
        result = if (state == 1) "Paused: the value stays" else control.disabled_result;
        return .stay;
    }
    done = control.adjust(done, 10, 0, 100, event);
    result = if (done == 100) "Copied" else "";
    return .stay;
}

fn render(canvas: *kit.Canvas, context: kit.Context) void {
    const theme = context.theme;
    kit.mono.draw(canvas, 20, 56, "Copying holiday.mp4", theme.name);
    canvas.stroke(.{ .x = 20, .y = 74, .w = 280, .h = 12 }, 1, theme.main);
    canvas.fill(.{ .x = 22, .y = 76, .w = @divTrunc(276 * done, 100), .h = 8 }, if (state == 0) theme.highlight else theme.wallpaper);
    var buffer: [24]u8 = undefined;
    kit.mono.draw(canvas, 20, 96, std.fmt.bufPrint(&buffer, "{d}%{s}", .{ done, if (state == 1) "  paused" else "" }) catch unreachable, theme.text);
    control.frame(canvas, context, .{ .title = "Progress", .states = &states, .state = state, .result = result, .hints = &.{.{ .key = "z/c", .action = "-/+" }} });
}

pub const demo: Demo = .{
    .info = .{
        .name = "Progress",
        .category = .feedback,
        .terms = &.{ "progress bar", "percent", "copy" },
        .use = "Work of known size, such as copying a file.",
        .keys = "C advances, Z goes back. F/X: Normal, Paused and Disabled.",
        .result = "Paused keeps the known value instead of resetting it.",
    },
    .file = "progress",
    .handleKey = handleKey,
    .render = render,
};
