//! Search: an inventory you narrow by typing, with counts and an empty state.

const std = @import("std");
const kit = @import("kit");
const Demo = @import("../demo.zig").Demo;
const Reply = @import("../demo.zig").Reply;
const ui = @import("../ui.zig");

const Item = struct { name: []const u8, count: u32 };
const items = [_]Item{
    .{ .name = "M3 screw", .count = 120 },
    .{ .name = "M3 nut", .count = 80 },
    .{ .name = "M3 washer", .count = 64 },
    .{ .name = "LoRa antenna", .count = 2 },
    .{ .name = "USB-C cable", .count = 3 },
    .{ .name = "SD card", .count = 5 },
};
const rows = 4;

var query: [20]u8 = undefined;
var length: usize = 0;
var selected: usize = 0;

fn matches(buffer: *[items.len]Item) []const Item {
    var count: usize = 0;
    for (items) |item| {
        if (std.ascii.findIgnoreCase(item.name, query[0..length]) == null) continue;
        buffer[count] = item;
        count += 1;
    }
    return buffer[0..count];
}

fn handleKey(event: kit.KeyEvent) Reply {
    if (!event.down) return .stay;
    var buffer: [items.len]Item = undefined;
    const found = matches(&buffer);
    switch (event.key) {
        .character => |character| if (length < query.len and !event.ctrl) {
            query[length] = character;
            length += 1;
            selected = 0;
        },
        .named => |named| switch (named) {
            .esc => return .leave,
            .space => if (length < query.len) {
                query[length] = ' ';
                length += 1;
                selected = 0;
            },
            .backspace => {
                length -|= 1;
                selected = 0;
            },
            .up => selected -|= 1,
            .down => if (selected + 1 < found.len) {
                selected += 1;
            },
            else => {},
        },
    }
    return .stay;
}

fn render(canvas: *kit.Canvas, context: kit.Context) void {
    const theme = context.theme;
    kit.widgets.drawTextField(canvas, theme, .{ .x = 4, .y = 22, .w = 312, .h = 23 }, "~$", query[0..length]);
    var buffer: [items.len]Item = undefined;
    const found = matches(&buffer);
    const first = (selected + 1) -| rows;
    for (found[first..@min(first + rows, found.len)], first..) |item, position| {
        const rect: kit.Rect = .{ .x = 4, .y = 48 + @as(i32, @intCast(position - first)) * 26, .w = 312, .h = 26 };
        kit.widgets.drawListItem(canvas, theme, rect, null, item.name, position == selected);
        var count: [8]u8 = undefined;
        kit.mono.drawRightAligned(canvas, 304, rect.y + 9, std.fmt.bufPrint(&count, "{d}", .{item.count}) catch unreachable, if (position == selected and theme.selected == .fill) theme.text_on_main else theme.name);
    }
    if (found.len == 0) kit.mono.draw(canvas, 12, 58, "nothing in stock by that name", theme.text);
    kit.widgets.drawTitleBar(canvas, theme, "stock", context.status);
    kit.widgets.drawHintBar(canvas, theme, &.{
        .{ .key = "fn+f/x", .action = "move" },
        .{ .key = "bksp", .action = "delete" },
        .{ .key = "esc", .action = "back" },
    }, null);
}

pub const demo: Demo = .{
    .info = .{
        .name = "Search",
        .category = .recipes,
        .terms = &.{ "filter", "inventory", "stock", "find" },
        .use = "Text entry, a list and an empty state together: find a part in stock.",
        .keys = "Type m3, then lora, then zz. Fn+F/X moves through matches.",
        .result = "Counts stay aligned on the right. No match says so in plain words.",
    },
    .file = "search",
    .handleKey = handleKey,
    .render = render,
};
