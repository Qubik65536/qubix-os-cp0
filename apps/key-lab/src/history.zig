//! What Key Lab knows about keys: where each sits on the keyboard, the character its key
//! shows, the bits of its ASCII code, and the last eight presses.

const std = @import("std");

pub const columns = 11;
pub const rows = 4;

/// The keyboard of the CardputerZero, row by row, as the keys sit on the device: a grid, not
/// staggered. _ is a key that types no letter or digit: Backspace at the end of the first row,
/// Sym, Shift and Enter, then Fn, Ctrl, Alt and Space.
pub const layout = [rows]*const [columns]u8{
    "1234567890_",
    "_QWERTYUIOP",
    "_ASDFGHJKL_",
    "___ZXCVBNM_",
};

/// The character a key shows for a typed character: capitals, as printed on the keys.
/// Anything but a letter or digit has none.
pub fn shown(character: u8) ?u8 {
    if (std.ascii.isDigit(character)) return character;
    if (std.ascii.isAlphabetic(character)) return std.ascii.toUpper(character);
    return null;
}

pub const Place = struct { row: usize, column: usize };

/// Where the key with this character sits.
pub fn place(character: u8) ?Place {
    if (character == '_') return null;
    for (layout, 0..) |keys, row| {
        if (std.mem.indexOfScalar(u8, keys, character)) |column| return .{ .row = row, .column = column };
    }
    return null;
}

/// The eight bits of an ASCII code, the most significant first.
pub fn bits(code: u8) [8]bool {
    var result: [8]bool = undefined;
    for (&result, 0..) |*bit, index| bit.* = code >> @intCast(7 - index) & 1 == 1;
    return result;
}

/// The last eight characters, the oldest first.
pub const History = struct {
    pub const capacity = 8;

    characters: [capacity]u8 = @splat(0),
    count: usize = 0,

    pub fn add(self: *History, character: u8) void {
        if (self.count == capacity) {
            std.mem.copyForwards(u8, self.characters[0 .. capacity - 1], self.characters[1..]);
            self.count -= 1;
        }
        self.characters[self.count] = character;
        self.count += 1;
    }

    pub fn items(self: *const History) []const u8 {
        return self.characters[0..self.count];
    }

    pub fn last(self: *const History) ?u8 {
        return if (self.count == 0) null else self.characters[self.count - 1];
    }

    pub fn contains(self: *const History, character: u8) bool {
        return std.mem.indexOfScalar(u8, self.items(), character) != null;
    }
};

test "X is 88, or 01011000 in binary" {
    try std.testing.expectEqual('X', shown('x').?);
    try std.testing.expectEqual(88, shown('x').?);
    const expected = [8]bool{ false, true, false, true, true, false, false, false };
    try std.testing.expectEqual(expected, bits(shown('x').?));
    try std.testing.expectEqual('7', shown('7').?);
    try std.testing.expectEqual(null, shown('!'));
    try std.testing.expectEqual(null, shown('_'));
}

test "every letter and digit has one key, where the device has it" {
    for ("ABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789") |character| {
        var found: usize = 0;
        for (layout) |keys| found += std.mem.count(u8, keys, &.{character});
        try std.testing.expectEqual(1, found);
    }
    try std.testing.expectEqual(Place{ .row = 1, .column = 1 }, place('Q').?);
    try std.testing.expectEqual(Place{ .row = 2, .column = 1 }, place('A').?);
    try std.testing.expectEqual(Place{ .row = 3, .column = 3 }, place('Z').?);
    try std.testing.expectEqual(Place{ .row = 0, .column = 9 }, place('0').?);
    try std.testing.expectEqual(null, place('_'));
}

test "the history keeps the last eight, the oldest first" {
    var history: History = .{};
    try std.testing.expectEqual(null, history.last());
    for ("QUBIX") |character| history.add(character);
    try std.testing.expectEqualStrings("QUBIX", history.items());
    for ("1234567890") |character| history.add(character);
    try std.testing.expectEqualStrings("34567890", history.items());
    try std.testing.expectEqual('0', history.last().?);
    try std.testing.expect(history.contains('3') and !history.contains('Q'));
}
