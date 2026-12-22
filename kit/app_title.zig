//! The name of an app as people read it, made from the name of its folder: christmas-tree is
//! "Christmas Tree". An app can say another one with title = in its app.conf.

const std = @import("std");

/// Words that are written in their own way.
const special = [_][]const u8{ "GPS", "NFC", "SSH", "USB", "OCaml", "LoRa" };

/// The title for a name, in the buffer. A name that doesn't fit is cut.
pub fn titleOf(name: []const u8, buffer: []u8) []const u8 {
    const title = buffer[0..@min(name.len, buffer.len)];
    @memcpy(title, name[0..title.len]);
    std.mem.replaceScalar(u8, title, '-', ' ');
    var start: usize = 0;
    while (start < title.len) {
        const end = std.mem.indexOfScalarPos(u8, title, start, ' ') orelse title.len;
        const word = title[start..end];
        if (word.len > 0) word[0] = std.ascii.toUpper(word[0]);
        for (special) |right| if (std.ascii.eqlIgnoreCase(word, right)) @memcpy(word, right);
        start = end + 1;
    }
    return title;
}

test "a title has a capital for each word, and its own way for some" {
    var buffer: [32]u8 = undefined;
    for ([_][2][]const u8{ .{ "christmas-tree", "Christmas Tree" }, .{ "gps", "GPS" }, .{ "ocaml", "OCaml" }, .{ "ssh-keys", "SSH Keys" }, .{ "Dice Cup", "Dice Cup" }, .{ "", "" } }) |pair|
        try std.testing.expectEqualStrings(pair[1], titleOf(pair[0], &buffer));
    try std.testing.expectEqualStrings("Chr", titleOf("christmas-tree", buffer[0..3]));
}
