//! Music cards: a card's tag ID linked to an album of the local music library. The links and
//! the audio stay on the device; the card itself can be any tag.
//!
//! The library is a folder of album folders. Its file cards.txt has one line per card: the
//! card's number, its tag ID and the album's folder, such as
//!
//!     01 04:00:00:00:00:00:06 Night Shift
//!
//! The local player isn't built yet, so Player only remembers which album plays.

const std = @import("std");

pub const links_file = "cards.txt";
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
    album_buffer: [64]u8 = undefined,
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
    var buffer: [8192]u8 = undefined;
    const text = library.readFile(io, links_file, &buffer) catch return null;
    const link = findLink(text, uid) orelse return null;
    var card: Card = .{};
    card.number_len = @min(link.number.len, card.number_buffer.len);
    @memcpy(card.number_buffer[0..card.number_len], link.number[0..card.number_len]);
    card.album_len = @min(link.album.len, card.album_buffer.len);
    @memcpy(card.album_buffer[0..card.album_len], link.album[0..card.album_len]);
    card.tracks = countTracks(io, library, card.album());
    return card;
}

pub const Player = struct {
    album_buffer: [64]u8 = undefined,
    album_len: usize = 0,

    pub fn playing(self: *const Player) ?[]const u8 {
        return if (self.album_len > 0) self.album_buffer[0..self.album_len] else null;
    }

    /// Starts an album. A card whose album is missing, or the album that plays already,
    /// changes nothing. Returns whether playback changed.
    pub fn play(self: *Player, card: *const Card) bool {
        if (card.tracks == null or card.tracks.? == 0) return false;
        if (self.playing()) |current| if (std.mem.eql(u8, current, card.album())) return false;
        self.album_len = card.album_len;
        @memcpy(self.album_buffer[0..card.album_len], card.album());
        return true;
    }
};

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

    var player: Player = .{};
    try std.testing.expect(!player.play(&missing));
    try std.testing.expectEqual(null, player.playing());
    try std.testing.expect(player.play(&night));
    // A second tap, then a missing album: still the same album.
    try std.testing.expect(!player.play(&night));
    try std.testing.expect(!player.play(&missing));
    try std.testing.expectEqualStrings("Night Shift", player.playing().?);
}
