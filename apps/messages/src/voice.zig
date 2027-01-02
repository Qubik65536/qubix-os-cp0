//! The sound of Messages. A Talker turns the microphone into packets of speech for the radio, and
//! a Listener turns the packets that arrive into sound, with a small buffer for late ones.
//! Nothing is kept: speech that has been sent or played is gone.
//!
//! Everything happens in ticks and nothing waits. The codec's programs and the player have
//! pipes, which are read and written only when they are ready.

const builtin = @import("builtin");
const std = @import("std");
const kit = @import("kit");
const codec = @import("codec.zig");
const frame = @import("frame.zig");
const Leveler = @import("leveler.zig").Leveler;
const links = @import("link.zig");

const VoicePacket = frame.VoicePacket;

/// The microphone starts with a loud click.
const click_samples = codec.rate / 10;
/// What the recorder and PipeWire may still hold of the time before Space went down: the piece that is being filled, and a round
/// of the sound card, which is no longer than a piece. The rest is for changing the rate, and for a busy device.
const guard_ms = 2 * kit.audio.latency_ms + 20;
const guard_samples = guard_ms * codec.rate / 1000;
/// What is left of a turn after Space comes up has this long to find a clear channel. Later the
/// peer would throw it away.
const finish_ms = 400;
/// The buffer of the listener: a packet may come this much later than the first one did.
const buffer_ms = codec.packet_ms;
/// Samples reach the player this much before it needs them, for slow ticks and the codec.
const lead_ms = 60;
/// After so many missing packets in a row, one that comes late moves the others back.
const slip_packets = 2;
/// After the player has taken the last sample, until it has played it.
const drain_ms = 300;
/// A player that has fallen behind gets this much longer for the rest.
const catch_up_ms = 2000;

/// How loud a turn is over time, for the bars of the screen.
pub const Loudness = struct {
    /// Six seconds. Of a longer turn only the last ones stay.
    pub const bar_count = 30;
    const bar_samples = codec.rate / 5;
    /// What fills no more than the lowest bar, in dB under the loudest sample there is.
    const floor_db = 48.0;

    peaks: [bar_count]u16 = @splat(0),
    samples: usize = 0,

    fn add(self: *Loudness, samples: []const i16) void {
        for (samples) |sample| {
            if (self.samples == bar_count * bar_samples) {
                std.mem.copyForwards(u16, self.peaks[0 .. bar_count - 1], self.peaks[1..]);
                self.peaks[bar_count - 1] = 0;
                self.samples -= bar_samples;
            }
            const bar = self.samples / bar_samples;
            self.peaks[bar] = @max(self.peaks[bar], @abs(sample));
            self.samples += 1;
        }
    }

    /// The bars that have begun.
    pub fn count(self: *const Loudness) usize {
        return (self.samples + bar_samples - 1) / bar_samples;
    }

    /// 0 to 1, on a scale of decibels, so that quiet speech shows too.
    pub fn height(self: *const Loudness, bar: usize) f32 {
        const peak: f32 = @floatFromInt(@max(1, self.peaks[bar]));
        return @max(0, (20 * std.math.log10(peak / 32768.0) + floor_db) / floor_db);
    }
};

/// A turn of mine: samples go to the encoder, and its frames become packets.
pub const Talker = struct {
    encoder: codec.Encoder,
    session: u8,
    loudness: Loudness = .{},
    samples: usize = 0,
    frames: [codec.frames_per_packet]codec.Frame = undefined,
    frame_count: usize = 0,
    /// Packets made so far, which is the sequence of the next one.
    made: u16 = 0,
    /// How many packets the turn has. Known once it has ended.
    total: ?u16 = null,
    /// The packet that goes next. It waits while the channel is busy, until the next one is made:
    /// speech older than that would come too late.
    waiting: ?VoicePacket = null,
    /// Packets that never found a clear channel.
    lost: usize = 0,
    finishing_ms: u32 = 0,

    pub fn give(self: *Talker, samples: []const i16) codec.Error!void {
        self.loudness.add(samples);
        self.samples += samples.len;
        try self.encoder.write(samples);
    }

    /// Space came up: silence fills the last packet.
    pub fn finish(self: *Talker) codec.Error!void {
        if (self.total != null) return;
        const packets = std.math.divCeil(usize, self.samples, codec.packet_samples) catch unreachable;
        const missing = packets * codec.packet_samples - self.samples;
        const quiet: [codec.packet_samples]i16 = @splat(0);
        self.total = @intCast(packets);
        try self.encoder.write(quiet[0..missing]);
        self.encoder.finish();
        if (packets == 0 or self.made < packets) return;
        // The last packet is made already, and may be on its way without the mark.
        if (self.waiting) |*packet| packet.last = true else self.waiting = .{ .session = self.session, .sequence = self.made, .last = true, .speech = null };
    }

    /// Puts what the encoder has made into packets, and returns the one to send now.
    pub fn next(self: *Talker, elapsed_ms: u32) codec.Error!?*const VoicePacket {
        if (self.total != null) self.finishing_ms +|= elapsed_ms;
        while (self.total == null or self.made < self.total.?) {
            self.frames[self.frame_count] = try self.encoder.read() orelse break;
            self.frame_count += 1;
            if (self.frame_count < self.frames.len) continue;
            self.frame_count = 0;
            if (self.waiting != null) self.lost += 1;
            self.waiting = .{ .session = self.session, .sequence = self.made, .last = self.made + 1 == self.total, .speech = codec.pack(&self.frames) };
            self.made += 1;
        }
        return if (self.waiting) |*packet| packet else null;
    }

    pub fn sent(self: *Talker) void {
        self.waiting = null;
    }

    /// Whether the turn has ended and everything is sent, or too late.
    pub fn isDone(self: *const Talker) bool {
        const total = self.total orelse return false;
        return (self.made >= total and self.waiting == null) or self.finishing_ms >= finish_ms;
    }
};

/// Whether a packet comes after another one. The numbers begin again after the largest.
fn isAfter(sequence: u16, other: u16) bool {
    return @as(i16, @bitCast(sequence -% other)) > 0;
}

/// The peer's turn. The first packet that is heard starts a clock, and each packet has its time on
/// it. What is missing by then is lost: the last sound fades, then silence.
pub const Listener = struct {
    const Turn = struct { sender: u16, session: u8 };
    /// A turn whose sound has stopped, and the newest packet of it that was heard. Its peer may still be talking.
    const Ended = struct { turn: Turn, newest: u16, is_over: bool };
    /// Packets that wait for their time.
    const slots = 8;
    /// How the samples of a packet are played.
    const Gain = enum { full, fade, mute };

    io: std.Io,
    output: kit.audio.Output,
    kind: codec.Kind,
    decoder: ?codec.Decoder = null,
    turn: ?Turn = null,
    /// The turn that ended last. A late packet doesn't start it again, but one that is newer than all before does.
    ended: ?Ended = null,
    waiting: [slots]?VoicePacket = @splat(null),
    /// The sequence of the packet to play next, of the newest one heard, and of the turn's last
    /// one once it is known.
    next: u16 = 0,
    newest: u16 = 0,
    last: ?u16 = null,
    clock_ms: u32 = 0,
    /// When the next packet is due, and when one was last heard.
    due_ms: u32 = 0,
    heard_ms: u32 = 0,
    /// The last frame of speech, to fill a gap with.
    previous: codec.Frame = codec.silence,
    /// Packets missing since the last one that was there. They count as lost once another one
    /// follows: at the end of a turn nothing is missing.
    missing: usize = 0,
    lost: usize = 0,
    late: usize = 0,
    /// The gain of each packet that the decoder has, and the samples that came out of it.
    gains: [slots]Gain = undefined,
    given: usize = 0,
    decoded: usize = 0,
    /// How loud the peer spoke, before it is turned up.
    loudness: Loudness = .{},
    route: kit.audio_route.Route,
    /// Where the user wants to hear this app. It is asked at the start of each turn.
    choices: kit.audio.Choices,
    leveler: Leveler = .{},
    /// Everything is written, and the player needs this long to play it.
    left_ms: ?u32 = null,
    /// How long the player has been behind at the end.
    behind_ms: u32 = 0,

    pub fn isPlaying(self: *const Listener) bool {
        return self.turn != null;
    }

    /// Ends the sound at once.
    pub fn stop(self: *Listener) void {
        if (self.decoder) |*decoder| decoder.close();
        self.decoder = null;
        self.output.close();
        self.route.close();
        if (self.turn) |turn| self.ended = .{ .turn = turn, .newest = self.newest, .is_over = self.last != null };
        self.turn = null;
    }

    /// Ends the sound of a decoder that failed. It would fail again with every packet of this turn.
    fn giveUp(self: *Listener) void {
        self.stop();
        if (self.ended) |*ended| ended.is_over = true;
    }

    fn play(self: *Listener, samples: []const i16) void {
        // A player that is stuck, such as on a busy device, must not hold up the screen.
        if (self.output.command) |*command| if (command.room() == .full) return;
        self.output.write(samples);
    }

    pub fn begin(self: *Listener, turn: Turn, sequence: u16) !void {
        self.stop();
        self.* = .{ .io = self.io, .output = self.output, .kind = self.kind, .ended = self.ended, .route = self.route, .choices = self.choices };
        self.output.picked = self.choices.picked(.output);
        // The leveler has to know where the sound really goes, and not where that of the system does.
        self.route.picked = self.output.picked;
        // The answer comes while the silence below plays.
        self.route.look();
        self.decoder = try .start(self.io, self.kind);
        self.turn = turn;
        self.next = sequence;
        self.newest = sequence;
        self.due_ms = buffer_ms;
        self.output.open();
        // The silence also wakes the amplifier before the first word.
        const quiet: [(buffer_ms + lead_ms) * codec.rate / 1000]i16 = @splat(0);
        self.play(&quiet);
    }

    /// Takes a packet that the radio has heard.
    pub fn heard(self: *Listener, voice: *const frame.Voice) !void {
        const packet = &voice.packet;
        const turn: Turn = .{ .sender = voice.sender, .session = packet.session };
        if (self.ended) |ended| if (std.meta.eql(ended.turn, turn) and (ended.is_over or !isAfter(packet.sequence, ended.newest))) {
            self.late += 1;
            return;
        };
        // The end was guessed, from a silence, and the peer is heard again.
        const goes_on = self.left_ms != null and self.last == null and isAfter(packet.sequence, self.newest);
        const is_new = if (self.turn) |current| !std.meta.eql(current, turn) else true;
        if (is_new or goes_on) {
            // Someone else on the channel waits, as people do. The same peer has a new turn.
            if (self.turn) |current| if (current.sender != turn.sender and self.left_ms == null) return;
            // Only the end of it was heard.
            if (packet.speech == null) return;
            try self.begin(turn, packet.sequence);
        }
        var ahead: i16 = @bitCast(packet.sequence -% self.next);
        const is_newest = isAfter(packet.sequence, self.newest);
        if (is_newest) self.newest = packet.sequence;
        if (ahead < 0 and is_newest and self.missing >= slip_packets) {
            // The peer has stalled for a moment. In its old place everything after that would be late.
            self.next = packet.sequence;
            self.missing = 0;
            ahead = 0;
        }
        if (ahead < 0) {
            self.late += 1;
            return;
        }
        self.heard_ms = self.clock_ms;
        if (ahead >= slots) return;
        self.waiting[packet.sequence % slots] = packet.*;
        if (packet.last) self.last = packet.sequence;
    }

    fn finish(self: *Listener) void {
        if (self.left_ms == null) self.left_ms = drain_ms;
    }

    /// Gives the decoder the packet that is due, or something to fill its place.
    fn playNext(self: *Listener) codec.Error!void {
        if (self.last) |last| if (isAfter(self.next, last)) return self.finish();
        const slot = &self.waiting[self.next % slots];
        const packet = if (slot.*) |found| (if (found.sequence == self.next) found else null) else null;
        if (packet == null and self.clock_ms - self.heard_ms >= links.voice_timeout_ms + buffer_ms) return self.finish();
        var gain: Gain = .mute;
        var frames: [codec.frames_per_packet]codec.Frame = @splat(self.previous);
        if (packet) |found| {
            slot.* = null;
            self.lost += self.missing;
            self.missing = 0;
            if (found.speech) |*speech| {
                frames = codec.unpack(speech);
                self.previous = frames[frames.len - 1];
                gain = .full;
            } else if (found.last) return self.finish();
        } else {
            if (self.missing == 0) gain = .fade;
            self.missing += 1;
        }
        self.gains[self.given % slots] = gain;
        self.given += 1;
        self.next +%= 1;
        for (&frames) |each| try self.decoder.?.write(each);
    }

    /// Plays what the decoder has made.
    fn collect(self: *Listener) codec.Error!void {
        var buffer: [codec.packet_samples]i16 = undefined;
        while (self.decoded < self.given * codec.packet_samples) {
            const samples = buffer[0..(try self.decoder.?.read(&buffer)).len];
            if (samples.len == 0) return;
            for (samples) |*sample| {
                const left: i32 = @intCast(codec.packet_samples - self.decoded % codec.packet_samples);
                switch (self.gains[self.decoded / codec.packet_samples % slots]) {
                    .full => {},
                    .fade => sample.* = @intCast(@divTrunc(sample.* * left, codec.packet_samples)),
                    .mute => sample.* = 0,
                }
                self.decoded += 1;
            }
            self.loudness.add(samples);
            self.leveler.apply(samples);
            self.play(samples);
        }
    }

    /// Throws away what waits for the player. It was made for the speaker, and a player that has fallen behind would bring it to
    /// headphones long after that. Some of a word is lost, which is better than a loud one in an ear.
    fn dropQueue(self: *Listener) void {
        const command = if (self.output.command) |*running| running else return;
        if (command.unread()) |waiting| if (waiting == 0) return;
        // A pipe can't be emptied from this end, so the player starts again.
        self.output.open();
        // As at the start: it lasts until the next packet, and some more.
        const quiet: [(buffer_ms + lead_ms) * codec.rate / 1000]i16 = @splat(0);
        const wait_ms: usize = @min(self.due_ms -| self.clock_ms, buffer_ms) + lead_ms;
        self.play(quiet[0 .. wait_ms * codec.rate / 1000]);
    }

    /// Whether the player hasn't taken everything yet. Known on Linux only.
    fn isBehind(self: *const Listener) bool {
        const command = if (self.output.command) |*running| running else return false;
        return (command.unread() orelse 0) > 0;
    }

    pub fn tick(self: *Listener, elapsed_ms: u32) void {
        if (self.turn == null) return;
        self.route.tick(elapsed_ms);
        self.clock_ms +|= elapsed_ms;
        const place = self.route.place();
        if (self.leveler.place == .speaker and place != .speaker) self.dropQueue();
        self.leveler.place = place;
        if (self.left_ms) |*left| {
            if (self.behind_ms < catch_up_ms and self.isBehind()) {
                self.behind_ms += elapsed_ms;
            } else left.* -|= elapsed_ms;
            if (left.* == 0) return self.stop();
        }
        while (self.left_ms == null and self.clock_ms >= self.due_ms) : (self.due_ms += codec.packet_ms) {
            self.playNext() catch return self.giveUp();
        }
        self.collect() catch return self.giveUp();
    }
};

/// Why there is no voice, and what to do about it.
pub const Problem = struct { title: []const u8, detail: []const u8 };

/// The microphone, the codec and the speaker of the app.
pub const Sound = struct {
    /// Names of files and of an ALSA device, from the environment.
    pub const Options = struct {
        path: []const u8 = "",
        input: ?[]const u8 = null,
        device: ?[]const u8 = null,
        kind: codec.Kind = .programs,
    };

    io: std.Io,
    options: Options,
    /// Which microphone and which output the user has chosen for this app.
    choices: kit.audio.Choices,
    settings_path: [std.Io.Dir.max_path_bytes]u8 = undefined,
    /// Whether the devices here may be asked for and used.
    may_look: bool = false,
    has_codec: bool,
    microphone: ?kit.audio.Input = null,
    /// What the microphone sends next and nobody may hear: its click, or what it heard before Space went down. It ends after so
    /// many samples, but not before the time is over: a recorder that hung brings more at once.
    skip_left: usize = 0,
    skip_ms: u32 = 0,
    talker: ?Talker = null,
    listener: Listener,
    /// A WAV file in place of the microphone.
    file: [1 << 20]u8 = undefined,

    /// Sets up in place: it is too large for the stack.
    pub fn init(self: *Sound, io: std.Io, options: Options, output: kit.audio.Output) void {
        self.io = io;
        self.options = options;
        self.choices = .{ .io = io, .app = .messages };
        self.may_look = false;
        self.has_codec = false;
        self.microphone = null;
        self.skip_left = 0;
        self.skip_ms = 0;
        self.talker = null;
        self.listener = .{ .io = io, .output = output, .kind = options.kind, .route = .{ .io = io }, .choices = self.choices };
        self.look();
    }

    pub fn initFrom(self: *Sound, io: std.Io, environment: *const std.process.Environ.Map) void {
        self.init(io, .{
            .path = environment.get("PATH") orelse "",
            .input = kit.audio.inputSpec(environment),
            .device = environment.get("QUBIX_AUDIO_DEVICE"),
        }, .init(io, environment, codec.rate, ""));
        // Speech comes a packet at a time, which a player of files can't play.
        self.listener.output.stream_only = true;
        self.may_look = kit.hardware.mayUse(environment);
        self.listener.route.may_look = self.may_look;
        self.choices = .init(.messages, io, environment, &self.settings_path);
        self.listener.choices = self.choices;
    }

    /// Looks for the codec, which may have been installed meanwhile.
    fn look(self: *Sound) void {
        if (!self.has_codec) self.has_codec = self.options.kind == .imitation or codec.isInstalled(self.io, self.options.path);
    }

    pub fn close(self: *Sound) void {
        self.endTurn();
        self.listener.stop();
        self.closeMicrophone();
    }

    /// Radio is in front: the microphone needs a moment to start, so it runs before Space goes
    /// down. What it hears until then is dropped.
    pub fn openMicrophone(self: *Sound) void {
        self.look();
        if (!self.has_codec) return;
        if (self.microphone) |*microphone| if (microphone.problem == null) return;
        self.closeMicrophone();
        self.microphone = kit.audio.openFrom(self.io, self.options.input, .{ .alsa_device = self.options.device, .picked = self.choices.picked(.input) }, codec.rate, &self.file);
        self.skip_left = if (self.microphone.?.source == .device) click_samples else 0;
    }

    pub fn closeMicrophone(self: *Sound) void {
        if (self.microphone) |*microphone| microphone.close();
        self.microphone = null;
    }

    /// Puts a turn of this length on the screen for a picture, without a program or a sound.
    pub fn showTurn(self: *Sound, state: enum { talking, listening, no_codec }, length_ms: usize) void {
        self.init(std.Io.failing, .{ .kind = .imitation }, .{ .io = std.Io.failing, .rate = codec.rate, .choice = .off });
        var loudness: Loudness = .{ .samples = length_ms * codec.rate / 1000 };
        for (&loudness.peaks, 0..) |*peak, bar| peak.* = ([_]u16{ 200, 7000, 4800, 3900, 4600, 7400, 300, 3600, 14000, 5600, 2600, 1700, 1800, 2700 })[bar % 14];
        switch (state) {
            .talking => self.talker = .{ .encoder = .{ .engine = .{ .imitation = .{} } }, .session = 1, .loudness = loudness },
            .listening => {
                self.listener.turn = .{ .sender = 1, .session = 1 };
                self.listener.decoder = .{ .engine = .{ .imitation = .{} } };
                self.listener.loudness = loudness;
                self.listener.lost = 2;
            },
            .no_codec => self.has_codec = false,
        }
    }

    /// Why nobody can talk here, if that is so.
    pub fn problem(self: *const Sound) ?Problem {
        if (!self.has_codec) return .{ .title = "Voice needs codec2.", .detail = "sudo apt install codec2" };
        const microphone = &(self.microphone orelse return null);
        return .{ .title = "There is no microphone.", .detail = microphone.problem orelse return null };
    }

    pub fn endTurn(self: *Sound) void {
        if (self.talker) |*talker| talker.encoder.close();
        self.talker = null;
    }

    /// Leaves out what nobody may hear of the samples that have just come.
    fn afterSkipped(self: *Sound, samples: []const i16) []const i16 {
        const skipped = if (self.skip_ms > 0) samples.len else @min(self.skip_left, samples.len);
        self.skip_left -|= skipped;
        return samples[skipped..];
    }

    /// Takes what the microphone has heard: into my turn while Space is down, else nowhere.
    pub fn record(self: *Sound, elapsed_ms: u32, is_talking: bool) codec.Error!void {
        const microphone = if (self.microphone) |*open| open else return;
        // After the last sample, since a part of this time was before Space.
        defer self.skip_ms -|= elapsed_ms;
        // Half a second, for a slow tick.
        var buffer: [codec.rate / 2]i16 = undefined;
        var elapsed = elapsed_ms;
        while (true) {
            const count = microphone.read(elapsed, &buffer);
            elapsed = 0;
            const samples = self.afterSkipped(buffer[0..count]);
            if (is_talking) if (self.talker) |*talker| try talker.give(samples);
            if (count < buffer.len) return;
        }
    }

    /// Starts a turn of mine. A turn before it that is still being sent ends as it is. Nothing that the microphone heard until now
    /// may be in it: the user hasn't pressed Space yet.
    pub fn startTurn(self: *Sound, session: u8) !void {
        self.endTurn();
        self.record(0, false) catch unreachable;
        // A tone or a file has nothing from before.
        if (self.microphone) |*microphone| if (microphone.source == .device) {
            self.skip_left = @max(self.skip_left, guard_samples);
            self.skip_ms = guard_ms;
        };
        self.listener.stop();
        self.talker = .{ .encoder = try .start(self.io, self.options.kind), .session = session };
    }

    /// Space came up. The piece that has come since the last tick was said before that. More than one is only there when the app
    /// was busy, and may be from after it.
    pub fn finishTurn(self: *Sound) codec.Error!void {
        const talker = if (self.talker) |*mine| mine else return;
        var piece: [kit.audio.latency_ms * codec.rate / 1000]i16 = undefined;
        if (self.microphone) |*microphone| try talker.give(self.afterSkipped(piece[0..microphone.read(0, &piece)]));
        try talker.finish();
    }

    pub fn heard(self: *Sound, voice: *const frame.Voice) void {
        if (voice.packet.sequence == 0) self.look();
        if (!self.has_codec) return;
        self.listener.heard(voice) catch |err| std.log.info("can't start {s}: {t}", .{ codec.decoder_name, err });
    }
};

/// For the tests: gives a sound a microphone that is a real pipe. What is written to its `command` has reached the app at once.
pub fn pipeMicrophone(sound: *Sound) !*kit.Command {
    var ends: [2]std.posix.fd_t = undefined;
    const failed = if (builtin.os.tag == .linux) std.os.linux.pipe2(&ends, .{ .CLOEXEC = true }) != 0 else std.c.pipe(&ends) != 0;
    if (failed) return error.NoPipe;
    sound.closeMicrophone();
    var command: kit.Command = try .start(sound.io, &.{ "sleep", "600" }, .{ .output = false });
    command.child.stdout = .{ .handle = ends[0], .flags = .{ .nonblocking = false } };
    command.child.stdin = .{ .handle = ends[1], .flags = .{ .nonblocking = false } };
    sound.microphone = .{ .io = sound.io, .rate = codec.rate, .source = .{ .device = .{ .command = command } } };
    return &sound.microphone.?.source.device.command;
}

/// Speaks samples of one loudness into such a microphone.
pub fn speak(microphone: *kit.Command, count: usize, level: i16) !void {
    const samples: [codec.rate]i16 = @splat(level);
    var bytes: [2 * codec.rate]u8 = undefined;
    try microphone.write(kit.wav.encode(samples[0..count], &bytes));
}

var test_sounds: [2]Sound = undefined;

/// Speech from one Sound to another, with the trouble that a test wants.
const Trip = struct {
    /// Packets that don't arrive, and those that arrive this much later.
    lost: []const u16 = &.{},
    late: []const u16 = &.{},
    late_ms: u32 = 0,
    /// How long Space is down.
    talk_ms: u32 = 1600,
    kind: codec.Kind = .imitation,
    /// Real programs need real time.
    pause_ms: u32 = 0,
    /// Where the sound goes: to the speaker, and from this time on elsewhere.
    leaves_speaker_ms: ?u32 = null,
    then: kit.audio_route.Place = .unknown,

    const Result = struct { packets: usize, heard_ms: u32 };

    fn run(self: Trip, session: u8) !Result {
        const from = &test_sounds[0];
        const to = &test_sounds[1];
        try from.startTurn(session);
        var on_air: [64]struct { at_ms: u32, packet: VoicePacket } = undefined;
        var count: usize = 0;
        var arrived: [64]bool = @splat(false);
        var now: u32 = 0;
        var heard_ms: u32 = 0;
        while (now < 20_000) : (now += 20) {
            try from.record(20, now < self.talk_ms);
            if (from.talker) |*talker| {
                if (now >= self.talk_ms) try talker.finish();
                if (try talker.next(20)) |packet| {
                    const is_late = std.mem.indexOfScalar(u16, self.late, packet.sequence) != null;
                    on_air[count] = .{ .at_ms = now + 40 + if (is_late) self.late_ms else 0, .packet = packet.* };
                    arrived[count] = std.mem.indexOfScalar(u16, self.lost, packet.sequence) != null;
                    count += 1;
                    talker.sent();
                }
                if (talker.isDone()) from.endTurn();
            }
            for (on_air[0..count], arrived[0..count]) |*sent, *has_arrived| {
                if (has_arrived.* or sent.at_ms > now) continue;
                has_arrived.* = true;
                to.heard(&.{ .sender = 7, .packet = sent.packet });
            }
            if (self.leaves_speaker_ms) |change_ms| {
                to.listener.route.known_ms = 0;
                to.listener.route.has_headphones = now >= change_ms and self.then == .ears;
                to.listener.route.sink = if (now >= change_ms and self.then == .unknown) .unknown else .own;
            }
            to.listener.tick(20);
            if (to.listener.isPlaying()) heard_ms += 20 else if (from.talker == null and heard_ms > 0) break;
            if (self.pause_ms > 0) std.testing.io.sleep(.fromMilliseconds(self.pause_ms), .awake) catch {};
        }
        return .{ .packets = count, .heard_ms = heard_ms };
    }
};

fn setUpTrip(options: Sound.Options) void {
    for (&test_sounds) |*sound| sound.init(std.testing.io, options, .{ .io = std.testing.io, .rate = codec.rate, .choice = .off });
    test_sounds[0].openMicrophone();
}

test "a turn arrives as it was said, a packet later" {
    setUpTrip(.{ .kind = .imitation, .input = "tone:220" });
    const result = try (Trip{}).run(1);
    const listener = &test_sounds[1].listener;
    // 1.6 s are ten packets, all full, so the end is one without speech.
    try std.testing.expectEqual(11, result.packets);
    try std.testing.expectEqual(0, listener.lost + listener.late);
    try std.testing.expectEqual(10 * codec.packet_samples, listener.decoded);
    // The tone is at -9 dBFS, all the way.
    for (listener.loudness.peaks[0..8]) |peak| try std.testing.expect(peak > 11_000 and peak < 12_000);
    try std.testing.expectEqual(0, listener.loudness.peaks[8]);
    // The buffer before, and the player's rest after.
    try std.testing.expect(result.heard_ms >= 1600 + buffer_ms and result.heard_ms <= 1600 + buffer_ms + drain_ms + 40);
}

test "silence fills the last packet, and a turn without a sound sends nothing" {
    setUpTrip(.{ .kind = .imitation, .input = "tone:220" });
    // 200 ms: one packet and a quarter.
    try std.testing.expectEqual(2, (try (Trip{ .talk_ms = 200 }).run(1)).packets);
    try std.testing.expectEqual(2 * codec.packet_samples, test_sounds[1].listener.decoded);
    try test_sounds[0].startTurn(2);
    const talker = &test_sounds[0].talker.?;
    try talker.finish();
    try std.testing.expectEqual(null, try talker.next(20));
    try std.testing.expect(talker.isDone());
}

test "lost packets leave a gap of their length that fades, and are counted" {
    setUpTrip(.{ .kind = .imitation, .input = "tone:220" });
    _ = try (Trip{ .lost = &.{ 4, 5, 6 }, .talk_ms = 2000 }).run(1);
    const listener = &test_sounds[1].listener;
    try std.testing.expectEqual(3, listener.lost);
    // 13 packets: the gap and what follows keep their place.
    try std.testing.expectEqual(13 * codec.packet_samples, listener.decoded);
    // From 640 to 800 ms it fades, then silence until 1120 ms.
    try std.testing.expect(listener.loudness.peaks[3] > 11_000);
    try std.testing.expectEqual(0, listener.loudness.peaks[4]);
    try std.testing.expect(listener.loudness.peaks[5] > 11_000);
}

test "a packet that comes in time plays, also out of order, and one that comes too late doesn't" {
    setUpTrip(.{ .kind = .imitation, .input = "tone:220" });
    const listener = &test_sounds[1].listener;
    _ = try (Trip{ .late = &.{ 2, 3, 7 }, .late_ms = 140 }).run(1);
    try std.testing.expectEqual(0, listener.lost + listener.late);
    _ = try (Trip{ .late = &.{ 2, 3, 7 }, .late_ms = 400 }).run(2);
    try std.testing.expectEqual(3, listener.lost);
    try std.testing.expectEqual(3, listener.late);
}

test "a talker that stalls is heard to the end, a little later" {
    setUpTrip(.{ .kind = .imitation, .input = "tone:220" });
    const listener = &test_sounds[1].listener;
    // Everything after the first four packets comes half a second late.
    _ = try (Trip{ .late = &.{ 4, 5, 6, 7, 8, 9, 10 }, .late_ms = 500 }).run(1);
    try std.testing.expect(listener.lost + listener.late <= 1);
    try std.testing.expect(listener.loudness.peaks[3] > 11_000);
    try std.testing.expectEqual(0, listener.loudness.peaks[4]);
    for (listener.loudness.peaks[6..10]) |peak| try std.testing.expect(peak > 11_000);
}

test "a turn whose end is lost ends by itself, and nothing late starts it again" {
    setUpTrip(.{ .kind = .imitation, .input = "tone:220" });
    const listener = &test_sounds[1].listener;
    const result = try (Trip{ .lost = &.{ 9, 10 } }).run(1);
    try std.testing.expect(result.heard_ms <= 1600 + 2 * buffer_ms + links.voice_timeout_ms + drain_ms + codec.packet_ms);
    // What is missing at the end isn't lost as far as anyone knows.
    try std.testing.expectEqual(0, listener.lost);
    try listener.heard(&.{ .sender = 7, .packet = .{ .session = 1, .sequence = 8, .speech = @splat(0) } });
    try std.testing.expect(!listener.isPlaying());
    // Once the last packet was heard, nothing can come after it.
    _ = try (Trip{}).run(2);
    try listener.heard(&.{ .sender = 7, .packet = .{ .session = 2, .sequence = 11, .speech = @splat(0) } });
    try std.testing.expect(!listener.isPlaying());
}

test "a turn sounds again after a gap that was too long to wait for" {
    const listener = &test_sounds[1].listener;
    // 2.2 s and 0.9 s without a packet: the sound has stopped, or is about to.
    for ([_]u16{ 24, 16 }) |back| {
        setUpTrip(.{ .kind = .imitation, .input = "tone:220" });
        var lost: [14]u16 = undefined;
        for (&lost, 10..) |*sequence, number| sequence.* = @intCast(number);
        _ = try (Trip{ .lost = lost[0 .. back - 10], .talk_ms = 6400 }).run(1);
        errdefer std.debug.print("back at {d}: next {d}, late {d}\n", .{ back, listener.next, listener.late });
        try std.testing.expectEqual(0, listener.late);
        try std.testing.expectEqual((40 - @as(usize, back)) * codec.packet_samples, listener.decoded);
        try std.testing.expect(std.mem.max(u16, &listener.loudness.peaks) > 11_000);
    }
}

test "one turn plays at a time" {
    setUpTrip(.{ .kind = .imitation });
    const listener = &test_sounds[1].listener;
    const packet: VoicePacket = .{ .session = 1, .sequence = 0, .speech = @splat(0) };
    // Only the end of a turn was heard: there is nothing to play.
    try listener.heard(&.{ .sender = 7, .packet = .{ .session = 9, .sequence = 5, .last = true, .speech = null } });
    try std.testing.expect(!listener.isPlaying());
    try listener.heard(&.{ .sender = 7, .packet = packet });
    // Someone else talks into it.
    try listener.heard(&.{ .sender = 8, .packet = packet });
    try std.testing.expectEqual(7, listener.turn.?.sender);
    // The same peer starts anew: the end of its first turn was lost.
    try listener.heard(&.{ .sender = 7, .packet = .{ .session = 2, .sequence = 0, .speech = @splat(0) } });
    try std.testing.expectEqual(2, listener.turn.?.session);
    try std.testing.expectEqual(0, listener.next);
    // I talk: the speaker is quiet at once.
    try test_sounds[1].startTurn(1);
    try std.testing.expect(!listener.isPlaying());
    test_sounds[1].close();
}

test "a packet waits for a clear channel until the next one is made" {
    setUpTrip(.{ .kind = .imitation, .input = "tone:220" });
    const sound = &test_sounds[0];
    try sound.startTurn(1);
    const talker = &sound.talker.?;
    try sound.record(160, true);
    try std.testing.expectEqual(0, (try talker.next(20)).?.sequence);
    try sound.record(100, true);
    try std.testing.expectEqual(0, (try talker.next(20)).?.sequence);
    try sound.record(60, true);
    try std.testing.expectEqual(1, (try talker.next(20)).?.sequence);
    try std.testing.expectEqual(1, talker.lost);
    // Space comes up between two packets: the one that waits is the last.
    try talker.finish();
    try std.testing.expect((try talker.next(20)).?.last);
    // The channel never clears, so the turn gives up.
    for (0..finish_ms / 20) |_| _ = try talker.next(20);
    try std.testing.expect(talker.isDone());
}

test "what waits for a slow player is dropped when the sound leaves the speaker" {
    if (builtin.os.tag == .windows) return error.SkipZigTest;
    const io = std.testing.io;
    var directory = std.testing.tmpDir(.{});
    defer directory.cleanup();
    var path_buffer: [std.fs.max_path_bytes]u8 = undefined;
    const folder = path_buffer[0..try directory.dir.realPath(io, &path_buffer)];
    // The first player takes nothing. One that comes after it writes down what it gets.
    const script = "cd \"$0\"; if [ -e first ]; then echo >>second; exec cat >>heard; fi; : >first; exec sleep 60";
    for ([_]?u32{ null, 900, 900 }, [_]kit.audio_route.Place{ .speaker, .unknown, .ears }) |change_ms, then| {
        setUpTrip(.{ .kind = .imitation, .input = "tone:220" });
        const listener = &test_sounds[1].listener;
        listener.output.choice = .{ .player = .pacat };
        listener.output.stand_in = &.{ "sh", "-c", script, folder };
        _ = try (Trip{ .pause_ms = 3, .leaves_speaker_ms = change_ms orelse 100_000, .then = then }).run(1);
        listener.stop();
        try std.testing.expectEqual(10 * codec.packet_samples, listener.decoded);
        var peak: u16 = 0;
        var bytes: [40_000]u8 = undefined;
        const heard = directory.dir.readFile(io, "heard", &bytes) catch "";
        for (0..heard.len / 2) |index| peak = @max(peak, @abs(std.mem.readInt(i16, heard[2 * index ..][0..2], .little)));
        errdefer std.debug.print("{?d} ms, {t}: {d} bytes, peak {d}\n", .{ change_ms, then, heard.len, peak });
        if (change_ms == null) {
            // On the speaker nothing is dropped, however slow the player is.
            try std.testing.expectError(error.FileNotFound, directory.dir.access(io, "second", .{}));
        } else {
            // The rest arrives, as quiet as for headphones: -9 dBFS at most.
            try std.testing.expect(peak > 1000 and peak < 11_700);
            // The turn with its silence is 1.8 s long, and 0.9 s of it were over.
            try std.testing.expect(heard.len > 5 * 2 * codec.packet_samples and heard.len < 8 * 2 * codec.packet_samples);
            // One restart is enough.
            var count_buffer: [8]u8 = undefined;
            try std.testing.expectEqualStrings("\n", try directory.dir.readFile(io, "second", &count_buffer));
            for ([_][]const u8{ "second", "heard" }) |name| try directory.dir.deleteFile(io, name);
        }
        try directory.dir.deleteFile(io, "first");
    }
}

test "what is missing for voice is said" {
    setUpTrip(.{ .path = "/no/such/folder", .input = "tone:220" });
    const sound = &test_sounds[0];
    try std.testing.expectEqualStrings("sudo apt install codec2", sound.problem().?.detail);
    // Without the codec there is no use for the microphone.
    try std.testing.expectEqual(null, sound.microphone);
    sound.heard(&.{ .sender = 7, .packet = .{ .session = 1, .sequence = 0, .speech = @splat(0) } });
    try std.testing.expect(!sound.listener.isPlaying());
    setUpTrip(.{ .kind = .imitation, .input = "/no/such/file.wav" });
    try std.testing.expectEqualStrings("There is no microphone.", sound.problem().?.title);
}

test "with the real codec a turn sounds, and a gap doesn't break it" {
    if (builtin.os.tag == .windows) return error.SkipZigTest;
    var environment = try std.testing.environ.createMap(std.testing.allocator);
    defer environment.deinit();
    // The codec is for voices: it makes a pure tone nearly silent. A hum has overtones, as a voice.
    const io = std.testing.io;
    var directory = std.testing.tmpDir(.{});
    defer directory.cleanup();
    var path_buffer: [1024]u8 = undefined;
    const folder = path_buffer[0..try directory.dir.realPath(io, &path_buffer)];
    var name_buffer: [1100]u8 = undefined;
    const name = try std.fmt.bufPrint(&name_buffer, "{s}/hum.wav", .{folder});
    var hum: [codec.rate]i16 = undefined;
    for (&hum, 0..) |*sample, index| {
        var value: f32 = 0;
        for (1..20) |overtone| value += @sin(2 * std.math.pi * 125 * @as(f32, @floatFromInt(overtone * index)) / codec.rate) / @as(f32, @floatFromInt(overtone));
        sample.* = @intFromFloat(value * 6000);
    }
    try kit.wav.writeFile(io, name, codec.rate, &hum);
    setUpTrip(.{ .path = environment.get("PATH") orelse "", .input = name });
    defer for (&test_sounds) |*sound| sound.close();
    // The package codec2 isn't everywhere.
    if (!test_sounds[0].has_codec) return error.SkipZigTest;
    const listener = &test_sounds[1].listener;
    const result = try (Trip{ .kind = .programs, .pause_ms = 5, .lost = &.{3} }).run(1);
    // The end is a packet of its own only if the tenth was already on its way.
    try std.testing.expect(result.packets == 10 or result.packets == 11);
    try std.testing.expectEqual(1, listener.lost);
    try std.testing.expectEqual(10 * codec.packet_samples, listener.decoded);
    // About as loud as it went in.
    for (listener.loudness.peaks[1..3]) |peak| try std.testing.expect(peak > 4000 and peak < 30_000);
}
