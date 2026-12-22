//! What every look of the player shares: what is playing, and the small parts that all of them
//! draw. A look is a file with two things: cover_size, the size of the cover that it shows, and
//! draw, which draws the room between the two bars.

const std = @import("std");
const kit = @import("kit");
const Art = @import("cover.zig").Art;

/// Lines that are too long for their room. Each scrolls to its end and starts over, all of them by one
/// clock. A frame says which there are, and the next ticks move them.
pub const Scroll = struct {
    marquee: kit.Marquee = .{},
    /// How many pixels of each line don't fit.
    hidden: [6]i32 = undefined,
    count: usize = 0,
    /// Tells the texts apart that were on the screen last.
    key: u64 = 0,

    /// Before a frame. Other texts start at their start.
    pub fn begin(self: *Scroll, texts: []const []const u8) void {
        var hash: std.hash.Wyhash = .init(0);
        for (texts) |each| {
            hash.update(each);
            hash.update("\x00");
        }
        const key = hash.final();
        if (key != self.key) self.marquee.restart();
        self.key = key;
        self.count = 0;
    }

    /// How far a line has moved to the left, of which this many pixels don't fit.
    pub fn offset(self: *Scroll, hidden: i32) i32 {
        if (hidden <= 0) return 0;
        if (self.count < self.hidden.len) {
            self.hidden[self.count] = hidden;
            self.count += 1;
        }
        return self.marquee.offset(hidden);
    }

    /// The time until one of the lines moves, or null when all of them fit.
    pub fn tickInterval(self: *const Scroll) ?u32 {
        var interval: ?u32 = null;
        for (self.hidden[0..self.count]) |hidden| if (self.marquee.tickInterval(hidden)) |wanted| {
            interval = @min(interval orelse wanted, wanted);
        };
        return interval;
    }

    /// Lets the time pass. True when a line has moved.
    pub fn tick(self: *Scroll, elapsed_ms: u32) bool {
        const before = self.marquee;
        self.marquee.tick(elapsed_ms);
        for (self.hidden[0..self.count]) |hidden| if (before.offset(hidden) != self.marquee.offset(hidden)) return true;
        return false;
    }
};

/// What the player shows. The texts live as long as the frame.
pub const Now = struct {
    title: []const u8,
    artist: []const u8,
    position_ms: u64 = 0,
    /// 0 when the length isn't known.
    seconds: u32 = 0,
    is_playing: bool = false,
    /// How far reels and records have turned, in radians.
    turn: f32 = 0,
    volume: u8 = 0,
    is_muted: bool = false,
    /// The other device, when it sends the music.
    device: ?[]const u8 = null,
    /// The title of the song after this one.
    next: []const u8 = "",
    art: Art = .{},
    scroll: *Scroll,

    /// How much of the song has played, from 0 to 1.
    pub fn part(self: *const Now) f32 {
        if (self.seconds == 0) return 0;
        return @min(1, @as(f32, @floatFromInt(self.position_ms)) / 1000 / @as(f32, @floatFromInt(self.seconds)));
    }
};

pub const Point = struct { x: i32, y: i32 };

/// A colour between two of the theme.
pub fn mix(from: kit.Color, to: kit.Color, share: f32) kit.Color {
    var result: kit.Color = undefined;
    inline for (@typeInfo(kit.Color).@"struct".field_names) |channel| {
        const a: f32 = @floatFromInt(@field(from, channel));
        const b: f32 = @floatFromInt(@field(to, channel));
        @field(result, channel) = @intFromFloat(@round(a + (b - a) * share));
    }
    return result;
}

pub fn fill(canvas: *kit.Canvas, x: i32, y: i32, w: i32, h: i32, color: kit.Color) void {
    canvas.fill(.{ .x = x, .y = y, .w = w, .h = h }, color);
}

pub fn disc(canvas: *kit.Canvas, centre: Point, radius: i32, color: kit.Color) void {
    const limit = @as(f32, @floatFromInt(radius)) + 0.3;
    var y = -radius;
    while (y <= radius) : (y += 1) {
        var x = -radius;
        while (x <= radius) : (x += 1) {
            if (@sqrt(@as(f32, @floatFromInt(x * x + y * y))) <= limit) fill(canvas, centre.x + x, centre.y + y, 1, 1, color);
        }
    }
}

/// A triangle while it plays, and two bars while it is paused. Seven pixels large.
pub fn mark(canvas: *kit.Canvas, x: i32, y: i32, is_playing: bool, color: kit.Color) void {
    if (!is_playing) {
        fill(canvas, x, y, 2, 7, color);
        return fill(canvas, x + 4, y, 2, 7, color);
    }
    var row: i32 = 0;
    while (row < 7) : (row += 1) fill(canvas, x, y + row, if (row < 4) row * 2 + 1 else 13 - row * 2, 1, color);
}

/// Minutes and seconds, such as "4:01", and hours for a long recording.
pub fn time(buffer: []u8, seconds: u64) []const u8 {
    if (seconds >= 3600) return std.fmt.bufPrint(buffer, "{d}:{d:0>2}:{d:0>2}", .{ seconds / 3600, seconds / 60 % 60, seconds % 60 }) catch "";
    return std.fmt.bufPrint(buffer, "{d}:{d:0>2}", .{ seconds / 60, seconds % 60 }) catch "";
}

pub fn volume(buffer: []u8, now: *const Now) []const u8 {
    return if (now.is_muted) "Muted" else std.fmt.bufPrint(buffer, "Vol {d}", .{now.volume}) catch "";
}

/// Text in a room of so many cells. A longer one scrolls.
pub fn text(canvas: *kit.Canvas, scroll: *Scroll, x: i32, y: i32, cells: usize, value: []const u8, color: kit.Color) void {
    const room = @as(i32, @intCast(cells)) * kit.mono.advance;
    kit.drawMarqueeLine(canvas, x, y, room, value, scroll.offset(kit.Marquee.overflow(value, room)), color);
}

/// Lines of text that is too long for one. The last line has the rest, which may be longer.
pub const Lines = struct {
    rest: []const u8,
    cells: usize,
    left: usize,

    pub fn init(value: []const u8, cells: usize, max_lines: usize) Lines {
        return .{ .rest = std.mem.trim(u8, value, " "), .cells = cells, .left = max_lines };
    }

    pub fn next(self: *Lines) ?[]const u8 {
        if (self.left == 0 or self.rest.len == 0) return null;
        self.left -= 1;
        if (self.left == 0 or kit.cells(self.rest) <= self.cells) {
            defer self.rest = "";
            return self.rest;
        }
        // Up to the last space that fits. A longer word is cut anywhere, as Chinese has no spaces.
        var end: usize = 0;
        var used: usize = 0;
        var space: ?usize = null;
        while (end < self.rest.len) {
            const decoded = kit.utf8.decode(self.rest, end);
            if (self.rest[end] == ' ') space = end;
            used += kit.cellsOf(decoded.code);
            if (used > self.cells) break;
            end += decoded.length;
        }
        const cut = if (space) |at| at else end;
        defer self.rest = std.mem.trimStart(u8, self.rest[cut..], " ");
        return self.rest[0..cut];
    }
};

test "time, with hours only where there are any" {
    var buffer: [16]u8 = undefined;
    try std.testing.expectEqualStrings("0:00", time(&buffer, 0));
    try std.testing.expectEqualStrings("4:01", time(&buffer, 241));
    try std.testing.expectEqualStrings("1:02:03", time(&buffer, 3723));
}

test "titles break at spaces, and long words anywhere" {
    var lines: Lines = .init("The Quiet Rooms", 11, 3);
    try std.testing.expectEqualStrings("The Quiet", lines.next().?);
    try std.testing.expectEqualStrings("Rooms", lines.next().?);
    try std.testing.expectEqual(null, lines.next());
    lines = .init("Seventeen Steps", 9, 3);
    try std.testing.expectEqualStrings("Seventeen", lines.next().?);
    lines = .init("\u{591c}\u{73ed}\u{8f66}\u{591c}\u{73ed}", 7, 2);
    try std.testing.expectEqualStrings("\u{591c}\u{73ed}\u{8f66}", lines.next().?);
    try std.testing.expectEqualStrings("\u{591c}\u{73ed}", lines.next().?);
    lines = .init("one two three four", 4, 2);
    _ = lines.next();
    try std.testing.expectEqualStrings("two three four", lines.next().?);
    lines = .init("", 4, 2);
    try std.testing.expectEqual(null, lines.next());
}

test "a part of a song without a length is nothing" {
    var scroll: Scroll = .{};
    var now: Now = .{ .title = "", .artist = "", .position_ms = 90_000, .scroll = &scroll };
    try std.testing.expectEqual(0, now.part());
    now.seconds = 180;
    try std.testing.expectEqual(0.5, now.part());
    now.seconds = 60;
    try std.testing.expectEqual(1, now.part());
}

test "long lines scroll by one clock, and other texts start over" {
    var scroll: Scroll = .{};
    scroll.begin(&.{"one"});
    try std.testing.expectEqual(0, scroll.offset(-4));
    try std.testing.expectEqual(null, scroll.tickInterval());
    _ = scroll.offset(3);
    _ = scroll.offset(60);
    // Both rest at their start.
    try std.testing.expect(!scroll.tick(1000));
    try std.testing.expect(scroll.tick(scroll.tickInterval().?));
    try std.testing.expect(scroll.tick(1000));
    scroll.begin(&.{"one"});
    try std.testing.expectEqual(3, scroll.offset(3));
    try std.testing.expectEqual(31, scroll.offset(60));
    scroll.begin(&.{"two"});
    try std.testing.expectEqual(0, scroll.offset(60));
}
