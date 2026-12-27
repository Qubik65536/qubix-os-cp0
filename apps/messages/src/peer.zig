//! A simulated peer for the emulator and the tests: a second device in the same process that
//! sends a few texts on a schedule, talks for a moment now and then, and acknowledges texts. What
//! it is told it says back, so that one person can hear what the codec and the link do to a voice.
//!
//! It is always in the channel that the app uses, and has Talk open when the app has, as if it did what the user does. It
//! writes nothing while Talk pauses the texts.
//!
//! peer.speech is what it says by itself: 19 packets of a made-up voice, an impulse train through
//! three formants, coded with `c2enc 1300`.

const std = @import("std");
const airtime = @import("airtime.zig");
const channels = @import("channel.zig");
const codec = @import("codec.zig");
const frame = @import("frame.zig");
const links = @import("link.zig");
const sim = @import("sim.zig");

const Step = union(enum) {
    text: []const u8,
    talk,
};

/// What the peer does, one step after another, and how long it waits before each.
const script = [_]struct { wait_ms: u32, step: Step }{
    .{ .wait_ms = 3000, .step = .{ .text = "Are you there?" } },
    .{ .wait_ms = 7000, .step = .{ .text = "Waiting at the gate." } },
    .{ .wait_ms = 6000, .step = .talk },
    .{ .wait_ms = 8000, .step = .{ .text = "Bring the spare battery." } },
};

const speech = @embedFile("peer.speech");
/// More than a turn of the app has.
const max_packets = 200;
/// It answers so long after a turn has ended.
const answer_ms = 800;

/// What the peer says: null is a packet that it didn't hear itself.
const Turn = struct {
    packets: [max_packets]?[frame.speech_bytes]u8 = @splat(null),
    count: usize = 0,
};

pub const Peer = struct {
    radio: sim.Sim,
    link: links.Link,
    step: usize = 0,
    next_ms: u64,
    /// What it says or will say, and the next packet of it while it talks.
    turn: Turn = .{},
    next_packet: ?usize = null,
    next_voice_ms: u64 = 0,
    session: u8 = 0,
    /// The turn that it hears, and when it says it back.
    heard_session: ?u8 = null,
    answer_at_ms: ?u64 = null,
    /// Texts it has queued, and those the other side has acknowledged.
    sent: usize = 0,
    delivered: usize = 0,
    received: usize = 0,

    /// Sets up the peer in place, on side 1 of `air`: its link points to its own radio.
    pub fn init(self: *Peer, air: *sim.Air, id: u16, options: links.Options, faults: sim.Faults) void {
        self.* = .{
            .radio = .init(.{ .memory = .{ .air = air, .side = 1 } }, faults, options.seed),
            .link = undefined,
            .next_ms = script[0].wait_ms,
        };
        self.link = .init(.{ .simulated = &self.radio }, id, options, 0);
        self.link.name.set("Ada");
    }

    fn startTalking(self: *Peer, now_ms: u64) void {
        self.session +%= 1;
        self.next_packet = 0;
        self.next_voice_ms = now_ms;
    }

    fn talk(self: *Peer, now_ms: u64) void {
        const index = self.next_packet orelse return;
        if (now_ms < self.next_voice_ms) return;
        const last = index + 1 >= self.turn.count;
        const packet: frame.VoicePacket = .{ .session = self.session, .sequence = @intCast(index), .last = last, .speech = self.turn.packets[index] };
        // A packet that can't go is speech lost.
        self.link.sendVoice(self.link.current, &packet, now_ms) catch {};
        // Not from now on: each tick is a little late, and that would add up.
        self.next_voice_ms += codec.packet_ms;
        self.next_packet = if (last) null else index + 1;
    }

    fn hear(self: *Peer, packet: *const frame.VoicePacket, now_ms: u64) void {
        self.next_packet = null;
        if (self.heard_session != packet.session) {
            self.heard_session = packet.session;
            self.turn = .{};
        }
        if (packet.sequence < max_packets) {
            self.turn.packets[packet.sequence] = packet.speech;
            self.turn.count = @max(self.turn.count, packet.sequence + 1);
        }
        self.answer_at_ms = now_ms + answer_ms + @as(u64, if (packet.last) 0 else links.voice_timeout_ms);
    }

    pub fn tick(self: *Peer, now_ms: u64) void {
        self.link.update(now_ms);
        while (self.link.nextEvent()) |event| switch (event) {
            .delivered => self.delivered += 1,
            .received => self.received += 1,
            .voice => |voice| self.hear(&voice.heard.packet, now_ms),
            else => {},
        };
        if (self.answer_at_ms) |at| if (now_ms >= at) {
            self.answer_at_ms = null;
            self.startTalking(now_ms);
        };
        self.talk(now_ms);
        if (now_ms < self.next_ms) return;
        switch (script[self.step].step) {
            .text => |text| if (self.link.talk_is_open and self.link.bothOpenTalk(self.link.current)) {} else if (self.link.sendText(self.link.current, text, now_ms)) |_| {
                self.sent += 1;
            } else |_| {},
            // Not over someone, nor over its own answer.
            .talk => if (self.answer_at_ms == null and self.next_packet == null) {
                self.turn = .{ .count = speech.len / frame.speech_bytes };
                for (self.turn.packets[0..self.turn.count], 0..) |*packet, index| packet.* = speech[index * frame.speech_bytes ..][0..frame.speech_bytes].*;
                self.startTalking(now_ms);
            },
        }
        self.step = (self.step + 1) % script.len;
        self.next_ms = now_ms + script[self.step].wait_ms;
    }
};

const test_channel: channels.Channel = .{ .name = .init("Friends"), .key = @splat(1) };

test "the peer sends its texts and talks on schedule" {
    var air: sim.Air = .{};
    var peer: Peer = undefined;
    peer.init(&air, 0x5A44, .{ .region = .europe, .seed = 1 }, .{});
    var radio: sim.Sim = .init(.{ .memory = .{ .air = &air, .side = 0 } }, .{}, 2);
    var link: links.Link = .init(.{ .simulated = &radio }, 0xA11C, .{ .region = .europe, .seed = 3 }, 0);
    for ([_]*links.Link{ &link, &peer.link }) |each| {
        each.join(&.{test_channel});
        each.current = test_channel.id();
    }
    var texts: usize = 0;
    var voice: usize = 0;
    var now: u64 = 0;
    // The script takes 24 s, then starts over.
    while (now < 26_000) : (now += 20) {
        peer.tick(now);
        link.update(now);
        while (link.nextEvent()) |event| switch (event) {
            .received => texts += 1,
            .voice => voice += 1,
            else => {},
        };
    }
    try std.testing.expectEqual(3, texts);
    try std.testing.expectEqual(3, peer.delivered);
    try std.testing.expectEqual(19, voice);
}

test "the peer says back what it was told, with the gaps" {
    var air: sim.Air = .{};
    var peer: Peer = undefined;
    peer.init(&air, 0x5A44, .{ .region = .europe, .seed = 1 }, .{});
    // Its own texts and turns stay out of this.
    peer.next_ms = std.math.maxInt(u64);
    var radio: sim.Sim = .init(.{ .memory = .{ .air = &air, .side = 0 } }, .{}, 2);
    var link: links.Link = .init(.{ .simulated = &radio }, 0xA11C, .{ .region = .europe, .seed = 3 }, 0);
    for ([_]*links.Link{ &link, &peer.link }) |each| {
        each.join(&.{test_channel});
        each.current = test_channel.id();
    }
    link.update(0);
    peer.link.update(0);
    // The end is lost once.
    for ([_]bool{ true, false }, 1..) |has_last, session| {
        var said: [5]?u8 = .{ 1, null, 3, 4, 5 };
        if (!has_last) said[4] = null;
        const start: u64 = session * 10_000;
        var heard: [5]?u8 = @splat(null);
        var ends: usize = 0;
        var now = start;
        while (now < start + 5000) : (now += 20) {
            const index = (now - start) / codec.packet_ms;
            if ((now - start) % codec.packet_ms == 0 and index < said.len) if (said[index]) |byte| {
                try link.sendVoice(test_channel.id(), &.{ .session = @intCast(session), .sequence = @intCast(index), .last = index == 4, .speech = @splat(byte) }, now);
            };
            peer.tick(now);
            link.update(now);
            while (link.nextEvent()) |event| {
                const packet = event.voice.heard.packet;
                heard[packet.sequence] = if (packet.speech) |bytes| bytes[0] else null;
                ends += @intFromBool(packet.last);
            }
        }
        try std.testing.expectEqual(said, heard);
        try std.testing.expectEqual(1, ends);
    }
}
