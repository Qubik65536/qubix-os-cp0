//! The kit: the library that apps for Qubix OS are built with.

const app = @import("app.zig");
const canvas = @import("canvas.zig");
const date = @import("date.zig");
const event = @import("event.zig");
const font = @import("font.zig");
const host = @import("host.zig");
const icon = @import("icon.zig");
const input = @import("input.zig");
const keyboard = @import("keyboard.zig");
const linux = @import("linux.zig");
const theme = @import("theme.zig");

pub const wallpaper = @import("wallpaper.zig");
pub const widgets = @import("widgets.zig");

pub const Action = app.Action;
pub const BuiltInTheme = theme.BuiltIn;
pub const Canvas = canvas.Canvas;
pub const Color = canvas.Color;
pub const Context = app.Context;
pub const Date = date.Date;
pub const Environment = app.Environment;
pub const Event = event.Event;
pub const Icon = icon.Icon;
pub const KeyEvent = event.KeyEvent;
pub const NamedKey = event.NamedKey;
pub const Theme = theme.Theme;
pub const Rect = canvas.Rect;

pub const height = canvas.height;
pub const max_frame_size = canvas.max_frame_size;
pub const max_scale = canvas.max_scale;
pub const width = canvas.width;

pub const clock = font.clock;
pub const mono = font.mono;
pub const run = app.run;
pub const small = font.small;

test {
    @import("std").testing.refAllDecls(@This());
    _ = .{ app, canvas, date, event, font, host, icon, input, keyboard, linux, theme, wallpaper, widgets };
}
