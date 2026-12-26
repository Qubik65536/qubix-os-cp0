//! When the count of Turn Off or Restart had the display. It leaves a note of that for the apps under it.
//!
//! While the count runs, its lock on the display tells an app that nobody sees it. One that was busy looks too late, and finds only the
//! keys that were pressed meanwhile. They must not act on what comes back to the screen.

const std = @import("std");

/// The note of the display of the device. Only the count, which belongs to root, can write there.
const device_note = "/run/qubix-covered";

pub const max_path = std.Io.Dir.max_path_bytes;

/// The part of the time that the note is about, on the clock that counts from the start of the device.
pub const Span = struct {
    from_ms: i64,
    until_ms: i64,

    pub fn has(self: Span, at_ms: i64) bool {
        return at_ms >= self.from_ms and at_ms <= self.until_ms;
    }
};

/// Where the note is: beside a file that stands in for the display, or in its place on the device, where the stock launcher names the
/// display to its apps and the count has no such name. A test without an environment has none.
fn notePath(environment: ?*const std.process.Environ.Map, buffer: *[max_path]u8) ?[]const u8 {
    const map = environment orelse return null;
    const display = map.get("CARDPUTER_FB") orelse map.get("LV_LINUX_FBDEV_DEVICE") orelse return device_note;
    if (std.mem.startsWith(u8, display, "/dev/")) return device_note;
    return std.fmt.bufPrint(buffer, "{s}.covered", .{display}) catch null;
}

/// The counts since the start of the device, the newest last. An app can be busy through more than one, such as after a request that Linux
/// refused and the next one.
const Note = struct {
    spans: [max_spans]Span = undefined,
    count: usize = 0,

    const max_spans = 8;
    /// Two numbers of 64 bits, a space and the end of the line.
    const max_text = max_spans * 42;

    /// A line without its end is one that is just being written.
    fn parse(text: []const u8) Note {
        var note: Note = .{};
        var rest = text;
        while (std.mem.indexOfScalar(u8, rest, '\n')) |length| : (rest = rest[length + 1 ..]) {
            var words = std.mem.tokenizeScalar(u8, rest[0..length], ' ');
            const from_ms = std.fmt.parseInt(i64, words.next() orelse continue, 10) catch continue;
            const until_ms = std.fmt.parseInt(i64, words.next() orelse continue, 10) catch continue;
            note.put(.{ .from_ms = from_ms, .until_ms = until_ms });
        }
        return note;
    }

    fn put(self: *Note, span: Span) void {
        if (self.count > 0) {
            const last = &self.spans[self.count - 1];
            if (last.from_ms == span.from_ms) {
                last.* = span;
                return;
            }
            // From before a restart, beside a file that stands in for the display.
            if (last.until_ms > span.from_ms) self.count = 0;
        }
        if (self.count == max_spans) {
            // The two oldest become one, with the time between them: too much does nothing rather than too little.
            self.spans[1].from_ms = self.spans[0].from_ms;
            std.mem.copyForwards(Span, self.spans[0 .. max_spans - 1], self.spans[1..]);
            self.count -= 1;
        }
        self.spans[self.count] = span;
        self.count += 1;
    }

    fn format(self: *const Note, buffer: *[max_text]u8) []const u8 {
        var length: usize = 0;
        for (self.spans[0..self.count]) |span| length += (std.fmt.bufPrint(buffer[length..], "{d} {d}\n", .{ span.from_ms, span.until_ms }) catch unreachable).len;
        return buffer[0..length];
    }

    fn load(io: std.Io, path: []const u8) Note {
        var buffer: [max_text]u8 = undefined;
        return .parse(std.Io.Dir.cwd().readFile(io, path, &buffer) catch return .{});
    }
};

/// Notes the time of a count, or more of it when it has the same start. Without the note the keys of a busy app count, as before.
pub fn write(io: std.Io, environment: ?*const std.process.Environ.Map, span: Span) void {
    var path_buffer: [max_path]u8 = undefined;
    const path = notePath(environment, &path_buffer) orelse return;
    var note: Note = .load(io, path);
    note.put(span);
    var text_buffer: [Note.max_text]u8 = undefined;
    std.Io.Dir.cwd().writeFile(io, .{ .sub_path = path, .data = note.format(&text_buffer) }) catch {};
}

/// Whether a count had the display then.
pub fn has(io: std.Io, environment: ?*const std.process.Environ.Map, at_ms: i64) bool {
    var path_buffer: [max_path]u8 = undefined;
    const note: Note = .load(io, notePath(environment, &path_buffer) orelse return false);
    for (note.spans[0..note.count]) |span| if (span.has(at_ms)) return true;
    return false;
}

test "a display of the device has its note in one place, however the program got to know it" {
    var buffer: [max_path]u8 = undefined;
    var environment: std.process.Environ.Map = .init(std.testing.allocator);
    defer environment.deinit();
    try std.testing.expectEqualStrings(device_note, notePath(&environment, &buffer).?);
    try environment.put("LV_LINUX_FBDEV_DEVICE", "/dev/fb0");
    try std.testing.expectEqualStrings(device_note, notePath(&environment, &buffer).?);
    try environment.put("LV_LINUX_FBDEV_DEVICE", "/sample/frame");
    try std.testing.expectEqualStrings("/sample/frame.covered", notePath(&environment, &buffer).?);
    try std.testing.expectEqual(null, notePath(null, &buffer));
}

test "the note says when each count had the display" {
    const io = std.testing.io;
    var directory = std.testing.tmpDir(.{});
    defer directory.cleanup();
    var buffer: [max_path]u8 = undefined;
    const folder = buffer[0..try directory.dir.realPath(io, &buffer)];
    var display_buffer: [max_path]u8 = undefined;
    var environment: std.process.Environ.Map = .init(std.testing.allocator);
    defer environment.deinit();
    try environment.put("CARDPUTER_FB", try std.fmt.bufPrint(&display_buffer, "{s}/display", .{folder}));
    try std.testing.expect(!has(io, &environment, 5000));
    // It is written while the count goes on, and a second count comes later.
    for ([_]Span{ .{ .from_ms = 5000, .until_ms = 6000 }, .{ .from_ms = 5000, .until_ms = 9000 }, .{ .from_ms = 20_000, .until_ms = 21_000 } }) |span| write(io, &environment, span);
    for ([_]struct { i64, bool }{ .{ 4999, false }, .{ 5000, true }, .{ 9000, true }, .{ 9001, false }, .{ 19_999, false }, .{ 20_500, true }, .{ 21_001, false } }) |case| {
        errdefer std.debug.print("{d}\n", .{case[0]});
        try std.testing.expectEqual(case[1], has(io, &environment, case[0]));
    }
    // Half a line, as while it is written, says nothing, and the ones before it do.
    try directory.dir.writeFile(io, .{ .sub_path = "display.covered", .data = "5000 9000\n20000 21" });
    try std.testing.expect(has(io, &environment, 5000) and !has(io, &environment, 20_000));
}

test "the note stays short, and forgets no count" {
    var note: Note = .{};
    for (0..20) |index| {
        const from_ms = std.math.maxInt(i64) - 100_000 + @as(i64, @intCast(index)) * 1000;
        note.put(.{ .from_ms = from_ms, .until_ms = from_ms + 500 });
    }
    try std.testing.expectEqual(Note.max_spans, note.count);
    var buffer: [Note.max_text]u8 = undefined;
    const same: Note = .parse(note.format(&buffer));
    try std.testing.expectEqualSlices(Span, note.spans[0..note.count], same.spans[0..same.count]);
    for (0..20) |index| {
        const at_ms = std.math.maxInt(i64) - 100_000 + @as(i64, @intCast(index)) * 1000;
        var is_covered = false;
        for (note.spans[0..note.count]) |span| is_covered = is_covered or span.has(at_ms);
        try std.testing.expect(is_covered);
    }
    // Between two newer ones a key counts.
    for (note.spans[1..note.count]) |span| try std.testing.expect(!span.has(span.until_ms + 1));
    // The clock began again.
    note.put(.{ .from_ms = 10, .until_ms = 20 });
    try std.testing.expectEqual(1, note.count);
}
