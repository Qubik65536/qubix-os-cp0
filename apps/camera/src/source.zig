//! Where frames come from. A simulated camera serves a drawn scene or a picture file, for the
//! emulator and the tests. On the device, the built-in camera runs through rpicam-vid and
//! rpicam-still, and a USB webcam through V4L2, which is untested.

const std = @import("std");
const image = @import("image.zig");
const frame_ms = @import("rpicam.zig").frame_ms;
const Rpicam = @import("rpicam.zig").Rpicam;
const scene = @import("scene.zig");
const Webcam = @import("v4l2.zig").Webcam;

/// A camera that shows a still picture. The scene is drawn again for each photo at a larger
/// size than the preview, as a camera's photo has more pixels than its viewfinder.
pub const Simulated = struct {
    preview: image.Image,
    /// The size of a photo of the scene, or null when a picture file is both.
    photo_size: ?image.Size = null,
    photo_out: []u8 = &.{},
    /// For tests: the camera fails, as one that was unplugged does.
    fails: bool = false,

    /// The scene, with its preview drawn into `preview_out`.
    pub fn drawn(preview_out: []u8, preview_size: image.Size, photo_out: []u8, photo_size: image.Size) Simulated {
        return .{
            .preview = scene.draw(preview_out, preview_size.w, preview_size.h),
            .photo_size = photo_size,
            .photo_out = photo_out,
        };
    }

    pub fn capture(self: *Simulated) !image.Image {
        if (self.fails) return error.CameraFailed;
        const size = self.photo_size orelse return self.preview;
        return scene.draw(self.photo_out, size.w, size.h);
    }
};

pub const Source = union(enum) {
    none,
    simulated: *Simulated,
    rpicam: *Rpicam,
    /// `photo_out` keeps the frame of a photo while newer ones arrive.
    /// `path` and `out` open it again when the app is back in front.
    webcam: struct { device: *Webcam, path: []const u8, out: []u8, photo_out: []u8, latest: ?image.Image = null },

    /// The newest frame for the viewfinder.
    pub fn preview(self: Source) ?image.Image {
        return switch (self) {
            .none => null,
            .simulated => |camera| camera.preview,
            .rpicam => |camera| camera.latest,
            .webcam => |camera| camera.latest,
        };
    }

    /// Reads what the camera has sent. Returns true when a new frame arrived.
    pub fn poll(self: *Source) bool {
        switch (self.*) {
            .none, .simulated => return false,
            .rpicam => |camera| return camera.poll(),
            .webcam => |*camera| {
                camera.latest = camera.device.poll() orelse return false;
                return true;
            },
        }
    }

    /// Starts taking a photo, which `captured` gives.
    pub fn beginCapture(self: *Source) !void {
        switch (self.*) {
            .none => return error.NoCamera,
            .simulated, .webcam => {},
            .rpicam => |camera| camera.beginCapture(),
        }
    }

    /// The frame of the photo, at the camera's full size, or null while the camera still takes
    /// it. It stays as it is until the next `beginCapture`.
    pub fn captured(self: *Source) !?image.Image {
        switch (self.*) {
            .none => return error.NoCamera,
            .simulated => |camera| return try camera.capture(),
            .rpicam => |camera| return camera.captured(),
            // A webcam's photo is its newest frame: restarting its stream for a larger one can
            // stall some cameras.
            .webcam => |camera| {
                if (camera.device.ended) return error.CameraFailed;
                const frame = camera.latest orelse return error.NoFrame;
                const copy = camera.photo_out[0..frame.rgb.len];
                @memcpy(copy, frame.rgb);
                return .{ .width = frame.width, .height = frame.height, .rgb = copy };
            },
        }
    }

    /// How often to read the camera, in milliseconds, or null when the picture stands still.
    pub fn interval(self: Source) ?u32 {
        return switch (self) {
            .none, .simulated => null,
            // Each tick draws the screen, so there is one for each frame that can come.
            .rpicam => |camera| if (camera.absent) 0 else if (camera.hasEnded() or !camera.in_front) null else frame_ms,
            .webcam => |camera| if (camera.device.ended or camera.device.closed) null else 50,
        };
    }

    /// Whether the camera stopped by itself, as rpicam-vid does when another app holds the
    /// camera, and a webcam does when it is unplugged. Its last frame is no viewfinder then.
    pub fn ended(self: Source) bool {
        return switch (self) {
            .rpicam => |camera| camera.hasEnded(),
            .webcam => |camera| camera.device.ended,
            else => false,
        };
    }

    /// Whether a built-in camera was looked for and isn't there.
    pub fn absent(self: Source) bool {
        return self == .rpicam and self.rpicam.absent;
    }

    /// Out of the front the camera is free for other programs. Back in front it starts again.
    pub fn focused(self: *Source, on: bool) void {
        switch (self.*) {
            .none, .simulated => {},
            .rpicam => |camera| camera.focused(on),
            .webcam => |*camera| {
                camera.device.close();
                if (!on) return;
                camera.latest = null;
                camera.device.* = Webcam.open(camera.path, camera.out) catch {
                    camera.device.ended = true;
                    return;
                };
            },
        }
    }

    pub fn close(self: *Source) void {
        switch (self.*) {
            .none, .simulated => {},
            .rpicam => |camera| camera.stop(),
            .webcam => |camera| camera.device.close(),
        }
        self.* = .none;
    }
};

var test_preview: [64 * 48 * 3]u8 = undefined;
var test_photo: [128 * 96 * 3]u8 = undefined;

test "the simulated camera takes photos larger than its preview, and can fail" {
    var camera: Simulated = .drawn(&test_preview, .{ .w = 64, .h = 48 }, &test_photo, .{ .w = 128, .h = 96 });
    var source: Source = .{ .simulated = &camera };
    try std.testing.expectEqual(64, source.preview().?.width);
    try source.beginCapture();
    const photo = (try source.captured()).?;
    try std.testing.expectEqual(128, photo.width);
    try std.testing.expectEqual(scene.top_band, photo.at(64, 0));
    try std.testing.expectEqual(null, source.interval());
    try std.testing.expect(!source.poll());
    camera.fails = true;
    try std.testing.expectError(error.CameraFailed, source.captured());
    var nothing: Source = .none;
    try std.testing.expectError(error.NoCamera, nothing.beginCapture());
}
