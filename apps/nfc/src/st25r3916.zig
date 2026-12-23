//! The ST25R3916 NFC chip of the CC1101 cap, as a reader of NFC-A tags of type 2, such as NTAG213.
//! Untested with a cap: the tests stand in for the chip and a tag. Card emulation isn't built.
//!
//! The chip is on SPI0 with chip select 2, GPIO22, which needs an overlay (see `need`), in SPI
//! mode 1. It frames the bits, adds and checks the CRC and keeps the times. The driver puts a
//! frame into its FIFO, says how to send it, and looks at its interrupt registers for the end.
//! Its interrupt pin isn't used: a tag answers within milliseconds.
//!
//! The settings are from the chip's datasheet and from software that works with this cap.

const builtin = @import("builtin");
const std = @import("std");
const kit = @import("kit");
const type2 = @import("type2.zig");

pub const default_path = "/dev/spidev0.2";
const speed_hz = 1_000_000;
/// SPI mode 1: the clock idles low and data is read on the falling edge.
const spi_mode = 1;

pub const overlay = "spi0-spidev2-gpio22-overlay";
/// What the chip needs while the app runs: the cap's 5 V, pin 1 of the header, POWER_EN, for
/// its 3.3 V, and the overlay that makes the SPI device.
pub const need: []const kit.caps.Item = &.{
    .header_pins,
    .{ .pin = .{ .number = "26", .state = "op dh" } },
    .power,
    .{ .overlay = .{ .name = overlay, .device = default_path } },
};

/// The first byte of an SPI access: bits 7 and 6 choose between writing registers, reading
/// them, the FIFO and commands.
const read_register = 0x40;
const load_fifo = 0x80;
const read_fifo = 0x9F;
/// Before the byte for the second bank of registers.
const second_bank = 0xFB;
/// Before the bytes for a test register.
const test_access = 0xFC;

const Command = enum(u8) {
    set_default = 0xC1,
    stop_all = 0xC2,
    transmit_with_crc = 0xC4,
    transmit_without_crc = 0xC5,
    /// WUPA, which wakes every tag in the field, also one that was put to sleep.
    transmit_wupa = 0xC7,
    /// Turns the field on, unless another reader's is there.
    field_on = 0xC8,
    reset_gain = 0xD5,
    adjust_regulators = 0xD6,
    clear_fifo = 0xDB,
    measure_supply = 0xDF,
};

const Register = enum(u6) {
    io_configuration = 0x00,
    operation_control = 0x02,
    mode = 0x03,
    bit_rate = 0x04,
    iso14443a = 0x05,
    auxiliary = 0x0A,
    receiver = 0x0B,
    no_response_timer = 0x10,
    interrupt_mask = 0x16,
    interrupts = 0x1A,
    fifo_status = 0x1E,
    transmit_length = 0x22,
    supply = 0x25,
    antenna_tuning = 0x26,
    transmitter = 0x28,
    field_thresholds = 0x2A,
    auxiliary_display = 0x31,
    identity = 0x3F,
};

const operation = struct {
    const oscillator = 0x80;
    const receiver = 0x40;
    const transmitter = 0x08;
    /// Look for another reader's field first.
    const detect_field = 0x01;
};

/// In `iso14443a`: a bit-wise anticollision frame.
const anticollision = 0x01;
/// In `iso14443a`: don't check the parity, as a tag's four-bit answer has none.
const no_parity_check = 0x40;
/// In `auxiliary`: don't check a CRC.
const no_crc_check = 0x80;
/// In `auxiliary_display`: the crystal runs.
const oscillator_ok = 0x10;

/// The four interrupt registers as one number, the main one first.
const interrupt = struct {
    const receive_end: u32 = 0x1000_0000;
    const collision: u32 = 0x0400_0000;
    const no_response: u32 = 0x0040_0000;
    const other_field: u32 = 0x0004_0000;
    const field_ready: u32 = 0x0002_0000;
    const receive_errors: u32 = 0x0000_F000;
};

/// ic_type in bits 7 to 3 of the identity register.
const ic_type = 0b00101;
/// The no-response timer counts 64 periods of the 13.56 MHz carrier.
const timer_steps_per_ms = 212;
/// A tag's answer to a write that it did.
const acknowledge = 0x0A;
/// Looks without the tag before it counts as gone, as a hand moves it.
const misses_allowed = 2;

/// The first byte of a register read: the mode bits 01, then the address.
fn readCommand(address: u6) u8 {
    return read_register | @as(u8, address);
}

fn isSt25r3916(identity: u8) bool {
    return identity >> 3 == ic_type;
}

/// Linux's spidev, and time.
const SpiBus = struct {
    spi: kit.spi.Device,

    fn exchange(self: SpiBus, bytes: []u8) !void {
        try self.spi.exchange(bytes);
    }

    fn sleep(_: SpiBus, us: u32) void {
        if (!kit.spi.supported) return;
        const linux = std.os.linux;
        const time: linux.timespec = .{ .sec = 0, .nsec = @as(isize, us) * 1000 };
        _ = linux.nanosleep(&time, null);
    }
};

const Uid = struct {
    bytes: [10]u8 = undefined,
    len: usize = 0,

    fn slice(self: *const Uid) []const u8 {
        return self.bytes[0..self.len];
    }
};

const Tag = struct {
    uid: Uid = .{},
    /// What the tag can do: 0 is type 2.
    sak: u8 = 0,
};

pub const Change = enum { arrived, left };

/// The chip on a bus: spidev, or the tests' chip and tag.
fn DeviceOn(comptime Bus: type) type {
    return struct {
        const Self = @This();

        bus: Bus,
        /// The measured supply, for `--check`, in steps of 23.4 mV.
        supply: u8 = 0,
        tag: ?Tag = null,
        misses: u8 = 0,

        fn readRegisters(self: *Self, first: Register, out: []u8) !void {
            var bytes: [8]u8 = @splat(0);
            bytes[0] = readCommand(@backingInt(first));
            try self.bus.exchange(bytes[0 .. out.len + 1]);
            @memcpy(out, bytes[1..][0..out.len]);
        }

        fn read1(self: *Self, register: Register) !u8 {
            var byte: [1]u8 = undefined;
            try self.readRegisters(register, &byte);
            return byte[0];
        }

        fn writeRegisters(self: *Self, first: Register, values: []const u8) !void {
            var bytes: [8]u8 = undefined;
            bytes[0] = @backingInt(first);
            @memcpy(bytes[1..][0..values.len], values);
            try self.bus.exchange(bytes[0 .. values.len + 1]);
        }

        fn writeSecond(self: *Self, address: u8, value: u8) !void {
            var bytes = [_]u8{ second_bank, address, value };
            try self.bus.exchange(&bytes);
        }

        fn command(self: *Self, which: Command) !void {
            var bytes = [_]u8{@backingInt(which)};
            try self.bus.exchange(&bytes);
        }

        /// Reading the interrupt registers also clears them.
        fn interrupts(self: *Self) !u32 {
            var bytes: [4]u8 = undefined;
            try self.readRegisters(.interrupts, &bytes);
            return std.mem.readInt(u32, &bytes, .big);
        }

        /// Everything that happened until one of `wanted` did, or for `longest_ms`.
        fn waitFor(self: *Self, wanted: u32, longest_ms: u32) !u32 {
            var seen: u32 = 0;
            for (0..longest_ms * 4) |_| {
                seen |= try self.interrupts();
                if (seen & wanted != 0) break;
                self.bus.sleep(250);
            }
            return seen;
        }

        /// Checks that the chip answers, with the identity in `seen` whatever it is. It sends
        /// nothing into the air.
        fn probe(bus: Bus, seen: *u8) !Self {
            var self: Self = .{ .bus = bus };
            for (0..5) |_| {
                seen.* = try self.read1(.identity);
                if (isSt25r3916(seen.*)) return self;
                self.bus.sleep(20_000);
            }
            return error.NotFound;
        }

        /// Starts the chip and its crystal, with the field off.
        pub fn start(self: *Self) !void {
            try self.command(.stop_all);
            try self.command(.set_default);
            // The errata ask for this right after: the chip's protection against overheating.
            var protection = [_]u8{ test_access, 0x04, 0x10 };
            try self.bus.exchange(&protection);
            // 5 V supply, no clock output, and pull-downs on MISO, for the cap's level shifters.
            try self.writeRegisters(.io_configuration, &.{ 0x07, 0x3C });
            try self.writeRegisters(.transmitter, &.{0xD0});
            try self.writeRegisters(.field_thresholds, &.{ 0x13, 0x02 });
            try self.writeRegisters(.antenna_tuning, &.{ 0x82, 0x82 });
            try self.writeRegisters(.interrupt_mask, &.{ 0, 0, 0, 0 });
            _ = try self.interrupts();
            try self.writeRegisters(.operation_control, &.{operation.oscillator});
            for (0..60) |_| {
                if (try self.read1(.auxiliary_display) & oscillator_ok != 0) break;
                self.bus.sleep(1000);
            } else return error.NoOscillator;
            try self.command(.measure_supply);
            self.bus.sleep(1000);
            self.supply = try self.read1(.supply);
            try self.command(.adjust_regulators);
            self.bus.sleep(5000);
            // NFC-A at 106 kbit/s, and the receiver's filters and gain for it.
            try self.writeRegisters(.mode, &.{0x08});
            try self.writeRegisters(.bit_rate, &.{0x00});
            try self.writeRegisters(.receiver, &.{ 0x08, 0x2D, 0xD8, 0x22 });
            for ([_][2]u8{ .{ 0x0C, 0x47 }, .{ 0x0D, 0x00 }, .{ 0x30, 0x40 }, .{ 0x31, 0x03 }, .{ 0x32, 0x40 }, .{ 0x33, 0x03 } }) |pair| {
                try self.writeSecond(pair[0], pair[1]);
            }
        }

        /// Turns the field on, which powers the tags, and gives them 5 ms to start.
        pub fn turnFieldOn(self: *Self) !void {
            try self.writeRegisters(.operation_control, &.{operation.oscillator | operation.detect_field});
            try self.writeSecond(0x15, 33); // the guard time: 75 us and 33 times 151 us
            _ = try self.interrupts();
            try self.command(.field_on);
            const seen = try self.waitFor(interrupt.field_ready | interrupt.other_field, 15);
            if (seen & interrupt.other_field != 0) return error.OtherField;
            if (seen & interrupt.field_ready == 0) return error.NoField;
            const control = try self.read1(.operation_control);
            if (control & operation.transmitter == 0) return error.NoField;
            try self.writeRegisters(.operation_control, &.{control | operation.receiver});
        }

        const Frame = enum { short, anticollision, standard, write };

        /// Sends a frame and reads the answer. None when nothing answers in time.
        fn transceive(self: *Self, frame: Frame, sent: []const u8, out: []u8, longest_ms: u16) !?[]u8 {
            try self.command(.stop_all);
            try self.command(.reset_gain);
            var timer: [2]u8 = undefined;
            std.mem.writeInt(u16, &timer, longest_ms * timer_steps_per_ms, .big);
            try self.writeRegisters(.no_response_timer, &timer);
            try self.writeRegisters(.iso14443a, &.{switch (frame) {
                .anticollision => anticollision,
                .write => no_parity_check,
                .short, .standard => 0,
            }});
            // Only the answers to standard frames end with a CRC.
            try self.writeRegisters(.auxiliary, &.{if (frame == .standard) 0 else no_crc_check});
            _ = try self.interrupts();
            try self.command(.clear_fifo);
            if (sent.len > 0) {
                var bytes: [16]u8 = undefined;
                bytes[0] = load_fifo;
                @memcpy(bytes[1..][0..sent.len], sent);
                try self.bus.exchange(bytes[0 .. sent.len + 1]);
            }
            var length: [2]u8 = undefined;
            std.mem.writeInt(u16, &length, @intCast(sent.len << 3), .big);
            try self.writeRegisters(.transmit_length, &length);
            try self.command(switch (frame) {
                .short => .transmit_wupa,
                .anticollision => .transmit_without_crc,
                .standard, .write => .transmit_with_crc,
            });
            // The four bits that answer a write can count as a broken byte. They say themselves
            // whether it worked, and the page is read back later.
            const errors = if (frame == .write) 0 else interrupt.receive_errors;
            const seen = try self.waitFor(interrupt.receive_end | interrupt.collision | interrupt.no_response | errors, longest_ms + 3);
            if (seen & interrupt.collision != 0) return error.Collision;
            if (seen & errors != 0) return error.BadAnswer;
            if (seen & interrupt.receive_end == 0) return null;
            var status: [2]u8 = undefined;
            try self.readRegisters(.fifo_status, &status);
            const waiting = @as(usize, status[0]) | @as(usize, status[1] & 0xC0) << 2;
            const count = @min(waiting, out.len);
            if (count == 0) return error.BadAnswer;
            var bytes: [20]u8 = @splat(0);
            bytes[0] = read_fifo;
            try self.bus.exchange(bytes[0 .. count + 1]);
            @memcpy(out[0..count], bytes[1..][0..count]);
            return out[0..count];
        }

        /// Wakes a tag, reads its ID level by level and selects it. Its ID has 4, 7 or 10 bytes:
        /// each level gives four, of which the first is 0x88 when more follow.
        fn select(self: *Self) !?Tag {
            var answer: [5]u8 = undefined;
            _ = try self.transceive(.short, "", answer[0..2], 4) orelse
                // A tag that is selected goes to sleep at the first call and answers the second.
                try self.transceive(.short, "", answer[0..2], 4) orelse return null;
            var tag: Tag = .{};
            for ([_]u8{ 0x93, 0x95, 0x97 }) |level| {
                const id = try self.transceive(.anticollision, &.{ level, 0x20 }, &answer, 8) orelse return null;
                if (id.len != 5 or id[0] ^ id[1] ^ id[2] ^ id[3] != id[4]) return error.BadAnswer;
                const has_more = id[0] == 0x88;
                const part = id[@intFromBool(has_more)..4];
                @memcpy(tag.uid.bytes[tag.uid.len..][0..part.len], part);
                tag.uid.len += part.len;
                var sak: [3]u8 = undefined;
                const chosen = try self.transceive(.standard, &.{ level, 0x70, id[0], id[1], id[2], id[3], id[4] }, &sak, 8) orelse return null;
                tag.sak = chosen[0];
                // Bit 2 says that the ID goes on.
                if ((tag.sak & 0x04 != 0) != has_more) return error.BadAnswer;
                if (!has_more) return tag;
            }
            return error.BadAnswer;
        }

        /// Reads four pages.
        fn readPages(self: *Self, first: u8, out: *[16]u8) !void {
            const answer = try self.transceive(.standard, &.{ 0x30, first }, out, 8) orelse return error.TagLost;
            if (answer.len != 16) return error.TagLost;
        }

        /// Whether the tag from before is still the one that is selected.
        fn isStillThere(self: *Self, tag: *const Tag) bool {
            if (tag.sak != 0 or tag.uid.len != 7) return false;
            var pages: [16]u8 = undefined;
            self.readPages(0, &pages) catch return false;
            return std.mem.eql(u8, pages[0..3], tag.uid.bytes[0..3]) and std.mem.eql(u8, pages[4..8], tag.uid.bytes[3..7]);
        }

        /// A tag that arrived or left since the last call.
        pub fn update(self: *Self) ?Change {
            if (self.tag) |*tag| {
                if (self.isStillThere(tag)) {
                    self.misses = 0;
                    return null;
                }
                const found = self.select() catch null;
                if (found) |other| {
                    if (std.mem.eql(u8, other.uid.slice(), tag.uid.slice())) {
                        self.misses = 0;
                        return null;
                    }
                } else {
                    self.misses += 1;
                    if (self.misses <= misses_allowed) return null;
                }
                self.misses = 0;
                self.tag = null;
                return .left;
            }
            const found = self.select() catch |err| {
                std.log.debug("nfc: {t}", .{err});
                return null;
            } orelse return null;
            self.tag = found;
            std.log.info("nfc: a tag with an ID of {d} bytes, SAK 0x{X:0>2}", .{ found.uid.len, found.sak });
            return .arrived;
        }

        /// Reads the memory of the tag: its header, the data area as its CC gives the size, and
        /// the lock bits after it.
        pub fn read(self: *Self, out: []u8) ![]u8 {
            const tag = if (self.tag) |*here| here else return error.TagLost;
            if (tag.sak != 0) return error.Unreadable;
            // Another tag of the same kind may have taken its place.
            if (!self.isStillThere(tag)) {
                const again = try self.select() orelse return error.TagLost;
                if (!std.mem.eql(u8, again.uid.slice(), tag.uid.slice())) return error.TagLost;
            }
            var pages: [16]u8 = undefined;
            try self.readPages(0, &pages);
            const total = @min(type2.usedPages(&pages) * type2.page_size, out.len);
            var at: usize = 0;
            while (at < total) : (at += pages.len) {
                if (at > 0) try self.readPages(@intCast(at / type2.page_size), &pages);
                const count = @min(pages.len, total - at);
                @memcpy(out[at..][0..count], pages[0..count]);
            }
            return out[0..total];
        }

        /// Writes a page of the tag that is selected. One that took its place isn't, and so
        /// doesn't answer.
        pub fn writePage(self: *Self, page: usize, bytes: [type2.page_size]u8) !void {
            if (self.tag == null) return error.TagLost;
            var answer: [1]u8 = undefined;
            const got = self.transceive(.write, &.{ 0xA2, @intCast(page), bytes[0], bytes[1], bytes[2], bytes[3] }, &answer, 12) catch return error.TagLost;
            if ((got orelse return error.TagLost)[0] & 0x0F != acknowledge) return error.Refused;
        }

        /// Turns the field and the chip off. A tag that was here has to be found again.
        pub fn turnOff(self: *Self) void {
            self.command(.stop_all) catch {};
            self.writeRegisters(.operation_control, &.{0}) catch {};
            self.tag = null;
            self.misses = 0;
        }

        /// Starts the chip again after turnOff, with its field on.
        pub fn turnOn(self: *Self) !void {
            errdefer self.turnOff();
            try self.start();
            try self.turnFieldOn();
        }
    };
}

/// In the tests the reader and the screens drive the stand-in for the chip.
pub const Device = DeviceOn(if (builtin.is_test) FakeChip.Bus else SpiBus);

/// Opens the chip and checks its identity, which goes to `seen` whatever it is.
pub fn open(path: [*:0]const u8, seen: *u8) !Device {
    const spi = try kit.spi.Device.open(path, spi_mode, speed_hz);
    errdefer spi.close();
    return Device.probe(.{ .spi = spi }, seen);
}

pub fn close(device: *Device) void {
    device.turnOff();
    device.bus.spi.close();
}

/// Stands in for the chip with a tag of type 2 near it: registers, FIFO, commands, and what
/// the tag answers to each frame.
pub const FakeChip = struct {
    registers: [64]u8 = @splat(0),
    second: [64]u8 = @splat(0),
    fifo: [32]u8 = undefined,
    fifo_len: usize = 0,
    seen: u32 = 0,
    memory: ?[]u8 = null,
    uid: [7]u8 = .{ 0x04, 1, 2, 3, 4, 5, 6 },
    sak: u8 = 0,
    /// The tag: asleep, called, or selected.
    state: enum { idle, ready, half, selected } = .idle,
    writes: usize = 0,
    has_other_field: bool = false,
    /// How many writes the tag takes until it has moved away.
    writes_left: ?usize = null,

    fn register(self: *FakeChip, which: Register) *u8 {
        return &self.registers[@backingInt(which)];
    }

    fn answer(self: *FakeChip, bytes: []const u8, has_crc: bool) void {
        const checks_crc = self.register(.auxiliary).* & no_crc_check == 0;
        @memcpy(self.fifo[0..bytes.len], bytes);
        self.fifo_len = bytes.len + @as(usize, if (has_crc) 2 else 0);
        self.seen |= if (checks_crc and !has_crc) 0x8000 else interrupt.receive_end;
    }

    fn silence(self: *FakeChip) void {
        self.state = .idle;
        self.seen |= interrupt.no_response;
    }

    fn transmit(self: *FakeChip, which: Command) void {
        const both = operation.receiver | operation.transmitter;
        const memory = self.memory orelse return self.silence();
        if (self.writes_left == 0) return self.silence();
        if (self.register(.operation_control).* & both != both) return self.silence();
        const sent = self.fifo[0..self.fifo_len];
        if (which == .transmit_wupa) {
            if (self.state != .idle) return self.silence();
            self.state = .ready;
            return self.answer(&.{ 0x44, 0x00 }, false);
        }
        if (sent.len >= 2 and (sent[0] == 0x93 or sent[0] == 0x95)) {
            const is_first = sent[0] == 0x93;
            const part: [4]u8 = if (is_first) .{ 0x88, self.uid[0], self.uid[1], self.uid[2] } else self.uid[3..7].*;
            if (sent[1] == 0x20) return self.answer(&.{ part[0], part[1], part[2], part[3], part[0] ^ part[1] ^ part[2] ^ part[3] }, false);
            self.state = if (is_first) .half else .selected;
            return self.answer(&.{if (is_first) 0x04 else self.sak}, true);
        }
        if (self.state != .selected or self.sak != 0) return self.silence();
        if (sent.len == 2 and sent[0] == 0x30) {
            var pages: [16]u8 = undefined;
            for (&pages, 0..) |*byte, index| byte.* = memory[(@as(usize, sent[1]) * 4 + index) % memory.len];
            return self.answer(&pages, true);
        }
        if (sent.len != 6 or sent[0] != 0xA2) return self.silence();
        // The four-bit answer has no parity, and counts as a broken byte.
        if (self.register(.iso14443a).* & no_parity_check == 0) return;
        self.seen |= 0x1000;
        const at = @as(usize, sent[1]) * 4;
        if (at + 4 > memory.len) {
            self.state = .idle;
            return self.answer(&.{0x00}, false);
        }
        @memcpy(memory[at..][0..4], sent[2..6]);
        self.writes += 1;
        if (self.writes_left) |*left| left.* -= 1;
        self.answer(&.{acknowledge}, false);
    }

    pub fn hasField(self: *FakeChip) bool {
        return self.register(.operation_control).* & operation.transmitter != 0;
    }

    fn run(self: *FakeChip, which: Command) void {
        switch (which) {
            .set_default => self.registers = @splat(0),
            .clear_fifo => self.fifo_len = 0,
            .field_on => if (self.has_other_field) {
                self.seen |= interrupt.other_field;
            } else {
                self.register(.operation_control).* |= operation.transmitter;
                self.seen |= interrupt.field_ready;
            },
            .transmit_wupa, .transmit_with_crc, .transmit_without_crc => self.transmit(which),
            else => {},
        }
    }

    fn readAt(self: *FakeChip, address: usize) u8 {
        return switch (address) {
            @backingInt(Register.identity) => 0x2A,
            @backingInt(Register.fifo_status) => @intCast(self.fifo_len),
            @backingInt(Register.auxiliary_display) => if (self.register(.operation_control).* & operation.oscillator != 0) oscillator_ok else 0,
            0x1A...0x1D => {
                const shift: u5 = @intCast((0x1D - address) * 8);
                defer self.seen &= ~(@as(u32, 0xFF) << shift);
                return @truncate(self.seen >> shift);
            },
            else => self.registers[address],
        };
    }

    const Bus = struct {
        chip: *FakeChip,

        fn sleep(_: Bus, _: u32) void {}

        fn exchange(self: Bus, bytes: []u8) !void {
            const chip = self.chip;
            const first = bytes[0];
            const rest = bytes[1..];
            if (first == second_bank) {
                chip.second[bytes[1]] = bytes[2];
            } else if (first == test_access) {
                return;
            } else if (first >= 0xC0) {
                chip.run(@fromBackingInt(first));
            } else if (first == load_fifo) {
                @memcpy(chip.fifo[0..rest.len], rest);
                chip.fifo_len = rest.len;
            } else if (first == read_fifo) {
                @memcpy(rest, chip.fifo[0..rest.len]);
            } else if (first & read_register == 0) {
                @memcpy(chip.registers[first..][0..rest.len], rest);
            } else for (rest, (first & 0x3F)..) |*byte, address| {
                byte.* = chip.readAt(address);
            }
        }
    };
};

pub fn startFake(chip: *FakeChip) !Device {
    var seen: u8 = 0;
    var device = try Device.probe(.{ .chip = chip }, &seen);
    try std.testing.expectEqual(0x2A, seen);
    try device.start();
    try device.turnFieldOn();
    return device;
}

test "commands and the identity check" {
    try std.testing.expectEqual(0x7F, readCommand(@backingInt(Register.identity)));
    try std.testing.expect(isSt25r3916(0x2A));
    try std.testing.expect(!isSt25r3916(0x00));
    try std.testing.expect(!isSt25r3916(0xFF));
}

test "a tag is found, read whole, written and lost" {
    var chip: FakeChip = .{};
    var device = try startFake(&chip);
    try std.testing.expectEqual(null, device.update());
    var buffer: [type2.max_bytes]u8 = undefined;
    chip.memory = type2.blank(.ntag213, chip.uid, &buffer);
    try std.testing.expectEqual(Change.arrived, device.update().?);
    try std.testing.expectEqual(null, device.update());
    try std.testing.expectEqualSlices(u8, &chip.uid, device.tag.?.uid.slice());
    var out: [type2.max_bytes]u8 = undefined;
    const memory = try device.read(&out);
    // The data area and the lock bits of page 40.
    try std.testing.expectEqualSlices(u8, chip.memory.?[0 .. 41 * 4], memory);
    try std.testing.expectEqual(type2.Chip.ntag213, (try type2.read(memory)).chip);
    try device.writePage(5, .{ 1, 2, 3, 4 });
    try std.testing.expectEqualSlices(u8, &.{ 1, 2, 3, 4 }, chip.memory.?[20..24]);
    try std.testing.expectError(error.Refused, device.writePage(200, .{ 1, 2, 3, 4 }));
    // After a refusal the tag has to be called again, which the next look does.
    try std.testing.expectEqual(null, device.update());
    _ = try device.read(&out);
    chip.memory = null;
    for (0..misses_allowed) |_| try std.testing.expectEqual(null, device.update());
    try std.testing.expectEqual(Change.left, device.update().?);
    try std.testing.expectError(error.TagLost, device.read(&out));
}

test "a tag that takes the place of another gets nothing meant for it" {
    var chip: FakeChip = .{};
    var device = try startFake(&chip);
    var buffer: [type2.max_bytes]u8 = undefined;
    chip.memory = type2.blank(.ntag213, chip.uid, &buffer);
    try std.testing.expectEqual(Change.arrived, device.update().?);
    chip.uid[6] = 0x77;
    chip.memory = type2.blank(.ntag213, chip.uid, &buffer);
    chip.state = .idle;
    try std.testing.expectError(error.TagLost, device.writePage(4, .{ 1, 2, 3, 4 }));
    try std.testing.expectEqual(0, chip.writes);
    var out: [type2.max_bytes]u8 = undefined;
    try std.testing.expectError(error.TagLost, device.read(&out));
    try std.testing.expectEqual(Change.left, device.update().?);
    try std.testing.expectEqual(Change.arrived, device.update().?);
    try std.testing.expectEqualSlices(u8, &chip.uid, device.tag.?.uid.slice());
}

test "a tag of another type arrives but can't be read, and another field is respected" {
    var chip: FakeChip = .{ .sak = 0x20 };
    var device = try startFake(&chip);
    var buffer: [type2.max_bytes]u8 = undefined;
    chip.memory = type2.blank(.ntag213, chip.uid, &buffer);
    try std.testing.expectEqual(Change.arrived, device.update().?);
    try std.testing.expectEqual(null, device.update());
    var out: [type2.max_bytes]u8 = undefined;
    try std.testing.expectError(error.Unreadable, device.read(&out));
    device.turnOff();
    try std.testing.expectEqual(0, chip.register(.operation_control).*);
    chip = .{ .has_other_field = true };
    try std.testing.expectError(error.OtherField, startFake(&chip));
}
