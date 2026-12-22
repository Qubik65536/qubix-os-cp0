//! Marquee: a line too long for its room, which scrolls to its end and starts over, so that a cut
//! name can still be read whole. It counts the time and says how far the line has moved; the
//! screen draws the line with drawLine and asks for ticks only while something scrolls:
//!
//!     marquee: kit.Marquee = .{},
//!
//!     pub fn tickInterval(self: *const App) ?u32 {
//!         return self.marquee.tickInterval(kit.Marquee.overflow(self.name, room));
//!     }
//!
//! Restart it when another line is selected.

const std = @import("std");
const canvases = @import("canvas.zig");
const fitting = @import("fit.zig");
const mono = @import("font.zig").mono;

const Canvas = canvases.Canvas;
const Color = canvases.Color;

/// How long the line rests at its start and at its end.
const rest_ms = 1000;
/// Slow enough to read, a pixel at a time, as the letters are made of whole pixels.
const pixels_per_second = 30;

/// When the line has moved this many pixels, counted from its start.
fn momentOf(pixels: u32) u32 {
    return rest_ms + (std.math.divCeil(u32, pixels * 1000, pixels_per_second) catch unreachable);
}

pub const Marquee = struct {
    elapsed_ms: u32 = 0,

    /// How many pixels of a line don't fit in its room.
    pub fn overflow(text: []const u8, room: i32) i32 {
        return @max(0, mono.measure(text) - room);
    }

    /// The time since the line last started over.
    fn phase(self: *const Marquee, hidden: u32) u32 {
        return self.elapsed_ms % (momentOf(hidden) + rest_ms);
    }

    /// How far the line has moved to the left, for a line of which this many pixels don't fit.
    pub fn offset(self: *const Marquee, hidden: i32) i32 {
        if (hidden <= 0) return 0;
        const moving = self.phase(@intCast(hidden)) -| rest_ms;
        return @min(hidden, @as(i32, @intCast(@as(u64, moving) * pixels_per_second / 1000)));
    }

    /// The time until the line moves again. Nothing for a line that fits.
    pub fn tickInterval(self: *const Marquee, hidden: i32) ?u32 {
        if (hidden <= 0) return null;
        const now = self.phase(@intCast(hidden));
        const moved: u32 = @intCast(self.offset(hidden));
        const next = if (moved < hidden) momentOf(moved + 1) else momentOf(@intCast(hidden)) + rest_ms;
        return next - now;
    }

    pub fn tick(self: *Marquee, elapsed_ms: u32) void {
        self.elapsed_ms +%= elapsed_ms;
    }

    pub fn restart(self: *Marquee) void {
        self.elapsed_ms = 0;
    }
};

/// A line of the mono font in a room of its own, moved to the left by an offset of a marquee.
/// At rest at its start, a line that doesn't fit ends in ~, as everywhere.
pub fn drawLine(canvas: *Canvas, x: i32, y: i32, room: i32, text: []const u8, moved: i32, color: Color) void {
    if (moved == 0) {
        var buffer: [4 * canvases.width / mono.advance]u8 = undefined;
        return mono.draw(canvas, x, y, fitting.fit(text, @intCast(@max(0, @divTrunc(room, mono.advance))), .{}, &buffer), color);
    }
    const before = canvas.setClip(canvas.clip.intersect(.{ .x = x, .y = 0, .w = room, .h = canvases.height }));
    defer _ = canvas.setClip(before);
    mono.draw(canvas, x - moved, y, text, color);
}

test "a line rests, scrolls to its end, rests and starts over" {
    var marquee: Marquee = .{};
    const hidden = 24;
    try std.testing.expectEqual(0, marquee.offset(hidden));
    marquee.tick(rest_ms);
    try std.testing.expectEqual(0, marquee.offset(hidden));
    marquee.tick(500);
    try std.testing.expectEqual(15, marquee.offset(hidden));
    marquee.tick(300);
    try std.testing.expectEqual(hidden, marquee.offset(hidden));
    marquee.tick(rest_ms - 1);
    try std.testing.expectEqual(hidden, marquee.offset(hidden));
    marquee.tick(1);
    try std.testing.expectEqual(0, marquee.offset(hidden));
}

test "each tick moves the line one pixel, and a line that fits needs none" {
    var marquee: Marquee = .{};
    try std.testing.expectEqual(null, marquee.tickInterval(0));
    try std.testing.expectEqual(0, marquee.offset(0));
    const hidden = 7;
    for (0..2) |_| {
        for (0..hidden + 1) |pixel| {
            try std.testing.expectEqual(@as(i32, @intCast(pixel)), marquee.offset(hidden));
            marquee.tick(marquee.tickInterval(hidden).?);
        }
    }
    try std.testing.expectEqual(0, marquee.offset(hidden));
}

// Too large for the stack.
var canvas_of_test: Canvas = .{};

test "a scrolled line stays in its room and shows its end" {
    const ink: Color = .{ .r = 255, .g = 255, .b = 255 };
    const paper: Color = .{ .r = 0, .g = 0, .b = 0 };
    const text = "christmas-tree";
    const room = 11 * mono.advance;
    const hidden = Marquee.overflow(text, room);
    try std.testing.expectEqual(3 * mono.advance, hidden);
    canvas_of_test.clear(paper);
    drawLine(&canvas_of_test, 40, 20, room, text, hidden, ink);
    // The same pixels as the last letters drawn alone, and none beside the room.
    var alone: Canvas = .{};
    alone.clear(paper);
    mono.draw(&alone, 40, 20, text[3..], ink);
    const row = canvases.width * canvas_of_test.scale;
    for (canvas_of_test.pixels[0 .. row * 40], alone.pixels[0 .. row * 40], 0..) |scrolled, expected, index| {
        const at = index % row / canvas_of_test.scale;
        if (at < 40 or at >= 40 + room) try std.testing.expectEqual(paper, scrolled) else try std.testing.expectEqual(expected, scrolled);
    }
}
