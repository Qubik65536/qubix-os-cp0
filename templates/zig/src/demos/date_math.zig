//! Date math: days since 1970 to a date and its weekday.

const std = @import("std");
const kit = @import("kit");
const Demo = @import("../demo.zig").Demo;
const Reply = @import("../demo.zig").Reply;
const ui = @import("../ui.zig");

/// Dec 18, 2026, as days since Jan 1, 1970.
var days: u47 = 20805;

fn handleKey(event: kit.KeyEvent) Reply {
    if (!event.down) return .stay;
    if (event.is(.esc)) return .leave;
    if (ui.direction(event)) |to| switch (to) {
        .left => days -|= 1,
        .right => days += 1,
        .up => days += 365,
        .down => days -|= 365,
    };
    return .stay;
}

fn render(canvas: *kit.Canvas, context: kit.Context) void {
    const theme = context.theme;
    const date = kit.Date.fromDays(days);
    var printed: [12]u8 = undefined;
    // The clock font has digits only; a date has letters.
    kit.mono.draw(canvas, ui.left, 40, date.print(&printed), theme.name);
    kit.mono.draw(canvas, ui.left, 70, date.weekday(), theme.highlight);
    var buffer: [40]u8 = undefined;
    kit.mono.draw(canvas, ui.left, 92, std.fmt.bufPrint(&buffer, "day {d} since Jan 1, 1970", .{days}) catch unreachable, theme.text);
    kit.mono.draw(canvas, ui.left, 110, std.fmt.bufPrint(&buffer, "{d:0>4}-{d:0>2}-{d:0>2}", .{ date.year, date.month, date.day }) catch unreachable, theme.text);
    kit.widgets.drawTitleBar(canvas, theme, "date math", context.status);
    kit.widgets.drawHintBar(canvas, theme, &.{
        .{ .key = "z/c", .action = "day" },
        .{ .key = "f/x", .action = "year" },
        .{ .key = "esc", .action = "back" },
    }, null);
}

pub const demo: Demo = .{
    .info = .{
        .name = "Date math",
        .category = .runtime,
        .terms = &.{ "Date", "fromDays", "weekday", "print", "calendar" },
        .use = "Dates are written Dec 18, 2026 everywhere. The kit does the calendar.",
        .keys = "Z/C moves a day. F/X moves 365 days.",
        .result = "Feb 29 appears in leap years only. The weekday follows.",
    },
    .file = "date_math",
    .handleKey = handleKey,
    .render = render,
};
