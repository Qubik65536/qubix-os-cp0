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

/// How a camera spreads Y, U and V over the byte. Photos from the sensor use all of it; video
/// and most webcams keep Y within 16 to 235.
pub const Range = enum { full, limited };

/// How many pixels are converted at a time.
const lanes = 8;
const Values = @Vector(lanes, i32);

/// What a colour adds to red, green and blue: the BT.601 matrix, in fixed point with 16 bits after the point.
const Matrix = struct { black: i32, y: i32, red_v: i32, green_u: i32, green_v: i32, blue_u: i32 };

fn matrix(range: Range) Matrix {
    return switch (range) {
        .full => .{ .black = 0, .y = 65536, .red_v = 91881, .green_u = 22554, .green_v = 46802, .blue_u = 116130 },
        .limited => .{ .black = 16, .y = 76309, .red_v = 104597, .green_u = 25675, .green_v = 53279, .blue_u = 132201 },
    };
}

inline fn toBytes(value: Values) [lanes]u8 {
    const rounded = (value +% @as(Values, @splat(1 << 15))) >> @splat(16);
    const clamped: Values = @min(@max(rounded, @as(Values, @splat(0))), @as(Values, @splat(255)));
    return @as(@Vector(lanes, u8), @truncate(@as(@Vector(lanes, u32), @bitCast(clamped))));
}

/// Converts pixels from Y, U and V to RGB triples. Nothing here can overflow: each part is less than 2^26. The checks for it would take
/// the device several times as long as the work.
inline fn convert(y: *const [lanes]u8, u: *const [lanes]u8, v: *const [lanes]u8, m: Matrix, out: *[lanes * 3]u8) void {
    const from = struct {
        inline fn from(bytes: *const [lanes]u8, zero: i32) Values {
            return @as(Values, @as(@Vector(lanes, u8), bytes.*)) -% @as(Values, @splat(zero));
        }
    }.from;
    const c = from(y, m.black) *% @as(Values, @splat(m.y));
    const d = from(u, 128);
    const e = from(v, 128);
    const red = toBytes(c +% e *% @as(Values, @splat(m.red_v)));
    const green = toBytes(c -% d *% @as(Values, @splat(m.green_u)) -% e *% @as(Values, @splat(m.green_v)));
    const blue = toBytes(c +% d *% @as(Values, @splat(m.blue_u)));
    for (0..lanes) |x| out[x * 3 ..][0..3].* = .{ red[x], green[x], blue[x] };
}

/// Converts a row of pixels, each with its own Y, U and V.
fn convertRow(y: []const u8, u: []const u8, v: []const u8, range: Range, out: []u8) void {
    const m = matrix(range);
    var x: usize = 0;
    while (x + lanes <= y.len) : (x += lanes) convert(y[x..][0..lanes], u[x..][0..lanes], v[x..][0..lanes], m, out[x * 3 ..][0 .. lanes * 3]);
    if (x == y.len) return;
    // The rest goes through a whole group too.
    var rest: [3][lanes]u8 = @splat(@splat(0));
    for (&rest, [_][]const u8{ y, u, v }) |*bytes, row| @memcpy(bytes[0 .. y.len - x], row[x..y.len]);
    var rgb: [lanes * 3]u8 = undefined;
    convert(&rest[0], &rest[1], &rest[2], m, &rgb);
    @memcpy(out[x * 3 .. y.len * 3], rgb[0 .. (y.len - x) * 3]);
}

/// One pixel from Y, U and V.
pub fn toRgb(y: u8, u: u8, v: u8, range: Range) [3]u8 {
    var rgb: [3]u8 = undefined;
    convertRow(&.{y}, &.{u}, &.{v}, range, &rgb);
    return rgb;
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

    /// As `scale`, and in the same blocks. What a camera sends has video levels.
    pub fn scaled(self: Frame, area: Crop, out: []u8, w: usize, h: usize) void {
        const whole = self.width * self.height;
        const quarter = ((self.width + 1) / 2) * ((self.height + 1) / 2);
        const channels: [3]Channel = switch (self.format) {
            .rgb => return scale(.{ .width = self.width, .height = self.height, .rgb = self.bytes }, area, out, w, h),
            .i420 => .{
                .{ .bytes = self.bytes, .stride = self.width },
                .{ .bytes = self.bytes[whole..], .stride = (self.width + 1) / 2, .shared_x = 1, .shared_y = 1 },
                .{ .bytes = self.bytes[whole + quarter ..], .stride = (self.width + 1) / 2, .shared_x = 1, .shared_y = 1 },
            },
            .yuyv => .{
                .{ .bytes = self.bytes, .stride = self.width * 2, .step = 2 },
                .{ .bytes = self.bytes[1..], .stride = self.width * 2, .step = 4, .shared_x = 1 },
                .{ .bytes = self.bytes[3..], .stride = self.width * 2, .step = 4, .shared_x = 1 },
            },
        };
        std.debug.assert(out.len >= w * h * 3 and w <= max_shown_width and area.w <= max_width);
        // Here, as each `undefined` is filled with a pattern, which would take longer than the work on a row.
        var sums: Sums = undefined;
        var blocks: [2]Blocks = undefined;
        for (&blocks, 0..) |*each, shared| each.init(area.x, area.w, w, @intCast(shared));
        var averages: [3][max_shown_width]u8 = undefined;
        for (0..h) |y| {
            const top = area.y + y * area.h / h;
            const bottom = @max(top + 1, area.y + (y + 1) * area.h / h);
            for (channels, &averages) |channel, *line| {
                const columns = &blocks[channel.shared_x];
                const row_count = channel.addRows(columns, top, bottom, &sums);
                average(columns, row_count, &sums, line);
            }
            convertRow(averages[0][0..w], averages[1][0..w], averages[2][0..w], .limited, out[y * w * 3 ..][0 .. w * 3]);
        }
    }
};

/// The widest picture that `Frame.scaled` makes: as wide as the screen.
const max_shown_width = 320;

/// The values that each pixel of a row covers.
const Blocks = struct {
    w: usize,
    /// The first value of the row, and how many there are.
    from: usize,
    count: usize,
    /// Where each block begins and ends, counted from the first value.
    lefts: [max_shown_width]u16,
    rights: [max_shown_width]u16,
    /// For blocks of so many rows. One size of picture has at most three heights in a row, so none pushes out another.
    divisors: [4]Divisors,

    const Divisors = struct {
        row_count: usize,
        /// Half of the number of values in each block.
        halves: [max_shown_width]u32,
        /// 2^31 divided by that number, rounded up. A product with it replaces a division by the number, which takes the device much longer,
        /// and gives exactly the same for the sum of so many bytes.
        inverses: [max_shown_width]u32,
    };

    fn init(self: *Blocks, x: usize, area_width: usize, w: usize, shared: u1) void {
        self.w = w;
        self.from = x >> shared;
        for (self.lefts[0..w], self.rights[0..w], 0..) |*left, *right, at| {
            const start = x + at * area_width / w;
            const end = @max(start + 1, x + (at + 1) * area_width / w);
            left.* = @intCast((start >> shared) - self.from);
            right.* = @intCast(((end + shared) >> shared) - self.from);
        }
        self.count = self.rights[w - 1];
        for (&self.divisors) |*each| each.row_count = 0;
    }

    fn divisorsFor(self: *Blocks, row_count: usize) *const Divisors {
        const found = &self.divisors[row_count % self.divisors.len];
        if (found.row_count == row_count) return found;
        found.row_count = row_count;
        for (found.halves[0..self.w], found.inverses[0..self.w], self.lefts[0..self.w], self.rights[0..self.w]) |*half, *inverse, left, right| {
            const count: u32 = @intCast((right - left) * row_count);
            half.* = count / 2;
            inverse.* = inverseOf(count);
        }
        return found;
    }
};

fn inverseOf(number: u32) u32 {
    return ((1 << 31) + number - 1) / number;
}

/// Divides sums of bytes by their number, rounded to the nearest.
inline fn divide(sums: @Vector(lanes, u32), halves: @Vector(lanes, u32), inverses: @Vector(lanes, u32)) @Vector(lanes, u8) {
    return @truncate(@as(@Vector(lanes, u64), sums +% halves) *% @as(@Vector(lanes, u64), inverses) >> @splat(31));
}

const Sums = struct {
    /// The sum of some rows, for each column.
    columns: [max_width]u16,
    /// The sum of all columns before each one: the difference of two is the sum of those between them.
    before: [max_width + 1]u32,
    blocks: [max_shown_width]u32,
};

/// Averages what `Channel.addRows` has added up over each block.
fn average(blocks: *Blocks, row_count: usize, sums: *Sums, out: *[max_shown_width]u8) void {
    const line = sums.columns[0..blocks.count];
    var total: u32 = 0;
    sums.before[0] = 0;
    for (line, sums.before[1..][0..line.len]) |value, *before| {
        total +%= value;
        before.* = total;
    }
    for (sums.blocks[0..blocks.w], blocks.lefts[0..blocks.w], blocks.rights[0..blocks.w]) |*sum, left, right| sum.* = sums.before[right] -% sums.before[left];
    const divisors = blocks.divisorsFor(row_count);
    var x: usize = 0;
    comptime std.debug.assert(max_shown_width % lanes == 0);
    while (x < blocks.w) : (x += lanes) out[x..][0..lanes].* = divide(sums.blocks[x..][0..lanes].*, divisors.halves[x..][0..lanes].*, divisors.inverses[x..][0..lanes].*);
}

/// One of Y, U and V in a frame.
const Channel = struct {
    bytes: []const u8,
    /// Bytes from a row to the next, and from a value to the next.
    stride: usize,
    step: usize = 1,
    /// 1 where two pixels side by side, or one above the other, share a value.
    shared_x: u1 = 0,
    shared_y: u1 = 0,

    /// Adds up the rows of pixels from `top` to `bottom`, many columns at a time. Returns how many rows of values those are.
    fn addRows(self: Channel, blocks: *const Blocks, top: usize, bottom: usize, sums: *Sums) usize {
        const first = top >> self.shared_y;
        const last = (bottom + self.shared_y) >> self.shared_y;
        // So many bytes add up in 16 bits.
        std.debug.assert(last - first <= 257);
        const line = sums.columns[0..blocks.count];
        @memset(line, 0);
        for (first..last) |y| {
            const values = self.bytes[y * self.stride + blocks.from * self.step ..];
            var x: usize = 0;
            if (self.step == 1) while (x + 16 <= line.len) : (x += 16) {
                const more: @Vector(16, u16) = @as(@Vector(16, u8), values[x..][0..16].*);
                line[x..][0..16].* = @as(@Vector(16, u16), line[x..][0..16].*) +% more;
            };
            for (line[x..], x..) |*sum, at| sum.* +%= values[at * self.step];
        }
        return last - first;
    }
};

/// Converts an I420 frame, as rpicam-still writes it.
pub fn fromI420(frame: []const u8, width: usize, height: usize, range: Range, out: []u8) !Image {
    if (width > max_width) return error.TooLarge;
    if (frame.len < i420Size(width, height)) return error.ShortFrame;
    if (out.len < width * height * 3) return error.TooLarge;
    const chroma_width = (width + 1) / 2;
    const u_plane = frame[width * height ..];
    const v_plane = u_plane[chroma_width * ((height + 1) / 2) ..];
    var lines: [2][max_width]u8 = undefined;
    for (0..height) |y| {
        // Two rows share their colours, and so do two pixels side by side.
        if (y % 2 == 0) for (&lines, [_][]const u8{ u_plane, v_plane }) |*line, plane| {
            const values = plane[y / 2 * chroma_width ..][0..chroma_width];
            for (line[0..width], 0..) |*value, x| value.* = values[x / 2];
        };
        convertRow(frame[y * width ..][0..width], lines[0][0..width], lines[1][0..width], range, out[y * width * 3 ..][0 .. width * 3]);
    }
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

/// The value of Y, U and V that a pixel of a frame has.
fn valuesAt(frame: Frame, x: usize, y: usize) [3]u8 {
    if (frame.format == .yuyv) {
        const row = frame.bytes[y * frame.width * 2 ..];
        return .{ row[x * 2], row[x / 2 * 4 + 1], row[x / 2 * 4 + 3] };
    }
    const chroma_width = (frame.width + 1) / 2;
    const at = frame.width * frame.height + y / 2 * chroma_width + x / 2;
    return .{ frame.bytes[y * frame.width + x], frame.bytes[at], frame.bytes[at + chroma_width * ((frame.height + 1) / 2)] };
}

/// BT.601 with video levels, as the book has it.
fn plainRgb(yuv: [3]u8) [3]f64 {
    const y = (@as(f64, @floatFromInt(yuv[0])) - 16) * 255.0 / 219.0;
    const u = (@as(f64, @floatFromInt(yuv[1])) - 128) * 255.0 / 224.0;
    const v = (@as(f64, @floatFromInt(yuv[2])) - 128) * 255.0 / 224.0;
    return .{ y + 1.402 * v, y - 0.344136 * u - 0.714136 * v, y + 1.772 * u };
}

test "any part of a frame at any size is the average of its blocks, converted as by hand" {
    var prng: std.Random.DefaultPrng = .init(0x601);
    const random = prng.random();
    var bytes: [50 * 40 * 2]u8 = undefined;
    var out: [40 * 30 * 3]u8 = undefined;
    for (0..300) |_| {
        random.bytes(&bytes);
        const is_planar = random.boolean();
        const width = random.intRangeAtMost(usize, 1, 25) * 2 - @intFromBool(is_planar and random.boolean());
        const height = random.intRangeAtMost(usize, 1, 40);
        const frame: Frame = .{ .width = width, .height = height, .format = if (is_planar) .i420 else .yuyv, .bytes = bytes[0..if (is_planar) i420Size(width, height) else width * height * 2] };
        const x = random.uintLessThan(usize, width);
        const y = random.uintLessThan(usize, height);
        const area: Crop = .{ .x = x, .y = y, .w = random.intRangeAtMost(usize, 1, width - x), .h = random.intRangeAtMost(usize, 1, height - y) };
        const size: Size = .{ .w = random.intRangeAtMost(usize, 1, 40), .h = random.intRangeAtMost(usize, 1, 30) };
        frame.scaled(area, &out, size.w, size.h);
        for (0..size.h) |oy| for (0..size.w) |ox| {
            const x0 = area.x + ox * area.w / size.w;
            const x1 = @max(x0 + 1, area.x + (ox + 1) * area.w / size.w);
            const y0 = area.y + oy * area.h / size.h;
            const y1 = @max(y0 + 1, area.y + (oy + 1) * area.h / size.h);
            var yuv: [3]u8 = undefined;
            for (&yuv, 0..) |*value, channel| {
                // Each value of U and V counts once for a block, also when only one of its pixels is in it.
                const wide: usize = if (channel > 0) 2 else 1;
                const tall: usize = if (channel > 0 and is_planar) 2 else 1;
                var sum: usize = 0;
                var count: usize = 0;
                for (y0 / tall..(y1 + tall - 1) / tall) |from_y| for (x0 / wide..(x1 + wide - 1) / wide) |from_x| {
                    sum += valuesAt(frame, @min(from_x * wide, width - 1), from_y * tall)[channel];
                    count += 1;
                };
                value.* = @intCast((sum + count / 2) / count);
            }
            for (plainRgb(yuv), out[(oy * size.w + ox) * 3 ..][0..3]) |want, got| {
                try std.testing.expect(@abs(std.math.clamp(want, 0, 255) - @as(f64, @floatFromInt(got))) <= 0.51);
            }
        };
    }
}

test "a product with the inverse gives the same average as a division" {
    // More values than a block of any camera has.
    for (1..1025) |number| {
        const count: u32 = @intCast(number);
        const halves: @Vector(lanes, u32) = @splat(count / 2);
        const inverses: @Vector(lanes, u32) = @splat(inverseOf(count));
        // Both sides of each step.
        for (0..255) |step| {
            const edge: u32 = @intCast(step * count + (count + 1) / 2);
            try std.testing.expectEqual(step + 1, divide(@splat(edge), halves, inverses)[0]);
            try std.testing.expectEqual(step, divide(@splat(edge - 1), halves, inverses)[0]);
        }
        try std.testing.expectEqual(255, divide(@splat(count * 255), halves, inverses)[0]);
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
