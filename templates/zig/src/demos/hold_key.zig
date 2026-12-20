//! Hold key: telling a tap from a hold, as Esc and Tab do on the device.

const std = @import("std");
const kit = @import("kit");
const Demo = @import("../demo.zig").Demo;
const Reply = @import("../demo.zig").Reply;
const ui = @import("../ui.zig");

const hold_ms = 600;

var down = false;
var held_ms: u32 = 0;
var verdict: []const u8 = "hold or tap Enter";

fn handleKey(event: kit.KeyEvent) Reply {
    if (event.down and event.is(.esc)) return .leave;
    if (!event.is(.enter)) return .stay;
    if (event.down and !down) {
        down = true;
        held_ms = 0;
        verdict = "down...";
    } else if (!event.down and down) {
        down = false;
        if (held_ms < hold_ms) verdict = "tap";
    }
    return .stay;
}

/// While the key is down, count time until it becomes a hold.
fn tickInterval() ?u32 {
    return if (down and held_ms < hold_ms) 20 else null;
}

fn tick(elapsed_ms: u32) void {
    held_ms += elapsed_ms;
    // A hold acts while the key is still down, as Tab locks before it is released.
    if (held_ms >= hold_ms) verdict = "hold";
}

fn render(canvas: *kit.Canvas, context: kit.Context) void {
    const theme = context.theme;
    const bar: kit.Rect = .{ .x = ui.left, .y = 50, .w = 300, .h = 12 };
    canvas.stroke(bar, 1, theme.main);
    const filled: i32 = @intCast(@as(u32, @min(held_ms, hold_ms)) * 298 / hold_ms);
    canvas.fill(.{ .x = bar.x + 1, .y = bar.y + 1, .w = filled, .h = 10 }, theme.highlight);
    kit.mono.draw(canvas, ui.left, 30, verdict, theme.name);
    var buffer: [32]u8 = undefined;
    kit.mono.draw(canvas, ui.left, 74, std.fmt.bufPrint(&buffer, "{d} ms of {d}", .{ @min(held_ms, 9999), hold_ms }) catch unreachable, theme.text);
    _ = ui.paragraph(canvas, 98, "The hold happens at 600 ms, before you let go.", theme.text);
    kit.widgets.drawTitleBar(canvas, theme, "hold key", context.status);
    kit.widgets.drawHintBar(canvas, theme, &.{
        .{ .key = "ent", .action = "tap or hold" },
        .{ .key = "esc", .action = "back" },
    }, null);
}

pub const demo: Demo = .{
    .info = .{
        .name = "Hold key",
        .category = .input,
        .terms = &.{ "hold", "tap", "long press", "key up" },
        .use = "One key, two actions: tap for one, hold for the other.",
        .keys = "Tap Enter, then hold it for a second.",
        .result = "A tap shows on release. A hold shows at 600 ms while the key is still down.",
    },
    .file = "hold_key",
    .handleKey = handleKey,
    .render = render,
    .tickInterval = tickInterval,
    .tick = tick,
};
