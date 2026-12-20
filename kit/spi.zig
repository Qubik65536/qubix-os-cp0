//! SPI through Linux's spidev: transfers from user space, straight through system calls,
//! without libc. The caps' radios and readers hang on SPI, such as /dev/spidev0.1. Only Linux
//! has it; elsewhere opening fails with error.Unsupported, so an app still builds everywhere.

const std = @import("std");
const builtin = @import("builtin");

pub const supported = builtin.os.tag == .linux;
const linux = if (supported) std.os.linux else struct {};

/// `struct spi_ioc_transfer` of linux/spi/spidev.h.
pub const Transfer = extern struct {
    tx_buf: u64,
    rx_buf: u64,
    len: u32,
    speed_hz: u32,
    delay_usecs: u16 = 0,
    bits_per_word: u8 = 8,
    cs_change: u8 = 0,
    tx_nbits: u8 = 0,
    rx_nbits: u8 = 0,
    word_delay_usecs: u8 = 0,
    pad: u8 = 0,
};

comptime {
    std.debug.assert(@sizeOf(Transfer) == 32);
}

/// The ioctl numbers of spidev.h: type 'k', with the size of the argument.
fn request(number: u8, size: u14) u32 {
    // _IOW: write direction (1) in bits 30 and 31, the size in bits 16 to 29.
    return (1 << 30) | (@as(u32, size) << 16) | (@as(u32, 'k') << 8) | number;
}

const write_mode = request(1, 1);
const write_bits_per_word = request(3, 1);
const write_max_speed = request(4, 4);
const message_one = request(0, @sizeOf(Transfer));

pub const Device = struct {
    fd: i32,
    speed_hz: u32,

    /// Opens a device such as /dev/spidev0.1 in an SPI mode from 0 to 3.
    pub fn open(path: [*:0]const u8, mode: u8, speed_hz: u32) !Device {
        if (!supported) return error.Unsupported;
        if (mode > 3) return error.BadMode;
        const opened = linux.open(path, .{ .ACCMODE = .RDWR, .CLOEXEC = true }, 0);
        if (linux.errno(opened) != .SUCCESS) return error.CantOpen;
        const fd: i32 = @intCast(opened);
        errdefer _ = linux.close(fd);
        var mode_byte = mode;
        var bits: u8 = 8;
        var speed = speed_hz;
        if (linux.errno(linux.ioctl(fd, write_mode, @intFromPtr(&mode_byte))) != .SUCCESS) return error.CantConfigure;
        if (linux.errno(linux.ioctl(fd, write_bits_per_word, @intFromPtr(&bits))) != .SUCCESS) return error.CantConfigure;
        if (linux.errno(linux.ioctl(fd, write_max_speed, @intFromPtr(&speed))) != .SUCCESS) return error.CantConfigure;
        return .{ .fd = fd, .speed_hz = speed_hz };
    }

    /// Sends `out` and receives as many bytes into `in`, with chip select held throughout.
    /// The two may be the same bytes.
    pub fn transfer(self: Device, out: []const u8, in: []u8) !void {
        if (!supported) return error.Unsupported;
        if (out.len != in.len or out.len > std.math.maxInt(u32)) return error.BadLength;
        var message: Transfer = .{
            .tx_buf = @intFromPtr(out.ptr),
            .rx_buf = @intFromPtr(in.ptr),
            .len = @intCast(out.len),
            .speed_hz = self.speed_hz,
        };
        if (linux.errno(linux.ioctl(self.fd, message_one, @intFromPtr(&message))) != .SUCCESS) return error.TransferFailed;
    }

    /// Sends `bytes` and puts what came back in their place.
    pub fn exchange(self: Device, bytes: []u8) !void {
        return self.transfer(bytes, bytes);
    }

    pub fn close(self: Device) void {
        if (supported) _ = linux.close(self.fd);
    }
};

test "a device that isn't there can't be opened, and lengths must match" {
    try std.testing.expectError(if (supported) error.CantOpen else error.Unsupported, Device.open("/dev/qubix-no-such-spi", 0, 1_000_000));
    if (!supported) return;
    try std.testing.expectError(error.BadMode, Device.open("/dev/null", 4, 1_000_000));
    // A file that is no SPI device refuses its settings.
    try std.testing.expectError(error.CantConfigure, Device.open("/dev/null", 0, 1_000_000));
    const device: Device = .{ .fd = -1, .speed_hz = 1_000_000 };
    var in: [2]u8 = undefined;
    try std.testing.expectError(error.BadLength, device.transfer("abc", &in));
    try std.testing.expectError(error.TransferFailed, device.transfer("ab", &in));
}

test "the ioctl numbers are those of spidev.h" {
    // SPI_IOC_WR_MODE, SPI_IOC_WR_MAX_SPEED_HZ and SPI_IOC_MESSAGE(1), as Linux defines them.
    try std.testing.expectEqual(0x40016B01, write_mode);
    try std.testing.expectEqual(0x40046B04, write_max_speed);
    try std.testing.expectEqual(0x40206B00, message_one);
}
