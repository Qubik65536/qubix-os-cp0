//! Event log: a scrolling record of what happened, newest at the bottom.

const std = @import("std");
const kit = @import("kit");
const Demo = @import("../demo.zig").Demo;
const Reply = @import("../demo.zig").Reply;
const ui = @import("../ui.zig");

const kinds = [_][]const u8{ "door opened", "door closed", "motion" };
const max = 20;
const rows = 6;

var log: [max]struct { second: u32, kind: usize } = undefined;
var count: usize = 0;
var scroll: usize = 0;
var seconds_ms: u32 = 0;

fn add(kind: usize) void {
    if (count == max) {
        std.mem.copyForwards(@TypeOf(log[0]), log[0 .. max - 1], log[1..]);
        count -= 1;
    }
    log[count] = .{ .second = seconds_ms / 1000, .kind = kind };
    count += 1;
    scroll = count -| rows;
}

fn handleKey(event: kit.KeyEvent) Reply {
    if (!event.down) return .stay;
    if (event.is(.esc)) return .leave;
    if (event.is(.backspace)) {
        count = 0;
        scroll = 0;
    }
    switch (event.key) {
        .character => |character| if (character >= '1' and character <= '3') add(character - '1'),
        .named => {},
    }
    if (ui.direction(event)) |to| switch (to) {
        .up => scroll -|= 1,
        .down => scroll = @min(scroll + 1, count -| rows),
        else => {},
    };
    return .stay;
}

/// A clock for the timestamps, while the log is open.
fn tickInterval() ?u32 {
    return 1000;
}

fn tick(ms: u32) void {
    seconds_ms +|= ms;
}

fn render(canvas: *kit.Canvas, context: kit.Context) void {
    const theme = context.theme;
    if (count == 0) _ = ui.paragraph(canvas, 30, "Press 1, 2 or 3 to log an event.", theme.text);
    for (log[scroll..@min(scroll + rows, count)], 0..) |entry, row| {
        var buffer: [32]u8 = undefined;
        kit.mono.draw(canvas, ui.left, 26 + @as(i32, @intCast(row)) * 20, std.fmt.bufPrint(&buffer, "{d:>4} s  {s}", .{ entry.second, kinds[entry.kind] }) catch unreachable, if (scroll + row + 1 == count) theme.highlight else theme.name);
    }
    kit.widgets.drawTitleBar(canvas, theme, "event log", context.status);
    kit.widgets.drawHintBar(canvas, theme, &.{
        .{ .key = "1-3", .action = "log" },
        .{ .key = "f/x", .action = "scroll" },
        .{ .key = "bksp", .action = "clear" },
    }, null);
}

pub const demo: Demo = .{
    .info = .{
        .name = "Event log",
        .category = .recipes,
        .terms = &.{ "log", "history", "scroll", "timestamps" },
        .use = "Keep the last twenty events and scroll through them.",
        .keys = "Press 1, 2 and 3 a few times. F/X scrolls, Backspace clears.",
        .result = "The newest line is highlighted. After twenty, the oldest goes.",
    },
    .file = "event_log",
    .handleKey = handleKey,
    .render = render,
    .tickInterval = tickInterval,
    .tick = tick,
};
