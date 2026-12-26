//! Which stay of an app in front this is, so that what was chosen in one of them isn't carried out in a later one.
//!
//! The system pauses an app that leaves the front, at any point of its work. It goes on from there when it comes back, minutes or hours
//! later. That is right for most work, but not for a Turn Off or Restart: the user has seen what became of it, and only wants to look at
//! Settings. So the system counts the pauses in a file, and a request says in which stay it was chosen. See leaving.zig.
//!
//! The file is `front` in $XDG_RUNTIME_DIR/qubix. Without the system around it, an app has one stay.

const std = @import("std");
const paths = @import("paths.zig");

const Map = std.process.Environ.Map;

pub const Stay = struct {
    /// Where the number is now. Empty for the system itself, which nobody pauses.
    path: []const u8 = "",
    /// How many pauses there were before it.
    number: u64 = 0,

    /// The one of now. Read it when the app starts and at each `focus on`, and never in between: a key from before a pause can still
    /// arrive after it, but only before that event.
    pub fn now(io: std.Io, path: []const u8) Stay {
        var buffer: [32]u8 = undefined;
        const text = std.Io.Dir.cwd().readFile(io, path, &buffer) catch "";
        return .{ .path = path, .number = std.fmt.parseInt(u64, std.mem.trimEnd(u8, text, "\n"), 10) catch 0 };
    }
};

/// Where the number is, or an empty path without a folder for it.
pub fn pathOf(environment: *const Map, buffer: []u8) []const u8 {
    return paths.runtime(environment, "front", buffer) orelse "";
}

/// Ends the stay of the app that was just paused. Whatever it has chosen and not sent yet is over from here on.
pub fn end(io: std.Io, environment: *const Map) void {
    var path_buffer: [std.Io.Dir.max_path_bytes]u8 = undefined;
    const path = pathOf(environment, &path_buffer);
    if (path.len == 0) return;
    var buffer: [24]u8 = undefined;
    const text = std.fmt.bufPrint(&buffer, "{d}\n", .{Stay.now(io, path).number +% 1}) catch unreachable;
    paths.replaceFile(io, path, text) catch |err| std.log.warn("can't write {s}: {t}", .{ path, err });
}

test "each pause ends a stay, also after a restart of the system" {
    const io = std.testing.io;
    var directory = std.testing.tmpDir(.{});
    defer directory.cleanup();
    var buffers: [2][std.fs.max_path_bytes]u8 = undefined;
    var environment: Map = .init(std.testing.allocator);
    defer environment.deinit();
    // Without a folder nothing is written.
    try std.testing.expectEqualStrings("", pathOf(&environment, &buffers[0]));
    end(io, &environment);
    try environment.put("XDG_RUNTIME_DIR", buffers[0][0..try directory.dir.realPathFile(io, ".", &buffers[0])]);
    const path = pathOf(&environment, &buffers[1]);
    for (0..12) |number| {
        try std.testing.expectEqual(number, Stay.now(io, path).number);
        end(io, &environment);
    }
}
