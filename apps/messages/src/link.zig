//! The link between two devices: texts with acknowledgements, retries and no duplicates, and
//! voice frames, all within the airtime budget of the region.
//!
//! It hears the open channel and every private channel that the user has joined, and acknowledges
//! a text in the channel it came from. channel.zig locks what belongs to a private one.
//!
//! A text goes out when the channel is clear. The receiver acknowledges every copy it hears,
//! and keeps only the first. Without an acknowledgement the sender tries again, up to four
//! times in all, after a random pause so that two senders don't keep colliding.

const std = @import("std");
const airtime = @import("airtime.zig");
const channels = @import("channel.zig");
const frame = @import("frame.zig");
const Radio = @import("radio.zig").Radio;
const sim = @import("sim.zig");

pub const max_attempts = 4;
/// Turnaround allowed for an acknowledgement, besides the time on air of both frames.
const ack_margin_ms = 400;
/// Without a voice packet for this long, a turn has ended.
pub const voice_timeout_ms = 600;
/// An acknowledgement waits so long, so that the sender listens again, and a random time more, so that
/// several people in a channel don't all answer at once.
const ack_delay_ms = 20;
const ack_spread_ms = 120;
/// The longest random pause before trying again, or after finding the channel busy.
const backoff_ms = 300;
pub const max_outgoing = 8;
/// Private channels that the link hears at once.
pub const max_channels = 8;
/// A packet whose time differs by more than this many seconds from the clock here is marked as old.
const old_after_s = 10 * 60;

pub const Failure = enum {
    /// No acknowledgement after every attempt.
    no_ack,
    /// The budget ran out between attempts.
    airtime,
    /// The radio doesn't answer.
    radio,
};

pub const Received = struct {
    channel: channels.Id = channels.open_id,
    /// Its time is far from the clock here: someone may have recorded it and sent it again, or
    /// one of the clocks is wrong.
    is_old: bool = false,
    sender: u16,
    sequence: u16,
    bytes: [frame.max_text]u8,
    len: usize,

    pub fn text(self: *const Received) []const u8 {
        return self.bytes[0..self.len];
    }
};

pub const Voice = struct { channel: channels.Id, is_old: bool, heard: frame.Voice };

pub const Event = union(enum) {
    received: Received,
    /// The first attempt of a text has gone out.
    sent: u16,
    /// The peer has the text. Once for each text; a late acknowledgement can follow a failure.
    delivered: u16,
    failed: struct { sequence: u16, failure: Failure },
    /// A packet of the peer's speech.
    voice: Voice,
};

pub const SendError = error{ NoChannel, Empty, TooLong, NotUtf8, Full, AirtimeSpent, NoRegion };
pub const VoiceError = error{ NoChannel, Busy, AirtimeSpent, NoRegion, RadioFailed };

const Outgoing = struct {
    channel: channels.Id,
    sequence: u16,
    bytes: [frame.max_text]u8,
    len: usize,
    attempts: u8 = 0,
    next_ms: u64,
};

const Ack = struct { channel: channels.Id, to: u16, sequence: u16, due_ms: u64 };
const Seen = struct { channel: channels.Id, sender: u16, sequence: u16 };

const GivenUp = struct { channel: channels.Id, sequence: u16 };

fn milliseconds(microseconds: u64) u64 {
    return (microseconds + 999) / 1000;
}

pub const Link = struct {
    radio: Radio,
    id: u16,
    settings: airtime.Settings,
    budget: airtime.Budget,
    /// Nothing is sent until the user has chosen one.
    region: ?airtime.Region,
    prng: std.Random.DefaultPrng,
    joined: [max_channels]channels.Channel = undefined,
    joined_count: usize = 0,
    /// Where the next locked packet stands. Its start has to be new for each run of the app.
    place: channels.Place,
    guard: channels.Guard = .{},
    /// Seconds since 1970, or 0 when the clock isn't set. The app keeps it.
    clock_s: u32 = 0,
    next_sequence: u16 = 1,
    /// Someone is talking until then, here or over there. Texts wait: between the packets of a
    /// turn there is little room.
    voice_until_ms: u64 = 0,
    outgoing: [max_outgoing]?Outgoing = @splat(null),
    acks: [8]?Ack = @splat(null),
    seen: [64]?Seen = @splat(null),
    /// Texts given up on, so that a late acknowledgement can still mark one delivered.
    given_up: [8]?GivenUp = @splat(null),
    given_up_next: usize = 0,
    seen_next: usize = 0,
    events: [32]Event = undefined,
    event_start: usize = 0,
    event_count: usize = 0,

    /// `seed` has to be random, and new for each run: it starts the numbers of the locked packets.
    pub fn init(radio: Radio, id: u16, settings: airtime.Settings, region: ?airtime.Region, seed: u64) Link {
        return .{ .radio = radio, .id = id, .settings = settings, .budget = .init(region orelse .default), .region = region, .prng = .init(seed), .place = .{ .start = seed, .counter = 0 } };
    }

    fn push(self: *Link, event: Event) void {
        // The app takes events at every tick, so a full queue means a stuck app: keep the oldest.
        if (self.event_count == self.events.len) return;
        self.events[(self.event_start + self.event_count) % self.events.len] = event;
        self.event_count += 1;
    }

    pub fn nextEvent(self: *Link) ?Event {
        if (self.event_count == 0) return null;
        const event = self.events[self.event_start];
        self.event_start = (self.event_start + 1) % self.events.len;
        self.event_count -= 1;
        return event;
    }

    /// The private channels to hear and send in, besides the open one.
    pub fn join(self: *Link, list: []const channels.Channel) void {
        self.joined_count = @min(list.len, max_channels);
        @memcpy(self.joined[0..self.joined_count], list[0..self.joined_count]);
    }

    fn keyOf(self: *const Link, id: channels.Id) ?*const channels.Key {
        for (self.joined[0..self.joined_count]) |*joined| if (joined.id() == id) return &joined.key;
        return null;
    }

    /// A packet with this many bytes in the open channel takes so long in `id`.
    fn airtimeUs(self: *const Link, id: channels.Id, open_size: usize) u64 {
        return self.settings.timeOnAirUs(if (id == channels.open_id) open_size else frame.lockedSize(open_size) + channels.overhead);
    }

    pub fn textAirtimeUs(self: *const Link, id: channels.Id, length: usize) u64 {
        return self.airtimeUs(id, 6 + length + 2);
    }

    pub fn voiceAirtimeUs(self: *const Link, id: channels.Id) u64 {
        return self.settings.timeOnAirUs(if (id == channels.open_id) frame.voice_size else frame.locked_voice_size + channels.overhead);
    }

    fn ackAirtimeUs(self: *const Link, id: channels.Id) u64 {
        return self.airtimeUs(id, frame.ack_size);
    }

    /// The packet of a frame, locked if its channel is private. Null when the user has left it.
    fn packetOf(self: *Link, id: channels.Id, content: frame.Frame, buffer: *[frame.max_packet]u8) ?[]const u8 {
        if (id == channels.open_id) return frame.encode(content, buffer[0..frame.max_size]);
        const key = self.keyOf(id) orelse return null;
        var plain: [frame.max_locked]u8 = undefined;
        return channels.lock(key, self.place.next(), frame.encodeLocked(content, self.clock_s, &plain), buffer);
    }

    /// Changes the radio to another region, or says why it can't.
    pub fn setRegion(self: *Link, region: airtime.Region) !void {
        try self.radio.tune(region);
        self.region = region;
        self.settings = region.settings();
        self.budget.change(region);
    }

    /// Texts not yet acknowledged or given up.
    pub fn pending(self: *const Link) usize {
        var count: usize = 0;
        for (self.outgoing) |slot| count += @intFromBool(slot != null);
        return count;
    }

    /// Queues a text and returns its sequence number. It goes out at the next update when the
    /// channel is clear.
    pub fn sendText(self: *Link, id: channels.Id, text: []const u8, now_ms: u64) SendError!u16 {
        if (text.len == 0) return error.Empty;
        if (text.len > frame.max_text) return error.TooLong;
        if (!std.unicode.utf8ValidateSlice(text)) return error.NotUtf8;
        if (id != channels.open_id and self.keyOf(id) == null) return error.NoChannel;
        if (self.region == null) return error.NoRegion;
        const cost = self.textAirtimeUs(id, text.len);
        if (!self.budget.allows(now_ms, cost)) return error.AirtimeSpent;
        const slot = for (&self.outgoing) |*slot| {
            if (slot.* == null) break slot;
        } else return error.Full;
        const sequence = self.next_sequence;
        self.next_sequence +%= 1;
        if (self.next_sequence == 0) self.next_sequence = 1;
        slot.* = .{ .channel = id, .sequence = sequence, .bytes = undefined, .len = text.len, .next_ms = now_ms };
        @memcpy(slot.*.?.bytes[0..text.len], text);
        return sequence;
    }

    fn noteVoice(self: *Link, packet: *const frame.VoicePacket, now_ms: u64) void {
        self.voice_until_ms = if (packet.last) 0 else now_ms + voice_timeout_ms;
    }

    /// Sends a packet of speech now, or says why not.
    pub fn sendVoice(self: *Link, id: channels.Id, packet: *const frame.VoicePacket, now_ms: u64) VoiceError!void {
        const cost = self.voiceAirtimeUs(id);
        if (self.region == null) return error.NoRegion;
        if (!self.budget.allows(now_ms, cost)) return error.AirtimeSpent;
        if (self.radio.transmitting(now_ms) or self.radio.channelBusy(now_ms)) return error.Busy;
        var buffer: [frame.max_packet]u8 = undefined;
        const bytes = self.packetOf(id, .{ .voice = .{ .sender = self.id, .packet = packet.* } }, &buffer) orelse return error.NoChannel;
        self.radio.send(bytes, now_ms) catch |err| return switch (err) {
            error.Transmitting => error.Busy,
            error.RadioFailed => error.RadioFailed,
        };
        self.budget.spend(now_ms, cost);
        self.noteVoice(packet, now_ms);
    }

    /// Remembers a text. False if it was already heard.
    fn remember(self: *Link, text: Seen) bool {
        for (self.seen) |slot| if (slot) |seen| if (std.meta.eql(seen, text)) return false;
        self.seen[self.seen_next] = text;
        self.seen_next = (self.seen_next + 1) % self.seen.len;
        return true;
    }

    fn queueAck(self: *Link, ack: Ack) void {
        for (&self.acks) |*slot| {
            if (slot.*) |queued| if (queued.channel == ack.channel and queued.to == ack.to and queued.sequence == ack.sequence) return;
            if (slot.* == null) {
                slot.* = ack;
                return;
            }
        }
    }

    fn isOld(self: *const Link, time_s: u32) bool {
        if (time_s == 0 or self.clock_s == 0) return false;
        return @max(time_s, self.clock_s) - @min(time_s, self.clock_s) > old_after_s;
    }

    fn handle(self: *Link, bytes: []const u8, now_ms: u64) void {
        if (!channels.isLocked(bytes)) return self.handleFrame(channels.open_id, frame.decode(bytes) catch return, false, now_ms);
        // Nothing outside the lock says which channel it is, so every key is tried.
        var buffer: [frame.max_packet]u8 = undefined;
        for (self.joined[0..self.joined_count]) |*joined| {
            const opened = channels.open(&joined.key, bytes, &buffer) orelse continue;
            if (!self.guard.admit(opened.place)) return;
            const unlocked = frame.decodeLocked(opened.plain) catch return;
            return self.handleFrame(joined.id(), unlocked.frame, self.isOld(unlocked.time), now_ms);
        }
    }

    fn handleFrame(self: *Link, id: channels.Id, content: frame.Frame, is_old: bool, now_ms: u64) void {
        switch (content) {
            .text => |text| {
                if (text.sender == self.id) return;
                // Every copy is acknowledged, since the last acknowledgement may have been lost.
                const wait = ack_delay_ms + self.prng.random().uintAtMost(u64, ack_spread_ms);
                self.queueAck(.{ .channel = id, .to = text.sender, .sequence = text.sequence, .due_ms = now_ms + wait });
                if (!self.remember(.{ .channel = id, .sender = text.sender, .sequence = text.sequence })) return;
                var received: Received = .{ .channel = id, .is_old = is_old, .sender = text.sender, .sequence = text.sequence, .bytes = undefined, .len = text.text.len };
                @memcpy(received.bytes[0..text.text.len], text.text);
                self.push(.{ .received = received });
            },
            .ack => |ack| {
                if (ack.to != self.id) return;
                // Once each: copies of an acknowledgement follow copies of a text.
                for (&self.outgoing) |*slot| if (slot.*) |outgoing| if (outgoing.channel == id and outgoing.sequence == ack.sequence) {
                    slot.* = null;
                    return self.push(.{ .delivered = ack.sequence });
                };
                for (&self.given_up) |*slot| if (slot.*) |given_up| if (given_up.channel == id and given_up.sequence == ack.sequence) {
                    slot.* = null;
                    return self.push(.{ .delivered = ack.sequence });
                };
            },
            .voice => |voice| {
                if (voice.sender == self.id) return;
                self.noteVoice(&voice.packet, now_ms);
                self.push(.{ .voice = .{ .channel = id, .is_old = is_old, .heard = voice } });
            },
        }
    }

    fn pause(self: *Link) u64 {
        return self.prng.random().uintAtMost(u64, backoff_ms);
    }

    fn sendAck(self: *Link, now_ms: u64) bool {
        for (&self.acks) |*slot| {
            const ack = slot.* orelse continue;
            if (now_ms < ack.due_ms) continue;
            if (self.radio.channelBusy(now_ms)) return true;
            slot.* = null;
            const cost = self.ackAirtimeUs(ack.channel);
            // Without airtime the sender tries again, and may find some later.
            if (self.region == null or !self.budget.allows(now_ms, cost)) continue;
            var buffer: [frame.max_packet]u8 = undefined;
            const bytes = self.packetOf(ack.channel, .{ .ack = .{ .sender = self.id, .sequence = ack.sequence, .to = ack.to } }, &buffer) orelse continue;
            self.radio.send(bytes, now_ms) catch return true;
            self.budget.spend(now_ms, cost);
            return true;
        }
        return false;
    }

    fn fail(self: *Link, slot: *?Outgoing, failure: Failure) void {
        const sequence = slot.*.?.sequence;
        const id = slot.*.?.channel;
        self.push(.{ .failed = .{ .sequence = sequence, .failure = failure } });
        self.given_up[self.given_up_next] = .{ .channel = id, .sequence = sequence };
        self.given_up_next = (self.given_up_next + 1) % self.given_up.len;
        slot.* = null;
    }

    fn sendDueText(self: *Link, now_ms: u64) void {
        // The text that has waited longest goes first.
        var due: ?*?Outgoing = null;
        for (&self.outgoing) |*slot| {
            const outgoing = slot.* orelse continue;
            if (outgoing.next_ms > now_ms) continue;
            if (due == null or outgoing.next_ms < due.?.*.?.next_ms) due = slot;
        }
        const slot = due orelse return;
        const outgoing = &slot.*.?;
        if (outgoing.attempts >= max_attempts) return self.fail(slot, .no_ack);
        if (now_ms < self.voice_until_ms or self.radio.channelBusy(now_ms)) {
            outgoing.next_ms = now_ms + 50 + self.pause();
            return;
        }
        const cost = self.textAirtimeUs(outgoing.channel, outgoing.len);
        if (!self.budget.allows(now_ms, cost)) return self.fail(slot, .airtime);
        var buffer: [frame.max_packet]u8 = undefined;
        const content: frame.Frame = .{ .text = .{ .sender = self.id, .sequence = outgoing.sequence, .text = outgoing.bytes[0..outgoing.len] } };
        // The user has left its channel meanwhile.
        const bytes = self.packetOf(outgoing.channel, content, &buffer) orelse return self.fail(slot, .no_ack);
        self.radio.send(bytes, now_ms) catch |err| switch (err) {
            error.Transmitting => return,
            error.RadioFailed => return self.fail(slot, .radio),
        };
        self.budget.spend(now_ms, cost);
        outgoing.attempts += 1;
        if (outgoing.attempts == 1) self.push(.{ .sent = outgoing.sequence });
        const wait = milliseconds(cost + self.ackAirtimeUs(outgoing.channel)) + ack_margin_ms;
        outgoing.next_ms = now_ms + wait + self.pause();
    }

    /// Hears what has arrived, then sends at most one frame: an acknowledgement first, since a
    /// sender is waiting for it, then a text that is due.
    pub fn update(self: *Link, now_ms: u64) void {
        var buffer: [frame.max_packet]u8 = undefined;
        while (self.radio.receive(now_ms, &buffer)) |bytes| self.handle(bytes, now_ms);
        if (self.radio.transmitting(now_ms)) return;
        if (self.sendAck(now_ms)) return;
        self.sendDueText(now_ms);
    }
};

/// Two links that hear each other, with the same faults both ways.
const TestPair = struct {
    air: sim.Air = .{},
    radios: [2]sim.Sim = undefined,
    links: [2]Link = undefined,
    now: u64 = 0,

    fn setUp(self: *TestPair, faults: sim.Faults, seed: u64) void {
        self.radios = sim.pair(&self.air, .{}, faults, seed);
        self.links = .{
            .init(.{ .simulated = &self.radios[0] }, 0xA11C, .{}, .europe, seed),
            .init(.{ .simulated = &self.radios[1] }, 0x5A44, .{}, .europe, seed + 1),
        };
    }

    fn run(self: *TestPair, ms: u64) void {
        const end = self.now + ms;
        while (self.now < end) : (self.now += 10) for (&self.links) |*link| link.update(self.now);
    }

    fn count(link: *Link, kind: std.meta.Tag(Event)) usize {
        var total: usize = 0;
        while (link.nextEvent()) |event| total += @intFromBool(event == kind);
        return total;
    }
};

const open = channels.open_id;
var test_pair: TestPair = .{};
const test_packet: frame.VoicePacket = .{ .session = 1, .sequence = 0, .speech = @splat(7) };

test "a text is acknowledged and delivered once" {
    test_pair = .{};
    test_pair.setUp(.{}, 1);
    const sequence = try test_pair.links[0].sendText(open, "Got it", 0);
    test_pair.run(1000);
    const received = test_pair.links[1].nextEvent().?.received;
    try std.testing.expectEqualStrings("Got it", received.text());
    try std.testing.expectEqual(0xA11C, received.sender);
    try std.testing.expectEqual(null, test_pair.links[1].nextEvent());
    try std.testing.expectEqual(Event{ .sent = sequence }, test_pair.links[0].nextEvent().?);
    try std.testing.expectEqual(Event{ .delivered = sequence }, test_pair.links[0].nextEvent().?);
    try std.testing.expectEqual(0, test_pair.links[0].pending());
}

test "without acknowledgements the sender tries four times, and the receiver keeps one copy" {
    test_pair = .{};
    test_pair.setUp(.{}, 2);
    // The sender hears nothing at all.
    test_pair.radios[0].faults.loss_percent = 100;
    const sequence = try test_pair.links[0].sendText(open, "Are you there?", 0);
    test_pair.run(10_000);
    try std.testing.expectEqual(1, TestPair.count(&test_pair.links[1], .received));
    try std.testing.expectEqual(Event{ .sent = sequence }, test_pair.links[0].nextEvent().?);
    try std.testing.expectEqual(Event{ .failed = .{ .sequence = sequence, .failure = .no_ack } }, test_pair.links[0].nextEvent().?);
    // Four texts and four acknowledgements were sent.
    const text_us = test_pair.links[0].textAirtimeUs(open, 14);
    try std.testing.expectEqual(4 * text_us, test_pair.links[0].budget.used(test_pair.now));
    try std.testing.expectEqual(4 * test_pair.links[1].settings.timeOnAirUs(frame.ack_size), test_pair.links[1].budget.used(test_pair.now));
}

test "late acknowledgements bring retries and duplicates, and still one copy each" {
    test_pair = .{};
    test_pair.setUp(.{ .late_ms = 900 }, 3);
    var sequences: [5]u16 = undefined;
    for (&sequences, 0..) |*sequence, index| sequence.* = try test_pair.links[0].sendText(open, &.{'a' + @as(u8, @intCast(index))}, 0);
    test_pair.run(20_000);
    var seen: [5]bool = @splat(false);
    while (test_pair.links[1].nextEvent()) |event| {
        const index = event.received.bytes[0] - 'a';
        try std.testing.expect(!seen[index]);
        seen[index] = true;
    }
    for (seen) |was_seen| try std.testing.expect(was_seen);
    try std.testing.expectEqual(0, test_pair.links[0].pending());
}

test "an acknowledgement that comes after giving up still marks the text delivered, once" {
    test_pair = .{};
    test_pair.setUp(.{}, 9);
    // The sender hears nothing until it has given up.
    test_pair.radios[0].faults.loss_percent = 100;
    const sequence = try test_pair.links[0].sendText(open, "Got it", 0);
    test_pair.run(10_000);
    try std.testing.expectEqual(1, TestPair.count(&test_pair.links[0], .failed));
    test_pair.radios[0].faults.loss_percent = 0;
    // The receiver answers a copy that it hears again, as after a long delay.
    var buffer: [frame.max_size]u8 = undefined;
    const copy = frame.encode(.{ .text = .{ .sender = 0xA11C, .sequence = sequence, .text = "Got it" } }, &buffer);
    for (0..2) |_| {
        try test_pair.radios[0].send(copy, test_pair.now);
        test_pair.run(500);
    }
    try std.testing.expectEqual(Event{ .delivered = sequence }, test_pair.links[0].nextEvent().?);
    try std.testing.expectEqual(null, test_pair.links[0].nextEvent());
    // The receiver kept the first copy only.
    try std.testing.expectEqual(1, TestPair.count(&test_pair.links[1], .received));
}

test "a busy channel holds a text back without using its attempts" {
    test_pair = .{};
    test_pair.setUp(.{ .busy_percent = 100 }, 4);
    _ = try test_pair.links[0].sendText(open, "Waiting at the gate.", 0);
    test_pair.run(30_000);
    try std.testing.expectEqual(null, test_pair.links[0].nextEvent());
    try std.testing.expectEqual(1, test_pair.links[0].pending());
    test_pair.radios[0].faults.busy_percent = 0;
    test_pair.radios[1].faults.busy_percent = 0;
    test_pair.run(2_000);
    try std.testing.expectEqual(1, TestPair.count(&test_pair.links[0], .delivered));
    try std.testing.expectEqual(1, TestPair.count(&test_pair.links[1], .received));
}

test "a spent budget refuses a text, and a retry that no longer fits fails" {
    test_pair = .{};
    test_pair.setUp(.{}, 5);
    const link = &test_pair.links[0];
    link.budget.spend(0, link.budget.limit_us);
    try std.testing.expectError(error.AirtimeSpent, link.sendText(open, "Bring the spare battery.", 0));
    try std.testing.expectError(error.AirtimeSpent, link.sendVoice(open, &test_packet, 0));

    test_pair = .{};
    test_pair.setUp(.{}, 6);
    test_pair.radios[0].faults.loss_percent = 100;
    const sequence = try link.sendText(open, "Bring the spare battery.", 0);
    test_pair.run(100);
    // Spend all but a little after the first attempt.
    link.budget.spend(test_pair.now, link.budget.remaining(test_pair.now) - 1000);
    test_pair.run(5_000);
    _ = link.nextEvent();
    try std.testing.expectEqual(Event{ .failed = .{ .sequence = sequence, .failure = .airtime } }, link.nextEvent().?);
    try std.testing.expect(link.budget.remaining(test_pair.now) <= link.budget.limit_us);
}

test "texts are checked before they are queued" {
    test_pair = .{};
    test_pair.setUp(.{}, 7);
    const link = &test_pair.links[0];
    const long: [frame.max_text + 1]u8 = @splat('x');
    try std.testing.expectError(error.Empty, link.sendText(open, "", 0));
    try std.testing.expectError(error.TooLong, link.sendText(open, &long, 0));
    try std.testing.expectError(error.NotUtf8, link.sendText(open, &.{0xE4}, 0));
    for (0..max_outgoing) |_| _ = try link.sendText(open, "x", 0);
    try std.testing.expectError(error.Full, link.sendText(open, "x", 0));
}

test "voice frames reach the peer, and wait for a clear channel" {
    test_pair = .{};
    test_pair.setUp(.{}, 8);
    try test_pair.links[0].sendVoice(open, &test_packet, 0);
    try std.testing.expectError(error.Busy, test_pair.links[0].sendVoice(open, &test_packet, 10));
    try std.testing.expectError(error.Busy, test_pair.links[1].sendVoice(open, &test_packet, 10));
    test_pair.run(200);
    try std.testing.expectEqual(frame.Voice{ .sender = 0xA11C, .packet = test_packet }, test_pair.links[1].nextEvent().?.voice.heard);
}

test "a text waits until the turn has ended, here and over there" {
    for ([_]bool{ true, false }) |has_last| for (0..2) |side| {
        test_pair = .{};
        test_pair.setUp(.{}, 9);
        _ = try test_pair.links[side].sendText(open, "Got it", 0);
        // Side 0 talks for 1.6 s.
        for (0..10) |index| {
            try test_pair.links[0].sendVoice(open, &.{ .session = 1, .sequence = @intCast(index), .speech = @splat(7) }, test_pair.now);
            // The first look comes before the peer can have heard anything.
            if (index == 0 and side == 1) test_pair.links[1].outgoing[0].?.next_ms = 60;
            test_pair.run(160);
        }
        try std.testing.expectEqual(1, test_pair.links[side].pending());
        if (has_last) try test_pair.links[0].sendVoice(open, &.{ .session = 1, .sequence = 10, .last = true, .speech = null }, test_pair.now);
        test_pair.run(if (has_last) 700 else voice_timeout_ms + 700);
        try std.testing.expectEqual(0, test_pair.links[side].pending());
    };
}

fn testChannel(name: []const u8, byte: u8) channels.Channel {
    var made: channels.Channel = .{ .name = .{}, .key = @splat(byte) };
    made.name.set(name);
    return made;
}

test "only those in a private channel hear it" {
    const friends = testChannel("Friends", 1);
    const others = testChannel("Friends", 2);
    // Without the channel, and with the same name but another password.
    for ([_][]const channels.Channel{ &.{}, &.{others} }) |joined| {
        test_pair = .{};
        test_pair.setUp(.{}, 10);
        test_pair.links[0].join(&.{friends});
        test_pair.links[1].join(joined);
        _ = try test_pair.links[0].sendText(friends.id(), "Meet me at the gate.", 0);
        test_pair.run(10_000);
        try test_pair.links[0].sendVoice(friends.id(), &test_packet, test_pair.now);
        test_pair.run(500);
        try std.testing.expectEqual(null, test_pair.links[1].nextEvent());
        try std.testing.expectEqual(1, TestPair.count(&test_pair.links[0], .failed));
    }
    test_pair = .{};
    test_pair.setUp(.{}, 11);
    test_pair.links[0].join(&.{friends});
    test_pair.links[1].join(&.{ others, friends });
    const sequence = try test_pair.links[0].sendText(friends.id(), "Meet me at the gate.", 0);
    test_pair.run(1000);
    const received = test_pair.links[1].nextEvent().?.received;
    try std.testing.expectEqual(friends.id(), received.channel);
    try std.testing.expectEqualStrings("Meet me at the gate.", received.text());
    try std.testing.expectEqual(Event{ .sent = sequence }, test_pair.links[0].nextEvent().?);
    try std.testing.expectEqual(Event{ .delivered = sequence }, test_pair.links[0].nextEvent().?);
    try test_pair.links[1].sendVoice(friends.id(), &test_packet, test_pair.now);
    test_pair.run(500);
    const voice = test_pair.links[0].nextEvent().?.voice;
    try std.testing.expectEqual(friends.id(), voice.channel);
    try std.testing.expectEqual(test_packet, voice.heard.packet);
    try std.testing.expectError(error.NoChannel, test_pair.links[0].sendText(others.id(), "Hello", test_pair.now));
}

test "a packet that is sent again is refused, and after a restart it is marked as old" {
    const friends = testChannel("Friends", 1);
    test_pair = .{};
    test_pair.setUp(.{}, 12);
    for (&test_pair.links) |*link| {
        link.join(&.{friends});
        link.clock_s = 1_766_361_600;
    }
    var buffer: [frame.max_packet]u8 = undefined;
    const packet = test_pair.links[0].packetOf(friends.id(), .{ .text = .{ .sender = 0xA11C, .sequence = 5, .text = "Open the door." } }, &buffer).?;
    const link = &test_pair.links[1];
    link.handle(packet, 0);
    try std.testing.expect(!link.nextEvent().?.received.is_old);
    link.handle(packet, 0);
    try std.testing.expectEqual(null, link.nextEvent());
    // Messages was started again a day later, so it has forgotten what it heard.
    link.guard = .{};
    link.seen = @splat(null);
    link.clock_s += 24 * 60 * 60;
    link.handle(packet, 0);
    try std.testing.expect(link.nextEvent().?.received.is_old);
    // Without a clock nothing can be said about the time.
    link.guard = .{};
    link.seen = @splat(null);
    link.clock_s = 0;
    link.handle(packet, 0);
    try std.testing.expect(!link.nextEvent().?.received.is_old);
}

test "the airtime of a private channel counts its lock" {
    const friends = testChannel("Friends", 1);
    test_pair = .{};
    test_pair.setUp(.{}, 13);
    const link = &test_pair.links[0];
    link.join(&.{friends});
    var buffer: [frame.max_packet]u8 = undefined;
    const text = link.packetOf(friends.id(), .{ .text = .{ .sender = 1, .sequence = 1, .text = "Got it" } }, &buffer).?;
    try std.testing.expectEqual(link.settings.timeOnAirUs(text.len), link.textAirtimeUs(friends.id(), 6));
    const ack = link.packetOf(friends.id(), .{ .ack = .{ .sender = 1, .sequence = 1, .to = 2 } }, &buffer).?;
    try std.testing.expectEqual(link.settings.timeOnAirUs(ack.len), link.ackAirtimeUs(friends.id()));
    const voice = link.packetOf(friends.id(), .{ .voice = .{ .sender = 1, .packet = test_packet } }, &buffer).?;
    try std.testing.expectEqual(67, voice.len);
    try std.testing.expectEqual(link.settings.timeOnAirUs(voice.len), link.voiceAirtimeUs(friends.id()));
}
