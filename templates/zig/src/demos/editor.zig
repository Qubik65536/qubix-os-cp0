//! Editor: several lines of text with a cursor. Read only lets the cursor move but not change.

const std = @import("std");
const kit = @import("kit");
const Demo = @import("../demo.zig").Demo;
const Reply = @import("../demo.zig").Reply;
const ui = @import("../ui.zig");
const control = @import("../control.zig");

const states = [_][]const u8{ "Normal", "Read only", "Disabled" };
const width = 30;

var state: usize = 0;
var text: [3][width]u8 = .{ ("Buy milk" ++ @as([22]u8, @splat(' '))).*, ("Call Ana" ++ @as([22]u8, @splat(' '))).*, ("Fix bike" ++ @as([22]u8, @splat(' '))).* };
var line: usize = 0;
var column: usize = 8;
var result: []const u8 = "";

fn handleKey(event: kit.KeyEvent) Reply {
    if (!event.down) return .stay;
    if (event.is(.esc)) return .leave;
    if (control.changeState(&state, states.len, event)) {
        result = "";
        return .stay;
    }
    if (!control.acts(event)) return .stay;
    if (state == 2) {
        result = control.disabled_result;
        return .stay;
    }
    switch (control.step(event)) {
        -1 => if (column > 0) {
            column -= 1;
        } else if (line > 0) {
            line -= 1;
            column = width - 1;
        },
        1 => if (column < width - 1) {
            column += 1;
        } else if (line < text.len - 1) {
            line += 1;
            column = 0;
        },
        else => {},
    }
    if (event.is(.enter)) {
        if (state == 1) {
            result = "Read only: nothing inserted";
        } else {
            // Insert an a at the cursor and push the rest of the line right.
            std.mem.copyBackwards(u8, text[line][column + 1 ..], text[line][column .. width - 1]);
            text[line][column] = 'a';
            column = @min(column + 1, width - 1);
            result = "Inserted a";
        }
    }
    return .stay;
}

fn render(canvas: *kit.Canvas, context: kit.Context) void {
    const theme = context.theme;
    for (text, 0..) |row, index| {
        const y = 52 + @as(i32, @intCast(index)) * 18;
        kit.mono.draw(canvas, ui.left, y, &row, if (state == 2) theme.wallpaper else theme.name);
        if (index == line and state != 2) canvas.fill(.{ .x = ui.left + @as(i32, @intCast(column)) * kit.mono.advance, .y = y - 2, .w = 1, .h = kit.mono.cap_height + 4 }, theme.highlight);
    }
    control.frame(canvas, context, .{ .title = "Editor", .states = &states, .state = state, .result = result, .hints = &.{
        .{ .key = "z/c", .action = "cursor" },
        .{ .key = "ent", .action = "insert" },
    } });
}

pub const demo: Demo = .{
    .info = .{
        .name = "Editor",
        .category = .views,
        .terms = &.{ "text area", "multiline", "cursor", "notes" },
        .use = "Text over several lines, such as a note.",
        .keys = "Z/C moves the cursor, Enter inserts an a. F/X: Normal, Read only, Disabled.",
        .result = "Read only still moves the cursor but changes nothing.",
    },
    .file = "editor",
    .handleKey = handleKey,
    .render = render,
};
