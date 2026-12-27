//! An app that sends and hears short packets for another one: a game for two asks Messages for the radio, and Infrared for
//! the light. So each radio has one driver, and what it may send is decided in one place.
//!
//! The other app starts the program with `--relay` and keeps two pipes to it. Both sides say one line at a time, a word
//! first and then its values. A packet is one word in base64, with the letters for addresses and without padding. When
//! the pipe closes, also because the other app crashed, the relay ends and lets go of its device. A packet that it had to
//! refuse just before, as it was too early or the device was busy, still goes out if that is allowed within moments. So
//! an app sends its goodbye and closes the pipe at once.
//!
//!     send <packet>       from the app
//!     ready <values>      from the relay, once
//!     sent, delivered     what became of the last packet
//!     failed <why>
//!     heard <packet>
//!     old                 a packet came whose time is too far from the clock here, so it isn't passed on. One of the
//!                         clocks is wrong, or someone has recorded the packet and sent it again
//!     problem <sentence>  the last line: why it can't go on, for the screen

const std = @import("std");
const Input = @import("input.zig").Input;

pub const flag = "--relay";
/// Without a packet from the app for this long a relay ends, so that nothing stays on the air behind a game that nobody
/// plays.
pub const idle_ms = 3 * 60 * 1000;

const code = std.base64.url_safe_no_pad;

pub fn isAsked(process: std.process.Init) !bool {
    const arguments = try process.minimal.args.toSlice(process.arena.allocator());
    return arguments.len == 2 and std.mem.eql(u8, arguments[1], flag);
}

/// The bytes of a packet. Null when the word isn't one, or has more than fit.
pub fn decode(word: []const u8, buffer: []u8) ?[]const u8 {
    const size = code.Decoder.calcSizeForSlice(word) catch return null;
    if (size == 0 or size > buffer.len) return null;
    code.Decoder.decode(buffer[0..size], word) catch return null;
    return buffer[0..size];
}

/// The word of a packet.
pub fn encode(bytes: []const u8, buffer: []u8) []const u8 {
    return code.Encoder.encode(buffer, bytes);
}

/// The two pipes, from the side of the relay.
pub const Lines = struct {
    io: std.Io,
    input: Input,
    out: std.Io.File,
    /// How much of the input the line takes that was returned last.
    taken: usize = 0,

    /// Those that the app has given this program.
    pub fn init(io: std.Io) Lines {
        return .{ .io = io, .input = .{ .file = .stdin() }, .out = .stdout() };
    }

    /// The next line, or null when none came in time. It lasts until the next call. error.EndOfStream says that the
    /// app has gone.
    pub fn next(self: *Lines, wait_ms: u32) !?[]const u8 {
        self.input.skip(self.taken);
        self.taken = 0;
        while (true) {
            const unread = self.input.unread();
            if (std.mem.indexOfScalar(u8, unread, '\n')) |end| {
                self.taken = end + 1;
                return std.mem.trim(u8, unread[0..end], " \r");
            }
            if (!try self.input.fill(self.io, .{ .duration = .{ .raw = .fromMilliseconds(wait_ms), .clock = .awake } })) return null;
        }
    }

    /// Says a line. One that can't be said is for an app that has gone, and `next` tells about that.
    pub fn say(self: *Lines, comptime format: []const u8, arguments: anytype) void {
        var buffer: [320]u8 = undefined;
        const text = std.fmt.bufPrint(&buffer, format ++ "\n", arguments) catch return;
        self.out.writeStreamingAll(self.io, text) catch {};
    }
};

test "a packet is a word and comes back, and other words are none" {
    var word: [32]u8 = undefined;
    var bytes: [12]u8 = undefined;
    try std.testing.expectEqualStrings("AP_-fw", encode(&.{ 0, 255, 254, 127 }, &word));
    try std.testing.expectEqualSlices(u8, &.{ 0, 255, 254, 127 }, decode("AP_-fw", &bytes).?);
    for ([_][]const u8{ "", "A", "AP/+", "AP_-fw==", "a b c", "AAAAAAAAAAAAAAAAAAAAAAAA" }) |bad| try std.testing.expectEqual(null, decode(bad, &bytes));
}

test "lines come one at a time, and the end of the pipe ends the relay" {
    const io = std.testing.io;
    var directory = std.testing.tmpDir(.{});
    defer directory.cleanup();
    try directory.dir.writeFile(io, .{ .sub_path = "asked", .data = "join a b\r\nsend AAAA\nsen" });
    const file = try directory.dir.openFile(io, "asked", .{});
    defer file.close(io);
    var lines: Lines = .{ .io = io, .input = .{ .file = file }, .out = file };
    try std.testing.expectEqualStrings("join a b", (try lines.next(10)).?);
    try std.testing.expectEqualStrings("send AAAA", (try lines.next(10)).?);
    try std.testing.expectError(error.EndOfStream, lines.next(10));
}
