//! Icons: 24 by 24 logical pixels, kept as text files in assets/icons, where # is a pixel.
//! An app has its own in icon.txt, in the same format.

const std = @import("std");
const canvases = @import("canvas.zig");

pub const size = 24;

/// An icon read at run time, such as the icon.txt of an installed app. Bit 0 of a row is its
/// left pixel.
pub const Bitmap = struct {
    rows: [size]u32 = @splat(0),

    /// Reads 24 lines of 24 characters, where # is a pixel and anything else is empty.
    pub fn parse(text: []const u8) !Bitmap {
        var bitmap: Bitmap = .{};
        var lines = std.mem.tokenizeAny(u8, text, "\r\n");
        var row: usize = 0;
        while (lines.next()) |line| : (row += 1) {
            if (row == size or line.len != size) return error.InvalidIcon;
            for (line, 0..) |mark, column| {
                if (mark == '#') bitmap.rows[row] |= @as(u32, 1) << @intCast(column);
            }
        }
        if (row != size) return error.InvalidIcon;
        return bitmap;
    }

    pub fn draw(self: *const Bitmap, canvas: *canvases.Canvas, x: i32, y: i32, color: canvases.Color) void {
        for (self.rows, 0..) |bits, row| {
            for (0..size) |column| {
                if (bits & (@as(u32, 1) << @intCast(column)) == 0) continue;
                canvas.fill(.{ .x = x + @as(i32, @intCast(column)), .y = y + @as(i32, @intCast(row)), .w = 1, .h = 1 }, color);
            }
        }
    }
};

pub const Icon = enum {
    settings,
    files,
    terminal,
    network,
    ssh,
    keyboard,
    gps,
    messages,
    listener,
    nfc,
    // Catalogue categories.
    widgets,
    drawing,
    style,
    runtime,
    recipes,
    actions,
    fields,
    navigation,
    feedback,
    views,
    data,
    // Tour topics.
    home,
    apps,
    share,
    sensors,
    tools,
    // Apps added later.
    calculator,
    editor,
    tailscale,
    python,
    ocaml,
    rust,
    trace,
    bank_shot,
    key_lab,
    infrared,
    store,
    recorder,
    scope,
    tracker,
    camera,
    go,
    music,
    satellites,
    aircraft,
    radio,

    fn rows(self: Icon) []const u8 {
        return switch (self) {
            inline else => |icon| @embedFile("assets/icons/" ++ @tagName(icon) ++ ".txt"),
        };
    }

    pub fn bitmap(self: Icon) Bitmap {
        // The test below reads every icon, so a broken file can't get this far.
        return Bitmap.parse(self.rows()) catch unreachable;
    }

    pub fn draw(self: Icon, canvas: *canvases.Canvas, x: i32, y: i32, color: canvases.Color) void {
        var lines = std.mem.tokenizeAny(u8, self.rows(), "\r\n");
        var row: i32 = 0;
        while (lines.next()) |line| : (row += 1) {
            for (line, 0..) |mark, column| {
                if (mark != '#') continue;
                canvas.fill(.{ .x = x + @as(i32, @intCast(column)), .y = y + row, .w = 1, .h = 1 }, color);
            }
        }
    }
};

// Too large for the stack.
var bitmap_canvas: canvases.Canvas = .{};
var icon_canvas: canvases.Canvas = .{};

test "a bitmap draws like the icon it was read from" {
    const white: canvases.Color = .{ .r = 255, .g = 255, .b = 255 };
    bitmap_canvas.clear(.{ .r = 0, .g = 0, .b = 0 });
    icon_canvas.clear(.{ .r = 0, .g = 0, .b = 0 });
    const bitmap = Icon.terminal.bitmap();
    bitmap.draw(&bitmap_canvas, 3, 5, white);
    Icon.terminal.draw(&icon_canvas, 3, 5, white);
    try std.testing.expectEqualSlices(canvases.Color, &icon_canvas.pixels, &bitmap_canvas.pixels);
    try std.testing.expectError(error.InvalidIcon, Bitmap.parse("#"));
}

test "every icon is 24 by 24" {
    for (std.enums.values(Icon)) |icon| {
        _ = try Bitmap.parse(icon.rows());
        var lines = std.mem.tokenizeAny(u8, icon.rows(), "\r\n");
        var count: usize = 0;
        while (lines.next()) |line| : (count += 1) try std.testing.expectEqual(size, line.len);
        try std.testing.expectEqual(size, count);
    }
}
