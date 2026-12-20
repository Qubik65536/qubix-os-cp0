//! HID reports and their descriptors: the bytes that a computer receives from a keyboard, a
//! mouse and media keys. Usage numbers come from the HID Usage Tables of the USB-IF.

const std = @import("std");

/// The modifier byte of a keyboard report. Only the left keys are used: the computer can't tell
/// them apart from the right ones for shortcuts.
pub const Modifiers = packed struct(u8) {
    ctrl: bool = false,
    shift: bool = false,
    alt: bool = false,
    /// Super, Win or Cmd, depending on the computer.
    system: bool = false,
    _: u4 = 0,

    pub fn with(self: Modifiers, other: Modifiers) Modifiers {
        return @bitCast(@as(u8, @bitCast(self)) | @as(u8, @bitCast(other)));
    }

    pub fn isEmpty(self: Modifiers) bool {
        return @as(u8, @bitCast(self)) == 0;
    }
};

/// Usages of the keyboard page (0x07) for keys that have no character.
pub const usage = struct {
    pub const enter = 0x28;
    pub const esc = 0x29;
    pub const backspace = 0x2a;
    pub const tab = 0x2b;
    pub const space = 0x2c;
    pub const f1 = 0x3a;
    pub const insert = 0x49;
    pub const home = 0x4a;
    pub const pgup = 0x4b;
    pub const delete = 0x4c;
    pub const end = 0x4d;
    pub const pgdn = 0x4e;
    pub const right = 0x4f;
    pub const left = 0x50;
    pub const down = 0x51;
    pub const up = 0x52;
    /// The largest usage that the keyboard descriptor declares.
    pub const last = 0x65;
};

/// Usages of the consumer page (0x0C) for the media keys.
pub const Media = enum(u16) {
    play_pause = 0xcd,
    previous = 0xb6,
    next = 0xb5,
    mute = 0xe2,
    quieter = 0xea,
    louder = 0xe9,

    pub fn label(self: Media) []const u8 {
        return switch (self) {
            .play_pause => "Play/pause",
            .previous => "Previous",
            .next => "Next",
            .mute => "Mute",
            .quieter => "Quieter",
            .louder => "Louder",
        };
    }
};

/// The boot keyboard report: modifiers, a reserved byte and up to six keys that are down.
pub const KeyboardReport = struct {
    modifiers: Modifiers = .{},
    keys: [6]u8 = @splat(0),

    pub fn isEmpty(self: KeyboardReport) bool {
        return self.modifiers.isEmpty() and std.mem.allEqual(u8, &self.keys, 0);
    }

    pub fn encode(self: KeyboardReport) [8]u8 {
        return [_]u8{ @bitCast(self.modifiers), 0 } ++ self.keys;
    }
};

pub const Buttons = packed struct(u8) {
    left: bool = false,
    right: bool = false,
    middle: bool = false,
    _: u5 = 0,

    pub fn isEmpty(self: Buttons) bool {
        return @as(u8, @bitCast(self)) == 0;
    }
};

/// Buttons, movement and both wheels. Movement is relative, in counts the computer scales.
pub const MouseReport = struct {
    buttons: Buttons = .{},
    x: i8 = 0,
    y: i8 = 0,
    wheel: i8 = 0,
    /// The horizontal wheel, AC Pan on the consumer page.
    pan: i8 = 0,

    pub fn encode(self: MouseReport) [5]u8 {
        return .{ @bitCast(self.buttons), @bitCast(self.x), @bitCast(self.y), @bitCast(self.wheel), @bitCast(self.pan) };
    }
};

/// One consumer usage that is down, or 0 when none is.
pub const ConsumerReport = struct {
    usage: u16 = 0,

    pub fn encode(self: ConsumerReport) [2]u8 {
        return std.mem.toBytes(std.mem.nativeToLittle(u16, self.usage));
    }
};

pub const Report = union(enum) {
    keyboard: KeyboardReport,
    mouse: MouseReport,
    consumer: ConsumerReport,
};

/// Report IDs. A USB node with one report needs none; Bluetooth LE puts all three in one map.
pub const ReportIds = struct { keyboard: ?u8 = null, mouse: ?u8 = null, consumer: ?u8 = null };

fn idItem(comptime id: ?u8) []const u8 {
    return if (id) |value| &.{ 0x85, value } else &.{};
}

/// The boot keyboard of the HID specification, appendix B, with its five lights.
pub fn keyboardDescriptor(comptime id: ?u8) []const u8 {
    return comptime &[_]u8{
        0x05, 0x01, // usage page: generic desktop
        0x09, 0x06, // usage: keyboard
        0xa1, 0x01, // collection: application
    } ++ idItem(id) ++ [_]u8{
        0x05, 0x07, // usage page: keyboard
        0x19, 0xe0, 0x29, 0xe7, // usages: the eight modifiers
        0x15, 0x00, 0x25, 0x01, // values 0 to 1
        0x75, 0x01, 0x95, 0x08, 0x81, 0x02, // eight bits: input, variable
        0x75, 0x08, 0x95, 0x01, 0x81, 0x01, // one reserved byte: input, constant
        0x05, 0x08, // usage page: lights
        0x19, 0x01, 0x29, 0x05, // usages: Num Lock to Kana
        0x75, 0x01, 0x95, 0x05, 0x91, 0x02, // five bits: output, variable
        0x75, 0x03, 0x95, 0x01, 0x91, 0x01, // three bits to fill the byte: output, constant
        0x05, 0x07, // usage page: keyboard
        0x19, 0x00, 0x29, usage.last, // usages: none to the last key
        0x15, 0x00, 0x25, usage.last, // values 0 to the last key
        0x75, 0x08, 0x95, 0x06, 0x81, 0x00, // six bytes: input, array
        0xc0, // end of collection
    };
}

/// A mouse with three buttons, movement, a wheel and a horizontal wheel.
pub fn mouseDescriptor(comptime id: ?u8) []const u8 {
    return comptime &[_]u8{
        0x05, 0x01, // usage page: generic desktop
        0x09, 0x02, // usage: mouse
        0xa1, 0x01, // collection: application
    } ++ idItem(id) ++ [_]u8{
        0x09, 0x01, // usage: pointer
        0xa1, 0x00, // collection: physical
        0x05, 0x09, // usage page: buttons
        0x19, 0x01, 0x29, 0x03, // buttons 1 to 3
        0x15, 0x00, 0x25, 0x01, // values 0 to 1
        0x75, 0x01, 0x95, 0x03, 0x81, 0x02, // three bits: input, variable
        0x75, 0x05, 0x95, 0x01, 0x81, 0x01, // five bits to fill the byte: input, constant
        0x05, 0x01, // usage page: generic desktop
        0x09, 0x30, 0x09, 0x31, 0x09, 0x38, // usages: x, y, wheel
        0x15, 0x81, 0x25, 0x7f, // values -127 to 127
        0x75, 0x08, 0x95, 0x03, 0x81, 0x06, // three bytes: input, variable, relative
        0x05, 0x0c, // usage page: consumer
        0x0a, 0x38, 0x02, // usage: AC Pan
        0x15, 0x81, 0x25, 0x7f, // values -127 to 127
        0x75, 0x08, 0x95, 0x01, 0x81, 0x06, // one byte: input, variable, relative
        0xc0, // end of collection
        0xc0, // end of collection
    };
}

/// Consumer control: one 16-bit usage, such as play or pause.
pub fn consumerDescriptor(comptime id: ?u8) []const u8 {
    return comptime &[_]u8{
        0x05, 0x0c, // usage page: consumer
        0x09, 0x01, // usage: consumer control
        0xa1, 0x01, // collection: application
    } ++ idItem(id) ++ [_]u8{
        0x19, 0x00, 0x2a, 0xff, 0x03, // usages 0 to 0x3ff
        0x15, 0x00, 0x26, 0xff, 0x03, // values 0 to 0x3ff
        0x75, 0x10, 0x95, 0x01, 0x81, 0x00, // one 16-bit usage: input, array
        0xc0, // end of collection
    };
}

/// The report IDs of the USB pointer node, which carries the mouse and the media keys.
pub const usb_pointer_ids: ReportIds = .{ .mouse = 1, .consumer = 2 };
/// The report IDs of the one Bluetooth LE report map.
pub const bluetooth_ids: ReportIds = .{ .keyboard = 1, .mouse = 2, .consumer = 3 };

/// USB node 0: the boot keyboard, without a report ID, so that a computer's firmware can use it.
pub const usb_keyboard_descriptor = keyboardDescriptor(null);
/// USB node 1: the mouse and the media keys.
pub const usb_pointer_descriptor = mouseDescriptor(usb_pointer_ids.mouse) ++ consumerDescriptor(usb_pointer_ids.consumer);
/// The report map of the Bluetooth LE HID service.
pub const bluetooth_report_map = keyboardDescriptor(bluetooth_ids.keyboard) ++
    mouseDescriptor(bluetooth_ids.mouse) ++ consumerDescriptor(bluetooth_ids.consumer);

/// Writes a report as bytes, after its ID when it has one. Returns the bytes written.
pub fn encode(report: Report, ids: ReportIds, buffer: *[9]u8) []const u8 {
    const id: ?u8 = switch (report) {
        .keyboard => ids.keyboard,
        .mouse => ids.mouse,
        .consumer => ids.consumer,
    };
    var length: usize = 0;
    if (id) |value| {
        buffer[0] = value;
        length = 1;
    }
    switch (report) {
        inline else => |body| {
            const bytes = body.encode();
            @memcpy(buffer[length..][0..bytes.len], &bytes);
            length += bytes.len;
        },
    }
    return buffer[0..length];
}

/// The input report sizes in bits that a descriptor declares, by report ID (0 without one), and
/// whether its collections close. Only the items these descriptors use are understood.
const Layout = struct {
    input_bits: [4]u32 = @splat(0),
    output_bits: [4]u32 = @splat(0),
    balanced: bool = true,
};

fn readLayout(descriptor: []const u8) !Layout {
    var layout: Layout = .{};
    var depth: i32 = 0;
    var id: usize = 0;
    var size: u32 = 0;
    var count: u32 = 0;
    var at: usize = 0;
    while (at < descriptor.len) {
        const prefix = descriptor[at];
        const data_size: usize = switch (prefix & 3) {
            0 => 0,
            1 => 1,
            2 => 2,
            else => 4,
        };
        if (at + 1 + data_size > descriptor.len) return error.Truncated;
        var value: u32 = 0;
        for (descriptor[at + 1 ..][0..data_size], 0..) |byte, shift| value |= @as(u32, byte) << @intCast(shift * 8);
        switch (prefix & 0xfc) {
            0xa0 => depth += 1,
            0xc0 => depth -= 1,
            0x84 => id = value,
            0x74 => size = value,
            0x94 => count = value,
            0x80 => layout.input_bits[id] += size * count,
            0x90 => layout.output_bits[id] += size * count,
            else => {},
        }
        if (depth < 0) layout.balanced = false;
        at += 1 + data_size;
    }
    if (depth != 0) layout.balanced = false;
    return layout;
}

test "a keyboard report has the modifiers, a reserved byte and six keys" {
    const report: KeyboardReport = .{ .modifiers = .{ .ctrl = true, .shift = true }, .keys = .{ 0x0e, 0, 0, 0, 0, 0 } };
    try std.testing.expectEqualSlices(u8, &.{ 0x03, 0, 0x0e, 0, 0, 0, 0, 0 }, &report.encode());
    try std.testing.expect(!report.isEmpty());
    try std.testing.expect((KeyboardReport{}).isEmpty());
    const system: Modifiers = .{ .system = true };
    try std.testing.expectEqual(0x08, @as(u8, @bitCast(system)));
    try std.testing.expectEqual(0x05, @as(u8, @bitCast((Modifiers{ .ctrl = true }).with(.{ .alt = true }))));
}

test "a mouse report has buttons, movement and both wheels" {
    const report: MouseReport = .{ .buttons = .{ .left = true, .middle = true }, .x = -3, .y = 127, .wheel = -1, .pan = 1 };
    try std.testing.expectEqualSlices(u8, &.{ 0x05, 0xfd, 0x7f, 0xff, 0x01 }, &report.encode());
    try std.testing.expect((Buttons{}).isEmpty());
}

test "a consumer report is one usage, low byte first" {
    try std.testing.expectEqualSlices(u8, &.{ 0xcd, 0x00 }, &(ConsumerReport{ .usage = @backingInt(Media.play_pause) }).encode());
    try std.testing.expectEqualSlices(u8, &.{ 0xe9, 0x00 }, &(ConsumerReport{ .usage = @backingInt(Media.louder) }).encode());
    try std.testing.expectEqualSlices(u8, &.{ 0, 0 }, &(ConsumerReport{}).encode());
}

test "reports get their ID where the node needs one" {
    var buffer: [9]u8 = undefined;
    try std.testing.expectEqual(8, encode(.{ .keyboard = .{} }, .{}, &buffer).len);
    const pointer = encode(.{ .mouse = .{ .x = 1 } }, usb_pointer_ids, &buffer);
    try std.testing.expectEqualSlices(u8, &.{ 1, 0, 1, 0, 0, 0 }, pointer);
    const media = encode(.{ .consumer = .{ .usage = 0xe2 } }, usb_pointer_ids, &buffer);
    try std.testing.expectEqualSlices(u8, &.{ 2, 0xe2, 0 }, media);
    try std.testing.expectEqual(1, encode(.{ .keyboard = .{} }, bluetooth_ids, &buffer)[0]);
}

test "each descriptor declares exactly the bytes its report has" {
    const keyboard = try readLayout(usb_keyboard_descriptor);
    try std.testing.expect(keyboard.balanced);
    try std.testing.expectEqual(8 * 8, keyboard.input_bits[0]);
    try std.testing.expectEqual(8, keyboard.output_bits[0]);

    const pointer = try readLayout(usb_pointer_descriptor);
    try std.testing.expect(pointer.balanced);
    try std.testing.expectEqual(5 * 8, pointer.input_bits[usb_pointer_ids.mouse.?]);
    try std.testing.expectEqual(2 * 8, pointer.input_bits[usb_pointer_ids.consumer.?]);

    const map = try readLayout(bluetooth_report_map);
    try std.testing.expect(map.balanced);
    try std.testing.expectEqual(8 * 8, map.input_bits[bluetooth_ids.keyboard.?]);
    try std.testing.expectEqual(5 * 8, map.input_bits[bluetooth_ids.mouse.?]);
    try std.testing.expectEqual(2 * 8, map.input_bits[bluetooth_ids.consumer.?]);
    try std.testing.expectEqual(0, map.input_bits[0]);
}
