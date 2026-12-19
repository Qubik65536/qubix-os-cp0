//! Button: an action on Enter, a pressed state that stays, and a busy state that ignores repeats.

const std = @import("std");
const kit = @import("kit");
const Demo = @import("../demo.zig").Demo;
const Reply = @import("../demo.zig").Reply;
const ui = @import("../ui.zig");
const control = @import("../control.zig");

const states = [_][]const u8{ "Normal", "Toggle", "Busy", "Disabled" };

var state: usize = 0;
var saves: u32 = 0;
var pinned = false;
var result: []const u8 = "";
var buffer: [24]u8 = undefined;

fn handleKey(event: kit.KeyEvent) Reply {
    if (!event.down) return .stay;
    if (event.is(.esc)) return .leave;
    if (control.changeState(&state, states.len, event)) {
        result = "";
        return .stay;
    }
    if (!event.is(.enter)) return .stay;
    result = switch (state) {
        0 => saved: {
            saves += 1;
            break :saved std.fmt.bufPrint(&buffer, "Saved {d} time{s}", .{ saves, if (saves == 1) "" else "s" }) catch unreachable;
        },
        1 => pin: {
            pinned = !pinned;
            break :pin if (pinned) "Pinned" else "Unpinned";
        },
        2 => "Busy: Enter ignored, one save runs",
        else => control.disabled_result,
    };
    return .stay;
}

fn render(canvas: *kit.Canvas, context: kit.Context) void {
    const theme = context.theme;
    const label = switch (state) {
        1 => "Pin track",
        2 => "Saving...",
        else => "Save draft",
    };
    control.box(canvas, theme, 70, 168, label, state != 1 or pinned, state >= 2);
    control.frame(canvas, context, .{ .title = "Button", .states = &states, .state = state, .result = result, .hints = &.{.{ .key = "ent", .action = "act" }} });
}

pub const demo: Demo = .{
    .info = .{
        .name = "Button",
        .category = .actions,
        .terms = &.{ "Toggle", "pressed", "busy", "action" },
        .use = "One action, such as Save. A toggle keeps its pressed state.",
        .keys = "Enter acts. F/X: Normal, Toggle, Busy and Disabled.",
        .result = "Busy ignores a second Enter, so only one save runs.",
    },
    .file = "button",
    .handleKey = handleKey,
    .render = render,
};
