//! Date picker: a day that Z and C move, across months and years.

const std = @import("std");
const kit = @import("kit");
const Demo = @import("../demo.zig").Demo;
const Reply = @import("../demo.zig").Reply;
const ui = @import("../ui.zig");
const control = @import("../control.zig");

const states = [_][]const u8{ "Normal", "Week", "Disabled" };

var state: usize = 0;
/// Dec 18, 2026, as days since 1970.
var days: i32 = 20805;
var result: []const u8 = "";

fn handleKey(event: kit.KeyEvent) Reply {
    if (!event.down) return .stay;
    if (event.is(.esc)) return .leave;
    if (control.changeState(&state, states.len, event)) {
        result = "";
        return .stay;
    }
    const step = control.step(event);
    if (step == 0) return .stay;
    if (state == 2) {
        result = control.disabled_result;
        return .stay;
    }
    const before = kit.Date.fromDays(@intCast(days));
    // Dates start at Jan 1, 1970.
    days = @max(0, days + step * @as(i32, if (state == 1) 7 else 1));
    result = if (kit.Date.fromDays(@intCast(days)).month != before.month) "A new month" else "";
    return .stay;
}

fn render(canvas: *kit.Canvas, context: kit.Context) void {
    const theme = context.theme;
    const date = kit.Date.fromDays(@intCast(days));
    var printed: [12]u8 = undefined;
    const text = date.print(&printed);
    // The clock font has digits only; a date has letters.
    kit.mono.draw(canvas, 160 - @divTrunc(kit.mono.measure(text), 2), 70, text, if (state == 2) theme.wallpaper else theme.name);
    kit.mono.draw(canvas, 160 - @divTrunc(kit.mono.measure(date.weekday()), 2), 96, date.weekday(), theme.text);
    control.frame(canvas, context, .{ .title = "Date picker", .states = &states, .state = state, .result = result, .hints = &.{.{ .key = "z/c", .action = "day" }} });
}

pub const demo: Demo = .{
    .info = .{
        .name = "Date picker",
        .category = .fields,
        .terms = &.{ "calendar", "day", "Date" },
        .use = "A day, such as for an event.",
        .keys = "Z/C moves a day. F/X: Normal, Week and Disabled.",
        .result = "Crossing the end of a month says so. Dec 31 leads to Jan 1.",
    },
    .file = "date_picker",
    .handleKey = handleKey,
    .render = render,
};
