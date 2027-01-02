//! Short text kept inside a struct, for a name or a message that must outlive where it came from.

const std = @import("std");
const utf8 = @import("utf8.zig");

pub fn Text(comptime capacity: usize) type {
    return struct {
        bytes: [capacity]u8 = undefined,
        length: usize = 0,

        const Self = @This();

        /// Keeps as much of the text as fits.
        pub fn init(text: []const u8) Self {
            var self: Self = .{};
            self.set(text);
            return self;
        }

        pub fn set(self: *Self, text: []const u8) void {
            const kept: usize = @min(text.len, capacity);
            @memcpy(self.bytes[0..kept], text[0..kept]);
            self.length = kept;
        }

        /// Keeps a sentence. One that has more bytes than the capacity ends in "...", so that everyone sees that there was more. It is
        /// cut after a word, or after a character when the last word that would stay whole ends in the first half, as in Chinese or before
        /// a long name. Below three bytes there are only as many dots as fit.
        pub fn setSentence(self: *Self, text: []const u8) void {
            const mark = "..."[0..@min(3, capacity)];
            if (text.len <= capacity) return self.set(text);
            var end: usize = capacity - mark.len;
            // Never inside a character.
            while (end > 0 and text[end] & 0xC0 == 0x80) end -= 1;
            if (std.mem.lastIndexOfScalar(u8, text[0 .. end + 1], ' ')) |space| if (space >= end / 2) {
                end = space;
            };
            self.set(std.mem.trimEnd(u8, text[0..end], " .,;:"));
            @memcpy(self.bytes[self.length..][0..mark.len], mark);
            self.length += mark.len;
        }

        /// Keeps a name that came from somewhere else, such as another device: without control
        /// characters, and with a question mark for each byte that is no UTF-8.
        pub fn setForeign(self: *Self, text: []const u8) void {
            self.length = 0;
            var at: usize = 0;
            while (at < text.len) {
                const decoded = utf8.decode(text, at);
                const piece = if (decoded.code == utf8.replacement) "?" else if (decoded.code < ' ' or decoded.code >= 0x7F and decoded.code < 0xA0) " " else text[at..][0..decoded.length];
                if (piece.len > capacity - self.length) return;
                @memcpy(self.bytes[self.length..][0..piece.len], piece);
                self.length += piece.len;
                at += decoded.length;
            }
        }

        /// Formats into the text. What doesn't fit is cut.
        pub fn print(self: *Self, comptime format: []const u8, arguments: anytype) void {
            self.length = if (std.fmt.bufPrint(&self.bytes, format, arguments)) |printed| printed.len else |_| capacity;
        }

        pub fn get(self: *const Self) []const u8 {
            return self.bytes[0..self.length];
        }
    };
}

/// Before anybody has looked at a message, and then for each of its characters. People read about 15 characters in a second.
const notice_ms = 1000;
const character_ms = 65;

/// How long a message has to stay so that it can be read, and at least `least_ms`.
pub fn readingMs(text: []const u8, least_ms: u32) u32 {
    return @max(least_ms, notice_ms + character_ms * @as(u32, @intCast(@min(text.len, 1000))));
}

test "a long message stays longer, and a short one as long as before" {
    try std.testing.expectEqual(3000, readingMs("Saved.", 3000));
    try std.testing.expectEqual(1000 + 65 * 120, readingMs(&@as([120]u8, @splat('a')), 3000));
    try std.testing.expectEqual(66_000, readingMs(&@as([5000]u8, @splat('a')), 0));
}

test "text keeps what fits" {
    var name: Text(4) = .init("pocket");
    try std.testing.expectEqualStrings("pock", name.get());
    name.print("{d}", .{12});
    try std.testing.expectEqualStrings("12", name.get());
    name.print("{s}", .{"too long"});
    try std.testing.expectEqual(4, name.get().len);
}

test "a sentence that is too long ends after a word or a character, and says so" {
    const cases = [_][2][]const u8{
        .{ "", "" },
        .{ "It is busy.", "It is busy." },
        .{ "Exactly 16 bytes", "Exactly 16 bytes" },
        .{ "Another program is busy", "Another..." },
        // The end of a word and of a sentence at the limit.
        .{ "Another progr is busy", "Another progr..." },
        .{ "It is a no. Not now.", "It is a no..." },
        .{ "org.example.Program", "org.example.P..." },
        // The limit is inside the \u{e9}, and then inside a Chinese character.
        .{ "abcdefghijkl\u{e9}\u{e9}\u{e9}", "abcdefghijkl..." },
        .{ "\u{4f60}\u{597d}\u{4f60}\u{597d}\u{4f60}\u{597d}", "\u{4f60}\u{597d}\u{4f60}\u{597d}..." },
    };
    for (cases) |case| {
        var kept: Text(16) = .{};
        kept.setSentence(case[0]);
        try std.testing.expectEqualStrings(case[1], kept.get());
        try std.testing.expect(std.unicode.utf8ValidateSlice(kept.get()));
    }
}

test "a sentence keeps what it can in the smallest room" {
    inline for (.{ .{ "", "" }, .{ "O", "." }, .{ "OK", ".." }, .{ "Yes", "..." }, .{ "Okay", "N..." } }, 0..) |case, room| {
        var kept: Text(room) = .{};
        kept.setSentence(case[0]);
        try std.testing.expectEqualStrings(case[0], kept.get());
        kept.setSentence("No \u{e9}\u{e9}\u{e9}\u{e9}");
        try std.testing.expectEqualStrings(case[1], kept.get());
    }
    // Three bytes for each character: 40 of them fit into 120 bytes, and of 41 there are 39 and the dots.
    var kept: Text(120) = .{};
    const many: [41][3]u8 = @splat("\u{7535}".*);
    kept.setSentence(std.mem.asBytes(many[0..40]));
    try std.testing.expectEqualStrings(std.mem.asBytes(many[0..40]), kept.get());
    kept.setSentence(std.mem.asBytes(&many));
    try std.testing.expectEqual(120, kept.length);
    try std.testing.expectEqualStrings(std.mem.asBytes(many[0..39]), kept.get()[0..117]);
    try std.testing.expectEqualStrings("...", kept.get()[117..]);
}

test "a name from somewhere else can't do anything" {
    var name: Text(12) = .{};
    name.setForeign("\x1b[1mP\xffd \u{85}caf\u{e9}\u{e9}");
    try std.testing.expectEqualStrings(" [1mP?d  caf", name.get());
    name.setForeign("Caf\u{e9} 你好你好");
    try std.testing.expectEqualStrings("Caf\u{e9} 你好", name.get());
}
