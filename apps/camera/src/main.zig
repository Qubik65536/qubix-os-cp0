//! Camera: photos from the built-in camera or a USB webcam, and Gallery to look at them.
//!
//! QUBIX_CAMERA chooses the camera: "scene" for a drawn test scene, the path of a PNG picture,
//! "rpicam" for the built-in camera, or a V4L2 device such as /dev/video1 for a webcam. Without
//! it, the app looks for a camera on the device and shows the scene in the emulator. Photos go
//! to photos in QUBIX_HOME, or else in HOME, named by the local time: TZ, else /etc/localtime.

const std = @import("std");
const kit = @import("kit");
const image = @import("image.zig");
const photos = @import("photos.zig");
const rpicam = @import("rpicam.zig");
const screen = @import("screen.zig");
const sources = @import("source.zig");
const v4l2 = @import("v4l2.zig");

// Too large for the stack: the frames, and the photo at the camera's full size.
var camera: screen.Camera = undefined;
var preview_frame: [screen.scene_preview.w * screen.scene_preview.h * 3]u8 = undefined;
var photo_frame: [image.max_pixels * 3]u8 = undefined;
var still_frame: [rpicam.photo_size]u8 = undefined;
var simulated: sources.Simulated = undefined;
var built_in: rpicam.Rpicam = undefined;
var webcam: v4l2.Webcam = undefined;

/// A picture file as the camera's frame, at its own size.
fn openPicture(io: std.Io, path: []const u8) !sources.Source {
    var sink: image.Copy = .{ .out = &photo_frame };
    try photos.readPicture(io, std.Io.Dir.cwd(), path, &screen.work, &sink);
    simulated = .{ .preview = sink.image() };
    return .{ .simulated = &simulated };
}

fn openRpicam(io: std.Io) !sources.Source {
    if (!rpicam.available(io)) return error.NoCamera;
    built_in = .{ .io = io, .preview_out = &preview_frame, .photo_out = &photo_frame, .still = &still_frame };
    try built_in.start();
    return .{ .rpicam = &built_in };
}

fn openWebcam(path: []const u8) !sources.Source {
    webcam = try .open(path, &preview_frame);
    return .{ .webcam = .{ .device = &webcam, .photo_out = &photo_frame } };
}

/// The built-in camera first, then the first webcam that sends YUYV.
fn findCamera(io: std.Io) sources.Source {
    if (openRpicam(io)) |source| return source else |err| std.log.info("no built-in camera: {t}", .{err});
    var path_buffer: [32]u8 = undefined;
    for (0..10) |number| {
        const path = std.fmt.bufPrint(&path_buffer, "/dev/video{d}", .{number}) catch unreachable;
        if (openWebcam(path)) |source| return source else |_| {}
    }
    return .none;
}

fn openSource(io: std.Io, environment: *const std.process.Environ.Map) sources.Source {
    const chosen = environment.get("QUBIX_CAMERA") orelse {
        // The emulator sets QUBIX_FRAMEBUFFER. It has no camera of its own.
        if (environment.get("QUBIX_FRAMEBUFFER") != null) return sceneSource();
        return findCamera(io);
    };
    if (std.mem.eql(u8, chosen, "scene")) return sceneSource();
    const result = if (std.mem.eql(u8, chosen, "rpicam"))
        openRpicam(io)
    else if (std.mem.startsWith(u8, chosen, "/dev/"))
        openWebcam(chosen)
    else
        openPicture(io, chosen);
    return result catch |err| {
        std.log.info("can't use {s}: {t}", .{ chosen, err });
        return .none;
    };
}

fn sceneSource() sources.Source {
    simulated = .drawn(&preview_frame, screen.scene_preview, &photo_frame, screen.scene_photo);
    return .{ .simulated = &simulated };
}

pub fn main(init: std.process.Init) !void {
    const environment = init.environ_map;
    const home = kit.paths.home(environment) orelse ".";
    camera = .{ .io = init.io, .home = home, .source = openSource(init.io, environment), .zone = .load(init.io, environment) };
    defer camera.close();
    camera.readFolder();
    try kit.run(init, &camera);
}

test {
    _ = @import("image.zig");
    _ = @import("photos.zig");
    _ = @import("png.zig");
    _ = @import("rpicam.zig");
    _ = @import("scene.zig");
    _ = @import("screen.zig");
    _ = @import("source.zig");
    _ = @import("v4l2.zig");
}
