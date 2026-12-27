//! The CC1101 radio of the CC1101 cap, as a receiver only: it tunes to a channel and reads the
//! received signal strength (RSSI). Untested with a cap: the tests stand in for the chip.
//! Reading the demodulated pulses from its GDO0 pin isn't built.
//!
//! The radio is on SPI0 with chip select 1, in mode 0. The cap also has two switches that lead
//! the antenna through the filter of a band. Without them hardly anything arrives. The first,
//! RF_SW0, is pin 12 of the header, GPIO14. The second, RF_SW1, is the chip's own pin GDO2:
//!
//!     band       RF_SW0  RF_SW1
//!     315 MHz    low     high
//!     433 MHz    high    low
//!     868, 915   high    high
//!
//! The listener never transmits. The strobe that would, STX, is not in Strobe, and nothing
//! writes the power table.

const std = @import("std");
const kit = @import("kit");

pub const default_path = "/dev/spidev0.1";
/// What the cap needs while the listener runs: pin 1 of the header, POWER_EN, turns on the
/// 3.3 V of its chips, and RF_SW0 is high for the 433 MHz band of every channel here. GPIO14 is
/// also the serial port's TXD, which gets its pin back at the end.
pub const need: []const kit.caps.Item = &.{
    .header_pins,
    .{ .pin = .{ .number = "26", .state = "op dh" } },
    .{ .pin = .{ .number = "14", .state = "op dh" } },
    .power,
};
const speed_hz = 4_000_000;
/// What the version register of a CC1101 says. Its datasheet has the first one and says that it can change, and drivers know the
/// second one too.
const versions = [_]u8{ 0x14, 0x04 };
/// The same for a message, such as "0x14 or 0x04".
pub const known_versions = blk: {
    var words: []const u8 = "";
    for (versions, 0..) |known, index| words = words ++ (if (index == 0) "" else " or ") ++ std.fmt.comptimePrint("0x{X:0>2}", .{known});
    break :blk words;
};
const crystal_hz = 26_000_000;
/// The RSSI offset at 433 MHz from the datasheet's table. It changes with the data rate.
const rssi_offset = 74;
/// Time to calibrate, enter receive mode and let the RSSI settle. Measured on other software
/// for this cap; sooner it reads the same level on every channel.
const settle_us = 3500;

const linux = if (kit.spi.supported) std.os.linux else struct {};

/// Command strobes, from the datasheet's table of them. Only those a receiver needs.
pub const Strobe = enum(u8) {
    reset = 0x30,
    calibrate = 0x33,
    receive = 0x34,
    idle = 0x36,
    power_down = 0x39,
    flush_receive = 0x3A,
};

/// The first byte of an SPI access: bit 7 reads, bit 6 is a burst, and status registers are
/// read as bursts.
const read_flag = 0x80;
const burst_flag = 0x40;

const register_frequency = 0x0D;
const status_version = 0x31;
const status_rssi = 0x34;
const status_state = 0x35;

/// Settings for receiving on-off keying, chosen from the datasheet's register descriptions.
const receive_settings = [_][2]u8{
    .{ 0x00, 0x2F }, // IOCFG2: GDO2 is low, which is RF_SW1 for 433 MHz
    .{ 0x02, 0x0D }, // IOCFG0: GDO0 gives the demodulated data, for pulses later
    .{ 0x08, 0x32 }, // PKTCTRL0: asynchronous serial data, no packets
    .{ 0x0B, 0x06 }, // FSCTRL1: intermediate frequency of 152 kHz
    .{ 0x10, 0x87 }, // MDMCFG4: 203 kHz receive bandwidth, wider than the channels are apart
    .{ 0x11, 0x32 }, // MDMCFG3: data rate, which RSSI readings don't depend on
    .{ 0x12, 0x30 }, // MDMCFG2: on-off keying, no sync word
    .{ 0x18, 0x18 }, // MCSM0: calibrate each time from idle to receive
    .{ 0x1B, 0x07 }, // AGCCTRL2: a target of 42 dB in the channel filter, for weak signals
    .{ 0x1C, 0x00 }, // AGCCTRL1
    .{ 0x1D, 0x91 }, // AGCCTRL0
    .{ 0x2E, 0x09 }, // TEST0: no extra calibration step of the oscillator, as above 430 MHz
};

/// The three FREQ bytes for a channel: f / 26 MHz * 2^16, rounded.
pub fn frequencyWord(khz: u32) u24 {
    return @intCast((@as(u64, khz) * 1000 * 65536 + crystal_hz / 2) / crystal_hz);
}

/// The RSSI status register in dBm: a signed value in half decibels, less the offset.
pub fn rssiDbm(raw: u8) i16 {
    const half_db: i16 = @as(i8, @bitCast(raw));
    return @divFloor(half_db, 2) - rssi_offset;
}

/// The signal strength from an answer to a read of it: the chip's status, then the register.
/// Only a chip that is ready (bit 7 clear) and in receive mode (state 1 in bits 6 to 4) has
/// one. A missing one answers 0x00 or 0xFF, which would pass for a strong signal.
fn measured(answer: [2]u8) error{NotReceiving}!i16 {
    if (answer[0] & 0xF0 != 0x10) return error.NotReceiving;
    return rssiDbm(answer[1]);
}

fn sleepMicroseconds(us: u32) void {
    if (!kit.spi.supported) return;
    const time: linux.timespec = .{ .sec = 0, .nsec = @as(isize, us) * 1000 };
    _ = linux.nanosleep(&time, null);
}

/// The radio on a bus: spidev, or the tests' chip.
fn RadioOn(comptime Bus: type) type {
    return struct {
        const Self = @This();

        spi: Bus,

        fn strobe(self: Self, command: Strobe) !void {
            var bytes = [_]u8{@backingInt(command)};
            try self.spi.exchange(&bytes);
        }

        fn writeRegisters(self: Self, address: u8, values: []const u8) !void {
            var bytes: [8]u8 = undefined;
            bytes[0] = address | @as(u8, if (values.len > 1) burst_flag else 0);
            @memcpy(bytes[1..][0..values.len], values);
            try self.spi.exchange(bytes[0 .. values.len + 1]);
        }

        /// The chip's status, then the register.
        fn readStatus(self: Self, address: u8) ![2]u8 {
            var bytes = [_]u8{ address | read_flag | burst_flag, 0 };
            try self.spi.exchange(&bytes);
            return bytes;
        }

        /// Checks that a CC1101 answers and sets it up to receive. `version` is what answered.
        pub fn start(spi: Bus, version: *u8) !Self {
            const radio: Self = .{ .spi = spi };
            try radio.strobe(.reset);
            sleepMicroseconds(1000);
            version.* = (try radio.readStatus(status_version))[1];
            if (std.mem.indexOfScalar(u8, &versions, version.*) == null) return error.NotFound;
            for (receive_settings) |setting| try radio.writeRegisters(setting[0], &.{setting[1]});
            return radio;
        }

        /// Tunes to a channel and reads its signal strength.
        pub fn measure(self: Self, khz: u32) !i16 {
            try self.strobe(.idle);
            const word = frequencyWord(khz);
            try self.writeRegisters(register_frequency, &.{ @truncate(word >> 16), @truncate(word >> 8), @truncate(word) });
            try self.strobe(.receive);
            sleepMicroseconds(settle_us);
            return measured(try self.readStatus(status_rssi));
        }

        /// The state of the radio's control, MARCSTATE: 0x0D is receiving.
        pub fn state(self: Self) !u8 {
            return (try self.readStatus(status_state))[1] & 0x1F;
        }

        /// Leaves the radio asleep.
        pub fn close(self: Self) void {
            self.strobe(.idle) catch {};
            self.strobe(.power_down) catch {};
            self.spi.close();
        }
    };
}

pub const Radio = RadioOn(kit.spi.Device);

/// Takes the radio's device for this app, without a word to the chip. It comes before the power and
/// the pins of the cap, which another app may be using.
pub fn claim(path: [*:0]const u8) !kit.spi.Device {
    return kit.spi.Device.open(path, 0, speed_hz);
}

/// Stands in for the chip: its registers, and an answer to each access.
const FakeChip = struct {
    registers: [0x40]u8 = @splat(0),
    version: u8 = 0x14,
    state: u8 = 1,
    transmitted: bool = false,

    const Bus = struct {
        chip: *FakeChip,

        fn exchange(self: Bus, bytes: []u8) !void {
            const chip = self.chip;
            const first = bytes[0];
            const address = first & 0x3F;
            const status: u8 = if (chip.state == 0x0D) 0x1F else 0x0F;
            if (bytes.len == 1) {
                switch (address) {
                    0x30 => chip.registers = @splat(0),
                    0x34 => chip.state = 0x0D,
                    0x35 => chip.transmitted = true,
                    0x36 => chip.state = 0x01,
                    else => {},
                }
            } else if (first & read_flag == 0) {
                for (bytes[1..], address..) |byte, at| chip.registers[at] = byte;
            } else bytes[1] = switch (address) {
                status_version => chip.version,
                status_rssi => if (chip.registers[register_frequency] == 0x10) 0xD4 else 0x80,
                status_state => chip.state,
                else => chip.registers[address],
            };
            bytes[0] = status;
        }

        fn close(_: Bus) void {}
    };
};

test "the radio is set up for 433 MHz through the cap's switches, and measures" {
    var chip: FakeChip = .{};
    var version: u8 = 0;
    const radio = try RadioOn(FakeChip.Bus).start(.{ .chip = &chip }, &version);
    try std.testing.expectEqual(0x14, version);
    // RF_SW1 low, through GDO2, and RF_SW0 high: the 433 MHz filter.
    try std.testing.expectEqual(0x2F, chip.registers[0x00]);
    try std.testing.expectEqualStrings("op dh", for (need) |item| {
        if (item == .pin and std.mem.eql(u8, item.pin.number, "14")) break item.pin.state;
    } else "");
    try std.testing.expectEqual(-96, try radio.measure(433_920));
    try std.testing.expectEqualSlices(u8, &.{ 0x10, 0xB0, 0x71 }, chip.registers[register_frequency..][0..3]);
    try std.testing.expectEqual(0x0D, try radio.state());
    radio.close();
    try std.testing.expect(!chip.transmitted);
}

test "both versions of a CC1101 are taken, and what answers in its place is kept for the message" {
    var version: u8 = 0;
    for ([_]u8{ 0x14, 0x04 }) |known| {
        var chip: FakeChip = .{ .version = known };
        _ = try RadioOn(FakeChip.Bus).start(.{ .chip = &chip }, &version);
        try std.testing.expectEqual(known, version);
    }
    for ([_]u8{ 0x00, 0xAA, 0xFF }) |other| {
        var chip: FakeChip = .{ .version = other };
        try std.testing.expectError(error.NotFound, RadioOn(FakeChip.Bus).start(.{ .chip = &chip }, &version));
        try std.testing.expectEqual(other, version);
    }
    try std.testing.expectEqualStrings("0x14 or 0x04", known_versions);
}

test "frequency words and signal strength, as the datasheet computes them" {
    try std.testing.expectEqual(0x10B071, frequencyWord(433_920));
    try std.testing.expectEqual(0x216276, frequencyWord(868_000));
    try std.testing.expectEqual(-74, rssiDbm(0));
    try std.testing.expectEqual(-138, rssiDbm(0x80));
    try std.testing.expectEqual(-11, rssiDbm(0x7E));
    try std.testing.expectEqual(-75, rssiDbm(0xFF));
}

test "only a radio in receive mode has a signal strength" {
    try std.testing.expectEqual(-96, try measured(.{ 0x10, 0xD4 }));
    try std.testing.expectEqual(-96, try measured(.{ 0x1F, 0xD4 }));
    // No radio, idle, calibrating, not ready.
    for ([_][2]u8{ .{ 0x00, 0x00 }, .{ 0xFF, 0xFF }, .{ 0x0F, 0xD4 }, .{ 0x40, 0xD4 }, .{ 0x90, 0xD4 } }) |answer| {
        try std.testing.expectError(error.NotReceiving, measured(answer));
    }
}

test "the radio can't be told to transmit" {
    for (std.enums.values(Strobe)) |command| try std.testing.expect(@backingInt(command) != 0x35);
    // Nor are the power table (0x3E) or the transmit settings of FREND0 (0x22) written.
    for (receive_settings) |setting| try std.testing.expect(setting[0] != 0x3E and setting[0] != 0x22 and setting[0] < 0x30);
}
