//! The ST25R3916 NFC chip of the CC1101 cap. A placeholder, untested: no device or cap has been
//! at hand. It opens the chip's SPI device and checks its identity. Finding tags, the Type 2
//! commands and card emulation are not built, so every other operation reports NotBuilt.
//!
//! To check on the device: the chip answers on /dev/spidev0.2 once the overlay
//! spi0-spidev2-gpio22 is loaded, in SPI mode 1, and its IC identity register reads 0x2X.

const std = @import("std");
const spidev = @import("spidev.zig");

pub const default_path = "/dev/spidev0.2";
const speed_hz = 1_000_000;
/// SPI mode 1: the clock idles low and data is read on the falling edge.
const spi_mode = 1;

/// Register addresses and the first byte of each SPI operation, from the chip's datasheet.
const identity_register = 0x3F;
const read_register = 0x40;
/// ic_type in bits 7 to 3 of the identity register.
const ic_type = 0b00101;

/// The first byte of a register read: the mode bits 01, then the address.
pub fn readCommand(address: u6) u8 {
    return read_register | @as(u8, address);
}

pub fn isSt25r3916(identity: u8) bool {
    return identity >> 3 == ic_type;
}

pub const Device = struct {
    spi: spidev.Device,
    identity: u8,

    pub fn open(path: [*:0]const u8) !Device {
        const spi = try spidev.Device.open(path, spi_mode, speed_hz);
        errdefer spi.close();
        var bytes = [_]u8{ readCommand(identity_register), 0 };
        try spi.transfer(&bytes);
        if (!isSt25r3916(bytes[1])) return error.NotFound;
        return .{ .spi = spi, .identity = bytes[1] };
    }

    pub fn close(self: *Device) void {
        self.spi.close();
    }
};

test "commands and the identity check" {
    try std.testing.expectEqual(0x7F, readCommand(identity_register));
    try std.testing.expect(isSt25r3916(0x2A));
    try std.testing.expect(!isSt25r3916(0x00));
    try std.testing.expect(!isSt25r3916(0xFF));
}
