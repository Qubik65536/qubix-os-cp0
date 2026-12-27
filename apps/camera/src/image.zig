//! Pictures as rows of RGB triples, and the maths that frames them: zoom and pan, fitting a
//! picture into a box, scaling, and converting camera frames from YUV to RGB.

const std = @import("std");

/// Room for the largest picture the app takes or opens: 2048 by 1536, or as many pixels in
/// another shape. The full-sensor photo of the camera, 1640 by 1232, fits.
pub const max_pixels = 2048 * 1536;
pub const max_width = 4096;

pub const Image = struct {
    width: usize,
    height: usize,
    /// width * height triples, row by row.
    rgb: []const u8,

    pub fn at(self: Image, x: usize, y: usize) [3]u8 {
        return self.rgb[(y * self.width + x) * 3 ..][0..3].*;
    }
};

/// A rectangle of a picture, in its pixels.
pub const Crop = struct { x: usize, y: usize, w: usize, h: usize };

pub const Size = struct { w: usize, h: usize };

/// Zoom in tenths: 10 is 1x and 30 is 3x, as on the scale beside the viewfinder.
pub const min_zoom = 10;
pub const max_zoom = 30;

/// Where the crop starts so that its middle is at `centre` thousandths of `length`, kept
/// inside. Rounded to the nearest pixel.
fn place(centre: u16, length: usize, part: usize) usize {
    const twice: i64 = @as(i64, centre) * @as(i64, @intCast(length)) * 2 - @as(i64, @intCast(part)) * 1000;
    const start = @divFloor(twice + 1000, 2000);
    return @intCast(std.math.clamp(start, 0, @as(i64, @intCast(length - part))));
}

/// What the viewfinder frames: how far it zooms in, and where. The same view crops the preview
/// and the photo, whatever their sizes, so that the framing you see is what you save.
pub const View = struct {
    zoom: u8 = min_zoom,
    /// The middle of the crop, in thousandths of the frame's width and height.
    centre_x: u16 = 500,
    centre_y: u16 = 500,

    /// Half the crop, in thousandths of the frame.
    fn half(self: View) u16 {
        return @intCast((5000 + @as(u32, self.zoom) / 2) / self.zoom);
    }

    /// Keeps the middle where the whole crop stays inside the frame.
    fn keepInside(self: *View) void {
        const reach = self.half();
        self.centre_x = std.math.clamp(self.centre_x, reach, 1000 - reach);
        self.centre_y = std.math.clamp(self.centre_y, reach, 1000 - reach);
    }

    /// Zooms in (positive) or out by tenths, within 1x and 3x.
    pub fn zoomBy(self: *View, tenths: i8) void {
        self.zoom = @intCast(std.math.clamp(@as(i16, self.zoom) + tenths, min_zoom, max_zoom));
        self.keepInside();
    }

    /// Moves the middle by a quarter of the crop. At 1x the whole frame shows, so it stays.
    pub fn pan(self: *View, dx: i8, dy: i8) void {
        const step: i32 = self.half() / 2;
        self.centre_x = @intCast(std.math.clamp(@as(i32, self.centre_x) + dx * step, 0, 1000));
        self.centre_y = @intCast(std.math.clamp(@as(i32, self.centre_y) + dy * step, 0, 1000));
        self.keepInside();
    }

    /// The part of a frame of this size that the view shows.
    pub fn crop(self: View, width: usize, height: usize) Crop {
        const w = std.math.clamp((width * 10 + self.zoom / 2) / self.zoom, 1, width);
        const h = std.math.clamp((height * 10 + self.zoom / 2) / self.zoom, 1, height);
        return .{ .x = place(self.centre_x, width, w), .y = place(self.centre_y, height, h), .w = w, .h = h };
    }
};

/// The largest size with the proportions of `picture` that fits in `box`.
pub fn fit(picture: Size, box: Size) Size {
    if (picture.w == 0 or picture.h == 0) return .{ .w = 0, .h = 0 };
    if (picture.w * box.h >= picture.h * box.w) {
        return .{ .w = box.w, .h = @max(1, (picture.h * box.w + picture.w / 2) / picture.w) };
    }
    return .{ .w = @max(1, (picture.w * box.h + picture.h / 2) / picture.h), .h = box.h };
}

/// Scales part of a picture to `w` by `h`. Each pixel is the average of the pixels it covers,
/// so a large frame doesn't shimmer in the small viewfinder.
pub fn scale(source: Image, area: Crop, out: []u8, w: usize, h: usize) void {
    std.debug.assert(out.len >= w * h * 3);
    for (0..h) |oy| {
        const y0 = area.y + oy * area.h / h;
        const y1 = @max(y0 + 1, area.y + (oy + 1) * area.h / h);
        for (0..w) |ox| {
            const x0 = area.x + ox * area.w / w;
            const x1 = @max(x0 + 1, area.x + (ox + 1) * area.w / w);
            var sums: [3]u32 = .{ 0, 0, 0 };
            for (y0..y1) |y| {
                const row = source.rgb[(y * source.width + x0) * 3 .. (y * source.width + x1) * 3];
                var at: usize = 0;
                while (at < row.len) : (at += 3) {
                    sums[0] += row[at];
                    sums[1] += row[at + 1];
                    sums[2] += row[at + 2];
                }
            }
            const count: u32 = @intCast((y1 - y0) * (x1 - x0));
            for (out[(oy * w + ox) * 3 ..][0..3], sums) |*channel, sum| channel.* = @intCast((sum + count / 2) / count);
        }
    }
}

/// Copies a picture as its rows arrive, as when a picture file is read.
pub const Copy = struct {
    out: []u8,
    width: usize = 0,
    height: usize = 0,

    pub fn begin(self: *Copy, width: usize, height: usize) !void {
        if (width * height * 3 > self.out.len) return error.TooLarge;
        self.width = width;
        self.height = height;
    }

    pub fn row(self: *Copy, y: usize, rgb: []const u8) void {
        @memcpy(self.out[y * self.width * 3 ..][0 .. self.width * 3], rgb);
    }

    pub fn image(self: *const Copy) Image {
        return .{ .width = self.width, .height = self.height, .rgb = self.out[0 .. self.width * self.height * 3] };
    }
};

/// Scales a picture down to fit a box as its rows arrive, so that a large photo can be shown
/// without room for all of it. A picture smaller than the box keeps its size.
pub fn Shrink(comptime box: Size) type {
    return struct {
        const Self = @This();

        width: usize = 0,
        height: usize = 0,
        size: Size = .{ .w = 0, .h = 0 },
        sums: [box.w * box.h * 3]u32 = undefined,
        rows: [box.h]u32 = undefined,
        out: [box.w * box.h * 3]u8 = undefined,

        pub fn begin(self: *Self, width: usize, height: usize) !void {
            if (width == 0 or height == 0) return error.Empty;
            const fitted = fit(.{ .w = width, .h = height }, box);
            self.width = width;
            self.height = height;
            self.size = .{ .w = @min(fitted.w, width), .h = @min(fitted.h, height) };
            @memset(self.sums[0 .. self.size.w * self.size.h * 3], 0);
            @memset(self.rows[0..self.size.h], 0);
        }

        pub fn row(self: *Self, y: usize, rgb: []const u8) void {
            // The output row whose block holds this row, in the blocks that scale() uses.
            var oy = y * self.size.h / self.height;
            while (oy + 1 < self.size.h and (oy + 1) * self.height / self.size.h <= y) oy += 1;
            while (oy > 0 and oy * self.height / self.size.h > y) oy -= 1;
            self.rows[oy] += 1;
            const sums = self.sums[oy * self.size.w * 3 ..];
            for (0..self.size.w) |ox| {
                const x0 = ox * self.width / self.size.w;
                const x1 = @max(x0 + 1, (ox + 1) * self.width / self.size.w);
                for (x0..x1) |x| for (0..3) |channel| {
                    sums[ox * 3 + channel] += rgb[x * 3 + channel];
                };
            }
        }

        /// The picture, once every row has arrived.
        pub fn image(self: *Self) Image {
            for (0..self.size.h) |oy| for (0..self.size.w) |ox| {
                const x0 = ox * self.width / self.size.w;
                const x1 = @max(x0 + 1, (ox + 1) * self.width / self.size.w);
                const count: u32 = @max(1, self.rows[oy] * @as(u32, @intCast(x1 - x0)));
                const at = (oy * self.size.w + ox) * 3;
                for (0..3) |channel| self.out[at + channel] = @intCast((self.sums[at + channel] + count / 2) / count);
            };
            return .{ .width = self.size.w, .height = self.size.h, .rgb = self.out[0 .. self.size.w * self.size.h * 3] };
        }
    };
}

/// How a camera spreads Y, U and V over the byte. Photos from the sensor use all of it; video
/// and most webcams keep Y within 16 to 235.
pub const Range = enum { full, limited };

fn clampByte(value: i32) u8 {
    return @intCast(std.math.clamp(value >> 16, 0, 255));
}

/// One pixel from Y, U and V with the BT.601 matrix, in fixed point with 16 bits after the point.
pub fn toRgb(y: u8, u: u8, v: u8, range: Range) [3]u8 {
    const d: i32 = @as(i32, u) - 128;
    const e: i32 = @as(i32, v) - 128;
    const half = 1 << 15;
    return switch (range) {
        .full => blk: {
            const c: i32 = @as(i32, y) << 16;
            break :blk .{ clampByte(c + 91881 * e + half), clampByte(c - 22554 * d - 46802 * e + half), clampByte(c + 116130 * d + half) };
        },
        .limited => blk: {
            const c: i32 = (@as(i32, y) - 16) * 76309;
            break :blk .{ clampByte(c + 104597 * e + half), clampByte(c - 25675 * d - 53279 * e + half), clampByte(c + 132201 * d + half) };
        },
    };
}

/// Bytes of a YUV 4:2:0 frame in three planes, I420: Y, then U and V at half the width and height.
pub fn i420Size(width: usize, height: usize) usize {
    return width * height + 2 * ((width + 1) / 2) * ((height + 1) / 2);
}

/// A frame as a camera sent it. A viewfinder converts only the part that it shows, and only as large as it shows it.
pub const Frame = struct {
    width: usize,
    height: usize,
    format: enum { rgb, i420, yuyv },
    bytes: []const u8,

    pub fn of(picture: Image) Frame {
        return .{ .width = picture.width, .height = picture.height, .format = .rgb, .bytes = picture.rgb };
    }

    /// Adds up Y over some pixels, and U and V over the blocks of two that they are in. Returns the averages.
    fn average(self: Frame, x0: usize, x1: usize, y0: usize, y1: usize) [3]u8 {
        var sums: [3]u32 = .{ 0, 0, 0 };
        var chroma_count: u32 = 0;
        const from = x0 / 2;
        const to = (x1 + 1) / 2;
        if (self.format == .i420) {
            for (y0..y1) |y| for (self.bytes[y * self.width + x0 .. y * self.width + x1]) |luma| {
                sums[0] += luma;
            };
            const chroma_width = (self.width + 1) / 2;
            const u_plane = self.width * self.height;
            const v_plane = u_plane + chroma_width * ((self.height + 1) / 2);
            for (y0 / 2..(y1 + 1) / 2) |y| {
                const row = y * chroma_width;
                for (self.bytes[u_plane + row + from .. u_plane + row + to], self.bytes[v_plane + row + from .. v_plane + row + to]) |u, v| {
                    sums[1] += u;
                    sums[2] += v;
                }
                chroma_count += @intCast(to - from);
            }
        } else for (y0..y1) |y| {
            const row = self.bytes[y * self.width * 2 ..][0 .. self.width * 2];
            for (x0..x1) |x| sums[0] += row[x * 2];
            for (from..to) |pair| {
                sums[1] += row[pair * 4 + 1];
                sums[2] += row[pair * 4 + 3];
            }
            chroma_count += @intCast(to - from);
        }
        const count: u32 = @intCast((x1 - x0) * (y1 - y0));
        return .{ @intCast((sums[0] + count / 2) / count), @intCast((sums[1] + chroma_count / 2) / chroma_count), @intCast((sums[2] + chroma_count / 2) / chroma_count) };
    }

    /// As `scale`, and in the same blocks. What a camera sends has video levels.
    pub fn scaled(self: Frame, area: Crop, out: []u8, w: usize, h: usize) void {
        if (self.format == .rgb) return scale(.{ .width = self.width, .height = self.height, .rgb = self.bytes }, area, out, w, h);
        std.debug.assert(out.len >= w * h * 3);
        for (0..h) |oy| {
            const y0 = area.y + oy * area.h / h;
            const y1 = @max(y0 + 1, area.y + (oy + 1) * area.h / h);
            for (0..w) |ox| {
                const x0 = area.x + ox * area.w / w;
                const x1 = @max(x0 + 1, area.x + (ox + 1) * area.w / w);
                const yuv = self.average(x0, x1, y0, y1);
                out[(oy * w + ox) * 3 ..][0..3].* = toRgb(yuv[0], yuv[1], yuv[2], .limited);
            }
        }
    }
};

/// Converts an I420 frame, as rpicam-still writes it.
pub fn fromI420(frame: []const u8, width: usize, height: usize, range: Range, out: []u8) !Image {
    if (frame.len < i420Size(width, height)) return error.ShortFrame;
    if (out.len < width * height * 3) return error.TooLarge;
    const chroma_width = (width + 1) / 2;
    const u_plane = frame[width * height ..];
    const v_plane = u_plane[chroma_width * ((height + 1) / 2) ..];
    for (0..height) |y| for (0..width) |x| {
        const chroma = (y / 2) * chroma_width + x / 2;
        out[(y * width + x) * 3 ..][0..3].* = toRgb(frame[y * width + x], u_plane[chroma], v_plane[chroma], range);
    };
    return .{ .width = width, .height = height, .rgb = out[0 .. width * height * 3] };
}

/// Converts a packed YUYV frame, as USB webcams send it: Y0 U Y1 V for each two pixels.
pub fn fromYuyv(frame: []const u8, width: usize, height: usize, range: Range, out: []u8) !Image {
    if (width % 2 != 0 or frame.len < width * height * 2) return error.ShortFrame;
    if (out.len < width * height * 3) return error.TooLarge;
    var pair: usize = 0;
    while (pair < width * height / 2) : (pair += 1) {
        const bytes = frame[pair * 4 ..][0..4];
        out[pair * 6 ..][0..3].* = toRgb(bytes[0], bytes[1], bytes[3], range);
        out[pair * 6 + 3 ..][0..3].* = toRgb(bytes[2], bytes[1], bytes[3], range);
    }
    return .{ .width = width, .height = height, .rgb = out[0 .. width * height * 3] };
}

test "at 1x the crop is the whole frame, whatever its size" {
    const view: View = .{};
    for ([_]Size{ .{ .w = 640, .h = 480 }, .{ .w = 1640, .h = 1232 }, .{ .w = 3, .h = 2 }, .{ .w = 1920, .h = 1080 } }) |size| {
        try std.testing.expectEqual(Crop{ .x = 0, .y = 0, .w = size.w, .h = size.h }, view.crop(size.w, size.h));
    }
}

test "zoom stays between 1x and 3x, and crops the middle" {
    var view: View = .{};
    view.zoomBy(-5);
    try std.testing.expectEqual(min_zoom, view.zoom);
    view.zoomBy(10);
    try std.testing.expectEqual(Crop{ .x = 160, .y = 120, .w = 320, .h = 240 }, view.crop(640, 480));
    for (0..40) |_| view.zoomBy(1);
    try std.testing.expectEqual(max_zoom, view.zoom);
    // The middle is at 320, so the crop starts at 213.5, rounded up.
    try std.testing.expectEqual(Crop{ .x = 214, .y = 160, .w = 213, .h = 160 }, view.crop(640, 480));
}

test "panning moves the crop and stops at each edge" {
    var view: View = .{};
    view.pan(1, 1);
    try std.testing.expectEqual(Crop{ .x = 0, .y = 0, .w = 640, .h = 480 }, view.crop(640, 480)); // nothing to pan at 1x
    view.zoomBy(10);
    view.pan(1, 0);
    try std.testing.expectEqual(Crop{ .x = 240, .y = 120, .w = 320, .h = 240 }, view.crop(640, 480));
    for (0..10) |_| view.pan(1, -1);
    try std.testing.expectEqual(Crop{ .x = 320, .y = 0, .w = 320, .h = 240 }, view.crop(640, 480));
    for (0..10) |_| view.pan(-1, 1);
    try std.testing.expectEqual(Crop{ .x = 0, .y = 240, .w = 320, .h = 240 }, view.crop(640, 480));
    // Zooming out keeps the crop inside the frame.
    view.zoomBy(-10);
    try std.testing.expectEqual(Crop{ .x = 0, .y = 0, .w = 640, .h = 480 }, view.crop(640, 480));
}

test "the preview and the photo get the same part of the frame" {
    var prng: std.Random.DefaultPrng = .init(21);
    const random = prng.random();
    var view: View = .{};
    for (0..500) |_| {
        if (random.boolean()) view.zoomBy(random.intRangeAtMost(i8, -3, 3)) else view.pan(random.intRangeAtMost(i8, -1, 1), random.intRangeAtMost(i8, -1, 1));
        const small = view.crop(640, 480);
        const large = view.crop(1640, 1232);
        // Within a pixel of the small frame, in each direction.
        for ([_][2]usize{ .{ small.x, large.x }, .{ small.x + small.w, large.x + large.w } }) |pair| {
            try std.testing.expect(@abs(@as(f64, @floatFromInt(pair[0])) / 640 - @as(f64, @floatFromInt(pair[1])) / 1640) <= 1.0 / 640.0);
        }
        for ([_][2]usize{ .{ small.y, large.y }, .{ small.y + small.h, large.y + large.h } }) |pair| {
            try std.testing.expect(@abs(@as(f64, @floatFromInt(pair[0])) / 480 - @as(f64, @floatFromInt(pair[1])) / 1232) <= 1.0 / 480.0);
        }
    }
}

test "a picture fits a box with its proportions" {
    try std.testing.expectEqual(Size{ .w = 226, .h = 170 }, fit(.{ .w = 640, .h = 480 }, .{ .w = 226, .h = 170 }));
    try std.testing.expectEqual(Size{ .w = 226, .h = 127 }, fit(.{ .w = 1920, .h = 1080 }, .{ .w = 226, .h = 170 }));
    try std.testing.expectEqual(Size{ .w = 178, .h = 134 }, fit(.{ .w = 1640, .h = 1232 }, .{ .w = 320, .h = 134 }));
    try std.testing.expectEqual(Size{ .w = 1, .h = 170 }, fit(.{ .w = 1, .h = 1000 }, .{ .w = 226, .h = 170 }));
}

test "scaling averages the pixels each one covers, and repeats them when it grows" {
    // A 4 by 2 picture: two dark pixels and two bright ones on each row.
    const rgb = [_]u8{ 0, 0, 0, 10, 10, 10, 200, 200, 200, 210, 210, 210, 0, 0, 0, 10, 10, 10, 200, 200, 200, 210, 210, 210 };
    const picture: Image = .{ .width = 4, .height = 2, .rgb = &rgb };
    var out: [8 * 4 * 3]u8 = undefined;
    scale(picture, .{ .x = 0, .y = 0, .w = 4, .h = 2 }, &out, 2, 1);
    try std.testing.expectEqualSlices(u8, &.{ 5, 5, 5, 205, 205, 205 }, out[0..6]);
    scale(picture, .{ .x = 2, .y = 0, .w = 2, .h = 1 }, &out, 4, 2);
    try std.testing.expectEqualSlices(u8, &.{ 200, 200, 200, 200, 200, 200, 210, 210, 210, 210, 210, 210 }, out[0..12]);
}

var test_shrink: Shrink(.{ .w = 8, .h = 6 }) = .{};

test "shrinking rows as they arrive gives what scaling the whole picture gives" {
    var rgb: [32 * 24 * 3]u8 = undefined;
    for (&rgb, 0..) |*byte, index| byte.* = @intCast((index * 7) % 256);
    const picture: Image = .{ .width = 32, .height = 24, .rgb = &rgb };
    try test_shrink.begin(32, 24);
    for (0..24) |y| test_shrink.row(y, rgb[y * 32 * 3 ..][0 .. 32 * 3]);
    const shrunk = test_shrink.image();
    try std.testing.expectEqual(8, shrunk.width);
    var scaled: [8 * 6 * 3]u8 = undefined;
    scale(picture, .{ .x = 0, .y = 0, .w = 32, .h = 24 }, &scaled, 8, 6);
    try std.testing.expectEqualSlices(u8, &scaled, shrunk.rgb);
    // A small picture keeps its size.
    try test_shrink.begin(4, 3);
    try std.testing.expectEqual(Size{ .w = 4, .h = 3 }, test_shrink.size);
}

test "YUV becomes RGB in both ranges" {
    try std.testing.expectEqual([3]u8{ 128, 128, 128 }, toRgb(128, 128, 128, .full));
    try std.testing.expectEqual([3]u8{ 255, 255, 255 }, toRgb(235, 128, 128, .limited));
    try std.testing.expectEqual([3]u8{ 0, 0, 0 }, toRgb(16, 128, 128, .limited));
    // Pure red, green and blue in BT.601, full range: within one step after rounding.
    const cases = [_]struct { yuv: [3]u8, rgb: [3]u8 }{
        .{ .yuv = .{ 76, 85, 255 }, .rgb = .{ 255, 0, 0 } },
        .{ .yuv = .{ 150, 44, 21 }, .rgb = .{ 0, 255, 0 } },
        .{ .yuv = .{ 29, 255, 107 }, .rgb = .{ 0, 0, 255 } },
    };
    for (cases) |case| {
        const rgb = toRgb(case.yuv[0], case.yuv[1], case.yuv[2], .full);
        for (rgb, case.rgb) |got, want| try std.testing.expect(@abs(@as(i16, got) - want) <= 2);
    }
}

test "the part of a frame that is shown looks as when the whole one is converted first" {
    const w = 64;
    const h = 48;
    // Soft slopes without the ends of the range, where averages of clamped colours would differ.
    var planar: [i420Size(w, h)]u8 = undefined;
    var pairs: [w * h * 2]u8 = undefined;
    for (0..h) |y| for (0..w) |x| {
        planar[y * w + x] = @intCast(80 + x + y);
        pairs[(y * w + x) * 2] = planar[y * w + x];
    };
    for (0..h / 2) |y| for (0..w / 2) |x| {
        planar[w * h + y * w / 2 + x] = @intCast(120 + x / 2);
        planar[w * h + w * h / 4 + y * w / 2 + x] = @intCast(136 - y / 2);
    };
    for (0..h) |y| for (0..w / 2) |x| {
        pairs[y * w * 2 + x * 4 + 1] = @intCast(120 + x / 2);
        pairs[y * w * 2 + x * 4 + 3] = @intCast(136 - y / 4);
    };
    var whole: [w * h * 3]u8 = undefined;
    var wanted: [w * h * 3]u8 = undefined;
    var found: [w * h * 3]u8 = undefined;
    for ([_]Frame{ .{ .width = w, .height = h, .format = .i420, .bytes = &planar }, .{ .width = w, .height = h, .format = .yuyv, .bytes = &pairs } }) |frame| {
        const picture = try if (frame.format == .i420) fromI420(frame.bytes, w, h, .limited, &whole) else fromYuyv(frame.bytes, w, h, .limited, &whole);
        for ([_]Crop{ .{ .x = 0, .y = 0, .w = w, .h = h }, .{ .x = 21, .y = 15, .w = 21, .h = 17 }, .{ .x = 43, .y = 32, .w = 21, .h = 16 } }) |area| for ([_]Size{ .{ .w = 23, .h = 17 }, .{ .w = 8, .h = 6 }, .{ .w = 40, .h = 30 } }) |size| {
            scale(picture, area, &wanted, size.w, size.h);
            frame.scaled(area, &found, size.w, size.h);
            for (wanted[0 .. size.w * size.h * 3], found[0 .. size.w * size.h * 3]) |want, got| try std.testing.expect(@abs(@as(i16, want) - got) <= 3);
        };
    }
}

test "I420 and YUYV frames are converted pixel by pixel" {
    // 2 by 2: four Y values, then one U and one V for all of them.
    const planar = [_]u8{ 16, 235, 128, 81, 128, 128 };
    var out: [12]u8 = undefined;
    const picture = try fromI420(&planar, 2, 2, .limited, &out);
    try std.testing.expectEqual([3]u8{ 0, 0, 0 }, picture.at(0, 0));
    try std.testing.expectEqual([3]u8{ 255, 255, 255 }, picture.at(1, 0));
    try std.testing.expectError(error.ShortFrame, fromI420(planar[0..5], 2, 2, .limited, &out));
    const yuyv = [_]u8{ 16, 128, 235, 128, 128, 128, 128, 128 };
    const packed_picture = try fromYuyv(&yuyv, 2, 2, .limited, &out);
    try std.testing.expectEqual([3]u8{ 0, 0, 0 }, packed_picture.at(0, 0));
    try std.testing.expectEqual([3]u8{ 255, 255, 255 }, packed_picture.at(1, 0));
    try std.testing.expectEqual(6, i420Size(2, 2));
    try std.testing.expectEqual(5 * 3 + 2 * 3 * 2, i420Size(5, 3));
}
