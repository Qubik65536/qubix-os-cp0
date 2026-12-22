//! Says once what is missing for better Chinese input, over the app that has just switched to it.
//!
//! The Pinyin program needs librime and its data. The package of Qubix OS installs them, but where
//! only the test copy is, they may be missing. Then the small dictionary of the kit goes on.
//! pinyin_client.zig remembers that the user was told.

const std = @import("std");
const canvases = @import("canvas.zig");
const events = @import("event.zig");
const mono = @import("font.zig").mono;
const themes = @import("theme.zig");
const widgets = @import("widgets.zig");

const lines = [_][]const u8{
    "Rime is missing, so Chinese uses a",
    "small dictionary of single words.",
    "Type this for whole sentences:",
};
/// One command, on two lines.
const command = [_][]const u8{
    "sudo apt install librime1t64",
    "  rime-data-luna-pinyin",
};

const line_height = 16;
const padding = 8;

pub const Notice = struct {
    is_open: bool = false,

    /// Takes a key: Enter or Esc closes it, and it has all others, as a dialog does.
    pub fn handleKey(self: *Notice, event: events.KeyEvent) void {
        if (event.phase() == .press and (event.is(.enter) or event.is(.esc))) self.is_open = false;
    }

    pub fn draw(self: *const Notice, canvas: *canvases.Canvas, theme: *const themes.Theme) void {
        if (!self.is_open) return;
        const height = @as(i32, lines.len + command.len) * line_height + 2 * padding;
        const area = widgets.content;
        const rect: canvases.Rect = .{ .x = area.x + 8, .y = area.y + @divTrunc(area.h - height, 2), .w = area.w - 16, .h = height };
        canvas.fill(rect, theme.tile);
        canvas.stroke(rect, 1, theme.main);
        var y = rect.y + padding + 2;
        for (lines) |line| {
            mono.draw(canvas, rect.x + padding, y, line, theme.text);
            y += line_height;
        }
        for (command) |line| {
            mono.draw(canvas, rect.x + padding, y, line, theme.name);
            y += line_height;
        }
        widgets.drawHintBar(canvas, theme, &.{.{ .key = "Ent", .action = "Close" }}, null);
    }
};

test "the notice fits in its box, and only Enter or Esc closes it" {
    for (lines ++ command) |line| try std.testing.expect(mono.measure(line) <= widgets.content.w - 16 - 2 * padding);
    var notice: Notice = .{ .is_open = true };
    notice.handleKey(.{ .key = .{ .character = 'n' }, .down = true });
    notice.handleKey(.{ .key = .{ .named = .enter }, .down = false });
    try std.testing.expect(notice.is_open);
    notice.handleKey(.{ .key = .{ .named = .enter }, .down = true });
    try std.testing.expect(!notice.is_open);
}
