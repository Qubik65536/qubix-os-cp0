//! Audio input: samples from the microphone, from a WAV file played in real time, or from a
//! generated tone. QUBIX_AUDIO_IN chooses one of the last two, for the emulator and tests:
//!
//!     QUBIX_AUDIO_IN=sample.wav         a 16-bit PCM file, played in a loop
//!     QUBIX_AUDIO_IN=tone:440           a sine at 440 Hz and -9 dBFS
//!     QUBIX_AUDIO_IN=tone:440:clip      the same sine, too loud: its peaks are cut flat
//!     QUBIX_AUDIO_IN=tone:220:bursts    on for 1.5 s, off for 1.5 s, like short sentences
//!     QUBIX_AUDIO_IN=silence
//!
//! Without it, Linux reads the microphone through arecord (alsa-utils), which writes raw
//! samples to its standard output. QUBIX_AUDIO_DEVICE names the ALSA device, "default" when
//! unset. This path is not tested on the device yet. Other systems have no microphone here.

const builtin = @import("builtin");
const std = @import("std");
const wav = @import("wav.zig");

/// The level of a generated tone: -9 dBFS.
const tone_amplitude = 0.355;
/// The longest file that is played back, in bytes.
pub const max_file_size = 16 << 20;

/// A generated signal.
pub const Tone = struct {
    frequency: f64 = 440,
    /// 0 is silence. Above 1 the peaks are cut at full scale.
    amplitude: f64 = tone_amplitude,
    bursts: bool = false,
    /// Samples made so far: the phase and the burst come from it.
    made: u64 = 0,

    fn next(self: *Tone, rate: u32) i16 {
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
        self.position += @as(f64, @floatFromInt(self.info.rate)) / @as(f64, @floatFromInt(rate));
        // Played in a loop.
        if (self.position >= @as(f64, @floatFromInt(frames))) self.position -= @as(f64, @floatFromInt(frames));
        return @intFromFloat(@round(first + (second - first) * part));
    }
};

/// arecord, running, with its standard output read as it comes.
pub const Device = struct {
    child: std.process.Child,
    /// The first byte of a sample whose second byte has not come yet.
    odd: ?u8 = null,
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

pub const Input = struct {
    io: std.Io,
    /// Samples a second, whatever the source: a file is resampled to it.
    rate: u32,
    source: Source = .none,
    /// Why there are no samples, for the screen. Null while they flow.
    problem: ?[]const u8 = null,
    /// Milliseconds times the rate that have not yet made a whole sample.
    remainder: u64 = 0,

    /// Stops the device. Generated samples simply end.
    pub fn close(self: *Input) void {
        if (self.source == .device) self.source.device.child.kill(self.io);
        self.source = .none;
    }
    /// Reads from the device what it has sent, without waiting for more.
    fn readDevice(self: *Input, device: *Device, out: []i16) usize {
        var bytes: [8192]u8 = undefined;
        var count: usize = 0;
        const file = device.child.stdout orelse return 0;
        while (count < out.len) {
            const room = @min(bytes.len - 1, (out.len - count) * 2);
            var start: usize = 0;
            if (device.odd) |byte| {
                bytes[0] = byte;
                start = 1;
                device.odd = null;
            }
            const timeout: std.Io.Timeout = .{ .duration = .{ .raw = .fromMilliseconds(1), .clock = .awake } };
            const result = self.io.operateTimeout(.{ .file_read_streaming = .{ .file = file, .data = &.{bytes[start..room]} } }, timeout) catch {
                if (start == 1) device.odd = bytes[0];
                break;
            };
            const got = result.file_read_streaming catch 0;
            if (got == 0) {
                // arecord has ended: the device is busy or gone.
                self.problem = "The microphone stopped.";
                self.close();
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
        if (self.source == .device) return self.readDevice(&self.source.device, out);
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

/// Starts arecord, writing raw mono samples at the rate to its standard output.
fn openDevice(io: std.Io, rate: u32, device_name: []const u8) !Device {
    var rate_text: [16]u8 = undefined;
    const argv = [_][]const u8{
        "arecord",                                                      "-q", "-t",        "raw", "-f", "S16_LE", "-c", "1", "-r",
        std.fmt.bufPrint(&rate_text, "{d}", .{rate}) catch unreachable, "-D", device_name,
    };
    return .{ .child = try std.process.spawn(io, .{ .argv = &argv, .stdin = .ignore, .stdout = .pipe, .stderr = .ignore }) };
}

/// Opens the input that the environment asks for. file_buffer holds a WAV file to play.
pub fn open(io: std.Io, spec_text: ?[]const u8, device_name: ?[]const u8, rate: u32, file_buffer: []u8) Input {
    var input: Input = .{ .io = io, .rate = rate };
    const text = spec_text orelse {
        if (builtin.os.tag != .linux) {
            input.problem = "No microphone here. Set QUBIX_AUDIO_IN.";
            return input;
        }
        input.source = .{ .device = openDevice(io, rate, device_name orelse "default") catch |err| {
            input.problem = if (err == error.FileNotFound) "No arecord: install alsa-utils." else "Can't start arecord.";
            return input;
        } };
        return input;
    };
    switch (parseSpec(text)) {
        .tone => |tone| input.source = .{ .tone = tone },
        .file => |path| {
            const bytes = std.Io.Dir.cwd().readFile(io, path, file_buffer) catch {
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
    try std.testing.expectEqual(0, out[0]);
}

test "a missing file is a problem, not a crash" {
    var buffer: [64]u8 = undefined;
    const input = open(std.testing.io, "/no/such/file.wav", null, 16000, &buffer);
    try std.testing.expect(input.problem != null);
    try std.testing.expectEqual(Source.none, input.source);
}
