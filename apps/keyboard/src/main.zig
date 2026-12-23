//! Keyboard and mouse: the CardputerZero as a USB or Bluetooth LE keyboard and mouse for
//! another computer. In the emulator the computer is simulated and records what it gets.
//!
//! Macros are kept in keyboard-macros.txt and the computers' systems in keyboard.conf, in the
//! configuration folder of the kit: ~/.config/qubix, or the one in QUBIX_HOME.
//!
//! `qubix-keyboard --check` says line by line what it finds of the USB port and of Bluetooth, and
//! whether sudo gives root. It changes nothing.

const std = @import("std");
const kit = @import("kit");
const BluetoothLe = @import("bluetooth.zig").BluetoothLe;
const computers = @import("computers.zig");
const gadget = @import("gadget.zig");
const macros = @import("macros.zig");
const storage = @import("storage.zig");
const Keyboard = @import("keyboard.zig").Keyboard;

// Too large for the stack: the simulated computer keeps thousands of reports.
var keyboard: Keyboard = undefined;
var macros_path: [1024]u8 = undefined;
var computers_path: [1024]u8 = undefined;
var state_path: [1024]u8 = undefined;
var file_buffer: [macros.max_file_size]u8 = undefined;

fn check(init: std.process.Init) void {
    const io = init.io;
    const out: kit.caps.Check = .init(io);
    // It asks for root to see whether it can have it.
    if (!kit.hardware.mayUse(init.environ_map)) return out.line("hardware", "it isn't used here", .{});
    var bluetooth: BluetoothLe = .{ .io = io, .environment = init.environ_map };
    bluetooth.look();
    for (0..500) |_| {
        bluetooth.work(10);
        if (!bluetooth.isBusy()) break;
        io.sleep(.fromMilliseconds(10), .awake) catch return;
    }
    bluetooth.finish();
    if (bluetooth.problem.len > 0) out.line("bluetooth", "{s}", .{bluetooth.problem}) else out.line("bluetooth", "ready, and others see the name {s}", .{bluetooth.name.get()});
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
    if (try kit.caps.Check.isAsked(init)) return check(init);
    if (try kit.helper.serve(init, &.{.{ .name = gadget.step_name, .root = true, .run = gadget.keep, .recover = gadget.recover }})) return;
    const io = init.io;
    // Without leave to use the USB port and the radio, a simulated computer answers.
    const simulated = !kit.hardware.mayUse(init.environ_map);
    keyboard = .{ .out = .{ .transport = if (simulated)
        .{ .simulated = .{ .asks = true } }
    else
        .{ .device = .{
            .usb = .{ .io = io },
            .bluetooth = .{ .io = io, .environment = init.environ_map, .state_path = kit.paths.state(init.environ_map, "keyboard/bluetooth", &state_path) },
        } } } };
    if (kit.paths.config(init.environ_map, macros.file_name, &macros_path)) |path| {
        keyboard.macros_file = .{ .io = io, .path = path };
        if (storage.load(io, path, &file_buffer)) |text| keyboard.library = .parse(text);
    }
    if (kit.paths.config(init.environ_map, "keyboard.conf", &computers_path)) |path| {
        keyboard.computers_file = .{ .io = io, .path = path };
        if (storage.load(io, path, file_buffer[0..computers.max_file_size])) |text| keyboard.computers = .parse(text);
    }
    keyboard.out.transport.recover();
    defer keyboard.close();
    try kit.run(init, &keyboard);
}

test {
    _ = @import("gadget.zig");
    _ = @import("hid.zig");
    _ = @import("profile.zig");
    _ = @import("keys.zig");
    _ = @import("bluetooth.zig");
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
