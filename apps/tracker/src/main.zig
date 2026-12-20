//! The chiptune tracker: a loop of four parts and 16 steps, edited on one screen and played
//! by a synthesizer of its own.
//!
//!     tracker                          edit and play ~/tracker/p01.txt
//!     tracker --export song.wav [n]    write n passes of it to a WAV file, 4 by default
//!
//! QUBIX_HOME, or else HOME, is the home folder. QUBIX_AUDIO chooses the player: aplay, play,
//! afplay, or off for silence. See audio.zig.

const std = @import("std");
const kit = @import("kit");
const audio = @import("audio.zig");
const patterns = @import("pattern.zig");
const screen = @import("screen.zig");
const wav = @import("wav.zig");

var tracker: screen.Tracker = undefined;
var clip_path: [1024]u8 = undefined;

/// Writes the saved pattern, or the sample, to a WAV file.
fn exportTo(io: std.Io, path: []const u8, loops_text: ?[]const u8) !void {
    const loops = if (loops_text) |text| try std.fmt.parseInt(u32, text, 10) else 4;
    const samples = try wav.exportPattern(io, path, &tracker.pattern, loops);
    std.log.info("wrote {s}: {d} passes, {d} samples", .{ path, loops, samples });
}

pub fn main(init: std.process.Init) !void {
    const io = init.io;
    const environment = init.environ_map;
    const home = environment.get("QUBIX_HOME") orelse environment.get("HOME");
    const temporary = environment.get("TMPDIR") orelse "/tmp";
    const output: audio.Output = .{
        .io = io,
        .choice = .parse(environment.get("QUBIX_AUDIO")),
        .clip_path = try std.fmt.bufPrint(&clip_path, "{s}/qubix-tracker.wav", .{std.mem.trimEnd(u8, temporary, "/")}),
    };
    tracker.init(io, output, home);

    const arguments = try init.minimal.args.toSlice(init.arena.allocator());
    if (arguments.len > 2 and std.mem.eql(u8, arguments[1], "--export"))
        return exportTo(io, arguments[2], if (arguments.len > 3) arguments[3] else null);

    // The player must not outlive the app, whatever way it ends.
    defer tracker.player.stop();
    try kit.run(init, &tracker);
}

test {
    _ = @import("audio.zig");
    _ = @import("pattern.zig");
    _ = @import("player.zig");
    _ = @import("screen.zig");
    _ = @import("synth.zig");
    _ = @import("wav.zig");
}
