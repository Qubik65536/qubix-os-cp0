//! Accordion: a section that opens for details and closes to a summary.

const std = @import("std");
const kit = @import("kit");
const Demo = @import("../demo.zig").Demo;
const Reply = @import("../demo.zig").Reply;
const ui = @import("../ui.zig");
const control = @import("../control.zig");

const states = [_][]const u8{ "Normal", "Details", "Disabled" };

var state: usize = 0;
var open = false;
var result: []const u8 = "";

fn handleKey(event: kit.KeyEvent) Reply {
    if (!event.down) return .stay;
    if (event.is(.esc)) return .leave;
    if (control.changeState(&state, states.len, event)) {
        open = state == 1;
        result = "";
        return .stay;
    }
    if (!event.is(.enter)) return .stay;
    if (state == 2) {
        result = control.disabled_result;
        return .stay;
    }
    open = !open;
    result = if (open) "Expanded" else "Collapsed";
    return .stay;
}

fn render(canvas: *kit.Canvas, context: kit.Context) void {
    const theme = context.theme;
    kit.widgets.drawListItem(canvas, theme, .{ .x = 4, .y = 46, .w = 312, .h = 24 }, null, if (open) "v Audio" else "> Audio", state != 2);
    if (open) {
        // Below the header, which ends at row 1.
        ui.readout(canvas, theme, 2, "  Volume", "70%");
        ui.readout(canvas, theme, 3, "  Key sounds", "on");
    } else kit.mono.draw(canvas, 20, 78, "Volume 70%, key sounds on", theme.text);
    control.frame(canvas, context, .{ .title = "Accordion", .states = &states, .state = state, .result = result, .hints = &.{.{ .key = "ent", .action = "expand" }} });
}

pub const demo: Demo = .{
    .info = .{
        .name = "Accordion",
        .category = .navigation,
        .terms = &.{ "expand", "collapse", "section", "show more" },
        .use = "Details that most people skip, such as extra audio settings.",
        .keys = "Enter opens or closes. F/X: Normal, Details and Disabled.",
        .result = "Closed, a summary line still shows the values.",
    },
    .file = "accordion",
    .handleKey = handleKey,
    .render = render,
};
