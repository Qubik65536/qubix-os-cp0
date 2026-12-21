//! Fitting text into a number of cells, one way for titles, tiles, labels, tabs and table
//! cells: characters stay whole, a Chinese one takes two cells, and the mark that shows a cut
//! is itself cut to the room.

const std = @import("std");
const font = @import("font.zig");
const utf8 = @import("utf8.zig");

/// Which part of a long text stays.
pub const Keep = enum {
    /// The start, as for a name: the end is cut.
    start,
    /// The end, as for a path: the start is cut, so the last folder shows.
    end,
};

pub const Options = struct {
    keep: Keep = .start,
    /// The mark where text was cut: "~" for names and titles, "..." for labels.
    marker: []const u8 = "~",
    /// Text after the part that may be cut, which stays whole, such as " 40 EN" after a path.
    suffix: []const u8 = "",
};

/// The start of text that takes at most a number of cells and bytes.
fn head(text: []const u8, cells: usize, bytes: usize) []const u8 {
    var index: usize = 0;
    var used: usize = 0;
    while (index < text.len) {
        const decoded = utf8.decode(text, index);
        const width = font.cellsOf(decoded.code);
        if (used + width > cells or index + decoded.length > bytes) break;
        used += width;
        index += decoded.length;
    }
    return text[0..index];
}

/// The end of text that takes at most a number of cells and bytes.
fn tail(text: []const u8, cells: usize, bytes: usize) []const u8 {
    var index: usize = text.len;
    var used: usize = 0;
    while (index > 0) {
        const start = utf8.previous(text, index);
        const width = font.cellsOf(utf8.decode(text, start).code);
        if (used + width > cells or text.len - start > bytes) break;
        used += width;
        index = start;
    }
    return text[index..];
}

/// Text in at most `cells` cells: whole when it fits, else cut where options.keep says, with
/// the marker at the cut and the suffix whole after it. A suffix wider than the room is fitted
/// like text. What is returned is the text itself, or bytes written into buffer.
pub fn fit(text: []const u8, cells: usize, options: Options, buffer: []u8) []const u8 {
    const suffix_cells = font.cells(options.suffix);
    if (suffix_cells > cells) return fit(options.suffix, cells, .{ .marker = options.marker }, buffer);
    const room = cells - suffix_cells;
    if (font.cells(text) <= room and text.len + options.suffix.len <= buffer.len) {
        if (options.suffix.len == 0) return text;
        @memcpy(buffer[0..text.len], text);
        @memcpy(buffer[text.len..][0..options.suffix.len], options.suffix);
        return buffer[0 .. text.len + options.suffix.len];
    }
    // The marker shrinks to the room, so it never reaches into a neighbour.
    const marker = head(options.marker, room, buffer.len -| options.suffix.len);
    const kept_room = room - font.cells(marker);
    const kept_bytes = buffer.len -| (marker.len + options.suffix.len);
    var length: usize = 0;
    switch (options.keep) {
        .start => {
            const kept = head(text, kept_room, kept_bytes);
            @memcpy(buffer[0..kept.len], kept);
            @memcpy(buffer[kept.len..][0..marker.len], marker);
            length = kept.len + marker.len;
        },
        .end => {
            const kept = tail(text, kept_room, kept_bytes);
            @memcpy(buffer[0..marker.len], marker);
            @memcpy(buffer[marker.len..][0..kept.len], kept);
            length = marker.len + kept.len;
        },
    }
    @memcpy(buffer[length..][0..options.suffix.len], options.suffix);
    return buffer[0 .. length + options.suffix.len];
}

fn expectFit(expected: []const u8, text: []const u8, cells: usize, options: Options) !void {
    var buffer: [64]u8 = undefined;
    const result = fit(text, cells, options, &buffer);
    try std.testing.expectEqualStrings(expected, result);
    try std.testing.expect(font.cells(result) <= cells);
}

test "text that fits stays whole, and a long one ends in its marker" {
    try expectFit("settings", "settings", 8, .{});
    try expectFit("christmas-~", "christmas-tree", 11, .{});
    try expectFit("abcd...", "abcdefgh", 7, .{ .marker = "..." });
}

test "the marker itself fits: zero to three cells" {
    try expectFit("", "abcdefgh", 0, .{ .marker = "..." });
    try expectFit(".", "abcdefgh", 1, .{ .marker = "..." });
    try expectFit("..", "abcdefgh", 2, .{ .marker = "..." });
    try expectFit("...", "abcdefgh", 3, .{ .marker = "..." });
    try expectFit("~", "abcdefgh", 1, .{});
    try expectFit("", "abcdefgh", 0, .{});
}

test "a Chinese character that would cross the cut is left out whole" {
    try expectFit("ab...", "ab\u{4f60}\u{597d}cd", 6, .{ .marker = "..." });
    try expectFit("ab\u{4f60}~", "ab\u{4f60}\u{597d}cd", 6, .{});
    try expectFit("~\u{597d}cd", "ab\u{4f60}\u{597d}cd", 6, .{ .keep = .end });
    try expectFit("\u{4f60}\u{597d}", "\u{4f60}\u{597d}", 4, .{});
}

test "a path keeps its end, and a suffix stays whole" {
    try expectFit(".../files/src/", "~/projects/qubix/apps/files/src/", 14, .{ .keep = .end, .marker = "..." });
    try expectFit("...b/c 40 EN", "~/a/b/c", 12, .{ .keep = .end, .marker = "...", .suffix = " 40 EN" });
    try expectFit("~/a/b/c 40 EN", "~/a/b/c", 13, .{ .keep = .end, .marker = "...", .suffix = " 40 EN" });
    try expectFit("calc~ EN", "calculator", 8, .{ .suffix = " EN" });
    // A suffix wider than the room is fitted like any text.
    try expectFit("26-6~", "~/a", 5, .{ .suffix = "26-65 EN" });
}

test "a small buffer cuts on a character, never inside one" {
    var buffer: [5]u8 = undefined;
    const result = fit("a\u{4f60}\u{597d}b", 10, .{}, &buffer);
    try std.testing.expectEqualStrings("a\u{4f60}~", result);
}
