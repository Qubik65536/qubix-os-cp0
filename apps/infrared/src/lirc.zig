//! The infrared receiver and transmitter of Linux, through LIRC device files such as
//! /dev/lirc0, straight through system calls, without libc.
//!
//! UNTESTED: no CardputerZero has run this yet. It follows linux/lirc.h and the kernel's
//! LIRC documentation. The receiver gives mode2 samples; the transmitter takes pulses and
//! spaces (LIRC_MODE_PULSE): an odd number of 32-bit microsecond values, starting and ending
//! with a pulse. Only Linux has these files; elsewhere opening fails, so the app still builds
//! for every system.

const std = @import("std");
const builtin = @import("builtin");
const timings = @import("timings.zig");

pub const supported = builtin.os.tag == .linux;
const linux = if (supported) std.os.linux else struct {};

// Modes and features, from linux/lirc.h.
pub const mode_pulse: u32 = 0x02;
pub const mode_mode2: u32 = 0x04;
pub const mode_scancode: u32 = 0x08;
pub const can_send_pulse: u32 = 0x0000_0002;
pub const can_set_send_carrier: u32 = 0x0000_0100;
pub const can_rec_mode2: u32 = 0x0004_0000;

/// What a receiver gives in LIRC_MODE_SCANCODE, when the kernel decodes by itself: struct
/// lirc_scancode. Qubix reads mode2 instead, so that it can keep the timings of any protocol.
pub const Scancode = extern struct {
    timestamp: u64,
    flags: u16,
    rc_proto: u16,
    keycode: u32,
    scancode: u64,
};

comptime {
    std.debug.assert(@sizeOf(Scancode) == 24);
}

/// The ioctl numbers of lirc.h: type 'i', each with a 32-bit argument.
fn request(direction: u2, number: u8) u32 {
    // _IOR is direction 2, _IOW direction 1, in bits 30 and 31; the size in bits 16 to 29.
    return @as(u32, direction) << 30 | @as(u32, @sizeOf(u32)) << 16 | @as(u32, 'i') << 8 | number;
}

const get_features = request(2, 0x00);
const set_send_mode = request(1, 0x11);
const set_rec_mode = request(1, 0x12);
const set_send_carrier = request(1, 0x13);

/// The receiver and transmitter are two devices; which number each gets depends on the order
/// in which their drivers start, so each is known by its features.
const paths = [_][:0]const u8{ "/dev/lirc0", "/dev/lirc1", "/dev/lirc2", "/dev/lirc3" };
/// What loads the kernel's drivers of the two, until the next restart. The device's config.txt
/// has both overlays.
pub const receiver_missing = "sudo dtoverlay gpio-ir gpio_pin=13";
pub const transmitter_missing = "sudo dtoverlay gpio-ir-tx gpio_pin=12";
const no_permission = "No Permission for ";
/// A frame still open after this much silence is ended, in case no timeout sample comes.
const quiet_ms = 200;

pub const Device = struct {
    receiver: ?i32 = null,
    transmitter: ?i32 = null,
    transmitter_features: u32 = 0,
    /// Each device file that is there, for `--check`: its features, or null when it doesn't open.
    found: [paths.len]?Found = @splat(null),
    /// Samples read but not yet used.
    pending: [64]u32 = undefined,
    pending_at: usize = 0,
    pending_len: usize = 0,
    silent_ms: u32 = 0,

    const Found = struct { features: ?u32 = null, is_denied: bool = false };

    fn control(fd: i32, number: u32, value: *u32) bool {
        return linux.errno(linux.ioctl(fd, number, @intFromPtr(value))) == .SUCCESS;
    }

    /// Opens the receiver and the transmitter it finds. Either may be missing.
    pub fn open() !Device {
        if (!supported) return error.Unsupported;
        var device: Device = .{};
        for (paths, &device.found) |path, *found| {
            const opened = linux.open(path, .{ .ACCMODE = .RDWR, .NONBLOCK = true, .CLOEXEC = true }, 0);
            switch (linux.errno(opened)) {
                .SUCCESS => found.* = .{},
                .NOENT => continue,
                else => |err| {
                    found.* = .{ .is_denied = err == .ACCES or err == .PERM };
                    continue;
                },
            }
            const fd: i32 = @intCast(opened);
            var features: u32 = 0;
            var mode: u32 = undefined;
            var kept = false;
            if (control(fd, get_features, &features)) {
                found.*.?.features = features;
                if (device.receiver == null and features & can_rec_mode2 != 0) {
                    mode = mode_mode2;
                    if (control(fd, set_rec_mode, &mode)) {
                        device.receiver = fd;
                        kept = true;
                    }
                }
                if (device.transmitter == null and features & can_send_pulse != 0) {
                    mode = mode_pulse;
                    if (control(fd, set_send_mode, &mode)) {
                        device.transmitter = fd;
                        device.transmitter_features = features;
                        kept = true;
                    }
                }
            }
            if (!kept) _ = linux.close(fd);
        }
        return device;
    }

    /// Why there is no receiver, or no transmitter, and what to do. Short enough for a line.
    pub fn problem(self: *const Device, missing: []const u8) []const u8 {
        // One that can't be opened may be the one that is missing.
        inline for (paths, 0..) |path, index| {
            if (self.found[index]) |found| if (found.is_denied) return no_permission ++ path;
        }
        return missing;
    }

    pub fn close(self: *Device) void {
        if (!supported) return;
        if (self.receiver) |fd| _ = linux.close(fd);
        if (self.transmitter) |fd| if (fd != self.receiver) {
            _ = linux.close(fd);
        };
        self.* = .{};
    }

    /// Sends one frame. The kernel returns once it has gone out.
    pub fn send(self: *Device, frame: []const u32, carrier_hz: u32) !void {
        if (!supported) return error.Unsupported;
        const fd = self.transmitter orelse return error.NoTransmitter;
        if (frame.len % 2 == 0 or timings.duration(frame) > timings.max_frame_us) return error.InvalidFrame;
        if (self.transmitter_features & can_set_send_carrier != 0) {
            var carrier = carrier_hz;
            if (!control(fd, set_send_carrier, &carrier)) return error.CarrierRefused;
        }
        const bytes = std.mem.sliceAsBytes(frame);
        const written = linux.write(fd, bytes.ptr, bytes.len);
        if (linux.errno(written) != .SUCCESS or written != bytes.len) return error.SendFailed;
    }

    /// Forgets what arrived before learning starts.
    pub fn listen(self: *Device, assembler: *timings.Assembler) void {
        assembler.reset();
        self.pending_len = 0;
        self.silent_ms = 0;
        if (!supported) return;
        const fd = self.receiver orelse return;
        var scratch: [64]u32 = undefined;
        for (0..64) |_| {
            const got = linux.read(fd, @ptrCast(&scratch), @sizeOf(@TypeOf(scratch)));
            if (linux.errno(got) != .SUCCESS or got == 0) break;
        }
    }

    /// Reads what has arrived. Returns true when it completes a frame.
    pub fn poll(self: *Device, elapsed_ms: u32, assembler: *timings.Assembler) bool {
        if (!supported) return false;
        const fd = self.receiver orelse return false;
        while (true) {
            while (self.pending_at < self.pending_len) {
                const value = self.pending[self.pending_at];
                self.pending_at += 1;
                if (assembler.feed(value)) return true;
            }
            const got = linux.read(fd, @ptrCast(&self.pending), @sizeOf(@TypeOf(self.pending)));
            if (linux.errno(got) != .SUCCESS or got < @sizeOf(u32)) break;
            self.pending_at = 0;
            self.pending_len = got / @sizeOf(u32);
            self.silent_ms = 0;
        }
        self.silent_ms +|= elapsed_ms;
        return self.silent_ms >= quiet_ms and assembler.busy() and assembler.flush();
    }
};

test "the structures and ioctl numbers are those of lirc.h" {
    try std.testing.expectEqual(24, @sizeOf(Scancode));
    try std.testing.expectEqual(4, @sizeOf(u32)); // one mode2 sample or pulse value
    // LIRC_GET_FEATURES, LIRC_SET_SEND_MODE, LIRC_SET_REC_MODE, LIRC_SET_SEND_CARRIER.
    try std.testing.expectEqual(0x80046900, get_features);
    try std.testing.expectEqual(0x40046911, set_send_mode);
    try std.testing.expectEqual(0x40046912, set_rec_mode);
    try std.testing.expectEqual(0x40046913, set_send_carrier);
}

test "without LIRC nothing opens" {
    if (supported) return error.SkipZigTest;
    try std.testing.expectError(error.Unsupported, Device.open());
}
