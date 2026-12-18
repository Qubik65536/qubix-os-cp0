//! A buffered reader that can stop waiting after some time. Events come through it.

const std = @import("std");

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

    /// Waits for more data. Returns false when the time is up, and error.EndOfStream when the
    /// other side has closed the input.
    pub fn fill(self: *Input, io: std.Io, timeout: std.Io.Timeout) !bool {
        // Data that fills the whole buffer without being used is not an event. Drop it.
        if (self.unread().len == self.buffer.len) self.start = self.end;
        std.mem.copyForwards(u8, &self.buffer, self.unread());
        self.end -= self.start;
        self.start = 0;

        const free: []u8 = self.buffer[self.end..];
        const result = io.operateTimeout(.{ .file_read_streaming = .{
            .file = self.file,
            .data = &.{free},
        } }, timeout) catch |err| switch (err) {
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
    try std.testing.expect(try input.fill(io, .none));
    try std.testing.expectEqualStrings("wifi 3\n", input.unread());
    input.skip(5);
    try std.testing.expectError(error.EndOfStream, input.fill(io, .none));
    try std.testing.expectEqualStrings("3\n", input.unread());
}
