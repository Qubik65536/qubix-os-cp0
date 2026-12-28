//! The CC1101 radio on the CC1101 cap, which sends and receives packets as the official Sub-GHz chat does.
//!
//! UNTESTED with a cap. The settings are those of the official app, and the commands follow the CC1101 datasheet. The
//! tests stand in for the chip. The radio is on SPI0 with chip select 1 (/dev/spidev0.1). The antenna goes through
//! the filter of a band, chosen by two switches: RF_SW0 is GPIO14, which is high for every band here, and RF_SW1 is
//! the chip's own pin GDO2, low at 433 MHz and high at 868 and 915 MHz.
//!
//! It listens all the time, except while it sends. Its memory holds 64 bytes, which is one packet, so the app looks
//! more often while something comes in. A longer packet goes out in parts: see parts.zig.
//!
//! A look that fails is tried again at the next one, as in sx1262.zig.
//!
//! `Traffic` sends and receives with any chip that has `exchange`, so the tests run it with a made-up one.

const builtin = @import("builtin");
const std = @import("std");
const kit = @import("kit");
const airtime = @import("airtime.zig");
const frame = @import("frame.zig");
const parts = @import("parts.zig");
const Trouble = @import("trouble.zig").Trouble;

/// What the cap needs while the app runs. Pin 1 of the header, POWER_EN, turns on the 3.3 V of its chips. GPIO14 is
/// also the serial port's TXD, which gets its pin back at the end.
pub const need: []const kit.caps.Item = &.{
    .header_pins,
    .{ .pin = .{ .number = "26", .state = "op dh" } },
    .{ .pin = .{ .number = "14", .state = "op dh" } },
    .power,
};
const speed_hz = 1_000_000;
const crystal_hz = 26_000_000;

/// The command strobes of the datasheet.
const Strobe = enum(u8) {
    reset = 0x30,
    receive = 0x34,
    transmit = 0x35,
    idle = 0x36,
    power_down = 0x39,
    flush_receive = 0x3A,
    flush_transmit = 0x3B,
};

/// The first byte of an access: bit 7 reads, bit 6 is a burst, and status registers are read as bursts.
const read_flag = 0x80;
const burst_flag = 0x40;

const register = struct {
    const gdo2 = 0x00;
    const sync = 0x04;
    const frequency = 0x0D;
    const part = 0x30;
    const version = 0x31;
    const rssi = 0x34;
    const state = 0x35;
    const receive_bytes = 0x3B;
    const power = 0x3E;
    const fifo = 0x3F;
};

/// The bytes that each of its two memories holds.
const memory_size = 64;

/// The states of the chip that matter here, from its register MARCSTATE.
const state_idle = 0x01;
const state_receive = 0x0D;
/// The first half of the mark at the start of each packet. After a reset the chip has another one.
const sync_mark = 0x12;

/// What differs from the chip's own values after a reset.
const settings = [_][2]u8{
    .{ 0x02, 0x2E }, // IOCFG0: GDO0 does nothing
    .{ register.sync, sync_mark }, // SYNC1 and SYNC0: the mark at the start of each packet, which the official app has too
    .{ 0x05, 0xAD },
    .{ 0x06, parts.max_size }, // PKTLEN: the longest packet
    .{ 0x07, 0x64 }, // PKTCTRL1: needs 12 good bits of preamble, and adds the signal and the check to a packet
    .{ 0x08, 0x05 }, // PKTCTRL0: the length comes first, and a checksum last
    .{ 0x13, 0x42 }, // MDMCFG1: 8 bytes of preamble. The official app sends 2, and a longer one is easier to hear
    .{ 0x17, 0x3C }, // MCSM1: goes on listening after a packet, and is idle after sending one
    .{ 0x18, 0x14 }, // MCSM0: calibrates each time it leaves idle
};

const texts_settings = [_][2]u8{
    .{ 0x10, 0xD6 }, // MDMCFG4: hears 81 kHz. The official app has 58, which leaves little room for crystals that are off
    .{ 0x11, 0x83 }, // MDMCFG3: 2.4 kbit/s
    .{ 0x12, 0x02 }, // MDMCFG2: 2-FSK, and all 16 bits of the mark have to be right
    .{ 0x15, 0x40 }, // DEVIATN: 25.4 kHz to each side
};

/// For speech: what TI's SmartRF Studio 7 sets for 38.4 kbit/s and the best sensitivity, but with the mark of the texts.
/// TI has it for 868 MHz. Its datasheet has the same deviation, filter and sensitivity at 433 MHz.
const speech_settings = [_][2]u8{
    .{ 0x03, 0x47 }, // FIFOTHR: for the filter below 325 kHz
    .{ 0x0B, 0x06 }, // FSCTRL1
    .{ 0x10, 0xCA }, // MDMCFG4: hears 100 kHz
    .{ 0x11, 0x83 }, // MDMCFG3: 38.4 kbit/s
    .{ 0x12, 0x12 }, // MDMCFG2: GFSK
    .{ 0x15, 0x35 }, // DEVIATN: 20.6 kHz to each side
    .{ 0x19, 0x16 }, // FOCCFG: follows a crystal that is off
    .{ 0x1A, 0x6C }, // BSCFG
    .{ 0x1B, 0x43 }, // AGCCTRL2 to AGCCTRL0
    .{ 0x1C, 0x40 },
    .{ 0x1D, 0x91 },
    .{ 0x21, 0x56 }, // FREND1
    .{ 0x23, 0xE9 }, // FSCAL3 to FSCAL0
    .{ 0x24, 0x2A },
    .{ 0x25, 0x00 },
    .{ 0x26, 0x1F },
    .{ 0x2C, 0x81 }, // TEST2 to TEST0
    .{ 0x2D, 0x35 },
    .{ 0x2E, 0x09 },
};

/// For speech in North America: 100 kbit/s in a signal that is wide enough to be strong. TI's design note DN006 has the rate, the
/// deviation and the filter, and says to take the rest from its settings for 250 kbit/s.
const wide_speech_settings = [_][2]u8{
    .{ 0x03, 0x07 }, // FIFOTHR
    .{ 0x0B, 0x0C }, // FSCTRL1
    .{ 0x10, 0x2B }, // MDMCFG4: hears 541 kHz
    .{ 0x11, 0xF8 }, // MDMCFG3: 100 kbit/s
    .{ 0x12, 0x02 }, // MDMCFG2: 2-FSK
    .{ 0x15, 0x66 }, // DEVIATN: 177.7 kHz to each side
    .{ 0x19, 0x1D }, // FOCCFG
    .{ 0x1A, 0x1C }, // BSCFG
    .{ 0x1B, 0xC7 }, // AGCCTRL2 to AGCCTRL0
    .{ 0x1C, 0x00 },
    .{ 0x1D, 0xB0 },
    .{ 0x21, 0xB6 }, // FREND1
    .{ 0x23, 0xEA }, // FSCAL3 to FSCAL0
    .{ 0x24, 0x2A },
    .{ 0x25, 0x00 },
    .{ 0x26, 0x1F },
    .{ 0x2C, 0x88 }, // TEST2 to TEST0
    .{ 0x2D, 0x31 },
    .{ 0x2E, 0x09 },
};

/// What a speed needs besides `settings`.
fn settingsOf(speed: airtime.Fsk.Speed) []const [2]u8 {
    return switch (speed) {
        .texts => &texts_settings,
        .speech => &speech_settings,
        .wide_speech => &wide_speech_settings,
    };
}

/// The strongest signal on the channel that isn't someone else's, in dBm.
const busy_dbm = -80;
const rssi_offset = 74;
/// No packet takes longer to come in: 61 bytes with everything around them.
const longest_ms = 400;
/// Between two parts, so that the other side has read the first.
const between_parts_ms = 40;

fn frequencyWord(hz: u32) u24 {
    return @intCast((@as(u64, hz) * 65536 + crystal_hz / 2) / crystal_hz);
}

/// A step of the chip's power: its value for the power table, and what TI measured with that.
const Step = struct { value: u8, dbm: f64 };

/// The strongest step that a region allows, from TI's design note DN013 (tables 2 and 4). It advises against 0x61 to 0x6F.
/// limits.zig checks them. A power that isn't there gets the weakest of them.
fn stepOf(power_dbm: i8) Step {
    return switch (power_dbm) {
        9 => .{ .value = 0xC0, .dbm = 9.4 }, // At 915 MHz. It is the strongest there is.
        8 => .{ .value = 0xC6, .dbm = 7.8 }, // At 433 MHz.
        6 => .{ .value = 0xCB, .dbm = 6.1 }, // At 433 MHz.
        else => .{ .value = 0x36, .dbm = -7.9 }, // At 915 MHz.
    };
}

/// What the chip really sends with for a plan, before the antenna.
pub fn powerOf(plan: airtime.Plan) f64 {
    return stepOf(plan.power_dbm).dbm;
}

fn dbmOf(raw: u8) i16 {
    return @divFloor(@as(i16, @as(i8, @bitCast(raw))), 2) - rssi_offset;
}

/// Sending and receiving over a chip that has `exchange(bytes) !void`, which puts the answer in place of the bytes.
pub const Traffic = struct {
    plan: airtime.Plan,
    /// The packet that goes out, and the next part of it. One that isn't in parts has `is_whole`.
    outgoing: [frame.max_packet]u8 = undefined,
    outgoing_len: usize = 0,
    is_whole: bool = false,
    next_part: usize = 0,
    id: u8 = 0,
    /// The part that is on the air is gone then.
    sending_until_ms: ?u64 = null,
    /// The chip has to be told to listen before anything that it says counts.
    must_listen: bool = false,
    trouble: Trouble = .{},
    /// The length of the packet that comes in, and since when.
    coming: ?u8 = null,
    coming_since_ms: u64 = 0,
    /// The chip went back to idle after every part of the last packet.
    was_sent: bool = false,
    /// How strong the last packet came in, in dBm. Of one in parts it is the last part.
    signal_dbm: ?i16 = null,
    collector: parts.Collector = .{},

    fn strobe(chip: anytype, command: Strobe) !void {
        var bytes = [_]u8{@backingInt(command)};
        try chip.exchange(&bytes);
    }

    fn write(chip: anytype, address: u8, values: []const u8) !void {
        var bytes: [1 + 64]u8 = undefined;
        bytes[0] = address | @as(u8, if (values.len > 1) burst_flag else 0);
        @memcpy(bytes[1..][0..values.len], values);
        try chip.exchange(bytes[0 .. 1 + values.len]);
    }

    fn status(chip: anytype, address: u8) !u8 {
        var bytes = [_]u8{ address | read_flag | burst_flag, 0 };
        try chip.exchange(&bytes);
        return bytes[1];
    }

    /// What the chip does. Without a chip the line stays at one level, so all bits are the same, and that is no state.
    fn stateOf(chip: anytype) !u8 {
        const state = try status(chip, register.state);
        return if (state == 0x00 or state == 0xFF) error.NoAnswer else state & 0x1F;
    }

    /// A chip that was reset, such as by a cap that lost its power for a moment, has lost its frequency and its power too. So it must
    /// not simply go on.
    fn expectSettings(chip: anytype) !void {
        if (try status(chip, register.sync) != sync_mark) return error.SettingsLost;
    }

    /// Reads from the memory, which takes the bytes out of it.
    fn takeBytes(self: *Traffic, chip: anytype, bytes: []u8, available: u8) !void {
        chip.exchange(bytes) catch |err| {
            // Nobody knows how many are gone. If one is, the rest would be read in the wrong places.
            const left = waiting(chip) catch null;
            if (left == null or left.? < available) self.must_listen = true;
            return err;
        };
    }

    /// How many bytes came in. While one arrives the answer can be wrong, says the chip's errata (SWRZ020), so two answers in a row have
    /// to agree. Without that nothing may be read yet, and the look counts as failed. Null when there were more than the memory holds:
    /// the chip has a flag for it, but may also say 65 without the flag.
    fn waiting(chip: anytype) !?u8 {
        var last = try status(chip, register.receive_bytes);
        for (0..8) |_| {
            const again = try status(chip, register.receive_bytes);
            if (again == last) return if (last > memory_size) null else last;
            last = again;
        }
        return error.Unsettled;
    }

    /// Expects a chip that was reset, since each speed writes only what it needs. That is for `Device`, which knows how long to wait.
    pub fn start(self: *Traffic, chip: anytype) !void {
        // It must not go on with some of the settings.
        errdefer strobe(chip, .idle) catch {};
        try strobe(chip, .idle);
        for ([_][]const [2]u8{ &settings, settingsOf(self.plan.modem.sub_ghz.speed) }) |list| for (list) |setting| try write(chip, setting[0], &.{setting[1]});
        try write(chip, register.gdo2, &.{if (self.plan.frequency_hz < 650_000_000) 0x2F else 0x6F});
        const word = frequencyWord(self.plan.frequency_hz);
        try write(chip, register.frequency, &.{ @truncate(word >> 16), @truncate(word >> 8), @truncate(word) });
        try write(chip, register.power, &.{stepOf(self.plan.power_dbm).value});
        try self.listen(chip);
    }

    fn listen(self: *Traffic, chip: anytype) !void {
        self.sending_until_ms = null;
        self.coming = null;
        self.must_listen = true;
        try strobe(chip, .idle);
        try strobe(chip, .flush_receive);
        try strobe(chip, .receive);
        self.must_listen = false;
    }

    /// Puts a part on the air. Its time is longer than the part needs, so the chip is done when it has passed.
    fn sendPart(self: *Traffic, chip: anytype, bytes: []const u8, now_ms: u64) !void {
        // Listening is what the chip goes back to, whatever fails.
        self.sending_until_ms = null;
        self.must_listen = true;
        var content: [1 + parts.max_size]u8 = undefined;
        content[0] = @intCast(bytes.len);
        @memcpy(content[1..][0..bytes.len], bytes);
        try strobe(chip, .idle);
        try strobe(chip, .flush_transmit);
        try write(chip, register.fifo, content[0 .. 1 + bytes.len]);
        try strobe(chip, .transmit);
        self.sending_until_ms = now_ms + self.plan.modem.timeOnAirUs(bytes.len) / 1000 + 5;
    }

    pub fn send(self: *Traffic, chip: anytype, bytes: []const u8, now_ms: u64) !void {
        self.is_whole = bytes.len <= parts.max_size and !@import("channel.zig").isLocked(bytes);
        self.outgoing_len = bytes.len;
        @memcpy(self.outgoing[0..bytes.len], bytes);
        self.id +%= 1;
        self.next_part = 1;
        self.was_sent = false;
        self.coming = null;
        var buffer: [parts.max_size]u8 = undefined;
        try self.sendPart(chip, if (self.is_whole) bytes else parts.write(bytes, self.id, 0, &buffer), now_ms);
    }

    /// Looks whether the part is gone. Then it starts the next one, or listens again.
    fn finishSending(self: *Traffic, chip: anytype, now_ms: u64) !void {
        if (self.sending_until_ms) |until| {
            // The chip is idle when it has sent a part. Anything else means that the part didn't go out whole.
            const is_gone = try stateOf(chip) == state_idle;
            // After a reset it is idle too.
            try expectSettings(chip);
            if (is_gone and !self.is_whole and self.next_part < parts.countOf(self.outgoing_len)) {
                self.trouble = .{};
                if (now_ms < until + between_parts_ms) return;
                var buffer: [parts.max_size]u8 = undefined;
                const part = parts.write(self.outgoing[0..self.outgoing_len], self.id, self.next_part, &buffer);
                self.next_part += 1;
                // Without one part the others are no use.
                if (self.sendPart(chip, part, now_ms)) return else |_| {}
            } else self.was_sent = is_gone;
            self.sending_until_ms = null;
            self.must_listen = true;
        }
        try expectSettings(chip);
        try self.listen(chip);
        self.trouble = .{};
    }

    /// Whether a packet still goes out. It starts the next part, and at the end the chip listens again.
    pub fn transmitting(self: *Traffic, chip: anytype, now_ms: u64) bool {
        if (self.trouble.isLasting() or (self.sending_until_ms == null and !self.must_listen)) return false;
        if (self.sending_until_ms) |until| if (now_ms < until) return true;
        if (!self.trouble.hasFailedAt(now_ms)) self.finishSending(chip, now_ms) catch self.trouble.note(now_ms);
        return self.sending_until_ms != null and !self.trouble.isLasting();
    }

    /// Whether a packet comes in, or something else is loud on the channel. A chip that doesn't answer is an error, not a
    /// free channel. After a look that failed the channel isn't free either, until the next one works.
    pub fn channelBusy(self: *Traffic, chip: anytype) !bool {
        if (self.trouble.isLasting()) return error.RadioFailed;
        if (self.sending_until_ms != null or self.must_listen or self.coming != null or self.trouble.isOpen()) return true;
        return try signal(chip) > busy_dbm;
    }

    /// A part of a packet is in the memory.
    fn isHearing(self: *const Traffic) bool {
        return self.coming != null;
    }

    pub fn signal(chip: anytype) !i16 {
        return dbmOf(try status(chip, register.rssi));
    }

    /// The packet that has come in, if it is whole and undamaged.
    fn take(self: *Traffic, chip: anytype, now_ms: u64, buffer: *[parts.max_size + 2]u8) !?[]const u8 {
        const count = try waiting(chip) orelse {
            // Without a chip it looks like that too.
            try expectSettings(chip);
            try self.listen(chip);
            return null;
        };
        if (self.coming == null) {
            // The last byte in the memory may not be read while more arrive.
            if (count < 2) {
                if (count == 0 and try stateOf(chip) == state_idle) {
                    try expectSettings(chip);
                    try self.listen(chip);
                }
                return null;
            }
            var first = [_]u8{ register.fifo | read_flag | burst_flag, 0 };
            try self.takeBytes(chip, &first, count);
            const length = first[1];
            if (length == 0 or length > parts.max_size) {
                try self.listen(chip);
                return null;
            }
            self.coming = length;
            self.coming_since_ms = now_ms;
            return self.take(chip, now_ms, buffer);
        }
        // Two more bytes are the signal and the result of the check.
        const whole = @as(usize, self.coming.?) + 2;
        if (count < whole) {
            // The rest never comes from a chip that is gone or was reset.
            try expectSettings(chip);
            if (now_ms - self.coming_since_ms > longest_ms) try self.listen(chip);
            return null;
        }
        var bytes: [1 + parts.max_size + 2]u8 = @splat(0);
        bytes[0] = register.fifo | read_flag | burst_flag;
        try self.takeBytes(chip, bytes[0 .. 1 + whole], count);
        self.coming = null;
        if (bytes[whole] & 0x80 == 0) return null;
        self.signal_dbm = dbmOf(bytes[whole - 1]);
        @memcpy(buffer[0 .. whole - 2], bytes[1 .. whole - 1]);
        return buffer[0 .. whole - 2];
    }

    /// The next packet. A look that fails brings nothing, and the next one tries again. An error says that the chip has failed for too
    /// long, and has to be set up again.
    pub fn receive(self: *Traffic, chip: anytype, now_ms: u64, buffer: *[frame.max_packet]u8) error{RadioFailed}!?[]const u8 {
        if (self.transmitting(chip, now_ms)) return null;
        if (self.trouble.isLasting()) return error.RadioFailed;
        if (self.must_listen) return null;
        var one: [parts.max_size + 2]u8 = undefined;
        // The memory has room for no more parts than these.
        for (0..8) |_| {
            const taken = self.take(chip, now_ms, &one) catch {
                self.trouble.note(now_ms);
                return if (self.trouble.isLasting()) error.RadioFailed else null;
            };
            self.trouble = .{};
            const bytes = taken orelse return null;
            const packet = if (parts.isPart(bytes)) self.collector.take(bytes, now_ms) orelse continue else bytes;
            @memcpy(buffer[0..packet.len], packet);
            return buffer[0..packet.len];
        }
        return null;
    }
};

/// What the driver found, for the message when it doesn't open and for `--check`.
pub const Found = struct {
    /// 0x14 or 0x04 is a CC1101.
    version: u8 = 0,
};

pub const Device = struct {
    spi: kit.spi.Device,
    traffic: Traffic,

    fn sleepMs(milliseconds: u32) void {
        if (!kit.spi.supported) return;
        const time: std.os.linux.timespec = .{ .sec = 0, .nsec = @as(isize, milliseconds) * 1_000_000 };
        _ = std.os.linux.nanosleep(&time, null);
    }

    /// Resets the chip and sets it up, also after something went wrong, and for another plan.
    fn begin(self: *Device, plan: airtime.Plan, found: *Found) !void {
        try Traffic.strobe(self.spi, .reset);
        sleepMs(10);
        found.version = try Traffic.status(self.spi, register.version);
        // The part number is 0. Any other chip here answers something else.
        const part = try Traffic.status(self.spi, register.part);
        if (part != 0 or (found.version != 0x14 and found.version != 0x04)) return error.NoRadio;
        self.traffic = .{ .plan = plan, .id = self.traffic.id };
        try self.traffic.start(self.spi);
    }

    /// The radio on `spi`, which stays the caller's when this fails.
    pub fn open(spi: kit.spi.Device, plan: airtime.Plan, found: *Found) !Device {
        var device: Device = .{ .spi = spi, .traffic = .{ .plan = plan } };
        device.spi.speed_hz = speed_hz;
        try device.begin(plan, found);
        return device;
    }

    pub fn signal(self: *const Device) !i16 {
        return Traffic.signal(self.spi);
    }

    pub fn lastSignal(self: *const Device) ?i16 {
        return self.traffic.signal_dbm;
    }

    /// Changes to another region, or between texts and speech.
    pub fn tune(self: *Device, plan: airtime.Plan) !void {
        var found: Found = .{};
        try self.begin(plan, &found);
    }

    pub fn restart(self: *Device, plan: airtime.Plan) !void {
        try self.tune(plan);
    }

    pub fn wasSent(self: *const Device) bool {
        return self.traffic.was_sent;
    }

    pub fn sleep(self: *Device) void {
        Traffic.strobe(self.spi, .idle) catch {};
        Traffic.strobe(self.spi, .power_down) catch {};
    }

    /// Leaves the radio asleep.
    pub fn close(self: *Device) void {
        self.sleep();
        self.spi.close();
    }

    pub fn isHearing(self: *const Device) bool {
        return self.traffic.isHearing();
    }

    pub fn transmitting(self: *Device, now_ms: u64) bool {
        return self.traffic.transmitting(self.spi, now_ms);
    }

    pub fn channelBusy(self: *Device, _: u64) !bool {
        return self.traffic.channelBusy(self.spi);
    }

    pub fn send(self: *Device, bytes: []const u8, now_ms: u64) error{ Transmitting, RadioFailed }!void {
        if (self.transmitting(now_ms)) return error.Transmitting;
        self.traffic.send(self.spi, bytes, now_ms) catch return error.RadioFailed;
    }

    pub fn receive(self: *Device, now_ms: u64, buffer: *[frame.max_packet]u8) error{RadioFailed}!?[]const u8 {
        return self.traffic.receive(self.spi, now_ms, buffer);
    }
};

/// Stands in for the chip: its registers, its two memories and its state.
const FakeChip = struct {
    registers: [0x40]u8 = @splat(0),
    state: u8 = state_idle,
    received: [memory_size]u8 = undefined,
    received_len: usize = 0,
    has_overflow: bool = false,
    sent: [memory_size]u8 = undefined,
    sent_len: usize = 0,
    /// Packets put on the air.
    count: usize = 0,
    signal: u8 = 0x80,
    is_broken: bool = false,
    /// It fails at this access, counted from now.
    fails_in: ?usize = null,
    /// It fails after it has done what it was told.
    fails_late: bool = false,
    /// What it says first when it is asked how many bytes came in.
    counts: []const u8 = &.{},
    /// Nobody is there, and the line stays at this level.
    line: ?u8 = null,
    /// How many accesses it got.
    accesses: usize = 0,

    fn hear(self: *FakeChip, bytes: []const u8, is_good: bool) void {
        const whole = [_][]const u8{ &.{@intCast(bytes.len)}, bytes, &.{ 0xD4, if (is_good) 0x9F else 0x1F } };
        for (whole) |piece| for (piece) |byte| self.arrive(byte);
    }

    fn arrive(self: *FakeChip, byte: u8) void {
        if (self.state != state_receive) return;
        if (self.received_len == self.received.len) {
            self.has_overflow = true;
            return;
        }
        self.received[self.received_len] = byte;
        self.received_len += 1;
    }

    fn countNow(self: *FakeChip) u8 {
        if (self.counts.len == 0) return @as(u8, @intCast(self.received_len)) | @as(u8, if (self.has_overflow) 0x80 else 0);
        defer self.counts = self.counts[1..];
        return self.counts[0];
    }

    fn next(self: *FakeChip) u8 {
        std.debug.assert(self.received_len > 0);
        const byte = self.received[0];
        self.received_len -= 1;
        std.mem.copyForwards(u8, self.received[0..self.received_len], self.received[1..][0..self.received_len]);
        return byte;
    }

    /// The cap had no power for a moment.
    fn reset(self: *FakeChip) void {
        self.registers = @splat(0);
        self.registers[register.sync] = 0xD3;
        self.state = state_idle;
        self.received_len = 0;
    }

    fn fails(self: *FakeChip) bool {
        self.accesses += 1;
        if (self.is_broken) return true;
        if (self.fails_in) |*left| {
            if (left.* == 0) {
                self.fails_in = null;
                return true;
            }
            left.* -= 1;
        }
        return false;
    }

    pub fn exchange(self: *FakeChip, bytes: []u8) !void {
        const has_failed = self.fails();
        if (has_failed and !self.fails_late) return error.TransferFailed;
        if (self.line) |level| @memset(bytes, level) else self.obey(bytes);
        if (has_failed) return error.TransferFailed;
    }

    fn obey(self: *FakeChip, bytes: []u8) void {
        const address = bytes[0] & 0x3F;
        if (bytes.len == 1) switch (address) {
            0x34 => self.state = state_receive,
            0x35 => {
                self.state = 0x13;
                self.count += 1;
            },
            0x36 => self.state = state_idle,
            0x3A => {
                self.received_len = 0;
                self.has_overflow = false;
            },
            0x3B => self.sent_len = 0,
            else => {},
        } else if (bytes[0] & read_flag == 0) {
            if (address == register.fifo) {
                @memcpy(self.sent[0 .. bytes.len - 1], bytes[1..]);
                self.sent_len = bytes.len - 1;
            } else for (bytes[1..], address..) |byte, at| {
                self.registers[at] = byte;
            }
        } else for (bytes[1..]) |*byte| {
            byte.* = switch (address) {
                register.fifo => self.next(),
                register.receive_bytes => self.countNow(),
                register.state => self.state,
                register.rssi => self.signal,
                else => self.registers[address],
            };
        }
    }
};

fn testTrafficFor(chip: *FakeChip, region: airtime.Region, use: airtime.Use) !Traffic {
    var traffic: Traffic = .{ .plan = region.plan(.sub_ghz, use) };
    try traffic.start(chip);
    return traffic;
}

fn testTraffic(chip: *FakeChip, region: airtime.Region) !Traffic {
    return testTrafficFor(chip, region, .private);
}

test "the airtime and the deviation are those that the registers give" {
    for (std.enums.values(airtime.Fsk.Speed)) |speed| {
        var chip: FakeChip = .{};
        var traffic: Traffic = .{ .plan = .{ .frequency_hz = 915_000_000, .modem = .{ .sub_ghz = .{ .speed = speed } }, .power_dbm = -8 } };
        try traffic.start(&chip);
        // The formulas of the datasheet, in its chapters on the data rate and on the modulation.
        const exponent: u5 = @intCast(chip.registers[0x10] & 0x0F);
        const mantissa: f64 = @floatFromInt(chip.registers[0x11]);
        const rate = (256 + mantissa) * @as(f64, @floatFromInt(@as(u32, 1) << exponent)) * crystal_hz / (1 << 28);
        try std.testing.expectApproxEqRel(@as(f64, @floatFromInt(speed.bitsPerS())), rate, 0.001);
        // 60 bytes on the air: see airtime.zig.
        const exact = 480 / rate * 1e6;
        const counted: f64 = @floatFromInt((airtime.Fsk{ .speed = speed }).timeOnAirUs(40));
        try std.testing.expect(counted > exact and counted < exact * 1.0004);
        const deviation = @as(f64, @floatFromInt((8 + @as(u32, chip.registers[0x15] & 7)) << @as(u5, @intCast(chip.registers[0x15] >> 4)))) * crystal_hz / (1 << 17);
        try std.testing.expectApproxEqAbs(@as(f64, @floatFromInt(speed.deviationHz())), deviation, 1);
    }
}

test "each region has its frequency, filter and power" {
    for ([_]struct { airtime.Region, [3]u8, u8, u8 }{
        .{ .north_america, .{ 0x23, 0x31, 0x3B }, 0x6F, 0x36 },
        .{ .europe, .{ 0x10, 0xB0, 0x71 }, 0x2F, 0xCB },
        .{ .australia, .{ 0x10, 0xB0, 0x71 }, 0x2F, 0xC6 },
    }) |case| {
        var chip: FakeChip = .{};
        _ = try testTraffic(&chip, case[0]);
        try std.testing.expectEqualSlices(u8, &case[1], chip.registers[register.frequency..][0..3]);
        try std.testing.expectEqual(case[2], chip.registers[register.gdo2]);
        try std.testing.expectEqual(case[3], chip.registers[register.power]);
        try std.testing.expectEqual(state_receive, chip.state);
    }
    // Speech stays on the frequency, and is strong in North America.
    var chip: FakeChip = .{};
    _ = try testTrafficFor(&chip, .north_america, .talk);
    try std.testing.expectEqualSlices(u8, &.{ 0x23, 0x31, 0x3B }, chip.registers[register.frequency..][0..3]);
    try std.testing.expectEqual(0xC0, chip.registers[register.power]);
}

test "a short packet goes out whole, and the radio listens again" {
    var chip: FakeChip = .{};
    var traffic = try testTraffic(&chip, .north_america);
    var buffer: [frame.max_packet]u8 = undefined;
    try traffic.send(&chip, "Got it", 1000);
    try std.testing.expectEqualStrings("\x06Got it", chip.sent[0..chip.sent_len]);
    try std.testing.expect(traffic.transmitting(&chip, 1050) and try traffic.channelBusy(&chip));
    try std.testing.expectEqual(null, try traffic.receive(&chip, 1050, &buffer));
    chip.state = state_idle;
    try std.testing.expect(!traffic.transmitting(&chip, 1200) and traffic.was_sent);
    try std.testing.expectEqual(state_receive, chip.state);
    try std.testing.expect(!try traffic.channelBusy(&chip));
    chip.hear("Thanks", true);
    try std.testing.expectEqualStrings("Thanks", (try traffic.receive(&chip, 1300, &buffer)).?);
    // 0xD4 is -44 half decibels, and the chip says 74 too much.
    try std.testing.expectEqual(-96, traffic.signal_dbm);
    try std.testing.expectEqual(null, try traffic.receive(&chip, 1300, &buffer));
    chip.signal = 0x10;
    try std.testing.expect(try traffic.channelBusy(&chip));
    chip.fails_in = 0;
    try std.testing.expectError(error.TransferFailed, traffic.channelBusy(&chip));
    // The chip is still not done when it should be.
    try traffic.send(&chip, "Got it", 2000);
    try std.testing.expect(!traffic.transmitting(&chip, 2500) and !traffic.was_sent);
    try std.testing.expectEqual(state_receive, chip.state);
}

test "a setup that fails at any step is an error, and leaves the chip idle" {
    var steps: usize = 0;
    while (true) : (steps += 1) {
        var chip: FakeChip = .{ .state = state_receive, .fails_in = steps };
        var traffic: Traffic = .{ .plan = airtime.Region.europe.plan(.sub_ghz, .private) };
        traffic.start(&chip) catch {
            try std.testing.expectEqual(state_idle, chip.state);
            continue;
        };
        break;
    }
    // Idle, the settings with the filter, the frequency and the power, and the way to listening.
    try std.testing.expectEqual(1 + settings.len + texts_settings.len + 3 + 3, steps);
}

test "a long packet goes from one radio to another in parts" {
    var chips: [2]FakeChip = .{ .{}, .{} };
    var sender = try testTraffic(&chips[0], .europe);
    var receiver = try testTraffic(&chips[1], .europe);
    var packet: [frame.max_packet]u8 = @splat('x');
    packet[0..2].* = .{ frame.magic, frame.locked_version << 4 };
    var buffer: [frame.max_packet]u8 = undefined;
    for ([_]usize{ 41, 61, 120, packet.len }) |length| {
        for (&chips) |*chip| chip.count = 0;
        var heard: ?[]const u8 = null;
        try sender.send(&chips[0], packet[0..length], 0);
        var seen: usize = 0;
        var now: u64 = 0;
        while (now < 3000) : (now += 5) {
            if (chips[0].count > seen) {
                seen = chips[0].count;
                chips[1].hear(chips[0].sent[1..chips[0].sent_len], true);
                chips[0].state = state_idle;
            }
            _ = sender.transmitting(&chips[0], now);
            if (try receiver.receive(&chips[1], now, &buffer)) |bytes| heard = bytes;
        }
        try std.testing.expectEqual(parts.countOf(length), seen);
        try std.testing.expect(sender.was_sent);
        try std.testing.expectEqualSlices(u8, packet[0..length], heard.?);
        try std.testing.expectEqual(state_receive, chips[0].state);
    }
}

test "speech goes out in time, with a radio that is looked at every 20 ms" {
    for ([_]airtime.Region{ .north_america, .europe }) |region| {
        var chips: [2]FakeChip = .{ .{}, .{} };
        var sender = try testTrafficFor(&chips[0], region, .talk);
        var receiver = try testTrafficFor(&chips[1], region, .talk);
        var packet: [frame.voice_size + @import("channel.zig").overhead]u8 = @splat('x');
        packet[0..2].* = .{ frame.magic, frame.locked_version << 4 };
        var buffer: [frame.max_packet]u8 = undefined;
        var heard: usize = 0;
        var on_air: usize = 0;
        var now: u64 = 0;
        // Ten packets, one every 160 ms. The receiver looks 10 ms after the sender.
        for (0..10) |index| {
            try std.testing.expect(!sender.transmitting(&chips[0], now));
            try sender.send(&chips[0], &packet, now);
            const end = (index + 1) * @import("codec.zig").packet_ms;
            while (now < end) : (now += 10) {
                if (chips[0].count > on_air) {
                    on_air = chips[0].count;
                    chips[1].hear(chips[0].sent[1..chips[0].sent_len], true);
                    chips[0].state = state_idle;
                }
                if (now % 20 == 0) {
                    _ = sender.transmitting(&chips[0], now);
                } else if (try receiver.receive(&chips[1], now, &buffer) != null) heard += 1;
            }
        }
        try std.testing.expectEqual(10, heard);
    }
}

test "a packet that comes slowly is waited for, and damage is dropped" {
    var chip: FakeChip = .{};
    var traffic = try testTraffic(&chip, .north_america);
    var buffer: [frame.max_packet]u8 = undefined;
    for ("\x05Hel") |byte| {
        chip.arrive(byte);
        try std.testing.expectEqual(null, try traffic.receive(&chip, 10, &buffer));
    }
    try std.testing.expect(traffic.coming != null and try traffic.channelBusy(&chip));
    for ("lo\xD4\x9F") |byte| chip.arrive(byte);
    try std.testing.expectEqualStrings("Hello", (try traffic.receive(&chip, 30, &buffer)).?);
    chip.hear("Hello", false);
    try std.testing.expectEqual(null, try traffic.receive(&chip, 40, &buffer));
    // The rest never comes.
    for ("\x05Hel") |byte| chip.arrive(byte);
    try std.testing.expectEqual(null, try traffic.receive(&chip, 50, &buffer));
    try std.testing.expectEqual(null, try traffic.receive(&chip, 1000, &buffer));
    try std.testing.expectEqual(null, traffic.coming);
    // More than it holds, and a length that nobody sends.
    chip.hear("A text that is quite long, for a radio like this one", true);
    chip.hear("A text that is quite long, for a radio like this one", true);
    try std.testing.expectEqual(null, try traffic.receive(&chip, 1100, &buffer));
    chip.hear(&@as([62]u8, @splat('x')), true);
    chip.has_overflow = false;
    try std.testing.expectEqual(null, try traffic.receive(&chip, 1200, &buffer));
    chip.hear("Still here", true);
    try std.testing.expectEqualStrings("Still here", (try traffic.receive(&chip, 1300, &buffer)).?);
}

test "nothing is read before two answers agree how much came in, and more than the memory holds starts anew" {
    var chip: FakeChip = .{};
    var traffic = try testTraffic(&chip, .north_america);
    var buffer: [frame.max_packet]u8 = undefined;
    // A bad answer before the length is read, and one in the middle of a packet.
    chip.hear("Hello", true);
    chip.counts = &.{ 1, 2, 3, 4, 5, 6, 7, 8, 9 };
    try std.testing.expectEqual(null, try traffic.receive(&chip, 0, &buffer));
    try std.testing.expectEqual(8, chip.received_len);
    try std.testing.expect(try traffic.channelBusy(&chip));
    chip.counts = &.{ 8, 7, 8, 8, 64, 0, 64, 0, 64, 0, 64, 0, 64 };
    try std.testing.expectEqual(null, try traffic.receive(&chip, 20, &buffer));
    try std.testing.expectEqual(7, chip.received_len);
    try std.testing.expectEqualStrings("Hello", (try traffic.receive(&chip, 40, &buffer)).?);
    try std.testing.expect(!try traffic.channelBusy(&chip));
    // The length was read, but the transfer failed, and nobody knows how much is left.
    chip.hear("Lost", true);
    chip.counts = &.{ 7, 7, 1, 2, 3, 4, 5, 6, 7, 8, 9 };
    chip.fails_in = 2;
    chip.fails_late = true;
    try std.testing.expectEqual(null, try traffic.receive(&chip, 60, &buffer));
    chip.fails_late = false;
    try std.testing.expectEqual(null, try traffic.receive(&chip, 80, &buffer));
    chip.hear("Found", true);
    try std.testing.expectEqualStrings("Found", (try traffic.receive(&chip, 100, &buffer)).?);
    // The longest packet fills the memory.
    const longest: [parts.max_size]u8 = @splat('x');
    chip.hear(&longest, true);
    try std.testing.expectEqual(memory_size, chip.received_len);
    try std.testing.expectEqualStrings(&longest, (try traffic.receive(&chip, 120, &buffer)).?);
    // One byte more came in, with the flag and without it.
    for ([_]u8{ 65, 65 | 0x80 }) |count| {
        chip.hear(&longest, true);
        chip.counts = &.{ count, count };
        try std.testing.expectEqual(null, try traffic.receive(&chip, 140, &buffer));
        try std.testing.expectEqual(0, chip.received_len);
        try std.testing.expectEqual(state_receive, chip.state);
        chip.hear("Hello again", true);
        try std.testing.expectEqualStrings("Hello again", (try traffic.receive(&chip, 160, &buffer)).?);
    }
}

test "a cap that never settles on an answer is a fault" {
    var chip: FakeChip = .{};
    var traffic = try testTraffic(&chip, .north_america);
    var buffer: [frame.max_packet]u8 = undefined;
    for (0..100) |step| {
        chip.counts = &.{ 1, 2, 1, 2, 1, 2, 1, 2, 1 };
        if (traffic.receive(&chip, step * 50, &buffer)) |heard| try std.testing.expectEqual(null, heard) else |err| return std.testing.expectEqual(error.RadioFailed, err);
    }
    return error.TestUnexpectedResult;
}

test "a cap that fails for a moment doesn't stop the radio" {
    var chip: FakeChip = .{};
    var traffic = try testTraffic(&chip, .north_america);
    var buffer: [frame.max_packet]u8 = undefined;
    chip.is_broken = true;
    try std.testing.expectError(error.TransferFailed, traffic.send(&chip, "Got it", 0));
    try std.testing.expectEqual(null, try traffic.receive(&chip, 10, &buffer));
    chip.is_broken = false;
    try std.testing.expect(!traffic.transmitting(&chip, 500));
    chip.hear("Thanks", true);
    try std.testing.expectEqualStrings("Thanks", (try traffic.receive(&chip, 510, &buffer)).?);
}

/// How many packets with these words come out at a look every 20 ms, and none with others.
fn countHeard(traffic: *Traffic, chip: *FakeChip, now: *u64, words: []const u8) !usize {
    var buffer: [frame.max_packet]u8 = undefined;
    var count: usize = 0;
    for (0..5) |_| {
        now.* += 20;
        const bytes = try traffic.receive(chip, now.*, &buffer) orelse continue;
        try std.testing.expectEqualStrings(words, bytes);
        count += 1;
    }
    return count;
}

test "whichever access fails, a packet is heard once, and an equal one after it once more" {
    // How much there is, asked twice, the length, how much there is again, and the rest. More steps see an empty memory.
    for (0..12) |step| for ([_]bool{ false, true }) |fails_late| for ([_]usize{ 0, 4 }) |already| {
        errdefer std.debug.print("step {d}, late {}, after {d} bytes\n", .{ step, fails_late, already });
        var chip: FakeChip = .{ .fails_late = fails_late };
        var traffic = try testTraffic(&chip, .north_america);
        var now: u64 = 0;
        const packet = "\x05Hello\xD4\x9F";
        // It may be there at once, or a part of it at the look before.
        for (packet[0..already]) |byte| chip.arrive(byte);
        try std.testing.expectEqual(0, try countHeard(&traffic, &chip, &now, ""));
        chip.fails_in = step;
        for (packet[already..]) |byte| chip.arrive(byte);
        const heard = try countHeard(&traffic, &chip, &now, "Hello");
        // One that was taken out of the memory and lost can't come back. Its rest never counts as another packet.
        try std.testing.expect(heard == 1 or (heard == 0 and fails_late and step < 6));
        chip.fails_in = null;
        chip.hear("Hello", true);
        try std.testing.expectEqual(1, try countHeard(&traffic, &chip, &now, "Hello"));
        try std.testing.expect(!try traffic.channelBusy(&chip));
    };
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
        const accesses = chip.accesses;
        if (traffic.receive(chip, now, &buffer)) |heard| try std.testing.expectEqual(null, heard) else |_| break;
        _ = traffic.transmitting(chip, now);
        try std.testing.expect(try traffic.channelBusy(chip));
        try std.testing.expect(chip.accesses - accesses <= 5);
    }
    const accesses = chip.accesses;
    // Also when the chip is back.
    chip.is_broken = false;
    chip.line = null;
    try std.testing.expect(!traffic.transmitting(chip, now + 50));
    try std.testing.expectError(error.RadioFailed, traffic.receive(chip, now + 50, &buffer));
    try std.testing.expectError(error.RadioFailed, traffic.channelBusy(chip));
    try std.testing.expectEqual(accesses, chip.accesses);
    traffic.* = try testTraffic(chip, .north_america);
    chip.hear("Hello", true);
    try std.testing.expectEqualStrings("Hello", (try traffic.receive(chip, now + 100, &buffer)).?);
    try std.testing.expect(!try traffic.channelBusy(chip));
}

test "a chip that goes on failing is a fault, while it listens, in the middle of a packet and after it has sent" {
    for (std.enums.values(Fault)) |fault| {
        errdefer std.debug.print("{t}\n", .{fault});
        var chip: FakeChip = .{};
        var traffic = try testTraffic(&chip, .north_america);
        breakDown(&chip, fault);
        try expectFault(&traffic, &chip, 0);
        for ("\x05Hel") |byte| chip.arrive(byte);
        var now: u64 = 0;
        try std.testing.expectEqual(0, try countHeard(&traffic, &chip, &now, ""));
        try std.testing.expect(traffic.isHearing());
        breakDown(&chip, fault);
        try expectFault(&traffic, &chip, now);
        try traffic.send(&chip, "Got it", 1000);
        chip.state = state_idle;
        breakDown(&chip, fault);
        try expectFault(&traffic, &chip, 1500);
        try std.testing.expect(!traffic.was_sent);
    }
}

test "one failure after a packet or between two parts doesn't matter, and a lost part ends the packet" {
    var packet: [120]u8 = @splat('x');
    packet[0..2].* = .{ frame.magic, frame.locked_version << 4 };
    // The state, the settings, and then the way to listening or the next part.
    for ([_][]const u8{ "Got it", &packet }) |bytes| for (0..12) |step| {
        errdefer std.debug.print("{d} bytes, step {d}\n", .{ bytes.len, step });
        var chip: FakeChip = .{};
        var traffic = try testTraffic(&chip, .north_america);
        try traffic.send(&chip, bytes, 0);
        chip.fails_in = step;
        var now: u64 = 0;
        while (now < 3000) : (now += 5) {
            // Each part has left when its time is over.
            if (traffic.sending_until_ms) |until| if (now >= until and chip.state == 0x13) {
                chip.state = state_idle;
            };
            _ = traffic.transmitting(&chip, now);
        }
        const is_whole = chip.count == if (bytes.len > 100) parts.countOf(bytes.len) else 1;
        try std.testing.expectEqual(is_whole, traffic.was_sent);
        if (step < 2 or bytes.len < 100) try std.testing.expect(is_whole);
        try std.testing.expectEqual(state_receive, chip.state);
        chip.fails_in = null;
        chip.hear("Thanks", true);
        try std.testing.expectEqual(1, try countHeard(&traffic, &chip, &now, "Thanks"));
    };
}
