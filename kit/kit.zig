//! The kit: what every app for Qubix OS is built from.

const app = @import("app.zig");
const font = @import("font.zig");
const icon = @import("icon.zig");
const message = @import("message.zig");
const screen = @import("screen.zig");
const theme = @import("theme.zig");

pub const parts = @import("parts.zig");
pub const wallpaper = @import("wallpaper.zig");

pub const BuiltInTheme = theme.BuiltIn;
pub const Color = screen.Color;
pub const Icon = icon.Icon;
pub const KeyPress = message.KeyPress;
pub const Look = app.Look;
pub const Message = message.Message;
pub const Next = app.Next;
pub const Rect = screen.Rect;
pub const Screen = screen.Screen;
pub const Surroundings = app.Surroundings;

pub const height = screen.height;
pub const size_in_bytes = screen.size_in_bytes;
pub const width = screen.width;

pub const run = app.run;
pub const text = font.text;

test {
    @import("std").testing.refAllDecls(@This());
    _ = .{ app, font, icon, message, parts, screen, theme, wallpaper };
}
