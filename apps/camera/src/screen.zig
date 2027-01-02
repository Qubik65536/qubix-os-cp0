//! Camera and its Gallery. At 1x the viewfinder shows the whole frame, between the zoom scale on
//! the left and the shutter, the count and the latest shot on the right: the Aperture layout.
//! C and Z zoom, Fn with F/X/Z/C pans, Enter or 6 takes a photo and 4 opens Gallery. There Z and
//! C browse the photos, and Esc returns to the same framing.

const std = @import("std");
const kit = @import("kit");
const image = @import("image.zig");
const photos = @import("photos.zig");
const scene = @import("scene.zig");
const sources = @import("source.zig");

const Source = sources.Source;

/// The strips on each side and the lines beside them. The viewfinder has the rest, less the
/// two pixels that keep the picture off each line.
const strip_width = 43;
const line_width = 2;
const viewfinder: image.Size = .{ .w = kit.width - 2 * (strip_width + line_width) - 4, .h = kit.height };
const gallery_box: image.Size = .{ .w = kit.width, .h = kit.widgets.content.h };
const thumbnail_box: image.Size = .{ .w = 32, .h = 24 };
const thumbnail_top = 111;
/// How long the shutter shows that a photo was taken, and a message why none was.
const flash_ms = 250;
const message_ms = 3000;
/// The middle of the strip on the right, from its left edge, and of the shutter in it.
const right_middle = 21;
const shutter_y = 51;

/// Sizes of the drawn scene: the viewfinder's frame, and the larger photo.
pub const scene_preview: image.Size = .{ .w = 640, .h = 480 };
pub const scene_photo: image.Size = .{ .w = 1280, .h = 960 };

/// What reads photos beside the screen: the one in Gallery, and the latest one for the small picture. Too large for the stack.
const Readers = struct {
    gallery: kit.PictureReader(gallery_box.w, gallery_box.h),
    latest: kit.PictureReader(thumbnail_box.w, thumbnail_box.h),

    fn close(self: *Readers) void {
        self.gallery.close();
        self.latest.close();
    }
};

// Too large for the stack, and needed while rendering, which can't change the app.
var saver: photos.Saver = .{};
var readers: Readers = undefined;
/// The camera that the readers were made ready for.
var readers_of: ?*Camera = null;
var viewfinder_pixels: [viewfinder.w * viewfinder.h * 3]u8 = undefined;
var example_camera: sources.Simulated = undefined;
var example_frame: [scene_preview.w * scene_preview.h * 3]u8 = undefined;

/// How near to the marker's middle a label of the scale would touch the marker.
const marker_reach = 14;

/// The height of the scale's mark for a zoom in tenths: 1x low, 3x high, 5 pixels a tenth.
fn markY(zoom: u8) i32 {
    return 136 - (@as(i32, zoom) - image.min_zoom) * 5;
}

/// "2x" on whole steps, "1.5" between them: three characters fit the marker.
fn zoomLabel(zoom: u8, buffer: *[8]u8) []const u8 {
    if (zoom % 10 == 0) return std.fmt.bufPrint(buffer, "{d}x", .{zoom / 10}) catch unreachable;
    return std.fmt.bufPrint(buffer, "{d}.{d}", .{ zoom / 10, zoom % 10 }) catch unreachable;
}

fn drawBadge(canvas: *kit.Canvas, theme: *const kit.Theme, rect: kit.Rect, text: []const u8) void {
    canvas.fill(rect, theme.main);
    const x = rect.x + @divTrunc(rect.w - kit.mono.measure(text), 2);
    kit.mono.draw(canvas, x, rect.y + @divTrunc(rect.h - kit.mono.cap_height, 2), text, theme.text_on_main);
}

fn drawDisc(canvas: *kit.Canvas, x: f32, y: f32, radius: f32, colour: kit.Color) void {
    var corners: [48][2]f32 = undefined;
    for (&corners, 0..) |*corner, index| {
        const angle = @as(f32, @floatFromInt(index)) * std.math.tau / corners.len;
        corner.* = .{ x + radius * @cos(angle), y + radius * @sin(angle) };
    }
    canvas.fillPolygon(&corners, colour);
}

/// The shutter: a ring around six blades. While it flashes, the blades light up and close.
fn drawShutter(canvas: *kit.Canvas, theme: *const kit.Theme, middle: i32, flashing: bool) void {
    const x: f32 = @floatFromInt(middle);
    const y: f32 = shutter_y;
    drawDisc(canvas, x, y, 18, theme.main);
    drawDisc(canvas, x, y, 16.5, theme.tile);
    drawDisc(canvas, x, y, 15, theme.background);
    drawDisc(canvas, x, y, 13.5, if (flashing) theme.name else theme.highlight);
    // Each blade's edge runs from a corner of the opening towards the rim.
    const opening: f32 = if (flashing) 2.5 else 5;
    for (0..6) |blade| {
        const angle = @as(f32, @floatFromInt(blade)) * std.math.tau / 6 + 0.3;
        const corner: [2]f32 = .{ x + opening * @cos(angle), y + opening * @sin(angle) };
        const along: [2]f32 = .{ @cos(angle + std.math.pi / 2.0), @sin(angle + std.math.pi / 2.0) };
        const end: [2]f32 = .{ corner[0] + along[0] * 14, corner[1] + along[1] * 14 };
        const side: [2]f32 = .{ @cos(angle) * 0.6, @sin(angle) * 0.6 };
        canvas.fillPolygon(&.{
            .{ corner[0] - side[0], corner[1] - side[1] }, .{ end[0] - side[0], end[1] - side[1] },
            .{ end[0] + side[0], end[1] + side[1] },       .{ corner[0] + side[0], corner[1] + side[1] },
        }, theme.background);
    }
    var hole: [6][2]f32 = undefined;
    for (&hole, 0..) |*corner, index| {
        const angle = @as(f32, @floatFromInt(index)) * std.math.tau / 6 + 0.3;
        corner.* = .{ x + opening * @cos(angle), y + opening * @sin(angle) };
    }
    canvas.fillPolygon(&hole, theme.background);
}

/// The corners around the latest shot.
fn drawBrackets(canvas: *kit.Canvas, theme: *const kit.Theme, place: kit.Rect) void {
    const outer: kit.Rect = .{ .x = place.x - 2, .y = place.y - 2, .w = place.w + 4, .h = place.h + 4 };
    const arm = 6;
    const right = outer.x + outer.w;
    const bottom = outer.y + outer.h;
    for ([_]i32{ outer.x, right - arm }) |x| for ([_]i32{ outer.y, bottom - 2 }) |y| {
        canvas.fill(.{ .x = x, .y = y, .w = arm, .h = 2 }, theme.name);
    };
    for ([_]i32{ outer.x, right - 2 }) |x| for ([_]i32{ outer.y, bottom - arm }) |y| {
        canvas.fill(.{ .x = x, .y = y, .w = 2, .h = arm }, theme.name);
    };
}

/// A picture in the middle of a box.
fn drawCentred(canvas: *kit.Canvas, box: kit.Rect, picture: image.Image) void {
    const w: i32 = @intCast(picture.width);
    const h: i32 = @intCast(picture.height);
    canvas.image(.{ .x = box.x + @divTrunc(box.w - w, 2), .y = box.y + @divTrunc(box.h - h, 2), .w = w, .h = h }, picture.rgb);
}

/// The example of the system's tour that this app reports done; see kit/example.zig.
const example_name = "camera-zoom";

/// How often to take the frames of the camera behind Gallery, in milliseconds. Otherwise old ones would wait for the way back.
const behind_gallery_ms = 33;

/// What is happening to the photo asked for last.
const Step = enum { idle, taking, saving };

/// What can change on the screen by itself, besides the picture of the camera.
const Signs = struct { flashes: bool, has_message: bool, step: Step, source: std.meta.Tag(Source), ended: bool, wants_latest: bool };

/// Screens for the documentation.
pub const Example = enum { full, zoomed, gallery, no_camera };

pub const Camera = struct {
    io: std.Io,
    source: Source = .none,
    /// Looks for another camera when there is no built-in one.
    fallback: ?*const fn () Source = null,
    /// The latest shot is still to be read. That waits for the first picture of the camera, which needs the card and the processor too.
    wants_latest: bool = false,
    /// The home folder: QUBIX_HOME, or else HOME. Photos go into its folder photos.
    home: []const u8,
    /// What the viewfinder frames: the zoom and where it is panned to.
    framing: image.View = .{},
    list: photos.List = .{},
    thumbnail_pixels: [thumbnail_box.w * thumbnail_box.h * 3]u8 = undefined,
    thumbnail: ?image.Image = null,
    /// The photo that the thumbnail shows.
    thumbnail_of: photos.Name = .{},
    /// Time left of the shutter's flash.
    flash_left: u32 = 0,
    /// One photo at a time: until it is saved, a press takes no other.
    step: Step = .idle,
    /// The framing and the time of that press, whatever is pressed meanwhile.
    shot_framing: image.View = .{},
    shot_ms: i64 = 0,
    /// Why the last photo wasn't taken or saved, and the time left to show it.
    message: ?[]const u8 = null,
    message_left: u32 = 0,
    /// While Gallery is open: the photo shown, by its place in the list.
    gallery: ?usize = null,
    /// The photo that was opened for Gallery. The reader says how far it is.
    opened: photos.Name = .{},
    /// The last photo taken zoomed in since the app opened.
    zoomed: photos.Name = .{},
    /// The result of the tour's example was seen, for the tests.
    example_reached: bool = false,
    /// The last tick changed what the screen shows.
    needs_frame: bool = true,
    /// For tests and pictures: the time of the next photo, instead of the clock.
    now_ms: ?i64 = null,
    /// The time zone that names the photos.
    zone: kit.time.Zone = .utc,

    /// The readers, which work on nothing that an earlier camera wanted.
    fn getReaders(self: *Camera) *Readers {
        if (readers_of != self) {
            if (readers_of != null) readers.close();
            readers.gallery.init(self.io);
            readers.latest.init(self.io);
            readers_of = self;
        }
        return &readers;
    }

    /// Opens a photo of the folder.
    fn openPhoto(self: *Camera, reader: anytype, name: []const u8) void {
        var path: [std.fs.max_path_bytes]u8 = undefined;
        reader.open(photos.pathOf(self.home, name, &path) orelse "");
    }

    /// Starts reading the latest shot, which shows beside the shutter.
    fn readLatest(self: *Camera) void {
        self.wants_latest = false;
        const latest = self.list.latest() orelse return;
        self.thumbnail_of = .init(latest);
        self.openPhoto(&self.getReaders().latest, latest);
    }

    /// Takes the latest shot from its reader. Until then nothing stands in its place.
    fn takeLatest(self: *Camera) void {
        const reader = &readers.latest;
        if (reader.state != .ready) {
            std.log.info("can't read {s}: {t}", .{ self.thumbnail_of.slice(), reader.cause });
            return;
        }
        const size = reader.size().?;
        for (0..size.h) |y| for (0..size.w) |x| {
            self.thumbnail_pixels[(y * size.w + x) * 3 ..][0..3].* = reader.at(x, y)[0..3].*;
        };
        self.thumbnail = .{ .width = size.w, .height = size.h, .rgb = self.thumbnail_pixels[0 .. size.w * size.h * 3] };
    }

    /// Whether one of the readers works on something for this camera.
    fn isReading(self: *const Camera) bool {
        return readers_of == self and (readers.gallery.isBusy() or readers.latest.isBusy());
    }

    /// Follows the readers. Returns whether there is something new on the screen.
    fn follow(self: *Camera) bool {
        if (!self.isReading()) return false;
        var has_news = false;
        if (readers.latest.isBusy() and readers.latest.poll() and !readers.latest.isBusy()) {
            self.takeLatest();
            has_news = true;
        }
        if (readers.gallery.isBusy() and readers.gallery.poll()) {
            has_news = self.gallery != null or has_news;
            if (self.showsZoomed()) self.reachExample();
        }
        return has_news;
    }

    /// Whether Gallery shows all of its photo.
    fn showsPhoto(self: *const Camera) bool {
        return self.gallery != null and readers_of == self and self.opened.len > 0 and readers.gallery.state == .ready;
    }

    fn now(self: *const Camera) i64 {
        return self.now_ms orelse std.Io.Clock.real.now(self.io).toMilliseconds();
    }

    fn say(self: *Camera, text: []const u8) void {
        self.message = text;
        self.message_left = kit.readingMs(text, message_ms);
    }

    /// Whether Gallery shows a photo that was taken zoomed in since the app opened.
    fn showsZoomed(self: *const Camera) bool {
        const index = self.gallery orelse return false;
        return self.showsPhoto() and std.mem.eql(u8, self.list.names[index].slice(), self.zoomed.slice());
    }

    /// Gallery shows a photo taken zoomed in. Only when the system's tour opened
    /// the app for this example.
    fn reachExample(self: *Camera) void {
        if (!std.mem.eql(u8, kit.example.name() orelse return, example_name)) return;
        self.example_reached = true;
        kit.example.done();
    }

    /// Starts reading the photo of Gallery, in place of the one before.
    fn showPhoto(self: *Camera) void {
        const index = self.gallery orelse return;
        if (index >= self.list.count) return self.leavePhoto();
        self.opened = self.list.names[index];
        self.openPhoto(&self.getReaders().gallery, self.opened.slice());
    }

    fn leavePhoto(self: *Camera) void {
        self.opened = .{};
        if (readers_of == self) readers.gallery.clear();
    }

    /// Reads the names in the photos folder, which Files may have changed. The next tick reads the latest shot, when it is
    /// another one. Gallery stays on its photo, or goes to the next one when that is gone.
    pub fn readFolder(self: *Camera) void {
        const was_shown: ?photos.Name = if (self.gallery) |index| if (index < self.list.count) self.list.names[index] else null else null;
        self.list.read(self.io, self.home);
        const latest = self.list.latest() orelse "";
        if (!std.mem.eql(u8, latest, self.thumbnail_of.slice())) {
            self.thumbnail = null;
            self.thumbnail_of = .{};
        }
        self.wants_latest = self.list.count > 0 and self.thumbnail == null;
        if (self.gallery == null) return;
        self.gallery = self.list.count -| 1;
        if (was_shown) |name| for (self.list.names[0..self.list.count], 0..) |*listed, index| {
            if (photos.isOlder(listed.slice(), name.slice())) continue;
            self.gallery = index;
            // Its picture is there already, or on its way.
            if (std.mem.eql(u8, listed.slice(), self.opened.slice()) and readers.gallery.state != .failed) return;
            break;
        };
        self.showPhoto();
    }

    /// Puts a photo that was just saved on the list. Gallery, when it shows the latest photo,
    /// goes on to this one.
    fn addPhoto(self: *Camera, name: []const u8) void {
        // Gallery may have read the folder just after the photo got there.
        if (self.list.has(name)) return;
        const was_latest = if (self.gallery) |index| index + 1 >= self.list.count else false;
        const was_full = self.list.count == photos.max_listed;
        self.list.add(name);
        if (was_latest) {
            self.gallery = self.list.count - 1;
            self.showPhoto();
        } else if (was_full) if (self.gallery) |index| {
            self.gallery = index -| 1;
        };
    }

    /// Takes the photo a step further, once the camera or the card is ready for it. Only a saved
    /// photo changes the count and the latest shot.
    fn advance(self: *Camera) void {
        switch (self.step) {
            .idle => {},
            .taking => {
                const captured = self.source.captured() catch |err| {
                    std.log.info("no photo: {t}", .{err});
                    self.step = .idle;
                    return self.say("The camera gave no photo.");
                };
                const frame = captured orelse return;
                saver.start(self.io, self.home, self.zone.local(@divFloor(self.shot_ms, 1000)), frame, self.shot_framing.crop(frame.width, frame.height));
                self.step = .saving;
            },
            .saving => {
                if (!saver.finished()) return;
                self.step = .idle;
                saver.result catch |err| {
                    std.log.info("photo not saved: {t}", .{err});
                    return self.say(if (err == error.NoSpaceLeft) "The card is full. No photo was saved." else "The photo can't be saved.");
                };
                // It was removed before this app came to see that it was saved.
                if (!photos.exists(self.io, self.home, saver.name.slice())) return;
                const area = saver.area;
                const size = image.fit(.{ .w = area.w, .h = area.h }, thumbnail_box);
                self.wants_latest = false;
                if (readers_of == self) readers.latest.clear();
                image.scale(saver.picture, area, &self.thumbnail_pixels, size.w, size.h);
                self.thumbnail = .{ .width = size.w, .height = size.h, .rgb = self.thumbnail_pixels[0 .. size.w * size.h * 3] };
                self.thumbnail_of = saver.name;
                self.flash_left = flash_ms;
                if (self.shot_framing.zoom > image.min_zoom) self.zoomed = saver.name;
                self.addPhoto(saver.name.slice());
                // Gallery may have shown it before the saving ended.
                if (self.showsZoomed()) self.reachExample();
            },
        }
    }

    /// Takes a photo of what the viewfinder frames, from the camera's full frame.
    fn shoot(self: *Camera) void {
        if (self.step != .idle) return;
        self.message = null;
        // Without a camera, the screen says so all the time.
        self.source.beginCapture() catch return;
        self.step = .taking;
        self.shot_framing = self.framing;
        self.shot_ms = self.now();
        self.advance();
    }

    /// Finishes the photo asked for last, when the app ends, and lets go of the camera.
    pub fn close(self: *Camera) void {
        while (self.step != .idle) {
            self.advance();
            self.io.sleep(.fromMilliseconds(5), .awake) catch {};
        }
        self.source.close();
        if (readers_of == self) readers.close();
    }

    /// Opens Gallery on the latest photo.
    fn openGallery(self: *Camera) void {
        self.readFolder();
        self.gallery = self.list.count -| 1;
        self.showPhoto();
    }

    fn galleryKey(self: *Camera, event: kit.KeyEvent) void {
        const index = self.gallery.?;
        if (event.is(.esc)) {
            self.gallery = null;
            self.leavePhoto();
            return;
        }
        const character: u8 = if (event.key == .character) std.ascii.toLower(event.key.character) else 0;
        const older = event.is(.left) or character == 'z';
        const newer = event.is(.right) or character == 'c';
        if (self.list.count == 0 or !(older or newer)) return;
        self.gallery = if (newer) (index + 1) % self.list.count else (index + self.list.count - 1) % self.list.count;
        self.showPhoto();
    }

    pub fn handleKey(self: *Camera, event: kit.KeyEvent) kit.Action {
        if (!event.down or event.ctrl or event.alt) return .none;
        // On the device Fn is down while Fn+F arrives as Up. With any other key it means nothing here.
        const is_arrow = event.is(.up) or event.is(.down) or event.is(.left) or event.is(.right);
        if (event.function and !is_arrow) return .none;
        // Held, the keys that zoom, pan and browse go on; the others act once for each press.
        const character: u8 = if (event.key == .character) std.ascii.toLower(event.key.character) else 0;
        if (event.repeat and !is_arrow and character != 'c' and character != 'z') return .none;
        if (self.gallery != null) {
            self.galleryKey(event);
            return .none;
        }
        switch (event.key) {
            .named => |named| switch (named) {
                .esc => return .quit,
                .enter => self.shoot(),
                .left => self.framing.pan(-1, 0),
                .right => self.framing.pan(1, 0),
                .up => self.framing.pan(0, -1),
                .down => self.framing.pan(0, 1),
                else => {},
            },
            .character => switch (character) {
                'c' => self.framing.zoomBy(1),
                'z' => self.framing.zoomBy(-1),
                '6' => self.shoot(),
                '4' => self.openGallery(),
                else => {},
            },
        }
        return .none;
    }

    /// The kit tells when the app leaves the front and comes back.
    pub fn focused(self: *Camera, on: bool) void {
        self.source.focused(on);
        if (on) self.readFolder();
    }

    fn signs(self: *const Camera) Signs {
        return .{
            .flashes = self.flash_left > 0,
            .has_message = self.message != null,
            .step = self.step,
            .source = self.source,
            .ended = self.source.ended(),
            .wants_latest = self.wants_latest,
        };
    }

    /// Whether the last tick changed what the screen shows. Most ticks only look for a new picture.
    pub fn changed(self: *const Camera) bool {
        return self.needs_frame;
    }

    pub fn tickInterval(self: *const Camera) ?u32 {
        const flash: ?u32 = if (self.flash_left > 0 or self.step != .idle or self.wants_latest) 50 else null;
        const reading: ?u32 = if (self.isReading()) 20 else null;
        const live = self.source.interval();
        const frames = if (self.gallery == null) live else if (live) |ms| @max(ms, behind_gallery_ms) else null;
        const message: ?u32 = if (self.message != null) 250 else null;
        var shortest: ?u32 = null;
        for ([_]?u32{ flash, reading, frames, message }) |wanted| if (wanted) |ms| {
            shortest = @min(ms, shortest orelse ms);
        };
        return shortest;
    }

    pub fn tick(self: *Camera, elapsed_ms: u32) void {
        const before = self.signs();
        self.flash_left -|= elapsed_ms;
        self.message_left -|= elapsed_ms;
        if (self.message_left == 0) self.message = null;
        const has_picture = self.source.poll();
        if (self.source.absent()) {
            self.source.close();
            if (self.fallback) |find| self.source = find();
        }
        self.advance();
        const has_read = self.follow();
        if (self.wants_latest and (self.source.preview() != null or self.source.ended() or self.source == .none)) self.readLatest();
        self.needs_frame = has_read or (has_picture and self.gallery == null) or !std.meta.eql(before, self.signs());
    }

    /// The zoom scale, its keys and the marker, in the strip on the left.
    fn drawScale(self: *const Camera, canvas: *kit.Canvas, strip: kit.Rect, theme: *const kit.Theme) void {
        const x = strip.x;
        drawBadge(canvas, theme, .{ .x = x + 6, .y = 6, .w = 32, .h = 17 }, "C +");
        drawBadge(canvas, theme, .{ .x = x + 6, .y = 147, .w = 32, .h = 17 }, "Z -");
        const top = markY(image.max_zoom);
        canvas.fill(.{ .x = x + 34, .y = top - 1, .w = 1, .h = markY(image.min_zoom) - top + 2 }, theme.main);
        var zoom: u8 = image.min_zoom;
        while (zoom <= image.max_zoom) : (zoom += 1) {
            const y = markY(zoom);
            if (zoom % 10 == 0) {
                canvas.fill(.{ .x = x + 21, .y = y - 1, .w = 13, .h = 2 }, theme.name);
                // Half a label beside the marker reads as another number, so it is whole or absent.
                if (@abs(y - markY(self.framing.zoom)) > marker_reach) {
                    var buffer: [8]u8 = undefined;
                    kit.mono.draw(canvas, x + 3, y - 5, zoomLabel(zoom, &buffer), theme.text);
                }
            } else {
                const left: i32 = if (zoom % 5 == 0) 25 else 29;
                canvas.fill(.{ .x = x + left, .y = y, .w = 34 - left, .h = 1 }, theme.icon);
            }
        }
        // The marker: an arrow on the scale with the zoom in it, and a dash beside the picture.
        const middle: f32 = @floatFromInt(markY(self.framing.zoom));
        const left: f32 = @floatFromInt(x);
        canvas.fillPolygon(&.{ .{ left + 3, middle - 9 }, .{ left + 28, middle - 9 }, .{ left + 35, middle - 0.5 }, .{ left + 28, middle + 8 }, .{ left + 3, middle + 8 } }, theme.highlight);
        var buffer: [8]u8 = undefined;
        const label = zoomLabel(self.framing.zoom, &buffer);
        const y = markY(self.framing.zoom);
        kit.mono.draw(canvas, x + 3 + @divTrunc(26 - kit.mono.measure(label), 2), y - 5, label, theme.background);
        canvas.fill(.{ .x = x + 38, .y = y - 2, .w = 5, .h = 3 }, theme.highlight);
    }

    /// The part of the frame that a photo would keep, as large as it fits.
    fn drawViewfinder(self: *const Camera, canvas: *kit.Canvas, box: kit.Rect, _: *const kit.Theme) void {
        const frame = self.source.preview() orelse return;
        const area = self.framing.crop(frame.width, frame.height);
        const size = image.fit(.{ .w = area.w, .h = area.h }, .{ .w = viewfinder.w, .h = viewfinder.h });
        frame.scaled(area, &viewfinder_pixels, size.w, size.h);
        drawCentred(canvas, box, .{ .width = size.w, .height = size.h, .rgb = &viewfinder_pixels });
    }

    /// The count, the shutter and its key, and the latest shot over the key that opens Gallery,
    /// in the strip on the right.
    fn drawControls(self: *const Camera, canvas: *kit.Canvas, strip: kit.Rect, theme: *const kit.Theme) void {
        const middle = strip.x + right_middle;
        var buffer: [16]u8 = undefined;
        const count = std.fmt.bufPrint(&buffer, "{d:0>3}", .{self.list.total}) catch unreachable;
        kit.mono.draw(canvas, middle - @divTrunc(kit.mono.measure(count), 2), 8, count, theme.name);
        canvas.fill(.{ .x = middle - 15, .y = 25, .w = 30, .h = 1 }, theme.wallpaper);
        // Lit from the press until the photo is saved, and a moment longer.
        drawShutter(canvas, theme, middle, self.flash_left > 0 or self.step != .idle);
        drawBadge(canvas, theme, .{ .x = middle - 16, .y = 76, .w = 32, .h = 17 }, "Ent");
        canvas.fill(.{ .x = middle - 15, .y = 102, .w = 30, .h = 1 }, theme.wallpaper);
        const place: kit.Rect = .{ .x = middle - 16, .y = thumbnail_top, .w = thumbnail_box.w, .h = thumbnail_box.h };
        drawBrackets(canvas, theme, place);
        if (self.thumbnail) |shot| drawCentred(canvas, place, shot);
        const key: kit.Rect = .{ .x = middle - 13, .y = 147, .w = 26, .h = 17 };
        canvas.fill(key, theme.wallpaper);
        canvas.fill(.{ .x = key.x + 1, .y = key.y + 1, .w = key.w - 2, .h = key.h - 2 }, theme.tile);
        kit.mono.draw(canvas, key.x + @divTrunc(key.w - kit.mono.advance, 2), key.y + 4, "4", theme.name);
    }

    /// Why there is no picture: no camera, one that stopped, or one still starting.
    fn noPicture(self: *const Camera, ui: *kit.Ui) *kit.ui.Element {
        const message: [2][]const u8 = switch (self.source) {
            .none => .{ "There is no camera.", "The Lite has none. A USB webcam works too." },
            else => if (!self.source.ended())
                .{ "The camera is starting.", "" }
            else if (self.source == .webcam)
                .{ "The webcam stopped.", "Plug it in and open Camera again." }
            else
                .{ "The camera stopped.", "Another app may hold it. Open Camera again." },
        };
        // Its own width, so that the second line wraps before the controls.
        const width = kit.width - 2 * (strip_width + line_width);
        return ui.emptyState(message[0], .{ .detail = message[1] }).width(width).fillHeight().justify(.center).background(.background);
    }

    /// The Aperture layout fills the screen without bars: the scale, the viewfinder and the
    /// controls side by side, with a line between them.
    fn cameraScreen(self: *const Camera, ui: *kit.Ui) void {
        const middle = if (self.source.preview() != null and !self.source.ended())
            ui.paint(self, drawViewfinder).grow().fillHeight().background(.background)
        else
            self.noPicture(ui);
        _ = ui.root().padding(.none);
        ui.add(ui.row().grow().children(.{
            ui.paint(self, drawScale).width(strip_width).fillHeight().background(.background),
            ui.box().width(line_width).fillHeight().background(.wallpaper),
            middle,
            ui.box().width(line_width).fillHeight().background(.wallpaper),
            ui.paint(self, drawControls).width(strip_width).fillHeight().background(.background),
        }));
        if (self.message) |message| ui.notification(message);
        // There is no hint bar here, so the help has every key.
        ui.help(&.{
            .{ .key = "Z/C", .action = "Zoom" },
            .{ .key = "Fn+FXZC", .action = "Pan" },
            .{ .key = "Ent/6", .action = "Photo" },
            .{ .key = "4", .action = "Gallery" },
        });
    }

    /// The rows of the photo that are there. Those of a large one arrive within half a second.
    fn drawPhoto(_: *const Camera, canvas: *kit.Canvas, box: kit.Rect, theme: *const kit.Theme) void {
        readers.gallery.draw(canvas, box, theme.background);
    }

    /// One photo at a time, as large as fits between the bars.
    fn galleryScreen(self: *const Camera, ui: *kit.Ui, index: usize) void {
        ui.title(if (self.list.count == 0) "Gallery" else ui.print("Gallery / {d} of {d}", .{ index + 1, self.list.count }));
        if (self.list.count > 1) ui.hint("Z/C", "Browse");
        ui.hint("Esc", "Camera");
        if (self.list.count == 0) return ui.add(ui.emptyState("There are no photos yet.", .{ .detail = "Enter or 6 takes one in Camera." }));
        if (readers_of != self or self.opened.len == 0 or readers.gallery.state == .failed)
            return ui.add(ui.emptyState("This photo can't be opened.", .{ .detail = self.list.names[index].slice() }));
        // The photo fills the room between the bars, from edge to edge.
        _ = ui.root().padding(.none);
        ui.add(ui.paint(self, drawPhoto).grow().fillWidth());
    }

    pub fn view(self: *const Camera, ui: *kit.Ui) void {
        if (self.gallery) |index| self.galleryScreen(ui, index) else self.cameraScreen(ui);
    }

    /// The whole frame, for the snapshots and tests, which draw the camera outside the runtime.
    pub fn render(self: *const Camera, canvas: *kit.Canvas, context: kit.Context) void {
        kit.ui.draw(self, canvas, context);
    }

    /// Puts the app in a state for a documentation snapshot, without a camera or files: the
    /// drawn scene, three photos and the latest of them beside the shutter.
    pub fn showExample(self: *Camera, example: Example) void {
        self.* = .{ .io = self.io, .home = "" };
        example_camera = .drawn(&example_frame, scene_preview, &.{}, scene_preview);
        if (example != .no_camera) self.source = .{ .simulated = &example_camera };
        for ([_][]const u8{ "photo-20261220-101500.png", "photo-20261220-101512.png", "photo-20261220-101530.png" }) |name| self.list.add(name);
        const frame = example_camera.preview;
        const whole: image.Crop = .{ .x = 0, .y = 0, .w = frame.width, .h = frame.height };
        image.scale(frame, whole, &self.thumbnail_pixels, thumbnail_box.w, thumbnail_box.h);
        self.thumbnail = .{ .width = thumbnail_box.w, .height = thumbnail_box.h, .rgb = &self.thumbnail_pixels };
        switch (example) {
            .zoomed => self.framing.zoomBy(10),
            .gallery => {
                self.gallery = self.list.count - 1;
                self.opened = self.list.names[self.gallery.?];
                self.getReaders().gallery.show(frame.width, frame.height, frame.rgb);
            },
            .full, .no_camera => {},
        }
    }
};

var test_canvas: kit.Canvas = .{};
var test_camera: Camera = undefined;
var test_simulated: sources.Simulated = undefined;
var test_preview: [160 * 120 * 3]u8 = undefined;
var test_photo: [320 * 240 * 3]u8 = undefined;
var test_decoder: @import("png.zig").Decoder = .{};
var test_read: [320 * 240 * 3]u8 = undefined;

const TestHome = struct {
    dir: std.testing.TmpDir,
    path_buffer: [1024]u8 = undefined,
    path: []const u8 = "",
};

fn makeHome(home: *TestHome) !void {
    home.* = .{ .dir = std.testing.tmpDir(.{}) };
    home.path = home.path_buffer[0..try home.dir.dir.realPathFile(std.testing.io, ".", &home.path_buffer)];
}

/// A camera on the drawn scene, a quarter of the app's sizes to keep the tests quick.
fn startCamera(home: []const u8) *Camera {
    test_simulated = .drawn(&test_preview, .{ .w = 160, .h = 120 }, &test_photo, .{ .w = 320, .h = 240 });
    test_camera = .{ .io = std.testing.io, .home = home, .source = .{ .simulated = &test_simulated }, .now_ms = 1_797_776_102_000 };
    test_camera.readFolder();
    settle(&test_camera);
    return &test_camera;
}

/// Waits until the photo asked for last is saved, or can't be, and what is read is there.
fn settle(camera: *Camera) void {
    while (camera.step != .idle or camera.wants_latest or camera.isReading()) {
        camera.tick(0);
        std.testing.io.sleep(.fromMicroseconds(200), .awake) catch {};
    }
}

/// A press, and all that follows from it.
fn press(camera: *Camera, key: @FieldType(kit.KeyEvent, "key")) kit.Action {
    const action = camera.handleKey(.{ .key = key, .down = true });
    settle(camera);
    return action;
}

/// As if the system opened the app for this example of its tour, or for none with "".
fn setExample(name: []const u8) !void {
    var environment: std.process.Environ.Map = .init(std.testing.allocator);
    defer environment.deinit();
    try environment.put("QUBIX_EXAMPLE", name);
    kit.example.load(null, &environment);
}

/// The help on Fn+H has this key beside the hints, and no key twice.
fn expectHelp(subject: anytype, key: []const u8) !void {
    const theme = kit.BuiltInTheme.default.load();
    var ui: kit.Ui = .begin(&test_canvas, .{ .theme = &theme, .status = .{} });
    kit.ui.build(&ui, subject);
    var keys: [32][]const u8 = undefined;
    var count: usize = 0;
    var found = false;
    for ([_][]const kit.widgets.Hint{ ui.hint_buffer[0..ui.hint_count], ui.help_buffer[0..ui.help_count] }, 0..) |list, part| for (list) |hint| {
        for (keys[0..count]) |other| try std.testing.expect(!std.mem.eql(u8, other, hint.key));
        keys[count] = hint.key;
        count += 1;
        if (part == 1 and std.mem.eql(u8, hint.key, key)) found = true;
    };
    try std.testing.expect(found);
}

fn pixel(x: usize, y: usize) kit.Color {
    return test_canvas.pixels[y * kit.width + x];
}

fn renderTest(camera: *const Camera, theme: *const kit.Theme) void {
    test_canvas.setScale(1);
    camera.render(&test_canvas, .{ .theme = theme, .status = .{} });
}

test "the marker follows the zoom, and the shutter flashes for a photo" {
    var home: TestHome = undefined;
    try makeHome(&home);
    defer home.dir.cleanup();
    const camera = startCamera(home.path);
    const theme = kit.BuiltInTheme.default.load();
    renderTest(camera, &theme);
    try std.testing.expectEqual(theme.highlight, pixel(10, 136 - 7));
    _ = press(camera, .{ .character = 'c' });
    _ = press(camera, .{ .character = 'c' });
    try std.testing.expectEqual(12, camera.framing.zoom);
    renderTest(camera, &theme);
    try std.testing.expectEqual(theme.highlight, pixel(40, 126 - 1)); // the dash moved up 10 pixels
    try std.testing.expectEqual(theme.background, pixel(40, 136 - 1));
    // The blades are lit while the shutter flashes, then return to the highlight.
    const blade_x = kit.width - strip_width + right_middle + 9;
    renderTest(camera, &theme);
    try std.testing.expectEqual(theme.highlight, pixel(blade_x, shutter_y));
    _ = press(camera, .{ .character = '6' });
    try std.testing.expect(camera.tickInterval() != null);
    renderTest(camera, &theme);
    try std.testing.expectEqual(theme.name, pixel(blade_x, shutter_y));
    camera.tick(flash_ms);
    renderTest(camera, &theme);
    try std.testing.expectEqual(theme.highlight, pixel(blade_x, shutter_y));
    try std.testing.expectEqual(null, camera.tickInterval());
}

test "the count and the latest shot change only when a photo is saved" {
    var home: TestHome = undefined;
    try makeHome(&home);
    defer home.dir.cleanup();
    const camera = startCamera(home.path);
    try std.testing.expectEqual(0, camera.list.total);
    try std.testing.expectEqual(null, camera.thumbnail);
    _ = press(camera, .{ .named = .enter });
    try std.testing.expectEqual(1, camera.list.total);
    const first = camera.thumbnail_pixels;
    try std.testing.expect(camera.thumbnail != null);

    // A home that can't be written: nothing changes, and nothing flashes.
    camera.flash_left = 0;
    camera.home = "/no/such/home";
    _ = press(camera, .{ .character = 'c' });
    _ = press(camera, .{ .character = '6' });
    try std.testing.expectEqual(1, camera.list.total);
    try std.testing.expectEqualSlices(u8, &first, &camera.thumbnail_pixels);
    try std.testing.expectEqual(0, camera.flash_left);
    // It says why, for a few seconds.
    try std.testing.expectEqualStrings("The photo can't be saved.", camera.message.?);
    try std.testing.expect(camera.tickInterval() != null);
    camera.tick(message_ms);
    try std.testing.expectEqual(null, camera.message);
    try std.testing.expectEqual(null, camera.tickInterval());

    // A camera that fails: the same.
    camera.home = home.path;
    test_simulated.fails = true;
    _ = press(camera, .{ .character = '6' });
    try std.testing.expectEqual(1, camera.list.total);
    try std.testing.expectEqualSlices(u8, &first, &camera.thumbnail_pixels);
    try std.testing.expectEqualStrings("The camera gave no photo.", camera.message.?);

    // The next good photo is zoomed, so its thumbnail differs, and the count goes on.
    test_simulated.fails = false;
    _ = press(camera, .{ .character = '6' });
    try std.testing.expectEqual(2, camera.list.total);
    try std.testing.expect(!std.mem.eql(u8, &first, &camera.thumbnail_pixels));

    // Opened again, the app finds the same count and latest shot.
    const second = camera.thumbnail_pixels;
    _ = startCamera(home.path);
    try std.testing.expectEqual(2, test_camera.list.total);
    // The saved photo, read back and shrunk, is close to the thumbnail made from the frame.
    for (test_camera.thumbnail.?.rgb, second[0..test_camera.thumbnail.?.rgb.len]) |read, made| {
        try std.testing.expect(@abs(@as(i16, read) - made) <= 2);
    }
}

fn readPhoto(camera: *const Camera, index: usize) !image.Image {
    var sink: image.Copy = .{ .out = &test_read };
    var path: [std.fs.max_path_bytes]u8 = undefined;
    try photos.readPicture(std.testing.io, photos.pathOf(camera.home, camera.list.names[index].slice(), &path).?, &test_decoder, &sink);
    return sink.image();
}

test "each edge of the scene is in the photo, as in the viewfinder" {
    var home: TestHome = undefined;
    try makeHome(&home);
    defer home.dir.cleanup();
    const camera = startCamera(home.path);
    const theme = kit.BuiltInTheme.default.load();

    // At 1x: the whole frame, at the photo's full size, not the preview's.
    renderTest(camera, &theme);
    _ = press(camera, .{ .named = .enter });
    const whole = try readPhoto(camera, 0);
    try std.testing.expectEqual(320, whole.width);
    try std.testing.expectEqual(240, whole.height);
    const bands = [_]struct { colour: [3]u8, photo: [2]usize, screen: [2]usize }{
        .{ .colour = scene.top_band, .photo = .{ 160, 0 }, .screen = .{ 160, 0 } },
        .{ .colour = scene.bottom_band, .photo = .{ 160, 239 }, .screen = .{ 160, 169 } },
        .{ .colour = scene.left_band, .photo = .{ 0, 120 }, .screen = .{ 47, 85 } },
        .{ .colour = scene.right_band, .photo = .{ 319, 120 }, .screen = .{ 272, 85 } },
    };
    for (bands) |band| {
        try std.testing.expectEqual(band.colour, whole.at(band.photo[0], band.photo[1]));
        const shown = pixel(band.screen[0], band.screen[1]);
        try std.testing.expectEqual(band.colour, [3]u8{ shown.r, shown.g, shown.b });
    }

    // At 2x, panned to the bottom right: only those two bands, in the photo and on the screen.
    for (0..10) |_| _ = press(camera, .{ .character = 'c' });
    for (0..3) |_| _ = press(camera, .{ .named = .right });
    for (0..3) |_| _ = press(camera, .{ .named = .down });
    try std.testing.expectEqual(image.Crop{ .x = 160, .y = 120, .w = 160, .h = 120 }, camera.framing.crop(320, 240));
    renderTest(camera, &theme);
    _ = press(camera, .{ .character = '6' });
    const corner = try readPhoto(camera, 1);
    try std.testing.expectEqual(160, corner.width);
    try std.testing.expectEqual(scene.bottom_band, corner.at(80, 119));
    try std.testing.expectEqual(scene.right_band, corner.at(159, 60));
    try std.testing.expect(!std.mem.eql(u8, &scene.top_band, &corner.at(80, 0)));
    try std.testing.expect(!std.mem.eql(u8, &scene.left_band, &corner.at(0, 60)));
    // The photo is the frame's own pixels: the same as the crop of a frame drawn at its size.
    const frame = (try camera.source.captured()).?;
    for (0..corner.height) |y| for (0..corner.width) |x| {
        try std.testing.expectEqual(frame.at(160 + x, 120 + y), corner.at(x, y));
    };
    const right = pixel(272, 85);
    try std.testing.expectEqual(scene.right_band, [3]u8{ right.r, right.g, right.b });
    const left = pixel(47, 85);
    try std.testing.expect(!std.mem.eql(u8, &scene.left_band, &[3]u8{ left.r, left.g, left.b }));
}

test "Fn with F, X, Z and C pans, as the device sends them" {
    test_camera = .{ .io = std.testing.io, .home = "/no/such/home" };
    test_camera.framing.zoomBy(10);
    // The driver sends Fn down first, then the arrow.
    _ = test_camera.handleKey(.{ .key = .{ .named = .right }, .down = true, .function = true });
    try std.testing.expectEqual(image.Crop{ .x = 240, .y = 120, .w = 320, .h = 240 }, test_camera.framing.crop(640, 480));
}

test "a held key zooms on, but takes one photo and leaves one screen" {
    var home: TestHome = undefined;
    try makeHome(&home);
    defer home.dir.cleanup();
    const camera = startCamera(home.path);
    for ([_]@FieldType(kit.KeyEvent, "key"){ .{ .named = .enter }, .{ .character = '6' }, .{ .character = '4' }, .{ .named = .esc }, .{ .character = 'c' } }) |key| {
        for ([_]bool{ false, true, true }) |repeat| {
            try std.testing.expectEqual(.none, camera.handleKey(.{ .key = key, .down = true, .repeat = repeat }));
            settle(camera);
        }
    }
    try std.testing.expectEqual(2, camera.list.total);
    try std.testing.expectEqual(null, camera.gallery);
    try std.testing.expectEqual(13, camera.framing.zoom);
}

fn findNothing() Source {
    return .none;
}

test "without a built-in camera the app looks for another, and says so when there is none" {
    var missing: @import("rpicam.zig").Rpicam = .{ .io = std.testing.io, .photo_out = &.{}, .still = &.{}, .preview_programs = @splat(&.{"qubix-no-such-program"}) };
    missing.start();
    test_camera = .{ .io = std.testing.io, .home = "", .source = .{ .rpicam = &missing }, .fallback = findNothing };
    try std.testing.expect(test_camera.tickInterval() != null);
    test_camera.tick(0);
    try std.testing.expect(test_camera.source == .none);
    try std.testing.expectEqual(null, test_camera.tickInterval());
}

test "the largest zoom still has a pixel of the camera for each one of the viewfinder" {
    const rpicam = @import("rpicam.zig");
    var framing: image.View = .{};
    framing.zoomBy(image.max_zoom);
    const area = framing.crop(rpicam.preview_width, rpicam.preview_height);
    const size = image.fit(.{ .w = area.w, .h = area.h }, viewfinder);
    try std.testing.expectEqual(image.max_zoom, framing.zoom);
    try std.testing.expect(area.w >= size.w and area.h >= size.h);
}

var test_built_in: @import("rpicam.zig").Rpicam = undefined;

test "the screen is drawn for a new picture, and not for each look at the camera" {
    if (@import("builtin").os.tag == .windows) return error.SkipZigTest;
    const rpicam = @import("rpicam.zig");
    const script = comptime std.fmt.comptimePrint("head -c {d} /dev/zero; sleep 20", .{image.i420Size(rpicam.preview_width, rpicam.preview_height)});
    test_built_in = .{ .io = std.testing.io, .photo_out = &.{}, .still = &.{}, .preview_programs = @splat(&.{ "sh", "-c", script }) };
    test_built_in.start();
    test_camera = .{ .io = std.testing.io, .home = "/no/such/home", .source = .{ .rpicam = &test_built_in } };
    const camera = &test_camera;
    defer camera.close();
    for (0..2000) |_| {
        camera.tick(0);
        try std.testing.expectEqual(camera.source.preview() != null, camera.changed());
        if (camera.changed()) break;
        std.testing.io.sleep(.fromMilliseconds(2), .awake) catch {};
    } else return error.NoPicture;
    for (0..5) |_| {
        camera.tick(rpicam.poll_ms);
        try std.testing.expect(!camera.changed());
    }
    // A message comes and goes.
    camera.say("The camera gave no photo.");
    camera.tick(message_ms - 1);
    try std.testing.expect(!camera.changed());
    camera.tick(1);
    try std.testing.expect(camera.changed());
    // Behind Gallery the camera goes on, so that no old picture waits.
    _ = camera.handleKey(.{ .key = .{ .character = '4' }, .down = true });
    try std.testing.expectEqual(behind_gallery_ms, camera.tickInterval().?);
}

/// Removes a photo, as Files does while Camera is out of the front.
fn removePhoto(home: *TestHome, camera: *const Camera, index: usize) !void {
    var buffer: [64]u8 = undefined;
    try home.dir.dir.deleteFile(std.testing.io, try std.fmt.bufPrint(&buffer, "photos/{s}", .{camera.list.names[index].slice()}));
}

test "back in front the count, the latest shot and Gallery follow the files" {
    var home: TestHome = undefined;
    try makeHome(&home);
    defer home.dir.cleanup();
    const camera = startCamera(home.path);
    defer camera.close();
    for (0..4) |index| {
        // Each has another part of the scene, so that the thumbnails differ.
        camera.framing.zoom = @intCast(10 + 5 * index);
        _ = press(camera, .{ .named = .enter });
        camera.now_ms.? += 1000;
    }
    const fourth = camera.thumbnail_pixels;
    // Nothing has changed: the latest shot isn't read again.
    camera.focused(false);
    camera.focused(true);
    try std.testing.expect(camera.thumbnail != null and !camera.wants_latest);
    // The latest one is gone.
    camera.focused(false);
    try removePhoto(&home, camera, 3);
    camera.focused(true);
    try std.testing.expectEqual(3, camera.list.total);
    try std.testing.expectEqual(null, camera.thumbnail);
    camera.tick(0);
    try std.testing.expect(camera.changed());
    settle(camera);
    try std.testing.expect(camera.thumbnail != null and !std.mem.eql(u8, &fourth, &camera.thumbnail_pixels));

    // Gallery stays on its photo when an older one is gone, and goes to the next one when its own is.
    _ = press(camera, .{ .character = '4' });
    _ = press(camera, .{ .character = 'z' });
    try std.testing.expectEqual(1, camera.gallery.?);
    const second = camera.list.names[1];
    try removePhoto(&home, camera, 0);
    camera.focused(true);
    settle(camera);
    try std.testing.expectEqual(0, camera.gallery.?);
    try std.testing.expectEqualStrings(second.slice(), camera.list.names[0].slice());
    try std.testing.expect(camera.showsPhoto());
    const third = camera.list.names[1];
    try removePhoto(&home, camera, 0);
    camera.focused(true);
    settle(camera);
    try std.testing.expectEqualStrings(third.slice(), camera.list.names[camera.gallery.?].slice());
    try std.testing.expect(camera.showsPhoto());
    // The only one is gone.
    try removePhoto(&home, camera, 0);
    camera.focused(true);
    settle(camera);
    try std.testing.expectEqual(0, camera.list.total);
    try std.testing.expectEqual(null, camera.thumbnail);
    try std.testing.expect(!camera.showsPhoto());
    const theme = kit.BuiltInTheme.default.load();
    renderTest(camera, &theme);
    _ = press(camera, .{ .named = .esc });

    // A photo that is removed before the app sees that it was saved.
    _ = camera.handleKey(.{ .key = .{ .named = .enter }, .down = true });
    try std.testing.expectEqual(Step.saving, camera.step);
    while (!saver.done.load(.acquire)) std.testing.io.sleep(.fromMilliseconds(1), .awake) catch {};
    camera.list.read(std.testing.io, home.path);
    try removePhoto(&home, camera, 0);
    camera.focused(true);
    settle(camera);
    try std.testing.expectEqual(0, camera.list.total);
    try std.testing.expectEqual(null, camera.thumbnail);
}

test "presses while a photo is saved take no other, and the app ends with it saved" {
    var home: TestHome = undefined;
    try makeHome(&home);
    defer home.dir.cleanup();
    const camera = startCamera(home.path);
    const enter: kit.KeyEvent = .{ .key = .{ .named = .enter }, .down = true };
    _ = camera.handleKey(enter);
    // The key returned before the photo was saved, and the screen goes on: it zooms meanwhile.
    try std.testing.expectEqual(Step.saving, camera.step);
    try std.testing.expectEqual(50, camera.tickInterval().?);
    _ = camera.handleKey(enter);
    _ = camera.handleKey(.{ .key = .{ .character = 'c' }, .down = true });
    try std.testing.expectEqual(11, camera.framing.zoom);
    try std.testing.expectEqual(0, camera.list.total);
    settle(camera);
    try std.testing.expectEqual(1, camera.list.total);
    try std.testing.expectEqual(320, (try readPhoto(camera, 0)).width); // framed as at the press
    // Gallery on the latest photo goes on to the new one.
    camera.now_ms.? += 1000;
    _ = camera.handleKey(enter);
    _ = camera.handleKey(.{ .key = .{ .character = '4' }, .down = true });
    settle(camera);
    try std.testing.expectEqual(1, camera.gallery.?);
    try std.testing.expectEqual(2, camera.list.total);
    _ = press(camera, .{ .named = .esc });
    // Esc at once after Enter.
    camera.now_ms.? += 1000;
    _ = camera.handleKey(enter);
    camera.close();
    test_camera.readFolder();
    try std.testing.expectEqual(3, test_camera.list.total);
}

test "a label of the scale is whole or absent beside the marker" {
    test_camera = .{ .io = std.testing.io, .home = "" };
    test_camera.showExample(.full);
    const theme = kit.BuiltInTheme.default.load();
    // The box of "1x", with the marker far above it.
    const top = 131;
    const left = 3;
    const Box = [9][16]kit.Color;
    const read = struct {
        fn read() Box {
            var box: Box = undefined;
            for (&box, top..) |*row, y| for (row, left..) |*colour, x| {
                colour.* = pixel(x, y);
            };
            return box;
        }
    }.read;
    test_camera.framing.zoomBy(10);
    renderTest(&test_camera, &theme);
    const whole = read();
    var seen_whole: usize = 0;
    for (11..20) |zoom| {
        test_camera.framing.zoom = @intCast(zoom);
        renderTest(&test_camera, &theme);
        const box = read();
        if (std.meta.eql(box, whole)) {
            seen_whole += 1;
            continue;
        }
        // Nothing of the label is left below the marker.
        for (box, top..) |row, y| if (y > markY(@intCast(zoom)) + 9) for (row) |colour| {
            try std.testing.expectEqual(theme.background, colour);
        };
    }
    try std.testing.expect(seen_whole >= 6);
}

test "Gallery browses the photos, and Esc returns to the same framing" {
    var home: TestHome = undefined;
    try makeHome(&home);
    defer home.dir.cleanup();
    const camera = startCamera(home.path);
    const theme = kit.BuiltInTheme.orange.load();
    _ = press(camera, .{ .character = '4' });
    renderTest(camera, &theme); // no photos yet
    _ = press(camera, .{ .character = 'c' });
    _ = press(camera, .{ .named = .esc });
    try std.testing.expectEqual(null, camera.gallery);
    for (0..3) |_| {
        _ = press(camera, .{ .character = '6' });
        camera.now_ms.? += 1000;
    }
    for (0..5) |_| _ = press(camera, .{ .character = 'c' });
    _ = press(camera, .{ .named = .left });
    const framing = camera.framing;
    _ = press(camera, .{ .character = '4' });
    try std.testing.expectEqual(2, camera.gallery.?);
    try std.testing.expect(camera.showsPhoto());
    _ = press(camera, .{ .character = 'c' });
    try std.testing.expectEqual(0, camera.gallery.?); // round to the oldest
    _ = press(camera, .{ .character = 'z' });
    _ = press(camera, .{ .character = 'z' });
    try std.testing.expectEqual(1, camera.gallery.?);
    renderTest(camera, &theme);
    try std.testing.expectEqual(.none, press(camera, .{ .named = .esc }));
    try std.testing.expectEqual(null, camera.gallery);
    try std.testing.expectEqual(framing, camera.framing);
    try std.testing.expectEqual(.quit, press(camera, .{ .named = .esc }));
}

test "the tour's example is done when Gallery shows a zoomed photo, and only then" {
    defer setExample("") catch {};
    const Case = struct { example: []const u8, zooms: bool, done: bool };
    for ([_]Case{
        .{ .example = example_name, .zooms = true, .done = true },
        .{ .example = example_name, .zooms = false, .done = false },
        .{ .example = "nfc-share", .zooms = true, .done = false },
        .{ .example = "", .zooms = true, .done = false },
    }) |case| {
        try setExample(case.example);
        var home: TestHome = undefined;
        try makeHome(&home);
        defer home.dir.cleanup();
        const camera = startCamera(home.path);
        if (case.zooms) _ = press(camera, .{ .character = 'c' });
        _ = press(camera, .{ .character = '6' });
        try std.testing.expect(!camera.example_reached);
        _ = press(camera, .{ .character = '4' });
        try std.testing.expect(camera.showsPhoto());
        try std.testing.expectEqual(case.done, camera.example_reached);
        // Opened again, the photo is one from before.
        _ = startCamera(home.path);
        _ = press(&test_camera, .{ .character = '4' });
        try std.testing.expect(test_camera.showsPhoto() and !test_camera.example_reached);
    }
    // Gallery opened while the photo was still saved.
    try setExample(example_name);
    var home: TestHome = undefined;
    try makeHome(&home);
    defer home.dir.cleanup();
    const camera = startCamera(home.path);
    for ([_]u8{ 'c', '6', '4' }) |character| _ = camera.handleKey(.{ .key = .{ .character = character }, .down = true });
    settle(camera);
    try std.testing.expect(camera.example_reached);
}

test "the help on Fn+H has the keys of the viewfinder, which has no hints" {
    var home: TestHome = undefined;
    try makeHome(&home);
    defer home.dir.cleanup();
    try expectHelp(startCamera(home.path), "4");
}

test "thousands of random keys keep every rule" {
    var home: TestHome = undefined;
    try makeHome(&home);
    defer home.dir.cleanup();
    // Small frames: thousands of photos are saved.
    test_simulated = .drawn(&test_preview, .{ .w = 40, .h = 30 }, &test_photo, .{ .w = 64, .h = 48 });
    test_camera = .{ .io = std.testing.io, .home = home.path, .source = .{ .simulated = &test_simulated }, .now_ms = 0 };
    const camera = &test_camera;
    const theme = kit.BuiltInTheme.default.load();
    var prng: std.Random.DefaultPrng = .init(0xca3e7a);
    const random = prng.random();
    const keys = [_]@FieldType(kit.KeyEvent, "key"){
        .{ .character = 'c' }, .{ .character = 'z' }, .{ .character = '4' }, .{ .character = '6' },
        .{ .named = .enter },  .{ .named = .esc },    .{ .named = .left },   .{ .named = .right },
        .{ .named = .up },     .{ .named = .down },   .{ .character = 'x' }, .{ .character = 'C' },
        .{ .named = .tab },    .{ .character = ' ' },
    };
    var framing_before_gallery: ?image.View = null;
    var saved: usize = 0;
    for (0..4000) |step| {
        test_simulated.fails = random.uintLessThan(u8, 10) == 0;
        camera.now_ms.? += 1000;
        const key = keys[random.uintLessThan(usize, keys.len)];
        const total = camera.list.total;
        const was_in_gallery = camera.gallery != null;
        if (!was_in_gallery) framing_before_gallery = camera.framing;
        const action = press(camera, key);
        if (random.uintLessThan(u8, 4) == 0) camera.tick(random.uintLessThan(u32, 300));

        try std.testing.expect(camera.framing.zoom >= image.min_zoom and camera.framing.zoom <= image.max_zoom);
        if (camera.gallery) |index| try std.testing.expect(camera.list.count == 0 or index < camera.list.count);
        // Esc leads out: Gallery first, then the app.
        const is_esc = key == .named and key.named == .esc;
        if (is_esc) try std.testing.expect(if (was_in_gallery) action == .none else action == .quit);
        if (was_in_gallery and camera.gallery == null) try std.testing.expectEqual(framing_before_gallery.?, camera.framing);
        // The count only grows by one, with a saved photo.
        try std.testing.expect(camera.list.total == total or camera.list.total == total + 1);
        if (camera.list.total > total) saved += 1;
        if (camera.list.total > total) try std.testing.expect(!was_in_gallery and !test_simulated.fails);
        if (step % 3 == 0) renderTest(camera, &theme);
        if (action == .quit) camera.framing = .{}; // as when the app is opened again
    }
    try std.testing.expect(saved > 200);
    var list: photos.List = .{};
    list.read(std.testing.io, home.path);
    try std.testing.expectEqual(saved, list.total);
}

test "every example renders in both themes" {
    for ([_]kit.BuiltInTheme{ .default, .orange }) |name| {
        const theme = name.load();
        for (std.enums.values(Example)) |example| {
            test_camera = .{ .io = std.testing.io, .home = "" };
            test_camera.showExample(example);
            renderTest(&test_camera, &theme);
        }
    }
}

test "zoom labels fit the marker" {
    var buffer: [8]u8 = undefined;
    try std.testing.expectEqualStrings("1x", zoomLabel(10, &buffer));
    try std.testing.expectEqualStrings("1.5", zoomLabel(15, &buffer));
    try std.testing.expectEqualStrings("3x", zoomLabel(30, &buffer));
    try std.testing.expectEqual(136, markY(10));
    try std.testing.expectEqual(36, markY(30));
}
