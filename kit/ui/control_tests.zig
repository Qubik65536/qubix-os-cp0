//! Tests of the components for controls: accordion, alert, menu, rating, select, skeleton and
//! steps. Their layout, their colours in both themes, and how they look disabled.

const std = @import("std");
const canvases = @import("../canvas.zig");
const fonts = @import("../font.zig");
const themes = @import("../theme.zig");
const ui_module = @import("ui.zig");

const Canvas = canvases.Canvas;
const Color = canvases.Color;
const Rect = canvases.Rect;
const Theme = themes.Theme;
const Ui = ui_module.Ui;

// Too large for the stack.
var canvas: Canvas = .{};
// Parsed at run time: at compile time it would take too long.
var loaded: [2]Theme = undefined;

fn bothThemes() *const [2]Theme {
    loaded = .{ themes.BuiltIn.default.load(), themes.BuiltIn.orange.load() };
    return &loaded;
}

fn begin(theme: *const Theme) Ui {
    canvas.clear(theme.background);
    return .begin(&canvas, .{ .theme = theme, .status = .{} });
}

fn pixel(x: i32, y: i32) Color {
    return canvas.pixels[@intCast(y * canvases.width + x)];
}

fn expectRect(rect: Rect, x: i32, y: i32, w: i32, h: i32) !void {
    try std.testing.expectEqual(Rect{ .x = x, .y = y, .w = w, .h = h }, rect);
}

test "a menu has a compact row for each action, the focused one selected" {
    for (bothThemes()) |*theme| {
        for ([_]bool{ false, true }) |disabled| {
            var ui = begin(theme);
            const focus: ui_module.TabsState = .{ .selected = 1, .disabled = disabled };
            const menu = ui.menu(&focus, &.{ "Open", "Edit", "Move" });
            ui.add(menu);
            ui.end();
            try expectRect(menu.rect, 4, 3, 312, 3 * ui_module.compact_height);
            try std.testing.expectEqual(disabled, menu.style.disabled);
            // The focused row is the selected tile; the others are tiles. A disabled menu marks
            // it with corners on a tile, so its muted text stays readable.
            const second = ui.element(menu.first).next;
            try std.testing.expectEqual(if (disabled) theme.tile else theme.selected_tile, pixel(160, ui.element(second).rect.y + 1));
            try std.testing.expectEqual(theme.tile, pixel(160, menu.rect.y + 1));
        }
    }
}

test "the selected tab of disabled tabs keeps its text readable, in either style" {
    for (bothThemes()) |*theme| {
        for ([_]ui_module.TabStyle{ .plain, .segmented }) |style| {
            var ui = begin(theme);
            const focus: ui_module.TabsState = .{ .selected = 1, .disabled = true };
            const tabs = ui.tabs(&focus, &.{ "One", "Two", "Three" }, .{ .style = style });
            ui.add(tabs);
            ui.end();
            const chosen = ui.element(ui.element(tabs.first).next).rect;
            // No filled selection behind it, and its text drawn in the disabled colour.
            var text_pixels: usize = 0;
            var y = chosen.y;
            while (y < chosen.y + chosen.h) : (y += 1) {
                var x = chosen.x;
                while (x < chosen.x + chosen.w) : (x += 1) {
                    const colour = pixel(x, y);
                    try std.testing.expect(!std.meta.eql(colour, theme.selected_tile) or std.meta.eql(theme.selected_tile, theme.tile));
                    try std.testing.expect(!std.meta.eql(colour, theme.main) or std.meta.eql(theme.main, theme.disabled));
                    if (std.meta.eql(colour, theme.disabled)) text_pixels += 1;
                }
            }
            try std.testing.expect(text_pixels > 10);
        }
    }
}

test "a select keeps its width whatever is saved, and opens over what is below it" {
    for (bothThemes()) |*theme| {
        var widths: [2]i32 = undefined;
        for ([_]usize{ 0, 1 }) |saved| {
            var ui = begin(theme);
            const select = ui.select(&.{ "Default", "Orange" }, saved, .{});
            ui.add(ui.row().child(select));
            ui.end();
            widths[saved] = select.rect.w;
            try std.testing.expectEqual(ui_module.row_height, select.rect.h);
        }
        try std.testing.expectEqual(widths[0], widths[1]);
        var ui = begin(theme);
        const open: ui_module.TabsState = .{ .selected = 1 };
        const select = ui.select(&.{ "Default", "Orange" }, 0, .{ .open = &open });
        // A later part of the screen, filled, where the menu opens.
        const below = ui.box().height(40).background(.highlight);
        ui.add(.{ ui.row().child(select), below });
        ui.end();
        // The menu doesn't push what follows: it is as wide as the field, right under it.
        try std.testing.expectEqual(select.rect.y + ui_module.row_height + ui_module.screen_gap, below.rect.y);
        const menu = ui.element(ui.overlays[0].index);
        try expectRect(menu.rect, select.rect.x, select.rect.y + ui_module.row_height, select.rect.w, 2 * ui_module.compact_height);
        // Its rows show over the later part, which is covered where they are.
        const selected_row = ui.element(menu.last).rect;
        try std.testing.expectEqual(theme.selected_tile, pixel(selected_row.x + 2, selected_row.y + 2));
        try std.testing.expectEqual(theme.tile, pixel(menu.rect.x + 2, menu.rect.y + 2));
        try std.testing.expectEqual(theme.highlight, pixel(menu.rect.x + menu.rect.w + 2, below.rect.y + 2));
    }
}

test "a select near the bottom opens over its field, and a long menu scrolls to its choice" {
    const labels = [_][]const u8{ "1 min", "2 min", "5 min", "10 min", "30 min", "1 hour", "2 hours", "never" };
    for (bothThemes()) |*theme| {
        var ui = begin(theme);
        const open: ui_module.TabsState = .{ .selected = 6 };
        const select = ui.select(&labels, 0, .{ .open = &open });
        ui.add(.{ ui.box().height(80), ui.row().child(select) });
        ui.end();
        const menu = ui.element(ui.overlays[0].index);
        // More room above than below: it opens upwards and doesn't reach past the top.
        const choice = ui.element(menu.first);
        try std.testing.expect(choice.rect.y + choice.rect.h <= select.rect.y + 1);
        // The menu is taller than the room, so it scrolls: the chosen row ends inside it.
        var row = ui.element(menu.first);
        for (0..6) |_| row = ui.element(row.next);
        try std.testing.expect(row.rect.y >= 3 and row.rect.y + row.rect.h <= select.rect.y);
    }
}

test "an accordion has a header row and its body indented under it" {
    for (bothThemes()) |*theme| {
        for ([_]bool{ false, true }) |open| {
            var ui = begin(theme);
            const body = ui.text(if (open) "Volume 70%" else "summary");
            const accordion = ui.accordion("Audio", open, body, .{ .selected = true });
            ui.add(accordion);
            ui.end();
            const header = ui.element(accordion.first);
            try expectRect(header.rect, 4, 3, 312, ui_module.row_height);
            try std.testing.expectEqualStrings(if (open) "v Audio" else "> Audio", ui.element(header.first).content.text);
            try std.testing.expectEqual(4 + 12, body.rect.x);
            try std.testing.expectEqual(3 + ui_module.row_height + 8, body.rect.y);
        }
    }
}

test "an alert has a bar down its left side, in the highlight when something failed" {
    for (bothThemes()) |*theme| {
        for ([_]bool{ false, true }) |failed| for ([_]bool{ false, true }) |disabled| {
            var ui = begin(theme);
            const alert = ui.alert("Could not save", "Free 2 MB, then press Enter to retry.", .{ .failed = failed }).disabled(disabled);
            const extra = ui.text("Enter dismisses");
            _ = alert.child(extra);
            ui.add(alert);
            ui.end();
            const bar = if (disabled) theme.disabled else if (failed) theme.highlight else theme.main;
            try std.testing.expectEqual(bar, pixel(alert.rect.x, alert.rect.y + 1));
            try std.testing.expectEqual(bar, pixel(alert.rect.x + 3, alert.rect.y + alert.rect.h - 1));
            try std.testing.expectEqual(theme.tile, pixel(alert.rect.x + 4, alert.rect.y + 1));
            // The text starts a medium step right of the bar, and an added line is small.
            try std.testing.expectEqual(alert.rect.x + 4 + 8, ui.element(alert.first).rect.x);
            try std.testing.expectEqual(fonts.small.lineHeight(), extra.rect.h);
        };
    }
}

test "a rating lights its first stars, and mutes them when disabled" {
    for (bothThemes()) |*theme| {
        for ([_]bool{ false, true }) |disabled| {
            var ui = begin(theme);
            const rating = ui.rating(3, 5, .{ .disabled = disabled });
            ui.add(ui.row().child(rating));
            ui.end();
            try std.testing.expectEqual(5 * 18 + 4 * 8, rating.rect.w);
            const third = ui.element(ui.element(ui.element(rating.first).next).next);
            const fourth = ui.element(third.next);
            const lit = if (disabled) theme.disabled else theme.highlight;
            try std.testing.expectEqual(lit, pixel(third.rect.x + 9, third.rect.y + 10));
            try std.testing.expectEqual(theme.tile, pixel(fourth.rect.x + 9, fourth.rect.y + 10));
            // A diamond leaves the corners of its rect alone.
            try std.testing.expectEqual(theme.background, pixel(third.rect.x, third.rect.y));
        }
    }
}

test "a skeleton fills a line box where the capitals of text will be" {
    for (bothThemes()) |*theme| {
        var ui = begin(theme);
        const bar = ui.skeleton(10);
        const text = ui.text("notes.txt");
        ui.add(ui.row().alignment(.start).children(.{ bar, text }));
        ui.end();
        try std.testing.expectEqual(10 * fonts.mono.advance, bar.rect.w);
        try std.testing.expectEqual(text.rect.h, bar.rect.h);
        try std.testing.expectEqual(theme.background, pixel(bar.rect.x, bar.rect.y + fonts.line_room - 1));
        try std.testing.expectEqual(theme.tile, pixel(bar.rect.x, bar.rect.y + fonts.line_room));
        try std.testing.expectEqual(theme.tile, pixel(bar.rect.x, bar.rect.y + fonts.line_room + fonts.mono.cap_height - 1));
        try std.testing.expectEqual(theme.background, pixel(bar.rect.x, bar.rect.y + fonts.line_room + fonts.mono.cap_height));
    }
}

test "steps share the width, their marks joined by lines, a failed one in the highlight" {
    for (bothThemes()) |*theme| {
        for ([_]bool{ false, true }) |disabled| {
            var ui = begin(theme);
            const steps = ui.steps(&.{ "Account", "Network", "Done" }, 1, .{ .failed = 1, .disabled = disabled });
            ui.add(steps);
            ui.end();
            try expectRect(steps.rect, 4, 3, 312, 16 + 8 + fonts.mono.lineHeight());
            const first = ui.element(steps.first);
            const second = ui.element(first.next);
            try std.testing.expectEqual(104, first.rect.w);
            try std.testing.expectEqual(4 + 104, second.rect.x);
            // The marks sit in the middle of their shares.
            const mark_y = steps.rect.y + 8;
            const reached = if (disabled) theme.disabled else theme.main;
            try std.testing.expectEqual(reached, pixel(4 + 52, mark_y));
            try std.testing.expectEqual(theme.highlight, pixel(4 + 104 + 52, mark_y));
            try std.testing.expectEqual(theme.tile, pixel(4 + 208 + 52, mark_y));
            // The line from the first step to the second crosses their border, and none goes
            // before the first.
            try std.testing.expectEqual(reached, pixel(4 + 104, mark_y));
            try std.testing.expectEqual(theme.tile, pixel(4 + 208, mark_y));
            try std.testing.expectEqual(theme.background, pixel(5, mark_y));
        }
    }
}
