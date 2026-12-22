//! Debian packages: names, which of two versions is newer, and which packages dpkg has installed.

const std = @import("std");

/// The longest package name and version the Store keeps.
pub const max_name = 64;
pub const max_version = 64;

/// Lowercase letters, digits, +, - and dots, starting with a letter or digit, two at least. So
/// a name is never an option of apt's, and never a path.
pub fn isValidName(name: []const u8) bool {
    if (name.len < 2 or name.len > max_name) return false;
    for (name, 0..) |character, index| switch (character) {
        'a'...'z', '0'...'9' => {},
        '+', '-', '.' => if (index == 0) return false,
        else => return false,
    };
    return true;
}

/// [epoch:]version[-revision], as 1:2.0~beta1-3.
pub fn isValidVersion(version: []const u8) bool {
    if (version.len == 0 or version.len > max_version or !std.ascii.isDigit(version[0])) return false;
    for (version) |character| switch (character) {
        '0'...'9', 'a'...'z', 'A'...'Z', '.', '+', '-', '~', ':' => {},
        else => return false,
    };
    return true;
}

const Version = struct { epoch: u64, upstream: []const u8, revision: []const u8 };

fn split(version: []const u8) Version {
    var rest = version;
    var epoch: u64 = 0;
    if (std.mem.indexOfScalar(u8, rest, ':')) |colon| {
        // Only an epoch too long for 64 bits fails, and it is larger than any other.
        epoch = std.fmt.parseInt(u64, rest[0..colon], 10) catch std.math.maxInt(u64);
        rest = rest[colon + 1 ..];
    }
    const dash = std.mem.lastIndexOfScalar(u8, rest, '-') orelse return .{ .epoch = epoch, .upstream = rest, .revision = "" };
    return .{ .epoch = epoch, .upstream = rest[0..dash], .revision = rest[dash + 1 ..] };
}

/// Where a character sorts: a tilde before the end of the text, then letters, then the rest.
/// A digit counts as the end, because numbers are compared as numbers.
fn weight(text: []const u8, index: usize) i32 {
    if (index >= text.len) return 0;
    return switch (text[index]) {
        '0'...'9' => 0,
        'a'...'z', 'A'...'Z' => text[index],
        '~' => -1,
        else => @as(i32, text[index]) + 256,
    };
}

fn isDigitAt(text: []const u8, index: usize) bool {
    return index < text.len and std.ascii.isDigit(text[index]);
}

fn numberAt(text: []const u8, index: *usize) []const u8 {
    while (index.* < text.len and text[index.*] == '0') index.* += 1;
    const start = index.*;
    while (isDigitAt(text, index.*)) index.* += 1;
    return text[start..index.*];
}

/// Compares an upstream version or a revision: text and numbers in turn.
fn orderPart(a: []const u8, b: []const u8) std.math.Order {
    var i: usize = 0;
    var j: usize = 0;
    while (i < a.len or j < b.len) {
        while ((i < a.len and !isDigitAt(a, i)) or (j < b.len and !isDigitAt(b, j))) {
            const by_character = std.math.order(weight(a, i), weight(b, j));
            if (by_character != .eq) return by_character;
            i += 1;
            j += 1;
        }
        // Without leading zeros the longer number is larger, however long it is.
        const left = numberAt(a, &i);
        const right = numberAt(b, &j);
        const by_length = std.math.order(left.len, right.len);
        if (by_length != .eq) return by_length;
        const by_digits = std.mem.order(u8, left, right);
        if (by_digits != .eq) return by_digits;
    }
    return .eq;
}

/// Compares two versions by Debian's rules: the epoch, the upstream version, the revision.
pub fn order(a: []const u8, b: []const u8) std.math.Order {
    const left = split(a);
    const right = split(b);
    if (left.epoch != right.epoch) return std.math.order(left.epoch, right.epoch);
    const by_upstream = orderPart(left.upstream, right.upstream);
    return if (by_upstream != .eq) by_upstream else orderPart(left.revision, right.revision);
}

pub fn isNewer(candidate: []const u8, current: []const u8) bool {
    return order(candidate, current) == .gt;
}

pub const Package = struct { name: []const u8, version: []const u8 };

/// Goes through dpkg's status file, a block of `Key: value` lines for each package, and gives
/// the packages that are installed. One that was removed can still have a block.
pub const InstalledPackages = struct {
    lines: std.mem.SplitIterator(u8, .scalar),

    pub fn init(status: []const u8) InstalledPackages {
        return .{ .lines = std.mem.splitScalar(u8, status, '\n') };
    }

    pub fn next(self: *InstalledPackages) ?Package {
        var name: []const u8 = "";
        var version: []const u8 = "";
        var is_installed = false;
        while (self.lines.next()) |raw| {
            const line = std.mem.trimEnd(u8, raw, " \r");
            if (std.mem.cutPrefix(u8, line, "Package: ")) |value| {
                name = value;
            } else if (std.mem.cutPrefix(u8, line, "Version: ")) |value| {
                version = value;
            } else if (std.mem.cutPrefix(u8, line, "Status: ")) |value| {
                // "install ok installed", or "hold ok installed" for one that stays as it is.
                is_installed = std.mem.endsWith(u8, value, " installed");
            } else if (line.len == 0) {
                if (is_installed and name.len > 0 and version.len > 0) return .{ .name = name, .version = version };
                name = "";
                version = "";
                is_installed = false;
            }
        }
        return if (is_installed and name.len > 0 and version.len > 0) .{ .name = name, .version = version } else null;
    }
};

test "versions compare by Debian's rules" {
    // Each is newer than the one before it.
    const rising = [_][]const u8{
        "0.9",    "1.0~~", "1.0~beta1", "1.0~beta2", "1.0~beta10", "1.0",  "1.0-1", "1.0-1.1", "1.0-2",
        "1.0-10", "1.0a",  "1.0+git7",  "1.0.1",     "1.1",        "1.9",  "1.10",  "2.0",     "10.0",
        "2024.1", "1:0.1", "1:0.2~dev", "1:0.2",     "2:0.0.1",    "10:0",
    };
    for (rising, 0..) |a, i| for (rising, 0..) |b, j| {
        std.testing.expectEqual(std.math.order(i, j), order(a, b)) catch |err| {
            std.debug.print("{s} and {s}\n", .{ a, b });
            return err;
        };
    };
}

test "versions that differ only in how they are written are the same" {
    try std.testing.expectEqual(.eq, order("1.0", "0:1.0"));
    try std.testing.expectEqual(.eq, order("1.01", "1.1"));
    try std.testing.expectEqual(.eq, order("1.0", "1.0-0"));
    try std.testing.expectEqual(.eq, order("1.0-rev4", "1.0-rev04"));
    // Numbers longer than 64 bits still compare.
    try std.testing.expect(isNewer("1.99999999999999999999999999", "1.99999999999999999999999998"));
}

test "the names and versions that a package may have" {
    for ([_][]const u8{ "g++", "libc6", "0app", "pocket-dice", "app2.0" }) |name| try std.testing.expect(isValidName(name));
    for ([_][]const u8{ "", "a", "-y", "--force", "../app", "a/b", "App", "a b", "a;b", ".hidden", "+x", "a\nb", &@as([65]u8, @splat('a')) }) |name|
        try std.testing.expect(!isValidName(name));
    for ([_][]const u8{ "1.0", "1:2.0~beta1-3", "0.4.2+git1a2f" }) |version| try std.testing.expect(isValidVersion(version));
    for ([_][]const u8{ "", "v1", "1 0", "1/0", "1_0" }) |version| try std.testing.expect(!isValidVersion(version));
}

test "only installed packages come out of dpkg's status file" {
    const status =
        \\Package: pocket-dice
        \\Status: install ok installed
        \\Conffiles:
        \\ /etc/pocket-dice.conf 0123
        \\Version: 1.0.2-1
        \\Description: dice
        \\ Version: 9 in a description is text.
        \\
        \\Package: gone
        \\Status: deinstall ok config-files
        \\Version: 3.0
        \\
        \\Package: half
        \\Status: install ok half-installed
        \\Version: 3.0
        \\
        \\Package: held
        \\Status: hold ok installed
        \\Version: 1:2.0
    ;
    var packages: InstalledPackages = .init(status);
    const dice = packages.next().?;
    try std.testing.expectEqualStrings("pocket-dice", dice.name);
    try std.testing.expectEqualStrings("1.0.2-1", dice.version);
    try std.testing.expectEqualStrings("held", packages.next().?.name);
    try std.testing.expectEqual(null, packages.next());
    var none: InstalledPackages = .init("");
    try std.testing.expectEqual(null, none.next());
}
