//! The kit: the library that apps for Qubix OS are built with.

const app = @import("app.zig");
const canvas = @import("canvas.zig");
const child = @import("child.zig");
const date = @import("date.zig");
const event = @import("event.zig");
const font = @import("font.zig");
const host = @import("host.zig");
const icon = @import("icon.zig");
const input = @import("input.zig");
const input_method = @import("input_method.zig");
const keyboard = @import("keyboard.zig");
const linux = @import("linux.zig");
const pinyin = @import("pinyin.zig");
const text_field = @import("text_field.zig");
const theme = @import("theme.zig");

pub const settings = @import("settings.zig");
pub const utf8 = @import("utf8.zig");
pub const wallpaper = @import("wallpaper.zig");
pub const widgets = @import("widgets.zig");

pub const Action = app.Action;
pub const BuiltInTheme = theme.BuiltIn;
pub const Canvas = canvas.Canvas;
pub const Color = canvas.Color;
pub const Context = app.Context;
pub const Date = date.Date;
pub const Environment = app.Environment;
pub const Program = app.Program;
pub const Event = event.Event;
pub const Icon = icon.Icon;
pub const IconBitmap = icon.Bitmap;
pub const InputMethod = input_method.InputMethod;
pub const InputLanguage = input_method.Language;
pub const KeyEvent = event.KeyEvent;
pub const Leave = child.Leave;
pub const OpenProgram = child.OpenProgram;
pub const NamedKey = event.NamedKey;
pub const Theme = theme.Theme;
pub const Rect = canvas.Rect;
pub const TextField = text_field.TextField;

/// How long Esc or Tab must be down to count as held.
pub const hold_ms = child.hold_ms;
pub const height = canvas.height;
pub const max_frame_size = canvas.max_frame_size;
pub const max_open = child.max_open;
pub const max_scale = canvas.max_scale;
pub const preview_size = child.preview_size;
pub const width = canvas.width;

/// How many cells text or a code point takes: two for a Chinese character.
pub const cells = font.cells;
pub const cellsOf = font.cellsOf;
pub const clock = font.clock;
pub const mono = font.mono;
pub const run = app.run;
pub const small = font.small;

/// Whether the C header has the line for a value: "pgdn" in Zig is QUBIX_KEY_PGDN = 15 in C.
fn headerLists(header: []const u8, prefix: []const u8, name: []const u8, number: usize) !bool {
    var buffer: [64]u8 = undefined;
    const line = try @import("std").fmt.bufPrint(&buffer, "{s}{s} = {d},", .{ prefix, name, number });
    for (line[prefix.len..][0..name.len]) |*character| character.* = @import("std").ascii.toUpper(character.*);
    return @import("std").mem.indexOf(u8, header, line) != null;
}

test "the C header lists every key and icon with its number" {
    const std = @import("std");
    const header = @embedFile("include/qubix.h");
    for (std.enums.values(NamedKey), 1..) |key, number| try std.testing.expect(try headerLists(header, "QUBIX_KEY_", @tagName(key), number));
    for (std.enums.values(Icon), 0..) |drawing, number| try std.testing.expect(try headerLists(header, "QUBIX_ICON_", @tagName(drawing), number));
}

test {
    @import("std").testing.refAllDecls(@This());
    _ = .{ app, canvas, child, date, event, font, host, icon, input, input_method, keyboard, linux, pinyin, text_field, theme, utf8, wallpaper, widgets };
}
