//! Text entry: a field where plain letters type, with Backspace and a line to commit.

const std = @import("std");
const kit = @import("kit");
const Demo = @import("../demo.zig").Demo;
const Reply = @import("../demo.zig").Reply;
const ui = @import("../ui.zig");

var line: [30]u8 = undefined;
var length: usize = 0;
var committed: [3][30]u8 = undefined;
var committed_length: [3]usize = @splat(0);
var count: usize = 0;

fn commit() void {
    if (length == 0) return;
    // The newest line goes first.
    var index: usize = @min(count, committed.len - 1);
    while (index > 0) : (index -= 1) {
        committed[index] = committed[index - 1];
        committed_length[index] = committed_length[index - 1];
    }
    committed[0] = line;
    committed_length[0] = length;
    count = @min(count + 1, committed.len);
    length = 0;
}

fn handleKey(event: kit.KeyEvent) Reply {
    if (!event.down) return .stay;
    switch (event.key) {
        .character => |character| if (length < line.len and !event.ctrl and !event.alt) {
            line[length] = character;
            length += 1;
        } else if (event.ctrl and character == 'u') {
            length = 0;
        },
        .named => |named| switch (named) {
            .esc => return .leave,
            .space => if (length < line.len) {
                line[length] = ' ';
                length += 1;
            },
            .backspace => length -|= 1,
            .enter => commit(),
            else => {},
        },
    }
    return .stay;
}

fn render(canvas: *kit.Canvas, context: kit.Context) void {
    const theme = context.theme;
    kit.widgets.drawTextField(canvas, theme, .{ .x = 4, .y = 22, .w = 312, .h = 23 }, "~$", line[0..length]);
    var buffer: [24]u8 = undefined;
    kit.mono.draw(canvas, ui.left, 52, std.fmt.bufPrint(&buffer, "{d} of {d} characters", .{ length, line.len }) catch unreachable, theme.text);
    for (0..count) |index| {
        kit.mono.draw(canvas, ui.left, 74 + @as(i32, @intCast(index)) * 18, committed[index][0..committed_length[index]], if (index == 0) theme.name else theme.text);
    }
    kit.widgets.drawTitleBar(canvas, theme, "text entry", context.status);
    kit.widgets.drawHintBar(canvas, theme, &.{
        .{ .key = "ent", .action = "commit" },
        .{ .key = "bksp", .action = "delete" },
        .{ .key = "ctrl+u", .action = "clear" },
    }, null);
}

pub const demo: Demo = .{
    .info = .{
        .name = "Text entry",
        .category = .input,
        .terms = &.{ "drawTextField", "typing", "field", "input" },
        .use = "Typing into a field. Plain letters type, so they cannot move.",
        .keys = "Type fxzc: they appear as text. Backspace deletes, Ctrl+U clears, Enter commits.",
        .result = "The field stops at 30 characters. Committed lines list below, newest first.",
    },
    .file = "text_entry",
    .handleKey = handleKey,
    .render = render,
};
