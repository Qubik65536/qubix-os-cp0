//! Clipboard: copies the selection. An empty selection copies nothing.

const std = @import("std");
const kit = @import("kit");
const Demo = @import("../demo.zig").Demo;
const Reply = @import("../demo.zig").Reply;
const ui = @import("../ui.zig");
const control = @import("../control.zig");

const states = [_][]const u8{ "Normal", "No text", "Disabled" };
const sample = "Hello Qubix";

var state: usize = 0;
var copied: usize = 0;
var result: []const u8 = "";
var buffer: [32]u8 = undefined;

fn handleKey(event: kit.KeyEvent) Reply {
    if (!event.down) return .stay;
    if (event.is(.esc)) return .leave;
    if (control.changeState(&state, states.len, event)) {
        result = "";
        return .stay;
    }
    if (!event.is(.enter)) return .stay;
    result = switch (state) {
        0 => copy: {
            copied = sample.len;
            break :copy std.fmt.bufPrint(&buffer, "Copied {d} characters", .{copied}) catch unreachable;
        },
        1 => "Nothing selected: nothing copied",
        else => control.disabled_result,
    };
    return .stay;
}

fn render(canvas: *kit.Canvas, context: kit.Context) void {
    const theme = context.theme;
    const text = "Say " ++ sample ++ " to your friends";
    kit.mono.draw(canvas, 30, 70, text, theme.text);
    // The selection: the sample, highlighted, unless the state has none.
    if (state != 1) {
        canvas.fill(.{ .x = 30 + 4 * kit.mono.advance - 1, .y = 66, .w = kit.mono.measure(sample) + 2, .h = 17 }, theme.main);
        kit.mono.draw(canvas, 30 + 4 * kit.mono.advance, 70, sample, theme.text_on_main);
    }
    var clip: [32]u8 = undefined;
    kit.mono.draw(canvas, 30, 96, std.fmt.bufPrint(&clip, "clipboard: {s}", .{if (copied > 0) sample else "empty"}) catch unreachable, theme.name);
    control.frame(canvas, context, .{ .title = "Clipboard", .states = &states, .state = state, .result = result, .hints = &.{.{ .key = "ent", .action = "copy" }} });
}

pub const demo: Demo = .{
    .info = .{
        .name = "Clipboard",
        .category = .actions,
        .terms = &.{ "copy", "paste", "selection" },
        .use = "Copy what is selected, for pasting elsewhere.",
        .keys = "Enter copies. F/X: Normal, No text and Disabled.",
        .result = "With nothing selected, the clipboard keeps what it had.",
    },
    .file = "clipboard",
    .handleKey = handleKey,
    .render = render,
};
