//! The built-in camera, through Raspberry Pi's camera tools on top of libcamera. rpicam-vid
//! streams the viewfinder as I420 frames on its standard output. For a photo it stops, and
//! rpicam-still takes one frame of the whole sensor, binned to 1640 by 1232, then the
//! viewfinder starts again. Only one program can hold the camera at a time.
//!
//! On the device the viewfinder runs, and a photo is taken and saved. docs/device.md lists what
//! is left to check, such as the colour range.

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

/// Both commands read the sensor in the same way, so that the framing you see is what you save.
/// Left to themselves, the tools would pick the sensor's 640 by 480 mode for the viewfinder, which
/// reads only the middle of it. Without the turn by 180 degrees the picture of the CardputerZero
/// is upside down.
const sensor_options = [_][]const u8{ "--mode", "1640:1232:10:P", "--rotation", "180" };

const preview_command = [_][]const u8{
    "rpicam-vid", "--nopreview",                                   "--timeout",   "0",
    "--codec",    "yuv420",                                        "--width",     std.fmt.comptimePrint("{d}", .{preview_width}),
    "--height",   std.fmt.comptimePrint("{d}", .{preview_height}), "--framerate", "15",
    "--output",   "-",
} ++ sensor_options;

const photo_command = [_][]const u8{
    "rpicam-still", "--nopreview",                                 "--timeout", "300",
    "--encoding",   "yuv420",                                      "--width",   std.fmt.comptimePrint("{d}", .{photo_width}),
    "--height",     std.fmt.comptimePrint("{d}", .{photo_height}), "--output",  "-",
} ++ sensor_options;

/// How long a tick may wait for the rest of a frame that has begun to arrive.
const patience_ms = 20;

/// Runs a command to its end and says whether it succeeded. This waits, so it is only for the
/// start of the app, which looks for the camera once.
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
    /// rpicam-still, while it takes a photo.
    taking: ?kit.Job = null,
    /// For tests: other programs in place of the camera tools.
    preview_program: []const []const u8 = &preview_command,
    photo_program: []const []const u8 = &photo_command,

    pub fn start(self: *Rpicam) !void {
        self.filled = 0;
        self.ended = false;
        self.command = try .start(self.io, self.preview_program, .{});
    }

    pub fn stop(self: *Rpicam) void {
        if (self.command) |*command| command.stop();
        self.command = null;
        if (self.taking) |*job| job.cancel();
        self.taking = null;
    }

    /// Reads what has arrived. Returns true when a new frame is complete.
    pub fn poll(self: *Rpicam) bool {
        const command = if (self.command) |*running| running else return false;
        var complete = false;
        var waited_ms: u32 = 0;
        // Up to two frames at a time, so that a slow tick catches up without stalling.
        for (0..2 * frame_size / 4096 + 2) |_| {
            const count = command.read(self.pending[self.filled..]) catch {
                self.ended = true;
                self.stop();
                break;
            };
            if (count == 0) {
                // A pipe holds 64 KB, a seventh of a frame. The rest follows as soon as there is
                // room; left to later ticks, a frame would take seven of them.
                if (complete or self.filled == 0 or waited_ms == patience_ms) break;
                self.io.sleep(.fromMilliseconds(1), .awake) catch break;
                waited_ms += 1;
                continue;
            }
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

    /// Stops the viewfinder and starts taking a photo of the whole sensor. `captured` gives it.
    pub fn beginCapture(self: *Rpicam) void {
        self.stop();
        self.taking = .init(self.io, self.still[0..photo_size]);
        _ = self.taking.?.start(self.photo_program, 10_000);
    }

    /// The photo once it is there, or null before. Then the viewfinder starts again.
    pub fn captured(self: *Rpicam) !?image.Image {
        const job = if (self.taking) |*running| running else return error.CameraFailed;
        if (!job.finished()) return null;
        defer {
            self.taking = null;
            self.start() catch {
                self.ended = true;
            };
        }
        if (job.outcome != .exited or job.code != 0) return error.CameraFailed;
        // Stills use the full range, as JPEG does.
        return try image.fromI420(job.output(), photo_width, photo_height, .full, self.photo_out);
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

var test_camera: Rpicam = undefined;
var test_preview: [preview_width * preview_height * 3]u8 = undefined;

/// A camera whose viewfinder is a shell script, in place of rpicam-vid.
fn startScript(script: []const u8) !*Rpicam {
    test_camera = .{ .io = std.testing.io, .preview_out = &test_preview, .photo_out = &.{}, .still = &.{} };
    test_camera.command = try .start(std.testing.io, &.{ "sh", "-c", script }, .{});
    return &test_camera;
}

test "a frame larger than the pipe arrives within a tick" {
    if (@import("builtin").os.tag == .windows) return error.SkipZigTest;
    const camera = try startScript(std.fmt.comptimePrint("while :; do head -c {d} /dev/zero; sleep 0.05; done", .{frame_size}));
    defer camera.stop();
    var frames: usize = 0;
    for (0..12) |_| {
        std.testing.io.sleep(.fromMilliseconds(50), .awake) catch {};
        if (camera.poll()) frames += 1;
    }
    try std.testing.expect(frames >= 6);
}

test "a viewfinder that stops after its first frames has ended" {
    if (@import("builtin").os.tag == .windows) return error.SkipZigTest;
    const camera = try startScript(std.fmt.comptimePrint("head -c {d} /dev/zero", .{frame_size}));
    defer camera.stop();
    for (0..1000) |_| {
        _ = camera.poll();
        if (camera.ended) break;
        std.testing.io.sleep(.fromMilliseconds(2), .awake) catch {};
    }
    try std.testing.expect(camera.latest != null);
    const source: @import("source.zig").Source = .{ .rpicam = camera };
    try std.testing.expect(source.ended());
}

var test_still: [photo_size]u8 = undefined;
var test_photo: [photo_width * photo_height * 3]u8 = undefined;

test "a photo is taken while the screen goes on, and then the viewfinder starts again" {
    if (@import("builtin").os.tag == .windows) return error.SkipZigTest;
    test_camera = .{
        .io = std.testing.io,
        .preview_out = &test_preview,
        .photo_out = &test_photo,
        .still = &test_still,
        .preview_program = &.{ "sleep", "20" },
        .photo_program = &.{ "sh", "-c", std.fmt.comptimePrint("sleep 0.2; head -c {d} /dev/zero", .{photo_size}) },
    };
    const camera = &test_camera;
    defer camera.stop();
    try camera.start();
    camera.beginCapture();
    try std.testing.expectEqual(null, camera.command);
    try std.testing.expectEqual(null, try camera.captured());
    const photo = for (0..2000) |_| {
        if (try camera.captured()) |photo| break photo;
        std.testing.io.sleep(.fromMilliseconds(5), .awake) catch {};
    } else return error.NoPhoto;
    try std.testing.expectEqual(photo_width, photo.width);
    try std.testing.expect(camera.command != null);
    // One that fails says so, and the viewfinder comes back too.
    camera.photo_program = &.{ "sh", "-c", "exit 1" };
    camera.beginCapture();
    for (0..2000) |_| {
        const nothing = camera.captured() catch |err| {
            try std.testing.expectEqual(error.CameraFailed, err);
            break;
        };
        try std.testing.expectEqual(null, nothing);
        std.testing.io.sleep(.fromMilliseconds(5), .awake) catch {};
    } else return error.NoFailure;
    try std.testing.expect(camera.command != null);
}

/// The value after an option of a command.
fn optionValue(command: []const []const u8, option: []const u8) ![]const u8 {
    for (command[0 .. command.len - 1], command[1..]) |argument, next| if (std.mem.eql(u8, argument, option)) return next;
    return error.NoOption;
}

test "the viewfinder and the photo are turned the right way up, and read the sensor in the same way" {
    for ([_][]const []const u8{ &preview_command, &photo_command }) |command| {
        try std.testing.expectEqualStrings("180", try optionValue(command, "--rotation"));
        try std.testing.expectEqualStrings("1640:1232:10:P", try optionValue(command, "--mode"));
    }
}
