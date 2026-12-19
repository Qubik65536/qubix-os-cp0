//! List: the full Search screen. Type to filter, move with Fn and the arrows, open with Enter.

const std = @import("std");
const kit = @import("kit");
const Demo = @import("../demo.zig").Demo;
const Reply = @import("../demo.zig").Reply;
const ui = @import("../ui.zig");

const names = [_][]const u8{ "settings", "files", "terminal", "network", "ssh", "keyboard", "gps", "messages", "listener", "nfc" };
const rows = 4;
const row_height = 26;

var query: [24]u8 = undefined;
var length: usize = 0;
var selected: usize = 0;
var opened: ?[]const u8 = null;

/// The names that contain the query. Names that start with it come first.
fn matches(buffer: *[names.len][]const u8) []const []const u8 {
    var count: usize = 0;
    for ([_]bool{ true, false }) |at_start| {
        for (names) |name| {
            const at = std.ascii.findIgnoreCase(name, query[0..length]) orelse continue;
            if ((at == 0) != at_start) continue;
            buffer[count] = name;
            count += 1;
        }
    }
    return buffer[0..count];
}

fn handleKey(event: kit.KeyEvent) Reply {
    if (!event.down) return .stay;
    if (opened != null) {
        if (event.is(.esc)) opened = null;
        return .stay;
    }
    var buffer: [names.len][]const u8 = undefined;
    const found = matches(&buffer);
    switch (event.key) {
        .character => |character| if (length < query.len and !event.ctrl and !event.alt) {
            query[length] = character;
            length += 1;
            selected = 0;
        },
        .named => |named| switch (named) {
            .esc => return .leave,
            .backspace => {
                length -|= 1;
                selected = 0;
            },
            .up => selected -|= 1,
            .down => if (selected + 1 < found.len) {
                selected += 1;
            },
            .enter => if (found.len > 0) {
                opened = found[selected];
            },
            else => {},
        },
    }
    return .stay;
}

fn render(canvas: *kit.Canvas, context: kit.Context) void {
    const theme = context.theme;
    if (opened) |name| {
        kit.widgets.drawTitleBar(canvas, theme, name, context.status);
        _ = ui.paragraph(canvas, 40, "A placeholder. Esc returns with the query and the selection kept.", theme.name);
        kit.widgets.drawHintBar(canvas, theme, &.{.{ .key = "esc", .action = "back" }}, null);
        return;
    }
    kit.widgets.drawTextField(canvas, theme, .{ .x = 4, .y = 22, .w = 312, .h = 23 }, "~$", query[0..length]);
    var buffer: [names.len][]const u8 = undefined;
    const found = matches(&buffer);
    const first = (selected + 1) -| rows;
    for (found[first..@min(first + rows, found.len)], first..) |name, position| {
        const rect: kit.Rect = .{ .x = 4, .y = 48 + @as(i32, @intCast(position - first)) * row_height, .w = 312, .h = row_height };
        kit.widgets.drawListItem(canvas, theme, rect, null, name, position == selected);
    }
    if (found.len == 0) kit.mono.draw(canvas, 12, 58, "no app has this in its name", theme.text);
    kit.widgets.drawTitleBar(canvas, theme, "find", context.status);
    kit.widgets.drawHintBar(canvas, theme, &.{
        .{ .key = "ent", .action = "open" },
        .{ .key = "fn+f/x", .action = "move" },
        .{ .key = "esc", .action = "back" },
    }, null);
}

pub const demo: Demo = .{
    .info = .{
        .name = "List",
        .category = .widgets,
        .terms = &.{ "drawListItem", "drawTextField", "search", "filter" },
        .use = "A long list that you narrow down by typing, like Search.",
        .keys = "Type to filter. Fn+F and Fn+X move, because plain letters type. Enter opens.",
        .result = "Names that start with the text come first. The fifth match scrolls into view.",
    },
    .file = "list",
    .handleKey = handleKey,
    .render = render,
};
