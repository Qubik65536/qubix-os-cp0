//! Sound in and out, through the programs each system has, so that the kit needs no audio
//! library: signed 16-bit samples at a rate the app chooses, mono in and mono or stereo out.
//!
//! In: parec (pulseaudio-utils) on Linux writes the microphone's samples to its standard output.
//! It records through PipeWire or PulseAudio, which know which card has the microphone; ALSA's
//! default on the CardputerZero is the HDMI card, which has none. Without parec, or when
//! QUBIX_AUDIO_DEVICE names an ALSA device, arecord (alsa-utils) records. QUBIX_AUDIO_IN
//! replaces the microphone, for the emulator and tests:
//!
//!     QUBIX_AUDIO_IN=sample.wav         a 16-bit PCM file, played in a loop
//!     QUBIX_AUDIO_IN=tone:440           a sine at 440 Hz and -9 dBFS
//!     QUBIX_AUDIO_IN=tone:440:clip      the same sine, too loud: its peaks are cut flat
//!     QUBIX_AUDIO_IN=tone:220:bursts    on for 1.5 s, off for 1.5 s, like short sentences
//!     QUBIX_AUDIO_IN=silence
//!     QUBIX_AUDIO_IN=none               no microphone, as in the emulator without QUBIX_HARDWARE=real
//!
//! Out: a player program. pacat on Linux, as on the device, or else aplay, and sox's play read
//! samples on their standard input as the app makes them; afplay on macOS reads only files, so
//! the app writes a clip. An app whose sound is too long for a clip, such as Music, sets
//! `stream_only`, and ffmpeg then plays on macOS. QUBIX_AUDIO_OUT=pacat, aplay, play, ffmpeg or
//! afplay chooses one, and none or off chooses silence on purpose, for tests. Without a player,
//! sound is silent and `problem` says why.
//!
//! Which microphone and which output: audio_choice.zig has the choices of the user, and `From` and `Output.picked` bring them here.
//! parec and pacat get the device with --device. The two microphones of the sound chip are one device, and a `LineKeeper` keeps the
//! right one on, as the driver changes to that of a plug which may have none.
//!
//! What was tried on a CardputerZero is in docs/3-changing-qubix-os/5-hardware.md.

const builtin = @import("builtin");
const std = @import("std");
const audio_choice = @import("audio_choice.zig");
const audio_devices = @import("audio_devices.zig");
const Command = @import("command.zig").Command;
const hardware = @import("hardware.zig");
const paths = @import("paths.zig");
const settings = @import("settings.zig");
const wav = @import("wav.zig");

const Map = std.process.Environ.Map;

/// The level of a generated tone: -9 dBFS.
const tone_amplitude = 0.355;

/// A generated signal.
pub const Tone = struct {
    frequency: f64 = 440,
    /// 0 is silence. Above 1 the peaks are cut at full scale.
    amplitude: f64 = tone_amplitude,
    bursts: bool = false,
    /// Samples made so far: the phase and the burst come from it.
    made: u64 = 0,

    pub fn next(self: *Tone, rate: u32) i16 {
        const seconds = @as(f64, @floatFromInt(self.made)) / @as(f64, @floatFromInt(rate));
        self.made += 1;
        if (self.bursts and @mod(seconds, 3.0) >= 1.5) return 0;
        const value = std.math.clamp(self.amplitude * @sin(2 * std.math.pi * self.frequency * seconds), -1.0, 1.0);
        return @intFromFloat(@round(value * 32767));
    }
};

/// A WAV file in memory, played at the input's rate.
pub const Replay = struct {
    bytes: []const u8,
    info: wav.Info,
    /// In frames of the file. Between two frames, the sample is interpolated.
    position: f64 = 0,

    fn next(self: *Replay, rate: u32) i16 {
        const frames = self.info.frames();
        if (frames == 0) return 0;
        const at: usize = @intFromFloat(@floor(self.position));
        const part = self.position - @floor(self.position);
        const first: f64 = @floatFromInt(self.info.sample(self.bytes, at));
        const second: f64 = @floatFromInt(self.info.sample(self.bytes, (at + 1) % frames));
        const step = @as(f64, @floatFromInt(self.info.rate)) / @as(f64, @floatFromInt(rate));
        // Played in a loop. One step can pass a file of a few frames several times.
        self.position = @mod(self.position + step, @as(f64, @floatFromInt(frames)));
        return @intFromFloat(@round(first + (second - first) * part));
    }
};

/// The program that records, running.
pub const Device = struct {
    command: Command,
    /// The first byte of a sample whose second byte has not come yet.
    odd: ?u8 = null,
    /// Null where the microphone isn't ours to choose, as with QUBIX_AUDIO_DEVICE.
    line: ?audio_devices.LineKeeper = null,
};

/// Which microphone an input records from.
pub const From = struct {
    /// QUBIX_AUDIO_DEVICE: an ALSA device. Nothing else is chosen then.
    alsa_device: ?[]const u8 = null,
    picked: audio_choice.Picked = .{},
};

/// What the user has chosen for the sound of an app, or for an app without choices of its own. The file is read anew for each
/// sound, as Settings can have changed it meanwhile.
pub const Choices = struct {
    io: std.Io,
    /// The settings file. Null gives what the system does by itself.
    path: ?[]const u8 = null,
    app: ?settings.AudioApp = null,

    /// The path goes into the buffer, which has to stay.
    pub fn init(app: ?settings.AudioApp, io: std.Io, environment: *const Map, path_buffer: []u8) Choices {
        return .{ .io = io, .path = settings.path(environment, path_buffer), .app = app };
    }

    pub fn picked(self: *const Choices, side: audio_choice.Side) audio_choice.Picked {
        return settings.load(self.io, self.path orelse return .{}).audio(self.app, side);
    }
};

pub const Source = union(enum) {
    none,
    tone: Tone,
    replay: Replay,
    device: Device,
};

/// What QUBIX_AUDIO_IN asks for.
pub const Spec = union(enum) {
    tone: Tone,
    file: []const u8,
};

/// Reads the value of QUBIX_AUDIO_IN. Anything that is not a tone is a file name.
pub fn parseSpec(text: []const u8) Spec {
    if (std.mem.eql(u8, text, "silence")) return .{ .tone = .{ .amplitude = 0 } };
    if (!std.mem.startsWith(u8, text, "tone:")) return .{ .file = text };
    var parts = std.mem.splitScalar(u8, text["tone:".len..], ':');
    var tone: Tone = .{};
    tone.frequency = std.fmt.parseFloat(f64, parts.first()) catch return .{ .file = text };
    while (parts.next()) |option| {
        if (std.mem.eql(u8, option, "clip")) tone.amplitude = 2.5;
        if (std.mem.eql(u8, option, "bursts")) tone.bursts = true;
    }
    return .{ .tone = tone };
}

/// The value of an input that has no microphone.
const no_input = "none";

/// What an app listens to, for openSpec: the sample that QUBIX_AUDIO_IN names, or null for the
/// microphone. The emulator, a lesson and a test without a sample get no microphone.
pub fn inputSpec(environment: *const Map) ?[]const u8 {
    return environment.get("QUBIX_AUDIO_IN") orelse if (hardware.mayUse(environment)) null else no_input;
}

pub const Input = struct {
    io: std.Io,
    /// Samples a second, whatever the source: a file is resampled to it.
    rate: u32,
    source: Source = .none,
    /// Why there are no samples, for the screen. Null while they flow.
    problem: ?[]const u8 = null,
    /// Milliseconds times the rate that have not yet made a whole sample.
    remainder: u64 = 0,

    /// Opens what QUBIX_AUDIO_IN asks for, else the microphone. `file_buffer` holds a WAV file
    /// to play, and must live as long as the input.
    pub fn open(io: std.Io, environment: *const Map, rate: u32, file_buffer: []u8) Input {
        return openFor(null, io, environment, rate, file_buffer);
    }

    /// The same for an app that has a microphone of its own in settings.conf.
    pub fn openFor(app: ?settings.AudioApp, io: std.Io, environment: *const Map, rate: u32, file_buffer: []u8) Input {
        var path_buffer: [std.Io.Dir.max_path_bytes]u8 = undefined;
        const choices: Choices = .init(app, io, environment, &path_buffer);
        return openFrom(io, inputSpec(environment), .{ .alsa_device = environment.get("QUBIX_AUDIO_DEVICE"), .picked = choices.picked(.input) }, rate, file_buffer);
    }

    /// Stops the device. Generated samples simply end.
    pub fn close(self: *Input) void {
        if (self.source == .device) {
            self.source.device.command.stop();
            if (self.source.device.line) |*line| line.end();
        }
        self.source = .none;
    }

    /// Reads from the device what it has sent, without waiting for more.
    fn readDevice(self: *Input, device: *Device, out: []i16) usize {
        var bytes: [8192]u8 = undefined;
        var count: usize = 0;
        while (count < out.len) {
            const room = @min(bytes.len - 1, (out.len - count) * 2);
            var start: usize = 0;
            if (device.odd) |byte| {
                bytes[0] = byte;
                start = 1;
                device.odd = null;
            }
            const got = device.command.read(bytes[start..room]) catch {
                // The program has ended: the device is busy or gone.
                self.problem = "The microphone stopped.";
                self.close();
                break;
            };
            if (got == 0) {
                if (start == 1) device.odd = bytes[0];
                break;
            }
            const filled = start + got;
            const whole = filled / 2;
            for (0..whole) |index| out[count + index] = std.mem.readInt(i16, bytes[index * 2 ..][0..2], .little);
            count += whole;
            if (filled % 2 == 1) device.odd = bytes[filled - 1];
        }
        return count;
    }

    /// The samples that arrived in the last elapsed_ms milliseconds, at most out.len. A
    /// file or a tone makes them as time passes; the device has sent them already.
    pub fn read(self: *Input, elapsed_ms: u32, out: []i16) usize {
        if (self.source == .device) {
            if (self.source.device.line) |*line| line.tick(elapsed_ms);
            return self.readDevice(&self.source.device, out);
        }
        const due = @as(u64, elapsed_ms) * self.rate + self.remainder;
        self.remainder = due % 1000;
        const count: usize = @intCast(@min(due / 1000, out.len));
        switch (self.source) {
            .none, .device => return 0,
            .tone => |*tone| for (out[0..count]) |*value| {
                value.* = tone.next(self.rate);
            },
            .replay => |*replay| for (out[0..count]) |*value| {
                value.* = replay.next(self.rate);
            },
        }
        return count;
    }
};

/// The delay asked of PipeWire, in milliseconds: small, so that the sound follows the screen. A recorder brings its samples in
/// pieces of this length.
pub const latency_ms = 50;
const latency_option = std.fmt.comptimePrint("--latency-msec={d}", .{latency_ms});
/// Without it arecord takes pieces of a quarter of its buffer, up to 125 ms.
const period_option = std.fmt.comptimePrint("--period-time={d}", .{latency_ms * 1000});

const Recorder = enum { parec, arecord };

/// The programs to try for the microphone, in order. Only arecord takes the name of an ALSA
/// device.
fn recorders(alsa_device: ?[]const u8) []const Recorder {
    return if (alsa_device == null) &.{ .parec, .arecord } else &.{.arecord};
}

/// The option that names a device for pacat and parec.
fn deviceOption(buffer: *[140]u8, name: []const u8) []const u8 {
    return std.fmt.bufPrint(buffer, "--device={s}", .{name}) catch unreachable; // no name is longer than 128 bytes
}

/// Starts a program that writes raw mono samples at the rate to its standard output.
fn startRecorder(io: std.Io, recorder: Recorder, rate: u32, from: *const From) !Command {
    var buffer: [24]u8 = undefined;
    var device_buffer: [140]u8 = undefined;
    switch (recorder) {
        .parec => {
            const argv = [_][]const u8{ "parec", "--raw", "--format=s16le", "--channels=1", std.fmt.bufPrint(&buffer, "--rate={d}", .{rate}) catch unreachable, latency_option };
            const name = from.picked.target(.input) orelse return .start(io, &argv, .{});
            return .start(io, &(argv ++ [_][]const u8{deviceOption(&device_buffer, name)}), .{});
        },
        .arecord => return .start(io, &.{
            "arecord", "-q",                                                        "-t", "raw",                             "-f",          "S16_LE", "-c", "1",
            "-r",      std.fmt.bufPrint(&buffer, "{d}", .{rate}) catch unreachable, "-D", from.alsa_device orelse "default", period_option,
        }, .{}),
    }
}

/// Opens the microphone with the first program that is there.
fn openDevice(io: std.Io, rate: u32, from: *const From) !Device {
    var problem: anyerror = error.FileNotFound;
    for (recorders(from.alsa_device)) |recorder| {
        var device: Device = .{ .command = startRecorder(io, recorder, rate, from) catch |err| {
            if (err != error.FileNotFound) problem = err;
            continue;
        } };
        if (from.alsa_device == null) {
            // The first samples are a click and some more that apps leave out, so nobody waits for this.
            device.line = .{ .io = io, .picked = from.picked };
            device.line.?.begin();
        }
        return device;
    }
    return problem;
}

/// Opens an input from what inputSpec says: a sample, or the microphone for null.
pub fn openSpec(io: std.Io, spec_text: ?[]const u8, device_name: ?[]const u8, rate: u32, file_buffer: []u8) Input {
    return openFrom(io, spec_text, .{ .alsa_device = device_name }, rate, file_buffer);
}

/// The same, with the microphone that the user has chosen.
pub fn openFrom(io: std.Io, spec_text: ?[]const u8, from: From, rate: u32, file_buffer: []u8) Input {
    var input: Input = .{ .io = io, .rate = rate };
    const text = spec_text orelse {
        if (builtin.os.tag != .linux) {
            input.problem = "There is no microphone.";
            return input;
        }
        input.source = .{ .device = openDevice(io, rate, &from) catch |err| {
            input.problem = if (err == error.FileNotFound) "Install pulseaudio-utils to record." else "Can't start the recorder.";
            return input;
        } };
        return input;
    };
    if (std.mem.eql(u8, text, no_input)) {
        input.problem = "The emulator uses no microphone.";
        return input;
    }
    switch (parseSpec(text)) {
        .tone => |tone| input.source = .{ .tone = tone },
        .file => |path| {
            const bytes = paths.readFile(io, .cwd(), path, file_buffer) catch {
                input.problem = "Can't read the QUBIX_AUDIO_IN file.";
                return input;
            };
            const info = wav.parse(bytes, bytes.len) catch {
                input.problem = "QUBIX_AUDIO_IN is no 16-bit WAV file.";
                return input;
            };
            input.source = .{ .replay = .{ .bytes = bytes, .info = info } };
        },
    }
    return input;
}

pub const Player = enum { pacat, aplay, play, afplay, ffmpeg };

/// The players of a system, in the order to try them. pacat plays where PipeWire plays, such as
/// the speaker or the headphones, at its volume; aplay plays on ALSA's default card, which on
/// the CardputerZero is HDMI.
fn systemPlayers(os: std.Target.Os.Tag, stream_only: bool) []const Player {
    return switch (os) {
        .linux => &.{ .pacat, .aplay },
        .macos => if (stream_only) &.{ .play, .ffmpeg } else &.{ .play, .afplay },
        else => &.{},
    };
}

/// What QUBIX_AUDIO_OUT asks for.
pub const Choice = union(enum) {
    /// The player of the system: pacat or else aplay on Linux, play or else afplay on macOS.
    auto,
    /// No sound, on purpose.
    off,
    player: Player,

    /// "none" and "off" are silence. A name that is no player means the system's.
    pub fn parse(text: ?[]const u8) Choice {
        const name = text orelse return .auto;
        if (std.mem.eql(u8, name, "off") or std.mem.eql(u8, name, "none")) return .off;
        return .{ .player = std.meta.stringToEnum(Player, name) orelse return .auto };
    }
};

/// How samples reach the speaker.
pub const Kind = enum {
    /// No player: the app need not make samples.
    none,
    /// Sound off on purpose: the app makes samples as it would, and they are thrown away.
    discard,
    /// `write` hands samples to a player as they are made.
    stream,
    /// The player reads only files: `playClip` writes one and plays it.
    clip,
};

/// A file with sound for a player that reads only files. Its name is new, and only this user can read it, so that no
/// other file and no other copy of the app is in its way.
pub const Clip = struct {
    path_buffer: [std.Io.Dir.max_path_bytes]u8 = undefined,
    path_length: usize = 0,

    /// Where the file is, or nothing when there is none.
    pub fn path(self: *const Clip) []const u8 {
        return self.path_buffer[0..self.path_length];
    }

    /// Makes the empty file in a folder, instead of the one before. The caller closes it, and `remove` deletes it.
    pub fn create(self: *Clip, io: std.Io, folder: []const u8) !std.Io.File {
        self.remove(io);
        while (true) {
            var number: u64 = undefined;
            io.random(std.mem.asBytes(&number));
            const name = try std.fmt.bufPrint(&self.path_buffer, "{s}/.qubix-clip-{x:0>16}.wav", .{ if (folder.len > 0) folder else ".", number });
            const file = std.Io.Dir.cwd().createFile(io, name, .{
                .read = true,
                .exclusive = true,
                .permissions = if (@hasDecl(std.Io.File.Permissions, "fromMode")) .fromMode(0o600) else .default_file,
            }) catch |err| if (err == error.PathAlreadyExists) continue else return err;
            self.path_length = name.len;
            return file;
        }
    }

    /// Deletes the file. Doing it twice is harmless.
    pub fn remove(self: *Clip, io: std.Io) void {
        if (self.path_length == 0) return;
        std.Io.Dir.cwd().deleteFile(io, self.path()) catch |err| std.log.info("can't delete {s}: {t}", .{ self.path(), err });
        self.path_length = 0;
    }
};

/// The buffer that aplay keeps, in microseconds: small, so that the sound follows the screen.
const aplay_buffer_us = 50_000;

pub const Output = struct {
    io: std.Io,
    /// Samples a second.
    rate: u32,
    /// 1, or 2 for stereo: then samples go left, right, left, right.
    channels: u8 = 1,
    /// The app makes no clips, so a player that reads only files is no use.
    stream_only: bool = false,
    choice: Choice = .auto,
    /// Where pacat plays. An app with a choice of its own sets it before each `open`. The others follow PipeWire's default.
    picked: audio_choice.Picked = .{},
    /// The tests play samples to a program of their own.
    stand_in: ?[]const []const u8 = null,
    /// The folder for the clips, for a player that reads only files.
    clip_folder: []const u8 = "",
    /// The clip that plays.
    clip: Clip = .{},
    running: ?Player = null,
    command: ?Command = null,
    /// Why there is no sound, for the screen.
    problem: ?[]const u8 = null,

    /// An output that QUBIX_AUDIO_OUT chooses. `open` or `playFile` starts the player.
    pub fn init(io: std.Io, environment: *const Map, rate: u32, clip_folder: []const u8) Output {
        return .{ .io = io, .rate = rate, .choice = .parse(environment.get("QUBIX_AUDIO_OUT")), .clip_folder = clip_folder };
    }

    pub fn kind(self: *const Output) Kind {
        if (self.choice == .off) return .discard;
        const player = self.running orelse return .none;
        return if (player == .afplay) .clip else .stream;
    }

    /// How long a sample takes from here to the speaker: the player's buffer and its start.
    /// Estimates, to check on the device.
    pub fn latencyMs(self: *const Output) u32 {
        const player = self.running orelse return 0;
        return switch (player) {
            .pacat, .aplay => 60,
            .play => 50,
            .afplay => 80,
            .ffmpeg => 250,
        };
    }

    /// The players to try, in order.
    fn candidates(self: *const Output) []const Player {
        return switch (self.choice) {
            .off => &.{},
            .player => |player| switch (player) {
                .pacat => &.{.pacat},
                .aplay => &.{.aplay},
                .play => &.{.play},
                .afplay => &.{.afplay},
                .ffmpeg => &.{.ffmpeg},
            },
            .auto => systemPlayers(builtin.os.tag, self.stream_only),
        };
    }

    /// Starts a player: on the samples of its standard input, or on a file.
    fn start(self: *Output, player: Player, file: ?[]const u8) !Command {
        if (self.stand_in) |argv| return .start(self.io, argv, .{ .input = true, .output = false });
        var device_buffer: [140]u8 = undefined;
        const device: ?[]const u8 = if (self.picked.target(.output)) |name| deviceOption(&device_buffer, name) else null;
        // First, as afplay plays files and has no command for a stream.
        if (file) |path| {
            const argv: []const []const u8 = switch (player) {
                .pacat => if (device) |option| &.{ "paplay", option, path } else &.{ "paplay", path },
                .aplay => &.{ "aplay", "-q", path },
                .play => &.{ "play", "-q", path },
                .afplay => &.{ "afplay", path },
                .ffmpeg => &.{ "ffmpeg", "-nostdin", "-loglevel", "error", "-i", path, "-f", "audiotoolbox", "-" },
            };
            return .start(self.io, argv, .{ .output = false });
        }
        var rate_buffer: [16]u8 = undefined;
        const rate = std.fmt.bufPrint(&rate_buffer, "{d}", .{self.rate}) catch unreachable;
        var rate_option_buffer: [24]u8 = undefined;
        const rate_option = std.fmt.bufPrint(&rate_option_buffer, "--rate={d}", .{self.rate}) catch unreachable;
        var channels_buffer: [4]u8 = undefined;
        const channels = std.fmt.bufPrint(&channels_buffer, "{d}", .{self.channels}) catch unreachable;
        var channels_option_buffer: [16]u8 = undefined;
        const channels_option = std.fmt.bufPrint(&channels_option_buffer, "--channels={d}", .{self.channels}) catch unreachable;
        const buffer_option = std.fmt.comptimePrint("--buffer-time={d}", .{aplay_buffer_us});
        const argv: []const []const u8 = switch (player) {
            .pacat => if (device) |option|
                &.{ "pacat", "--playback", "--raw", "--format=s16le", channels_option, rate_option, latency_option, option }
            else
                &.{ "pacat", "--playback", "--raw", "--format=s16le", channels_option, rate_option, latency_option },
            .aplay => &.{ "aplay", "-q", "-t", "raw", "-f", "S16_LE", "-r", rate, "-c", channels, buffer_option, "-" },
            .play => &.{ "play", "-q", "--buffer", "2048", "-t", "raw", "-r", rate, "-e", "signed-integer", "-b", "16", "-c", channels, "-L", "-" },
            // The smallest probe, so that it starts with the first samples.
            .ffmpeg => &.{ "ffmpeg", "-loglevel", "error", "-probesize", "32", "-analyzeduration", "0", "-f", "s16le", "-ar", rate, "-ac", channels, "-i", "-", "-f", "audiotoolbox", "-" },
            .afplay => return error.NoStream,
        };
        return .start(self.io, argv, .{ .input = true, .output = false });
    }

    fn fail(self: *Output, problem: []const u8) void {
        self.stop();
        self.running = null;
        self.problem = problem;
    }

    /// Ends what is playing, at once, and deletes its clip.
    pub fn stop(self: *Output) void {
        if (self.command) |*command| command.stop();
        self.command = null;
        self.clip.remove(self.io);
    }

    /// Finds a player for samples made as they play. A streaming one starts now; afplay
    /// starts with each clip.
    pub fn open(self: *Output) void {
        self.close();
        self.problem = if (self.choice == .off) "The sound is off." else null;
        for (self.candidates()) |player| {
            if (player == .afplay) {
                self.running = .afplay;
                return;
            }
            self.command = self.start(player, null) catch |err| {
                std.log.info("can't start {t}: {t}", .{ player, err });
                continue;
            };
            self.running = player;
            return;
        }
        if (self.choice != .off) {
            std.log.info("no audio player: sound goes through pacat or aplay on Linux, and play (sox) or afplay on macOS", .{});
            self.problem = "There is no audio player.";
        }
    }

    /// Hands samples to a streaming player. This waits while its pipe is full, for as long as the player
    /// doesn't read. An app asks `command.room()` first, and gives at most 256 samples after each answer.
    pub fn write(self: *Output, samples: []const i16) void {
        const command = if (self.command) |*running| running else return;
        var bytes: [4096]u8 = undefined;
        var at: usize = 0;
        while (at < samples.len) {
            const piece = samples[at..@min(samples.len, at + bytes.len / 2)];
            command.write(wav.encode(piece, &bytes)) catch |err| {
                std.log.info("the audio player stopped: {t}", .{err});
                return self.fail("The audio player stopped.");
            };
            at += piece.len;
        }
    }

    fn writeClip(self: *Output, samples: []const i16) !void {
        const file = try self.clip.create(self.io, self.clip_folder);
        defer file.close(self.io);
        try wav.writeTo(self.io, file, self.rate, samples);
    }

    /// Writes samples to a clip and plays it with afplay, instead of the last one.
    pub fn playClip(self: *Output, samples: []const i16) void {
        self.stop();
        self.writeClip(samples) catch |err| {
            std.log.info("can't write a clip in {s}: {t}", .{ self.clip_folder, err });
            return self.fail("The clip can't be saved.");
        };
        self.command = self.start(.afplay, self.clip.path()) catch |err| {
            std.log.info("can't start afplay: {t}", .{err});
            return self.fail("There is no audio player.");
        };
    }

    /// Plays a WAV file with the first player that starts, instead of what plays. Returns
    /// false when there is none, or sound is off: the app then goes on in silence.
    pub fn playFile(self: *Output, path: []const u8) bool {
        self.stop();
        if (self.choice == .off) return false;
        for (self.candidates()) |player| {
            self.command = self.start(player, path) catch continue;
            self.running = player;
            self.problem = null;
            return true;
        }
        self.problem = "There is no audio player.";
        return false;
    }

    /// Stops the sound and lets go of the player.
    pub fn close(self: *Output) void {
        self.stop();
        self.running = null;
    }
};

test "tones are parsed, and anything else is a file" {
    try std.testing.expectEqual(446, parseSpec("tone:446").tone.frequency);
    const clipped = parseSpec("tone:440:clip").tone;
    try std.testing.expect(clipped.amplitude > 1);
    try std.testing.expect(parseSpec("tone:220:bursts").tone.bursts);
    try std.testing.expectEqual(0, parseSpec("silence").tone.amplitude);
    try std.testing.expectEqualStrings("tone:abc", parseSpec("tone:abc").file);
    try std.testing.expectEqualStrings("notes.wav", parseSpec("notes.wav").file);
}

test "time makes as many samples as the rate says" {
    var input: Input = .{ .io = std.testing.io, .rate = 16000, .source = .{ .tone = .{} } };
    var out: [4000]i16 = undefined;
    var total: usize = 0;
    // 33 ms each time: the parts of a sample add up.
    for (0..30) |_| total += input.read(33, &out);
    try std.testing.expectEqual(990 * 16, total);
    try std.testing.expectEqual(0, input.read(0, &out));
    // A buffer too small takes what fits.
    try std.testing.expectEqual(4000, input.read(1000, &out));
}

test "a clipped tone stays at full scale, and silence is zero" {
    var input: Input = .{ .io = std.testing.io, .rate = 48000, .source = .{ .tone = parseSpec("tone:440:clip").tone } };
    var out: [480]i16 = undefined;
    _ = input.read(10, &out);
    try std.testing.expectEqual(32767, std.mem.max(i16, &out));
    try std.testing.expectEqual(-32767, std.mem.min(i16, &out));
    input.source = .{ .tone = parseSpec("silence").tone };
    _ = input.read(10, &out);
    try std.testing.expectEqual(0, std.mem.max(i16, &out));
}

test "a file is resampled to the input's rate and loops" {
    // 8 frames at 8 kHz: a ramp.
    var file: [wav.header_size + 16]u8 = undefined;
    file[0..wav.header_size].* = wav.header(8000, 16);
    _ = wav.encode(&.{ 0, 100, 200, 300, 400, 500, 600, 700 }, file[wav.header_size..]);
    var input: Input = .{ .io = std.testing.io, .rate = 16000, .source = .{ .replay = .{ .bytes = &file, .info = try wav.parse(&file, file.len) } } };
    var out: [16]i16 = undefined;
    try std.testing.expectEqual(16, input.read(1, &out));
    try std.testing.expectEqualSlices(i16, &.{ 0, 50, 100, 150, 200, 250, 300, 350, 400, 450, 500, 550, 600, 650, 700, 350 }, &out);
}

test "a file that is shorter than one step loops, and one without samples is silent" {
    const samples = [_]i16{ 100, 200, 300, 400, 500, 600, 700 };
    var out: [192]i16 = undefined;
    // A step is 3 frames, 2 frames, 6 of them, 2.75625 of them, and a quarter of one.
    for ([_][2]u32{ .{ 48000, 16000 }, .{ 96000, 48000 }, .{ 96000, 16000 }, .{ 44100, 16000 }, .{ 4000, 16000 } }) |rates| {
        for (0..samples.len + 1) |frames| {
            var file: [wav.header_size + 2 * samples.len]u8 = undefined;
            file[0..wav.header_size].* = wav.header(rates[0], @intCast(2 * frames));
            const size = wav.header_size + wav.encode(samples[0..frames], file[wav.header_size..]).len;
            var input: Input = .{ .io = std.testing.io, .rate = rates[1], .source = .{ .replay = .{ .bytes = file[0..size], .info = try wav.parse(file[0..size], size) } } };
            const count = input.read(4, &out);
            try std.testing.expectEqual(rates[1] / 250, count);
            for (out[0..count], 0..) |value, index| {
                if (frames == 0) {
                    try std.testing.expectEqual(0, value);
                    continue;
                }
                // The same place, counted from the start without any loop.
                const place = index * rates[0];
                const at = place / rates[1] % frames;
                const part = @as(f64, @floatFromInt(place % rates[1])) / @as(f64, @floatFromInt(rates[1]));
                const first: f64 = @floatFromInt(samples[at]);
                const second: f64 = @floatFromInt(samples[(at + 1) % frames]);
                try std.testing.expectApproxEqAbs(first + (second - first) * part, @as(f64, @floatFromInt(value)), 0.51);
            }
        }
    }
}

test "the emulator starts no program for the microphone, unless it may use the hardware" {
    var environment: Map = .init(std.testing.allocator);
    defer environment.deinit();
    try std.testing.expectEqual(null, inputSpec(&environment));
    var buffer: [64]u8 = undefined;
    for ([_][2][]const u8{ .{ "QUBIX_FRAMEBUFFER", "frame" }, .{ "QUBIX_HARDWARE", "none" }, .{ "QUBIX_HARDWARE", "reel" } }) |variable| {
        try environment.put(variable[0], variable[1]);
        const input: Input = .open(std.testing.io, &environment, 16000, &buffer);
        try std.testing.expectEqual(Source.none, input.source);
        try std.testing.expectEqualStrings("The emulator uses no microphone.", input.problem.?);
    }
    // A sample is no hardware.
    try environment.put("QUBIX_AUDIO_IN", "tone:440");
    try std.testing.expectEqualStrings("tone:440", inputSpec(&environment).?);
    _ = environment.swapRemove("QUBIX_AUDIO_IN");
    try environment.put("QUBIX_HARDWARE", "real");
    try std.testing.expectEqual(null, inputSpec(&environment));
}

test "a missing file is a problem, not a crash" {
    var buffer: [64]u8 = undefined;
    const input = openSpec(std.testing.io, "/no/such/file.wav", null, 16000, &buffer);
    try std.testing.expect(input.problem != null);
    try std.testing.expectEqual(Source.none, input.source);
}

test "a pipe is no recording, and holds nothing up" {
    var directory = std.testing.tmpDir(.{});
    defer directory.cleanup();
    var path_buffer: [128]u8 = undefined;
    const path = try std.fmt.bufPrint(&path_buffer, ".zig-cache/tmp/{s}/talk.wav", .{directory.sub_path});
    var pipes: paths.TestPipes = try .make(std.testing.io, &.{path});
    var buffer: [64]u8 = undefined;
    const input = openSpec(std.testing.io, path, null, 16000, &buffer);
    try pipes.expectNoWait();
    try std.testing.expect(input.problem != null and input.source == .none);
}

test "the device's samples are read as they come, and its end is a problem" {
    if (builtin.os.tag == .windows) return error.SkipZigTest;
    // printf stands in for arecord: two samples, 1 and -2, and the first byte of a third.
    var input: Input = .{ .io = std.testing.io, .rate = 16000, .source = .{ .device = .{
        .command = try .start(std.testing.io, &.{ "printf", "\\001\\000\\376\\377\\003" }, .{}),
    } } };
    var out: [8]i16 = undefined;
    var count: usize = 0;
    for (0..1000) |_| {
        count += input.read(10, out[count..]);
        if (input.problem != null) break;
        std.testing.io.sleep(.fromMilliseconds(2), .awake) catch {};
    }
    try std.testing.expectEqualSlices(i16, &.{ 1, -2 }, out[0..count]);
    try std.testing.expectEqualStrings("The microphone stopped.", input.problem.?);
    try std.testing.expectEqual(Source.none, input.source);
}

test "on Linux, PipeWire's programs come before ALSA's, unless an ALSA device is named" {
    try std.testing.expectEqualSlices(Recorder, &.{ .parec, .arecord }, recorders(null));
    try std.testing.expectEqualSlices(Recorder, &.{.arecord}, recorders("plughw:1,0"));
    try std.testing.expectEqualSlices(Player, &.{ .pacat, .aplay }, systemPlayers(.linux, false));
    // A clip of a whole song would be too large.
    for (systemPlayers(.macos, true)) |player| try std.testing.expect(player != .afplay);
    try std.testing.expectEqual(Choice{ .player = .pacat }, Choice.parse("pacat"));
}

test "QUBIX_AUDIO_OUT chooses the player" {
    try std.testing.expectEqual(Choice.auto, Choice.parse(null));
    try std.testing.expectEqual(Choice.off, Choice.parse("off"));
    try std.testing.expectEqual(Choice.off, Choice.parse("none"));
    try std.testing.expectEqual(Choice{ .player = .aplay }, Choice.parse("aplay"));
    try std.testing.expectEqual(Choice.auto, Choice.parse("speakers"));
}

/// A folder with stand-ins for the players, which write down their words, as the only place where programs are.
const TestPlayers = struct {
    directory: std.testing.TmpDir,
    path_buffer: [std.Io.Dir.max_path_bytes]u8 = undefined,
    variable: [std.Io.Dir.max_path_bytes + 8]u8 = undefined,
    variables: [1:null]?[*:0]const u8 = .{null},
    threaded: std.Io.Threaded = undefined,

    fn init(self: *TestPlayers, names: []const []const u8) !void {
        self.* = .{ .directory = std.testing.tmpDir(.{ .iterate = true }) };
        for (names) |name| try self.directory.dir.writeFile(std.testing.io, .{
            .sub_path = name,
            .data = "#!/bin/sh\nprintf '%s ' \"${0##*/}\" \"$@\" > \"${0%/*}/said\"\nexec /bin/sleep 9\n",
            .flags = .{ .permissions = .executable_file },
        });
        self.variables[0] = try std.fmt.bufPrintSentinel(&self.variable, "PATH={s}", .{self.folder()}, 0);
        self.threaded = .init(std.testing.allocator, .{ .environ = .{ .block = .{ .slice = &self.variables } } });
    }

    fn deinit(self: *TestPlayers) void {
        self.threaded.deinit();
        self.directory.cleanup();
    }

    fn folder(self: *TestPlayers) []const u8 {
        return self.path_buffer[0 .. self.directory.dir.realPathFile(std.testing.io, ".", &self.path_buffer) catch unreachable];
    }

    /// The words of the player that ran last, once it has said them.
    fn expectSaid(self: *TestPlayers, expected: []const u8) !void {
        var buffer: [2 * std.Io.Dir.max_path_bytes]u8 = undefined;
        for (0..1000) |_| {
            const said = self.directory.dir.readFile(std.testing.io, "said", &buffer) catch "";
            if (std.mem.eql(u8, said, expected)) return self.directory.dir.deleteFile(std.testing.io, "said");
            try std.testing.io.sleep(.fromMilliseconds(5), .awake);
        }
        return error.TestUnexpectedResult;
    }

    /// Whether a clip lies in the folder.
    fn hasClip(self: *TestPlayers) !bool {
        var entries = self.directory.dir.iterate();
        while (try entries.next(std.testing.io)) |entry| if (std.mem.startsWith(u8, entry.name, ".qubix-clip-")) return true;
        return false;
    }
};

test "a file is played by the player that is chosen, and by the one that is left" {
    if (builtin.os.tag == .windows) return error.SkipZigTest;
    var players: TestPlayers = undefined;
    try players.init(&.{"afplay"});
    defer players.deinit();
    // On macOS play comes first, and isn't there.
    for ([_]Choice{ .{ .player = .afplay }, .auto }) |choice| {
        if (choice == .auto and builtin.os.tag != .macos) continue;
        var output: Output = .{ .io = players.threaded.io(), .rate = 44100, .choice = choice };
        defer output.close();
        try std.testing.expect(output.playFile("two words.wav"));
        try std.testing.expectEqual(null, output.problem);
        try players.expectSaid("afplay two words.wav ");
        output.open();
        try std.testing.expectEqual(Kind.clip, output.kind());
    }
    // It still takes no stream.
    var stream: Output = .{ .io = players.threaded.io(), .rate = 44100, .choice = .{ .player = .afplay } };
    try std.testing.expectError(error.NoStream, stream.start(.afplay, null));
}

test "a clip is a file of its own, and is gone afterwards" {
    if (builtin.os.tag == .windows) return error.SkipZigTest;
    var players: TestPlayers = undefined;
    try players.init(&.{"afplay"});
    defer players.deinit();
    const io = players.threaded.io();
    var outputs: [2]Output = @splat(.{ .io = io, .rate = 44100, .choice = .{ .player = .afplay }, .clip_folder = players.folder() });
    for (&outputs) |*output| {
        output.open();
        output.playClip(&.{ 1, 2, 3 });
        try std.testing.expectEqual(null, output.problem);
        var words: [std.Io.Dir.max_path_bytes + 16]u8 = undefined;
        try players.expectSaid(try std.fmt.bufPrint(&words, "afplay {s} ", .{output.clip.path()}));
        const stat = try std.Io.Dir.cwd().statFile(io, output.clip.path(), .{});
        try std.testing.expectEqual(wav.header_size + 6, stat.size);
        try std.testing.expectEqual(0o600, stat.permissions.toMode() & 0o777);
    }
    try std.testing.expect(!std.mem.eql(u8, outputs[0].clip.path(), outputs[1].clip.path()));
    // The one that ends leaves the other's.
    outputs[0].close();
    try std.Io.Dir.cwd().access(io, outputs[1].clip.path(), .{});
    // The next clip replaces the last one, and a player that is gone leaves none behind.
    outputs[1].playClip(&.{4});
    outputs[1].stop();
    try std.testing.expect(!try players.hasClip());
    try players.directory.dir.deleteFile(io, "afplay");
    outputs[1].playClip(&.{5});
    try std.testing.expectEqualStrings("There is no audio player.", outputs[1].problem.?);
    try std.testing.expect(!try players.hasClip());
    // A folder that isn't there is said.
    outputs[1].clip_folder = "/no/such/folder";
    outputs[1].playClip(&.{6});
    try std.testing.expectEqualStrings("The clip can't be saved.", outputs[1].problem.?);
}

test "sound off makes no sound and says so, and a missing player is no crash" {
    var output: Output = .{ .io = std.testing.io, .rate = 44100, .choice = .off };
    output.open();
    try std.testing.expectEqual(Kind.discard, output.kind());
    try std.testing.expectEqualStrings("The sound is off.", output.problem.?);
    output.write(&.{ 1, 2, 3 });
    try std.testing.expect(!output.playFile("song.wav"));
    output.close();
}

test "parec and pacat get the device that an app has chosen, and the sound chip its microphone" {
    if (builtin.os.tag == .windows) return error.SkipZigTest;
    var programs: audio_devices.TestPrograms = undefined;
    try programs.init("", "");
    defer programs.deinit();
    const io = programs.io();
    const parec = "parec;--raw;--format=s16le;--channels=1;--rate=16000;--latency-msec=50;";
    const headset: audio_choice.Choice = .{ .device = audio_choice.Device.init("alsa_input.usb-Headset-00.mono", "USB Headset").? };
    for ([_]audio_choice.Picked{ .{ .system = headset }, .{ .app = headset }, .{ .app = .built_in, .system = headset } }, [_][]const u8{
        parec,
        parec ++ "--device=alsa_input.usb-Headset-00.mono;",
        parec ++ "--device=" ++ audio_choice.own_input ++ ";",
    }) |picked, expected| {
        // The jack of this computer isn't asked.
        var command = try startRecorder(io, .parec, 16000, &.{ .picked = picked });
        defer command.stop();
        try programs.expectSaid(expected);
    }
    const pacat = "pacat;--playback;--raw;--format=s16le;--channels=1;--rate=8000;--latency-msec=50;";
    var output: Output = .{ .io = io, .rate = 8000, .choice = .{ .player = .pacat } };
    defer output.close();
    output.open();
    try programs.expectSaid(pacat);
    output.picked.app = .speaker;
    output.open();
    try programs.expectSaid(pacat ++ "--device=" ++ audio_choice.own_output ++ ";");
    try std.testing.expect(output.playFile("song.wav"));
    try programs.expectSaid("paplay;--device=" ++ audio_choice.own_output ++ ";song.wav;");
    // A recording that runs hears of a plug with each read.
    audio_devices.test_plug = false;
    var input: Input = .{ .io = io, .rate = 16000, .source = .{ .device = .{
        .command = try startRecorder(io, .parec, 16000, &.{}),
        .line = .{ .io = io, .picked = .{}, .jack = audio_devices.testJack, .plug = false },
    } } };
    defer input.close();
    try programs.expectSaid(parec);
    var out: [8]i16 = undefined;
    audio_devices.test_plug = true;
    _ = input.read(100, &out);
    try programs.expectSaid("amixer;-q;-c;ES8389Audio;cset;name='PGAR Select';Line 1N;");
}

test "the choices come from the settings file each time" {
    const io = std.testing.io;
    var directory = std.testing.tmpDir(.{});
    defer directory.cleanup();
    var path_buffer: [128]u8 = undefined;
    const path = try std.fmt.bufPrint(&path_buffer, ".zig-cache/tmp/{s}/settings.conf", .{directory.sub_path});
    const choices: Choices = .{ .io = io, .path = path, .app = .messages };
    try std.testing.expectEqual(audio_choice.Picked{}, choices.picked(.output));
    try directory.dir.writeFile(io, .{ .sub_path = "settings.conf", .data = "audio-input headset\nmessages-output speaker\n" });
    try std.testing.expectEqual(audio_choice.Picked{ .app = .speaker }, choices.picked(.output));
    try std.testing.expectEqual(audio_choice.Picked{ .system = .headset }, choices.picked(.input));
    try std.testing.expectEqual(audio_choice.Picked{}, (Choices{ .io = io }).picked(.input));
}
