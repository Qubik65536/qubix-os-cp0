//! Key hints: the keys of a screen and what they do, at the bottom.

const std = @import("std");
const kit = @import("kit");
const Demo = @import("../demo.zig").Demo;
const Reply = @import("../demo.zig").Reply;
const ui = @import("../ui.zig");

const Screen = struct { name: []const u8, hints: []const kit.widgets.Hint, pages: ?kit.widgets.PageIndicator = null };

/// The hint bars of three screens, to compare.
const screens = [_]Screen{
    .{ .name = "Home", .hints = &.{
        .{ .key = "ent", .action = "open" },
        .{ .key = "fxzc", .action = "move" },
        .{ .key = "spc", .action = "find" },
    }, .pages = .{ .count = 2, .current = 0 } },
    .{ .name = "Search", .hints = &.{
        .{ .key = "ent", .action = "open" },
        .{ .key = "esc", .action = "back" },
    } },
    .{ .name = "An app", .hints = &.{
        .{ .key = "ent", .action = "act" },
        .{ .key = "f/x", .action = "state" },
        .{ .key = "fn+h", .action = "help" },
    } },
};

var shown: usize = 0;

fn handleKey(event: kit.KeyEvent) Reply {
    if (!event.down) return .stay;
    if (event.is(.esc)) return .leave;
    if (ui.direction(event)) |to| switch (to) {
        .left => shown = (shown + screens.len - 1) % screens.len,
        .right => shown = (shown + 1) % screens.len,
        else => {},
    };
    return .stay;
}

fn render(canvas: *kit.Canvas, context: kit.Context) void {
    const theme = context.theme;
    const screen = screens[shown];
    kit.widgets.drawTitleBar(canvas, theme, "key hints", context.status);
    var buffer: [32]u8 = undefined;
    kit.mono.draw(canvas, ui.left, 30, std.fmt.bufPrint(&buffer, "{s}  {d} of {d}", .{ screen.name, shown + 1, screens.len }) catch unreachable, theme.highlight);
    _ = ui.paragraph(canvas, 52, "Z/C compares screens. Each bar is drawHintBar with its own keys. Esc goes back.", theme.name);
    kit.mono.draw(canvas, ui.left, 138, "live demo: drawHintBar  v", theme.highlight);
    kit.widgets.drawHintBar(canvas, theme, screen.hints, screen.pages);
}

pub const demo: Demo = .{
    .info = .{
        .name = "Key hints",
        .category = .widgets,
        .terms = &.{ "drawHintBar", "hint bar", "Hint" },
        .use = "The keys a screen answers to, so nobody has to remember them.",
        .keys = "Z/C switches between Home, Search and an app.",
        .result = "Short key names in badges, actions beside them, page dots at the right end.",
    },
    .file = "key_hints",
    .handleKey = handleKey,
    .render = render,
};
