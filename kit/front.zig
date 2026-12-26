//! Which stay of an app in front this is, so that what was chosen in one of them isn't carried out in a later one.
//!
//! The system pauses an app that leaves the front, at any point of its work. It goes on from there when it comes back, minutes or hours
//! later. That is right for most work, but not for a Turn Off or Restart: the user has seen what became of it, and only wants to look at
//! Settings. So the system counts the pauses, and a request says in which stay it was chosen. See leaving.zig.
//!
//! On Linux the count is in a file that has no folder, only the memory of the system. So a pause counts also when a disk is full or a
//! folder can't be written. The system tells its apps where it is in QUBIX_FRONT. An app that has neither that nor QUBIX_CONTROL runs on its
//! own: nobody pauses it, and it has one stay. An app of a system that can't read the count sends nothing.

const builtin = @import("builtin");
const std = @import("std");
const paths = @import("paths.zig");

const Map = std.process.Environ.Map;

const variable = "QUBIX_FRONT";
/// In the place of a count that couldn't be made. It never has a number, so every request is refused.
const no_count = "/dev/null";
/// The number always has as many digits, so a new one takes the place of the last one.
const digits = 20;

pub const Stay = struct {
    /// Where the number is now. Empty when nobody pauses this program, as the system itself.
    path: []const u8 = "",
    /// How many pauses there were before it. Null when that can't be read.
    number: ?u64 = null,

    /// The one of now. Read it when the app starts and at each `focus on`, and never in between: a key from before a pause can still
    /// arrive after it, but only before that event.
    pub fn now(io: std.Io, environment: *const Map) Stay {
        const named = environment.get(variable) orelse "";
        // A system that doesn't say where the count is can pause it all the same, such as one from before an update.
        if (named.len == 0 and !environment.contains("QUBIX_CONTROL")) return .{};
        const path = if (named.len > 0) named else no_count;
        var buffer: [digits + 1]u8 = undefined;
        const text = std.Io.Dir.cwd().readFile(io, path, &buffer) catch "";
        return .{ .path = path, .number = if (text.len == digits) std.fmt.parseInt(u64, text, 10) catch null else null };
    }

    /// Whether a request can prove when it was chosen.
    pub fn isKnown(self: Stay) bool {
        return self.path.len == 0 or self.number != null;
    }

    /// The number as it is in the file. A missing one is like none that can be there, also not when the file can't be read.
    pub fn print(self: Stay, buffer: *[digits]u8) []const u8 {
        return std.fmt.bufPrint(buffer, "{d:0>20}", .{self.number orelse return "unknown"}) catch unreachable;
    }
};

const Count = struct {
    file: std.Io.File,
    pauses: u64 = 0,

    fn write(self: *Count, io: std.Io) !void {
        var buffer: [digits]u8 = undefined;
        try self.file.writePositionalAll(io, (Stay{ .number = self.pauses }).print(&buffer), 0);
    }
};

/// The count of the system. Other programs have none.
var count: ?Count = null;

/// Makes the file and gives its path. Only Linux has files without a folder. Elsewhere nothing turns off, and it is among those that are
/// only for now.
fn create(io: std.Io, environment: *const Map, buffer: []u8) !struct { std.Io.File, []const u8 } {
    if (builtin.os.tag == .linux) {
        const linux = std.os.linux;
        const made = linux.memfd_create("qubix-front", linux.MFD.CLOEXEC);
        if (linux.errno(made) != .SUCCESS) return error.NoMemoryFile;
        const file: std.Io.File = .{ .handle = @intCast(made), .flags = .{ .nonblocking = false } };
        errdefer file.close(io);
        return .{ file, try std.fmt.bufPrint(buffer, "/proc/{d}/fd/{d}", .{ linux.getpid(), file.handle }) };
    }
    const path = paths.runtime(environment, "front", buffer) orelse return error.NoFolder;
    try paths.makeParent(io, path);
    return .{ try std.Io.Dir.cwd().createFile(io, path, .{}), path };
}

/// Starts the count and tells it to the programs that get this environment. Only the system does that, once.
pub fn begin(io: std.Io, environment: *Map) !void {
    try environment.put(variable, no_count);
    var buffer: [std.Io.Dir.max_path_bytes]u8 = undefined;
    const file, const path = create(io, environment, &buffer) catch |err| return std.log.err("no count of the pauses: {t}", .{err});
    var made: Count = .{ .file = file };
    made.write(io) catch |err| {
        file.close(io);
        return std.log.err("no count of the pauses: {t}", .{err});
    };
    count = made;
    errdefer finish(io);
    try environment.put(variable, path);
}

/// Ends the stay of the app that was just paused. Whatever it has chosen and not sent yet is over from here on.
pub fn end(io: std.Io) void {
    const own = if (count) |*made| made else return;
    own.pauses += 1;
    own.write(io) catch |err| {
        std.log.err("a pause wasn't counted: {t}", .{err});
        // An empty file is no number, so nothing is sent any more.
        own.file.setLength(io, 0) catch {};
    };
}

/// Whether an app that the system opens can read the count. Without one, Settings can't turn the device off or restart it.
pub fn isCounting(io: std.Io) bool {
    const own = if (count) |*made| made else return false;
    return (own.file.length(io) catch return false) == digits;
}

/// Ends the count, in a test. Whoever still has its path can't read a number there. Linux does it for the system, when that ends.
pub fn finish(io: std.Io) void {
    const own = if (count) |*made| made else return;
    own.file.setLength(io, 0) catch {};
    own.file.close(io);
    count = null;
}

test "each pause ends a stay, also when the folder can't be written, and without a number nothing is known" {
    if (builtin.os.tag == .windows) return error.SkipZigTest;
    const io = std.testing.io;
    var directory = std.testing.tmpDir(.{});
    defer directory.cleanup();
    var buffer: [std.fs.max_path_bytes]u8 = undefined;
    var environment: Map = .init(std.testing.allocator);
    defer environment.deinit();
    // Nobody pauses it.
    try std.testing.expectEqual(Stay{}, Stay.now(io, &environment));
    try std.testing.expect(Stay.now(io, &environment).isKnown() and !isCounting(io));
    end(io);
    // A system pauses it that says nothing about a count.
    try environment.put("QUBIX_CONTROL", "7");
    try std.testing.expect(!Stay.now(io, &environment).isKnown());
    try environment.put(variable, "");
    try std.testing.expect(!Stay.now(io, &environment).isKnown());
    _ = environment.swapRemove("QUBIX_CONTROL");
    try std.testing.expect(Stay.now(io, &environment).isKnown());

    // Linux needs no folder.
    try environment.put("XDG_RUNTIME_DIR", if (builtin.os.tag == .linux) "/nowhere" else buffer[0..try directory.dir.realPath(io, &buffer)]);
    try begin(io, &environment);
    {
        defer finish(io);
        var text: [digits]u8 = undefined;
        for (0..12) |number| {
            const stay: Stay = .now(io, &environment);
            try std.testing.expectEqual(number, stay.number);
            try std.testing.expect(isCounting(io));
            try std.testing.expectEqual(digits, stay.print(&text).len);
            end(io);
        }
        // As when a pause couldn't be counted.
        try count.?.file.setLength(io, 0);
        try std.testing.expect(!Stay.now(io, &environment).isKnown() and !isCounting(io));
        try std.testing.expectEqualStrings("unknown", Stay.now(io, &environment).print(&text));
    }
    try std.testing.expect(!Stay.now(io, &environment).isKnown());

    // It couldn't be made.
    try environment.put(variable, no_count);
    try std.testing.expect(!Stay.now(io, &environment).isKnown());
}
