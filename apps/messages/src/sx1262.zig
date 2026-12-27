//! The SX1262 radio on the LoRa cap: its commands, and a small driver over Linux's spidev and
//! GPIO character device, without a C library.
//!
//! The commands follow the SX1261/2 datasheet and the tests check them as bytes. With a real cap the
//! setup, its reading back, listening and one packet worked; nobody measured what left the antenna. The radio is on SPI0 with chip select 1 (/dev/spidev0.1), its reset on GPIO26 and
//! BUSY on GPIO22 of /dev/gpiochip0, which are pins 1 and 5 of the header. The cap's antenna
//! hangs on a switch that a small chip on the I2C bus turns on. The older cap for 868 MHz has
//! neither, so without that chip the driver goes on. A chip that is there and doesn't turn the switch on is a
//! failure: the radio would send without an antenna.
//!
//! It listens all the time, except while it sends. After a packet the chip rests in standby until
//! `receive` or `transmitting` looks at it, so the app looks often while a packet goes out.
//!
//! A look that fails is tried again at the next one, and meanwhile the channel counts as busy. When that goes on, `receive` says so, and
//! nothing works any more until the whole setup has.
//!
//! `Traffic` sends and receives with any chip that takes commands, so the tests run it with a
//! made-up one.

const builtin = @import("builtin");
const std = @import("std");
const kit = @import("kit");
const airtime = @import("airtime.zig");
const frame = @import("frame.zig");
const Trouble = @import("trouble.zig").Trouble;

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
    pub const preamble_detected: u16 = 1 << 2;
    pub const header_valid: u16 = 1 << 4;
    pub const header_error: u16 = 1 << 5;
    pub const crc_error: u16 = 1 << 6;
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

    pub fn setSleep() Command {
        return .of(&.{ 0x84, 0x00 });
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

    /// Forgets the error of the crystal: after a reset the chip looks for one before it knows
    /// that a TCXO, which DIO3 powers, takes its place.
    pub fn clearDeviceErrors() Command {
        return .of(&.{ 0x07, 0, 0 });
    }

    /// Two bytes of what failed, such as a calibration, after a status byte.
    pub fn getDeviceErrors() Command {
        return .of(&.{ 0x17, 0, 0, 0 });
    }

    /// Three bytes about the last packet, after a status byte: its strength, how far it was above the noise, and the strength of
    /// its signal without the noise.
    pub fn getPacketStatus() Command {
        return .of(&.{ 0x14, 0, 0, 0, 0 });
    }

    /// The signal strength now, as -value / 2 dBm, after a status byte.
    pub fn getRssiInst() Command {
        return .of(&.{ 0x15, 0, 0 });
    }

    /// The amplifier of the SX1262 for its highest power, 22 dBm, from table 13-21.
    pub fn setPaConfig() Command {
        return .of(&.{ 0x95, 0x04, 0x07, 0x00, 0x01 });
    }

    /// The power in dBm, reached within 200 us.
    pub fn setTxParams(dbm: i8) Command {
        return .of(&.{ 0x8E, @bitCast(dbm), 0x04 });
    }

    /// Sends the packet in the buffer. The chip gives up after `timeout_ms`.
    pub fn setTx(timeout_ms: u32) Command {
        const steps = be24(timeout_ms * 64); // steps of 15.625 us
        return .of(&.{ 0x83, steps[0], steps[1], steps[2] });
    }

    pub fn readRegister(address: u16) Command {
        return .of(&.{ 0x1D, @truncate(address >> 8), @truncate(address), 0, 0 });
    }

    pub fn writeRegister(address: u16, value: u8) Command {
        return .of(&.{ 0x0D, @truncate(address >> 8), @truncate(address), value });
    }

    pub fn setRegulatorDcDc() Command {
        return .of(&.{ 0x96, 0x01 });
    }

    /// The sync word, whose two halves stand in two registers, each before a 4.
    pub fn setSyncWord(word: u8) Command {
        return .of(&.{ 0x0D, 0x07, 0x40, word & 0xF0 | 4, word << 4 | 4 });
    }

    /// Reads `count` bytes of the receive buffer: the opcode, offset, a status byte, then data.
    pub fn readBufferHeader(offset: u8) Command {
        return .of(&.{ 0x1E, offset, 0 });
    }
};

/// Registers that the datasheet corrects in chapter 15.
const modulation_register = 0x0889;
const clamp_register = 0x08D8;
/// How much the receiver amplifies (section 9.6). The higher gain hears weaker signals, and takes 0.7 mA more.
const gain_register = 0x08AC;
const high_gain = 0x96;
/// Where the sync word is, in two halves.
const sync_register = 0x0740;

/// What ends up in the interrupt flags: a packet came or went, or one is coming in.
const watched = irq.tx_done | irq.rx_done | irq.preamble_detected | irq.header_valid | irq.crc_error | irq.header_error | irq.timeout;

/// The setup before listening, in the order of datasheet section 14.
pub fn setupSequence(plan: airtime.Plan) [16]Command {
    const settings = plan.modem.lora;
    return .{
        commands.setStandby(),
        commands.setDio3AsTcxo(5000),
        commands.clearDeviceErrors(),
        commands.calibrateAll(),
        commands.setDio2AsRfSwitch(),
        commands.setRegulatorDcDc(),
        commands.setPacketTypeLora(),
        commands.setRfFrequency(plan.frequency_hz),
        commands.calibrateImage(plan.frequency_hz),
        commands.setBufferBaseAddress(0, 0),
        commands.setModulationParams(settings),
        commands.setPacketParams(settings, 255),
        commands.setSyncWord(settings.sync_word),
        commands.setPaConfig(),
        commands.setTxParams(plan.power_dbm),
        commands.setDioIrqParams(watched),
    };
}

/// Whether GetStatus, after a reset, was answered by an SX1262: it waits in standby, mode 2 in
/// bits 6 to 4, and leaves bit 0 clear. No chip answers 0x00 or 0xFF. The CC1101 of the other
/// cap takes the same bytes for a read of its first register, and answers 0x29.
fn isStandby(status: u8) bool {
    return status & 0x71 == 0x20;
}

/// The cap's antenna switch hangs on pin P0 of a PI4IOE5V6408, an I/O expander on the I2C bus. The other pins of that chip
/// aren't ours, so their bits stay as they are.
pub const antenna = struct {
    const address = 0x43;
    const identity_register = 0x01;
    /// The maker, in bits 7 to 5 of the identity.
    const maker = 0b101;
    /// The bit of P0 in each register.
    const pin = 0x01;
    /// The level first, then the direction, so that the pin never drives low. At last it leaves its high impedance.
    const steps = [_]struct { register: u8, on: u8 }{
        .{ .register = 0x05, .on = pin },
        .{ .register = 0x03, .on = pin },
        .{ .register = 0x07, .on = 0 },
    };
    /// The registers of `steps`.
    pub const State = [steps.len]u8;

    /// The chip starts later than the power.
    const attempts = 10;

    fn read(bus: anytype) !State {
        var state: State = undefined;
        for (steps, &state) |step, *value| value.* = try bus.read(step.register);
        return state;
    }

    fn isOn(state: State) bool {
        for (steps, state) |step, value| if (value & pin != step.on) return false;
        return true;
    }

    /// A register with our bit from another value.
    fn withPin(value: u8, from: u8) u8 {
        return (value & ~@as(u8, pin)) | (from & pin);
    }

    pub const Switch = struct {
        /// The chip has said once what it is. From then on silence is a failure, and not the older cap.
        is_there: bool = false,
        /// How it was before the first change. After a program that crashed that can be on already, and then it stays on.
        before: ?State = null,
        /// What was read back last.
        now: ?State = null,

        /// Tries once. False when there is no such chip, as on the older cap.
        fn tryOnce(self: *Switch, bus: anytype) !bool {
            const identity = bus.read(identity_register) catch |err| return if (self.is_there) err else false;
            if (identity >> 5 != maker) return if (self.is_there) error.AntennaSwitch else false;
            self.is_there = true;
            const found = try read(bus);
            // A second try finds what the first one has changed.
            if (self.before == null) self.before = found;
            for (steps, found) |step, value| {
                const wanted = withPin(value, step.on);
                if (wanted != value) try bus.write(.{ step.register, wanted });
            }
            self.now = null;
            self.now = try read(bus);
            return if (isOn(self.now.?)) true else error.AntennaSwitch;
        }

        /// Turns it on if there is one, and fails when that can't be read back.
        fn turnOn(self: *Switch, bus: anytype) error{AntennaSwitch}!void {
            for (0..attempts) |_| {
                if (self.tryOnce(bus) catch false) return;
                bus.pause();
            }
            if (self.is_there) return error.AntennaSwitch;
        }

        fn tryBack(before: State, bus: anytype) !void {
            // The other way round, so that the pin doesn't drive its old level.
            var index: usize = steps.len;
            while (index > 0) {
                index -= 1;
                const value = try bus.read(steps[index].register);
                const wanted = withPin(value, before[index]);
                if (wanted != value) try bus.write(.{ steps[index].register, wanted });
            }
        }

        /// Leaves P0 as it was, since the cap may keep its power for GPS. A chip without power has nothing to put back, and
        /// nobody waits long for it.
        fn putBack(self: *Switch, bus: anytype) void {
            const before = self.before orelse return;
            self.before = null;
            for (0..2) |_| {
                if (tryBack(before, bus)) return else |err| if (@as(anyerror, err) == error.BusHangs) return;
            }
        }
    };

    /// Turns the switch on, and only then sets up the radio. When one of the two fails, the switch is as it was.
    fn openWith(self: *Switch, bus: anytype, radio: anytype, plan: airtime.Plan, found: *Found) !void {
        errdefer self.putBack(bus);
        defer found.antenna = self.*;
        try self.turnOn(bus);
        try radio.begin(plan, found);
    }
};

/// Whether a whole packet has arrived. A header error on its own comes without rx_done and may
/// be from an earlier packet, so it says nothing about this one.
fn hasGoodPacket(flags: u16) bool {
    return flags & irq.rx_done != 0 and flags & irq.crc_error == 0;
}

/// Asks something whose answer has the status of the chip in its second byte. Without a chip the line stays at one level, so
/// all bits are the same, and that is no status.
fn ask(chip: anytype, question: Command) ![16]u8 {
    const answer = try chip.command(question);
    return if (answer[1] == 0x00 or answer[1] == 0xFF) error.NoAnswer else answer;
}

fn flagsOf(answer: [16]u8) u16 {
    return (@as(u16, answer[2]) << 8) | answer[3];
}

/// A louder signal than this on the channel is someone else's, in dBm.
const busy_dbm = -80;

/// Sending and receiving over a chip that has `command(Command) ![16]u8` and
/// `transfer(out, in) !void`.
pub const Traffic = struct {
    settings: airtime.Settings = .{},
    /// A packet goes out, and should be gone by then.
    sending_until_ms: ?u64 = null,
    /// The chip has to be told to listen before anything that it says counts.
    must_listen: bool = false,
    trouble: Trouble = .{},
    /// When the packet that comes in was first noticed.
    hearing_since_ms: ?u64 = null,
    /// The chip said that the last packet is gone.
    was_sent: bool = false,
    /// How strong the last packet came in, in dBm. Null when the chip didn't say.
    signal_dbm: ?i16 = null,

    fn longestMs(self: *const Traffic) u64 {
        return self.settings.timeOnAirUs(frame.max_packet) / 1000 + 50;
    }

    /// Sets the chip up and starts to listen. It may be in the middle of something.
    pub fn start(self: *Traffic, chip: anytype, plan: airtime.Plan) !void {
        self.* = .{ .settings = plan.modem.lora };
        // It must not go on with some of the settings.
        errdefer _ = chip.command(commands.setStandby()) catch {};
        for (setupSequence(plan)) |step| _ = try chip.command(step);
        // Section 15.2: without this the chip lowers its power more than it has to when the
        // antenna doesn't match well.
        const clamp = (try chip.command(commands.readRegister(clamp_register)))[4];
        _ = try chip.command(commands.writeRegister(clamp_register, clamp | 0x1E));
        _ = try chip.command(commands.writeRegister(gain_register, high_gain));
        try self.listen(chip);
    }

    fn listen(self: *Traffic, chip: anytype) !void {
        self.sending_until_ms = null;
        self.hearing_since_ms = null;
        self.must_listen = true;
        _ = try chip.command(commands.setPacketParams(self.settings, 255));
        _ = try chip.command(commands.clearIrqStatus(irq.all));
        _ = try chip.command(commands.setRxContinuous());
        self.must_listen = false;
    }

    pub fn send(self: *Traffic, chip: anytype, bytes: []const u8, now_ms: u64) !void {
        self.was_sent = false;
        // Listening is what the chip goes back to, whatever fails.
        self.must_listen = true;
        _ = try chip.command(commands.setStandby());
        // Section 15.1: bit 2 is clear at 500 kHz and set at every other bandwidth.
        const register = (try chip.command(commands.readRegister(modulation_register)))[4];
        _ = try chip.command(commands.writeRegister(modulation_register, if (self.settings.bandwidth_hz == 500_000) register & ~@as(u8, 4) else register | 4));
        var out: [2 + frame.max_packet]u8 = undefined;
        var in: [2 + frame.max_packet]u8 = undefined;
        out[0..2].* = .{ 0x0E, 0 };
        @memcpy(out[2..][0..bytes.len], bytes);
        try chip.transfer(out[0 .. 2 + bytes.len], in[0 .. 2 + bytes.len]);
        _ = try chip.command(commands.setPacketParams(self.settings, @intCast(bytes.len)));
        _ = try chip.command(commands.clearIrqStatus(irq.all));
        const lasts_ms: u32 = @intCast(self.settings.timeOnAirUs(bytes.len) / 1000 + 20);
        _ = try chip.command(commands.setTx(lasts_ms));
        self.sending_until_ms = now_ms + lasts_ms + 50;
    }

    /// Looks whether the packet is gone, and then listens again.
    fn finishSending(self: *Traffic, chip: anytype, now_ms: u64) !void {
        if (self.sending_until_ms) |until| {
            const answer = try ask(chip, commands.getIrqStatus());
            const flags = flagsOf(answer);
            if (flags & (irq.tx_done | irq.timeout) == 0) {
                // It rests only after it has raised one of the two.
                if (isStandby(answer[1])) return error.SettingsLost;
                if (now_ms < until) {
                    self.trouble = .{};
                    return;
                }
            }
            // Only the chip knows. Without its word the packet counts as lost.
            self.was_sent = flags & irq.tx_done != 0;
            self.sending_until_ms = null;
            self.must_listen = true;
        }
        // A chip that was reset meanwhile would listen too, on a frequency that nobody has chosen. After a reset it has another gain.
        if ((try chip.command(commands.readRegister(gain_register)))[4] != high_gain) return error.SettingsLost;
        try self.listen(chip);
        self.trouble = .{};
    }

    /// Whether a packet still goes out. When it is gone, the chip listens again.
    pub fn transmitting(self: *Traffic, chip: anytype, now_ms: u64) bool {
        if (self.trouble.isLasting() or (self.sending_until_ms == null and !self.must_listen)) return false;
        // Each try can take a tenth of a second, so there is one for each look.
        if (!self.trouble.hasFailedAt(now_ms)) self.finishSending(chip, now_ms) catch self.trouble.note(now_ms);
        return self.sending_until_ms != null and !self.trouble.isLasting();
    }

    /// Asks a chip that should be listening. One that rests was reset, such as by a cap that lost its power for a moment. It has
    /// lost its frequency and its power too, so it must not simply go on.
    fn listeningFlags(chip: anytype) !u16 {
        const answer = try ask(chip, commands.getIrqStatus());
        return if (isStandby(answer[1])) error.SettingsLost else flagsOf(answer);
    }

    /// Whether a packet comes in, or something else is loud on the channel. A chip that doesn't answer is an error, not a
    /// free channel. After a look that failed the channel isn't free either, until the next one works.
    pub fn channelBusy(self: *Traffic, chip: anytype, now_ms: u64) !bool {
        if (self.trouble.isLasting()) return error.RadioFailed;
        if (self.sending_until_ms != null or self.must_listen or self.trouble.isOpen()) return true;
        const flags = try listeningFlags(chip);
        if (flags & irq.rx_done == 0 and flags & (irq.preamble_detected | irq.header_valid) != 0) {
            const since = self.hearing_since_ms orelse now_ms;
            self.hearing_since_ms = since;
            if (now_ms - since < self.longestMs()) return true;
            // No packet takes that long, so it was noise.
            _ = try chip.command(commands.clearIrqStatus(irq.all));
        }
        self.hearing_since_ms = null;
        return try signalOf(chip) > busy_dbm;
    }

    /// The packet that has come in, if it is whole and undamaged.
    fn take(self: *Traffic, chip: anytype, buffer: *[frame.max_packet]u8) !?[]const u8 {
        const flags = try listeningFlags(chip);
        if (flags & irq.rx_done == 0) return null;
        self.hearing_since_ms = null;
        var length: u8 = 0;
        if (hasGoodPacket(flags)) {
            const info = try ask(chip, commands.getRxBufferStatus());
            if (info[2] <= frame.max_packet) length = info[2];
            if (length > 0) {
                var out: [3 + frame.max_packet]u8 = @splat(0);
                const header = commands.readBufferHeader(info[3]);
                @memcpy(out[0..3], header.slice());
                var in: [3 + frame.max_packet]u8 = undefined;
                try chip.transfer(out[0 .. 3 + length], in[0 .. 3 + length]);
                self.signal_dbm = if (ask(chip, commands.getPacketStatus())) |status| -@as(i16, status[4]) >> 1 else |_| null;
                @memcpy(buffer[0..length], in[3..][0..length]);
            }
        }
        // A packet counts only once its flag is gone. The next look would take it for another one otherwise, and in Public
        // nothing tells a copy from a second text with the same words. Until then it stays in the chip.
        _ = chip.command(commands.clearIrqStatus(irq.all)) catch try chip.command(commands.clearIrqStatus(irq.all));
        return if (length > 0) buffer[0..length] else null;
    }

    /// The next packet. A look that fails brings nothing, and the next one tries again. An error says that the chip has failed for too
    /// long, and has to be set up again.
    pub fn receive(self: *Traffic, chip: anytype, now_ms: u64, buffer: *[frame.max_packet]u8) error{RadioFailed}!?[]const u8 {
        if (self.transmitting(chip, now_ms)) return null;
        if (self.trouble.isLasting()) return error.RadioFailed;
        if (self.must_listen) return null;
        const heard = self.take(chip, buffer) catch {
            self.trouble.note(now_ms);
            return if (self.trouble.isLasting()) error.RadioFailed else null;
        };
        self.trouble = .{};
        return heard;
    }
};

/// The signal strength on the channel now, in dBm.
fn signalOf(chip: anytype) !i16 {
    return -@as(i16, (try ask(chip, commands.getRssiInst()))[2]) >> 1;
}

/// Registers as the chip has them after the setup, for `--check`: a chip that only seems to take commands has others.
pub const Registers = struct {
    sync_word: u8,
    has_high_gain: bool,
    has_clamp: bool,

    fn read(chip: anytype) !Registers {
        const first = (try chip.command(commands.readRegister(sync_register)))[4];
        const second = (try chip.command(commands.readRegister(sync_register + 1)))[4];
        return .{
            .sync_word = first & 0xF0 | second >> 4,
            .has_high_gain = (try chip.command(commands.readRegister(gain_register)))[4] == high_gain,
            .has_clamp = (try chip.command(commands.readRegister(clamp_register)))[4] & 0x1E == 0x1E,
        };
    }
};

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

/// What the cap needs while the app runs: 5 V, and pins 1 and 3 of the header as GPIO. The reset pin gets its direction back
/// when the cap has no power any more.
pub const need: []const kit.caps.Item = &.{ .header_pins, .reset_pin, .power };

/// Where the radio is wired.
pub const Wiring = struct {
    i2c: [:0]const u8 = "/dev/i2c-1",
    spi: [:0]const u8 = "/dev/spidev0.1",
    gpio_chip: [:0]const u8 = "/dev/gpiochip0",
    reset: u32 = 26,
    busy: u32 = 22,
};

/// The SPI clock. The radio is driven in SPI mode 0.
const spi_speed_hz = 2_000_000;

/// What the driver found, for the message when it doesn't open and for `--check`.
pub const Found = struct {
    /// GetStatus after the reset: 0x2X is an SX1262 in standby.
    status: u8 = 0,
    antenna: antenna.Switch = .{},
    /// GetDeviceErrors after the setup: 0 is well.
    errors: u16 = 0,
};

fn sleepUs(microseconds: u32) void {
    const time: std.os.linux.timespec = .{ .sec = 0, .nsec = @as(isize, microseconds) * 1000 };
    _ = std.os.linux.nanosleep(&time, null);
}

/// The expander on Linux's I2C.
const Expander = struct {
    fd: i32,

    const linux = std.os.linux;
    const set_address = 0x0703;

    /// A bus that hangs takes a second for each try.
    fn check(result: usize, wanted: usize) !void {
        if (linux.errno(result) == .TIMEDOUT) return error.BusHangs;
        if (result != wanted) return error.NoAnswer;
    }

    fn open(path: [:0]const u8) !Expander {
        const opened = linux.open(path, .{ .ACCMODE = .RDWR, .CLOEXEC = true }, 0);
        if (linux.errno(opened) != .SUCCESS) return error.NoBus;
        const fd: i32 = @intCast(opened);
        errdefer _ = linux.close(fd);
        if (linux.errno(linux.ioctl(fd, set_address, antenna.address)) != .SUCCESS) return error.NoBus;
        return .{ .fd = fd };
    }

    fn close(self: Expander) void {
        _ = linux.close(self.fd);
    }

    fn pause(_: Expander) void {
        sleepUs(50_000);
    }

    fn write(self: Expander, pair: [2]u8) !void {
        try check(linux.write(self.fd, &pair, 2), 2);
    }

    fn read(self: Expander, register: u8) !u8 {
        var byte = [_]u8{register};
        try check(linux.write(self.fd, &byte, 1), 1);
        try check(linux.read(self.fd, &byte, 1), 1);
        return byte[0];
    }
};

const LinuxDevice = struct {
    spi: kit.spi.Device,
    reset: i32,
    busy: i32,
    expander: Expander,
    antenna_switch: antenna.Switch = .{},
    traffic: Traffic = .{},

    const linux = std.os.linux;
    const IOCTL = linux.IOCTL;
    const gpio_input: u64 = 1 << 2;
    const gpio_output: u64 = 1 << 3;

    fn failed(result: usize) bool {
        return linux.errno(result) != .SUCCESS;
    }

    fn requestLine(chip: i32, offset: u32, flags: u64, name: []const u8) !i32 {
        var request: GpioLineRequest = .{ .config = .{ .flags = flags }, .num_lines = 1 };
        request.offsets[0] = offset;
        @memcpy(request.consumer[0..name.len], name);
        return switch (linux.errno(linux.ioctl(chip, IOCTL.IOWR(0xB4, 0x07, GpioLineRequest), @intFromPtr(&request)))) {
            .SUCCESS => request.fd,
            .BUSY => error.PinTaken,
            else => error.GpioUnavailable,
        };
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

    fn pulseReset(self: *const LinuxDevice) void {
        setLine(self.reset, false);
        sleepUs(20_000);
        setLine(self.reset, true);
        sleepUs(10_000);
    }

    /// Resets the chip and sets it up, also after something went wrong.
    fn begin(self: *LinuxDevice, plan: airtime.Plan, found: *Found) !void {
        self.pulseReset();
        found.status = (try self.command(commands.getStatus()))[1];
        if (!isStandby(found.status)) return error.NoRadio;
        try self.traffic.start(self, plan);
        const errors = try self.command(commands.getDeviceErrors());
        found.errors = (@as(u16, errors[2]) << 8) | errors[3];
    }

    /// The radio on `spi`, which stays the caller's when this fails.
    pub fn open(spi: kit.spi.Device, wiring: Wiring, plan: airtime.Plan, found: *Found) !LinuxDevice {
        const chip_result = linux.open(wiring.gpio_chip, .{ .ACCMODE = .RDWR, .CLOEXEC = true }, 0);
        if (failed(chip_result)) return error.GpioUnavailable;
        const chip: i32 = @intCast(chip_result);
        defer _ = linux.close(chip);
        const reset = try requestLine(chip, wiring.reset, gpio_output, "qubix-lora-reset");
        errdefer _ = linux.close(reset);
        const busy = try requestLine(chip, wiring.busy, gpio_input, "qubix-lora-busy");
        errdefer _ = linux.close(busy);
        // Without the bus nobody knows whether the cap has a switch, and which way it is set.
        const expander = try Expander.open(wiring.i2c);
        errdefer expander.close();

        var device: LinuxDevice = .{ .spi = spi, .reset = reset, .busy = busy, .expander = expander };
        device.spi.speed_hz = spi_speed_hz;
        try antenna.openWith(&device.antenna_switch, expander, &device, plan, found);
        return device;
    }

    pub fn signal(self: *const LinuxDevice) !i16 {
        return signalOf(self);
    }

    pub fn registers(self: *const LinuxDevice) !Registers {
        return .read(self);
    }

    /// GetStatus now: 0x5X or 0xDX is an SX1262 that listens.
    pub fn status(self: *const LinuxDevice) !u8 {
        return (try ask(self, commands.getStatus()))[1];
    }

    pub fn lastSignal(self: *const LinuxDevice) ?i16 {
        return self.traffic.signal_dbm;
    }

    /// Changes to another region, or between the public channel and the private ones.
    pub fn tune(self: *LinuxDevice, plan: airtime.Plan) !void {
        // A cap that lost its power for a moment has lost the switch with it.
        if (self.antenna_switch.is_there) try self.antenna_switch.turnOn(self.expander);
        try self.traffic.start(self, plan);
    }

    pub fn restart(self: *LinuxDevice, plan: airtime.Plan) !void {
        try self.antenna_switch.turnOn(self.expander);
        var found: Found = .{};
        try self.begin(plan, &found);
    }

    pub fn wasSent(self: *const LinuxDevice) bool {
        return self.traffic.was_sent;
    }

    /// Leaves the radio asleep. Linux keeps the reset pin driven, until the helper of the power puts it back.
    pub fn close(self: *LinuxDevice) void {
        // The chip must not send into a switch that is off.
        if (self.command(commands.setStandby())) |_| {
            _ = self.command(commands.setSleep()) catch {};
        } else |_| self.pulseReset();
        self.antenna_switch.putBack(self.expander);
        self.expander.close();
        self.spi.close();
        _ = linux.close(self.busy);
        _ = linux.close(self.reset);
    }

    pub fn transmitting(self: *LinuxDevice, now_ms: u64) bool {
        return self.traffic.transmitting(self, now_ms);
    }

    pub fn channelBusy(self: *LinuxDevice, now_ms: u64) !bool {
        return self.traffic.channelBusy(self, now_ms);
    }

    pub fn send(self: *LinuxDevice, bytes: []const u8, now_ms: u64) error{ Transmitting, RadioFailed }!void {
        if (self.transmitting(now_ms)) return error.Transmitting;
        self.traffic.send(self, bytes, now_ms) catch return error.RadioFailed;
    }

    pub fn receive(self: *LinuxDevice, now_ms: u64, buffer: *[frame.max_packet]u8) error{RadioFailed}!?[]const u8 {
        return self.traffic.receive(self, now_ms, buffer);
    }
};

/// On other systems there is no cap to talk to.
const NoDevice = struct {
    pub fn open(_: kit.spi.Device, _: Wiring, _: airtime.Plan, _: *Found) !NoDevice {
        return error.Unsupported;
    }

    pub fn signal(_: *const NoDevice) !i16 {
        return error.Unsupported;
    }

    pub fn registers(_: *const NoDevice) !Registers {
        return error.Unsupported;
    }

    pub fn status(_: *const NoDevice) !u8 {
        return error.Unsupported;
    }

    pub fn lastSignal(_: *const NoDevice) ?i16 {
        return null;
    }

    pub fn tune(_: *NoDevice, _: airtime.Plan) !void {
        return error.Unsupported;
    }

    pub fn restart(_: *NoDevice, _: airtime.Plan) !void {
        return error.Unsupported;
    }

    pub fn wasSent(_: *const NoDevice) bool {
        return false;
    }

    pub fn close(_: *NoDevice) void {}

    pub fn transmitting(_: *NoDevice, _: u64) bool {
        return false;
    }

    pub fn channelBusy(_: *NoDevice, _: u64) !bool {
        return error.Unsupported;
    }

    pub fn send(_: *NoDevice, _: []const u8, _: u64) error{ Transmitting, RadioFailed }!void {
        return error.RadioFailed;
    }

    pub fn receive(_: *NoDevice, _: u64, _: *[frame.max_packet]u8) error{RadioFailed}!?[]const u8 {
        return error.RadioFailed;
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
    try std.testing.expectEqualSlices(u8, &.{ 0x08, 0x02, 0x77, 0x02, 0x77, 0, 0, 0, 0 }, commands.setDioIrqParams(watched).slice());
    try std.testing.expectEqualSlices(u8, &.{ 0x8E, 22, 0x04 }, commands.setTxParams(22).slice());
    try std.testing.expectEqualSlices(u8, &.{ 0x83, 0x00, 0x19, 0x00 }, commands.setTx(100).slice());
}

test "the public channel has the mark and the slow settings of the official app" {
    try std.testing.expectEqualSlices(u8, &.{ 0x0D, 0x07, 0x40, 0x34, 0x44 }, commands.setSyncWord(0x34).slice());
    try std.testing.expectEqualSlices(u8, &.{ 0x0D, 0x07, 0x40, 0x14, 0x24 }, commands.setSyncWord(0x12).slice());
    var found: usize = 0;
    for (setupSequence(airtime.Region.north_america.plan(.lora, .public))) |step| for ([_][]const u8{
        &.{ 0x86, 0x39, 0x08, 0x00, 0x00 }, // 912.5 MHz
        &.{ 0x8B, 12, 0x04, 0x01, 1 },
        &.{ 0x8C, 0, 20, 0, 255, 1, 0 },
        &.{ 0x8E, 0xF8, 0x04 }, // -8 dBm
    }) |wanted| {
        found += @intFromBool(std.mem.eql(u8, wanted, step.slice()));
    };
    try std.testing.expectEqual(4, found);
}

test "the setup starts in standby and ends with the interrupts" {
    const steps = setupSequence(.{});
    try std.testing.expectEqual(0x80, steps[0].bytes[0]);
    try std.testing.expectEqual(0x08, steps[steps.len - 1].bytes[0]);
}

test "the crystal's error is cleared before the calibration, which would keep it" {
    const steps = setupSequence(.{});
    var order: [3]usize = undefined;
    for ([_]u8{ 0x97, 0x07, 0x89 }, &order) |opcode, *at| at.* = for (steps, 0..) |step, index| {
        if (step.bytes[0] == opcode) break index;
    } else return error.TestUnexpectedResult;
    try std.testing.expect(order[0] < order[1] and order[1] < order[2]);
}

/// Stands in for the I2C bus with the chip of the switch, as after a reset: every pin is an input in high impedance.
const FakeBus = struct {
    registers: [16]u8 = blk: {
        var registers: [16]u8 = @splat(0);
        registers[antenna.identity_register] = 0xA2;
        registers[0x07] = 0xFF;
        break :blk registers;
    },
    /// Nothing answers for so many tries, as before the chip has started.
    silent_for: usize = 0,
    is_silent: bool = false,
    hangs: bool = false,
    /// It fails at this access, counted from now.
    fails_in: ?usize = null,
    /// A register that can't be written, or that forgets what was written.
    refuses: ?u8 = null,
    forgets: ?u8 = null,
    written: [40][2]u8 = undefined,
    count: usize = 0,
    accesses: usize = 0,
    pauses: usize = 0,

    fn with(level: u8, direction: u8, high_impedance: u8) FakeBus {
        var bus: FakeBus = .{};
        bus.registers[0x05] = level;
        bus.registers[0x03] = direction;
        bus.registers[0x07] = high_impedance;
        return bus;
    }

    fn answer(self: *FakeBus) !void {
        self.accesses += 1;
        if (self.hangs) return error.BusHangs;
        if (self.is_silent or self.pauses < self.silent_for) return error.NoAnswer;
        if (self.fails_in) |*left| {
            if (left.* == 0) {
                self.fails_in = null;
                return error.NoAnswer;
            }
            left.* -= 1;
        }
    }

    fn read(self: *FakeBus, register: u8) !u8 {
        try self.answer();
        return self.registers[register];
    }

    fn write(self: *FakeBus, pair: [2]u8) !void {
        try self.answer();
        if (self.refuses == pair[0]) return error.NoAnswer;
        self.written[self.count] = pair;
        self.count += 1;
        if (self.forgets != pair[0]) self.registers[pair[0]] = pair[1];
    }

    fn pause(self: *FakeBus) void {
        self.pauses += 1;
    }

    fn expect(self: *const FakeBus, level: u8, direction: u8, high_impedance: u8) !void {
        try std.testing.expectEqual([3]u8{ level, direction, high_impedance }, [3]u8{ self.registers[0x05], self.registers[0x03], self.registers[0x07] });
    }
};

/// The part of the driver that comes after the switch.
const FakeRadio = struct {
    bus: *const FakeBus,
    failure: ?anyerror = null,
    starts: usize = 0,

    fn begin(self: *FakeRadio, _: airtime.Plan, _: *Found) !void {
        self.starts += 1;
        // The switch comes first, if there is one.
        if (self.bus.registers[antenna.identity_register] == 0xA2 and !self.bus.is_silent) {
            try std.testing.expect(antenna.isOn(.{ self.bus.registers[0x05], self.bus.registers[0x03], self.bus.registers[0x07] }));
        }
        if (self.failure) |failure| return failure;
    }
};

test "the antenna switch is turned on without a low level first, and the other pins stay as they are" {
    var bus: FakeBus = .with(0x80, 0x80, 0x7F);
    var radio: FakeRadio = .{ .bus = &bus };
    var one: antenna.Switch = .{};
    var found: Found = .{};
    try antenna.openWith(&one, &bus, &radio, .{}, &found);
    try std.testing.expectEqual(1, radio.starts);
    try std.testing.expectEqualSlices([2]u8, &.{ .{ 0x05, 0x81 }, .{ 0x03, 0x81 }, .{ 0x07, 0x7E } }, bus.written[0..bus.count]);
    try std.testing.expectEqual(antenna.State{ 0x81, 0x81, 0x7E }, found.antenna.now.?);
    try std.testing.expectEqual(antenna.State{ 0x80, 0x80, 0x7F }, found.antenna.before.?);
    // Another pin changes meanwhile, and the cap keeps its power for GPS. Only P0 goes back, and never drives its old level.
    bus.registers[0x05] |= 0x10;
    bus.count = 0;
    one.putBack(&bus);
    try std.testing.expectEqualSlices([2]u8, &.{ .{ 0x07, 0x7F }, .{ 0x03, 0x80 }, .{ 0x05, 0x90 } }, bus.written[0..bus.count]);
    one.putBack(&bus);
    try std.testing.expectEqual(3, bus.count);
    // The next program finds the same as this one.
    var next: antenna.Switch = .{};
    try antenna.openWith(&next, &bus, &radio, .{}, &found);
    try std.testing.expectEqual(antenna.State{ 0x90, 0x80, 0x7F }, next.before.?);
}

test "a switch that a crashed program left on works, and stays on" {
    var bus: FakeBus = .with(0x01, 0x01, 0xFE);
    var radio: FakeRadio = .{ .bus = &bus };
    var one: antenna.Switch = .{};
    var found: Found = .{};
    try antenna.openWith(&one, &bus, &radio, .{}, &found);
    one.putBack(&bus);
    try std.testing.expectEqual(0, bus.count);
    try bus.expect(0x01, 0x01, 0xFE);
}

test "the older cap has no switch, and its radio works all the same" {
    for ([_]?u8{ null, 0x00, 0xFF }) |identity| {
        var bus: FakeBus = .{ .is_silent = identity == null };
        bus.registers[antenna.identity_register] = identity orelse 0;
        var radio: FakeRadio = .{ .bus = &bus };
        var one: antenna.Switch = .{};
        var found: Found = .{};
        try antenna.openWith(&one, &bus, &radio, .{}, &found);
        try std.testing.expect(radio.starts == 1 and !found.antenna.is_there and bus.pauses == antenna.attempts);
        one.putBack(&bus);
        try std.testing.expectEqual(0, bus.count);
    }
}

test "a switch that starts late, or misses one access, is on in the end, and goes back to what it was at first" {
    var late: FakeBus = .{ .silent_for = 6 };
    var radio: FakeRadio = .{ .bus = &late };
    var one: antenna.Switch = .{};
    var found: Found = .{};
    try antenna.openWith(&one, &late, &radio, .{}, &found);
    try late.expect(0x01, 0x01, 0xFE);
    // Who it is, the three registers, their three changes, and the three once more.
    for (0..10) |step| {
        var bus: FakeBus = .with(0x80, 0x80, 0x7F);
        bus.fails_in = step;
        radio = .{ .bus = &bus };
        one = .{};
        try antenna.openWith(&one, &bus, &radio, .{}, &found);
        try std.testing.expectEqual(1, bus.pauses);
        try bus.expect(0x81, 0x81, 0x7E);
        one.putBack(&bus);
        try bus.expect(0x80, 0x80, 0x7F);
        // One miss while it goes back doesn't matter either.
        bus.fails_in = null;
        try antenna.openWith(&one, &bus, &radio, .{}, &found);
        bus.fails_in = step % 6;
        one.putBack(&bus);
        try bus.expect(0x80, 0x80, 0x7F);
    }
}

test "a switch that is there but doesn't turn on stops the start, and is as it was" {
    for ([_]u8{ 0x05, 0x03, 0x07 }) |register| for ([_]bool{ true, false }) |refuses| {
        var bus: FakeBus = .with(0x80, 0x80, 0x7F);
        if (refuses) bus.refuses = register else bus.forgets = register;
        var radio: FakeRadio = .{ .bus = &bus };
        var one: antenna.Switch = .{};
        var found: Found = .{};
        try std.testing.expectError(error.AntennaSwitch, antenna.openWith(&one, &bus, &radio, .{}, &found));
        try std.testing.expect(radio.starts == 0 and found.antenna.is_there and bus.pauses == antenna.attempts);
        try bus.expect(0x80, 0x80, 0x7F);
    };
    // It says what it is, and then nothing more. That isn't the older cap.
    var bus: FakeBus = .{};
    var one: antenna.Switch = .{};
    try std.testing.expect(try one.tryOnce(&bus));
    bus.is_silent = true;
    try std.testing.expectError(error.AntennaSwitch, one.turnOn(&bus));
}

test "when the radio doesn't start the switch goes back too" {
    var bus: FakeBus = .with(0x00, 0x00, 0xFF);
    var radio: FakeRadio = .{ .bus = &bus, .failure = error.NoRadio };
    var one: antenna.Switch = .{};
    var found: Found = .{};
    try std.testing.expectError(error.NoRadio, antenna.openWith(&one, &bus, &radio, .{}, &found));
    try std.testing.expect(radio.starts == 1 and found.antenna.is_there);
    try bus.expect(0x00, 0x00, 0xFF);
}

test "a cap without power doesn't hold up the end, and a restart turns the switch on again" {
    for ([_]bool{ false, true }) |hangs| {
        var bus: FakeBus = .{};
        var one: antenna.Switch = .{};
        try one.turnOn(&bus);
        bus.accesses = 0;
        if (hangs) bus.hangs = true else bus.is_silent = true;
        one.putBack(&bus);
        try std.testing.expectEqual(@as(usize, if (hangs) 1 else 2), bus.accesses);
        try std.testing.expectEqual(0, bus.pauses);
    }
    var bus: FakeBus = .with(0x80, 0x80, 0x7F);
    var one: antenna.Switch = .{};
    try one.turnOn(&bus);
    // The power was off for a moment, and the chip has forgotten everything.
    bus = .{};
    try one.turnOn(&bus);
    try bus.expect(0x01, 0x01, 0xFE);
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

/// A made-up chip that keeps what the datasheet says a command changes.
const FakeChip = struct {
    mode: enum { standby, listening, sending } = .standby,
    flags: u16 = 0,
    buffer: [256]u8 = @splat(0),
    payload: u8 = 0,
    /// Those with an address in `known`, as after a reset.
    registers: [known.len]u8 = after_reset,
    signal_dbm: i16 = -110,
    received: u8 = 0,
    is_broken: bool = false,
    /// It fails at this command, counted from now.
    fails_in: ?usize = null,
    /// It fails after it has done what it was told.
    fails_late: bool = false,
    /// The command that never works.
    refuses: ?u8 = null,
    /// Nobody is there, and the line stays at this level.
    line: ?u8 = null,
    /// How many commands it got.
    count: usize = 0,
    sent: usize = 0,

    const after_reset = [known.len]u8{ 0x04, 0x00, 0x94, 0x14, 0x24 };

    const known = [_]u16{ modulation_register, clamp_register, gain_register, sync_register, sync_register + 1 };

    fn register(self: *FakeChip, high: u8, low: u8) *u8 {
        return &self.registers[std.mem.indexOfScalar(u16, &known, @as(u16, high) << 8 | low).?];
    }

    /// The cap had no power for a moment.
    fn reset(self: *FakeChip) void {
        self.mode = .standby;
        self.flags = 0;
        self.registers = after_reset;
    }

    fn fails(self: *FakeChip, opcode: u8) bool {
        self.count += 1;
        if (self.is_broken or self.refuses == opcode) return true;
        if (self.fails_in) |*left| {
            if (left.* == 0) {
                self.fails_in = null;
                return true;
            }
            left.* -= 1;
        }
        return false;
    }

    fn command(self: *FakeChip, asked: Command) ![16]u8 {
        const has_failed = self.fails(asked.bytes[0]);
        if (has_failed and !self.fails_late) return error.SpiFailed;
        if (self.line) |level| return @splat(level);
        const answer = self.obey(asked);
        return if (has_failed) error.SpiFailed else answer;
    }

    fn obey(self: *FakeChip, asked: Command) [16]u8 {
        var answer: [16]u8 = @splat(0);
        answer[1] = switch (self.mode) {
            .standby => 0x22,
            .listening => 0x52,
            .sending => 0x62,
        };
        const bytes = asked.slice();
        switch (bytes[0]) {
            0x80 => self.mode = .standby,
            0x82 => self.mode = .listening,
            0x83 => {
                self.mode = .sending;
                self.sent += 1;
            },
            0x8C => self.payload = bytes[4],
            0x02 => self.flags &= ~((@as(u16, bytes[1]) << 8) | bytes[2]),
            0x12 => answer[2..4].* = .{ @truncate(self.flags >> 8), @truncate(self.flags) },
            0x13 => answer[2..4].* = .{ self.received, 0 },
            0x14 => answer[2..5].* = .{ 0xFF, 0x00, @intCast(-self.signal_dbm * 2) },
            0x15 => answer[2] = @intCast(-self.signal_dbm * 2),
            0x1D => answer[4] = self.register(bytes[1], bytes[2]).*,
            0x0D => for (bytes[3..], 0..) |byte, index| {
                self.register(bytes[1], bytes[2] + @as(u8, @intCast(index))).* = byte;
            },
            else => {},
        }
        return answer;
    }

    fn transfer(self: *FakeChip, out: []const u8, in: []u8) !void {
        if (self.fails(out[0])) return error.SpiFailed;
        switch (out[0]) {
            0x0E => @memcpy(self.buffer[out[1]..][0 .. out.len - 2], out[2..]),
            0x1E => @memcpy(in[3..], self.buffer[out[1]..][0 .. in.len - 3]),
            else => return error.TestUnexpectedResult,
        }
    }

    fn hear(self: *FakeChip, bytes: []const u8) void {
        @memcpy(self.buffer[0..bytes.len], bytes);
        self.received = @intCast(bytes.len);
        self.flags |= irq.rx_done;
    }
};

test "a packet goes out, and the radio listens again when it is gone" {
    for ([_]airtime.Region{ .north_america, .europe }) |region| {
        var chip: FakeChip = .{};
        var traffic: Traffic = .{};
        try traffic.start(&chip, region.plan(.lora, .private));
        try std.testing.expectEqual(.listening, chip.mode);
        try std.testing.expectEqual(0x1E, chip.registers[1]);
        try traffic.send(&chip, "Got it", 1000);
        try std.testing.expectEqual(.sending, chip.mode);
        try std.testing.expectEqual(6, chip.payload);
        try std.testing.expectEqualStrings("Got it", chip.buffer[0..6]);
        try std.testing.expectEqual(@as(u8, if (region == .north_america) 0 else 4), chip.registers[0]);
        var buffer: [frame.max_packet]u8 = undefined;
        try std.testing.expectEqual(null, try traffic.receive(&chip, 1005, &buffer));
        try std.testing.expect(traffic.transmitting(&chip, 1005) and try traffic.channelBusy(&chip, 1005));
        chip.flags |= irq.tx_done;
        try std.testing.expect(!traffic.transmitting(&chip, 1020) and traffic.was_sent);
        try std.testing.expectEqual(.listening, chip.mode);
        try std.testing.expectEqual(255, chip.payload);
        chip.hear("Thanks");
        try std.testing.expectEqualStrings("Thanks", (try traffic.receive(&chip, 1050, &buffer)).?);
        try std.testing.expectEqual(-110, traffic.signal_dbm);
        try std.testing.expectEqual(null, try traffic.receive(&chip, 1060, &buffer));
    }
}

test "the registers that are read back are those of the plan, and a chip that took nothing has others" {
    for ([_]airtime.Use{ .public, .private }, [_]u8{ 0x34, 0x12 }) |use, word| {
        var chip: FakeChip = .{};
        try std.testing.expect(!std.meta.eql(Registers{ .sync_word = word, .has_high_gain = true, .has_clamp = true }, try Registers.read(&chip)));
        var traffic: Traffic = .{};
        try traffic.start(&chip, airtime.Region.europe.plan(.lora, use));
        try std.testing.expectEqual(Registers{ .sync_word = word, .has_high_gain = true, .has_clamp = true }, try Registers.read(&chip));
    }
}

test "a chip that never says that it has sent doesn't stop the radio" {
    var chip: FakeChip = .{};
    var traffic: Traffic = .{};
    try traffic.start(&chip, .{});
    try traffic.send(&chip, "Got it", 0);
    try std.testing.expect(traffic.transmitting(&chip, 50));
    try std.testing.expect(!traffic.transmitting(&chip, 1000) and !traffic.was_sent);
    try std.testing.expectEqual(.listening, chip.mode);
    // It gives up by itself.
    try traffic.send(&chip, "Got it", 0);
    chip.flags |= irq.timeout;
    try std.testing.expect(!traffic.transmitting(&chip, 10) and !traffic.was_sent);
    // The cap fails for a moment while a packet goes out.
    chip.is_broken = true;
    try std.testing.expectError(error.SpiFailed, traffic.send(&chip, "Got it", 1000));
    chip.is_broken = false;
    chip.mode = .standby;
    try std.testing.expect(!traffic.transmitting(&chip, 1010));
    try std.testing.expectEqual(.listening, chip.mode);
}

/// How many packets with these words come out at a look every 50 ms.
fn countHeard(traffic: *Traffic, chip: *FakeChip, now: *u64, words: []const u8) !usize {
    var buffer: [frame.max_packet]u8 = undefined;
    var count: usize = 0;
    for (0..5) |_| {
        now.* += 50;
        const bytes = try traffic.receive(chip, now.*, &buffer) orelse continue;
        try std.testing.expectEqualStrings(words, bytes);
        count += 1;
    }
    return count;
}

test "whichever command fails, a packet is heard once, and an equal one after it once more" {
    // The flags, where it is, the packet, its signal, and the flags again.
    for (0..6) |step| for ([_]bool{ false, true }) |fails_late| {
        var chip: FakeChip = .{ .fails_late = fails_late };
        var traffic: Traffic = .{};
        try traffic.start(&chip, .{});
        var now: u64 = 0;
        chip.hear("Hello");
        chip.fails_in = step;
        try std.testing.expectEqual(1, try countHeard(&traffic, &chip, &now, "Hello"));
        chip.fails_in = null;
        chip.hear("Hello");
        try std.testing.expectEqual(1, try countHeard(&traffic, &chip, &now, "Hello"));
        try std.testing.expect(!try traffic.channelBusy(&chip, now));
    };
}

test "a flag that can't be cleared brings its packet once it can, and ends as a fault when it never can" {
    var chip: FakeChip = .{};
    var traffic: Traffic = .{};
    try traffic.start(&chip, .{});
    var now: u64 = 0;
    chip.hear("Hello");
    chip.refuses = 0x02;
    try std.testing.expectEqual(0, try countHeard(&traffic, &chip, &now, ""));
    // Nothing is sent meanwhile.
    try std.testing.expect(try traffic.channelBusy(&chip, now));
    chip.refuses = null;
    try std.testing.expectEqual(1, try countHeard(&traffic, &chip, &now, "Hello"));
    chip.hear("Hello");
    chip.refuses = 0x02;
    for (0..4) |_| try std.testing.expectEqual(0, try countHeard(&traffic, &chip, &now, ""));
    try std.testing.expectError(error.RadioFailed, countHeard(&traffic, &chip, &now, ""));
}

const Fault = enum { broken, low, high, reset };

fn breakDown(chip: *FakeChip, fault: Fault) void {
    switch (fault) {
        .broken => chip.is_broken = true,
        .low => chip.line = 0x00,
        .high => chip.line = 0xFF,
        .reset => chip.reset(),
    }
}

/// The fault shows within a bit more than a second. Until then the channel is never free, and after it nothing touches the chip
/// until it is set up anew.
fn expectFault(traffic: *Traffic, chip: *FakeChip, start_ms: u64) !void {
    var buffer: [frame.max_packet]u8 = undefined;
    var now = start_ms;
    while (true) : (now += 50) {
        try std.testing.expect(now <= start_ms + 1100);
        const count = chip.count;
        if (traffic.receive(chip, now, &buffer)) |heard| try std.testing.expectEqual(null, heard) else |_| break;
        _ = traffic.transmitting(chip, now);
        try std.testing.expect(try traffic.channelBusy(chip, now));
        try std.testing.expect(chip.count - count <= 3);
    }
    const count = chip.count;
    // Also when the chip is back.
    chip.is_broken = false;
    chip.line = null;
    try std.testing.expect(!traffic.transmitting(chip, now + 50));
    try std.testing.expectError(error.RadioFailed, traffic.receive(chip, now + 50, &buffer));
    try std.testing.expectError(error.RadioFailed, traffic.channelBusy(chip, now + 50));
    try std.testing.expectEqual(count, chip.count);
    try traffic.start(chip, .{});
    chip.hear("Hello");
    try std.testing.expectEqualStrings("Hello", (try traffic.receive(chip, now + 100, &buffer)).?);
    try std.testing.expect(!try traffic.channelBusy(chip, now + 100));
}

test "a chip that goes on failing is a fault, while it listens and after it has sent" {
    for (std.enums.values(Fault)) |fault| {
        errdefer std.debug.print("{t}\n", .{fault});
        var chip: FakeChip = .{};
        var traffic: Traffic = .{};
        try traffic.start(&chip, .{});
        breakDown(&chip, fault);
        try expectFault(&traffic, &chip, 0);
        // While the packet goes out, and only when it is gone.
        for ([_]u64{ 10, 500 }) |later_ms| {
            try traffic.send(&chip, "Got it", 1000);
            breakDown(&chip, fault);
            try expectFault(&traffic, &chip, 1000 + later_ms);
            try std.testing.expect(!traffic.was_sent);
        }
        // The packet is gone, but the chip doesn't take the way back to listening.
        try traffic.send(&chip, "Got it", 1000);
        chip.flags |= irq.tx_done;
        chip.refuses = 0x82;
        var buffer: [frame.max_packet]u8 = undefined;
        try std.testing.expectEqual(null, try traffic.receive(&chip, 1050, &buffer));
        try std.testing.expect(traffic.was_sent and !traffic.transmitting(&chip, 1050) and try traffic.channelBusy(&chip, 1050));
        chip.refuses = null;
        breakDown(&chip, fault);
        try expectFault(&traffic, &chip, 1100);
    }
}

test "one failure after a packet has gone out doesn't matter" {
    // The flags, the gain, and the way to listening.
    for (0..5) |step| {
        var chip: FakeChip = .{};
        var traffic: Traffic = .{};
        try traffic.start(&chip, .{});
        try traffic.send(&chip, "Got it", 0);
        chip.flags |= irq.tx_done;
        chip.fails_in = step;
        var now: u64 = 0;
        try std.testing.expectEqual(0, try countHeard(&traffic, &chip, &now, ""));
        try std.testing.expect(chip.fails_in == null and traffic.was_sent and !traffic.transmitting(&chip, now));
        try std.testing.expect(!try traffic.channelBusy(&chip, now));
        chip.hear("Thanks");
        try std.testing.expectEqual(1, try countHeard(&traffic, &chip, &now, "Thanks"));
    }
}

test "the channel is busy while a packet comes in or something is loud" {
    var chip: FakeChip = .{};
    var traffic: Traffic = .{};
    try traffic.start(&chip, .{});
    try std.testing.expect(!try traffic.channelBusy(&chip, 0));
    chip.signal_dbm = -60;
    try std.testing.expect(try traffic.channelBusy(&chip, 0));
    chip.signal_dbm = -110;
    chip.flags = irq.preamble_detected;
    try std.testing.expect(try traffic.channelBusy(&chip, 10));
    // Noise that looked like the start of a packet.
    try std.testing.expect(!try traffic.channelBusy(&chip, 10 + traffic.longestMs()));
    try std.testing.expectEqual(0, chip.flags);
    // Not a free channel, whichever of its two questions the chip doesn't answer.
    for (0..2) |step| {
        chip.fails_in = step;
        try std.testing.expectError(error.SpiFailed, traffic.channelBusy(&chip, 2000));
    }
}

test "a setup that fails at any step is an error, and leaves the chip in standby" {
    const plan = airtime.Region.europe.plan(.lora, .public);
    var steps: usize = 0;
    while (true) : (steps += 1) {
        var chip: FakeChip = .{ .mode = .listening, .fails_in = steps };
        var traffic: Traffic = .{};
        traffic.start(&chip, plan) catch {
            try std.testing.expectEqual(.standby, chip.mode);
            continue;
        };
        break;
    }
    // The sequence, the clamp, the gain and the way to listening.
    try std.testing.expectEqual(setupSequence(plan).len + 2 + 1 + 3, steps);
}
