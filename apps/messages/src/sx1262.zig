//! The SX1262 radio on the LoRa cap: its commands, and a small driver over Linux's spidev and
//! GPIO character device, without a C library.
//!
//! UNTESTED: there is no device or cap yet. The commands follow the SX1261/2 datasheet and the
//! tests check them as bytes. The wiring comes from another project and is still to check: SPI0
//! with chip select 1 (/dev/spidev0.1), reset on GPIO26 and BUSY on GPIO22 of /dev/gpiochip0.
//! The driver doesn't switch the cap's power on: EXT 5 V must already be on. It only listens.
//! Sending waits for a verified regional profile, as the design asks.

const builtin = @import("builtin");
const std = @import("std");
const kit = @import("kit");
const airtime = @import("airtime.zig");
const frame = @import("frame.zig");

/// The crystal that the SX1262 derives its frequencies from.
const crystal_hz = 32_000_000;

/// A command: the opcode and its parameters, as sent over SPI.
pub const Command = struct {
    bytes: [16]u8 = undefined,
    len: usize = 0,

    fn of(parts: []const u8) Command {
        var command: Command = .{ .len = parts.len };
        @memcpy(command.bytes[0..parts.len], parts);
        return command;
    }

    pub fn slice(self: *const Command) []const u8 {
        return self.bytes[0..self.len];
    }
};

/// Interrupt flags, in GetIrqStatus and SetDioIrqParams.
pub const irq = struct {
    pub const tx_done: u16 = 1 << 0;
    pub const rx_done: u16 = 1 << 1;
    pub const header_error: u16 = 1 << 5;
    pub const crc_error: u16 = 1 << 6;
    pub const cad_done: u16 = 1 << 7;
    pub const cad_detected: u16 = 1 << 8;
    pub const timeout: u16 = 1 << 9;
    pub const all: u16 = 0x03FF;
};

fn be24(value: u32) [3]u8 {
    return .{ @truncate(value >> 16), @truncate(value >> 8), @truncate(value) };
}

/// The commands of the SX1261/2 datasheet, section 13.
pub const commands = struct {
    pub fn setStandby() Command {
        return .of(&.{ 0x80, 0x00 }); // the RC oscillator
    }

    pub fn setPacketTypeLora() Command {
        return .of(&.{ 0x8A, 0x01 });
    }

    pub fn setRfFrequency(hz: u32) Command {
        const step: u32 = @intCast((@as(u64, hz) << 25) / crystal_hz);
        return .of(&.{ 0x86, @truncate(step >> 24), @truncate(step >> 16), @truncate(step >> 8), @truncate(step) });
    }

    /// The image calibration band that holds a frequency, from table 9-2.
    pub fn calibrateImage(hz: u32) Command {
        const band: [2]u8 = if (hz < 446_000_000) .{ 0x6B, 0x6F } else if (hz < 734_000_000) .{ 0x75, 0x81 } else if (hz < 900_000_000) .{ 0xD7, 0xDB } else .{ 0xE1, 0xE9 };
        return .of(&.{ 0x98, band[0], band[1] });
    }

    pub fn bandwidthCode(hz: u32) ?u8 {
        return switch (hz) {
            7_810 => 0x00,
            10_420 => 0x08,
            15_630 => 0x01,
            20_830 => 0x09,
            31_250 => 0x02,
            41_670 => 0x0A,
            62_500 => 0x03,
            125_000 => 0x04,
            250_000 => 0x05,
            500_000 => 0x06,
            else => null,
        };
    }

    pub fn setModulationParams(settings: airtime.Settings) Command {
        const bandwidth = bandwidthCode(settings.bandwidth_hz) orelse 0x04;
        return .of(&.{ 0x8B, settings.spreading_factor, bandwidth, settings.coding_rate, @intFromBool(settings.lowDataRateOptimisation()) });
    }

    pub fn setPacketParams(settings: airtime.Settings, payload: u8) Command {
        return .of(&.{
            0x8C,
            @truncate(settings.preamble >> 8),
            @truncate(settings.preamble),
            @intFromBool(!settings.explicit_header),
            payload,
            @intFromBool(settings.crc),
            0x00, // standard IQ
        });
    }

    pub fn setBufferBaseAddress(tx: u8, rx: u8) Command {
        return .of(&.{ 0x8F, tx, rx });
    }

    /// Routes `mask` to DIO1, the pin the driver would wait on.
    pub fn setDioIrqParams(mask: u16) Command {
        return .of(&.{ 0x08, @truncate(mask >> 8), @truncate(mask), @truncate(mask >> 8), @truncate(mask), 0, 0, 0, 0 });
    }

    pub fn getIrqStatus() Command {
        return .of(&.{ 0x12, 0, 0, 0 });
    }

    pub fn clearIrqStatus(mask: u16) Command {
        return .of(&.{ 0x02, @truncate(mask >> 8), @truncate(mask) });
    }

    pub fn getRxBufferStatus() Command {
        return .of(&.{ 0x13, 0, 0, 0 });
    }

    /// Receives until told otherwise.
    pub fn setRxContinuous() Command {
        return .of(&.{ 0x82, 0xFF, 0xFF, 0xFF });
    }

    pub fn getStatus() Command {
        return .of(&.{ 0xC0, 0 });
    }

    /// The module switches its antenna between sending and receiving with DIO2.
    pub fn setDio2AsRfSwitch() Command {
        return .of(&.{ 0x9D, 0x01 });
    }

    /// DIO3 powers the module's TCXO at 3.0 V, and the chip waits `delay_us` for it to settle.
    pub fn setDio3AsTcxo(delay_us: u32) Command {
        const steps = be24(delay_us * 64 / 1000); // steps of 15.625 us
        return .of(&.{ 0x97, 0x06, steps[0], steps[1], steps[2] });
    }

    pub fn calibrateAll() Command {
        return .of(&.{ 0x89, 0x7F });
    }

    pub fn setRegulatorDcDc() Command {
        return .of(&.{ 0x96, 0x01 });
    }

    /// The private network sync word, 0x12, which LoRaWAN gateways ignore.
    pub fn setPrivateSyncWord() Command {
        return .of(&.{ 0x0D, 0x07, 0x40, 0x14, 0x24 });
    }

    /// Reads `count` bytes of the receive buffer: the opcode, offset, a status byte, then data.
    pub fn readBufferHeader(offset: u8) Command {
        return .of(&.{ 0x1E, offset, 0 });
    }
};

/// The setup before listening, in the order of datasheet section 14.
pub fn setupSequence(settings: airtime.Settings, frequency_hz: u32) [13]Command {
    return .{
        commands.setStandby(),
        commands.setDio3AsTcxo(5000),
        commands.calibrateAll(),
        commands.setDio2AsRfSwitch(),
        commands.setRegulatorDcDc(),
        commands.setPacketTypeLora(),
        commands.setRfFrequency(frequency_hz),
        commands.calibrateImage(frequency_hz),
        commands.setBufferBaseAddress(0, 0),
        commands.setModulationParams(settings),
        commands.setPacketParams(settings, 255),
        commands.setPrivateSyncWord(),
        commands.setDioIrqParams(irq.rx_done | irq.crc_error | irq.header_error | irq.timeout),
    };
}

/// Whether GetStatus, after a reset, was answered by an SX1262: it waits in standby, mode 2 in
/// bits 6 to 4, and leaves bit 0 clear. No chip answers 0x00 or 0xFF. The CC1101 of the other
/// cap takes the same bytes for a read of its first register, and answers 0x29.
fn isStandby(status: u8) bool {
    return status & 0x71 == 0x20;
}

/// Whether a whole packet has arrived. A header error on its own comes without rx_done and may
/// be from an earlier packet, so it says nothing about this one.
fn hasGoodPacket(flags: u16) bool {
    return flags & irq.rx_done != 0 and flags & irq.crc_error == 0;
}

/// Linux's struct gpio_v2_line_config: flags for every line, and up to ten exceptions.
pub const GpioLineConfig = extern struct {
    flags: u64,
    num_attrs: u32 = 0,
    padding: [5]u32 = @splat(0),
    attrs: [10][3]u64 = @splat(@splat(0)),
};

/// Linux's struct gpio_v2_line_request.
pub const GpioLineRequest = extern struct {
    offsets: [64]u32 = @splat(0),
    consumer: [32]u8 = @splat(0),
    config: GpioLineConfig,
    num_lines: u32,
    event_buffer_size: u32 = 0,
    padding: [5]u32 = @splat(0),
    fd: i32 = -1,
};

pub const GpioLineValues = extern struct { bits: u64, mask: u64 };

/// Where the radio is wired. To check on a device: these come from another project.
pub const Wiring = struct {
    spi: [:0]const u8 = "/dev/spidev0.1",
    gpio_chip: [:0]const u8 = "/dev/gpiochip0",
    reset: u32 = 26,
    busy: u32 = 22,
};

/// The SPI clock. The radio is driven in SPI mode 0.
const spi_speed_hz = 2_000_000;

const LinuxDevice = struct {
    spi: kit.spi.Device,
    reset: i32,
    busy: i32,

    const linux = std.os.linux;
    const IOCTL = linux.IOCTL;
    const gpio_input: u64 = 1 << 2;
    const gpio_output: u64 = 1 << 3;

    fn failed(result: usize) bool {
        return linux.errno(result) != .SUCCESS;
    }

    fn sleepUs(microseconds: u32) void {
        const time: linux.timespec = .{ .sec = 0, .nsec = @as(isize, microseconds) * 1000 };
        _ = linux.nanosleep(&time, null);
    }

    fn requestLine(chip: i32, offset: u32, flags: u64, name: []const u8) !i32 {
        var request: GpioLineRequest = .{ .config = .{ .flags = flags }, .num_lines = 1 };
        request.offsets[0] = offset;
        @memcpy(request.consumer[0..name.len], name);
        if (failed(linux.ioctl(chip, IOCTL.IOWR(0xB4, 0x07, GpioLineRequest), @intFromPtr(&request)))) return error.GpioUnavailable;
        return request.fd;
    }

    fn setLine(line: i32, high: bool) void {
        var values: GpioLineValues = .{ .bits = @intFromBool(high), .mask = 1 };
        _ = linux.ioctl(line, IOCTL.IOWR(0xB4, 0x0F, GpioLineValues), @intFromPtr(&values));
    }

    fn lineIsHigh(line: i32) !bool {
        var values: GpioLineValues = .{ .bits = 0, .mask = 1 };
        if (failed(linux.ioctl(line, IOCTL.IOWR(0xB4, 0x0E, GpioLineValues), @intFromPtr(&values)))) return error.GpioUnavailable;
        return values.bits & 1 != 0;
    }

    /// The chip holds BUSY high while it works on a command.
    fn waitWhileBusy(self: *const LinuxDevice) !void {
        for (0..1000) |_| {
            if (!try lineIsHigh(self.busy)) return;
            sleepUs(100);
        }
        return error.RadioStuckBusy;
    }

    fn transfer(self: *const LinuxDevice, out: []const u8, in: []u8) !void {
        try self.waitWhileBusy();
        self.spi.transfer(out, in) catch return error.SpiFailed;
    }

    fn command(self: *const LinuxDevice, sent: Command) ![16]u8 {
        var answer: [16]u8 = @splat(0);
        try self.transfer(sent.slice(), answer[0..sent.len]);
        return answer;
    }

    pub fn open(wiring: Wiring, settings: airtime.Settings, frequency_hz: u32) !LinuxDevice {
        const chip_result = linux.open(wiring.gpio_chip, .{ .ACCMODE = .RDWR, .CLOEXEC = true }, 0);
        if (failed(chip_result)) return error.GpioUnavailable;
        const chip: i32 = @intCast(chip_result);
        defer _ = linux.close(chip);
        const reset = try requestLine(chip, wiring.reset, gpio_output, "qubix-lora-reset");
        errdefer _ = linux.close(reset);
        const busy = try requestLine(chip, wiring.busy, gpio_input, "qubix-lora-busy");
        errdefer _ = linux.close(busy);
        const spi = kit.spi.Device.open(wiring.spi, 0, spi_speed_hz) catch return error.SpiUnavailable;
        errdefer spi.close();

        const device: LinuxDevice = .{ .spi = spi, .reset = reset, .busy = busy };
        setLine(reset, false);
        sleepUs(1000);
        setLine(reset, true);
        sleepUs(10_000);
        if (!isStandby((try device.command(commands.getStatus()))[1])) return error.NoRadio;
        for (setupSequence(settings, frequency_hz)) |step| _ = try device.command(step);
        _ = try device.command(commands.clearIrqStatus(irq.all));
        _ = try device.command(commands.setRxContinuous());
        return device;
    }

    pub fn transmitting(_: *const LinuxDevice, _: u64) bool {
        return false;
    }

    /// Channel activity detection would stop listening, so it comes with sending.
    pub fn channelBusy(_: *LinuxDevice, _: u64) bool {
        return false;
    }

    pub fn send(_: *LinuxDevice, _: []const u8, _: u64) error{RegionNotVerified}!void {
        return error.RegionNotVerified;
    }

    pub fn receive(self: *LinuxDevice, _: u64, buffer: *[frame.max_size]u8) ?[]const u8 {
        const status = self.command(commands.getIrqStatus()) catch return null;
        const flags = (@as(u16, status[2]) << 8) | status[3];
        if (flags & irq.rx_done == 0) return null;
        defer _ = self.command(commands.clearIrqStatus(irq.all)) catch {};
        if (!hasGoodPacket(flags)) return null;
        const info = self.command(commands.getRxBufferStatus()) catch return null;
        const length = info[2];
        if (length == 0 or length > frame.max_size) return null;
        var out: [3 + frame.max_size]u8 = @splat(0);
        const header = commands.readBufferHeader(info[3]);
        @memcpy(out[0..3], header.slice());
        var in: [3 + frame.max_size]u8 = undefined;
        self.transfer(out[0 .. 3 + length], in[0 .. 3 + length]) catch return null;
        @memcpy(buffer[0..length], in[3..][0..length]);
        return buffer[0..length];
    }
};

/// On other systems there is no cap to talk to.
const NoDevice = struct {
    pub fn open(_: Wiring, _: airtime.Settings, _: u32) !NoDevice {
        return error.Unsupported;
    }

    pub fn transmitting(_: *const NoDevice, _: u64) bool {
        return false;
    }

    pub fn channelBusy(_: *NoDevice, _: u64) bool {
        return false;
    }

    pub fn send(_: *NoDevice, _: []const u8, _: u64) error{RegionNotVerified}!void {
        return error.RegionNotVerified;
    }

    pub fn receive(_: *NoDevice, _: u64, _: *[frame.max_size]u8) ?[]const u8 {
        return null;
    }
};

pub const Device = if (builtin.os.tag == .linux) LinuxDevice else NoDevice;

test "frequencies are set in steps of the crystal" {
    try std.testing.expectEqualSlices(u8, &.{ 0x86, 0x36, 0x40, 0x00, 0x00 }, commands.setRfFrequency(868_000_000).slice());
    try std.testing.expectEqualSlices(u8, &.{ 0x86, 0x39, 0x30, 0x00, 0x00 }, commands.setRfFrequency(915_000_000).slice());
    try std.testing.expectEqualSlices(u8, &.{ 0x98, 0xD7, 0xDB }, commands.calibrateImage(868_300_000).slice());
    try std.testing.expectEqualSlices(u8, &.{ 0x98, 0xE1, 0xE9 }, commands.calibrateImage(915_000_000).slice());
}

test "the modem and packet settings are written as the datasheet lays them out" {
    const settings: airtime.Settings = .{};
    try std.testing.expectEqualSlices(u8, &.{ 0x8B, 7, 0x05, 0x01, 0 }, commands.setModulationParams(settings).slice());
    try std.testing.expectEqualSlices(u8, &.{ 0x8B, 12, 0x04, 0x01, 1 }, commands.setModulationParams(.{ .spreading_factor = 12, .bandwidth_hz = 125_000 }).slice());
    try std.testing.expectEqualSlices(u8, &.{ 0x8C, 0, 8, 0, 255, 1, 0 }, commands.setPacketParams(settings, 255).slice());
    try std.testing.expectEqualSlices(u8, &.{ 0x97, 0x06, 0x00, 0x01, 0x40 }, commands.setDio3AsTcxo(5000).slice());
    try std.testing.expectEqualSlices(u8, &.{ 0x08, 0x02, 0x62, 0x02, 0x62, 0, 0, 0, 0 }, commands.setDioIrqParams(irq.rx_done | irq.crc_error | irq.header_error | irq.timeout).slice());
}

test "the setup starts in standby and ends with the interrupts" {
    const steps = setupSequence(.{}, 868_300_000);
    try std.testing.expectEqual(0x80, steps[0].bytes[0]);
    try std.testing.expectEqual(0x08, steps[steps.len - 1].bytes[0]);
}

test "only an SX1262 in standby counts as the radio" {
    // As the datasheet lays the byte out, whatever the last command's result in bits 3 to 1.
    for ([_]u8{ 0x20, 0x22, 0x2A, 0xA2 }) |status| try std.testing.expect(isStandby(status));
    for ([_]u8{ 0x00, 0xFF, 0x29, 0x0F, 0x7F, 0x52 }) |status| try std.testing.expect(!isStandby(status));
}

test "a packet counts when it is whole, also after a header that failed" {
    try std.testing.expect(hasGoodPacket(irq.rx_done));
    try std.testing.expect(hasGoodPacket(irq.rx_done | irq.header_error));
    try std.testing.expect(!hasGoodPacket(irq.rx_done | irq.crc_error));
    try std.testing.expect(!hasGoodPacket(irq.header_error));
    try std.testing.expect(!hasGoodPacket(0));
}

test "the Linux structures have the kernel's sizes" {
    try std.testing.expectEqual(272, @sizeOf(GpioLineConfig));
    try std.testing.expectEqual(592, @sizeOf(GpioLineRequest));
    try std.testing.expectEqual(16, @sizeOf(GpioLineValues));
}
