//! Keyboard and mouse: the CardputerZero as a USB or Bluetooth LE keyboard and mouse for
//! another computer. In the emulator the computer is simulated and records what it gets.
//!
//! Macros are kept in keyboard-macros.txt and the computers' systems in keyboard.conf, in the
//! configuration folder of the kit: ~/.config/qubix, or the one in QUBIX_HOME.
//!
//! `qubix-keyboard --check` says line by line what it finds of the USB port, and whether sudo
//! gives root. It changes nothing.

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

fn check(io: std.Io) void {
    const out: kit.caps.Check = .init(io);
    var files: gadget.KernelFiles = .{ .io = io };
    gadget.check(gadget.KernelFiles, &files, out);
    // A step that doesn't exist: the helper starts as root, says so and ends.
    var helper: kit.helper.Helper = .{};
    helper.start(io, "none", .{ .root = true });
    for (0..500) |_| {
        _ = helper.poll();
        if (!helper.isRunning()) break;
        io.sleep(.fromMilliseconds(10), .awake) catch return;
    }
    const has_root = std.mem.eql(u8, helper.text(), kit.helper.no_such_step);
    out.line("root", "{s}", .{if (has_root) "sudo gives it without a question" else if (helper.state == .refused) "sudo asks for a password, and so will the app" else helper.text()});
}

pub fn main(init: std.process.Init) !void {
    if (try kit.caps.Check.isAsked(init)) return check(init.io);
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
