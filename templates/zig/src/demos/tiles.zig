//! Tiles: a full Home grid, six tiles a page, with the same movement as Home.

const std = @import("std");
const kit = @import("kit");
const Demo = @import("../demo.zig").Demo;
const Reply = @import("../demo.zig").Reply;
const ui = @import("../ui.zig");

const App = struct { icon: kit.Icon, name: []const u8 };

const apps = [_]App{
    .{ .icon = .settings, .name = "settings" },
    .{ .icon = .files, .name = "files" },
    .{ .icon = .terminal, .name = "terminal" },
    .{ .icon = .network, .name = "network" },
    .{ .icon = .ssh, .name = "ssh" },
    .{ .icon = .keyboard, .name = "keyboard" },
    .{ .icon = .gps, .name = "gps" },
    .{ .icon = .messages, .name = "messages" },
    .{ .icon = .listener, .name = "listener" },
    .{ .icon = .nfc, .name = "nfc" },
};

var selected: usize = 0;
var opened = false;

fn handleKey(event: kit.KeyEvent) Reply {
    if (!event.down) return .stay;
    if (opened) {
        if (event.is(.esc)) opened = false;
        return .stay;
    }
    if (event.is(.esc)) return .leave;
    if (event.is(.enter)) opened = true;
    if (ui.direction(event)) |to| selected = ui.turnPage(selected, to, apps.len);
    return .stay;
}

fn render(canvas: *kit.Canvas, context: kit.Context) void {
    const theme = context.theme;
    if (opened) {
        kit.widgets.drawTitleBar(canvas, theme, apps[selected].name, context.status);
        _ = ui.paragraph(canvas, 40, "A placeholder for the app. Esc returns to the same tile.", theme.name);
        kit.widgets.drawHintBar(canvas, theme, &.{.{ .key = "esc", .action = "back" }}, null);
        return;
    }
    const page = selected / ui.per_page;
    const first = page * ui.per_page;
    for (apps[first..@min(first + ui.per_page, apps.len)], 0..) |app, slot| {
        kit.widgets.drawTile(canvas, theme, ui.tileRect(slot), app.icon, app.name, first + slot == selected);
    }
    kit.widgets.drawTitleBar(canvas, theme, "qubix@cp0:~$", context.status);
    kit.widgets.drawHintBar(canvas, theme, &.{
        .{ .key = "ent", .action = "open" },
        .{ .key = "fxzc", .action = "move" },
        .{ .key = "esc", .action = "back" },
    }, .{ .count = (apps.len + ui.per_page - 1) / ui.per_page, .current = page });
}

pub const demo: Demo = .{
    .info = .{
        .name = "Tiles",
        .category = .widgets,
        .terms = &.{ "drawTile", "grid", "home" },
        .use = "A launcher-style grid: big targets that four keys reach.",
        .keys = "F/X/Z/C move, also across the page edge. Enter opens a placeholder, Esc returns.",
        .result = "A short last row ends at its last tile. The selection survives the placeholder.",
    },
    .file = "tiles",
    .handleKey = handleKey,
    .render = render,
};
