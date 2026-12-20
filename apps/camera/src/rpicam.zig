//! The built-in camera, through Raspberry Pi's camera tools on top of libcamera. rpicam-vid
//! streams the viewfinder as I420 frames on its standard output. For a photo it stops, and
//! rpicam-still takes one frame of the whole sensor, binned to 1640 by 1232, then the
//! viewfinder starts again. Only one program can hold the camera at a time.
//!
//! UNTESTED: there is no device yet. docs/device.md lists what to check: that the tools are on
//! the image, the frame layout and colour range, and the time a photo takes.

const std = @import("std");
const image = @import("image.zig");

pub const preview_width = 640;
pub const preview_height = 480;
pub const photo_width = 1640;
pub const photo_height = 1232;
const frame_size = image.i420Size(preview_width, preview_height);
const photo_size = image.i420Size(photo_width, photo_height);

// A width that is a multiple of 64 has no padding at the end of each row.
comptime {
    std.debug.assert(preview_width % 64 == 0);
}

const preview_command = [_][]const u8{
    "rpicam-vid", "--nopreview",                                   "--timeout",   "0",
    "--codec",    "yuv420",                                        "--width",     std.fmt.comptimePrint("{d}", .{preview_width}),
    "--height",   std.fmt.comptimePrint("{d}", .{preview_height}), "--framerate", "15",
    "--output",   "-",
};

const photo_command = [_][]const u8{
    "rpicam-still", "--nopreview",                                 "--timeout", "300",
    "--encoding",   "yuv420",                                      "--width",   std.fmt.comptimePrint("{d}", .{photo_width}),
    "--height",     std.fmt.comptimePrint("{d}", .{photo_height}), "--output",  "-",
};

/// Whether rpicam-vid is there and lists a camera. A CardputerZero Lite has none.
pub fn available(io: std.Io) bool {
    const result = std.process.run(std.heap.page_allocator, io, .{
        .argv = &.{ "rpicam-vid", "--list-cameras" },
        .stdout_limit = .limited(64 * 1024),
        .stderr_limit = .limited(64 * 1024),
        .timeout = .{ .duration = .{ .raw = .fromSeconds(5), .clock = .awake } },
    }) catch return false;
    defer std.heap.page_allocator.free(result.stdout);
    defer std.heap.page_allocator.free(result.stderr);
    return std.mem.indexOf(u8, result.stdout, "0 : ") != null;
}

pub const Rpicam = struct {
    io: std.Io,
    child: ?std.process.Child = null,
    /// The frame that is arriving.
    pending: [frame_size]u8 = undefined,
    filled: usize = 0,
    /// Where the viewfinder's frames and the photo are converted to RGB.
    preview_out: []u8,
    photo_out: []u8,
    latest: ?image.Image = null,
    /// rpicam-vid ended by itself, as it does when the camera is busy or missing.
    ended: bool = false,

    pub fn start(self: *Rpicam) !void {
        self.filled = 0;
        self.ended = false;
        self.child = try std.process.spawn(self.io, .{ .argv = &preview_command, .stdin = .ignore, .stdout = .pipe, .stderr = .ignore });
    }

    pub fn stop(self: *Rpicam) void {
        if (self.child) |*child| child.kill(self.io);
        self.child = null;
    }

    /// Reads what has arrived without waiting. Returns true when a new frame is complete.
    pub fn poll(self: *Rpicam) bool {
        const output = (self.child orelse return false).stdout orelse return false;
        var complete = false;
        const timeout: std.Io.Timeout = .{ .duration = .{ .raw = .fromMilliseconds(1), .clock = .awake } };
        // Up to two frames at a time, so that a slow tick catches up without stalling.
        for (0..2 * frame_size / 4096 + 2) |_| {
            const result = self.io.operateTimeout(.{ .file_read_streaming = .{ .file = output, .data = &.{self.pending[self.filled..]} } }, timeout) catch break;
            const count = result.file_read_streaming catch |err| {
                if (err == error.EndOfStream) {
                    self.ended = true;
                    self.stop();
                }
                break;
            };
            self.filled += count;
            if (self.filled == frame_size) {
                // The video path gives video levels.
                self.latest = image.fromI420(&self.pending, preview_width, preview_height, .limited, self.preview_out) catch self.latest;
                self.filled = 0;
                complete = true;
            }
        }
        return complete;
    }

    /// Stops the viewfinder, takes a photo of the whole sensor and starts the viewfinder again.
    pub fn capture(self: *Rpicam) !image.Image {
        self.stop();
        defer self.start() catch {
            self.ended = true;
        };
        const result = try std.process.run(std.heap.page_allocator, self.io, .{
            .argv = &photo_command,
            .stdout_limit = .limited(photo_size),
            .stderr_limit = .limited(64 * 1024),
            .timeout = .{ .duration = .{ .raw = .fromSeconds(10), .clock = .awake } },
        });
        defer std.heap.page_allocator.free(result.stdout);
        defer std.heap.page_allocator.free(result.stderr);
        if (result.term != .exited or result.term.exited != 0) return error.CameraFailed;
        // Stills use the full range, as JPEG does.
        return image.fromI420(result.stdout, photo_width, photo_height, .full, self.photo_out);
    }
};
