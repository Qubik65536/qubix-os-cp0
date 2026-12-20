//! Where the sound goes, behind one interface, because each system plays sound differently.
//!
//! - A stream: a player program reads raw samples on its standard input (signed 16-bit,
//!   little-endian, mono, 44.1 kHz), written a little at a time so that an edit is heard soon.
//!   aplay on Linux, as on the device, or sox's play where it is installed.
//! - A clip: afplay on macOS reads only files, so a WAV file of several passes is written to
//!   the temporary folder and played. An edit writes a new one.
//! - Nothing: without a player the play position still moves, in silence, and the line below
//!   the grid says why. QUBIX_AUDIO=off chooses this on purpose, for tests; the samples are
//!   still made and thrown away, so that the synthesizer runs as it would.
//!
//! QUBIX_AUDIO=aplay, play or afplay chooses a player. The aplay path is not yet tried on a
//! CardputerZero.

const builtin = @import("builtin");
const std = @import("std");
const synth = @import("synth.zig");
const wav = @import("wav.zig");

pub const Program = enum { aplay, play, afplay };

pub const Choice = union(enum) {
    /// The player of the system: aplay on Linux, play or else afplay on macOS.
    auto,
    /// No sound, on purpose.
    off,
    program: Program,

    pub fn parse(text: ?[]const u8) Choice {
        const name = text orelse return .auto;
        if (std.mem.eql(u8, name, "off")) return .off;
        return .{ .program = std.meta.stringToEnum(Program, name) orelse return .auto };
    }
};

pub const Kind = enum {
    /// No player: nothing is made.
    none,
    /// Sound off: samples are made and thrown away.
    discard,
    stream,
    clip,
};

/// The buffer that aplay keeps, in microseconds: small, so that the sound follows the screen.
const aplay_buffer_us = 50_000;
const rate_text = std.fmt.comptimePrint("{d}", .{synth.rate});

pub const Output = struct {
    io: std.Io,
    choice: Choice = .off,
    /// Where afplay's file goes.
    clip_path: []const u8 = "",
    running: ?Program = null,
    child: ?std.process.Child = null,
    /// Why there is no sound, for the line below the grid.
    problem: ?[]const u8 = null,

    pub fn kind(self: *const Output) Kind {
        if (self.choice == .off) return .discard;
        const program = self.running orelse return .none;
        return if (program == .afplay) .clip else .stream;
    }

    /// How long a sample takes from here to the speaker: the player's buffer and its start.
    /// Estimates, to check on the device.
    pub fn latencyMs(self: *const Output) u32 {
        const program = self.running orelse return 0;
        return switch (program) {
            .aplay => 60,
            .play => 50,
            .afplay => 80,
        };
    }

    /// The players to try, in order.
    fn candidates(self: *const Output) []const Program {
        return switch (self.choice) {
            .off => &.{},
            .program => |program| switch (program) {
                .aplay => &.{.aplay},
                .play => &.{.play},
                .afplay => &.{.afplay},
            },
            .auto => switch (builtin.os.tag) {
                .linux => &.{.aplay},
                .macos => &.{ .play, .afplay },
                else => &.{},
            },
        };
    }

    fn spawn(self: *Output, program: Program) !std.process.Child {
        const buffer_option = std.fmt.comptimePrint("--buffer-time={d}", .{aplay_buffer_us});
        const argv: []const []const u8 = switch (program) {
            .aplay => &.{ "aplay", "-q", "-t", "raw", "-f", "S16_LE", "-r", rate_text, "-c", "1", buffer_option, "-" },
            .play => &.{ "play", "-q", "--buffer", "2048", "-t", "raw", "-r", rate_text, "-e", "signed-integer", "-b", "16", "-c", "1", "-L", "-" },
            .afplay => &.{ "afplay", self.clip_path },
        };
        // Standard output carries the app's own protocol in the emulator, so the player's goes.
        return std.process.spawn(self.io, .{
            .argv = argv,
            .stdin = if (program == .afplay) .ignore else .pipe,
            .stdout = .ignore,
            .stderr = .ignore,
        });
    }

    fn endChild(self: *Output) void {
        var child = self.child orelse return;
        self.child = null;
        if (child.stdin) |pipe| {
            pipe.close(self.io);
            child.stdin = null;
        }
        child.kill(self.io);
    }

    /// Finds a player. A streaming one starts now; afplay starts with each clip.
    pub fn open(self: *Output) void {
        self.close();
        self.problem = if (self.choice == .off) "Sound off" else null;
        for (self.candidates()) |program| {
            if (program == .afplay) {
                self.running = .afplay;
                return;
            }
            self.child = self.spawn(program) catch |err| {
                std.log.info("can't start {t}: {t}", .{ program, err });
                continue;
            };
            self.running = program;
            return;
        }
        if (self.choice != .off) {
            std.log.info("no audio player: the tracker plays through aplay on Linux, and play (sox) or afplay on macOS", .{});
            self.problem = "No audio player";
        }
    }

    fn fail(self: *Output, problem: []const u8) void {
        self.endChild();
        self.running = null;
        self.problem = problem;
    }

    /// Hands samples to a streaming player.
    pub fn write(self: *Output, samples: []const i16) void {
        const child = &(self.child orelse return);
        const pipe = child.stdin orelse return;
        var bytes: [4096]u8 = undefined;
        var at: usize = 0;
        while (at < samples.len) {
            const piece = samples[at..@min(samples.len, at + bytes.len / 2)];
            pipe.writeStreamingAll(self.io, wav.toBytes(piece, &bytes)) catch |err| {
                std.log.info("the audio player stopped: {t}", .{err});
                return self.fail("Player stopped");
            };
            at += piece.len;
        }
    }

    /// Writes a clip to the temporary file and plays it with afplay, instead of the last one.
    pub fn playClip(self: *Output, samples: []const i16) void {
        self.endChild();
        writeClip(self.io, self.clip_path, samples) catch |err| {
            std.log.info("can't write {s}: {t}", .{ self.clip_path, err });
            return self.fail("Can't write clip");
        };
        self.child = self.spawn(.afplay) catch |err| {
            std.log.info("can't start afplay: {t}", .{err});
            return self.fail("No audio player");
        };
    }

    /// Stops the sound at once.
    pub fn close(self: *Output) void {
        self.endChild();
        self.running = null;
    }
};

fn writeClip(io: std.Io, path: []const u8, samples: []const i16) !void {
    const file = try std.Io.Dir.cwd().createFile(io, path, .{});
    defer file.close(io);
    var buffer: [8192]u8 = undefined;
    var writer = file.writer(io, &buffer);
    const out = &writer.interface;
    out.writeAll(&wav.header(@intCast(samples.len))) catch return writer.err orelse error.WriteFailed;
    var bytes: [4096]u8 = undefined;
    var at: usize = 0;
    while (at < samples.len) {
        const piece = samples[at..@min(samples.len, at + bytes.len / 2)];
        out.writeAll(wav.toBytes(piece, &bytes)) catch return writer.err orelse error.WriteFailed;
        at += piece.len;
    }
    out.flush() catch return writer.err orelse error.WriteFailed;
}

test "QUBIX_AUDIO chooses the player" {
    try std.testing.expectEqual(Choice.auto, Choice.parse(null));
    try std.testing.expectEqual(Choice.off, Choice.parse("off"));
    try std.testing.expectEqual(Choice{ .program = .aplay }, Choice.parse("aplay"));
    try std.testing.expectEqual(Choice.auto, Choice.parse("speakers"));
}

test "without a player there is no sound and a reason" {
    var output: Output = .{ .io = std.testing.io, .choice = .off };
    output.open();
    try std.testing.expectEqual(Kind.discard, output.kind());
    try std.testing.expectEqualStrings("Sound off", output.problem.?);
    output.write(&.{ 1, 2, 3 });
    output.close();
    // A player that isn't installed is reported, not a crash.
    output = .{ .io = std.testing.io, .choice = .{ .program = .aplay } };
    if (builtin.os.tag == .macos) {
        output.open();
        try std.testing.expectEqual(Kind.none, output.kind());
        try std.testing.expectEqualStrings("No audio player", output.problem.?);
    }
}
