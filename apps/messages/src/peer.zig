//! A simulated peer for the emulator and the tests: a second device in the same process that
//! sends a few texts on a schedule, talks for a moment now and then, and acknowledges texts.

const std = @import("std");
const airtime = @import("airtime.zig");
const frame = @import("frame.zig");
const links = @import("link.zig");
const sim = @import("sim.zig");

const Step = union(enum) {
    text: []const u8,
    talk_ms: u32,
};

/// What the peer does, one step after another, and how long it waits before each.
const script = [_]struct { wait_ms: u32, step: Step }{
    .{ .wait_ms = 3000, .step = .{ .text = "Are you there?" } },
    .{ .wait_ms = 7000, .step = .{ .text = "Waiting at the gate." } },
    .{ .wait_ms = 6000, .step = .{ .talk_ms = 3000 } },
    .{ .wait_ms = 8000, .step = .{ .text = "Bring the spare battery." } },
};

const voice_frame_ms = 160;

pub const Peer = struct {
    radio: sim.Sim,
    link: links.Link,
    step: usize = 0,
    next_ms: u64,
    talk_until_ms: ?u64 = null,
    next_voice_ms: u64 = 0,
    session: u8 = 0,
    /// Texts it has queued, and those the other side has acknowledged.
    sent: usize = 0,
    delivered: usize = 0,
    received: usize = 0,

    /// Sets up the peer in place, on side 1 of `air`: its link points to its own radio.
    pub fn init(self: *Peer, air: *sim.Air, id: u16, settings: airtime.Settings, region: airtime.Region, faults: sim.Faults, seed: u64) void {
        self.* = .{
            .radio = .init(.{ .memory = .{ .air = air, .side = 1 } }, settings, faults, seed),
            .link = undefined,
            .next_ms = script[0].wait_ms,
        };
        self.link = .init(.{ .simulated = &self.radio }, id, settings, region, seed ^ 0x5eed);
    }

    fn talk(self: *Peer, now_ms: u64) void {
        const until = self.talk_until_ms orelse return;
        if (now_ms < self.next_voice_ms) return;
        const last = now_ms >= until;
        // A frame that can't go is speech lost, as it would be on air.
        self.link.sendVoice(self.session, last, now_ms) catch {};
        self.next_voice_ms = now_ms + voice_frame_ms;
        if (last) self.talk_until_ms = null;
    }

    pub fn tick(self: *Peer, now_ms: u64) void {
        self.link.update(now_ms);
        while (self.link.nextEvent()) |event| switch (event) {
            .delivered => self.delivered += 1,
            .received => self.received += 1,
            else => {},
        };
        self.talk(now_ms);
        if (now_ms < self.next_ms) return;
        switch (script[self.step].step) {
            .text => |text| if (self.link.sendText(text, now_ms)) |_| {
                self.sent += 1;
            } else |_| {},
            .talk_ms => |ms| {
                self.session +%= 1;
                self.talk_until_ms = now_ms + ms;
                self.next_voice_ms = now_ms;
            },
        }
        self.step = (self.step + 1) % script.len;
        self.next_ms = now_ms + script[self.step].wait_ms;
    }
};

test "the peer sends its texts and talks on schedule" {
    var air: sim.Air = .{};
    var peer: Peer = undefined;
    peer.init(&air, 0x5A44, .{}, .eu868, .{}, 1);
    var radio: sim.Sim = .init(.{ .memory = .{ .air = &air, .side = 0 } }, .{}, .{}, 2);
    var link: links.Link = .init(.{ .simulated = &radio }, 0xA11C, .{}, .eu868, 3);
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
    // Three seconds in frames of 160 ms, and the last one.
    try std.testing.expect(voice >= 18 and voice <= 20);
}
