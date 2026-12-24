//! A simulated phone for the tests: it activates a Type 4 Tag, reads its whole message as phones
//! do, and can lose, repeat or cut what is sent. Its frames have no CRC, as in type4.zig.

const std = @import("std");

const Stage = enum { activate, select_application, select_capabilities, read_capabilities, select_message, read_length, read_message, end, quiet, done, failed };

pub const Phone = struct {
    // What the phone is like.

    /// The code for the longest frame it takes: 8 is 256 bytes, 0 is 16.
    frame_code: u8 = 8,
    /// The most bytes of a command in one block.
    part: usize = 200,
    /// Every so many answers it doesn't hear one. 0 is never.
    deaf_every: usize = 0,
    /// Every so many frames, one of its own doesn't arrive. 0 is never.
    mute_every: usize = 0,
    /// Without an answer it sends its block again, instead of asking for the answer.
    repeats_blocks: bool = false,
    /// It leaves after so many answers.
    leaves_after: ?usize = null,
    /// What it does with the message: it ends the exchange, looks whether the card is still here,
    /// reads the message again, or stays without a word.
    ending: enum { deselect, check, again, silence } = .deselect,

    // How far it is.

    stage: Stage = .activate,
    number: u1 = 0,
    command: [32]u8 = undefined,
    command_len: usize = 0,
    /// How much of the command has gone, and how much before the last block.
    sent: usize = 0,
    sent_before: usize = 0,
    frame: [64]u8 = undefined,
    frame_len: usize = 0,
    answer: [600]u8 = undefined,
    answer_len: usize = 0,
    message: [2048]u8 = undefined,
    message_len: usize = 0,
    size: usize = 0,
    /// How often it got the whole message.
    reads: usize = 0,
    file: [2]u8 = undefined,
    longest_read: usize = 0,
    answers: usize = 0,
    frames: usize = 0,
    /// Frames in a row without an answer.
    silences: usize = 0,

    pub fn text(self: *const Phone) []const u8 {
        return self.message[0..self.message_len];
    }

    pub fn hasLeft(self: *const Phone) bool {
        return self.stage == .done or self.stage == .failed or self.answers == self.leaves_after;
    }

    fn put(self: *Phone, first: u8, content: []const u8) void {
        self.frame[0] = first;
        @memcpy(self.frame[1..][0..content.len], content);
        self.frame_len = 1 + content.len;
    }

    fn sendPart(self: *Phone) void {
        const rest = self.command[self.sent..self.command_len];
        const count = @min(rest.len, self.part);
        self.sent_before = self.sent;
        self.sent += count;
        self.put(@as(u8, if (count < rest.len) 0x12 else 0x02) | self.number, rest[0..count]);
    }

    fn begin(self: *Phone, stage: Stage, command: []const u8) void {
        self.stage = stage;
        @memcpy(self.command[0..command.len], command);
        self.command_len = command.len;
        self.sent = 0;
        self.answer_len = 0;
        self.sendPart();
    }

    fn readMore(self: *Phone) void {
        const at = 2 + self.message_len;
        const count = @min(self.size - self.message_len, self.longest_read);
        self.begin(.read_message, &.{ 0x00, 0xB0, @intCast(at >> 8), @truncate(at), @intCast(count) });
    }

    /// A whole answer to a command arrived.
    fn finish(self: *Phone) void {
        const whole = self.answer[0..self.answer_len];
        if (whole.len < 2 or whole[whole.len - 2] != 0x90 or whole[whole.len - 1] != 0x00) {
            self.stage = .failed;
            return;
        }
        const data = whole[0 .. whole.len - 2];
        switch (self.stage) {
            .select_application => self.begin(.select_capabilities, &.{ 0x00, 0xA4, 0x00, 0x0C, 0x02, 0xE1, 0x03 }),
            .select_capabilities => self.begin(.read_capabilities, &.{ 0x00, 0xB0, 0x00, 0x00, 0x0F }),
            .read_capabilities => {
                self.longest_read = @min(255, std.mem.readInt(u16, data[3..5], .big));
                self.file = data[9..11].*;
                self.begin(.select_message, &.{ 0x00, 0xA4, 0x00, 0x0C, 0x02, self.file[0], self.file[1] });
            },
            .select_message => self.begin(.read_length, &.{ 0x00, 0xB0, 0x00, 0x00, 0x02 }),
            .read_length => {
                self.size = std.mem.readInt(u16, data[0..2], .big);
                self.message_len = 0;
                self.readMore();
            },
            .read_message => {
                @memcpy(self.message[self.message_len..][0..data.len], data);
                self.message_len += data.len;
                if (self.message_len < self.size) return self.readMore();
                self.reads += 1;
                if (self.ending == .again and self.reads == 1) return self.begin(.read_length, &.{ 0x00, 0xB0, 0x00, 0x00, 0x02 });
                self.stage = if (self.ending == .silence) .quiet else .end;
                if (self.ending == .check) self.put(0xB2 | @as(u8, self.number), "") else self.put(0xC2, "");
            },
            else => self.stage = .failed,
        }
    }

    /// The frame to send now, or nothing once it is done. It is lost on its way when `mute_every`
    /// says so: then nobody hears it, and there is no answer.
    pub fn send(self: *Phone) ?[]const u8 {
        if (self.hasLeft() or self.stage == .quiet) return null;
        if (self.stage == .activate) self.put(0xE0, &.{self.frame_code << 4});
        self.frames += 1;
        return self.frame[0..self.frame_len];
    }

    pub fn isMute(self: *const Phone) bool {
        return self.mute_every > 0 and self.frames % self.mute_every == 0;
    }

    fn hearNothing(self: *Phone) void {
        self.silences += 1;
        if (self.silences > 4) {
            self.stage = .failed;
            return;
        }
        if (self.stage == .activate) return;
        if (self.stage == .end) {
            // The card may be asleep already.
            if (self.silences > 1) self.stage = .done;
            return;
        }
        // In the middle of an answer it asks for the next part again.
        const is_block = self.frame[0] & 0xE2 == 0x02;
        if (is_block and !self.repeats_blocks) self.put(0xB2 | @as(u8, self.number), "");
    }

    /// The answer to the last frame, or none in time.
    pub fn hear(self: *Phone, given: ?[]const u8) void {
        const heard = given orelse return self.hearNothing();
        self.answers += 1;
        if (self.deaf_every > 0 and self.answers % self.deaf_every == 0) return self.hearNothing();
        self.silences = 0;
        const first = heard[0];
        if (self.stage == .activate) return self.begin(.select_application, &.{ 0x00, 0xA4, 0x04, 0x00, 0x07, 0xD2, 0x76, 0x00, 0x00, 0x85, 0x01, 0x01, 0x00 });
        if (self.stage == .end) {
            self.stage = if (heard.len == 1 and (first == 0xC2 or first & 0xF6 == 0xA2)) .done else .failed;
            return;
        }
        const is_current = (first & 1) == self.number;
        if (first & 0xE2 == 0x02 and is_current) {
            self.number ^= 1;
            @memcpy(self.answer[self.answer_len..][0 .. heard.len - 1], heard[1..]);
            self.answer_len += heard.len - 1;
            return if (first & 0x10 != 0) self.put(0xA2 | @as(u8, self.number), "") else self.finish();
        }
        if (first & 0xF6 == 0xA2) {
            // The card is behind: what it answers with is the block before, so this one is sent again.
            if (is_current) self.number ^= 1 else self.sent = self.sent_before;
            return self.sendPart();
        }
        self.stage = .failed;
    }
};
