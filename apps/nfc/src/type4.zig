//! A message as an NFC Forum Type 4 Tag, which is what a phone reads when it is shared by tap.
//! This is the part above the chip: what the tag answers to each frame, without a radio or time.
//!
//! The phone activates the tag (RATS), then sends blocks of ISO/IEC 14443-4. I-blocks carry
//! commands, R-blocks ask for the last block again or for the next part, and S-blocks end it.
//! Block numbers of 0 and 1 in turn tell a repeated block from a new one. The commands select the
//! NDEF application, then its files: the capability container, which says how to read the tag,
//! and the message. The tag can't be written.
//!
//! An answer that went out may be lost on its way. The phone changes the block number only once it
//! has the answer, so its next new block shows that. The message counts as read from then on, and
//! isn't given again.

const std = @import("std");

/// The longest frame either side sends, with the two bytes of its CRC, which the chip adds.
pub const max_frame = 256;
/// What a block has besides its content: its first byte and the CRC.
const block_overhead = 3;
/// The longest message a card holds.
pub const max_message = 1024;
/// A phone gives up after it asked this often for the same block.
const max_repeats = 2;

const rats = 0xE0;
const deselect = 0xC2;
const chained = 0x10;

/// The answer to RATS. 0x78: frames of up to 256 bytes, and all three bytes follow. 0x80: 106
/// kbit/s only. 0x80: a frame waiting time of 8, which is 77 ms and enough for Linux without
/// ever asking for more time. 0: no node address and no card ID.
const activation = [_]u8{ 0x05, 0x78, 0x80, 0x80, 0x00 };
/// The NDEF application of version 2, by its name.
const application_id = [_]u8{ 0xD2, 0x76, 0x00, 0x00, 0x85, 0x01, 0x01 };
const capabilities_file = 0xE103;
const message_file = 0xE104;
const capabilities_size = 15;
/// The most bytes in one answer: a block of 256 with its overhead and two bytes of status.
const max_read = max_frame - block_overhead - 2;

const Status = enum(u16) {
    ok = 0x9000,
    wrong_length = 0x6700,
    no_file_selected = 0x6986,
    not_found = 0x6A82,
    wrong_parameters = 0x6A86,
    past_the_end = 0x6B00,
    /// Also for writing: the card has no command for it.
    unknown_command = 0x6D00,
    unknown_class = 0x6E00,
};

pub const Answer = union(enum) {
    /// Nothing to say. The chip waits for the next frame.
    none,
    /// A frame to send, without its CRC.
    frame: []const u8,
    /// A frame to send, and then the card sleeps until it is called again.
    last: []const u8,
    /// The card sleeps without an answer.
    halt,
};

/// The bytes that a reader's frame may have, from the number it gives in RATS.
fn frameSize(code: u4) usize {
    const sizes = [_]usize{ 16, 24, 32, 40, 48, 64, 96, 128, 256 };
    return sizes[@min(code, sizes.len - 1)];
}

pub const Card = struct {
    /// The message with its length before it, as the message file has it.
    file: [2 + max_message]u8 = undefined,
    file_len: usize = 0,
    selected: enum { nothing, application, capabilities, message } = .nothing,
    is_active: bool = false,
    /// A block arrived since the activation.
    has_block: bool = false,
    /// A command goes on in the next block.
    is_unfinished: bool = false,
    /// The number of the last block here. The first one from the phone has 0.
    number: u1 = 1,
    phone_frame: usize = max_frame,
    command: [max_frame + 8]u8 = undefined,
    command_len: usize = 0,
    response: [max_read + 2]u8 = undefined,
    response_len: usize = 0,
    /// How much of the response has gone.
    sent: usize = 0,
    /// The last block, to send it again.
    block: [max_frame]u8 = undefined,
    block_len: usize = 0,
    /// The answer to a phone that asks whether the card is still here.
    present: [1]u8 = undefined,
    /// The bytes of the message file, from its start, that were sent to the phone.
    given: usize = 0,
    /// The same once the response being sent has gone whole.
    given_next: usize = 0,
    /// Those of them that the phone has for certain.
    taken: usize = 0,
    /// How often the last block went again.
    repeats: usize = 0,
    /// The whole message was sent, now or before the phone started over.
    was_given: bool = false,

    pub fn init(message: []const u8) error{TooLarge}!Card {
        var card: Card = .{};
        if (message.len > max_message) return error.TooLarge;
        std.mem.writeInt(u16, card.file[0..2], @intCast(message.len), .big);
        @memcpy(card.file[2..][0..message.len], message);
        card.file_len = 2 + message.len;
        return card;
    }

    /// A phone selected the card, or left: the exchange starts from its beginning.
    pub fn reset(self: *Card) void {
        self.is_active = false;
        self.has_block = false;
        self.is_unfinished = false;
        self.selected = .nothing;
        self.given = 0;
        self.given_next = 0;
        self.taken = 0;
        self.repeats = 0;
    }

    /// The whole message was sent. The phone may still ask for the end again.
    pub fn isGiven(self: *const Card) bool {
        return self.given == self.file_len;
    }

    /// The phone has the whole message.
    pub fn isRead(self: *const Card) bool {
        return self.taken == self.file_len;
    }

    /// The phone showed that it has every block sent so far.
    fn confirm(self: *Card) void {
        self.taken = self.given;
        self.repeats = 0;
    }

    /// A phone found the message, whether it read it or not.
    pub fn isTouched(self: *const Card) bool {
        return self.selected != .nothing;
    }

    /// How a phone may read the tag: version 2.0, the longest answer and command, then the
    /// message file with its size, which anyone may read and nobody may write.
    fn capabilities(self: *const Card) [capabilities_size]u8 {
        const size: u16 = @intCast(@max(self.file_len, 5));
        return .{
            0x00,                capabilities_size,   0x20,            0x00, max_read,
            0x00,                0x34,                0x04,            0x06, message_file >> 8,
            message_file & 0xFF, @intCast(size >> 8), @truncate(size), 0x00, 0xFF,
        };
    }

    fn finish(self: *Card, data: []const u8, status: Status) void {
        @memcpy(self.response[0..data.len], data);
        std.mem.writeInt(u16, self.response[data.len..][0..2], @backingInt(status), .big);
        self.response_len = data.len + 2;
    }

    fn select(self: *Card, command: []const u8) Status {
        if (command.len < 5) return .wrong_length;
        const length: usize = command[4];
        if (command.len < 5 + length) return .wrong_length;
        const name = command[5..][0..length];
        if (command[2] == 0x04) {
            if (!std.mem.eql(u8, name, &application_id)) return .not_found;
            self.selected = .application;
            return .ok;
        }
        if (command[2] != 0x00) return .wrong_parameters;
        if (length != 2) return .wrong_length;
        if (self.selected == .nothing) return .not_found;
        switch (std.mem.readInt(u16, name[0..2], .big)) {
            capabilities_file => self.selected = .capabilities,
            message_file => self.selected = .message,
            else => return .not_found,
        }
        return .ok;
    }

    fn readFile(self: *Card, command: []const u8) void {
        if (command.len != 5) return self.finish("", .wrong_length);
        const container = self.capabilities();
        const file: []const u8 = switch (self.selected) {
            .nothing, .application => return self.finish("", .no_file_selected),
            .capabilities => &container,
            .message => self.file[0..self.file_len],
        };
        const offset: usize = std.mem.readInt(u16, command[2..4], .big);
        if (offset >= file.len) return self.finish("", .past_the_end);
        const asked: usize = if (command[4] == 0) 256 else command[4];
        const count = @min(asked, max_read, file.len - offset);
        self.finish(file[offset..][0..count], .ok);
        // Read from the start without a gap, so the end means all of it.
        if (self.selected == .message and offset <= self.given) self.given_next = @max(self.given, offset + count);
    }

    fn run(self: *Card) void {
        const command = self.command[0..self.command_len];
        self.sent = 0;
        // A phone may send an empty block to see whether the card is still here.
        if (command.len == 0) {
            self.response_len = 0;
            return;
        }
        if (command.len < 4 or command.len > max_frame) return self.finish("", .wrong_length);
        if (command[0] != 0) return self.finish("", .unknown_class);
        switch (command[1]) {
            0xA4 => self.finish("", self.select(command)),
            0xB0 => self.readFile(command),
            else => self.finish("", .unknown_command),
        }
    }

    fn keep(self: *Card, first: u8, content: []const u8) Answer {
        self.block[0] = first | self.number;
        @memcpy(self.block[1..][0..content.len], content);
        self.block_len = 1 + content.len;
        return .{ .frame = self.block[0..self.block_len] };
    }

    /// The next part of the response, as long as the phone's frames allow.
    fn respond(self: *Card) Answer {
        const rest = self.response[self.sent..self.response_len];
        const count = @min(rest.len, self.phone_frame - block_overhead);
        self.sent += count;
        const has_more = count < rest.len;
        if (!has_more) self.given = self.given_next;
        if (self.isGiven()) self.was_given = true;
        return self.keep(if (has_more) 0x02 | chained else 0x02, rest[0..count]);
    }

    fn repeat(self: *Card) Answer {
        self.repeats += 1;
        return if (self.block_len == 0) .none else .{ .frame = self.block[0..self.block_len] };
    }

    fn information(self: *Card, frame: []const u8) Answer {
        const number: u1 = @truncate(frame[0]);
        // The same block again: the phone didn't hear the answer. It isn't run twice.
        if (number == self.number) return self.repeat();
        self.confirm();
        // Nobody reads the message a second time.
        if (self.isRead()) return .none;
        self.number = number;
        if (!self.is_unfinished) self.command_len = 0;
        self.is_unfinished = frame[0] & chained != 0;
        const content = frame[1..];
        const count = @min(content.len, self.command.len - self.command_len);
        @memcpy(self.command[self.command_len..][0..count], content[0..count]);
        self.command_len += count;
        if (self.is_unfinished) return self.keep(0xA2, "");
        self.run();
        return self.respond();
    }

    fn receipt(self: *Card, first: u8) Answer {
        const number: u1 = @truncate(first);
        if (number == self.number) return self.repeat();
        self.confirm();
        if (self.isRead()) return .none;
        if (first & 0x10 != 0) {
            // The phone's last block never came here. This makes it send that one again.
            self.present[0] = 0xA2 | @as(u8, self.number);
            return .{ .frame = &self.present };
        }
        if (self.sent == self.response_len) return .none;
        self.number = number;
        return self.respond();
    }

    fn activate(self: *Card, parameter: u8) Answer {
        self.reset();
        self.is_active = true;
        self.number = 1;
        self.phone_frame = frameSize(@intCast(parameter >> 4));
        self.command_len = 0;
        self.response_len = 0;
        self.sent = 0;
        self.block_len = 0;
        return .{ .frame = &activation };
    }

    /// Answers a frame of the phone, given without its CRC. The answer lasts until the next one.
    pub fn receive(self: *Card, frame: []const u8) Answer {
        if (frame.len == 0) return .none;
        const first = frame[0];
        if (frame.len == 2 and first == rats and !self.has_block) return self.activate(frame[1]);
        if (!self.is_active) return if (std.mem.eql(u8, frame, &.{ 0x50, 0x00 })) .halt else .none;
        if (first & 0xF0 == 0xD0 and !self.has_block) {
            // The phone may set the speed, but only the one there is.
            if (frame.len < 2 or (frame[1] & 0x10 != 0 and (frame.len < 3 or frame[2] != 0))) return .none;
            self.present[0] = first;
            return .{ .frame = &self.present };
        }
        // The activation said that there is no card ID, so a block with one is for another card.
        if (first & 0x08 != 0) return .none;
        if (first & 0xE6 == 0x02) {
            self.has_block = true;
            return self.information(frame);
        }
        if (first & 0xE6 == 0xA2 and frame.len == 1) return self.receipt(first);
        if (first == deselect and frame.len == 1) {
            // It has no block number. After the end of the message it means that all went well, unless
            // the phone asked for that end until it gave up.
            if (self.repeats < max_repeats) self.confirm();
            self.is_active = false;
            self.present[0] = deselect;
            return .{ .last = &self.present };
        }
        return .none;
    }
};

const Phone = @import("phone.zig").Phone;

var test_card: Card = .{};

/// Lets a phone read the card until it has what it wants or gives up.
fn exchange(card: *Card, phone: *Phone) void {
    card.reset();
    while (phone.send()) |frame| {
        if (phone.isMute()) {
            phone.hear(null);
            continue;
        }
        phone.hear(switch (card.receive(frame)) {
            .none, .halt => null,
            .frame, .last => |answer| answer,
        });
    }
}

fn expectAnswer(want: []const u8, answer: Answer) !void {
    try std.testing.expectEqualSlices(u8, want, answer.frame);
}

test "a phone reads messages of every size, with any frames, lost or repeated" {
    var message: [max_message]u8 = undefined;
    for (&message, 0..) |*byte, index| byte.* = @truncate(index * 31 + 7);
    for ([_]usize{ 3, 249, 250, 251, 252, 868, max_message }) |size| {
        test_card = try .init(message[0..size]);
        for ([_]Phone{
            .{},
            .{ .frame_code = 0 },
            .{ .frame_code = 5, .part = 3 },
            .{ .deaf_every = 3 },
            .{ .deaf_every = 3, .repeats_blocks = true, .part = 4 },
            .{ .mute_every = 4 },
            .{ .mute_every = 3, .deaf_every = 5, .frame_code = 2, .part = 5 },
        }) |kind| {
            var phone = kind;
            exchange(&test_card, &phone);
            try std.testing.expectEqual(.done, phone.stage);
            try std.testing.expectEqualSlices(u8, message[0..size], phone.text());
            try std.testing.expect(test_card.isRead());
        }
    }
    try std.testing.expectError(error.TooLarge, Card.init(&@as([max_message + 1]u8, @splat(0))));
}

test "a phone that leaves early has not read the message" {
    var message: [600]u8 = @splat('x');
    test_card = try .init(&message);
    for (1..9) |answers| {
        var phone: Phone = .{ .leaves_after = answers };
        exchange(&test_card, &phone);
        try std.testing.expect(!test_card.isRead() and !test_card.was_given);
        // One answer activates the card, and the next one selects the application.
        try std.testing.expectEqual(answers > 1, test_card.isTouched());
    }
}

/// A card that has sent the whole of "abc" in block 1, and the frame that read it.
fn giveAll() !void {
    test_card = try .init("abc");
    test_card.reset();
    _ = test_card.receive(&.{ 0xE0, 0x80 });
    _ = test_card.receive(&([_]u8{ 0x02, 0x00, 0xA4, 0x04, 0x00, 0x07 } ++ application_id ++ [_]u8{0x00}));
    _ = test_card.receive(&.{ 0x03, 0x00, 0xA4, 0x00, 0x0C, 0x02, 0xE1, 0x04 });
    _ = test_card.receive(&.{ 0x02, 0x00, 0xB0, 0x00, 0x00, 0x02 });
    try std.testing.expect(!test_card.isGiven());
    _ = test_card.receive(&read_all);
}

/// A length of 0 asks for as much as there is.
const read_all = [_]u8{ 0x03, 0x00, 0xB0, 0x00, 0x00, 0x00 };
const all = [_]u8{ 0x03, 0x00, 0x03, 'a', 'b', 'c', 0x90, 0x00 };

test "the message counts as read once the phone shows that the end arrived, and isn't given again" {
    // Another command, another part, a look whether the card is here, and the end.
    for ([_][]const u8{ &.{ 0x02, 0x00, 0xB0, 0x00, 0x00, 0x05 }, &.{ 0x02, 0x00, 0xB0, 0x00, 0x00, 0x02 }, &.{0x02}, &.{0xA2}, &.{0xB2}, &.{0xC2} }) |frame| {
        try giveAll();
        try std.testing.expect(test_card.isGiven() and !test_card.isRead());
        // It asks for the last block again, in both ways, and gets it.
        try expectAnswer(&all, test_card.receive(&.{0xB3}));
        try std.testing.expect(!test_card.isRead());
        const answer = test_card.receive(frame);
        try std.testing.expect(test_card.isRead());
        if (frame[0] == deselect) try std.testing.expectEqualSlices(u8, &.{0xC2}, answer.last) else try std.testing.expectEqual(.none, std.meta.activeTag(answer));
        try std.testing.expectEqual(.none, std.meta.activeTag(test_card.receive(&.{ 0x02, 0x00, 0xB0, 0x00, 0x00, 0x05 })));
    }
    // A phone that asks until it gives up may not have it.
    try giveAll();
    try expectAnswer(&all, test_card.receive(&read_all));
    try expectAnswer(&all, test_card.receive(&.{0xB3}));
    _ = test_card.receive(&.{0xC2});
    try std.testing.expect(!test_card.isRead() and test_card.was_given);
    // It starts over, and reads all of it.
    test_card.reset();
    try std.testing.expect(!test_card.isGiven() and test_card.was_given);
    var phone: Phone = .{};
    exchange(&test_card, &phone);
    try std.testing.expect(test_card.isRead());
    try std.testing.expectEqualStrings("abc", phone.text());
}

test "the answers, byte for byte" {
    test_card = try .init("abc");
    test_card.reset();
    // Before the activation only sleep is understood.
    try std.testing.expectEqual(.halt, std.meta.activeTag(test_card.receive(&.{ 0x50, 0x00 })));
    try std.testing.expectEqual(.none, std.meta.activeTag(test_card.receive(&.{ 0x02, 0x00 })));
    try expectAnswer(&.{ 0x05, 0x78, 0x80, 0x80, 0x00 }, test_card.receive(&.{ 0xE0, 0x80 }));
    try expectAnswer(&.{ 0x05, 0x78, 0x80, 0x80, 0x00 }, test_card.receive(&.{ 0xE0, 0x80 }));
    try expectAnswer(&.{0xD0}, test_card.receive(&.{ 0xD0, 0x11, 0x00 }));
    // Another speed isn't set.
    try std.testing.expectEqual(.none, std.meta.activeTag(test_card.receive(&.{ 0xD0, 0x11, 0x0A })));
    // No file before an application, and no other application.
    try expectAnswer(&.{ 0x02, 0x6A, 0x82 }, test_card.receive(&.{ 0x02, 0x00, 0xA4, 0x00, 0x0C, 0x02, 0xE1, 0x04 }));
    try expectAnswer(&.{ 0x03, 0x6A, 0x82 }, test_card.receive(&.{ 0x03, 0x00, 0xA4, 0x04, 0x00, 0x02, 0xA0, 0x00 }));
    const select = [_]u8{ 0x02, 0x00, 0xA4, 0x04, 0x00, 0x07 } ++ application_id ++ [_]u8{0x00};
    try expectAnswer(&.{ 0x02, 0x90, 0x00 }, test_card.receive(&select));
    // Nothing is read before a file is selected.
    try expectAnswer(&.{ 0x03, 0x69, 0x86 }, test_card.receive(&.{ 0x03, 0x00, 0xB0, 0x00, 0x00, 0x02 }));
    try expectAnswer(&.{ 0x02, 0x90, 0x00 }, test_card.receive(&.{ 0x02, 0x00, 0xA4, 0x00, 0x0C, 0x02, 0xE1, 0x03 }));
    try expectAnswer(&.{ 0x03, 0x00, 0x0F, 0x20, 0x00, 0xFB, 0x00, 0x34, 0x04, 0x06, 0xE1, 0x04, 0x00, 0x05, 0x00, 0xFF, 0x90, 0x00 }, test_card.receive(&.{ 0x03, 0x00, 0xB0, 0x00, 0x00, 0x0F }));
    try expectAnswer(&.{ 0x02, 0x90, 0x00 }, test_card.receive(&.{ 0x02, 0x00, 0xA4, 0x00, 0x0C, 0x02, 0xE1, 0x04 }));
    // All but the last byte, as a phone that has the whole message gets no more answers.
    try expectAnswer(&.{ 0x03, 0x00, 0x03, 'a', 'b', 0x90, 0x00 }, test_card.receive(&.{ 0x03, 0x00, 0xB0, 0x00, 0x00, 0x04 }));
    try expectAnswer(&.{ 0x02, 0x6B, 0x00 }, test_card.receive(&.{ 0x02, 0x00, 0xB0, 0x00, 0x05, 0x01 }));
    // Writing doesn't exist, and changes nothing.
    try expectAnswer(&.{ 0x03, 0x6D, 0x00 }, test_card.receive(&.{ 0x03, 0x00, 0xD6, 0x00, 0x00, 0x01, 0xFF }));
    try std.testing.expectEqualStrings("abc", test_card.file[2..test_card.file_len]);
    try expectAnswer(&.{ 0x02, 0x6E, 0x00 }, test_card.receive(&.{ 0x02, 0x80, 0xB0, 0x00, 0x00, 0x01 }));
    try expectAnswer(&.{ 0x03, 0x67, 0x00 }, test_card.receive(&.{ 0x03, 0x00, 0xB0 }));
    // Is the card still here? An empty block, then the number of the next one.
    try expectAnswer(&.{0x02}, test_card.receive(&.{0x02}));
    try expectAnswer(&.{0xA2}, test_card.receive(&.{0xB3}));
    // A block for a card with an ID isn't for this one.
    try std.testing.expectEqual(.none, std.meta.activeTag(test_card.receive(&.{ 0x0B, 0x01, 0x00 })));
    try std.testing.expectEqualSlices(u8, &.{0xC2}, test_card.receive(&.{0xC2}).last);
    try std.testing.expectEqual(.none, std.meta.activeTag(test_card.receive(&.{0xB2})));
}

test "random frames never crash the card or change its message" {
    var prng: std.Random.DefaultPrng = .init(0x7414);
    const random = prng.random();
    test_card = try .init("Doors open at 6");
    var frame: [max_frame]u8 = undefined;
    const firsts = [_]u8{ 0x02, 0x03, 0x12, 0x13, 0xA2, 0xA3, 0xB2, 0xB3, 0xC2, 0xE0, 0xD0, 0x50, 0xF2 };
    for (0..60_000) |_| {
        const length = if (random.boolean()) random.uintAtMost(usize, 12) else random.uintAtMost(usize, frame.len);
        random.bytes(frame[0..length]);
        if (length > 0 and random.uintLessThan(u8, 8) > 0) frame[0] = firsts[random.uintLessThan(usize, firsts.len)];
        if (length > 2 and random.boolean()) {
            frame[1] = 0;
            frame[2] = if (random.boolean()) 0xA4 else 0xB0;
        }
        switch (test_card.receive(frame[0..length])) {
            .none, .halt => {},
            .frame, .last => |answer| try std.testing.expect(answer.len >= 1 and answer.len <= max_frame - 2),
        }
        try std.testing.expectEqualStrings("Doors open at 6", test_card.file[2..test_card.file_len]);
    }
}
