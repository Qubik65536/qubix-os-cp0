//! The frequencies that satellites send on, from the list in radios.txt and from one of the user's own.

const std = @import("std");
const kit = @import("kit");

pub const Radio = struct {
    number: u32,
    mhz: f64,
    /// What is sent there, such as "Voice".
    use: kit.Text(12),
};

/// When the built-in list was last compared with its sources.
pub const checked_on = "Dec 23, 2026";

/// The most frequencies of one satellite that the app shows.
pub const max_of_one = 8;

fn parse(line: []const u8) ?Radio {
    if (line.len == 0 or line[0] == '#') return null;
    var fields = std.mem.tokenizeAny(u8, line, " \t");
    const number = std.fmt.parseInt(u32, fields.next() orelse return null, 10) catch return null;
    const mhz = std.fmt.parseFloat(f64, fields.next() orelse return null) catch return null;
    if (!(mhz > 0 and mhz < 100_000)) return null;
    return .{ .number = number, .mhz = mhz, .use = .init(std.mem.trim(u8, fields.rest(), " \t")) };
}

pub const Radios = struct {
    items: [128]Radio = undefined,
    count: usize = 0,

    /// Adds the lines of a list. Those added first come first.
    pub fn add(self: *Radios, text: []const u8) void {
        var lines = std.mem.tokenizeAny(u8, text, "\r\n");
        while (lines.next()) |line| {
            const radio = parse(line) orelse continue;
            if (self.count == self.items.len) return std.log.info("only {d} frequencies are kept", .{self.count});
            self.items[self.count] = radio;
            self.count += 1;
        }
    }

    pub fn addBuiltIn(self: *Radios) void {
        self.add(@embedFile("radios.txt"));
    }

    pub fn of(self: *const Radios, number: u32, out: *[max_of_one]Radio) []const Radio {
        var found: usize = 0;
        for (self.items[0..self.count]) |radio| {
            if (radio.number != number or found == out.len) continue;
            // One in the user's list that is also built in shows once.
            for (out[0..found]) |known| {
                if (known.mhz == radio.mhz) break;
            } else {
                out[found] = radio;
                found += 1;
            }
        }
        return out[0..found];
    }

    pub fn has(self: *const Radios, number: u32) bool {
        for (self.items[0..self.count]) |radio| if (radio.number == number) return true;
        return false;
    }
};

test "the list is read whole, and the user's own lines come first" {
    var radios: Radios = .{};
    radios.add("# mine\n25544 145.990 my net\r\nnonsense\n25544 0 off\n25544 145.800 again\n");
    try std.testing.expectEqual(2, radios.count);
    radios.addBuiltIn();
    var lines = std.mem.tokenizeScalar(u8, @embedFile("radios.txt"), '\n');
    var expected: usize = 2;
    while (lines.next()) |line| expected += @intFromBool(line[0] != '#');
    try std.testing.expectEqual(expected, radios.count);
    var buffer: [max_of_one]Radio = undefined;
    const station = radios.of(25544, &buffer);
    try std.testing.expectEqual(6, station.len);
    // The screen shows the date of the list itself.
    try std.testing.expect(std.mem.indexOf(u8, @embedFile("radios.txt"), "Checked on " ++ checked_on) != null);
    try std.testing.expectEqual(145.990, station[0].mhz);
    try std.testing.expectEqualStrings("my net", station[0].use.get());
    try std.testing.expectEqualStrings("again", station[1].use.get());
    try std.testing.expect(radios.has(44909) and !radios.has(1));
}
