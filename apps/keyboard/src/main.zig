//! Keyboard and mouse: the CardputerZero as a USB or Bluetooth LE keyboard and mouse for
//! another computer. In the emulator the computer is simulated and records what it gets.
//!
//! Macros are kept in keyboard-macros.txt and the computers' systems in keyboard.conf, in the
//! configuration folder of the kit: ~/.config/qubix, or the one in QUBIX_HOME.

const std = @import("std");
const kit = @import("kit");
const computers = @import("computers.zig");
const gadget = @import("gadget.zig");
const macros = @import("macros.zig");
const storage = @import("storage.zig");
const Keyboard = @import("keyboard.zig").Keyboard;

// Too large for the stack: the simulated computer keeps thousands of reports.
var keyboard: Keyboard = undefined;
var macros_path: [1024]u8 = undefined;
var computers_path: [1024]u8 = undefined;
var file_buffer: [macros.max_file_size]u8 = undefined;

pub fn main(init: std.process.Init) !void {
    if (try kit.helper.serve(init, &.{.{ .name = gadget.step_name, .root = true, .run = gadget.keep, .recover = gadget.recover }})) return;
    const io = init.io;
    // In the emulator there is no USB port or radio of the device: a simulated computer answers.
    const simulated = init.environ_map.get("QUBIX_FRAMEBUFFER") != null;
    keyboard = .{ .out = .{ .transport = if (simulated)
        .{ .simulated = .{} }
    else
        .{ .device = .{ .usb = .{ .io = io } } } } };
    if (kit.paths.config(init.environ_map, macros.file_name, &macros_path)) |path| {
        keyboard.macros_file = .{ .io = io, .path = path };
        if (storage.load(io, path, &file_buffer)) |text| keyboard.library = .parse(text);
    }
    if (kit.paths.config(init.environ_map, "keyboard.conf", &computers_path)) |path| {
        keyboard.computers_file = .{ .io = io, .path = path };
        if (storage.load(io, path, file_buffer[0..computers.max_file_size])) |text| keyboard.computers = .parse(text);
    }
    defer keyboard.close();
    try kit.run(init, &keyboard);
}

test {
    _ = @import("gadget.zig");
    _ = @import("hid.zig");
    _ = @import("profile.zig");
    _ = @import("keys.zig");
    _ = @import("transport.zig");
    _ = @import("storage.zig");
    _ = @import("computers.zig");
    _ = @import("macros.zig");
    _ = @import("output.zig");
    _ = @import("mouse.zig");
    _ = @import("slides.zig");
    _ = @import("session.zig");
    _ = @import("editor.zig");
    _ = @import("keyboard.zig");
    _ = @import("draw.zig");
}
