//! Texts that stay as long as the system, each only once. The names and the paths of the apps are read
//! again and again, while an open app, Search or an older list may still have those from before.

const std = @import("std");

pub const Strings = struct {
    texts: std.StringHashMapUnmanaged(void) = .empty,
    lists: std.ArrayList([]const []const u8) = .empty,

    /// The kept copy of a text.
    pub fn keep(self: *Strings, gpa: std.mem.Allocator, text: []const u8) std.mem.Allocator.Error![]const u8 {
        if (self.texts.getKey(text)) |kept| return kept;
        const own = try gpa.dupe(u8, text);
        try self.texts.put(gpa, own, {});
        return own;
    }

    /// The kept copy of a few texts, such as the arguments of a command.
    pub fn keepList(self: *Strings, gpa: std.mem.Allocator, texts: []const []const u8) std.mem.Allocator.Error![]const []const u8 {
        if (texts.len == 0) return &.{};
        for (self.lists.items) |kept| if (kept.len == texts.len) {
            for (kept, texts) |one, other| {
                if (!std.mem.eql(u8, one, other)) break;
            } else return kept;
        };
        const own = try gpa.alloc([]const u8, texts.len);
        for (own, texts) |*place, text| place.* = try self.keep(gpa, text);
        try self.lists.append(gpa, own);
        return own;
    }
};

test "a text is kept once, and stays where it is" {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    const gpa = arena.allocator();
    var strings: Strings = .{};
    var buffer: [4]u8 = "tide".*;
    const first = try strings.keep(gpa, &buffer);
    buffer = "ebbs".*;
    try std.testing.expectEqualStrings("tide", first);
    try std.testing.expectEqual(first.ptr, (try strings.keep(gpa, "tide")).ptr);
    const words = try strings.keepList(gpa, &.{ "--now", "tide" });
    try std.testing.expectEqual(words.ptr, (try strings.keepList(gpa, &.{ "--now", "tide" })).ptr);
    try std.testing.expect(words.ptr != (try strings.keepList(gpa, &.{ "--now", "ebbs" })).ptr);
}
