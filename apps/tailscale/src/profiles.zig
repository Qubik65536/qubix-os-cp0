//! The tailnets saved on this device, from "tailscale switch --list", and which one is active.
//! The list reads like this, with a star after the active account:
//!
//!     ID    Tailnet       Account
//!     a1b2  home.example  user@example.com*

const std = @import("std");

pub const max_profiles = 8;

pub const Profile = struct {
    id_buffer: [32]u8 = undefined,
    id_len: usize = 0,
    name_buffer: [48]u8 = undefined,
    name_len: usize = 0,
    active: bool = false,

    pub fn id(self: *const Profile) []const u8 {
        return self.id_buffer[0..self.id_len];
    }

    pub fn name(self: *const Profile) []const u8 {
        return self.name_buffer[0..self.name_len];
    }
};

pub const Profiles = struct {
    profiles: [max_profiles]Profile = undefined,
    count: usize = 0,

    pub fn all(self: *const Profiles) []const Profile {
        return self.profiles[0..self.count];
    }

    pub fn active(self: *const Profiles) ?usize {
        for (self.all(), 0..) |profile, index| if (profile.active) return index;
        return null;
    }

    pub fn find(self: *const Profiles, id: []const u8) ?usize {
        for (self.all(), 0..) |*profile, index| if (std.mem.eql(u8, profile.id(), id)) return index;
        return null;
    }

    /// Marks one profile active, as after a switch.
    pub fn activate(self: *Profiles, index: usize) void {
        for (self.profiles[0..self.count], 0..) |*profile, at| profile.active = at == index;
    }
};

fn copyInto(buffer: []u8, text: []const u8) usize {
    const length = @min(buffer.len, text.len);
    @memcpy(buffer[0..length], text[0..length]);
    return length;
}

/// Reads the list. Lines before the column names, such as a warning about versions, are skipped.
pub fn parse(text: []const u8, profiles: *Profiles) void {
    profiles.* = .{};
    var seen_header = false;
    var lines = std.mem.tokenizeAny(u8, text, "\r\n");
    while (lines.next()) |line| {
        var words = std.mem.tokenizeAny(u8, line, " \t");
        const first = words.next() orelse continue;
        if (!seen_header) {
            seen_header = std.mem.eql(u8, first, "ID");
            continue;
        }
        if (profiles.count == max_profiles) return;
        // The tailnet's name is everything between the ID and the account.
        const rest = std.mem.trim(u8, line[words.index..], " \t");
        const split = std.mem.lastIndexOfAny(u8, rest, " \t") orelse continue;
        const account = rest[split + 1 ..];
        const tailnet = std.mem.trim(u8, rest[0..split], " \t");
        var profile: Profile = .{ .active = std.mem.endsWith(u8, account, "*") };
        profile.id_len = copyInto(&profile.id_buffer, first);
        profile.name_len = copyInto(&profile.name_buffer, tailnet);
        profiles.profiles[profiles.count] = profile;
        profiles.count += 1;
    }
}

test "the saved tailnets, with the active one marked" {
    var profiles: Profiles = .{};
    parse(
        \\Warning: client version "1.80.0" != tailscaled server version "1.82.0"
        \\ID    Tailnet          Account
        \\a1b2  home.example     user@example.com*
        \\c3d4  lab.example      user@example.org
        \\e5f6  Club Network     member@example.net
        \\
    , &profiles);
    try std.testing.expectEqual(3, profiles.count);
    try std.testing.expectEqualStrings("a1b2", profiles.profiles[0].id());
    try std.testing.expectEqualStrings("home.example", profiles.profiles[0].name());
    try std.testing.expectEqualStrings("Club Network", profiles.profiles[2].name());
    try std.testing.expectEqual(0, profiles.active().?);
    try std.testing.expectEqual(1, profiles.find("c3d4").?);
    profiles.activate(1);
    try std.testing.expectEqual(1, profiles.active().?);
    try std.testing.expect(!profiles.profiles[0].active);
}

test "no list, no profiles" {
    var profiles: Profiles = .{};
    parse("", &profiles);
    try std.testing.expectEqual(0, profiles.count);
    parse("ID  Tailnet  Account\nbroken\n", &profiles);
    try std.testing.expectEqual(0, profiles.count);
    try std.testing.expectEqual(null, profiles.active());
}
