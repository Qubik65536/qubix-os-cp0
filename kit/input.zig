//! A buffered reader that can stop waiting after some time. Events come through it.

const builtin = @import("builtin");
const std = @import("std");

/// Windows can't end a read from a pipe after some time. So we look whether there is data first,
/// again and again, until there is some or the time is up.
const windows = struct {
    const step_ms = 5;

    extern "kernel32" fn PeekNamedPipe(
        pipe: std.Io.File.Handle,
        buffer: ?*anyopaque,
        buffer_size: u32,
        read: ?*u32,
        available: ?*u32,
        left: ?*u32,
    ) callconv(.winapi) i32;

    fn hasData(file: std.Io.File) bool {
        var available: u32 = 0;
        return PeekNamedPipe(file.handle, null, 0, null, &available, null) != 0 and available > 0;
    }

    fn waitForData(io: std.Io, file: std.Io.File, timeout: std.Io.Timeout) !bool {
        // Without a time limit, the read itself can wait.
        const deadline = timeout.toTimestamp(io) orelse return true;
        while (true) {
            var available: u32 = 0;
            // This fails when the other side has closed the pipe, and then the read says so.
            if (PeekNamedPipe(file.handle, null, 0, null, &available, null) == 0) return true;
            if (available > 0) return true;
            if (deadline.durationFromNow(io).raw.nanoseconds <= 0) return false;
            try io.sleep(.fromMilliseconds(step_ms), .awake);
        }
    }
};

pub const Input = struct {
    file: std.Io.File,
    buffer: [1024]u8 = undefined,
    start: usize = 0,
    end: usize = 0,

    /// What has been read and not been used yet.
    pub fn unread(self: *const Input) []const u8 {
        return self.buffer[self.start..self.end];
    }

    pub fn skip(self: *Input, count: usize) void {
        self.start += count;
    }

    /// Whether `fill` would return at once: more data is there, or the end of the input.
    pub fn isReady(self: *const Input) bool {
        if (builtin.os.tag == .windows) return windows.hasData(self.file);
        var polled = [_]std.posix.pollfd{.{ .fd = self.file.handle, .events = std.posix.POLL.IN, .revents = 0 }};
        return (std.posix.poll(&polled, 0) catch 0) > 0;
    }

    /// Waits for more data. Returns false when the time is up, and error.EndOfStream when the
    /// other side has closed the input.
    pub fn fill(self: *Input, io: std.Io, timeout: std.Io.Timeout) !bool {
        // Data that fills the whole buffer without being used is not an event. Drop it.
        if (self.unread().len == self.buffer.len) self.start = self.end;
        std.mem.copyForwards(u8, &self.buffer, self.unread());
        self.end -= self.start;
        self.start = 0;

        const is_windows = builtin.os.tag == .windows;
        if (is_windows and !try windows.waitForData(io, self.file, timeout)) return false;

        const free: []u8 = self.buffer[self.end..];
        const result = io.operateTimeout(.{ .file_read_streaming = .{
            .file = self.file,
            .data = &.{free},
        } }, if (is_windows) .none else timeout) catch |err| switch (err) {
            error.Timeout => return false,
            else => return err,
        };
        self.end += try result.file_read_streaming;
        return true;
    }
};

test "data arrives, and the wait ends without it" {
    const io = std.testing.io;
    var directory = std.testing.tmpDir(.{});
    defer directory.cleanup();
    try directory.dir.writeFile(io, .{ .sub_path = "events", .data = "wifi 3\n" });
    const file = try directory.dir.openFile(io, "events", .{});
    defer file.close(io);

    var input: Input = .{ .file = file };
    if (builtin.os.tag != .windows) try std.testing.expect(input.isReady());
    try std.testing.expect(try input.fill(io, .none));
    try std.testing.expectEqualStrings("wifi 3\n", input.unread());
    input.skip(5);
    try std.testing.expectError(error.EndOfStream, input.fill(io, .none));
    try std.testing.expectEqualStrings("3\n", input.unread());
}
