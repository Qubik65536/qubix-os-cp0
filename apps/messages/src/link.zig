//! The link between devices: texts with acknowledgements, retries and no duplicates, and
//! voice, all within the airtime that the region allows.
//!
//! It acknowledges a text in the channel it came from. channel.zig locks what belongs to a private one, and
//! public.zig has the format of the public one, which the official apps share. Those don't acknowledge a text over
//! LoRa, so there it goes out once.
//!
//! Over LoRa the public channel and the private ones have different settings, and a radio hears only one of them at
//! a time: that of the channel in use. It changes for a text of the other kind, and stays until that is done.
//!
//! The public channel is far too slow for speech, and so is Sub-GHz as the official app sets it. So while Talk is open the
//! radio has settings that are fast enough: over LoRa those of the private channels, and over Sub-GHz some of their own.
//! The other side has to have Talk open too, except in a private channel over LoRa, which is always fast enough. The
//! official apps have no speech.
//!
//! A text goes out when the channel is clear. The receiver acknowledges every copy it hears,
//! and keeps only the first. Without an acknowledgement the sender tries again, up to four
//! times in all, after a random pause so that two senders don't keep colliding.
//!
//! When the radio fails while it is set up or used, nobody knows which frequency and power it has. Then the link
//! stops: it sends nothing more, not even an acknowledgement, until `restart` has set up the radio from its reset. One look
//! at the radio may fail while it listens. The driver only says so when that goes on.

const std = @import("std");
const kit = @import("kit");
const airtime = @import("airtime.zig");
const channels = @import("channel.zig");
const codec = @import("codec.zig");
const frame = @import("frame.zig");
const Ledger = @import("ledger.zig").Ledger;
const public = @import("public.zig");
const Radio = @import("radio.zig").Radio;
const sim = @import("sim.zig");

pub const max_attempts = 4;
/// Turnaround allowed for an acknowledgement, besides the time on air of both frames.
const ack_margin_ms = 400;
/// The official app over Sub-GHz waits 240 ms before it answers, and as long before it listens for one.
const public_ack_delay_ms = 260;
/// Without a voice packet for this long, a turn has ended.
pub const voice_timeout_ms = 600;
/// An acknowledgement waits so long, so that the sender listens again, and a random time more, so that
/// several people in a channel don't all answer at once.
const ack_delay_ms = 20;
const ack_spread_ms = 120;
/// The random numbers of the public channel count as this sender's, whoever they are from.
const nobody = 0;
/// The longest random pause before trying again, or after finding the channel busy.
const backoff_ms = 300;
pub const max_outgoing = 8;
/// Private channels that the link hears at once.
pub const max_channels = 8;
/// Packets taken from the radio at one time, so that keys are never kept waiting. The rest comes at the next look.
const max_heard = 8;
/// A packet whose time differs by more than this many seconds from the clock here is marked as old.
const old_after_s = 10 * 60;

pub const Failure = enum {
    /// No acknowledgement after every attempt.
    no_ack,
    /// The budget ran out between attempts.
    airtime,
    /// The radio didn't send it.
    radio,
    /// The airtime can't be written down, so an hour could hold more than its limit.
    record,
    /// The user has changed the region, or left the channel.
    changed,
};

pub const Received = struct {
    channel: channels.Id = channels.open_id,
    /// Its time is far from the clock here: someone may have recorded it and sent it again, or
    /// one of the clocks is wrong.
    is_old: bool = false,
    /// 0 in the public channel, where a sender has only a name.
    sender: u16,
    sequence: u16,
    name: kit.Text(public.max_name) = .{},
    /// How strong it came in, in dBm.
    signal_dbm: ?i16 = null,
    bytes: [public.max_text]u8,
    len: usize,

    pub fn text(self: *const Received) []const u8 {
        return self.bytes[0..self.len];
    }
};

pub const Voice = struct { channel: channels.Id, is_old: bool, signal_dbm: ?i16 = null, heard: frame.Voice };

pub const Event = union(enum) {
    received: Received,
    /// The first attempt of a text has started.
    sending: u16,
    /// The radio says that a text has gone out. Once for each. In the public channel over LoRa nobody acknowledges it, so
    /// nothing follows.
    sent: u16,
    /// The peer has the text. Once for each text; a late acknowledgement can follow a failure.
    delivered: u16,
    /// `was_sent` says that it went out at least once, so that someone may have read it all the same.
    /// `was_cut` says that the radio stopped while its first copy was on the air. Someone may have heard all of that too.
    failed: struct { sequence: u16, failure: Failure, was_sent: bool, was_cut: bool = false },
    /// A packet of the peer's speech.
    voice: Voice,
};

pub const SendError = error{ NoChannel, Empty, TooLong, NotUtf8, Full, AirtimeSpent, NoRegion, NoCallSign, RadioFailed };
pub const VoiceError = error{ NoChannel, NoVoice, Busy, AirtimeSpent, NoRegion, RadioFailed, NoRecord };

const Outgoing = struct {
    channel: channels.Id,
    /// Where the user was when they wrote it. It never goes out with the settings of another region.
    region: airtime.Region,
    /// What the user was called then, which was checked. It goes out with this name, also when it is repeated.
    name: kit.Text(public.max_name),
    sequence: u16,
    /// Its number in the public channel over Sub-GHz.
    token: public.Token,
    bytes: [frame.max_text]u8,
    len: usize,
    attempts: u8 = 0,
    was_sent: bool = false,
    was_cut: bool = false,
    next_ms: u64,
};

/// In the public channel `sequence` is the token.
const Ack = struct { channel: channels.Id, to: u16, sequence: u32, due_ms: u64 };
const Seen = struct { channel: channels.Id, sender: u16, sequence: u32 };

const GivenUp = struct { channel: channels.Id, sequence: u16, token: public.Token };

pub const Options = struct {
    kind: airtime.Kind = .lora,
    /// Nothing is sent until the user has chosen one, or confirmed that of last time.
    region: ?airtime.Region,
    /// What the radio hears until then.
    listens_in: airtime.Region = .default,
    /// Other settings for the private channels, to try them in the simulation.
    settings: ?airtime.Settings = null,
    /// Where a real radio keeps its airtime. A simulated one has no record.
    ledger: ?Ledger = null,
    /// Has to be random, and new for each run: it starts the numbers of the locked packets.
    seed: u64,
};

fn milliseconds(microseconds: u64) u64 {
    return (microseconds + 999) / 1000;
}

pub const Link = struct {
    radio: Radio,
    id: u16,
    kind: airtime.Kind,
    settings: ?airtime.Settings,
    budget: airtime.Budget,
    ledger: ?Ledger,
    region: ?airtime.Region,
    listens_in: airtime.Region,
    /// What the user is called in front of a text, if they have said.
    name: kit.Text(public.max_name) = .{},
    /// The channel in use, which decides what the radio hears.
    current: channels.Id = channels.open_id,
    /// The app shows Talk, so the radio has to be fast enough for speech.
    talk_is_open: bool = false,
    /// What the radio is set to. Null before the first look, and when the region has changed.
    tuned: ?airtime.Use = null,
    /// The radio has failed, and has to be set up again.
    is_stopped: bool = false,
    /// The text that is on the air now.
    on_air: ?u16 = null,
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

    /// `now_ms` is the time that `update` starts with. For a real radio it counts from the start of the system.
    pub fn init(radio: Radio, id: u16, options: Options, now_ms: u64) Link {
        var link: Link = .{
            .radio = radio,
            .id = id,
            .kind = options.kind,
            .settings = options.settings,
            .budget = .init(options.region orelse options.listens_in),
            .ledger = options.ledger,
            .region = options.region,
            .listens_in = options.listens_in,
            .prng = .init(options.seed),
            .place = .{ .start = options.seed, .counter = 0 },
        };
        if (link.ledger) |*ledger| ledger.load(&link.budget, now_ms);
        return link;
    }

    /// Before the app ends and lets go of the radio.
    pub fn close(self: *Link, now_ms: u64) void {
        if (self.ledger) |*ledger| ledger.finish(&self.budget, now_ms);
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

    /// The region whose frequencies the radio uses. Whether it may send there says `region`.
    pub fn regionInUse(self: *const Link) airtime.Region {
        return self.region orelse self.listens_in;
    }

    /// Which settings of the radio the texts of a channel need. Over Sub-GHz there is only one.
    fn useOf(self: *const Link, id: channels.Id) airtime.Use {
        return if (id == channels.open_id or self.regionInUse().sharesPlan(self.kind)) .public else .private;
    }

    /// Whether the radio can hear both the public channel and the private ones.
    pub fn hearsAll(self: *const Link) bool {
        return self.useOf(channels.open_id) == self.useOf(channels.open_id + 1);
    }

    /// Which settings speech needs. Over LoRa they are those of the private channels, so that their texts go on.
    fn speechUse(self: *const Link) airtime.Use {
        return if (self.kind == .lora) .private else .talk;
    }

    /// Which settings the radio should have now, but for texts that still have to go out.
    fn wantedUse(self: *const Link) airtime.Use {
        return if (self.talk_is_open) self.speechUse() else self.useOf(self.current);
    }

    /// Whether the radio has the settings for speech.
    pub fn hearsSpeech(self: *const Link) bool {
        return self.tuned == self.speechUse();
    }

    /// Whether speech can still go out: the radio has its settings, or gets them next.
    pub fn takesSpeech(self: *const Link) bool {
        return self.region != null and (self.hearsSpeech() or self.wantedUse() == self.speechUse());
    }

    /// Whether others hear speech in the channel only while they have Talk open too.
    pub fn bothOpenTalk(self: *const Link, id: channels.Id) bool {
        return self.useOf(id) != self.speechUse();
    }

    fn planOf(self: *const Link, use: airtime.Use) airtime.Plan {
        var plan = self.regionInUse().plan(self.kind, use);
        if (use == .private) if (self.settings) |settings| {
            plan.modem = .{ .lora = settings };
        };
        return plan;
    }

    pub fn modemOf(self: *const Link, id: channels.Id) airtime.Modem {
        return self.planOf(self.useOf(id)).modem;
    }

    /// The longest text that the channel takes from this device.
    pub fn textLimit(self: *const Link, id: channels.Id) usize {
        return if (id == channels.open_id) public.textLimit(self.kind, self.name.get()) else frame.max_text;
    }

    fn namedAirtimeUs(self: *const Link, id: channels.Id, name: []const u8, length: usize) u64 {
        return self.modemOf(id).timeOnAirUs(if (id == channels.open_id) public.textSize(self.kind, name, length) else frame.textSize(name, length) + channels.overhead);
    }

    /// That of a text which is written now.
    pub fn textAirtimeUs(self: *const Link, id: channels.Id, length: usize) u64 {
        return self.namedAirtimeUs(id, self.name.get(), length);
    }

    /// It is the same in every channel.
    pub fn voiceAirtimeUs(self: *const Link) u64 {
        return self.planOf(self.speechUse()).modem.timeOnAirUs(frame.voice_size + channels.overhead);
    }

    /// Whether live speech can go through: a packet of it has to take less time than what it carries. Only settings that are
    /// tried in the simulation can be too slow.
    pub fn hasVoice(self: *const Link) bool {
        return self.voiceAirtimeUs() < codec.packet_ms * 1000;
    }

    pub fn ackAirtimeUs(self: *const Link, id: channels.Id) u64 {
        return self.modemOf(id).timeOnAirUs(if (id == channels.open_id) public.answer_size else frame.ack_size + channels.overhead);
    }

    /// Whether a text has to go out before the radio can change to the channel in use, or to speech.
    pub fn finishesFirst(self: *const Link) bool {
        const tuned = self.tuned orelse return false;
        return tuned != self.wantedUse() and self.pending() > 0;
    }

    /// The packet of a frame, locked with the key of its channel. Null when the user has left it. In the public channel only
    /// speech is locked, with a key that everyone has.
    fn packetOf(self: *Link, id: channels.Id, content: frame.Frame, buffer: *[frame.max_packet]u8) ?[]const u8 {
        const key = if (id == channels.open_id) &channels.open_voice_key else self.keyOf(id) orelse return null;
        var plain: [frame.max_locked]u8 = undefined;
        return channels.lock(key, self.place.next(), frame.encodeLocked(content, self.clock_s, &plain), buffer);
    }

    /// The radio leaves what it is sending, and nobody knows how much of that was heard. The text remembers it, and is sent
    /// again if it may be. In Public over LoRa it isn't: nobody there tells a second copy from a new text.
    fn cutOff(self: *Link, failure: Failure) void {
        const sequence = self.on_air orelse return;
        self.on_air = null;
        for (&self.outgoing) |*slot| if (slot.*) |*outgoing| if (outgoing.sequence == sequence) {
            outgoing.was_cut = !outgoing.was_sent;
            if (outgoing.channel == channels.open_id and self.kind == .lora) self.fail(slot, failure);
            return;
        };
    }

    /// Nothing more goes out until the radio is set up again. Texts wait for that.
    fn stop(self: *Link) void {
        self.is_stopped = true;
        self.tuned = null;
        self.cutOff(.radio);
        self.voice_until_ms = 0;
        // Whoever waits for one sends the text again.
        self.acks = @splat(null);
    }

    /// Gives up the texts that were written for another region, or that may no longer go out.
    fn dropTexts(self: *Link) void {
        self.cutOff(.changed);
        for (&self.outgoing) |*slot| if (slot.*) |outgoing| if (outgoing.region != self.region) self.fail(slot, .changed);
    }

    /// Sets a stopped radio up from its reset. False when it still doesn't answer.
    pub fn restart(self: *Link) bool {
        const use = self.wantedUse();
        self.radio.restart(self.planOf(use)) catch {
            self.stop();
            return false;
        };
        self.is_stopped = false;
        self.tuned = use;
        return true;
    }

    /// Sets the radio to the region that the link has now.
    fn follow(self: *Link) error{RadioFailed}!void {
        const use = self.wantedUse();
        // A radio that has failed needs the whole setup.
        (if (self.is_stopped) self.radio.restart(self.planOf(use)) else self.radio.tune(self.planOf(use))) catch return error.RadioFailed;
        self.is_stopped = false;
        self.tuned = use;
        self.acks = @splat(null);
        self.budget.change(self.listens_in);
    }

    /// From now on it sends, and it also answers by itself. After an error everything is as before, and the link has stopped.
    pub fn setRegion(self: *Link, region: airtime.Region) error{RadioFailed}!void {
        // The user has confirmed what holds already. That is no reason to cut off what is on the air.
        if (!self.is_stopped and self.region == region) return;
        const before = .{ self.region, self.listens_in };
        self.region = region;
        self.listens_in = region;
        self.follow() catch {
            self.region, self.listens_in = before;
            self.stop();
            return error.RadioFailed;
        };
        self.dropTexts();
    }

    /// From now on it hears the region and sends nothing, not even an answer. That holds also after an error, when the link
    /// has stopped: what the user has forbidden doesn't depend on the radio.
    pub fn listenIn(self: *Link, region: airtime.Region) error{RadioFailed}!void {
        self.region = null;
        self.listens_in = region;
        self.acks = @splat(null);
        self.dropTexts();
        self.follow() catch {
            self.budget.change(region);
            self.stop();
            return error.RadioFailed;
        };
    }

    /// Counts a transmission before it starts, also in the record.
    fn reserve(self: *Link, now_ms: u64, cost: u64) error{NoRecord}!void {
        self.budget.spend(now_ms, cost);
        const ledger = if (self.ledger) |*ledger| ledger else return;
        ledger.keep(&self.budget, now_ms) catch |err| {
            std.log.info("the airtime can't be kept: {t}", .{err});
            // Without a limit it matters only if the user changes the region later.
            if (self.regionInUse().hasLimit()) return error.NoRecord;
        };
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
        if (text.len > self.textLimit(id)) return error.TooLong;
        if (!std.unicode.utf8ValidateSlice(text)) return error.NotUtf8;
        if (id != channels.open_id and self.keyOf(id) == null) return error.NoChannel;
        const region = self.region orelse return error.NoRegion;
        if (id == channels.open_id and region.needsCallSign(self.kind) and !airtime.hasCallSign(self.name.get())) return error.NoCallSign;
        if (self.is_stopped) return error.RadioFailed;
        const cost = self.textAirtimeUs(id, text.len);
        if (!self.budget.allows(now_ms, cost)) return error.AirtimeSpent;
        const slot = for (&self.outgoing) |*slot| {
            if (slot.* == null) break slot;
        } else return error.Full;
        const sequence = self.next_sequence;
        self.next_sequence +%= 1;
        if (self.next_sequence == 0) self.next_sequence = 1;
        slot.* = .{ .channel = id, .region = region, .name = self.name, .sequence = sequence, .token = self.prng.random().intRangeAtMost(public.Token, 1, std.math.maxInt(public.Token)), .bytes = undefined, .len = text.len, .next_ms = now_ms };
        @memcpy(slot.*.?.bytes[0..text.len], text);
        return sequence;
    }

    fn noteVoice(self: *Link, packet: *const frame.VoicePacket, now_ms: u64) void {
        self.voice_until_ms = if (packet.last) 0 else now_ms + voice_timeout_ms;
    }

    /// Whether someone else is on the channel. A radio that can't say so stops the link.
    fn isBusy(self: *Link, now_ms: u64) error{RadioFailed}!bool {
        return self.radio.channelBusy(now_ms) catch |err| {
            self.stop();
            return err;
        };
    }

    /// Sends a packet of speech now, or says why not.
    pub fn sendVoice(self: *Link, id: channels.Id, packet: *const frame.VoicePacket, now_ms: u64) VoiceError!void {
        if (!self.hasVoice()) return error.NoVoice;
        const cost = self.voiceAirtimeUs();
        if (self.region == null) return error.NoRegion;
        if (self.is_stopped) return error.RadioFailed;
        if (!self.budget.allows(now_ms, cost)) return error.AirtimeSpent;
        if (!self.hearsSpeech()) return error.Busy;
        if (self.radio.transmitting(now_ms) or try self.isBusy(now_ms)) return error.Busy;
        var buffer: [frame.max_packet]u8 = undefined;
        const bytes = self.packetOf(id, .{ .voice = .{ .sender = self.id, .packet = packet.* } }, &buffer) orelse return error.NoChannel;
        try self.reserve(now_ms, cost);
        self.radio.send(bytes, now_ms) catch |err| switch (err) {
            error.Transmitting => return error.Busy,
            error.RadioFailed => {
                self.stop();
                return error.RadioFailed;
            },
        };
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
        // Over LoRa only the official apps' format is heard on the settings of Public, and a text there may begin like a locked
        // packet. Over Sub-GHz their packets have a start of their own.
        const is_public = self.tuned == self.useOf(channels.open_id);
        if ((is_public and self.kind == .lora) or !channels.isLocked(bytes)) {
            // Whatever else is heard on other settings isn't a text of Public.
            if (!is_public) return;
            return self.handlePublic(public.decode(self.kind, bytes) orelse return, now_ms);
        }
        // Nothing outside the lock says which channel it is, so every key is tried.
        for (self.joined[0..self.joined_count]) |*joined| if (self.unlock(joined.id(), &joined.key, bytes, now_ms)) return;
        _ = self.unlock(channels.open_id, &channels.open_voice_key, bytes, now_ms);
    }

    /// Takes a packet of one channel. False when it belongs to another one.
    fn unlock(self: *Link, id: channels.Id, key: *const channels.Key, bytes: []const u8, now_ms: u64) bool {
        var buffer: [frame.max_packet]u8 = undefined;
        const opened = channels.open(key, bytes, &buffer) orelse return false;
        if (!self.guard.admit(opened.place)) return true;
        const unlocked = frame.decodeLocked(opened.plain) catch return true;
        // Texts of the public channel have the format of the official apps, and nothing else comes in under its name.
        if (id == channels.open_id and unlocked.frame != .voice) return true;
        self.handleFrame(id, unlocked.frame, self.isOld(unlocked.time), now_ms);
        return true;
    }

    fn deliver(self: *Link, received: Received, name: []const u8, text: []const u8) void {
        var full = received;
        full.name.setForeign(name);
        full.signal_dbm = self.radio.lastSignal();
        @memcpy(full.bytes[0..text.len], text);
        // A line break of another device would break the line on the screen.
        for (full.bytes[0..text.len]) |*byte| if (std.ascii.isControl(byte.*)) {
            byte.* = ' ';
        };
        self.push(.{ .received = full });
    }

    /// Marks the text delivered that an acknowledgement is for. Once each: copies of an acknowledgement follow
    /// copies of a text.
    fn acknowledged(self: *Link, id: channels.Id, number: u32) void {
        for (&self.outgoing) |*slot| if (slot.*) |outgoing| {
            if (outgoing.channel != id or number != if (id == channels.open_id) outgoing.token else outgoing.sequence) continue;
            slot.* = null;
            return self.push(.{ .delivered = outgoing.sequence });
        };
        for (&self.given_up) |*slot| if (slot.*) |given_up| {
            if (given_up.channel != id or number != if (id == channels.open_id) given_up.token else given_up.sequence) continue;
            slot.* = null;
            return self.push(.{ .delivered = given_up.sequence });
        };
    }

    fn handlePublic(self: *Link, heard: public.Heard, now_ms: u64) void {
        const id = channels.open_id;
        switch (heard) {
            .answer => |token| self.acknowledged(id, token),
            .text => |text| {
                if (text.token != 0) {
                    const wait = public_ack_delay_ms + self.prng.random().uintAtMost(u64, ack_spread_ms);
                    self.queueAck(.{ .channel = id, .to = nobody, .sequence = text.token, .due_ms = now_ms + wait });
                    if (!self.remember(.{ .channel = id, .sender = nobody, .sequence = text.token })) return;
                }
                self.deliver(.{ .sender = nobody, .sequence = 0, .bytes = undefined, .len = text.text.len }, text.name, text.text);
            },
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
                self.deliver(.{ .channel = id, .is_old = is_old, .sender = text.sender, .sequence = text.sequence, .bytes = undefined, .len = text.text.len }, text.name, text.text);
            },
            .ack => |ack| if (ack.to == self.id) self.acknowledged(id, ack.sequence),
            .voice => |voice| {
                if (voice.sender == self.id) return;
                self.noteVoice(&voice.packet, now_ms);
                self.push(.{ .voice = .{ .channel = id, .is_old = is_old, .signal_dbm = self.radio.lastSignal(), .heard = voice } });
            },
        }
    }

    fn pause(self: *Link) u64 {
        return self.prng.random().uintAtMost(u64, backoff_ms);
    }

    fn sendAck(self: *Link, now_ms: u64) bool {
        for (&self.acks) |*slot| {
            const ack = slot.* orelse continue;
            // The radio has changed meanwhile, so the sender couldn't hear it.
            if (self.useOf(ack.channel) != self.tuned) {
                slot.* = null;
                continue;
            }
            if (now_ms < ack.due_ms) continue;
            if (self.isBusy(now_ms) catch return true) return true;
            slot.* = null;
            const cost = self.ackAirtimeUs(ack.channel);
            // Without airtime the sender tries again, and may find some later.
            if (self.region == null or !self.budget.allows(now_ms, cost)) continue;
            var buffer: [frame.max_packet]u8 = undefined;
            const bytes = if (ack.channel == channels.open_id)
                public.encodeAnswer(@intCast(ack.sequence), buffer[0..public.max_packet])
            else
                self.packetOf(ack.channel, .{ .ack = .{ .sender = self.id, .sequence = @intCast(ack.sequence), .to = ack.to } }, &buffer) orelse continue;
            self.reserve(now_ms, cost) catch continue;
            self.radio.send(bytes, now_ms) catch |err| if (err == error.RadioFailed) self.stop();
            return true;
        }
        return false;
    }

    fn fail(self: *Link, slot: *?Outgoing, failure: Failure) void {
        const sequence = slot.*.?.sequence;
        self.push(.{ .failed = .{ .sequence = sequence, .failure = failure, .was_sent = slot.*.?.was_sent, .was_cut = slot.*.?.was_cut } });
        self.given_up[self.given_up_next] = .{ .channel = slot.*.?.channel, .sequence = sequence, .token = slot.*.?.token };
        self.given_up_next = (self.given_up_next + 1) % self.given_up.len;
        slot.* = null;
    }

    fn sendDueText(self: *Link, now_ms: u64) void {
        // The text that has waited longest goes first.
        var due: ?*?Outgoing = null;
        for (&self.outgoing) |*slot| {
            const outgoing = slot.* orelse continue;
            if (outgoing.next_ms > now_ms or self.useOf(outgoing.channel) != self.tuned) continue;
            if (due == null or outgoing.next_ms < due.?.*.?.next_ms) due = slot;
        }
        const slot = due orelse return;
        const outgoing = &slot.*.?;
        if (outgoing.attempts >= max_attempts) return self.fail(slot, .no_ack);
        if (now_ms < self.voice_until_ms or self.isBusy(now_ms) catch return) {
            outgoing.next_ms = now_ms + 50 + self.pause();
            return;
        }
        const name = outgoing.name.get();
        const cost = self.namedAirtimeUs(outgoing.channel, name, outgoing.len);
        if (!self.budget.allows(now_ms, cost)) return self.fail(slot, .airtime);
        var buffer: [frame.max_packet]u8 = undefined;
        const text = outgoing.bytes[0..outgoing.len];
        const bytes = if (outgoing.channel == channels.open_id)
            public.encodeText(self.kind, outgoing.token, .{ .name = name, .text = text }, buffer[0..public.max_packet])
        else
            // Null when the user has left its channel meanwhile.
            self.packetOf(outgoing.channel, .{ .text = .{ .sender = self.id, .sequence = outgoing.sequence, .name = name, .text = text } }, &buffer) orelse return self.fail(slot, .changed);
        self.reserve(now_ms, cost) catch return self.fail(slot, .record);
        self.radio.send(bytes, now_ms) catch |err| switch (err) {
            error.Transmitting => return,
            error.RadioFailed => {
                self.fail(slot, .radio);
                return self.stop();
            },
        };
        outgoing.attempts += 1;
        self.on_air = outgoing.sequence;
        if (outgoing.attempts == 1) self.push(.{ .sending = outgoing.sequence });
        const wait = milliseconds(cost + self.ackAirtimeUs(outgoing.channel)) + ack_margin_ms + @as(u64, if (outgoing.channel == channels.open_id) public_ack_delay_ms else 0);
        outgoing.next_ms = now_ms + wait + self.pause();
    }

    /// The radio is done with the text that was on the air. Only now it is known whether it went out.
    fn finishSending(self: *Link) void {
        const sequence = self.on_air orelse return;
        self.on_air = null;
        for (&self.outgoing) |*slot| if (slot.*) |*outgoing| if (outgoing.sequence == sequence) {
            if (!self.radio.wasSent()) return self.fail(slot, .radio);
            if (!outgoing.was_sent) self.push(.{ .sent = sequence });
            outgoing.was_sent = true;
            outgoing.was_cut = false;
            // Nobody acknowledges it there.
            if (outgoing.channel == channels.open_id and self.kind == .lora) slot.* = null;
            return;
        };
    }

    /// Sets the radio for the channel in use or for speech, or for a text that still has to go out or to be acknowledged.
    fn retune(self: *Link) void {
        var wanted = self.wantedUse();
        for (self.outgoing) |slot| if (slot) |outgoing| {
            wanted = self.useOf(outgoing.channel);
            if (wanted == self.tuned) break;
        };
        if (wanted == self.tuned) return;
        self.radio.tune(self.planOf(wanted)) catch return self.stop();
        self.tuned = wanted;
    }

    /// Hears what has arrived, then sends at most one frame: an acknowledgement first, since a
    /// sender is waiting for it, then a text that is due.
    pub fn update(self: *Link, now_ms: u64) void {
        if (self.is_stopped) return;
        var buffer: [frame.max_packet]u8 = undefined;
        for (0..max_heard) |_| {
            const heard = self.radio.receive(now_ms, &buffer) catch return self.stop();
            self.handle(heard orelse break, now_ms);
        }
        if (self.radio.transmitting(now_ms)) return;
        self.finishSending();
        self.retune();
        if (self.is_stopped or self.sendAck(now_ms)) return;
        self.sendDueText(now_ms);
    }
};

fn testChannel(name: []const u8, byte: u8) channels.Channel {
    var made: channels.Channel = .{ .name = .{}, .key = @splat(byte) };
    made.name.set(name);
    return made;
}

const friends = testChannel("Friends", 1);
const home = blk: {
    @setEvalBranchQuota(100_000);
    break :blk friends.id();
};
const open = channels.open_id;

/// Two links that hear each other, with the same faults both ways. Both are in Friends, and use it.
const TestPair = struct {
    air: sim.Air = .{},
    radios: [2]sim.Sim = undefined,
    links: [2]Link = undefined,
    now: u64 = 0,

    fn setUpWith(self: *TestPair, kind: airtime.Kind, faults: sim.Faults, seed: u64) void {
        self.radios = sim.pair(&self.air, faults, seed);
        for (&self.links, &self.radios, [_]u16{ 0xA11C, 0x5A44 }, 0..) |*link, *radio, id, side| {
            link.* = .init(.{ .simulated = radio }, id, .{ .kind = kind, .region = .europe, .seed = seed + side }, 0);
            link.join(&.{friends});
        }
        self.use(home);
    }

    fn setUp(self: *TestPair, faults: sim.Faults, seed: u64) void {
        self.setUpWith(.lora, faults, seed);
    }

    fn use(self: *TestPair, id: channels.Id) void {
        for (&self.links) |*link| link.current = id;
        self.run(20);
    }

    fn setRegion(self: *TestPair, region: airtime.Region) !void {
        for (&self.links) |*link| try link.setRegion(region);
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

/// What has happened since the last look, and nothing more.
fn expectEvents(link: *Link, wanted: []const Event) !void {
    for (wanted) |event| try std.testing.expectEqual(event, link.nextEvent() orelse return error.TestUnexpectedResult);
    try std.testing.expectEqual(null, link.nextEvent());
}

var test_pair: TestPair = .{};
const test_packet: frame.VoicePacket = .{ .session = 1, .sequence = 0, .speech = @splat(7) };

test "a text is acknowledged and delivered once" {
    test_pair = .{};
    test_pair.setUp(.{}, 1);
    const sequence = try test_pair.links[0].sendText(home, "Got it", 0);
    test_pair.run(1000);
    const received = test_pair.links[1].nextEvent().?.received;
    try std.testing.expectEqualStrings("Got it", received.text());
    try std.testing.expectEqual(0xA11C, received.sender);
    try std.testing.expectEqual(null, test_pair.links[1].nextEvent());
    try expectEvents(&test_pair.links[0], &.{ .{ .sending = sequence }, .{ .sent = sequence }, .{ .delivered = sequence } });
    try std.testing.expectEqual(0, test_pair.links[0].pending());
}

test "without acknowledgements the sender tries four times, and the receiver keeps one copy" {
    test_pair = .{};
    test_pair.setUp(.{}, 2);
    // The sender hears nothing at all.
    test_pair.radios[0].faults.loss_percent = 100;
    const sequence = try test_pair.links[0].sendText(home, "Are you there?", 0);
    test_pair.run(10_000);
    try std.testing.expectEqual(1, TestPair.count(&test_pair.links[1], .received));
    try expectEvents(&test_pair.links[0], &.{ .{ .sending = sequence }, .{ .sent = sequence }, .{ .failed = .{ .sequence = sequence, .failure = .no_ack, .was_sent = true } } });
    // Four texts and four acknowledgements were sent.
    const text_us = test_pair.links[0].textAirtimeUs(home, 14);
    try std.testing.expectEqual(4 * text_us, test_pair.links[0].budget.used(test_pair.now));
    try std.testing.expectEqual(4 * test_pair.links[1].ackAirtimeUs(home), test_pair.links[1].budget.used(test_pair.now));
}

test "late acknowledgements bring retries and duplicates, and still one copy each" {
    test_pair = .{};
    test_pair.setUp(.{ .late_ms = 900 }, 3);
    var sequences: [5]u16 = undefined;
    for (&sequences, 0..) |*sequence, index| sequence.* = try test_pair.links[0].sendText(home, &.{'a' + @as(u8, @intCast(index))}, 0);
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
    const sequence = try test_pair.links[0].sendText(home, "Got it", 0);
    test_pair.run(10_000);
    try std.testing.expectEqual(1, TestPair.count(&test_pair.links[0], .failed));
    test_pair.radios[0].faults.loss_percent = 0;
    // The receiver answers a copy that it hears again, as after a long delay.
    for (0..2) |_| {
        var buffer: [frame.max_packet]u8 = undefined;
        const copy = test_pair.links[0].packetOf(home, .{ .text = .{ .sender = 0xA11C, .sequence = sequence, .text = "Got it" } }, &buffer).?;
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
    _ = try test_pair.links[0].sendText(home, "Waiting at the gate.", 0);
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
    link.budget.put(0, link.budget.limit_us);
    try std.testing.expectError(error.AirtimeSpent, link.sendText(home, "Bring the spare battery.", 0));
    try std.testing.expectError(error.AirtimeSpent, link.sendVoice(home, &test_packet, 0));

    test_pair = .{};
    test_pair.setUp(.{}, 6);
    test_pair.radios[0].faults.loss_percent = 100;
    const sequence = try link.sendText(home, "Bring the spare battery.", 0);
    test_pair.run(100);
    // Spend all but a little after the first attempt.
    link.budget.put(0, link.budget.remaining(test_pair.now) - 1000);
    test_pair.run(5_000);
    try expectEvents(link, &.{ .{ .sending = sequence }, .{ .sent = sequence }, .{ .failed = .{ .sequence = sequence, .failure = .airtime, .was_sent = true } } });
    try std.testing.expect(link.budget.remaining(test_pair.now) <= link.budget.limit_us);
}

test "texts are checked before they are queued" {
    test_pair = .{};
    test_pair.setUp(.{}, 7);
    const link = &test_pair.links[0];
    const long: [frame.max_text + 1]u8 = @splat('x');
    try std.testing.expectError(error.Empty, link.sendText(home, "", 0));
    try std.testing.expectError(error.TooLong, link.sendText(home, &long, 0));
    try std.testing.expectError(error.NotUtf8, link.sendText(home, &.{0xE4}, 0));
    for (0..max_outgoing) |_| _ = try link.sendText(home, "x", 0);
    try std.testing.expectError(error.Full, link.sendText(home, "x", 0));
}

test "voice frames reach the peer, and wait for a clear channel" {
    test_pair = .{};
    test_pair.setUp(.{}, 8);
    try test_pair.links[0].sendVoice(home, &test_packet, 0);
    try std.testing.expectError(error.Busy, test_pair.links[0].sendVoice(home, &test_packet, 10));
    try std.testing.expectError(error.Busy, test_pair.links[1].sendVoice(home, &test_packet, 10));
    test_pair.run(200);
    try std.testing.expectEqual(frame.Voice{ .sender = 0xA11C, .packet = test_packet }, test_pair.links[1].nextEvent().?.voice.heard);
}

test "a text waits until the turn has ended, here and over there" {
    for ([_]bool{ true, false }) |has_last| for (0..2) |side| {
        test_pair = .{};
        test_pair.setUp(.{}, 9);
        _ = try test_pair.links[side].sendText(home, "Got it", 0);
        // Side 0 talks for 1.6 s.
        for (0..10) |index| {
            try test_pair.links[0].sendVoice(home, &.{ .session = 1, .sequence = @intCast(index), .speech = @splat(7) }, test_pair.now);
            // The first look comes before the peer can have heard anything.
            if (index == 0 and side == 1) test_pair.links[1].outgoing[0].?.next_ms = 60;
            test_pair.run(160);
        }
        try std.testing.expectEqual(1, test_pair.links[side].pending());
        if (has_last) try test_pair.links[0].sendVoice(home, &.{ .session = 1, .sequence = 10, .last = true, .speech = null }, test_pair.now);
        test_pair.run(if (has_last) 700 else voice_timeout_ms + 700);
        try std.testing.expectEqual(0, test_pair.links[side].pending());
    };
}

test "only those in a private channel hear it" {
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
    try expectEvents(&test_pair.links[0], &.{ .{ .sending = sequence }, .{ .sent = sequence }, .{ .delivered = sequence } });
    try test_pair.links[1].sendVoice(friends.id(), &test_packet, test_pair.now);
    test_pair.run(500);
    const voice = test_pair.links[0].nextEvent().?.voice;
    try std.testing.expectEqual(friends.id(), voice.channel);
    try std.testing.expectEqual(test_packet, voice.heard.packet);
    try std.testing.expectError(error.NoChannel, test_pair.links[0].sendText(others.id(), "Hello", test_pair.now));
}

test "a packet that is sent again is refused, and after a restart it is marked as old" {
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
    test_pair = .{};
    test_pair.setUp(.{}, 13);
    const link = &test_pair.links[0];
    link.join(&.{friends});
    var buffer: [frame.max_packet]u8 = undefined;
    const text = link.packetOf(friends.id(), .{ .text = .{ .sender = 1, .sequence = 1, .text = "Got it" } }, &buffer).?;
    try std.testing.expectEqual(link.modemOf(home).timeOnAirUs(text.len), link.textAirtimeUs(friends.id(), 6));
    const ack = link.packetOf(friends.id(), .{ .ack = .{ .sender = 1, .sequence = 1, .to = 2 } }, &buffer).?;
    try std.testing.expectEqual(link.modemOf(home).timeOnAirUs(ack.len), link.ackAirtimeUs(friends.id()));
    const voice = link.packetOf(friends.id(), .{ .voice = .{ .sender = 1, .packet = test_packet } }, &buffer).?;
    try std.testing.expectEqual(67, voice.len);
    try std.testing.expectEqual(link.modemOf(home).timeOnAirUs(voice.len), link.voiceAirtimeUs());
    const everyone = link.packetOf(open, .{ .voice = .{ .sender = 1, .packet = test_packet } }, &buffer).?;
    try std.testing.expectEqual(voice.len, everyone.len);
}

test "a public text over LoRa goes out once, with the name, and nobody acknowledges it" {
    test_pair = .{};
    test_pair.setUp(.{}, 14);
    test_pair.use(open);
    test_pair.links[0].name.set("Ada");
    const sequence = try test_pair.links[0].sendText(open, "Hello", test_pair.now);
    // Until the radio says that it is gone, it is only on its way.
    test_pair.run(100);
    try expectEvents(&test_pair.links[0], &.{.{ .sending = sequence }});
    test_pair.run(20_000);
    const received = test_pair.links[1].nextEvent().?.received;
    try std.testing.expectEqualStrings("Ada", received.name.get());
    try std.testing.expectEqualStrings("Hello", received.text());
    try std.testing.expectEqual(null, test_pair.links[1].nextEvent());
    try expectEvents(&test_pair.links[0], &.{.{ .sent = sequence }});
    try std.testing.expectEqual(0, test_pair.links[0].pending());
    try std.testing.expectEqual(0, test_pair.links[1].budget.used(test_pair.now));
    try std.testing.expectError(error.Busy, test_pair.links[0].sendVoice(open, &test_packet, test_pair.now));
    // The official app takes no more than this from a person with a name.
    const long: [frame.max_text]u8 = @splat('x');
    try std.testing.expectError(error.TooLong, test_pair.links[0].sendText(open, &long, test_pair.now));
    _ = try test_pair.links[0].sendText(open, long[0..test_pair.links[0].textLimit(open)], test_pair.now);
}

test "over LoRa a radio hears the kind of channel in use, and finishes a text before it changes" {
    test_pair = .{};
    test_pair.setUp(.{}, 15);
    const link = &test_pair.links[0];
    try std.testing.expect(!link.hearsAll());
    // The other one listens to the public channel, so a private text doesn't reach it.
    test_pair.links[1].current = open;
    _ = try link.sendText(home, "Meet me at the gate.", test_pair.now);
    link.current = open;
    test_pair.run(100);
    try std.testing.expectEqual(airtime.Use.private, link.tuned.?);
    test_pair.run(10_000);
    try std.testing.expectEqual(1, TestPair.count(link, .failed));
    try std.testing.expectEqual(airtime.Use.public, link.tuned.?);
    try std.testing.expectEqual(null, test_pair.links[1].nextEvent());
    // A text from a channel that isn't in use changes the radio for as long as it needs.
    test_pair.links[1].current = home;
    test_pair.run(20);
    _ = try link.sendText(home, "Meet me at the gate.", test_pair.now);
    test_pair.run(2000);
    try std.testing.expectEqual(1, TestPair.count(link, .delivered));
    try std.testing.expectEqual(airtime.Use.public, link.tuned.?);
}

test "over Sub-GHz all channels are heard at once, and public texts are acknowledged" {
    test_pair = .{};
    test_pair.setUpWith(.sub_ghz, .{ .loss_percent = 20 }, 16);
    try test_pair.setRegion(.north_america);
    const link = &test_pair.links[0];
    try std.testing.expect(link.hearsAll());
    test_pair.links[1].current = open;
    for ([_]channels.Id{ open, home, open }) |id| {
        _ = try link.sendText(id, "Meet me at the gate.", test_pair.now);
        test_pair.run(15_000);
    }
    try std.testing.expectEqual(3, TestPair.count(link, .delivered));
    try std.testing.expectEqual(3, TestPair.count(&test_pair.links[1], .received));
    // With the settings for texts there is no speech.
    try std.testing.expectError(error.Busy, link.sendVoice(home, &test_packet, test_pair.now));
}

test "with Talk open on both sides everyone hears speech in Public, over both radios and in every region" {
    for (std.enums.values(airtime.Region)) |region| for (std.enums.values(airtime.Kind)) |kind| {
        errdefer std.debug.print("{s}, {s}\n", .{ region.label(), kind.label() });
        test_pair = .{};
        test_pair.setUpWith(kind, .{}, 30);
        try test_pair.setRegion(region);
        // The other one is in no private channel.
        test_pair.links[1].join(&.{});
        test_pair.use(open);
        const talker = &test_pair.links[0];
        const listener = &test_pair.links[1];
        try std.testing.expect(talker.hasVoice() and talker.bothOpenTalk(open) and !talker.hearsSpeech());
        try std.testing.expectError(error.Busy, talker.sendVoice(open, &test_packet, test_pair.now));
        for (&test_pair.links) |*link| link.talk_is_open = true;
        test_pair.run(20);
        try std.testing.expect(talker.hearsSpeech());
        try talker.sendVoice(open, &test_packet, test_pair.now);
        test_pair.run(500);
        const voice = listener.nextEvent().?.voice;
        try std.testing.expectEqual(open, voice.channel);
        try std.testing.expectEqual(test_packet, voice.heard.packet);
        // What is said in a private channel stays there.
        try talker.sendVoice(home, &test_packet, test_pair.now);
        test_pair.run(1000);
        try std.testing.expectEqual(null, listener.nextEvent());
        // Without Talk on the other side it hears nothing, and texts are back.
        listener.talk_is_open = false;
        test_pair.run(20);
        try talker.sendVoice(open, &test_packet, test_pair.now);
        test_pair.run(1000);
        try std.testing.expectEqual(null, listener.nextEvent());
        try std.testing.expectEqual(airtime.Use.public, listener.tuned.?);
    };
}

test "in a private channel over LoRa speech is heard without Talk, and texts go on while it is open" {
    test_pair = .{};
    test_pair.setUp(.{}, 31);
    try std.testing.expect(!test_pair.links[0].bothOpenTalk(home));
    test_pair.links[0].talk_is_open = true;
    test_pair.run(20);
    try test_pair.links[0].sendVoice(home, &test_packet, test_pair.now);
    test_pair.run(1000);
    try std.testing.expectEqual(test_packet, test_pair.links[1].nextEvent().?.voice.heard.packet);
    _ = try test_pair.links[1].sendText(home, "I hear you.", test_pair.now);
    test_pair.run(2000);
    try std.testing.expectEqualStrings("I hear you.", test_pair.links[0].nextEvent().?.received.text());
    try std.testing.expectEqual(1, TestPair.count(&test_pair.links[1], .delivered));
}

test "a text goes out before the radio changes to speech, and is answered" {
    test_pair = .{};
    test_pair.setUpWith(.sub_ghz, .{}, 32);
    const link = &test_pair.links[0];
    _ = try link.sendText(home, "Open Talk, please.", test_pair.now);
    link.talk_is_open = true;
    try std.testing.expect(link.finishesFirst());
    test_pair.run(10_000);
    try std.testing.expectEqual(1, TestPair.count(link, .delivered));
    try std.testing.expect(link.hearsSpeech() and !link.finishesFirst());
}

test "only speech is taken with the key that everyone has" {
    test_pair = .{};
    test_pair.setUp(.{}, 33);
    var buffer: [frame.max_packet]u8 = undefined;
    const link = &test_pair.links[0];
    const other = &test_pair.links[1];
    for ([_]frame.Frame{ .{ .text = .{ .sender = 1, .sequence = 1, .text = "Hello" } }, .{ .ack = .{ .sender = 1, .sequence = 1, .to = other.id } } }) |content| {
        other.handle(link.packetOf(open, content, &buffer).?, test_pair.now);
        try std.testing.expectEqual(null, other.nextEvent());
        for (other.acks) |ack| try std.testing.expectEqual(null, ack);
    }
}

test "in the amateur region a text in Public needs a call sign, and one in a private channel doesn't" {
    test_pair = .{};
    test_pair.setUp(.{}, 34);
    try test_pair.setRegion(.north_america_amateur);
    const link = &test_pair.links[0];
    try std.testing.expectError(error.NoCallSign, link.sendText(open, "Hello", test_pair.now));
    link.name.set("Ada");
    try std.testing.expectError(error.NoCallSign, link.sendText(open, "Hello", test_pair.now));
    _ = try link.sendText(home, "Hello", test_pair.now);
    link.name.set("W1ABC Ada");
    _ = try link.sendText(open, "Hello", test_pair.now);
}

test "the official Sub-GHz chat can answer in its own time, and send the same text again" {
    test_pair = .{};
    test_pair.setUpWith(.sub_ghz, .{}, 17);
    try test_pair.setRegion(.australia);
    test_pair.use(open);
    const link = &test_pair.links[0];
    const official = &test_pair.radios[1];
    const sequence = try link.sendText(open, "Hello", test_pair.now);
    var buffer: [frame.max_packet]u8 = undefined;
    // It listens again 240 ms after a packet, and sends its answer then.
    var answer_at: ?u64 = null;
    var token: public.Token = 0;
    for (0..200) |_| {
        test_pair.now += 10;
        link.update(test_pair.now);
        if (try official.receive(test_pair.now, &buffer)) |bytes| {
            token = public.decode(.sub_ghz, bytes).?.text.token;
            answer_at = test_pair.now + 240;
        }
        if (answer_at) |at| if (test_pair.now >= at) {
            answer_at = null;
            var answer: [public.max_packet]u8 = undefined;
            try official.send(public.encodeAnswer(token, &answer), test_pair.now);
        };
    }
    try expectEvents(link, &.{ .{ .sending = sequence }, .{ .sent = sequence }, .{ .delivered = sequence } });
    // Its text comes twice, and is answered twice, but shown once.
    var answers: usize = 0;
    for (0..2) |_| {
        var text: [public.max_packet]u8 = undefined;
        try official.send(public.encodeText(.sub_ghz, 7, .{ .name = "Ada", .text = "Line\nbreak" }, &text), test_pair.now);
        for (0..180) |_| {
            test_pair.now += 10;
            link.update(test_pair.now);
            if (try official.receive(test_pair.now, &buffer)) |bytes| answers += @intFromBool(public.decode(.sub_ghz, bytes).?.answer == 7);
        }
    }
    try std.testing.expectEqual(2, answers);
    const received = link.nextEvent().?.received;
    try std.testing.expectEqualStrings("Ada", received.name.get());
    try std.testing.expectEqualStrings("Line break", received.text());
    try std.testing.expectEqual(null, link.nextEvent());
}

test "without a confirmed region nothing answers, over both radios and in every kind of channel" {
    for ([_]struct { airtime.Kind, airtime.Region, channels.Id }{
        .{ .lora, .europe, home },
        .{ .sub_ghz, .europe, home },
        .{ .sub_ghz, .north_america, open },
        .{ .sub_ghz, .australia, home },
    }) |case| {
        const kind, const region, const id = case;
        test_pair = .{};
        test_pair.setUpWith(kind, .{}, 21);
        const link = &test_pair.links[1];
        try test_pair.links[0].setRegion(region);
        link.region = null;
        link.listens_in = region;
        link.tuned = null;
        test_pair.use(id);
        const sequence = try test_pair.links[0].sendText(id, "Hello", test_pair.now);
        test_pair.run(12_000);
        try expectEvents(&test_pair.links[0], &.{ .{ .sending = sequence }, .{ .sent = sequence }, .{ .failed = .{ .sequence = sequence, .failure = .no_ack, .was_sent = true } } });
        try std.testing.expectEqualStrings("Hello", link.nextEvent().?.received.text());
        try std.testing.expectEqual(0, link.budget.used(test_pair.now));
        try std.testing.expectError(error.NoRegion, link.sendText(id, "Hi", test_pair.now));
        // With it the next one is answered.
        try link.setRegion(region);
        const next = try test_pair.links[0].sendText(id, "Hello again", test_pair.now);
        test_pair.run(4000);
        try expectEvents(&test_pair.links[0], &.{ .{ .sending = next }, .{ .sent = next }, .{ .delivered = next } });
    }
}

test "a link that only listens drops what waits, and sends and answers nothing until it may again" {
    for (std.enums.values(airtime.Kind)) |kind| for (std.enums.values(airtime.Region)) |region| for ([_]channels.Id{ open, home }) |id| {
        test_pair = .{};
        test_pair.setUpWith(kind, .{}, 23);
        const link = &test_pair.links[1];
        for (&test_pair.links) |*each| {
            try each.setRegion(region);
            each.name.set("W1ABC");
        }
        test_pair.use(id);
        const waiting = try link.sendText(id, "Late", test_pair.now);
        try link.listenIn(region);
        try expectEvents(link, &.{.{ .failed = .{ .sequence = waiting, .failure = .changed, .was_sent = false } }});
        try std.testing.expectError(error.NoRegion, link.sendText(id, "Hi", test_pair.now));
        _ = try test_pair.links[0].sendText(id, "Hello", test_pair.now);
        test_pair.run(20_000);
        try std.testing.expectEqualStrings("Hello", link.nextEvent().?.received.text());
        try std.testing.expectEqual(null, link.nextEvent());
        try std.testing.expectEqual(0, link.budget.used(test_pair.now));
        try link.setRegion(region);
        _ = try link.sendText(id, "Hi", test_pair.now);
        test_pair.run(20_000);
        try std.testing.expect(link.budget.used(test_pair.now) > 0);
    };
}

test "what the user forbids holds also when the radio fails, and nothing that waited goes out later" {
    for (std.enums.values(airtime.Kind)) |kind| {
        test_pair = .{};
        test_pair.setUpWith(kind, .{ .busy_percent = 100 }, 24);
        const link = &test_pair.links[0];
        const sequence = try link.sendText(home, "Late", test_pair.now);
        test_pair.run(1500);
        test_pair.radios[0].broken.tune = true;
        try std.testing.expectError(error.RadioFailed, link.listenIn(.europe));
        try std.testing.expect(link.is_stopped and link.region == null);
        try expectEvents(link, &.{.{ .failed = .{ .sequence = sequence, .failure = .changed, .was_sent = false } }});
        test_pair.radios[0].broken = .{};
        for (&test_pair.radios) |*radio| radio.faults.busy_percent = 0;
        try std.testing.expect(link.restart());
        test_pair.run(20_000);
        try std.testing.expectEqual(0, link.budget.used(test_pair.now));
        try std.testing.expectEqual(null, test_pair.links[1].nextEvent());
        try std.testing.expectError(error.NoRegion, link.sendText(home, "Hi", test_pair.now));
        // It listens where the user said.
        _ = try test_pair.links[1].sendText(home, "Hello", test_pair.now);
        test_pair.run(5000);
        try std.testing.expectEqualStrings("Hello", link.nextEvent().?.received.text());
    }
}

test "a change of the region cuts off a text once, and the same region again leaves it alone" {
    const What = enum { listen, move, stay };
    for ([_]channels.Id{ open, home }) |id| for (std.enums.values(What)) |what| {
        test_pair = .{};
        test_pair.setUp(.{}, 25);
        const link = &test_pair.links[0];
        try test_pair.setRegion(.north_america);
        test_pair.use(id);
        const sequence = try link.sendText(id, "The simulated radio hands it over at once", test_pair.now);
        while (link.on_air == null) test_pair.run(10);
        const used = link.budget.used(test_pair.now);
        switch (what) {
            .listen => try link.listenIn(.north_america),
            .move => try link.setRegion(.australia),
            .stay => try link.setRegion(.north_america),
        }
        test_pair.run(20_000);
        try std.testing.expectEqual(.sending, std.meta.activeTag(link.nextEvent().?));
        if (what == .stay) {
            try std.testing.expectEqual(Event{ .sent = sequence }, link.nextEvent().?);
        } else {
            try std.testing.expectEqual(Event{ .failed = .{ .sequence = sequence, .failure = .changed, .was_sent = false, .was_cut = true } }, link.nextEvent().?);
            // Who listens on can still hear that a private text arrived whole.
            if (what == .listen and id == home) try expectEvents(link, &.{.{ .delivered = sequence }}) else try expectEvents(link, &.{});
        }
        // The other side has it once, and no second copy was sent.
        try std.testing.expectEqual(1, TestPair.count(&test_pair.links[1], .received));
        try std.testing.expectEqual(used, link.budget.used(test_pair.now));
    };
}

test "over Sub-GHz Public hears the official app and is heard by it, in every region" {
    for (std.enums.values(airtime.Region)) |region| {
        test_pair = .{};
        test_pair.setUpWith(.sub_ghz, .{}, 18);
        try test_pair.setRegion(region);
        const link = &test_pair.links[0];
        link.current = open;
        test_pair.run(20);
        const official = &test_pair.radios[1];
        try official.tune(region.plan(.sub_ghz, .public));
        var text: [public.max_packet]u8 = undefined;
        var heard: [frame.max_packet]u8 = undefined;
        _ = try link.sendText(open, "Hello", test_pair.now);
        try official.send(public.encodeText(.sub_ghz, 7, .{ .name = "Ada", .text = "Hi" }, &text), test_pair.now);
        var texts: usize = 0;
        for (0..300) |_| {
            test_pair.now += 10;
            link.update(test_pair.now);
            if (try official.receive(test_pair.now, &heard)) |bytes| switch (public.decode(.sub_ghz, bytes).?) {
                .text => texts += 1,
                .answer => {},
            };
        }
        try std.testing.expect(texts > 0);
        try std.testing.expectEqual(1, TestPair.count(link, .received));
    }
}

test "a text in Public arrives whatever it starts with, in every region and over both radios" {
    const marked = "Q where are we meeting today? " ++ @as([public.max_text - 30]u8, @splat('x'));
    for (std.enums.values(airtime.Region)) |region| for (std.enums.values(airtime.Kind)) |kind| {
        test_pair = .{};
        test_pair.setUpWith(kind, .{}, 27);
        try test_pair.setRegion(region);
        for ([_]bool{ false, true }) |was_private| {
            // After the private channel too, whose packets start with these two characters.
            if (was_private) {
                test_pair.use(home);
                _ = try test_pair.links[0].sendText(home, "Q in private, longer than any packet of old", test_pair.now);
                test_pair.run(5000);
                try std.testing.expectEqual(1, TestPair.count(&test_pair.links[1], .received));
            }
            test_pair.use(open);
            for ([_][]const u8{ "", if (region.needsCallSign(kind)) "W1ABC" else "Q Ada" }) |name| for ([_]usize{ 29, 30, 56, 116 }) |length| for (0..2) |side| {
                const link = &test_pair.links[side];
                const other = &test_pair.links[1 - side];
                link.name.set(name);
                if (length > link.textLimit(open) or (name.len == 0 and region.needsCallSign(kind))) continue;
                errdefer std.debug.print("{t}, {t}, '{s}', {d} bytes\n", .{ region, kind, name, length });
                while (other.nextEvent()) |_| {}
                _ = try link.sendText(open, marked[0..length], test_pair.now);
                test_pair.run(10_000);
                const received = other.nextEvent().?.received;
                try std.testing.expectEqual(open, received.channel);
                try std.testing.expectEqualStrings(marked[0..length], received.text());
                try std.testing.expectEqualStrings(name, received.name.get());
                try std.testing.expectEqual(0, TestPair.count(other, .received));
            };
        }
    };
}

test "over LoRa nothing that comes in on the settings of private channels shows in Public" {
    test_pair = .{};
    test_pair.setUp(.{}, 28);
    for ([_][]const u8{ "Hello", "\x83AdaHello", "Q where are we meeting today? Here." }) |bytes| {
        try test_pair.radios[0].send(bytes, test_pair.now);
        test_pair.run(1000);
        try std.testing.expectEqual(null, test_pair.links[1].nextEvent());
    }
}

test "a radio that fails while it changes sends nothing until it is set up again" {
    test_pair = .{};
    test_pair.setUp(.{}, 19);
    const link = &test_pair.links[0];
    const radio = &test_pair.radios[0];
    // It heard a text that it still has to acknowledge, and has one of its own that waits.
    _ = try test_pair.links[1].sendText(home, "Are you there?", test_pair.now);
    while (link.acks[0] == null) test_pair.run(10);
    const sequence = try link.sendText(home, "Got it", test_pair.now);
    const used = link.budget.used(test_pair.now);
    radio.broken.tune = true;
    link.outgoing[0].?.next_ms = test_pair.now + 5000;
    try std.testing.expectError(error.RadioFailed, link.setRegion(.north_america));
    try std.testing.expect(link.is_stopped);
    try std.testing.expectEqual(.europe, link.region.?);
    test_pair.run(20_000);
    try std.testing.expectEqual(used, link.budget.used(test_pair.now));
    try std.testing.expectError(error.RadioFailed, link.sendText(home, "And this", test_pair.now));
    try std.testing.expectError(error.RadioFailed, link.sendVoice(home, &test_packet, test_pair.now));
    // A setup that fails leaves everything as it was.
    radio.broken.restart = true;
    try std.testing.expect(!link.restart());
    test_pair.run(1000);
    try std.testing.expectEqual(used, link.budget.used(test_pair.now));
    // What waited goes out in the region where it was written.
    radio.broken = .{};
    try std.testing.expect(link.restart());
    try std.testing.expectEqual(airtime.Region.europe.plan(.lora, .private), radio.plan);
    test_pair.run(2000);
    _ = link.nextEvent();
    try expectEvents(link, &.{ .{ .sending = sequence }, .{ .sent = sequence }, .{ .delivered = sequence } });
}

test "a text that a failed change cut off is never sent twice in Public, and never counts as unsent" {
    for ([_]channels.Id{ open, home }) |id| for ([_]bool{ true, false }) |goes_back| {
        test_pair = .{};
        test_pair.setUp(.{}, 26);
        const link = &test_pair.links[0];
        try test_pair.setRegion(.north_america);
        test_pair.use(id);
        const sequence = try link.sendText(id, "The simulated radio hands it over at once", test_pair.now);
        while (link.on_air == null) test_pair.run(10);
        const used = link.budget.used(test_pair.now);
        test_pair.radios[0].broken.tune = true;
        try std.testing.expectError(error.RadioFailed, link.setRegion(.australia));
        test_pair.radios[0].broken = .{};
        // Either the region of before again, or the other one at the second try.
        if (goes_back) try std.testing.expect(link.restart()) else try link.setRegion(.australia);
        test_pair.run(30_000);
        try std.testing.expectEqual(.sending, std.meta.activeTag(link.nextEvent().?));
        if (id == home and goes_back) {
            // It waits, and an answer to the first copy still counts. The others know a second copy from a new text.
            try expectEvents(link, &.{.{ .delivered = sequence }});
        } else {
            try expectEvents(link, &.{.{ .failed = .{ .sequence = sequence, .failure = if (id == open) .radio else .changed, .was_sent = false, .was_cut = true } }});
            try std.testing.expectEqual(used, link.budget.used(test_pair.now));
        }
        try std.testing.expectEqual(1, TestPair.count(&test_pair.links[1], .received));
    };
}

test "a text never goes out in another region than the one it was written for" {
    test_pair = .{};
    test_pair.setUp(.{ .busy_percent = 100 }, 20);
    const link = &test_pair.links[0];
    const sequence = try link.sendText(home, "Got it", test_pair.now);
    test_pair.run(500);
    try link.setRegion(.australia);
    try expectEvents(link, &.{.{ .failed = .{ .sequence = sequence, .failure = .changed, .was_sent = false } }});
    test_pair.radios[0].faults.busy_percent = 0;
    test_pair.run(5000);
    try std.testing.expectEqual(0, link.budget.used(test_pair.now));
}

test "a channel whose signal can't be read isn't free" {
    test_pair = .{};
    test_pair.setUp(.{}, 21);
    const link = &test_pair.links[0];
    test_pair.radios[0].broken.signal = true;
    _ = try link.sendText(home, "Got it", test_pair.now);
    test_pair.run(5000);
    try std.testing.expect(link.is_stopped);
    try std.testing.expectEqual(0, link.budget.used(test_pair.now));
    // It waits, and goes out when the radio answers again.
    try std.testing.expectEqual(1, link.pending());
    test_pair.radios[0].broken = .{};
    try std.testing.expect(link.restart());
    test_pair.run(2000);
    try std.testing.expectEqual(1, TestPair.count(link, .delivered));
}

test "a text that the radio didn't send fails, and one without an answer did go out" {
    test_pair = .{};
    test_pair.setUp(.{}, 22);
    const link = &test_pair.links[0];
    for (&test_pair.radios) |*radio| radio.faults.loss_percent = 100;
    test_pair.radios[0].broken.end = true;
    var sequence = try link.sendText(home, "Got it", test_pair.now);
    test_pair.run(1000);
    try expectEvents(link, &.{ .{ .sending = sequence }, .{ .failed = .{ .sequence = sequence, .failure = .radio, .was_sent = false } } });
    try std.testing.expect(!link.is_stopped);
    // Airtime counts from the start, whatever the radio says later.
    try std.testing.expect(link.budget.used(test_pair.now) > 0);
    test_pair.radios[0].broken = .{ .send = true };
    sequence = try link.sendText(home, "Got it", test_pair.now);
    test_pair.run(1000);
    try expectEvents(link, &.{.{ .failed = .{ .sequence = sequence, .failure = .radio, .was_sent = false } }});
    try std.testing.expect(link.is_stopped);
}

test "a radio that goes on failing stops the link, and what it has sent stays counted" {
    for ([_]channels.Id{ open, home }) |id| {
        test_pair = .{};
        test_pair.setUp(.{}, 41);
        test_pair.use(id);
        const sender = &test_pair.links[0];
        const receiver = &test_pair.links[1];
        _ = try sender.sendText(id, "Got it", test_pair.now);
        test_pair.run(20);
        const used = sender.budget.used(test_pair.now);
        try std.testing.expect(used > 0);
        test_pair.radios[0].broken.receive = true;
        test_pair.run(20);
        try std.testing.expect(sender.is_stopped);
        try std.testing.expectError(error.RadioFailed, sender.sendText(id, "And this", test_pair.now));
        try std.testing.expectError(error.RadioFailed, sender.sendVoice(home, &test_packet, test_pair.now));
        // Nothing goes out while it is stopped, also no answer to someone else.
        _ = try receiver.sendText(id, "Are you there?", test_pair.now);
        test_pair.run(10_000);
        try std.testing.expectEqual(used, sender.budget.used(test_pair.now));
        try std.testing.expectEqual(@as(usize, if (id == home) 1 else 0), sender.pending());
        test_pair.radios[0].broken = .{};
        try std.testing.expect(sender.restart());
        try std.testing.expectEqual(used, sender.budget.used(test_pair.now));
        test_pair.run(10_000);
        // In Public nobody could tell a second copy from a new text.
        try std.testing.expectEqual(@as(usize, if (id == home) 0 else 1), TestPair.count(sender, .failed));
        try std.testing.expectEqual(1, TestPair.count(receiver, .received));
        try std.testing.expect(sender.budget.used(test_pair.now) >= used);
    }
}

test "one look takes only some of the packets that wait, and all of them arrive, also equal ones" {
    test_pair = .{};
    test_pair.setUp(.{}, 42);
    test_pair.use(open);
    const receiver = &test_pair.links[1];
    var buffer: [public.max_packet]u8 = undefined;
    const bytes = public.encodeText(.lora, 1, .{ .name = "Ada", .text = "Got it" }, &buffer);
    for (0..12) |_| {
        try test_pair.radios[0].send(bytes, test_pair.now);
        test_pair.now += 5000;
    }
    receiver.update(test_pair.now);
    try std.testing.expectEqual(0, TestPair.count(receiver, .received));
    receiver.update(test_pair.now + 10_000);
    try std.testing.expectEqual(max_heard, TestPair.count(receiver, .received));
    receiver.update(test_pair.now + 10_050);
    try std.testing.expectEqual(12 - max_heard, TestPair.count(receiver, .received));
}

test "a link whose airtime can't be kept sends nothing where there is a limit" {
    const io = std.testing.io;
    var directory = std.testing.tmpDir(.{});
    defer directory.cleanup();
    var buffer: [std.fs.max_path_bytes]u8 = undefined;
    const folder = buffer[0..try directory.dir.realPath(io, &buffer)];
    const path = try std.fs.path.join(std.testing.allocator, &.{ folder, "state", "airtime" });
    defer std.testing.allocator.free(path);
    // A file where the folder should be.
    try directory.dir.writeFile(io, .{ .sub_path = "state", .data = "" });
    test_pair = .{};
    test_pair.setUp(.{}, 23);
    const link = &test_pair.links[0];
    link.ledger = .{ .io = io, .path = path, .boot = @splat('a') };
    var sequence = try link.sendText(home, "Got it", test_pair.now);
    test_pair.run(1000);
    try expectEvents(link, &.{.{ .failed = .{ .sequence = sequence, .failure = .record, .was_sent = false } }});
    // With a folder it counts for the next one who asks.
    try directory.dir.deleteFile(io, "state");
    sequence = try link.sendText(home, "Got it", test_pair.now);
    test_pair.run(1000);
    try std.testing.expectEqual(1, TestPair.count(link, .delivered));
    link.close(test_pair.now);
    var options: Options = .{ .region = .europe, .seed = 1 };
    options.ledger = .{ .io = io, .path = path, .boot = @splat('a') };
    const next: Link = .init(link.radio, 1, options, test_pair.now);
    try std.testing.expectEqual(link.budget.used(test_pair.now), next.budget.used(test_pair.now));
    try std.testing.expect(next.budget.used(test_pair.now) > 0);
}
