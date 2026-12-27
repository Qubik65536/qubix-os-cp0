//! The ST25R3916 NFC chip of the CC1101 cap, as a reader of NFC-A tags of type 2, such as NTAG213,
//! and as a tag of type 4 that a phone reads. Of other cards, also FeliCa ones, it finds the kind and
//! the ID. The reader was tried with a cap. The tag and FeliCa were not yet: the tests stand in for
//! the chip, the cards and the phone.
//!
//! The chip is on SPI0 with chip select 2, GPIO22, which needs an overlay (see `need`), in SPI
//! mode 1. It frames the bits, adds and checks the CRC and keeps the times. The driver puts a
//! frame into its FIFO, says how to send it, and looks at its interrupt registers for the end.
//! Its interrupt pin isn't used: a tag answers within milliseconds. As a tag the device has to
//! answer within milliseconds too, so a thread of its own looks at the chip then.
//!
//! The settings are from the chip's datasheet, DS12484, and from software that works with this cap.
//! Those of the tag name their table or section of the datasheet.

const builtin = @import("builtin");
const std = @import("std");
const kit = @import("kit");
const type2 = @import("type2.zig");
const type4 = @import("type4.zig");
const Phone = @import("phone.zig").Phone;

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
/// Before the 15 bytes of what the chip answers by itself to a phone that looks for tags (Table 11).
const load_identity = 0xA0;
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
    /// As a tag: wait for a phone, or sleep until one wakes every tag (Table 13).
    sense = 0xCD,
    sleep = 0xCE,
    /// Turns the field on, unless another reader's is there.
    field_on = 0xC8,
    /// Take the next frame, after one that got no answer (section 4.4.6).
    unmask_receiver = 0xD1,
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
    passive_target = 0x08,
    auxiliary = 0x0A,
    receiver = 0x0B,
    receiver_mask_timer = 0x0F,
    no_response_timer = 0x10,
    timer_control = 0x12,
    interrupt_mask = 0x16,
    interrupts = 0x1A,
    fifo_status = 0x1E,
    transmit_length = 0x22,
    supply = 0x25,
    antenna_tuning = 0x26,
    transmitter = 0x28,
    passive_modulation = 0x29,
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
    /// Watch for another reader's field all the time, as a tag has to (Table 21).
    const watch_field = 0x03;
};

/// In `mode`: a tag of ISO 14443A at 106 kbit/s (Tables 22 and 24).
const mode_target = 0x88;
/// In `passive_target` (Table 32): answer calls for NFC-A tags alone. The chip then sends its ID
/// by itself. The delay in the upper four bits is the default of the chip maker's own library.
const passive_target_calls = 0x5C;
/// The same, and leave the frames to the driver, as one of them could look like a call.
const passive_target_selected = passive_target_calls | 0x01;
/// In `passive_modulation`: how strongly the antenna is loaded to send as a tag, 17.1 ohms or not
/// at all (Tables 80 and 81). The value is the default of the chip maker's own library.
const passive_load = 0x5F;
/// In `auxiliary_display`: another reader's field is here.
const other_field_near = 0x40;

/// The chip's first answers as a tag: it speaks ISO 14443-4 and has one level of ID (Table 7).
const answer_to_request = [2]u8{ 0x04, 0x00 };
const select_acknowledge = 0x20;

/// How the chip talks to tags of a technology: its mode, its bit rate, the filters and gain of the
/// receiver, and the two registers of the correlator in the second bank.
const Profile = struct {
    mode: u8,
    bit_rate: u8,
    receiver: [4]u8,
    correlator: [2]u8,

    fn of(technology: Technology) Profile {
        return switch (technology) {
            .nfc_a => .{ .mode = 0x08, .bit_rate = 0x00, .receiver = .{ 0x08, 0x2D, 0xD8, 0x22 }, .correlator = .{ 0x47, 0x00 } },
            .nfc_f => .{ .mode = 0x1C, .bit_rate = 0x11, .receiver = .{ 0x13, 0x3D, 0x00, 0x00 }, .correlator = .{ 0x54, 0x00 } },
        };
    }
};

/// Asks the FeliCa cards of every system for their ID, each in one of four time slots. The chip puts
/// the length before it.
const felica_request = [5]u8{ 0x00, 0xFF, 0xFF, 0x00, 0x03 };
/// The answer: its length, a 1, the ID of eight bytes, and eight more that say what the card can do.
const felica_answer_len = 18;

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
    const transmit_end: u32 = 0x0800_0000;
    const collision: u32 = 0x0400_0000;
    const no_response: u32 = 0x0040_0000;
    /// Another reader's field came or went.
    const near: u32 = 0x0010_0000;
    const left: u32 = 0x0008_0000;
    const other_field: u32 = 0x0004_0000;
    const field_ready: u32 = 0x0002_0000;
    const receive_errors: u32 = 0x0000_F000;
    /// Of those, the ones that spoil a frame: its CRC, a parity bit or its framing.
    const spoiled: u32 = 0x0000_D000;
    /// As a tag: a phone selected it, after a call or after its sleep.
    const selected: u32 = 0x0000_0003;
};

/// ic_type in bits 7 to 3 of the identity register.
const ic_type = 0b00101;
/// The no-response timer counts 64 periods of the 13.56 MHz carrier.
const timer_steps_per_ms = 212;
/// A tag's answer to a write that it did.
const acknowledge = 0x0A;
/// Looks without the tag before it counts as gone, as a hand moves it.
const misses_allowed = 2;
/// Looks in a row at which answers collided before there is more than one tag. Noise can do it once.
const collisions_needed = 2;

/// How often the driver looks at the chip while it is a tag. A phone turns its field on 5 ms before
/// its first call, and after the call it wants its first answer within 5 ms.
const look_alone_us = 2000;
const look_near_us = 100;
/// How long the tag stays after its message was sent, for a phone that asks for the end again or
/// shows that it has it.
const read_grace_us = 500_000;

/// The first byte of a register read: the mode bits 01, then the address.
fn readCommand(address: u6) u8 {
    return read_register | @as(u8, address);
}

fn isSt25r3916(identity: u8) bool {
    return identity >> 3 == ic_type;
}

/// Linux's spidev, and time.
const SpiBus = struct {
    const has_thread = true;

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

    pub fn slice(self: *const Uid) []const u8 {
        return self.bytes[0..self.len];
    }
};

/// The kinds of tags and cards, as far as their first answers tell.
pub const Kind = enum {
    /// NTAG and MIFARE Ultralight, the only ones that NFC reads and writes.
    type2,
    classic_mini,
    classic_1k,
    classic_4k,
    /// It runs programs, as bank cards and phones do.
    iso14443_4,
    felica,
    other,
};

/// How a tag talks. NFC-F is the one of FeliCa.
const Technology = enum { nfc_a, nfc_f };

pub const Tag = struct {
    uid: Uid = .{},
    /// What a tag of NFC-A can do: 0 is type 2.
    sak: u8 = 0,
    technology: Technology = .nfc_a,

    pub fn kind(self: *const Tag) Kind {
        if (self.technology == .nfc_f) return .felica;
        return switch (self.sak) {
            0x00 => .type2,
            0x09 => .classic_mini,
            0x08, 0x28, 0x88 => .classic_1k,
            0x18, 0x38 => .classic_4k,
            else => if (self.sak & 0x20 != 0) .iso14443_4 else .other,
        };
    }
};

pub const Change = enum { arrived, left };
/// What became of the message that is shared by tap: the phone has it, may have it or left before
/// its end, or the chip failed.
pub const CardEvent = enum(u8) { read_complete, read_unconfirmed, read_partial, failed };

/// The device as a tag. A thread has all of it, and the bus, until it is stopped.
const Listener = struct {
    card: type4.Card = .{},
    is_on: bool = false,
    phase: enum { alone, near, selected, asleep, done } = .alone,
    /// How long ago the whole message was sent.
    given_us: u32 = 0,
    thread: ?std.Thread = null,
    is_stopping: std.atomic.Value(bool) = .init(false),
    /// 0, or one more than the number of a CardEvent.
    event: std.atomic.Value(u8) = .init(0),

    fn say(self: *Listener, event: CardEvent) void {
        self.event.store(@backingInt(event) + 1, .release);
    }
};

/// The chip on a bus: spidev, or the tests' chip and tag.
fn DeviceOn(comptime Bus: type) type {
    return struct {
        const Self = @This();

        bus: Bus,
        /// The measured supply, for `--check`, in steps of 23.4 mV.
        supply: u8 = 0,
        tag: ?Tag = null,
        misses: u8 = 0,
        /// What the chip is set up for.
        technology: Technology = .nfc_a,
        /// The next look without a tag of NFC-A is also for a FeliCa card.
        is_felica_next: bool = false,
        /// Looks in a row at which several tags of a technology answered at once. Each technology has
        /// its own count, as a look for the one says nothing about the other.
        collisions: std.EnumArray(Technology, u8) = .initFill(0),
        listener: Listener = .{},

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

        /// Sets the chip up for tags of a technology. The field stays as it is, so a card doesn't have
        /// to start anew.
        fn use(self: *Self, technology: Technology) !void {
            const profile: Profile = .of(technology);
            try self.command(.stop_all);
            try self.writeRegisters(.mode, &.{profile.mode});
            try self.writeRegisters(.bit_rate, &.{profile.bit_rate});
            try self.writeRegisters(.receiver, &profile.receiver);
            for (profile.correlator, 0x0C..) |value, address| try self.writeSecond(@intCast(address), value);
            self.technology = technology;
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
            try self.use(.nfc_a);
            // The shape of the field where its modulation begins and ends.
            for ([_][2]u8{ .{ 0x30, 0x40 }, .{ 0x31, 0x03 }, .{ 0x32, 0x40 }, .{ 0x33, 0x03 } }) |pair| {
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

        const Frame = enum { short, anticollision, standard, write, felica };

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
                .short, .standard, .felica => 0,
            }});
            // Only the answers to these frames end with a CRC.
            try self.writeRegisters(.auxiliary, &.{if (frame == .standard or frame == .felica) 0 else no_crc_check});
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
                .standard, .write, .felica => .transmit_with_crc,
            });
            // The four bits that answer a write can count as a broken byte. They say themselves
            // whether it worked, and the page is read back later.
            const errors = if (frame == .write) 0 else interrupt.receive_errors;
            const seen = try self.waitFor(interrupt.receive_end | interrupt.collision | interrupt.no_response | errors, longest_ms + 3);
            if (seen & interrupt.collision != 0) return error.Collision;
            if (seen & errors != 0) return error.BadAnswer;
            if (seen & interrupt.receive_end == 0) {
                // The chip may not say when a FeliCa answer ends. Then it is in the FIFO all the same.
                if (frame != .felica or seen & interrupt.no_response != 0) return null;
            }
            var status: [2]u8 = undefined;
            try self.readRegisters(.fifo_status, &status);
            const waiting = @as(usize, status[0]) | @as(usize, status[1] & 0xC0) << 2;
            const count = @min(waiting, out.len);
            if (frame == .felica and count < out.len) return null;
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

        /// The ID of a FeliCa card, once the chip is set up for them.
        fn pollFelica(self: *Self) !?Tag {
            var buffer: [felica_answer_len]u8 = undefined;
            // The last slot begins 6 ms after the request.
            const answer = try self.transceive(.felica, &felica_request, &buffer, 10) orelse return null;
            // The request asks for nothing more, so any other length is a broken answer.
            if (answer[0] != felica_answer_len or answer[1] != 0x01) return error.BadAnswer;
            var tag: Tag = .{ .technology = .nfc_f };
            tag.uid.len = 8;
            @memcpy(tag.uid.bytes[0..8], answer[2..10]);
            return tag;
        }

        /// The tag of one technology that answers now. It counts the looks at which several did.
        fn ask(self: *Self, technology: Technology) !?Tag {
            const found = switch (technology) {
                .nfc_a => self.select(),
                .nfc_f => self.pollFelica(),
            };
            const count = self.collisions.getPtr(technology);
            count.* = if (found) |_| 0 else |err| if (err == error.Collision) count.* +| 1 else 0;
            return found;
        }

        /// Looks for any tag. One of NFC-A comes first, as it may have a message. A phone can be both.
        fn find(self: *Self) !?Tag {
            if (self.technology != .nfc_a) try self.use(.nfc_a);
            if (try self.ask(.nfc_a)) |tag| return tag;
            defer self.is_felica_next = !self.is_felica_next;
            if (!self.is_felica_next) return null;
            try self.use(.nfc_f);
            return self.ask(.nfc_f);
        }

        /// The tag that answers now. An answer that got lost is no error, as the next look asks again.
        fn look(self: *Self) ?Tag {
            const found = if (self.tag) |*tag| self.ask(tag.technology) else self.find();
            const tag = found catch |err| {
                std.log.debug("nfc: {t}", .{err});
                return null;
            };
            if (tag != null) self.collisions = .initFill(0);
            return tag;
        }

        /// Several tags are in the field, and none was picked: nobody could tell which one it is.
        pub fn hasSeveral(self: *const Self) bool {
            return self.tag == null and std.mem.max(u8, &self.collisions.values) >= collisions_needed;
        }

        /// Reads four pages.
        fn readPages(self: *Self, first: u8, out: *[16]u8) !void {
            const answer = try self.transceive(.standard, &.{ 0x30, first }, out, 8) orelse return error.TagLost;
            if (answer.len != 16) return error.TagLost;
        }

        /// Whether the tag from before is still the one that is selected.
        fn isStillThere(self: *Self, tag: *const Tag) bool {
            if (tag.kind() != .type2 or tag.uid.len != 7) return false;
            var pages: [16]u8 = undefined;
            self.readPages(0, &pages) catch return false;
            return std.mem.eql(u8, pages[0..3], tag.uid.bytes[0..3]) and std.mem.eql(u8, pages[4..8], tag.uid.bytes[3..7]);
        }

        /// Whether the chip still has its field on and the settings of a reader.
        fn isReader(self: *Self) !bool {
            const wanted = operation.oscillator | operation.receiver | operation.transmitter;
            if (try self.read1(.operation_control) & wanted != wanted) return false;
            return try self.read1(.mode) == Profile.of(self.technology).mode;
        }

        /// The chip forgets its settings when its power fails for a moment, such as when the cap is
        /// moved. It would never find a tag again, so it is started anew.
        fn keepReader(self: *Self) !void {
            // A single look can be disturbed, as the display is on the same bus.
            for (0..3) |_| {
                if (self.isReader() catch false) return;
                self.bus.sleep(1000);
            }
            std.log.info("nfc: the chip lost its settings and starts again", .{});
            try self.turnOn();
        }

        /// A tag that arrived or left since the last call. None while the device is a tag itself. After
        /// an error the chip is off, until turnOn.
        pub fn update(self: *Self) !?Change {
            if (self.listener.is_on) return null;
            if (self.tag) |*tag| {
                if (self.isStillThere(tag)) {
                    self.misses = 0;
                    return null;
                }
                if (self.look()) |other| {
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
            const found = self.look() orelse {
                try self.keepReader();
                return null;
            };
            self.tag = found;
            std.log.info("nfc: {t} with an ID of {d} bytes, SAK 0x{X:0>2}", .{ found.kind(), found.uid.len, found.sak });
            return .arrived;
        }

        /// Reads the memory of the tag: its header, the data area as its CC gives the size, and
        /// the lock bits after it.
        pub fn read(self: *Self, out: []u8) ![]u8 {
            const tag = if (self.tag) |*here| here else return error.TagLost;
            if (tag.kind() != .type2) return error.Unreadable;
            // Another tag of the same kind may have taken its place.
            if (!self.isStillThere(tag)) {
                const again = try self.select() orelse return error.TagLost;
                if (!std.mem.eql(u8, again.uid.slice(), tag.uid.slice())) return error.TagLost;
            }
            var pages: [16]u8 = undefined;
            var total: usize = pages.len;
            var at: usize = 0;
            while (at < total) : (at += pages.len) {
                try self.readPages(@intCast(at / type2.page_size), &pages);
                @memcpy(out[at..][0..@min(pages.len, out.len - at)], pages[0..@min(pages.len, out.len - at)]);
                // Reserved bytes in the data area move its end back, and the first pages tell.
                total = @min(type2.usedPages(out[0..@min(at + pages.len, out.len)]) * type2.page_size, out.len);
            }
            return out[0..total];
        }

        /// Writes a page of the tag that is selected. One that took its place isn't, and so
        /// doesn't answer.
        pub fn writePage(self: *Self, page: usize, bytes: [type2.page_size]u8) !void {
            const tag = if (self.tag) |*here| here else return error.TagLost;
            if (tag.kind() != .type2) return error.Refused;
            var answer: [1]u8 = undefined;
            const got = self.transceive(.write, &.{ 0xA2, @intCast(page), bytes[0], bytes[1], bytes[2], bytes[3] }, &answer, 12) catch return error.TagLost;
            if ((got orelse return error.TagLost)[0] & 0x0F != acknowledge) return error.Refused;
        }

        /// Makes the chip a tag, with its own field off. `id` is the ID that phones see.
        fn listen(self: *Self, id: [4]u8) !void {
            try self.start();
            // The antenna as a tag's, and no shaping of a field that isn't there. These are the
            // chip maker's own values for a tag.
            try self.writeRegisters(.antenna_tuning, &.{ 0x00, 0xFF });
            for ([_]u8{ 0x30, 0x31, 0x32, 0x33 }) |address| try self.writeSecond(address, 0x00);
            // Before the mode, which turns the load on.
            try self.writeRegisters(.passive_modulation, &.{passive_load});
            // Begin a frame only after a clean start, so that noise isn't one (Table 38).
            try self.writeSecond(0x05, 0x40);
            // The ID, of which four bytes count, then the first answers. The chip adds the check byte.
            var identity: [16]u8 = @splat(0);
            identity[0] = load_identity;
            identity[1..5].* = id;
            identity[11..13].* = answer_to_request;
            @memset(identity[13..16], select_acknowledge);
            try self.bus.exchange(&identity);
            try self.writeRegisters(.passive_target, &.{passive_target_calls});
            // About 100 us without the receiver after each answer, in steps of 512 carrier periods.
            try self.writeRegisters(.receiver_mask_timer, &.{0x02});
            try self.writeRegisters(.timer_control, &.{0x08});
            try self.writeRegisters(.iso14443a, &.{0x00});
            // An ID of four bytes, and each frame's CRC is checked.
            try self.writeRegisters(.auxiliary, &.{0x00});
            try self.writeRegisters(.mode, &.{mode_target});
            try self.command(.stop_all);
            try self.writeRegisters(.operation_control, &.{operation.oscillator | operation.receiver | operation.watch_field});
            _ = try self.interrupts();
            // A field that is there already gives no interrupt.
            self.listener.phase = if (try self.read1(.auxiliary_display) & other_field_near != 0) .near else .alone;
            try self.command(.sense);
        }

        /// Sends an answer as a tag. The chip loads its antenna to do so.
        fn sendAnswer(self: *Self, frame: []const u8) !void {
            try self.command(.clear_fifo);
            var bytes: [1 + type4.max_frame]u8 = undefined;
            bytes[0] = load_fifo;
            @memcpy(bytes[1..][0..frame.len], frame);
            try self.bus.exchange(bytes[0 .. frame.len + 1]);
            var length: [2]u8 = undefined;
            std.mem.writeInt(u16, &length, @intCast(frame.len << 3), .big);
            try self.writeRegisters(.transmit_length, &length);
            try self.command(.transmit_with_crc);
        }

        /// The phone put the tag to sleep. The chip answers the call that wakes every tag.
        fn fallAsleep(self: *Self) !void {
            self.listener.phase = .asleep;
            try self.writeRegisters(.passive_target, &.{passive_target_calls});
            try self.command(.sleep);
            try self.command(.unmask_receiver);
        }

        /// The whole message was sent. The chip answers nobody any more.
        fn finishCard(self: *Self, event: CardEvent) !void {
            self.listener.phase = .done;
            try self.command(.stop_all);
            try self.writeRegisters(.operation_control, &.{operation.oscillator});
            self.listener.say(event);
        }

        /// Takes a frame of the phone from the FIFO, and answers it.
        fn takeFrame(self: *Self) !void {
            var status: [2]u8 = undefined;
            try self.readRegisters(.fifo_status, &status);
            const count = @as(usize, status[0]) | @as(usize, status[1] & 0xC0) << 2;
            // The last two bytes are the CRC, which the chip has checked.
            if (count <= 2 or count > type4.max_frame) {
                try self.command(.clear_fifo);
                return self.command(.unmask_receiver);
            }
            var bytes: [1 + type4.max_frame]u8 = @splat(0);
            bytes[0] = read_fifo;
            try self.bus.exchange(bytes[0 .. count + 1]);
            switch (self.listener.card.receive(bytes[1..][0 .. count - 2])) {
                .none => try self.command(.unmask_receiver),
                .frame => |frame| try self.sendAnswer(frame),
                .last => |frame| {
                    try self.sendAnswer(frame);
                    _ = try self.waitFor(interrupt.transmit_end, 3);
                    try self.fallAsleep();
                },
                .halt => try self.fallAsleep(),
            }
        }

        /// Looks at the chip once, and does what the phone asks.
        fn serve(self: *Self) !void {
            const listener = &self.listener;
            var seen = try self.interrupts();
            if (seen & interrupt.left != 0) {
                std.log.info("nfc: the phone's field went, as a tag the chip was {t}", .{listener.phase});
                // The last word of the phone may have come since the look before.
                if (seen & interrupt.receive_end != 0 and seen & interrupt.spoiled == 0 and listener.phase == .selected) try self.takeFrame();
                seen &= ~interrupt.receive_end;
                if (listener.card.isRead()) return self.finishCard(.read_complete);
                // It left without a word after the end, so the end may have been lost.
                if (listener.card.was_given) return self.finishCard(.read_unconfirmed);
                if (listener.card.isTouched()) listener.say(.read_partial);
                listener.card.reset();
                listener.phase = .alone;
                try self.command(.stop_all);
                try self.writeRegisters(.passive_target, &.{passive_target_calls});
                try self.command(.sense);
            }
            if (seen & interrupt.near != 0) {
                listener.phase = .near;
                std.log.info("nfc: a phone's field is here", .{});
            }
            if (seen & interrupt.selected != 0) {
                listener.card.reset();
                listener.given_us = 0;
                listener.phase = .selected;
                try self.writeRegisters(.passive_target, &.{passive_target_selected});
            }
            if (seen & interrupt.receive_end != 0 and listener.phase == .selected) {
                if (seen & interrupt.spoiled != 0) {
                    // The phone sends it again.
                    try self.command(.clear_fifo);
                    try self.command(.unmask_receiver);
                } else try self.takeFrame();
            }
            if (listener.card.isRead()) return self.finishCard(.read_complete);
            if (listener.given_us >= read_grace_us) try self.finishCard(.read_unconfirmed);
        }

        /// One look at the chip, and the pause after it.
        fn tend(self: *Self) !void {
            try self.serve();
            const pause: u32 = if (self.listener.phase == .alone) look_alone_us else look_near_us;
            if (self.listener.card.isGiven()) self.listener.given_us += pause;
            self.bus.sleep(pause);
        }

        /// The thread of a tag, until its message was read or it is stopped.
        fn keepCard(self: *Self) void {
            while (!self.listener.is_stopping.load(.acquire) and self.listener.phase != .done) {
                self.tend() catch return self.listener.say(.failed);
            }
        }

        /// Makes the device a tag with this message, until turnOff. Its own field is off meanwhile.
        pub fn startCard(self: *Self, message: []const u8, id: [4]u8) !void {
            self.turnOff();
            errdefer self.turnOff();
            self.listener.card = try .init(message);
            self.listener.given_us = 0;
            self.listener.is_stopping.store(false, .release);
            self.listener.event.store(0, .release);
            try self.listen(id);
            self.listener.is_on = true;
            if (Bus.has_thread) self.listener.thread = try std.Thread.spawn(.{ .stack_size = 256 * 1024 }, keepCard, .{self});
        }

        /// What became of the message since the last call.
        pub fn cardEvent(self: *Self) ?CardEvent {
            // Without a thread, as in most tests, the looks happen here.
            if (!Bus.has_thread and self.listener.is_on) for (0..100) |_| {
                if (self.listener.phase == .done or self.listener.event.load(.acquire) != 0) break;
                self.tend() catch self.listener.say(.failed);
            };
            const event = self.listener.event.swap(0, .acq_rel);
            return if (event == 0) null else @fromBackingInt(event - 1);
        }

        /// Turns the field and the chip off, also as a tag. A tag that was here has to be found again.
        pub fn turnOff(self: *Self) void {
            self.listener.is_stopping.store(true, .release);
            if (self.listener.thread) |thread| thread.join();
            self.listener.thread = null;
            self.listener.is_on = false;
            self.command(.stop_all) catch {};
            self.writeRegisters(.operation_control, &.{0}) catch {};
            self.tag = null;
            self.misses = 0;
            self.collisions = .initFill(0);
        }

        /// Starts the chip again after turnOff, with its field on.
        pub fn turnOn(self: *Self) !void {
            errdefer self.turnOff();
            // Without the cap every register can read as anything, also as another reader's field.
            if (!isSt25r3916(try self.read1(.identity))) return error.NotFound;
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
/// the tag answers to each frame. As a tag itself it has a phone near it.
pub const FakeChip = struct {
    registers: [64]u8 = @splat(0),
    second: [64]u8 = @splat(0),
    fifo: [512]u8 = undefined,
    fifo_len: usize = 0,
    seen: u32 = 0,
    memory: ?[]u8 = null,
    uid: [7]u8 = .{ 0x04, 1, 2, 3, 4, 5, 6 },
    sak: u8 = 0,
    /// The tag: asleep, called, or selected.
    state: enum { idle, ready, half, selected } = .idle,
    writes: usize = 0,
    has_other_field: bool = false,
    /// A second tag answers at the same time.
    has_second_tag: bool = false,
    /// A FeliCa card: its ID, and what it can do.
    felica: ?[16]u8 = null,
    /// The length that its answer says it has.
    felica_len: u8 = felica_answer_len,
    /// A second FeliCa card answers in the same time slot.
    has_second_felica: bool = false,
    /// The chip doesn't say that the answer of the FeliCa card has ended.
    loses_end: bool = false,
    /// The cap is off, and the bus reads zeros.
    is_unplugged: bool = false,
    /// How many writes the tag takes until it has moved away.
    writes_left: ?usize = null,
    /// What the chip says of itself as a tag.
    identity: [15]u8 = @splat(0),
    phone: ?*Phone = null,
    phone_state: enum { away, near, selected, asleep } = .away,
    /// The chip answers calls for tags.
    is_sensing: bool = false,
    /// The receiver takes the next frame.
    is_open: bool = false,
    /// The phone has sent a frame and waits.
    is_asked: bool = false,
    is_broken: bool = false,

    fn register(self: *FakeChip, which: Register) *u8 {
        return &self.registers[@backingInt(which)];
    }

    fn answer(self: *FakeChip, bytes: []const u8, has_crc: bool) void {
        const checks_crc = self.register(.auxiliary).* & no_crc_check == 0;
        @memcpy(self.fifo[0..bytes.len], bytes);
        self.fifo_len = bytes.len + @as(usize, if (has_crc) 2 else 0);
        self.seen |= if (checks_crc and !has_crc) 0x8000 else interrupt.receive_end;
    }

    /// The chip is a tag, and its own field is off.
    fn isTag(self: *FakeChip) bool {
        return self.register(.mode).* == mode_target and self.register(.operation_control).* == 0xC3;
    }

    /// What the phone does between two looks at the chip.
    fn movePhone(self: *FakeChip) void {
        const phone = self.phone orelse return;
        if (!self.isTag()) return;
        if (phone.hasLeft()) {
            if (self.phone_state != .away) self.seen |= interrupt.left;
            self.phone_state = .away;
            return;
        }
        switch (self.phone_state) {
            .away => {
                self.seen |= interrupt.near;
                self.phone_state = .near;
            },
            .near => if (self.is_sensing and self.register(.passive_target).* & 0x01 == 0) {
                self.seen |= 0x01;
                self.phone_state = .selected;
                self.is_open = true;
                self.is_asked = false;
            },
            .asleep => {},
            .selected => {
                if (self.is_asked) {
                    self.is_asked = false;
                    return phone.hear(null);
                }
                const frame = phone.send() orelse return;
                self.is_asked = true;
                // The chip would take a frame for a call, or miss it.
                if (self.register(.passive_target).* & 0x01 == 0 or !self.is_open) return;
                self.is_open = false;
                @memcpy(self.fifo[0..frame.len], frame);
                @memcpy(self.fifo[frame.len..][0..2], &[_]u8{ 0xAA, 0x55 });
                self.fifo_len = frame.len + 2;
                self.seen |= interrupt.receive_end | @as(u32, if (phone.isMute()) 0x8000 else 0);
            },
        }
    }

    /// The tag's answer goes to the phone, as long as the FIFO and the length say the same.
    fn answerPhone(self: *FakeChip) void {
        const length = std.mem.readInt(u16, self.registers[@backingInt(Register.transmit_length)..][0..2], .big);
        self.seen |= interrupt.transmit_end;
        self.is_open = true;
        if (!self.is_asked or length != self.fifo_len * 8) return;
        self.is_asked = false;
        self.phone.?.hear(self.fifo[0..self.fifo_len]);
        self.fifo_len = 0;
    }

    fn silence(self: *FakeChip) void {
        self.state = .idle;
        self.seen |= interrupt.no_response;
    }

    /// What a FeliCa card says to a chip that has all the settings for it.
    fn answerFelica(self: *FakeChip, sent: []const u8) void {
        const card = self.felica orelse return self.silence();
        const profile: Profile = .of(.nfc_f);
        const is_set_up = self.register(.bit_rate).* == profile.bit_rate and
            std.mem.eql(u8, self.registers[@backingInt(Register.receiver)..][0..4], &profile.receiver) and
            std.mem.eql(u8, self.second[0x0C..0x0E], &profile.correlator);
        if (!is_set_up or !std.mem.eql(u8, sent, &felica_request)) return self.silence();
        if (self.has_second_felica) {
            self.seen |= interrupt.collision;
            return;
        }
        self.answer(&([_]u8{ self.felica_len, 0x01 } ++ card), true);
        if (self.loses_end) self.seen &= ~interrupt.receive_end;
    }

    fn transmit(self: *FakeChip, which: Command) void {
        const both = operation.receiver | operation.transmitter;
        if (self.register(.operation_control).* & both != both) return self.silence();
        const sent = self.fifo[0..self.fifo_len];
        if (self.register(.mode).* == Profile.of(.nfc_f).mode) return self.answerFelica(sent);
        const memory = self.memory orelse return self.silence();
        if (self.writes_left == 0) return self.silence();
        if (which == .transmit_wupa) {
            if (self.state != .idle) return self.silence();
            self.state = .ready;
            return self.answer(&.{ 0x44, 0x00 }, false);
        }
        if (sent.len >= 2 and (sent[0] == 0x93 or sent[0] == 0x95)) {
            const is_first = sent[0] == 0x93;
            const part: [4]u8 = if (is_first) .{ 0x88, self.uid[0], self.uid[1], self.uid[2] } else self.uid[3..7].*;
            if (sent[1] == 0x20 and self.has_second_tag) {
                self.seen |= interrupt.collision;
                return;
            }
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
            .set_default => {
                self.registers = @splat(0);
                self.is_sensing = false;
            },
            .sense => self.is_sensing = true,
            .sleep => self.phone_state = .asleep,
            .unmask_receiver => self.is_open = true,
            .clear_fifo => self.fifo_len = 0,
            .field_on => if (self.has_other_field) {
                self.seen |= interrupt.other_field;
            } else {
                self.register(.operation_control).* |= operation.transmitter;
                self.seen |= interrupt.field_ready;
            },
            .transmit_wupa, .transmit_with_crc, .transmit_without_crc => if (self.isTag()) self.answerPhone() else self.transmit(which),
            else => {},
        }
    }

    fn readAt(self: *FakeChip, address: usize) u8 {
        return switch (address) {
            @backingInt(Register.identity) => 0x2A,
            @backingInt(Register.fifo_status) => @truncate(self.fifo_len),
            @backingInt(Register.fifo_status) + 1 => @intCast(self.fifo_len >> 8 << 6),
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
        const has_thread = false;

        chip: *FakeChip,

        fn sleep(_: Bus, _: u32) void {}

        fn exchange(self: Bus, bytes: []u8) !void {
            const chip = self.chip;
            const first = bytes[0];
            const rest = bytes[1..];
            if (chip.is_broken) return error.Broken;
            if (chip.is_unplugged) return @memset(bytes, 0);
            if (first == readCommand(@backingInt(Register.interrupts))) chip.movePhone();
            if (first == load_identity) {
                chip.identity = rest[0..15].*;
            } else if (first == second_bank) {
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
    try std.testing.expectEqual(null, try device.update());
    var buffer: [type2.max_bytes]u8 = undefined;
    chip.memory = type2.blank(.ntag213, chip.uid, &buffer);
    try std.testing.expectEqual(Change.arrived, (try device.update()).?);
    try std.testing.expectEqual(null, try device.update());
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
    try std.testing.expectEqual(null, try device.update());
    _ = try device.read(&out);
    chip.memory = null;
    for (0..misses_allowed) |_| try std.testing.expectEqual(null, try device.update());
    try std.testing.expectEqual(Change.left, (try device.update()).?);
    try std.testing.expectError(error.TagLost, device.read(&out));
}

test "a tag with reserved bytes in its data area is read to its end" {
    var chip: FakeChip = .{};
    var device = try startFake(&chip);
    var buffer: [type2.max_bytes]u8 = undefined;
    const tag = type2.reservedTag(&buffer);
    @memcpy(tag[0..3], chip.uid[0..3]);
    @memcpy(tag[4..8], chip.uid[3..7]);
    chip.memory = tag;
    try std.testing.expectEqual(Change.arrived, (try device.update()).?);
    var out: [type2.max_bytes]u8 = undefined;
    // The size in its CC alone would end eight bytes before.
    try std.testing.expectEqualSlices(u8, tag, try device.read(&out));
}

test "a tag that takes the place of another gets nothing meant for it" {
    var chip: FakeChip = .{};
    var device = try startFake(&chip);
    var buffer: [type2.max_bytes]u8 = undefined;
    chip.memory = type2.blank(.ntag213, chip.uid, &buffer);
    try std.testing.expectEqual(Change.arrived, (try device.update()).?);
    chip.uid[6] = 0x77;
    chip.memory = type2.blank(.ntag213, chip.uid, &buffer);
    chip.state = .idle;
    try std.testing.expectError(error.TagLost, device.writePage(4, .{ 1, 2, 3, 4 }));
    try std.testing.expectEqual(0, chip.writes);
    var out: [type2.max_bytes]u8 = undefined;
    try std.testing.expectError(error.TagLost, device.read(&out));
    try std.testing.expectEqual(Change.left, (try device.update()).?);
    try std.testing.expectEqual(Change.arrived, (try device.update()).?);
    try std.testing.expectEqualSlices(u8, &chip.uid, device.tag.?.uid.slice());
}

test "a tag of another type arrives but can't be read, and another field is respected" {
    var chip: FakeChip = .{ .sak = 0x20 };
    var device = try startFake(&chip);
    var buffer: [type2.max_bytes]u8 = undefined;
    chip.memory = type2.blank(.ntag213, chip.uid, &buffer);
    try std.testing.expectEqual(Change.arrived, (try device.update()).?);
    try std.testing.expectEqual(null, try device.update());
    var out: [type2.max_bytes]u8 = undefined;
    try std.testing.expectError(error.Unreadable, device.read(&out));
    device.turnOff();
    try std.testing.expectEqual(0, chip.register(.operation_control).*);
    chip = .{ .has_other_field = true };
    try std.testing.expectError(error.OtherField, startFake(&chip));
}

/// A bus with a thread of its own for the tag, as on the device, and the stand-in for the chip.
const ThreadBus = struct {
    const has_thread = true;

    inner: FakeChip.Bus,

    fn exchange(self: ThreadBus, bytes: []u8) !void {
        try self.inner.exchange(bytes);
    }

    fn sleep(_: ThreadBus, _: u32) void {}
};

const test_card_id = [4]u8{ 0x08, 0x11, 0x22, 0x33 };

test "a card of another kind is named and read no further, and only a FeliCa card needs its own look" {
    // Its first answers as they come from the air: the SAK of NFC-A, or the answer of a FeliCa card.
    for ([_]struct { u8, Kind }{
        .{ 0x00, .type2 },      .{ 0x09, .classic_mini }, .{ 0x08, .classic_1k }, .{ 0x88, .classic_1k },
        .{ 0x18, .classic_4k }, .{ 0x20, .iso14443_4 },   .{ 0x60, .iso14443_4 }, .{ 0x10, .other },
    }) |case| {
        const sak, const kind = case;
        const tag: Tag = .{ .sak = sak };
        try std.testing.expectEqual(kind, tag.kind());
    }
    const card = [16]u8{ 0x01, 0x10, 0x20, 0x30, 0x40, 0x50, 0x60, 0x70, 0, 0, 0, 0, 0, 0, 0, 0 };
    for ([_]bool{ false, true }) |loses_end| {
        var chip: FakeChip = .{ .felica = card, .loses_end = loses_end };
        var device = try startFake(&chip);
        try std.testing.expectEqual(null, try device.update());
        try std.testing.expectEqual(Change.arrived, (try device.update()).?);
        try std.testing.expectEqual(Kind.felica, device.tag.?.kind());
        try std.testing.expectEqualSlices(u8, card[0..8], device.tag.?.uid.slice());
        // It stays, isn't read or written, and the field stayed on.
        for (0..5) |_| try std.testing.expectEqual(null, try device.update());
        var out: [type2.max_bytes]u8 = undefined;
        try std.testing.expectError(error.Unreadable, device.read(&out));
        try std.testing.expectError(error.Refused, device.writePage(4, .{ 1, 2, 3, 4 }));
        try std.testing.expect(chip.hasField());
        // It leaves, and the tag that comes next is read.
        chip.felica = null;
        var buffer: [type2.max_bytes]u8 = undefined;
        chip.memory = type2.blank(.ntag213, chip.uid, &buffer);
        for (0..misses_allowed) |_| try std.testing.expectEqual(null, try device.update());
        try std.testing.expectEqual(Change.left, (try device.update()).?);
        try std.testing.expectEqual(Change.arrived, (try device.update()).?);
        try std.testing.expectEqual(Kind.type2, device.tag.?.kind());
        _ = try device.read(&out);
    }
}

test "two tags at once are said, and neither is picked" {
    var chip: FakeChip = .{ .has_second_tag = true };
    var device = try startFake(&chip);
    var buffer: [type2.max_bytes]u8 = undefined;
    chip.memory = type2.blank(.ntag213, chip.uid, &buffer);
    try std.testing.expectEqual(null, try device.update());
    // Once can be noise.
    try std.testing.expect(!device.hasSeveral());
    try std.testing.expectEqual(null, try device.update());
    try std.testing.expect(device.hasSeveral());
    try std.testing.expectError(error.TagLost, device.writePage(4, .{ 1, 2, 3, 4 }));
    chip.has_second_tag = false;
    try std.testing.expectEqual(Change.arrived, (try device.update()).?);
    try std.testing.expect(!device.hasSeveral());
    // One that comes to the tag that was picked changes nothing.
    chip.has_second_tag = true;
    for (0..5) |_| try std.testing.expectEqual(null, try device.update());
    try std.testing.expectEqualSlices(u8, &chip.uid, device.tag.?.uid.slice());
}

test "two FeliCa cards at once are said too, and a broken answer is no card" {
    const card = [16]u8{ 0x01, 0x10, 0x20, 0x30, 0x40, 0x50, 0x60, 0x70, 0, 0, 0, 0, 0, 0, 0, 0 };
    var chip: FakeChip = .{ .felica = card, .has_second_felica = true };
    var device = try startFake(&chip);
    // Every second look is for them, and once can be noise.
    for (0..3) |_| {
        try std.testing.expectEqual(null, try device.update());
        try std.testing.expect(!device.hasSeveral());
    }
    for (0..5) |_| {
        try std.testing.expectEqual(null, try device.update());
        try std.testing.expect(device.hasSeveral());
    }
    // Both go, and the advice with them. Then one comes alone.
    chip.felica = null;
    for (0..2) |_| try std.testing.expectEqual(null, try device.update());
    try std.testing.expect(!device.hasSeveral());
    chip.felica = card;
    chip.has_second_felica = false;
    // An answer that names more or fewer bytes than were asked for.
    for ([_]u8{ 0, 17, 19, 25, 255 }) |length| {
        chip.felica_len = length;
        for (0..4) |_| try std.testing.expectEqual(null, try device.update());
    }
    chip.felica_len = felica_answer_len;
    const arrived = for (0..2) |_| {
        if (try device.update()) |change| break change;
    } else null;
    try std.testing.expectEqual(Change.arrived, arrived.?);
    try std.testing.expectEqual(Kind.felica, device.tag.?.kind());
    try std.testing.expect(!device.hasSeveral());
}

test "a chip that lost its settings starts again, and one that is gone is said" {
    var chip: FakeChip = .{};
    var device = try startFake(&chip);
    var buffer: [type2.max_bytes]u8 = undefined;
    // While nothing is here, and while the chip is set up for FeliCa.
    for (1..3) |looks| {
        for (0..looks) |_| try std.testing.expectEqual(null, try device.update());
        chip.registers = @splat(0);
        chip.second = @splat(0);
        try std.testing.expect(!chip.hasField());
        try std.testing.expectEqual(null, try device.update());
        try std.testing.expect(chip.hasField());
    }
    chip.memory = type2.blank(.ntag213, chip.uid, &buffer);
    try std.testing.expectEqual(Change.arrived, (try device.update()).?);
    // While a tag is here, it leaves and is found again.
    chip.registers = @splat(0);
    chip.state = .idle;
    for (0..misses_allowed) |_| try std.testing.expectEqual(null, try device.update());
    try std.testing.expectEqual(Change.left, (try device.update()).?);
    try std.testing.expectEqual(null, try device.update());
    try std.testing.expectEqual(Change.arrived, (try device.update()).?);
    // The cap comes off, and is back.
    chip.is_unplugged = true;
    for (0..misses_allowed) |_| try std.testing.expectEqual(null, try device.update());
    try std.testing.expectEqual(Change.left, (try device.update()).?);
    try std.testing.expectError(error.NotFound, device.update());
    try std.testing.expectError(error.NotFound, device.turnOn());
    chip.is_unplugged = false;
    chip.registers = @splat(0);
    chip.state = .idle;
    try device.turnOn();
    try std.testing.expectEqual(Change.arrived, (try device.update()).?);
}

test "a phone reads the message from the chip, also with lost and repeated frames" {
    var message: [868]u8 = undefined;
    for (&message, 0..) |*byte, index| byte.* = @truncate(index * 13);
    for ([_]Phone{
        .{},
        .{ .frame_code = 2, .part = 5 },
        .{ .deaf_every = 4 },
        .{ .mute_every = 3 },
        .{ .deaf_every = 3, .repeats_blocks = true, .frame_code = 5 },
    }) |kind| {
        var phone = kind;
        var chip: FakeChip = .{ .phone = &phone };
        var device = try startFake(&chip);
        // As a reader the chip doesn't notice the phone.
        try std.testing.expectEqual(null, device.cardEvent());
        try std.testing.expect(chip.hasField());
        try device.startCard(&message, test_card_id);
        try std.testing.expect(!chip.hasField());
        // The ID, then the first answers as the chip keeps them.
        try std.testing.expectEqualSlices(u8, &test_card_id, chip.identity[0..4]);
        try std.testing.expectEqualSlices(u8, &.{ 0x04, 0x00, 0x20, 0x20, 0x20 }, chip.identity[10..15]);
        try std.testing.expectEqual(null, try device.update());
        const event = for (0..50) |_| {
            try std.testing.expect(!chip.hasField());
            if (device.cardEvent()) |event| break event;
        } else null;
        try std.testing.expectEqual(CardEvent.read_complete, event.?);
        try std.testing.expectEqualSlices(u8, &message, phone.text());
        // Read once, it answers nobody any more.
        try std.testing.expect(!chip.isTag());
        try std.testing.expectEqual(null, device.cardEvent());
        // The reader is as it was, and finds a tag.
        device.turnOff();
        try device.turnOn();
        try std.testing.expect(chip.hasField());
        var buffer: [type2.max_bytes]u8 = undefined;
        chip.memory = type2.blank(.ntag213, chip.uid, &buffer);
        try std.testing.expectEqual(Change.arrived, (try device.update()).?);
    }
}

test "a phone that leaves too soon is said, and the next one reads the message" {
    var phone: Phone = .{ .leaves_after = 6 };
    var chip: FakeChip = .{ .phone = &phone };
    var device = try startFake(&chip);
    try device.startCard("Doors open at 6", test_card_id);
    try std.testing.expectEqual(CardEvent.read_partial, device.cardEvent().?);
    try std.testing.expectEqual(null, device.cardEvent());
    phone = .{};
    try std.testing.expectEqual(CardEvent.read_complete, device.cardEvent().?);
    try std.testing.expectEqualStrings("Doors open at 6", phone.text());
}

test "a message whose end may be lost isn't said to be read, and one that arrived isn't given twice" {
    var phone: Phone = .{ .deaf_every = 7, .leaves_after = 7 };
    var chip: FakeChip = .{ .phone = &phone };
    // The seventh answer is the whole message. The phone doesn't hear it and leaves.
    var device = try startFake(&chip);
    try device.startCard("Hi there", test_card_id);
    try std.testing.expectEqual(CardEvent.read_unconfirmed, device.cardEvent().?);
    try std.testing.expectEqualStrings("", phone.text());
    try std.testing.expect(!chip.isTag());

    // It got the message and says no more: with its field on, and gone at once.
    for ([_]Phone{ .{ .ending = .silence }, .{ .leaves_after = 7 } }) |kind| {
        phone = kind;
        chip = .{ .phone = &phone };
        device = try startFake(&chip);
        try device.startCard("Hi there", test_card_id);
        const event = for (0..100) |_| {
            if (device.cardEvent()) |event| break event;
        } else null;
        try std.testing.expectEqual(CardEvent.read_unconfirmed, event.?);
        try std.testing.expectEqualStrings("Hi there", phone.text());
    }

    // It misses the end, asks again, and then ends the exchange. Or it goes on after the end.
    for ([_]Phone{ .{ .deaf_every = 7 }, .{ .deaf_every = 7, .repeats_blocks = true }, .{ .ending = .check }, .{ .ending = .again } }) |kind| {
        phone = kind;
        chip = .{ .phone = &phone };
        device = try startFake(&chip);
        try device.startCard("Hi there", test_card_id);
        try std.testing.expectEqual(CardEvent.read_complete, device.cardEvent().?);
        for (0..10) |_| try std.testing.expectEqual(null, device.cardEvent());
        try std.testing.expectEqual(1, phone.reads);
        try std.testing.expectEqualStrings("Hi there", phone.text());
    }

    // Its last word and the end of its field come between two looks at the chip.
    phone = .{ .ending = .silence };
    chip = .{ .phone = &phone };
    device = try startFake(&chip);
    try device.startCard("Hi there", test_card_id);
    while (!device.listener.card.isGiven()) try device.tend();
    @memcpy(chip.fifo[0..3], &[_]u8{ 0xC2, 0xAA, 0x55 });
    chip.fifo_len = 3;
    chip.seen |= interrupt.receive_end | interrupt.left;
    try std.testing.expectEqual(CardEvent.read_complete, device.cardEvent().?);
}

test "a chip that stops answering is said, and a message that is too long is refused" {
    var chip: FakeChip = .{};
    var device = try startFake(&chip);
    try std.testing.expectError(error.TooLarge, device.startCard(&@as([type4.max_message + 1]u8, @splat(0)), test_card_id));
    try std.testing.expect(!chip.hasField());
    try device.startCard("hello", test_card_id);
    chip.is_broken = true;
    try std.testing.expectEqual(CardEvent.failed, device.cardEvent().?);
}

test "the thread serves a phone, and stops when it is told to" {
    const io = std.testing.io;
    var phone: Phone = .{ .deaf_every = 5 };
    var chip: FakeChip = .{ .phone = &phone };
    var seen: u8 = 0;
    var device = try DeviceOn(ThreadBus).probe(.{ .inner = .{ .chip = &chip } }, &seen);
    try device.startCard("Doors open at 6", test_card_id);
    const event = for (0..2000) |_| {
        if (device.cardEvent()) |event| break event;
        try io.sleep(.fromMilliseconds(1), .awake);
    } else null;
    try std.testing.expectEqual(CardEvent.read_complete, event.?);
    device.turnOff();
    try std.testing.expectEqualStrings("Doors open at 6", phone.text());
    // Nobody comes, and it is stopped.
    chip.phone = null;
    try device.startCard("hello", test_card_id);
    device.turnOff();
    try std.testing.expectEqual(null, device.cardEvent());
    try std.testing.expectEqual(0, chip.register(.operation_control).*);
}
