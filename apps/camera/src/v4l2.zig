//! USB webcams through V4L2, the video interface of Linux: packed YUYV frames, about 640 by
//! 480, read from buffers that the driver shares with the app (memory-mapped streaming). A
//! webcam that only sends MJPEG is refused, as is the built-in camera's raw node. Linux only.
//!
//! Untested with a webcam. The layouts below are those of 64-bit Linux.

const std = @import("std");
const builtin = @import("builtin");
const image = @import("image.zig");

pub const supported = builtin.os.tag == .linux;
const wanted_width = 640;
const wanted_height = 480;
const buffer_count = 4;

/// The request numbers of ioctl: direction, size, the letter V and the command.
fn request(direction: u32, command: u8, size: usize) u32 {
    return direction << 30 | @as(u32, @intCast(size)) << 16 | 'V' << 8 | command;
}

const read_back = 2;
const write_only = 1;
const both = 3;

const Capability = extern struct {
    driver: [16]u8,
    card: [32]u8,
    bus_info: [32]u8,
    version: u32,
    capabilities: u32,
    device_caps: u32,
    reserved: [3]u32,
};

const PixFormat = extern struct {
    width: u32,
    height: u32,
    pixelformat: u32,
    field: u32,
    bytesperline: u32 = 0,
    sizeimage: u32 = 0,
    colorspace: u32 = 0,
    priv: u32 = 0,
    flags: u32 = 0,
    ycbcr_enc: u32 = 0,
    quantization: u32 = 0,
    xfer_func: u32 = 0,
};

/// struct v4l2_format: the type, then a union of 200 bytes that starts 8-aligned.
const Format = extern struct {
    type: u32,
    padding: u32 = 0,
    pix: PixFormat,
    rest: [200 - @sizeOf(PixFormat)]u8 = @splat(0),
};

const RequestBuffers = extern struct {
    count: u32,
    type: u32,
    memory: u32,
    capabilities: u32 = 0,
    flags: u8 = 0,
    reserved: [3]u8 = @splat(0),
};

const Buffer = extern struct {
    index: u32,
    type: u32,
    bytesused: u32 = 0,
    flags: u32 = 0,
    field: u32 = 0,
    padding: u32 = 0,
    timestamp: [2]i64 = @splat(0),
    timecode: [4]u32 = @splat(0),
    sequence: u32 = 0,
    memory: u32,
    /// The union m: for memory-mapped buffers its first 4 bytes are the offset to map.
    offset: u64 = 0,
    length: u32 = 0,
    reserved2: u32 = 0,
    request_fd: u32 = 0,
    padding2: u32 = 0,
};

comptime {
    std.debug.assert(@sizeOf(Capability) == 104);
    std.debug.assert(@sizeOf(Format) == 208);
    std.debug.assert(@sizeOf(RequestBuffers) == 20);
    std.debug.assert(@sizeOf(Buffer) == 88);
}

const query_capability = request(read_back, 0, @sizeOf(Capability));
const set_format = request(both, 5, @sizeOf(Format));
const request_buffers = request(both, 8, @sizeOf(RequestBuffers));
const query_buffer = request(both, 9, @sizeOf(Buffer));
const queue_buffer = request(both, 15, @sizeOf(Buffer));
const dequeue_buffer = request(both, 17, @sizeOf(Buffer));
const stream_on = request(write_only, 18, @sizeOf(u32));
const stream_off = request(write_only, 19, @sizeOf(u32));

const capture_type = 1;
const memory_mmap = 1;
const field_none = 1;
const capability_capture = 0x1;
const capability_streaming = 0x04000000;
const capability_device_caps = 0x80000000;
const yuyv: u32 = 'Y' | 'U' << 8 | 'Y' << 16 | 'V' << 24;

const LinuxWebcam = struct {
    const linux = std.os.linux;

    fd: linux.fd_t,
    maps: [buffer_count][*]u8 = undefined,
    lengths: [buffer_count]usize = @splat(0),
    count: usize = 0,
    width: usize = 0,
    height: usize = 0,
    /// Where the newest frame is copied, as its buffer goes back to the driver.
    out: []u8,
    /// The device has gone: the webcam was unplugged.
    ended: bool = false,
    /// Closed while the app is out of the front.
    closed: bool = false,

    fn control(fd: linux.fd_t, number: u32, argument: anytype) !void {
        return switch (linux.errno(linux.ioctl(fd, number, @intFromPtr(argument)))) {
            .SUCCESS => {},
            .AGAIN => error.WouldBlock,
            // A frame was lost, such as on a busy bus. The next one may come.
            .IO => error.FrameLost,
            else => error.DeviceFailed,
        };
    }

    /// Opens a device such as /dev/video0 and starts streaming.
    pub fn open(path: []const u8, out: []u8) !LinuxWebcam {
        var path_z: [64:0]u8 = @splat(0);
        if (path.len >= path_z.len) return error.NameTooLong;
        @memcpy(path_z[0..path.len], path);
        const opened = linux.open(&path_z, .{ .ACCMODE = .RDWR, .NONBLOCK = true, .CLOEXEC = true }, 0);
        if (linux.errno(opened) != .SUCCESS) return error.NoCamera;
        var self: LinuxWebcam = .{ .fd = @intCast(opened), .out = out };
        errdefer self.close();

        var capability: Capability = undefined;
        try control(self.fd, query_capability, &capability);
        const caps = if (capability.capabilities & capability_device_caps != 0) capability.device_caps else capability.capabilities;
        if (caps & capability_capture == 0 or caps & capability_streaming == 0) return error.NotACamera;

        var format: Format = .{ .type = capture_type, .pix = .{ .width = wanted_width, .height = wanted_height, .pixelformat = yuyv, .field = field_none } };
        try control(self.fd, set_format, &format);
        // The driver may answer with another format or size. Only YUYV without padding is taken.
        if (format.pix.pixelformat != yuyv or format.pix.bytesperline != format.pix.width * 2) return error.UnsupportedFormat;
        self.width = format.pix.width;
        self.height = format.pix.height;
        if (self.width % 2 != 0 or self.width * self.height * 2 > out.len) return error.UnsupportedFormat;

        var buffers: RequestBuffers = .{ .count = buffer_count, .type = capture_type, .memory = memory_mmap };
        try control(self.fd, request_buffers, &buffers);
        if (buffers.count < 2) return error.DeviceFailed;
        for (0..@min(buffers.count, buffer_count)) |index| {
            var buffer: Buffer = .{ .index = @intCast(index), .type = capture_type, .memory = memory_mmap };
            try control(self.fd, query_buffer, &buffer);
            const address = linux.mmap(null, buffer.length, .{ .READ = true, .WRITE = true }, .{ .TYPE = .SHARED }, self.fd, @intCast(buffer.offset & 0xFFFF_FFFF));
            if (linux.errno(address) != .SUCCESS) return error.DeviceFailed;
            self.maps[index] = @ptrFromInt(address);
            self.lengths[index] = buffer.length;
            self.count = index + 1;
            try control(self.fd, queue_buffer, &buffer);
        }
        var kind: u32 = capture_type;
        try control(self.fd, stream_on, &kind);
        return self;
    }

    /// The newest frame that has arrived since the last call, or null. Older ones go back to the driver as they are.
    pub fn poll(self: *LinuxWebcam) ?image.Frame {
        if (self.closed) return null;
        const size = self.width * self.height * 2;
        var newest: ?Buffer = null;
        while (true) {
            var buffer: Buffer = .{ .index = 0, .type = capture_type, .memory = memory_mmap };
            control(self.fd, dequeue_buffer, &buffer) catch |err| {
                if (err == error.DeviceFailed) self.ended = true;
                break;
            };
            // A frame that was cut short shows nothing.
            const is_whole = buffer.index < self.count and @min(buffer.bytesused, self.lengths[buffer.index]) >= size;
            var older = if (is_whole) newest else buffer;
            if (is_whole) newest = buffer;
            if (older) |*returned| control(self.fd, queue_buffer, returned) catch {};
        }
        var found = newest orelse return null;
        @memcpy(self.out[0..size], self.maps[found.index][0..size]);
        control(self.fd, queue_buffer, &found) catch {};
        return .{ .width = self.width, .height = self.height, .format = .yuyv, .bytes = self.out[0..size] };
    }

    pub fn close(self: *LinuxWebcam) void {
        if (self.closed) return;
        self.closed = true;
        var kind: u32 = capture_type;
        control(self.fd, stream_off, &kind) catch {};
        for (self.maps[0..self.count], self.lengths[0..self.count]) |address, length| _ = linux.munmap(address, length);
        self.count = 0;
        _ = linux.close(self.fd);
    }
};

/// Stands in on systems without V4L2, such as the computer that runs the emulator.
const NoWebcam = struct {
    ended: bool = false,
    closed: bool = false,

    pub fn open(path: []const u8, out: []u8) !NoWebcam {
        _ = .{ path, out };
        return error.Unsupported;
    }

    pub fn poll(_: *NoWebcam) ?image.Frame {
        return null;
    }

    pub fn close(_: *NoWebcam) void {}
};

pub const Webcam = if (supported) LinuxWebcam else NoWebcam;

test "a device that fails has ended, rather than showing its last frame for ever" {
    if (!supported) return error.SkipZigTest;
    // Not a camera, so it refuses the request as an unplugged one does.
    const linux = std.os.linux;
    const opened = linux.open("/dev/null", .{ .ACCMODE = .RDWR }, 0);
    try std.testing.expectEqual(.SUCCESS, linux.errno(opened));
    var webcam: LinuxWebcam = .{ .fd = @intCast(opened), .out = &.{} };
    defer webcam.close();
    try std.testing.expectEqual(null, webcam.poll());
    try std.testing.expect(webcam.ended);
}

test "the request numbers are those of the Linux headers" {
    try std.testing.expectEqual(0xc0d05605, set_format);
    try std.testing.expectEqual(0xc0145608, request_buffers);
    try std.testing.expectEqual(0xc0585609, query_buffer);
    try std.testing.expectEqual(0xc058560f, queue_buffer);
    try std.testing.expectEqual(0xc0585611, dequeue_buffer);
    try std.testing.expectEqual(0x40045612, stream_on);
    try std.testing.expectEqual(0x80685600, query_capability);
}
