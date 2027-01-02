//! The built-in camera, through Raspberry Pi's camera tools on top of libcamera. rpicam-vid
//! streams the viewfinder as I420 frames on its standard output. For a photo it stops, and
//! rpicam-still takes one frame of the whole sensor, binned to 1640 by 1232, then the
//! viewfinder starts again. Only one program can hold the camera at a time.
//!
//! On the device the viewfinder runs, and a photo is taken and saved. docs/3-changing-qubix-os/5-hardware.md lists what
//! is left to check, such as the colour range.

const builtin = @import("builtin");
const std = @import("std");
const kit = @import("kit");
const image = @import("image.zig");

/// The smallest size whose third, the largest zoom, still has a pixel for each one of the viewfinder.
pub const preview_width = 704;
pub const preview_height = 528;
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

/// The tools load every plugin that is installed before they open the camera: the encoders take the device a second, and the rest a
/// quarter of one. This app needs none of them, as it takes the pictures as they are. In a folder that isn't there they find none.
const no_libraries = "/nonexistent";
const no_plugins = [_][]const u8{ "--preview-libs", no_libraries, "--post-process-libs", no_libraries };

/// The sensor sends five pictures for six that are asked for, so this gives 30 a second. Without --flush the end of each
/// frame stays in the program until the next one comes, and frames arrive in pairs.
const preview_command = [_][]const u8{
    "rpicam-vid", "--nopreview",                                   "--timeout",   "0",
    "--codec",    "yuv420",                                        "--width",     std.fmt.comptimePrint("{d}", .{preview_width}),
    "--height",   std.fmt.comptimePrint("{d}", .{preview_height}), "--framerate", "36",
    "--output",   "-",                                             "--flush",
} ++ sensor_options;

const photo_command = [_][]const u8{
    "rpicam-still", "--nopreview",                                 "--timeout", "300",
    "--encoding",   "yuv420",                                      "--width",   std.fmt.comptimePrint("{d}", .{photo_width}),
    "--height",     std.fmt.comptimePrint("{d}", .{photo_height}), "--output",  "-",
} ++ sensor_options;

const quick_preview_command = preview_command ++ no_plugins ++ [_][]const u8{ "--encoder-libs", no_libraries };
const quick_photo_command = photo_command ++ no_plugins;

const list_command = [_][]const u8{ "rpicam-vid", "--list-cameras" };

/// How often to look for a new frame, in milliseconds. This is shorter than the time between two frames, so that none waits long.
pub const poll_ms = 10;

/// How long to wait for more of a frame while it is written, and for all of it.
const patience_ms = 3;
const most_waited_ms = 20;

/// What the pipe should hold: a whole frame, so that rpicam-vid doesn't wait for this app in the middle of one. Linux allows this
/// much to everyone.
const pipe_size = 1 << 20;
/// F_SETPIPE_SZ of fcntl.h.
const set_pipe_size = 1031;

/// At most this much is read at a time: all that the pipe can hold, and the rest of a frame.
const most_taken = pipe_size + frame_size;

/// Makes room for a whole frame. With a smaller pipe a frame comes in parts, as elsewhere.
fn widen(command: *const kit.Command) void {
    if (builtin.os.tag != .linux) return;
    const output = command.child.stdout orelse return;
    const linux = std.os.linux;
    const code = linux.errno(linux.fcntl(output.handle, set_pipe_size, pipe_size));
    if (code != .SUCCESS) std.log.info("the pipe of the viewfinder keeps its size: {t}", .{code});
}

pub const Rpicam = struct {
    io: std.Io,
    command: ?kit.Command = null,
    /// The frame that is arriving, and the last whole one.
    frames: [2][frame_size]u8 = undefined,
    arriving: u1 = 0,
    filled: usize = 0,
    /// Where the photo is converted to RGB.
    photo_out: []u8,
    /// Where rpicam-still writes the photo: `photo_size` bytes.
    still: []u8,
    /// The newest whole frame. It stays as it is until the next `poll`.
    latest: ?image.Frame = null,
    /// rpicam-vid ended by itself, as it does when the camera is busy or missing.
    ended: bool = false,
    /// There is no built-in camera, or no camera tools.
    absent: bool = false,
    /// The app is in front. Out of it, the camera is left to other programs.
    in_front: bool = true,
    /// rpicam-still, while it takes a photo.
    taking: ?kit.Job = null,
    /// The list of cameras, asked for when the viewfinder ended without a picture.
    looking: ?kit.Job = null,
    listed: [16 * 1024]u8 = undefined,
    /// The tools don't run without their plugins, as an older version doesn't know how to leave them out. Then they start slowly.
    needs_plugins: bool = false,
    /// For tests: other programs in place of the camera tools. Each is the quick one and the one with plugins.
    preview_programs: [2][]const []const u8 = .{ &quick_preview_command, &preview_command },
    photo_programs: [2][]const []const u8 = .{ &quick_photo_command, &photo_command },
    list_program: []const []const u8 = &list_command,

    /// Starts the viewfinder. The first frame takes the device 0.6 seconds, and 1.6 when the tools aren't in memory.
    pub fn start(self: *Rpicam) void {
        self.filled = 0;
        self.ended = false;
        self.command = kit.Command.start(self.io, self.preview_programs[@intFromBool(self.needs_plugins)], .{}) catch |err| {
            std.log.info("can't start the viewfinder: {t}", .{err});
            self.absent = err == error.FileNotFound;
            self.ended = true;
            return;
        };
        widen(&self.command.?);
    }

    pub fn stop(self: *Rpicam) void {
        if (self.command) |*command| command.stop();
        self.command = null;
        if (self.taking) |*job| job.cancel();
        self.taking = null;
        if (self.looking) |*job| job.cancel();
        self.looking = null;
    }

    /// Lets go of the camera when the app leaves the front, and starts it again when it is back.
    /// A photo that is being taken is finished first.
    pub fn focused(self: *Rpicam, on: bool) void {
        self.in_front = on;
        if (self.taking != null) return;
        self.stop();
        if (!on) return;
        // The old picture would pass for what the camera sees now.
        self.latest = null;
        self.start();
    }

    /// The viewfinder ended without a picture: finds out whether there is a camera at all, as a
    /// CardputerZero Lite has none. If there is, the viewfinder gets a second try with the plugins. After that, another program
    /// holds the camera.
    fn look(self: *Rpicam) void {
        const job = if (self.looking) |*running| running else return;
        if (!job.finished()) return;
        self.absent = job.outcome != .exited or std.mem.indexOf(u8, job.output(), "0 : ") == null;
        self.looking = null;
        if (self.absent) return;
        // The next start is a quick one again, unless the slow one gives a picture.
        self.needs_plugins = !self.needs_plugins;
        if (self.needs_plugins) self.start();
    }

    /// Whether the viewfinder stopped by itself, and it is known why.
    pub fn hasEnded(self: *const Rpicam) bool {
        return self.ended and self.looking == null;
    }

    /// Reads all that has arrived, and keeps only the newest whole frame. Returns true when there is a new one.
    pub fn poll(self: *Rpicam) bool {
        self.look();
        const command = if (self.command) |*running| running else return false;
        var complete = false;
        var taken: usize = 0;
        var waited_ms: u32 = 0;
        var waited_in_all_ms: u32 = 0;
        while (taken < most_taken) {
            const count = command.read(self.frames[self.arriving][self.filled..]) catch {
                self.stop();
                self.ended = true;
                if (self.latest == null and !complete) {
                    self.looking = .init(self.io, &self.listed);
                    _ = self.looking.?.start(self.list_program, 5000);
                }
                break;
            };
            if (count == 0) {
                // The rest of a frame that is being written follows at once. One that stays in parts is left to the next
                // tick, as the keys would wait here too.
                if (complete or taken == 0 or self.filled == 0 or waited_ms == patience_ms or waited_in_all_ms == most_waited_ms) break;
                self.io.sleep(.fromMilliseconds(1), .awake) catch break;
                waited_ms += 1;
                waited_in_all_ms += 1;
                continue;
            }
            waited_ms = 0;
            taken += count;
            self.filled += count;
            if (self.filled == frame_size) {
                self.arriving +%= 1;
                self.filled = 0;
                complete = true;
            }
        }
        if (complete) self.latest = .{ .width = preview_width, .height = preview_height, .format = .i420, .bytes = &self.frames[self.arriving +% 1] };
        return complete;
    }

    /// Stops the viewfinder and starts taking a photo of the whole sensor. `captured` gives it.
    pub fn beginCapture(self: *Rpicam) void {
        self.stop();
        self.taking = .init(self.io, self.still[0..photo_size]);
        _ = self.taking.?.start(self.photo_programs[@intFromBool(self.needs_plugins)], 10_000);
        // Else the 3 MB come a small piece with each tick.
        if (self.taking.?.command) |*command| widen(command);
    }

    /// The photo once it is there, or null before. Then the viewfinder starts again.
    pub fn captured(self: *Rpicam) !?image.Image {
        const job = if (self.taking) |*running| running else return error.CameraFailed;
        if (!job.finished()) return null;
        const output = job.output();
        const is_taken = job.outcome == .exited and job.code == 0;
        self.taking = null;
        // Before the photo is converted, as the camera needs no help to start.
        if (self.in_front) self.start();
        if (!is_taken) return error.CameraFailed;
        // Stills use the full range, as JPEG does.
        return try image.fromI420(output, photo_width, photo_height, .full, self.photo_out);
    }
};

var test_camera: Rpicam = undefined;

/// A camera whose viewfinder is a shell script, in place of rpicam-vid.
fn startScript(script: []const u8) !*Rpicam {
    test_camera = .{ .io = std.testing.io, .photo_out = &.{}, .still = &.{} };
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
        .photo_out = &test_photo,
        .still = &test_still,
        .preview_programs = @splat(&.{ "sleep", "20" }),
        .photo_programs = @splat(&.{ "sh", "-c", std.fmt.comptimePrint("sleep 0.2; head -c {d} /dev/zero", .{photo_size}) }),
    };
    const camera = &test_camera;
    defer camera.stop();
    camera.start();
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
    camera.photo_programs = @splat(&.{ "sh", "-c", "exit 1" });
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

/// Polls until the camera is settled: `condition` holds, or two seconds have passed.
fn pollUntil(camera: *Rpicam, condition: *const fn (*const Rpicam) bool) !void {
    for (0..1000) |_| {
        _ = camera.poll();
        if (condition(camera)) return;
        std.testing.io.sleep(.fromMilliseconds(2), .awake) catch {};
    }
    return error.NeverHappened;
}

fn hasPicture(camera: *const Rpicam) bool {
    return camera.latest != null;
}

test "every picture is one whole frame, and the newest" {
    if (@import("builtin").os.tag == .windows) return error.SkipZigTest;
    // Frames of one colour, each lighter than the one before, cut into pieces that no frame ends with.
    const script = std.fmt.comptimePrint(
        \\for level in 130 140 150 160 170 200 210 220 230 240; do
        \\head -c {d} /dev/zero | LC_ALL=C tr '\0' "\\$level"; done | dd bs=5000 2>/dev/null; sleep 5
    , .{frame_size});
    const camera = try startScript(script);
    defer camera.stop();
    var last: u8 = 0;
    var pictures: usize = 0;
    for (0..400) |_| {
        const is_new = camera.poll();
        if (camera.latest) |picture| {
            const first = picture.bytes[0];
            try std.testing.expect(std.mem.allEqual(u8, picture.bytes, first));
            try std.testing.expectEqual(is_new, first != last);
            if (is_new) pictures += 1;
            last = first;
        }
        std.testing.io.sleep(.fromMilliseconds(3), .awake) catch {};
    }
    try std.testing.expect(pictures > 0);
}

test "after a stall only the newest frame that has arrived shows" {
    if (builtin.os.tag == .windows) return error.SkipZigTest;
    // Two frames that wait, as after a slow moment, and the beginning of a third one, which doesn't go on.
    const script = std.fmt.comptimePrint(
        \\for level in 130 140; do head -c {d} /dev/zero | LC_ALL=C tr '\0' "\\$level"; done; head -c 1000 /dev/zero; sleep 20
    , .{frame_size});
    const camera = try startScript(script);
    defer camera.stop();
    try pollUntil(camera, struct {
        fn check(polled: *const Rpicam) bool {
            return if (polled.latest) |frame| frame.bytes[0] == 0o140 and polled.filled == 1000 else false;
        }
    }.check);
    // The part that waits keeps nobody else waiting.
    const before = std.Io.Clock.awake.now(std.testing.io).toMilliseconds();
    for (0..50) |_| try std.testing.expect(!camera.poll());
    try std.testing.expect(std.Io.Clock.awake.now(std.testing.io).toMilliseconds() - before < 50 * patience_ms);
    try std.testing.expectEqual(0o140, camera.latest.?.bytes[0]);
}

test "out of the front the camera is free, and back in front the viewfinder starts again" {
    if (@import("builtin").os.tag == .windows) return error.SkipZigTest;
    const program = [_][]const u8{ "sh", "-c", std.fmt.comptimePrint("head -c {d} /dev/zero; sleep 20", .{frame_size}) };
    test_camera = .{ .io = std.testing.io, .photo_out = &test_photo, .still = &test_still, .preview_programs = @splat(&program) };
    const camera = &test_camera;
    defer camera.stop();
    camera.start();
    try pollUntil(camera, hasPicture);
    camera.focused(false);
    try std.testing.expectEqual(null, camera.command);
    try std.testing.expect(!camera.poll());
    camera.focused(true);
    try std.testing.expect(camera.command != null);
    try std.testing.expectEqual(null, camera.latest); // starting, not the old picture
    try pollUntil(camera, hasPicture);
    // A photo asked for just before is still taken, and the camera is free after it.
    camera.photo_programs = @splat(&.{ "sh", "-c", std.fmt.comptimePrint("head -c {d} /dev/zero", .{photo_size}) });
    camera.beginCapture();
    camera.focused(false);
    for (0..2000) |_| {
        if (try camera.captured() != null) break;
        std.testing.io.sleep(.fromMilliseconds(2), .awake) catch {};
    } else return error.NoPhoto;
    try std.testing.expectEqual(null, camera.command);
}

test "without a picture, the list of cameras tells a busy camera from none" {
    if (@import("builtin").os.tag == .windows) return error.SkipZigTest;
    for ([_]struct { list: []const u8, absent: bool }{
        .{ .list = "echo 'Available cameras'; echo '0 : imx219 [3280x2464]'", .absent = false },
        .{ .list = "echo 'No cameras available!'", .absent = true },
    }) |case| {
        test_camera = .{
            .io = std.testing.io,
            .photo_out = &.{},
            .still = &.{},
            .preview_programs = @splat(&.{ "sh", "-c", "exit 255" }),
            .list_program = &.{ "sh", "-c", case.list },
        };
        test_camera.start();
        try pollUntil(&test_camera, Rpicam.hasEnded);
        try std.testing.expectEqual(case.absent, test_camera.absent);
        try std.testing.expect(!test_camera.needs_plugins);
    }
    // No camera tools at all.
    test_camera.absent = false;
    test_camera.preview_programs = @splat(&.{"qubix-no-such-program"});
    test_camera.start();
    try std.testing.expect(test_camera.absent);
}

test "tools that don't run without their plugins get them, and keep them" {
    if (builtin.os.tag == .windows) return error.SkipZigTest;
    test_camera = .{
        .io = std.testing.io,
        .photo_out = &test_photo,
        .still = &test_still,
        .preview_programs = .{ &.{ "sh", "-c", "exit 255" }, &.{ "sh", "-c", std.fmt.comptimePrint("head -c {d} /dev/zero; sleep 20", .{frame_size}) } },
        .photo_programs = .{ &.{ "sh", "-c", "exit 255" }, &.{ "sh", "-c", std.fmt.comptimePrint("head -c {d} /dev/zero", .{photo_size}) } },
        .list_program = &.{ "sh", "-c", "echo '0 : imx219 [3280x2464]'" },
    };
    const camera = &test_camera;
    defer camera.stop();
    camera.start();
    for (0..2000) |_| {
        _ = camera.poll();
        try std.testing.expect(!camera.hasEnded()); // never said to have stopped meanwhile
        if (camera.latest != null) break;
        std.testing.io.sleep(.fromMilliseconds(2), .awake) catch {};
    } else return error.NoPicture;
    camera.beginCapture();
    for (0..2000) |_| {
        if (try camera.captured() != null) break;
        std.testing.io.sleep(.fromMilliseconds(2), .awake) catch {};
    } else return error.NoPhoto;
    try std.testing.expect(camera.needs_plugins);
}

/// The value after an option of a command.
fn optionValue(command: []const []const u8, option: []const u8) ![]const u8 {
    for (command[0 .. command.len - 1], command[1..]) |argument, next| if (std.mem.eql(u8, argument, option)) return next;
    return error.NoOption;
}

test "the viewfinder and the photo are turned the right way up, and read the sensor in the same way" {
    for ([_][]const []const u8{ &preview_command, &photo_command, &quick_preview_command, &quick_photo_command }) |command| {
        try std.testing.expectEqualStrings("180", try optionValue(command, "--rotation"));
        try std.testing.expectEqualStrings("1640:1232:10:P", try optionValue(command, "--mode"));
    }
}
