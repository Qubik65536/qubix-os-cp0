//! The catalogue: the apps a store offers, read from its index file.
//!
//! The index is UTF-8 text. Its first line is `qubix-store 1`. Each app is a block that starts
//! with `app` and the app's name, followed by `key = value` lines:
//!
//!     app field-notes
//!     title = Field Notes
//!     version = 1.0.0
//!     summary = Short notes with the time they were taken.
//!     size = 4608
//!     code = N42
//!     package = packages/field-notes-1.0.0.tar
//!     sha256 = c3954a4997fc63b204ce384204b6c599ac454bcbd658cabc2e3ed6d08bcd9cf1
//!     icon = 000000 000000 000000 000000 1fe000 1ff000 ...
//!
//! The name is that of the app's folder and of its app.conf. `size` is the package's size in
//! bytes and `sha256` its checksum. `code` is the share code, a short identifier that people
//! can pass on. `package` is a path beside the index, or a web address. `icon` is optional:
//! 24 rows of 6 hexadecimal digits, top row first, where bit 23 is the left pixel.
//!
//! Blank lines and lines that start with # are skipped, and so are keys this version doesn't
//! know, so an older Store reads a newer index. A block that misses a field or has a bad value
//! is left out, and the log says why.

const std = @import("std");
const kit = @import("kit");
const versions = @import("version.zig");

pub const header = "qubix-store 1";
pub const max_entries = 64;
pub const max_name = 32;
pub const max_title = 32;
pub const max_summary = 160;
pub const max_code = 8;
/// Icons are 24 by 24 pixels.
const icon_size = 24;
/// The largest package the Store downloads.
pub const max_package_size = 16 << 20;

pub const Entry = struct {
    name: []const u8,
    title: []const u8,
    version: []const u8,
    summary: []const u8 = "",
    size: u64,
    code: []const u8,
    package: []const u8,
    sha256: [32]u8,
    icon: ?kit.IconBitmap = null,
};

/// Lowercase letters, digits and hyphens, starting with a letter: the names of app folders, as
/// ./qubix makes them.
pub fn isValidName(name: []const u8) bool {
    if (name.len == 0 or name.len > max_name) return false;
    if (!std.ascii.isLower(name[0]) or name[name.len - 1] == '-') return false;
    for (name) |character| switch (character) {
        'a'...'z', '0'...'9', '-' => {},
        else => return false,
    };
    return true;
}

/// Letters and digits, at most 8, such as N42.
pub fn isValidCode(code: []const u8) bool {
    if (code.len == 0 or code.len > max_code) return false;
    for (code) |character| if (!std.ascii.isAlphanumeric(character)) return false;
    return true;
}

pub fn isWebAddress(text: []const u8) bool {
    return std.mem.startsWith(u8, text, "http://") or std.mem.startsWith(u8, text, "https://");
}

/// A place without the start of a web address, for a title.
pub fn shortPlace(place: []const u8) []const u8 {
    for ([_][]const u8{ "https://", "http://" }) |start| if (std.mem.cutPrefix(u8, place, start)) |rest| return rest;
    return place;
}

/// A web address, or a path that stays beside the index: relative, with no .. in it.
pub fn isValidPackage(package: []const u8) bool {
    if (isWebAddress(package)) return std.mem.indexOfAny(u8, package, " \t") == null;
    if (package.len == 0 or package[0] == '/' or std.mem.indexOfAny(u8, package, "\\:") != null) return false;
    var parts = std.mem.splitScalar(u8, package, '/');
    while (parts.next()) |part| {
        if (part.len == 0 or std.mem.eql(u8, part, ".") or std.mem.eql(u8, part, "..")) return false;
    }
    return true;
}

/// UTF-8 of at most this many bytes, without control characters. The fonts have ASCII and
/// Chinese, and draw a box for the rest.
pub fn isPlainText(text: []const u8, most: usize) bool {
    if (text.len > most) return false;
    const characters = std.unicode.Utf8View.init(text) catch return false;
    var iterator = characters.iterator();
    while (iterator.nextCodepoint()) |character| if (character < ' ' or (character >= 0x7f and character < 0xa0)) return false;
    return true;
}

/// Reads 24 rows of 6 hexadecimal digits, top first, where bit 23 of a row is its left pixel.
pub fn parseIcon(text: []const u8) !kit.IconBitmap {
    var bitmap: kit.IconBitmap = .{};
    var rows = std.mem.tokenizeScalar(u8, text, ' ');
    var row: usize = 0;
    while (rows.next()) |word| : (row += 1) {
        if (row == icon_size or word.len != 6) return error.InvalidIcon;
        const bits = std.fmt.parseInt(u24, word, 16) catch return error.InvalidIcon;
        // The kit keeps the left pixel in bit 0.
        bitmap.rows[row] = @bitReverse(bits);
    }
    if (row != icon_size) return error.InvalidIcon;
    return bitmap;
}

/// One block of the index while it is read.
const Block = struct {
    name: []const u8,
    title: ?[]const u8 = null,
    version: ?[]const u8 = null,
    summary: []const u8 = "",
    size: ?u64 = null,
    code: ?[]const u8 = null,
    package: ?[]const u8 = null,
    sha256: ?[32]u8 = null,
    icon: ?kit.IconBitmap = null,
    /// The first thing wrong with it.
    problem: ?anyerror = null,

    fn set(self: *Block, key: []const u8, value: []const u8) !void {
        const Key = enum { title, version, summary, size, code, package, sha256, icon };
        const known = std.meta.stringToEnum(Key, key) orelse return;
        switch (known) {
            .title => self.title = if (value.len > 0 and isPlainText(value, max_title)) value else return error.BadTitle,
            .version => self.version = if (versions.isValid(value)) value else return error.BadVersion,
            .summary => self.summary = if (isPlainText(value, max_summary)) value else return error.BadSummary,
            .size => {
                const size = std.fmt.parseInt(u64, value, 10) catch return error.BadSize;
                if (size == 0 or size > max_package_size) return error.BadSize;
                self.size = size;
            },
            .code => self.code = if (isValidCode(value)) value else return error.BadCode,
            .package => self.package = if (isValidPackage(value)) value else return error.BadPackage,
            .sha256 => {
                var digest: [32]u8 = undefined;
                if (value.len != 64) return error.BadChecksum;
                _ = std.fmt.hexToBytes(&digest, value) catch return error.BadChecksum;
                self.sha256 = digest;
            },
            .icon => self.icon = try parseIcon(value),
        }
    }

    fn finish(self: *const Block) !Entry {
        if (self.problem) |problem| return problem;
        if (!isValidName(self.name)) return error.BadName;
        return .{
            .name = self.name,
            .title = self.title orelse return error.NoTitle,
            .version = self.version orelse return error.NoVersion,
            .summary = self.summary,
            .size = self.size orelse return error.NoSize,
            .code = self.code orelse return error.NoCode,
            .package = self.package orelse return error.NoPackage,
            .sha256 = self.sha256 orelse return error.NoChecksum,
            .icon = self.icon,
        };
    }
};

pub const Catalogue = struct {
    entries: [max_entries]Entry = undefined,
    count: usize = 0,
    /// Blocks that were left out.
    left_out: usize = 0,

    /// Reads an index. The entries point into `text`, which must outlive them.
    pub fn parse(text: []const u8) !Catalogue {
        var catalogue: Catalogue = .{};
        var has_header = false;
        var block: ?Block = null;
        var lines = std.mem.splitScalar(u8, text, '\n');
        while (lines.next()) |raw| {
            const line = std.mem.trim(u8, raw, " \t\r");
            if (line.len == 0 or line[0] == '#') continue;
            if (!has_header) {
                if (!std.mem.eql(u8, line, header)) return error.NotACatalogue;
                has_header = true;
                continue;
            }
            if (std.mem.startsWith(u8, line, "app ")) {
                if (block) |*done| catalogue.add(done);
                block = .{ .name = std.mem.trim(u8, line["app ".len..], " \t") };
                continue;
            }
            // Lines before the first app are about the whole catalogue; none are known yet.
            const current = if (block) |*open| open else continue;
            const equals = std.mem.indexOfScalar(u8, line, '=') orelse {
                current.problem = current.problem orelse error.MissingEqualsSign;
                continue;
            };
            const key = std.mem.trim(u8, line[0..equals], " \t");
            const value = std.mem.trim(u8, line[equals + 1 ..], " \t");
            current.set(key, value) catch |err| {
                current.problem = current.problem orelse err;
            };
        }
        if (!has_header) return error.NotACatalogue;
        if (block) |*done| catalogue.add(done);
        return catalogue;
    }

    fn add(self: *Catalogue, block: *const Block) void {
        const entry = block.finish() catch |err| {
            std.log.info("left out {s} from the catalogue: {t}", .{ block.name, err });
            self.left_out += 1;
            return;
        };
        if (self.count == max_entries or self.find(entry.name) != null) {
            std.log.info("left out {s} from the catalogue: listed twice, or too many apps", .{entry.name});
            self.left_out += 1;
            return;
        }
        self.entries[self.count] = entry;
        self.count += 1;
    }

    pub fn list(self: *const Catalogue) []const Entry {
        return self.entries[0..self.count];
    }

    pub fn find(self: *const Catalogue, name: []const u8) ?usize {
        for (self.list(), 0..) |entry, index| if (std.mem.eql(u8, entry.name, name)) return index;
        return null;
    }
};

const sample_block =
    \\app field-notes
    \\title = Field Notes
    \\version = 1.0.0
    \\summary = Short notes with the time they were taken.
    \\size = 4608
    \\code = N42
    \\package = packages/field-notes-1.0.0.tar
    \\sha256 = c3954a4997fc63b204ce384204b6c599ac454bcbd658cabc2e3ed6d08bcd9cf1
    \\icon = 000000 000000 000000 000000 1fe000 1ff000 183000 1ffff8 1ffff8 180018 180018 1ffff8 180018 180018 180018 180018 180018 180018 1ffff8 1ffff8 000000 000000 000000 000000
;

test "an index is read into entries" {
    const catalogue = try Catalogue.parse("# a comment\n" ++ header ++ "\n\n" ++ sample_block ++ "\nfuture = kept for later\n");
    try std.testing.expectEqual(1, catalogue.count);
    const entry = catalogue.entries[0];
    try std.testing.expectEqualStrings("field-notes", entry.name);
    try std.testing.expectEqualStrings("Field Notes", entry.title);
    try std.testing.expectEqualStrings("N42", entry.code);
    try std.testing.expectEqual(4608, entry.size);
    try std.testing.expectEqual(0xc3, entry.sha256[0]);
    // The folder's tab: pixels 3 to 10 of row 4.
    try std.testing.expectEqual(0b11111111000, entry.icon.?.rows[4]);
    try std.testing.expectEqual(0, catalogue.find("field-notes"));
    try std.testing.expectEqual(null, catalogue.find("wave-log"));
}

test "a file that isn't an index is refused" {
    try std.testing.expectError(error.NotACatalogue, Catalogue.parse(""));
    try std.testing.expectError(error.NotACatalogue, Catalogue.parse("qubix-store 2\n" ++ sample_block));
    try std.testing.expectError(error.NotACatalogue, Catalogue.parse("{\"apps\": []}"));
}

test "a title and a summary may be Chinese, without control characters" {
    try std.testing.expect(isPlainText("\xe8\xae\xb0\xe4\xba\x8b\xe6\x9c\xac 2", max_title));
    try std.testing.expect(!isPlainText("a\x1bb", max_title));
    try std.testing.expect(!isPlainText("a\xc2\x9bb", max_title)); // a control character of two bytes
    try std.testing.expect(!isPlainText("cut \xe8\xae", max_title));
}

/// A checksum of the right length, for blocks that fail on something else.
const zero_sum = "0000000000000000000000000000000000000000000000000000000000000000";

test "a bad block is left out and the others stay" {
    const broken = [_][]const u8{
        "app Field-Notes\ntitle = A\nversion = 1\nsize = 1\ncode = A\npackage = a.tar\nsha256 = " ++ zero_sum,
        "app a\ntitle = A\nversion = one\nsize = 1\ncode = A\npackage = a.tar\nsha256 = " ++ zero_sum,
        "app a\ntitle = A\nversion = 1\nsize = 0\ncode = A\npackage = a.tar\nsha256 = " ++ zero_sum,
        "app a\ntitle = A\nversion = 1\nsize = 1\ncode = A-1\npackage = a.tar\nsha256 = " ++ zero_sum,
        "app a\ntitle = A\nversion = 1\nsize = 1\ncode = A\npackage = ../a.tar\nsha256 = " ++ zero_sum,
        "app a\ntitle = A\nversion = 1\nsize = 1\ncode = A\npackage = /a.tar\nsha256 = " ++ zero_sum,
        "app a\ntitle = A\nversion = 1\nsize = 1\ncode = A\npackage = a.tar\nsha256 = 00",
        "app a\ntitle = A\nversion = 1\nsize = 1\ncode = A\npackage = a.tar",
        "app a\ntitle = A\nversion = 1\nsize = 1\ncode = A\npackage = a.tar\nicon = 00\nsha256 = " ++ zero_sum,
        "app a\ntitle = A\nversion = 1\nsize = 1\ncode = A\npackage = a.tar\nno equals sign\nsha256 = " ++ zero_sum,
    };
    inline for (broken) |block| {
        const catalogue = try Catalogue.parse(header ++ "\n" ++ sample_block ++ "\n" ++ block ++ "\n");
        try std.testing.expectEqual(1, catalogue.count);
        try std.testing.expectEqual(1, catalogue.left_out);
    }
    const twice = try Catalogue.parse(header ++ "\n" ++ sample_block ++ "\n" ++ sample_block);
    try std.testing.expectEqual(1, twice.count);
}

test "names, codes and packages" {
    try std.testing.expect(isValidName("pocket-timer"));
    try std.testing.expect(!isValidName("pocket-"));
    try std.testing.expect(!isValidName("1timer"));
    try std.testing.expect(!isValidName("../x"));
    try std.testing.expect(isValidCode("N42"));
    try std.testing.expect(!isValidCode("N 42"));
    try std.testing.expect(isValidPackage("packages/a.tar"));
    try std.testing.expect(isValidPackage("https://example.org/a.tar"));
    try std.testing.expect(!isValidPackage("packages//a.tar"));
    try std.testing.expect(!isValidPackage("C:\\a.tar"));
}
