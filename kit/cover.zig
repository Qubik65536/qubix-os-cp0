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

/// Writes the note. Without it the keys of a busy app count, as before.
pub fn write(io: std.Io, environment: ?*const std.process.Environ.Map, span: Span) void {
    var path_buffer: [max_path]u8 = undefined;
    var text_buffer: [48]u8 = undefined;
    const text = std.fmt.bufPrint(&text_buffer, "{d} {d}\n", .{ span.from_ms, span.until_ms }) catch return;
    std.Io.Dir.cwd().writeFile(io, .{ .sub_path = notePath(environment, &path_buffer) orelse return, .data = text }) catch {};
}

/// Reads the note of the last count, or null when none ran since the start of the device.
pub fn read(io: std.Io, environment: ?*const std.process.Environ.Map) ?Span {
    var path_buffer: [max_path]u8 = undefined;
    var text_buffer: [48]u8 = undefined;
    const text = std.Io.Dir.cwd().readFile(io, notePath(environment, &path_buffer) orelse return null, &text_buffer) catch return null;
    var words = std.mem.tokenizeAny(u8, text, " \n");
    const from_ms = std.fmt.parseInt(i64, words.next() orelse return null, 10) catch return null;
    const until_ms = std.fmt.parseInt(i64, words.next() orelse return null, 10) catch return null;
    return .{ .from_ms = from_ms, .until_ms = until_ms };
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

test "the note says when the count had the display" {
    const io = std.testing.io;
    var directory = std.testing.tmpDir(.{});
    defer directory.cleanup();
    var buffer: [max_path]u8 = undefined;
    const folder = buffer[0..try directory.dir.realPath(io, &buffer)];
    var display_buffer: [max_path]u8 = undefined;
    var environment: std.process.Environ.Map = .init(std.testing.allocator);
    defer environment.deinit();
    try environment.put("CARDPUTER_FB", try std.fmt.bufPrint(&display_buffer, "{s}/display", .{folder}));
    try std.testing.expectEqual(null, read(io, &environment));
    write(io, &environment, .{ .from_ms = 5000, .until_ms = 9000 });
    const span = read(io, &environment).?;
    for ([_]struct { i64, bool }{ .{ 4999, false }, .{ 5000, true }, .{ 9000, true }, .{ 9001, false } }) |case| try std.testing.expectEqual(case[1], span.has(case[0]));
    // Half a note, as while it is written, says nothing.
    try directory.dir.writeFile(io, .{ .sub_path = "display.covered", .data = "5000" });
    try std.testing.expectEqual(null, read(io, &environment));
}
