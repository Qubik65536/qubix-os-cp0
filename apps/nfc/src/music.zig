//! Music cards: a card's tag ID linked to an album of the local music library. The links and
//! the audio stay on the device. The card can be any tag that NFC reads, also a blank one.
//!
//! The library is a folder of album folders. Its file cards.txt has one line per card: the
//! card's number, its tag ID and the album's folder, such as
//!
//!     01 04:00:00:00:00:00:06 Night Shift
//!
//! Starting the album in Music isn't built yet.

const std = @import("std");
const kit = @import("kit");

pub const links_file = "cards.txt";
/// How much of that file is read.
const max_links = 8192;
const audio_extensions = [_][]const u8{ ".mp3", ".flac", ".ogg", ".opus", ".m4a", ".aac", ".wav" };

pub const Uid = [7]u8;

/// Reads a tag ID written as seven hexadecimal bytes separated by colons.
pub fn parseUid(text: []const u8) ?Uid {
    var uid: Uid = undefined;
    var parts = std.mem.splitScalar(u8, text, ':');
    for (&uid) |*byte| {
        const part = parts.next() orelse return null;
        if (part.len != 2) return null;
        byte.* = std.fmt.parseInt(u8, part, 16) catch return null;
    }
    return if (parts.next() == null) uid else null;
}

pub const Link = struct {
    number: []const u8,
    album: []const u8,
};

/// The link of a card in the text of cards.txt.
pub fn findLink(text: []const u8, uid: Uid) ?Link {
    var lines = std.mem.splitScalar(u8, text, '\n');
    while (lines.next()) |raw| {
        const line = std.mem.trim(u8, raw, " \t\r");
        if (line.len == 0 or line[0] == '#') continue;
        var words = std.mem.tokenizeAny(u8, line, " \t");
        const number = words.next() orelse continue;
        const id = parseUid(words.next() orelse continue) orelse continue;
        const album = std.mem.trim(u8, words.rest(), " \t");
        if (album.len == 0 or !std.mem.eql(u8, &id, &uid)) continue;
        return .{ .number = number, .album = album };
    }
    return null;
}

fn isAudio(name: []const u8) bool {
    for (audio_extensions) |extension| {
        if (name.len > extension.len and std.ascii.eqlIgnoreCase(name[name.len - extension.len ..], extension)) return true;
    }
    return false;
}

/// The tracks of an album folder, or nothing when it is missing.
pub fn countTracks(io: std.Io, library: std.Io.Dir, album: []const u8) ?usize {
    // An album is one folder of the library, never a path out of it.
    if (std.mem.indexOfAny(u8, album, "/\\") != null or std.mem.eql(u8, album, "..") or std.mem.eql(u8, album, ".")) return null;
    var folder = library.openDir(io, album, .{ .iterate = true }) catch return null;
    defer folder.close(io);
    var count: usize = 0;
    var entries = folder.iterate();
    while (entries.next(io) catch null) |entry| {
        if (entry.kind != .directory and isAudio(entry.name)) count += 1;
    }
    return count;
}

/// A card as the screen shows it.
pub const Card = struct {
    number_buffer: [8]u8 = undefined,
    number_len: usize = 0,
    album_buffer: [255]u8 = undefined,
    album_len: usize = 0,
    /// Nothing when the album is missing from the library.
    tracks: ?usize = null,

    pub fn number(self: *const Card) []const u8 {
        return self.number_buffer[0..self.number_len];
    }

    pub fn album(self: *const Card) []const u8 {
        return self.album_buffer[0..self.album_len];
    }
};

/// Looks a tag up in the library's links. Returns nothing for a tag that is no music card.
pub fn lookUp(io: std.Io, library_path: []const u8, uid: Uid) ?Card {
    if (library_path.len == 0) return null;
    var library = std.Io.Dir.cwd().openDir(io, library_path, .{}) catch return null;
    defer library.close(io);
    // The start of a name can be the name of another album.
    var buffer: [max_links + 1]u8 = undefined;
    const text = kit.paths.readFile(io, library, links_file, &buffer) catch return null;
    const link = findLink(kit.paths.wholeLines(text, max_links), uid) orelse return null;
    var card: Card = .{};
    card.number_len = @min(link.number.len, card.number_buffer.len);
    @memcpy(card.number_buffer[0..card.number_len], link.number[0..card.number_len]);
    card.album_len = @min(link.album.len, card.album_buffer.len);
    @memcpy(card.album_buffer[0..card.album_len], link.album[0..card.album_len]);
    card.tracks = countTracks(io, library, card.album());
    return card;
}

test "links are found by tag ID, and other lines are skipped" {
    const text = "# cards\n01 04:00:00:00:00:00:06 Night Shift\n\nbroken line\n02 04:00:00:00:00:00:07   Day Trip  \n";
    const night = findLink(text, .{ 4, 0, 0, 0, 0, 0, 6 }).?;
    try std.testing.expectEqualStrings("01", night.number);
    try std.testing.expectEqualStrings("Night Shift", night.album);
    try std.testing.expectEqualStrings("Day Trip", findLink(text, .{ 4, 0, 0, 0, 0, 0, 7 }).?.album);
    try std.testing.expectEqual(null, findLink(text, .{ 4, 0, 0, 0, 0, 0, 8 }));
    try std.testing.expectEqual(null, parseUid("04:00:00"));
    try std.testing.expectEqual(null, parseUid("04:00:00:00:00:00:06:00"));
    try std.testing.expectEqual(null, parseUid("04:00:00:00:00:00:XY"));
}

test "albums are counted in a library folder, and a missing one changes nothing" {
    const io = std.testing.io;
    var library = std.testing.tmpDir(.{});
    defer library.cleanup();
    try library.dir.createDirPath(io, "Night Shift/art");
    for ([_][]const u8{ "01.ogg", "02.FLAC", "cover.jpg", "notes.txt" }) |name| {
        var path: [64]u8 = undefined;
        try library.dir.writeFile(io, .{ .sub_path = try std.fmt.bufPrint(&path, "Night Shift/{s}", .{name}), .data = "" });
    }
    try library.dir.writeFile(io, .{ .sub_path = links_file, .data = "01 04:00:00:00:00:00:06 Night Shift\n02 04:00:00:00:00:00:07 Day Trip\n03 04:00:00:00:00:00:08 ../etc\n" });
    var path_buffer: [1024]u8 = undefined;
    const path = path_buffer[0..try library.dir.realPathFile(io, ".", &path_buffer)];

    const night = lookUp(io, path, .{ 4, 0, 0, 0, 0, 0, 6 }).?;
    try std.testing.expectEqual(2, night.tracks.?);
    const missing = lookUp(io, path, .{ 4, 0, 0, 0, 0, 0, 7 }).?;
    try std.testing.expectEqual(null, missing.tracks);
    try std.testing.expectEqual(null, lookUp(io, path, .{ 4, 0, 0, 0, 0, 0, 8 }).?.tracks);
    try std.testing.expectEqual(null, lookUp(io, path, .{ 4, 0, 0, 0, 0, 0, 9 }));
    try std.testing.expectEqual(null, lookUp(io, "", .{ 4, 0, 0, 0, 0, 0, 6 }));
}

test "a link that is cut off in a long file is none" {
    const io = std.testing.io;
    var library = std.testing.tmpDir(.{});
    defer library.cleanup();
    var path_buffer: [256]u8 = undefined;
    const path = try std.fmt.bufPrint(&path_buffer, ".zig-cache/tmp/{s}", .{library.sub_path});
    const line = "\n01 04:00:00:00:00:00:06 Night";
    var text: [max_links + 16]u8 = @splat('#');
    @memcpy(text[max_links - line.len ..][0..line.len], line);
    @memcpy(text[max_links..][0..7], " Shift\n");
    for ([_]usize{ max_links, max_links + 7 }) |size| {
        try library.dir.writeFile(io, .{ .sub_path = links_file, .data = text[0..size] });
        const card = lookUp(io, path, .{ 4, 0, 0, 0, 0, 0, 6 });
        if (size == max_links) try std.testing.expectEqualStrings("Night", card.?.album()) else try std.testing.expectEqual(null, card);
    }
}

test "a pipe in place of the links isn't waited for" {
    if (@import("builtin").os.tag == .windows) return error.SkipZigTest;
    const io = std.testing.io;
    var library = std.testing.tmpDir(.{});
    defer library.cleanup();
    var paths: [2][256]u8 = undefined;
    const path = try std.fmt.bufPrint(&paths[0], ".zig-cache/tmp/{s}", .{library.sub_path});
    var pipes: kit.paths.TestPipes = try .make(io, &.{try std.fmt.bufPrint(&paths[1], "{s}/" ++ links_file, .{path})});
    const card = lookUp(io, path, .{ 4, 0, 0, 0, 0, 0, 6 });
    try pipes.expectNoWait();
    try std.testing.expectEqual(null, card);
}
