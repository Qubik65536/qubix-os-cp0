//! Tree: folders that open in place, with empty folders shown as empty.

const std = @import("std");
const kit = @import("kit");
const Demo = @import("../demo.zig").Demo;
const Reply = @import("../demo.zig").Reply;
const ui = @import("../ui.zig");
const control = @import("../control.zig");

const states = [_][]const u8{ "Normal", "Empty folder", "Disabled" };

var state: usize = 0;
var open: [2]bool = .{ true, false };
var selected: usize = 0;
var result: []const u8 = "";

/// The visible rows: folders, and the files of open ones.
fn rows(buffer: *[8][]const u8) []const []const u8 {
    var count: usize = 0;
    const folders = [_][]const u8{ "src", "docs" };
    const files = [_][]const []const u8{ &.{ "  main.zig", "  ui.zig" }, if (state == 1) &.{"  (empty)"} else &.{"  guide.md"} };
    for (folders, files, 0..) |folder, inside, index| {
        buffer[count] = folder;
        count += 1;
        if (!open[index]) continue;
        for (inside) |name| {
            buffer[count] = name;
            count += 1;
        }
    }
    return buffer[0..count];
}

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
    var buffer: [8][]const u8 = undefined;
    const shown = rows(&buffer);
    selected = control.cycle(selected, shown.len, event);
    if (event.is(.enter) and shown[selected][0] != ' ') {
        const folder: usize = if (std.mem.eql(u8, shown[selected], "src")) 0 else 1;
        open[folder] = !open[folder];
        selected = @min(selected, rows(&buffer).len - 1);
    }
    return .stay;
}

fn render(canvas: *kit.Canvas, context: kit.Context) void {
    const theme = context.theme;
    var buffer: [8][]const u8 = undefined;
    for (rows(&buffer), 0..) |row, index| {
        kit.widgets.drawListItem(canvas, theme, .{ .x = 4, .y = 44 + @as(i32, @intCast(index)) * 17, .w = 312, .h = 17 }, null, row, index == selected and state != 2);
    }
    control.frame(canvas, context, .{ .title = "Tree", .states = &states, .state = state, .result = result, .hints = &.{
        .{ .key = "z/c", .action = "move" },
        .{ .key = "ent", .action = "open" },
    } });
}

pub const demo: Demo = .{
    .info = .{
        .name = "Tree",
        .category = .data,
        .terms = &.{ "folders", "hierarchy", "outline", "files" },
        .use = "Things inside things, such as folders.",
        .keys = "Z/C moves, Enter opens or closes a folder. F/X: Normal, Empty folder.",
        .result = "An empty folder says so instead of showing nothing.",
    },
    .file = "tree",
    .handleKey = handleKey,
    .render = render,
};
