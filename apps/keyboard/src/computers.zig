//! Saved computers: the system of the computer on the USB cable, and the Bluetooth LE computers
//! that have paired. The file has one line each: "usb linux", or "computer linux Laptop".

const std = @import("std");
const Profile = @import("profile.zig").Profile;

pub const max_saved = 8;
pub const max_name = 20;
pub const max_file_size = 1024;

pub const Computer = struct {
    name_buffer: [max_name]u8 = undefined,
    name_len: usize = 0,
    profile: Profile = .linux,

    pub fn init(name_text: []const u8, profile: Profile) Computer {
        var computer: Computer = .{ .profile = profile };
        const kept = name_text[0..@min(name_text.len, max_name)];
        @memcpy(computer.name_buffer[0..kept.len], kept);
        computer.name_len = kept.len;
        return computer;
    }

    pub fn name(self: *const Computer) []const u8 {
        return self.name_buffer[0..self.name_len];
    }
};

pub const Computers = struct {
    usb_profile: Profile = .linux,
    saved: [max_saved]Computer = undefined,
    count: usize = 0,

    pub fn parse(text: []const u8) Computers {
        var computers: Computers = .{};
        var lines = std.mem.tokenizeAny(u8, text, "\r\n");
        while (lines.next()) |line| {
            if (line.len == 0 or line[0] == '#') continue;
            var words = std.mem.tokenizeScalar(u8, line, ' ');
            const kind = words.next() orelse continue;
            const profile = std.meta.stringToEnum(Profile, words.next() orelse continue) orelse continue;
            if (std.mem.eql(u8, kind, "usb")) computers.usb_profile = profile;
            if (std.mem.eql(u8, kind, "computer")) {
                const rest = std.mem.trim(u8, words.rest(), " ");
                if (rest.len > 0) _ = computers.add(rest, profile);
            }
        }
        return computers;
    }

    pub fn format(self: *const Computers, buffer: *[max_file_size]u8) []const u8 {
        var length = (std.fmt.bufPrint(buffer, "# Keyboard and mouse: the system of each computer.\nusb {t}\n", .{self.usb_profile}) catch unreachable).len;
        for (self.saved[0..self.count]) |*computer| {
            length += (std.fmt.bufPrint(buffer[length..], "computer {t} {s}\n", .{ computer.profile, computer.name() }) catch unreachable).len;
        }
        return buffer[0..length];
    }

    pub fn find(self: *const Computers, name: []const u8) ?usize {
        for (self.saved[0..self.count], 0..) |*computer, index| if (std.mem.eql(u8, computer.name(), name)) return index;
        return null;
    }

    /// Saves a computer once. When the list is full the oldest goes. Returns its place.
    pub fn add(self: *Computers, name: []const u8, profile: Profile) usize {
        if (self.find(name[0..@min(name.len, max_name)])) |index| return index;
        if (self.count == max_saved) {
            std.mem.copyForwards(Computer, self.saved[0 .. max_saved - 1], self.saved[1..max_saved]);
            self.count -= 1;
        }
        self.saved[self.count] = .init(name, profile);
        self.count += 1;
        return self.count - 1;
    }
};

test "computers are written as they are read" {
    var computers: Computers = .{ .usb_profile = .macos };
    _ = computers.add("Laptop", .windows);
    _ = computers.add("Studio PC", .linux);
    try std.testing.expectEqual(0, computers.add("Laptop", .linux));
    var buffer: [max_file_size]u8 = undefined;
    const text = computers.format(&buffer);
    const again = Computers.parse(text);
    try std.testing.expectEqual(Profile.macos, again.usb_profile);
    try std.testing.expectEqual(2, again.count);
    try std.testing.expectEqualStrings("Studio PC", again.saved[1].name());
    try std.testing.expectEqual(Profile.windows, again.saved[0].profile);
}

test "bad lines are skipped and a full list drops the oldest" {
    var computers = Computers.parse("usb amiga\ncomputer linux\ncomputer beos Box\nphone linux X\n");
    try std.testing.expectEqual(0, computers.count);
    try std.testing.expectEqual(Profile.linux, computers.usb_profile);
    var name: [4]u8 = undefined;
    for (0..max_saved + 2) |index| _ = computers.add(std.fmt.bufPrint(&name, "C{d}", .{index}) catch unreachable, .linux);
    try std.testing.expectEqual(max_saved, computers.count);
    try std.testing.expectEqualStrings("C2", computers.saved[0].name());
}
