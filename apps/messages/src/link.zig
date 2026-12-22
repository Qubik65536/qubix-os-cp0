//! The link between two devices: texts with acknowledgements, retries and no duplicates, and
//! voice frames, all within the airtime budget of the region.
//!
//! A text goes out when the channel is clear. The receiver acknowledges every copy it hears,
//! and keeps only the first. Without an acknowledgement the sender tries again, up to four
//! times in all, after a random pause so that two senders don't keep colliding.

const std = @import("std");
const airtime = @import("airtime.zig");
const frame = @import("frame.zig");
const Radio = @import("radio.zig").Radio;
const sim = @import("sim.zig");

pub const max_attempts = 4;
/// Turnaround allowed for an acknowledgement, besides the time on air of both frames.
const ack_margin_ms = 400;
/// Without a voice packet for this long, a turn has ended.
pub const voice_timeout_ms = 600;
/// The longest random pause before trying again, or after finding the channel busy.
const backoff_ms = 300;
pub const max_outgoing = 8;

pub const Failure = enum {
    /// No acknowledgement after every attempt.
    no_ack,
    /// The budget ran out between attempts.
    airtime,
    /// The radio may not send until its regional profile is verified.
    region,
};

pub const Received = struct {
    sender: u16,
    sequence: u16,
    bytes: [frame.max_text]u8,
    len: usize,

    pub fn text(self: *const Received) []const u8 {
        return self.bytes[0..self.len];
    }
};

pub const Event = union(enum) {
    received: Received,
    /// The first attempt of a text has gone out.
    sent: u16,
    /// The peer has the text. Once for each text; a late acknowledgement can follow a failure.
    delivered: u16,
    failed: struct { sequence: u16, failure: Failure },
    /// A packet of the peer's speech.
    voice: frame.Voice,
};

pub const SendError = error{ Empty, TooLong, NotUtf8, Full, AirtimeSpent, PacketTooLong };
pub const VoiceError = error{ Busy, AirtimeSpent, PacketTooLong, RegionNotVerified };

const Outgoing = struct {
    sequence: u16,
    bytes: [frame.max_text]u8,
    len: usize,
    attempts: u8 = 0,
    next_ms: u64,
};

const Ack = struct { to: u16, sequence: u16 };
const Seen = struct { sender: u16, sequence: u16 };

fn milliseconds(microseconds: u64) u64 {
    return (microseconds + 999) / 1000;
}

pub const Link = struct {
    radio: Radio,
    id: u16,
    settings: airtime.Settings,
    budget: airtime.Budget,
    /// The longest packet that the region allows, if it limits it.
    max_packet_us: ?u64,
    prng: std.Random.DefaultPrng,
    next_sequence: u16 = 1,
    /// Someone is talking until then, here or over there. Texts wait: between the packets of a
    /// turn there is little room.
    voice_until_ms: u64 = 0,
    outgoing: [max_outgoing]?Outgoing = @splat(null),
    acks: [8]?Ack = @splat(null),
    seen: [64]?Seen = @splat(null),
    /// Texts given up on, so that a late acknowledgement can still mark one delivered.
    given_up: [8]?u16 = @splat(null),
    given_up_next: usize = 0,
    seen_next: usize = 0,
    events: [32]Event = undefined,
    event_start: usize = 0,
    event_count: usize = 0,

    pub fn init(radio: Radio, id: u16, settings: airtime.Settings, region: airtime.Region, seed: u64) Link {
        return .{ .radio = radio, .id = id, .settings = settings, .budget = .init(region), .max_packet_us = region.maxPacketUs(), .prng = .init(seed) };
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

    pub fn textAirtimeUs(self: *const Link, length: usize) u64 {
        return self.settings.timeOnAirUs(6 + length + 2);
    }

    pub fn voiceAirtimeUs(self: *const Link) u64 {
        return self.settings.timeOnAirUs(frame.voice_size);
    }

    fn packetFits(self: *const Link, cost_us: u64) bool {
        return cost_us <= self.max_packet_us orelse return true;
    }

    /// Texts not yet acknowledged or given up.
    pub fn pending(self: *const Link) usize {
        var count: usize = 0;
        for (self.outgoing) |slot| count += @intFromBool(slot != null);
        return count;
    }

    /// Queues a text and returns its sequence number. It goes out at the next update when the
    /// channel is clear.
    pub fn sendText(self: *Link, text: []const u8, now_ms: u64) SendError!u16 {
        if (text.len == 0) return error.Empty;
        if (text.len > frame.max_text) return error.TooLong;
        if (!std.unicode.utf8ValidateSlice(text)) return error.NotUtf8;
        if (!self.packetFits(self.textAirtimeUs(text.len))) return error.PacketTooLong;
        if (!self.budget.allows(now_ms, self.textAirtimeUs(text.len))) return error.AirtimeSpent;
        const slot = for (&self.outgoing) |*slot| {
            if (slot.* == null) break slot;
        } else return error.Full;
        const sequence = self.next_sequence;
        self.next_sequence +%= 1;
        if (self.next_sequence == 0) self.next_sequence = 1;
        slot.* = .{ .sequence = sequence, .bytes = undefined, .len = text.len, .next_ms = now_ms };
        @memcpy(slot.*.?.bytes[0..text.len], text);
        return sequence;
    }

    fn noteVoice(self: *Link, packet: *const frame.VoicePacket, now_ms: u64) void {
        self.voice_until_ms = if (packet.last) 0 else now_ms + voice_timeout_ms;
    }

    /// Sends a packet of speech now, or says why not.
    pub fn sendVoice(self: *Link, packet: *const frame.VoicePacket, now_ms: u64) VoiceError!void {
        const cost = self.voiceAirtimeUs();
        if (!self.packetFits(cost)) return error.PacketTooLong;
        if (!self.budget.allows(now_ms, cost)) return error.AirtimeSpent;
        if (self.radio.transmitting(now_ms) or self.radio.channelBusy(now_ms)) return error.Busy;
        var buffer: [frame.max_size]u8 = undefined;
        const bytes = frame.encode(.{ .voice = .{ .sender = self.id, .packet = packet.* } }, &buffer);
        self.radio.send(bytes, now_ms) catch |err| return switch (err) {
            error.Transmitting => error.Busy,
            error.RegionNotVerified => error.RegionNotVerified,
        };
        self.budget.spend(now_ms, cost);
        self.noteVoice(packet, now_ms);
    }

    /// Remembers a text. False if it was already heard.
    fn remember(self: *Link, sender: u16, sequence: u16) bool {
        for (self.seen) |slot| if (slot) |seen| if (seen.sender == sender and seen.sequence == sequence) return false;
        self.seen[self.seen_next] = .{ .sender = sender, .sequence = sequence };
        self.seen_next = (self.seen_next + 1) % self.seen.len;
        return true;
    }

    fn queueAck(self: *Link, ack: Ack) void {
        for (&self.acks) |*slot| {
            if (slot.*) |queued| if (std.meta.eql(queued, ack)) return;
            if (slot.* == null) {
                slot.* = ack;
                return;
            }
        }
    }

    fn handle(self: *Link, bytes: []const u8, now_ms: u64) void {
        switch (frame.decode(bytes) catch return) {
            .text => |text| {
                if (text.sender == self.id) return;
                // Every copy is acknowledged, since the last acknowledgement may have been lost.
                self.queueAck(.{ .to = text.sender, .sequence = text.sequence });
                if (!self.remember(text.sender, text.sequence)) return;
                var received: Received = .{ .sender = text.sender, .sequence = text.sequence, .bytes = undefined, .len = text.text.len };
                @memcpy(received.bytes[0..text.text.len], text.text);
                self.push(.{ .received = received });
            },
            .ack => |ack| {
                if (ack.to != self.id) return;
                // Once each: copies of an acknowledgement follow copies of a text.
                for (&self.outgoing) |*slot| if (slot.*) |outgoing| if (outgoing.sequence == ack.sequence) {
                    slot.* = null;
                    return self.push(.{ .delivered = ack.sequence });
                };
                for (&self.given_up) |*slot| if (slot.* == ack.sequence) {
                    slot.* = null;
                    return self.push(.{ .delivered = ack.sequence });
                };
            },
            .voice => |voice| {
                if (voice.sender == self.id) return;
                self.noteVoice(&voice.packet, now_ms);
                self.push(.{ .voice = voice });
            },
        }
    }

    fn pause(self: *Link) u64 {
        return self.prng.random().uintAtMost(u64, backoff_ms);
    }

    fn sendAck(self: *Link, now_ms: u64) bool {
        for (&self.acks) |*slot| {
            const ack = slot.* orelse continue;
            if (self.radio.channelBusy(now_ms)) return true;
            slot.* = null;
            const cost = self.settings.timeOnAirUs(frame.ack_size);
            // Without airtime the sender tries again, and may find some later.
            if (!self.packetFits(cost) or !self.budget.allows(now_ms, cost)) continue;
            var buffer: [frame.max_size]u8 = undefined;
            const bytes = frame.encode(.{ .ack = .{ .sender = self.id, .sequence = ack.sequence, .to = ack.to } }, &buffer);
            self.radio.send(bytes, now_ms) catch return true;
            self.budget.spend(now_ms, cost);
            return true;
        }
        return false;
    }

    fn fail(self: *Link, slot: *?Outgoing, failure: Failure) void {
        const sequence = slot.*.?.sequence;
        self.push(.{ .failed = .{ .sequence = sequence, .failure = failure } });
        self.given_up[self.given_up_next] = sequence;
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
        const cost = self.textAirtimeUs(outgoing.len);
        if (!self.budget.allows(now_ms, cost)) return self.fail(slot, .airtime);
        var buffer: [frame.max_size]u8 = undefined;
        const bytes = frame.encode(.{ .text = .{ .sender = self.id, .sequence = outgoing.sequence, .text = outgoing.bytes[0..outgoing.len] } }, &buffer);
        self.radio.send(bytes, now_ms) catch |err| switch (err) {
            error.Transmitting => return,
            error.RegionNotVerified => return self.fail(slot, .region),
        };
        self.budget.spend(now_ms, cost);
        outgoing.attempts += 1;
        if (outgoing.attempts == 1) self.push(.{ .sent = outgoing.sequence });
        const wait = milliseconds(cost + self.settings.timeOnAirUs(frame.ack_size)) + ack_margin_ms;
        outgoing.next_ms = now_ms + wait + self.pause();
    }

    /// Hears what has arrived, then sends at most one frame: an acknowledgement first, since a
    /// sender is waiting for it, then a text that is due.
    pub fn update(self: *Link, now_ms: u64) void {
        var buffer: [frame.max_size]u8 = undefined;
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
            .init(.{ .simulated = &self.radios[0] }, 0xA11C, .{}, .eu868, seed),
            .init(.{ .simulated = &self.radios[1] }, 0x5A44, .{}, .eu868, seed + 1),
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

var test_pair: TestPair = .{};
const test_packet: frame.VoicePacket = .{ .session = 1, .sequence = 0, .speech = @splat(7) };

test "a text is acknowledged and delivered once" {
    test_pair = .{};
    test_pair.setUp(.{}, 1);
    const sequence = try test_pair.links[0].sendText("Got it", 0);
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
    const sequence = try test_pair.links[0].sendText("Are you there?", 0);
    test_pair.run(10_000);
    try std.testing.expectEqual(1, TestPair.count(&test_pair.links[1], .received));
    try std.testing.expectEqual(Event{ .sent = sequence }, test_pair.links[0].nextEvent().?);
    try std.testing.expectEqual(Event{ .failed = .{ .sequence = sequence, .failure = .no_ack } }, test_pair.links[0].nextEvent().?);
    // Four texts and four acknowledgements were sent.
    const text_us = test_pair.links[0].textAirtimeUs(14);
    try std.testing.expectEqual(4 * text_us, test_pair.links[0].budget.used(test_pair.now));
    try std.testing.expectEqual(4 * test_pair.links[1].settings.timeOnAirUs(frame.ack_size), test_pair.links[1].budget.used(test_pair.now));
}

test "late acknowledgements bring retries and duplicates, and still one copy each" {
    test_pair = .{};
    test_pair.setUp(.{ .late_ms = 900 }, 3);
    var sequences: [5]u16 = undefined;
    for (&sequences, 0..) |*sequence, index| sequence.* = try test_pair.links[0].sendText(&.{'a' + @as(u8, @intCast(index))}, 0);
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
    const sequence = try test_pair.links[0].sendText("Got it", 0);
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
    _ = try test_pair.links[0].sendText("Waiting at the gate.", 0);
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
    try std.testing.expectError(error.AirtimeSpent, link.sendText("Bring the spare battery.", 0));
    try std.testing.expectError(error.AirtimeSpent, link.sendVoice(&test_packet, 0));

    test_pair = .{};
    test_pair.setUp(.{}, 6);
    test_pair.radios[0].faults.loss_percent = 100;
    const sequence = try link.sendText("Bring the spare battery.", 0);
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
    try std.testing.expectError(error.Empty, link.sendText("", 0));
    try std.testing.expectError(error.TooLong, link.sendText(&long, 0));
    try std.testing.expectError(error.NotUtf8, link.sendText(&.{0xE4}, 0));
    for (0..max_outgoing) |_| _ = try link.sendText("x", 0);
    try std.testing.expectError(error.Full, link.sendText("x", 0));
}

test "voice frames reach the peer, and wait for a clear channel" {
    test_pair = .{};
    test_pair.setUp(.{}, 8);
    try test_pair.links[0].sendVoice(&test_packet, 0);
    try std.testing.expectError(error.Busy, test_pair.links[0].sendVoice(&test_packet, 10));
    try std.testing.expectError(error.Busy, test_pair.links[1].sendVoice(&test_packet, 10));
    test_pair.run(200);
    try std.testing.expectEqual(frame.Voice{ .sender = 0xA11C, .packet = test_packet }, test_pair.links[1].nextEvent().?.voice);
}

test "a text waits until the turn has ended, here and over there" {
    for ([_]bool{ true, false }) |has_last| for (0..2) |side| {
        test_pair = .{};
        test_pair.setUp(.{}, 9);
        _ = try test_pair.links[side].sendText("Got it", 0);
        // Side 0 talks for 1.6 s.
        for (0..10) |index| {
            try test_pair.links[0].sendVoice(&.{ .session = 1, .sequence = @intCast(index), .speech = @splat(7) }, test_pair.now);
            // The first look comes before the peer can have heard anything.
            if (index == 0 and side == 1) test_pair.links[1].outgoing[0].?.next_ms = 60;
            test_pair.run(160);
        }
        try std.testing.expectEqual(1, test_pair.links[side].pending());
        if (has_last) try test_pair.links[0].sendVoice(&.{ .session = 1, .sequence = 10, .last = true, .speech = null }, test_pair.now);
        test_pair.run(if (has_last) 700 else voice_timeout_ms + 700);
        try std.testing.expectEqual(0, test_pair.links[side].pending());
    };
}
