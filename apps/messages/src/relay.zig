//! Sends and hears packets for a game for two, over the radio of the cap: `qubix-messages --relay`. kit/relay.zig has the
//! lines that it and the game say.
//!
//!     join <name> <password>    first, from the game: a private channel that both players are in
//!     ready <radio> <region> <dBm> <packet us> <answer us> <percent of an hour> <left us> <pace ms>
//!     failed <why> <left us>, delivered <left us>
//!     old                        a packet of the game came, more than ten minutes away from the clock here
//!
//! A packet is a text in that channel, so everything holds for it that holds for a text: the region that the user has
//! confirmed, the power, the record of the airtime, waiting for a clear channel, and the answer. Besides, there is a pace.
//! A game goes on for longer than a conversation, so it may only start a packet so often that an hour of the longest ones,
//! with an answer to each and every second one sent again, stays within the share that a game should have. More copies go
//! out when nearly everything is lost. They are counted like all others, so the limit of the region holds in any case.

const std = @import("std");
const kit = @import("kit");
const airtime = @import("airtime.zig");
const channels = @import("channel.zig");
const links = @import("link.zig");
const sim = @import("sim.zig");

const Link = links.Link;

/// The longest packet in bytes, and as the word that goes on the air.
pub const max_packet = 18;
const max_word = std.base64.url_safe_no_pad.Encoder.calcSize(max_packet);
/// The share of an hour that a game aims at where the region has no limit on time, to leave the channel to others. It is
/// our own aim and no limit.
const polite_percent = 25;

/// How far apart the packets of one player have to start.
fn paceMs(region: airtime.Region, round_us: u64) u64 {
    const percent: u64 = @min(region.dutyPercent(), polite_percent);
    return std.math.divCeil(u64, round_us * 3 * 100, 2 * percent * 1000) catch unreachable;
}

pub const Outcome = union(enum) { heard: []const u8, old, sent, delivered, failed: []const u8 };

pub const Relay = struct {
    link: *Link,
    channel: channels.Id,
    /// When the last packet of the game was taken.
    last_ms: ?u64 = null,
    /// The packet that is on its way.
    waiting: ?u16 = null,
    word: [@import("frame.zig").max_text]u8 = undefined,

    pub fn init(link: *Link, channel: channels.Channel) Relay {
        link.join(&.{channel});
        link.current = channel.id();
        return .{ .link = link, .channel = channel.id() };
    }

    fn packetUs(self: *const Relay) u64 {
        return self.link.textAirtimeUs(self.channel, max_word);
    }

    /// What this device sends for a round: its own packet, and the answer to that of the other one.
    fn roundUs(self: *const Relay) u64 {
        return self.packetUs() + self.link.ackAirtimeUs(self.channel);
    }

    pub fn pace(self: *const Relay) u64 {
        return paceMs(self.link.regionInUse(), self.roundUs());
    }

    /// Takes a packet of the game. Otherwise it says in a word why not.
    pub fn send(self: *Relay, word: []const u8, now_ms: u64) ?[]const u8 {
        var bytes: [max_packet]u8 = undefined;
        if (kit.relay.decode(word, &bytes) == null) return "packet";
        if (self.waiting != null) return "busy";
        if (self.last_ms) |last| if (now_ms < last + self.pace()) return "early";
        self.waiting = self.link.sendText(self.channel, word, now_ms) catch |err| return switch (err) {
            error.AirtimeSpent => "airtime",
            error.NoRegion => "region",
            else => "radio",
        };
        self.last_ms = now_ms;
        return null;
    }

    /// What has happened since the last call. A word that was heard lasts until the next one.
    pub fn next(self: *Relay) ?Outcome {
        while (self.link.nextEvent()) |event| switch (event) {
            .received => |received| {
                if (received.channel != self.channel) continue;
                @memcpy(self.word[0..received.len], received.text());
                const word = self.word[0..received.len];
                var bytes: [max_packet]u8 = undefined;
                if (kit.relay.decode(word, &bytes) == null) continue;
                // It may be a recording, so the game doesn't get it. But the other side takes it for delivered.
                return if (received.is_old) .old else .{ .heard = word };
            },
            .sent => |sequence| if (sequence == self.waiting) return .sent,
            .delivered => |sequence| if (sequence == self.waiting) {
                self.waiting = null;
                return .delivered;
            },
            .failed => |failed| if (failed.sequence == self.waiting) {
                self.waiting = null;
                return .{ .failed = switch (failed.failure) {
                    .no_ack => "answer",
                    .airtime, .record => "airtime",
                    .radio, .changed => "radio",
                } };
            },
            .sending, .voice => {},
        };
        return null;
    }

    /// Nothing of the last packets is left to do, neither here nor for the other side, which waits for an answer.
    fn isQuiet(self: *const Relay, now_ms: u64) bool {
        for (self.link.acks) |ack| if (ack != null) return false;
        return self.waiting == null and !self.link.radio.transmitting(now_ms);
    }

    /// How long a packet and its answer take when both arrive at once, with some room.
    fn exchangeMs(self: *const Relay) u64 {
        return self.roundUs() / 1000 + 200;
    }

    pub fn left(self: *const Relay, now_ms: u64) u64 {
        return self.link.budget.remaining(now_ms);
    }

    /// The first line of the relay.
    pub fn describe(self: *const Relay, now_ms: u64, buffer: []u8) []const u8 {
        const region = self.link.regionInUse();
        return std.fmt.bufPrint(buffer, "ready {s} {s} {d} {d} {d} {d} {d} {d}", .{
            if (self.link.kind == .lora) "lora" else "sub-ghz",
            region.key(),
            region.plan(self.link.kind, .private).power_dbm,
            self.packetUs(),
            self.link.ackAirtimeUs(self.channel),
            region.dutyPercent(),
            self.left(now_ms),
            self.pace(),
        }) catch unreachable;
    }
};

/// The channel that a game asks for. Null when the line isn't one.
pub fn channelOf(io: std.Io, line: []const u8) !?channels.Channel {
    var words = std.mem.splitScalar(u8, std.mem.cutPrefix(u8, line, "join ") orelse return null, ' ');
    const name = words.first();
    const password = words.next() orelse return null;
    if (words.next() != null or name.len == 0 or name.len > channels.max_name or password.len == 0 or password.len > channels.max_password) return null;
    var channel: channels.Channel = .{ .name = .{}, .key = try channels.makeKey(io, name, password) };
    channel.name.set(name);
    return channel;
}

/// How long the last packets may still take after the game has gone, such as the one that says goodbye. The radio is free
/// for other apps after it.
const farewell_ms = 2_500;

/// Ends what is under way, so that the radio isn't turned off in the middle of it. A goodbye that was refused because of
/// the pace goes out too if the pace allows it in this time. Otherwise the other player notices by the silence.
const Farewell = struct {
    relay: *Relay,
    word: ?[]const u8,
    until_ms: u64,

    /// False when the radio can be turned off.
    fn goesOn(self: *Farewell, now_ms: u64) bool {
        const link = self.relay.link;
        if (link.is_stopped) return false;
        // Nothing new starts after the end. What is on the air has the time that it needs.
        if (now_ms >= self.until_ms) return link.radio.transmitting(now_ms) and now_ms < self.until_ms + self.relay.exchangeMs();
        link.update(now_ms);
        while (self.relay.next()) |_| {}
        if (self.word) |word| {
            const why = if (now_ms + self.relay.exchangeMs() > self.until_ms) "late" else self.relay.send(word, now_ms) orelse "";
            if (!isForLater(why)) self.word = null;
        }
        return self.word != null or !self.relay.isQuiet(now_ms);
    }
};

/// Whether a packet that was refused for this reason may go out soon.
fn isForLater(why: []const u8) bool {
    return std.mem.eql(u8, why, "early") or std.mem.eql(u8, why, "busy");
}

/// Passes packets on until the game has gone, or sends nothing for a while.
pub fn run(relay: *Relay, lines: *kit.relay.Lines, clock: *const fn (std.Io) u64) !void {
    var buffer: [160]u8 = undefined;
    lines.say("{s}", .{relay.describe(clock(lines.io), &buffer)});
    var asked_ms = clock(lines.io);
    // The last packet, if it was refused only for now.
    var refused_buffer: [max_word]u8 = undefined;
    var refused: ?[]const u8 = null;
    while (true) {
        const now = clock(lines.io);
        relay.link.clock_s = std.math.cast(u32, std.Io.Clock.real.now(lines.io).toSeconds()) orelse 0;
        relay.link.update(now);
        while (relay.next()) |outcome| switch (outcome) {
            .heard => |word| lines.say("heard {s}", .{word}),
            .old => lines.say("old", .{}),
            .sent => lines.say("sent", .{}),
            .delivered => lines.say("delivered {d}", .{relay.left(now)}),
            .failed => |why| lines.say("failed {s} {d}", .{ why, relay.left(now) }),
        };
        if (relay.link.is_stopped) return lines.say("problem The radio stopped. Leave the game and start it again.", .{});
        if (now > asked_ms + kit.relay.idle_ms) return lines.say("problem Nobody played for 3 minutes, so the radio is off.", .{});
        const wait = @min(20, relay.link.radio.lookAgainMs(now));
        const line = lines.next(wait) catch {
            var farewell: Farewell = .{ .relay = relay, .word = refused, .until_ms = clock(lines.io) + farewell_ms };
            while (farewell.goesOn(clock(lines.io))) lines.io.sleep(.fromMilliseconds(5), .awake) catch return;
            return;
        } orelse continue;
        const word = std.mem.cutPrefix(u8, line, "send ") orelse continue;
        asked_ms = now;
        refused = null;
        if (relay.send(word, now)) |why| {
            lines.say("failed {s} {d}", .{ why, relay.left(now) });
            if (isForLater(why)) {
                @memcpy(refused_buffer[0..word.len], word);
                refused = refused_buffer[0..word.len];
            }
        }
    }
}

const TestGame = struct {
    air: sim.Air = .{},
    radios: [2]sim.Sim = undefined,
    links: [2]Link = undefined,
    relays: [2]Relay = undefined,

    fn setUp(self: *TestGame, kind: airtime.Kind, region: airtime.Region, faults: sim.Faults) void {
        const channel: channels.Channel = .{ .name = .{}, .key = @splat(7) };
        self.radios = sim.pair(&self.air, faults, 11);
        for (&self.links, &self.radios, &self.relays, 0..) |*link, *radio, *relay, side| {
            link.* = .init(.{ .simulated = radio }, @intCast(side + 1), .{ .kind = kind, .region = region, .seed = side }, 0);
            relay.* = .init(link, channel);
            // As in a real start the radio has its settings before the first packet.
            link.update(0);
        }
    }
};

var test_game: TestGame = .{};

test "a packet of the game reaches the other player once, and is answered" {
    for (std.enums.values(airtime.Kind)) |kind| {
        test_game = .{};
        test_game.setUp(kind, .europe, .{});
        try std.testing.expectEqual(null, test_game.relays[0].send("AAECAwQFBgcICQ", 0));
        try std.testing.expectEqualStrings("busy", test_game.relays[0].send("AAEC", 0).?);
        var heard: usize = 0;
        var delivered: usize = 0;
        var now: u64 = 0;
        while (now < 3000) : (now += 10) for (&test_game.relays, 0..) |*relay, side| {
            relay.link.update(now);
            while (relay.next()) |outcome| switch (outcome) {
                .heard => |word| {
                    try std.testing.expectEqualStrings("AAECAwQFBgcICQ", word);
                    try std.testing.expectEqual(1, side);
                    heard += 1;
                },
                .delivered => delivered += 1,
                .sent => {},
                .old, .failed => return error.TestUnexpectedResult,
            };
        };
        try std.testing.expectEqual(1, heard);
        try std.testing.expectEqual(1, delivered);
    }
}

test "an hour at the pace of a game stays within the limit of every region, also with every second packet repeated" {
    for (std.enums.values(airtime.Region)) |region| for (std.enums.values(airtime.Kind)) |kind| {
        test_game = .{};
        test_game.setUp(kind, region, .{});
        const relay = &test_game.relays[0];
        const rounds = airtime.hour_ms / relay.pace() + 1;
        const used = rounds * relay.roundUs() * 3 / 2;
        const limit = airtime.hour_ms * 1000 * region.dutyPercent() / 100;
        // One packet may start with the hour and one end with it.
        try std.testing.expect(used <= limit + relay.roundUs() * 3 / 2);
        // And nobody waits longer than a round of planning takes.
        try std.testing.expect(relay.pace() <= @as(u64, if (kind == .lora) 3_000 else 9_000));
    };
}

test "a packet whose clock is too far away is told to the game, and isn't given to it" {
    for (std.enums.values(airtime.Kind)) |kind| for ([_]u32{ 600, 601 }) |apart| {
        test_game = .{};
        test_game.setUp(kind, .europe, .{});
        test_game.links[0].clock_s = 1_000_000;
        test_game.links[1].clock_s = 1_000_000 + apart;
        try std.testing.expectEqual(null, test_game.relays[0].send("AAEC", 0));
        var got: struct { heard: usize = 0, old: usize = 0, delivered: usize = 0 } = .{};
        var now: u64 = 0;
        while (now < 3000) : (now += 10) for (&test_game.relays) |*relay| {
            relay.link.update(now);
            while (relay.next()) |outcome| switch (outcome) {
                .heard => got.heard += 1,
                .old => got.old += 1,
                .delivered => got.delivered += 1,
                .sent => {},
                .failed => return error.TestUnexpectedResult,
            };
        };
        try std.testing.expectEqual(1, got.delivered);
        try std.testing.expectEqual(@intFromBool(apart <= 600), got.heard);
        try std.testing.expectEqual(@intFromBool(apart > 600), got.old);
    };
}

test "a goodbye waits for the pace, or stays out, and the radio is free soon" {
    for (std.enums.values(airtime.Region)) |region| for (std.enums.values(airtime.Kind)) |kind| for ([_]u64{ 500, 1500, 7000 }) |left_ms| {
        test_game = .{};
        test_game.setUp(kind, region, .{});
        const relay = &test_game.relays[0];
        const other = &test_game.relays[1];
        try std.testing.expectEqual(null, relay.send("AAEC", 0));
        var now: u64 = 0;
        while (now < left_ms) : (now += 5) for (&test_game.relays) |*each| {
            each.link.update(now);
            while (each.next()) |_| {}
        };
        // The game says goodbye and closes the pipe.
        const word = "BwAA";
        var farewell: Farewell = .{ .relay = relay, .word = if (relay.send(word, now) == null) null else word, .until_ms = now + farewell_ms };
        const used = relay.link.budget.remaining(now);
        const can_go = @max(left_ms, relay.pace()) + relay.exchangeMs() <= left_ms + farewell_ms;
        var heard = false;
        while (farewell.goesOn(now)) : (now += 5) {
            other.link.update(now);
            while (other.next()) |outcome| if (outcome == .heard) {
                heard = true;
                try std.testing.expect(relay.last_ms.? >= relay.pace());
            };
        }
        try std.testing.expectEqual(can_go, heard);
        if (!can_go) try std.testing.expectEqual(used, relay.link.budget.remaining(now));
        // Nothing is on the air any more, also not the second half of a packet.
        try std.testing.expect(now <= left_ms + farewell_ms + relay.exchangeMs() and !relay.link.radio.transmitting(now));
    };
}

test "whoever hears the goodbye still answers it before the radio goes off" {
    test_game = .{};
    test_game.setUp(.lora, .europe, .{});
    const relay = &test_game.relays[0];
    const other = &test_game.relays[1];
    try std.testing.expectEqual(null, relay.send("BwAA", 0));
    var farewell: ?Farewell = null;
    var is_delivered = false;
    var now: u64 = 0;
    while (now < 2000) : (now += 5) {
        relay.link.update(now);
        while (relay.next()) |outcome| is_delivered = is_delivered or outcome == .delivered;
        if (farewell) |*ending| {
            if (!ending.goesOn(now)) break;
            continue;
        }
        other.link.update(now);
        // Its game closes the pipe as soon as it hears the goodbye.
        while (other.next()) |outcome| if (outcome == .heard) {
            farewell = .{ .relay = other, .word = null, .until_ms = now + farewell_ms };
        };
    }
    while (now < 2500) : (now += 5) {
        relay.link.update(now);
        while (relay.next()) |outcome| is_delivered = is_delivered or outcome == .delivered;
    }
    try std.testing.expect(is_delivered);
    // Once was enough.
    try std.testing.expect(relay.link.budget.used(now) <= relay.packetUs());
}

test "with nearly every packet lost a game sends more than it aims at, and never more than the region allows" {
    for ([_]airtime.Region{ .europe, .north_america }) |region| for (std.enums.values(airtime.Kind)) |kind| {
        test_game = .{};
        test_game.setUp(kind, region, .{ .loss_percent = 100 });
        const relay = &test_game.relays[0];
        const before = relay.left(0);
        var now: u64 = 0;
        var again_ms: u64 = 0;
        var least = before;
        while (now < airtime.hour_ms - 1) : (now += 10) {
            relay.link.update(now);
            // The player presses Enter as soon as nobody has answered.
            while (relay.next()) |outcome| if (outcome == .failed) {
                again_ms = now + 250;
            };
            if (now >= again_ms and relay.waiting == null) _ = relay.send("AAECAwQFBgcICQoL", now);
            least = @min(least, relay.left(now));
        }
        const used = before - least;
        const hour_us = airtime.hour_ms * 1000;
        try std.testing.expect(used <= hour_us * region.dutyPercent() / 100);
        try std.testing.expect(used <= hour_us / 3);
    };
}

test "a game can't send faster than its pace, nor anything without a region or that is no packet" {
    test_game = .{};
    test_game.setUp(.lora, .europe, .{});
    const relay = &test_game.relays[0];
    for ([_][]const u8{ "", "hello there", "A", "AAAAAAAAAAAAAAAAAAAAAAAAAAAA" }) |bad| try std.testing.expectEqualStrings("packet", relay.send(bad, 0).?);
    try std.testing.expectEqual(null, relay.send("AAEC", 0));
    var now: u64 = 0;
    while (relay.waiting != null) : (now += 10) for (&test_game.relays) |*each| {
        each.link.update(now);
        while (each.next()) |_| {}
    };
    try std.testing.expect(now < relay.pace());
    try std.testing.expectEqualStrings("early", relay.send("AAEC", relay.pace() - 1).?);
    try std.testing.expectEqual(null, relay.send("AAEC", relay.pace()));
    test_game.setUp(.lora, .europe, .{});
    test_game.links[0].region = null;
    try std.testing.expectEqualStrings("region", test_game.relays[0].send("AAEC", 0).?);
}

test "without airtime nothing is sent, and the game hears why" {
    test_game = .{};
    test_game.setUp(.lora, .europe, .{});
    test_game.links[0].budget.put(0, 360_000_000);
    try std.testing.expectEqualStrings("airtime", test_game.relays[0].send("AAEC", 0).?);
    try std.testing.expectEqual(0, test_game.relays[0].left(0));
}

test "without the other player the game hears that nobody answers" {
    test_game = .{};
    test_game.setUp(.lora, .north_america, .{ .loss_percent = 100 });
    const relay = &test_game.relays[0];
    try std.testing.expectEqual(null, relay.send("AAEC", 0));
    var now: u64 = 0;
    while (now < 10_000) : (now += 10) {
        relay.link.update(now);
        while (relay.next()) |outcome| if (outcome == .failed) return try std.testing.expectEqualStrings("answer", outcome.failed);
    }
    return error.TestUnexpectedResult;
}

test "a radio that stops ends the relay, and the game hears why" {
    test_game = .{};
    test_game.setUp(.lora, .europe, .{});
    test_game.radios[0].broken.receive = true;
    const io = std.testing.io;
    var directory = std.testing.tmpDir(.{});
    defer directory.cleanup();
    // The game is still there: without the end of the relay this line would be read.
    try directory.dir.writeFile(io, .{ .sub_path = "asked", .data = "send AAEC\n" });
    const asked = try directory.dir.openFile(io, "asked", .{});
    defer asked.close(io);
    const said = try directory.dir.createFile(io, "said", .{});
    defer said.close(io);
    var lines: kit.relay.Lines = .{ .io = io, .input = .{ .file = asked }, .out = said };
    const still = struct {
        fn clock(_: std.Io) u64 {
            return 0;
        }
    }.clock;
    try run(&test_game.relays[0], &lines, still);
    var buffer: [400]u8 = undefined;
    const text = try directory.dir.readFile(io, "said", &buffer);
    try std.testing.expect(std.mem.startsWith(u8, text, "ready lora europe "));
    try std.testing.expect(std.mem.endsWith(u8, text, "\nproblem The radio stopped. Leave the game and start it again.\n"));
    try std.testing.expectEqual(0, test_game.links[0].budget.used(0));
}

test "the line that joins has a name and a password" {
    for ([_][]const u8{ "", "join", "join ", "join tank", "join tank ", "join a b c", "send AAEC", "join abcdefghijklmnopq K7QM2X" }) |bad|
        try std.testing.expectEqual(null, try channelOf(std.testing.io, bad));
}
