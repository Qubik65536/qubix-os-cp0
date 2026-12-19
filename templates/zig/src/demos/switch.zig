//! Switch: turns a setting on or off at once, with the value in words too.

const std = @import("std");
const kit = @import("kit");
const Demo = @import("../demo.zig").Demo;
const Reply = @import("../demo.zig").Reply;
const ui = @import("../ui.zig");
const control = @import("../control.zig");

const states = [_][]const u8{ "Normal", "Compact", "Disabled" };

var state: usize = 0;
var on = false;
var result: []const u8 = "";

fn handleKey(event: kit.KeyEvent) Reply {
    if (!event.down) return .stay;
    if (event.is(.esc)) return .leave;
    if (control.changeState(&state, states.len, event)) {
        result = "";
        return .stay;
    }
    if (!event.is(.enter)) return .stay;
    if (state == 2) {
        result = control.disabled_result;
        return .stay;
    }
    on = !on;
    result = if (on) "Sound muted" else "Sound on";
    return .stay;
}

fn render(canvas: *kit.Canvas, context: kit.Context) void {
    const theme = context.theme;
    const muted = state == 2;
    const track: kit.Rect = .{ .x = 200, .y = 72, .w = 36, .h = 16 };
    canvas.fill(track, if (on and !muted) theme.main else theme.tile);
    canvas.stroke(track, 1, if (muted) theme.wallpaper else theme.main);
    canvas.fill(.{ .x = if (on) 222 else 202, .y = 74, .w = 12, .h = 12 }, if (muted) theme.wallpaper else theme.highlight);
    if (state != 1) kit.mono.draw(canvas, 70, 76, "Mute sound", if (muted) theme.wallpaper else theme.name);
    kit.mono.draw(canvas, 246, 76, if (on) "on" else "off", theme.text);
    control.frame(canvas, context, .{ .title = "Switch", .states = &states, .state = state, .result = result, .hints = &.{.{ .key = "ent", .action = "switch" }} });
}

pub const demo: Demo = .{
    .info = .{
        .name = "Switch",
        .category = .actions,
        .terms = &.{ "toggle switch", "on off", "setting" },
        .use = "A setting that applies at once, such as Mute in Quick Controls.",
        .keys = "Enter switches. F/X: Normal, Compact and Disabled.",
        .result = "The word on or off repeats the position, even in Compact.",
    },
    .file = "switch",
    .handleKey = handleKey,
    .render = render,
};
