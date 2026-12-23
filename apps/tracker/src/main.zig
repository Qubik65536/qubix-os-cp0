//! The chiptune tracker: a loop of four parts and 16 steps, edited on one screen and played
//! by a synthesizer of its own.
//!
//!     tracker                          edit and play ~/tracker/p01.txt
//!     tracker --export song.wav [n]    write n passes of it to a WAV file, 4 by default
//!
//! An export leaves a file that is already there as it is, unless --replace follows.
//!
//! QUBIX_HOME, or else HOME, is the home folder. QUBIX_AUDIO_OUT chooses the player: pacat, aplay,
//! play, afplay, or off for silence. See kit/audio.zig.

const std = @import("std");
const kit = @import("kit");
const patterns = @import("pattern.zig");
const screen = @import("screen.zig");
const synth = @import("synth.zig");
const wav = @import("wav.zig");

var tracker: screen.Tracker = undefined;
var clip_path: [1024]u8 = undefined;

fn fail(comptime format: []const u8, arguments: anytype) noreturn {
    std.log.err(format, arguments);
    std.process.exit(1);
}

/// Writes the saved pattern, or the sample when there is none yet, to a WAV file.
fn exportTo(io: std.Io, path: []const u8, loops_text: ?[]const u8, replaces: bool) !void {
    // The app would show the sample then, but a file of another tune is no export.
    if (tracker.file_problem) |problem| fail("nothing exported: {s}", .{problem});
    const loops = if (loops_text) |text| std.fmt.parseInt(u32, text, 10) catch 0 else 4;
    if (loops == 0) fail("the number of passes must be 1 or more: {s}", .{loops_text.?});
    const samples = wav.exportPattern(io, path, &tracker.pattern, loops, replaces) catch |err| switch (err) {
        error.PathAlreadyExists => fail("nothing exported: {s} is already there. Use another name, or add --replace.", .{path}),
        else => return err,
    };
    std.log.info("wrote {s}: {d} passes, {d} samples", .{ path, loops, samples });
}

pub fn main(init: std.process.Init) !void {
    const io = init.io;
    const environment = init.environ_map;
    const home = kit.paths.home(environment);
    const temporary = environment.get("TMPDIR") orelse "/tmp";
    const clip = try std.fmt.bufPrint(&clip_path, "{s}/qubix-tracker.wav", .{std.mem.trimEnd(u8, temporary, "/")});
    tracker.init(io, .init(io, environment, synth.rate, clip), home);

    const arguments = try init.minimal.args.toSlice(init.arena.allocator());
    if (arguments.len > 1 and std.mem.eql(u8, arguments[1], "--export")) {
        const replaces = std.mem.eql(u8, arguments[arguments.len - 1], "--replace");
        const values = arguments[2 .. arguments.len - @intFromBool(replaces)];
        if (values.len == 0 or values.len > 2) fail("use: tracker --export song.wav [passes] [--replace]", .{});
        return exportTo(io, values[0], if (values.len == 2) values[1] else null, replaces);
    }

    // The player must not outlive the app, whatever way it ends.
    defer tracker.player.stop();
    try kit.run(init, &tracker);
}

test {
    _ = @import("pattern.zig");
    _ = @import("player.zig");
    _ = @import("screen.zig");
    _ = @import("synth.zig");
    _ = @import("wav.zig");
}
