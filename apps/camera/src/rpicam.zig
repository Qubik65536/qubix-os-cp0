//! The built-in camera, through Raspberry Pi's camera tools on top of libcamera. rpicam-vid
//! streams the viewfinder as I420 frames on its standard output. For a photo it stops, and
//! rpicam-still takes one frame of the whole sensor, binned to 1640 by 1232, then the
//! viewfinder starts again. Only one program can hold the camera at a time.
//!
//! UNTESTED: there is no device yet. docs/device.md lists what to check: that the tools are on
//! the image, the frame layout and colour range, and the time a photo takes.

const std = @import("std");
const kit = @import("kit");
const image = @import("image.zig");

pub const preview_width = 640;
pub const preview_height = 480;
pub const photo_width = 1640;
pub const photo_height = 1232;
const frame_size = image.i420Size(preview_width, preview_height);
pub const photo_size = image.i420Size(photo_width, photo_height);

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

/// Runs a command to its end and says whether it succeeded. This waits: the camera is looked
/// for once at the start, and the screen waits for a photo anyway.
fn runToEnd(job: *kit.Job, argv: []const []const u8, timeout_ms: u32) bool {
    if (!job.start(argv, timeout_ms)) return false;
    while (!job.finished()) job.io.sleep(.fromMilliseconds(5), .awake) catch {};
    return job.outcome == .exited and job.code == 0;
}

/// Whether rpicam-vid is there and lists a camera. A CardputerZero Lite has none.
pub fn available(io: std.Io) bool {
    var output: [64 * 1024]u8 = undefined;
    var job: kit.Job = .init(io, &output);
    _ = runToEnd(&job, &.{ "rpicam-vid", "--list-cameras" }, 5000);
    return job.outcome == .exited and std.mem.indexOf(u8, job.output(), "0 : ") != null;
}

pub const Rpicam = struct {
    io: std.Io,
    command: ?kit.Command = null,
    /// The frame that is arriving.
    pending: [frame_size]u8 = undefined,
    filled: usize = 0,
    /// Where the viewfinder's frames and the photo are converted to RGB.
    preview_out: []u8,
    photo_out: []u8,
    /// Where rpicam-still writes the photo: `photo_size` bytes.
    still: []u8,
    latest: ?image.Image = null,
    /// rpicam-vid ended by itself, as it does when the camera is busy or missing.
    ended: bool = false,

    pub fn start(self: *Rpicam) !void {
        self.filled = 0;
        self.ended = false;
        self.command = try .start(self.io, &preview_command, .{});
    }

    pub fn stop(self: *Rpicam) void {
        if (self.command) |*command| command.stop();
        self.command = null;
    }

    /// Reads what has arrived without waiting. Returns true when a new frame is complete.
    pub fn poll(self: *Rpicam) bool {
        const command = if (self.command) |*running| running else return false;
        var complete = false;
        // Up to two frames at a time, so that a slow tick catches up without stalling.
        for (0..2 * frame_size / 4096 + 2) |_| {
            const count = command.read(self.pending[self.filled..]) catch {
                self.ended = true;
                self.stop();
                break;
            };
            if (count == 0) break;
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
        var job: kit.Job = .init(self.io, self.still[0..photo_size]);
        if (!runToEnd(&job, &photo_command, 10_000)) return error.CameraFailed;
        // Stills use the full range, as JPEG does.
        return image.fromI420(job.output(), photo_width, photo_height, .full, self.photo_out);
    }
};

test "a command is run to its end, and a failure or a missing program is no success" {
    if (@import("builtin").os.tag == .windows) return error.SkipZigTest;
    var output: [64]u8 = undefined;
    var job: kit.Job = .init(std.testing.io, &output);
    try std.testing.expect(runToEnd(&job, &.{ "sh", "-c", "echo '0 : imx219'" }, 5000));
    try std.testing.expectEqualStrings("0 : imx219\n", job.output());
    try std.testing.expect(!runToEnd(&job, &.{ "sh", "-c", "exit 3" }, 5000));
    try std.testing.expect(!runToEnd(&job, &.{"qubix-no-such-program"}, 5000));
}
