//! Skeleton: grey rows in the shape of the content, while it loads.

const std = @import("std");
const kit = @import("kit");
const Demo = @import("../demo.zig").Demo;
const Reply = @import("../demo.zig").Reply;
const ui = @import("../ui.zig");
const control = @import("../control.zig");

const states = [_][]const u8{ "Normal", "No results", "Disabled" };
const files = [_][]const u8{ "notes.txt", "photo.jpg", "track.mp3" };

var state: usize = 0;
var loaded = false;
var result: []const u8 = "";

fn handleKey(event: kit.KeyEvent) Reply {
    if (!event.down) return .stay;
    if (event.is(.esc)) return .leave;
    if (control.changeState(&state, states.len, event)) {
        loaded = false;
        result = "";
        return .stay;
    }
    if (!event.is(.enter)) return .stay;
    if (state == 2) {
        result = control.disabled_result;
        return .stay;
    }
    loaded = !loaded;
    result = if (loaded) "Loaded" else "Loading";
    return .stay;
}

fn render(canvas: *kit.Canvas, context: kit.Context) void {
    const theme = context.theme;
    for (files, 0..) |name, index| {
        const y = 50 + @as(i32, @intCast(index)) * 24;
        // The same rows in both states, so nothing jumps when the content arrives.
        if (!loaded) {
            canvas.fill(.{ .x = ui.left, .y = y + 4, .w = 120 - @as(i32, @intCast(index)) * 20, .h = 10 }, theme.tile);
            canvas.fill(.{ .x = 250, .y = y + 4, .w = 50, .h = 10 }, theme.tile);
        } else if (state != 1) {
            kit.mono.draw(canvas, ui.left, y + 4, name, theme.name);
            kit.mono.draw(canvas, 250, y + 4, "2 KB", theme.text);
        }
    }
    if (loaded and state == 1) kit.mono.draw(canvas, ui.left, 54, "This folder is empty.", theme.text);
    control.frame(canvas, context, .{ .title = "Skeleton", .states = &states, .state = state, .result = result, .hints = &.{.{ .key = "ent", .action = "load" }} });
}

pub const demo: Demo = .{
    .info = .{
        .name = "Skeleton",
        .category = .feedback,
        .terms = &.{ "loading", "placeholder", "shimmer", "empty" },
        .use = "Rows that are on their way, such as a folder being read.",
        .keys = "Enter loads or unloads. F/X: Normal, No results and Disabled.",
        .result = "Rows keep their places when content arrives. Empty says so.",
    },
    .file = "skeleton",
    .handleKey = handleKey,
    .render = render,
};
