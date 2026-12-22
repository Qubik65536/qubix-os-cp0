//! The official CardputerZero catalogue: the apps in its registry.json, the newest first.
//!
//! The file is a JSON object with an array "apps". Only what the Store shows and needs to
//! install is read, so fields it doesn't know do no harm. An app that misses something the
//! Store needs, such as its package or checksum, is left out and the others stay. Text is made
//! fit for the kit's fonts, which have ASCII and Chinese: marks such as a bullet become ASCII, and
//! emoji go.

const std = @import("std");
const kit = @import("kit");
const debian = @import("debian.zig");
const catalogues = @import("catalogue.zig");
const max_place = @import("source.zig").max_place;

const Allocator = std.mem.Allocator;

/// The largest registry the Store reads, and the most apps it keeps.
pub const max_bytes = 16 << 20;
pub const max_entries = 4096;
const max_title = 96;
const max_summary = 512;
const max_description = 16 * 1024;
/// One bit of a mask for each category.
const max_categories = 64;
const no_category = "Other";

pub const Entry = struct {
    /// The Debian package, which names the app everywhere in the Store.
    package: []const u8,
    title: []const u8,
    version: []const u8,
    summary: []const u8 = "",
    /// Paragraphs, each a line.
    description: []const u8 = "",
    /// The share code, or "" when it has none.
    code: []const u8 = "",
    /// What it asks for, such as "the camera and the network", or "".
    needs: []const u8 = "",
    url: []const u8,
    sha256: [32]u8,
    size: u64,
    /// When it was updated, else published, in seconds since 1970; 0 when it doesn't say.
    date: i64 = 0,
    /// Its categories as bits, by their place in Catalogue.categories.
    categories: u64 = 0,
    /// The one it names first, which gives its icon.
    main_category: u8 = 0,
};

/// Plain ASCII for the accented letters from U+00C0 to U+00FF.
const accented = "AAAAAAACEEEEIIIIDNOOOOOxOUUUUYTsaaaaaaaceeeeiiiidnooooo/ouuuuyty";

/// What stands for a character that the fonts don't have, or null for the character itself.
fn plain(code: u21) ?[]const u8 {
    return switch (code) {
        0xA0 => " ",
        0xA9 => "(c)",
        0xAE => "(r)",
        0xB0 => " deg",
        0xB1 => "+-",
        0xB2 => "2",
        0xB3 => "3",
        0xC0...0xFF => accented[code - 0xC0 ..][0..1],
        0x2010...0x2015, 0x2212 => "-",
        0x2018, 0x2019 => "'",
        0x201C, 0x201D => "\"",
        0x2022, 0x25AA, 0x25CF => "-",
        0x2026 => "...",
        0x2122 => "(tm)",
        0x2190, 0x25C0 => "<",
        0x2192, 0x25B6 => ">",
        0x2191, 0x25B2 => "^",
        0x2193, 0x25BC => "v",
        0x2194 => "<>",
        0x2248 => "~",
        0x2261 => "=",
        0xFF0F => "/",
        // Marks without a width, and emoji.
        0x7F...0x9F, 0x200B...0x200F, 0x2028...0x202E, 0x2060, 0xFE00...0xFE0F, 0xFEFF => "",
        0x2600...0x27BF, 0x1F000...0x1FAFF, 0xE0000...0xE007F => "",
        else => null,
    };
}

/// Text that the fonts can draw, of at most this many bytes. Lines stay when asked; every other
/// control character and run of spaces becomes one space.
fn clean(allocator: Allocator, text: []const u8, most: usize, keep_lines: bool) ![]const u8 {
    var out: std.ArrayList(u8) = try .initCapacity(allocator, @min(text.len, most));
    var index: usize = 0;
    while (index < text.len and out.items.len < most) {
        const decoded = kit.utf8.decode(text, index);
        const bytes = text[index..][0..decoded.length];
        index += decoded.length;
        if (keep_lines and decoded.code == '\n') {
            while (out.items.len > 0 and out.items[out.items.len - 1] == ' ') out.items.len -= 1;
            // One empty line between paragraphs is enough.
            if (std.mem.endsWith(u8, out.items, "\n\n") or out.items.len == 0) continue;
            try out.append(allocator, '\n');
            continue;
        }
        const shown = if (decoded.code <= ' ') " " else plain(decoded.code) orelse bytes;
        for (shown) |byte| {
            const last: u8 = if (out.items.len == 0) ' ' else out.items[out.items.len - 1];
            // A line of a description may start with a space.
            if (byte == ' ' and last == ' ') continue;
            try out.append(allocator, byte);
        }
    }
    return std.mem.trimEnd(u8, kit.utf8.cut(out.items, most), " \n");
}

/// Days from 1970-01-01 to a date of the Gregorian calendar.
fn daysSince1970(year: i64, month: i64, day: i64) i64 {
    // Counted from March, so that the leap day is the last of its year.
    const y = if (month <= 2) year - 1 else year;
    const era = @divFloor(y, 400);
    const year_of_era = y - era * 400;
    const day_of_year = @divFloor(153 * (if (month > 2) month - 3 else month + 9) + 2, 5) + day - 1;
    const day_of_era = year_of_era * 365 + @divFloor(year_of_era, 4) - @divFloor(year_of_era, 100) + day_of_year;
    return era * 146_097 + day_of_era - 719_468;
}

fn number(text: []const u8, start: usize, length: usize) !i64 {
    if (start + length > text.len) return error.InvalidDate;
    return std.fmt.parseInt(u32, text[start..][0..length], 10) catch error.InvalidDate;
}

/// The seconds since 1970 of a time such as 2026-12-01T05:27:44+00:00.
fn parseTime(text: []const u8) !i64 {
    const month = try number(text, 5, 2);
    const day = try number(text, 8, 2);
    if (month < 1 or month > 12 or day < 1 or day > 31) return error.InvalidDate;
    const days = daysSince1970(try number(text, 0, 4), month, day);
    const seconds = days * 86_400 + try number(text, 11, 2) * 3600 + try number(text, 14, 2) * 60 + try number(text, 17, 2);
    // A fraction of a second may come before the zone.
    const zone = std.mem.indexOfAnyPos(u8, text, 19, "+-") orelse return seconds;
    const offset = try number(text, zone + 1, 2) * 3600 + try number(text, zone + 4, 2) * 60;
    return if (text[zone] == '+') seconds - offset else seconds + offset;
}

/// Values of a JSON text, one after the other. One of another kind than asked for is skipped.
const Json = struct {
    scanner: std.json.Scanner,
    /// Holds a text with escapes in it, until the next app.
    scratch: Allocator,

    /// The next key of an object, or null at its end.
    fn key(self: *Json) !?[]const u8 {
        return switch (try self.scanner.nextAlloc(self.scratch, .alloc_if_needed)) {
            .string, .allocated_string => |name| name,
            .object_end => null,
            else => error.SyntaxError,
        };
    }

    fn string(self: *Json) !?[]const u8 {
        if (try self.scanner.peekNextTokenType() != .string) {
            try self.scanner.skipValue();
            return null;
        }
        return switch (try self.scanner.nextAlloc(self.scratch, .alloc_if_needed)) {
            .string, .allocated_string => |text| text,
            else => error.SyntaxError,
        };
    }

    fn integer(self: *Json) !?u64 {
        if (try self.scanner.peekNextTokenType() != .number) {
            try self.scanner.skipValue();
            return null;
        }
        return switch (try self.scanner.nextAlloc(self.scratch, .alloc_if_needed)) {
            .number, .allocated_number => |digits| std.fmt.parseInt(u64, digits, 10) catch null,
            else => error.SyntaxError,
        };
    }

    fn isTrue(self: *Json) !bool {
        const is_true = try self.scanner.peekNextTokenType() == .true;
        try self.scanner.skipValue();
        return is_true;
    }

    /// Goes into an object or an array. Returns false after skipping anything else.
    fn enter(self: *Json, comptime kind: enum { object, array }) !bool {
        if (try self.scanner.peekNextTokenType() != (if (kind == .object) .object_begin else .array_begin)) {
            try self.scanner.skipValue();
            return false;
        }
        _ = try self.scanner.next();
        return true;
    }

    /// Whether an array has one more value. At its end it leaves the array.
    fn hasMore(self: *Json) !bool {
        if (try self.scanner.peekNextTokenType() != .array_end) return true;
        _ = try self.scanner.next();
        return false;
    }
};

/// What the Store says about a permission of the registry.
fn needOf(permission: []const u8) ?[]const u8 {
    const known = std.StaticStringMap([]const u8).initComptime(.{
        .{ "camera", "the camera" },
        .{ "microphone", "the microphone" },
        .{ "imu", "the motion sensor" },
        .{ "network", "the network" },
        .{ "additional_hardware", "extra hardware" },
        .{ "background_service", "a background service" },
        .{ "external_display", "an external display" },
    });
    return known.get(permission);
}

/// "the camera, the network and extra hardware".
fn joinNeeds(allocator: Allocator, needs: []const []const u8) ![]const u8 {
    var out: std.ArrayList(u8) = .empty;
    for (needs, 0..) |need, index| {
        if (index > 0) try out.appendSlice(allocator, if (index + 1 == needs.len) " and " else ", ");
        try out.appendSlice(allocator, need);
    }
    return out.items;
}

/// Reads the apps into an arena.
const Builder = struct {
    allocator: Allocator,
    json: Json,
    entries: std.ArrayList(Entry) = .empty,
    categories: std.ArrayList([]const u8) = .empty,
    left_out: usize = 0,

    fn category(self: *Builder, name: []const u8) !u6 {
        for (self.categories.items, 0..) |known, index| if (std.mem.eql(u8, known, name)) return @intCast(index);
        // The last place is kept for the apps of any further ones.
        const shown = if (self.categories.items.len >= max_categories - 1) no_category else name;
        for (self.categories.items, 0..) |known, index| if (std.mem.eql(u8, known, shown)) return @intCast(index);
        try self.categories.append(self.allocator, try self.allocator.dupe(u8, shown));
        return @intCast(self.categories.items.len - 1);
    }

    fn readCategories(self: *Builder, entry: *Entry) !void {
        if (!try self.json.enter(.array)) return;
        while (try self.json.hasMore()) {
            const name = try clean(self.json.scratch, try self.json.string() orelse continue, 24, false);
            if (name.len == 0) continue;
            const place = try self.category(name);
            if (entry.categories == 0) entry.main_category = place;
            entry.categories |= @as(u64, 1) << place;
        }
    }

    fn readDownload(self: *Builder, entry: *Entry) !void {
        if (!try self.json.enter(.object)) return;
        const Key = enum { type, package, url, sha256, size };
        var is_package = false;
        while (try self.json.key()) |key| {
            switch (std.meta.stringToEnum(Key, key) orelse {
                try self.json.scanner.skipValue();
                continue;
            }) {
                .type => is_package = std.mem.eql(u8, try self.json.string() orelse "", "deb"),
                .package => entry.package = try self.json.string() orelse "",
                .url => entry.url = try self.json.string() orelse "",
                .sha256 => {
                    const digits = try self.json.string() orelse "";
                    if (digits.len == 64) _ = std.fmt.hexToBytes(&entry.sha256, digits) catch {};
                },
                .size => entry.size = try self.json.integer() orelse 0,
            }
        }
        // Without an address the app is left out.
        if (!is_package) entry.url = "";
    }

    fn readNeeds(self: *Builder, entry: *Entry) !void {
        if (!try self.json.enter(.object)) return;
        var needs: [16][]const u8 = undefined;
        var count: usize = 0;
        while (try self.json.key()) |permission| {
            if (!try self.json.isTrue() or count == needs.len) continue;
            // One this version doesn't know shows under its own name.
            needs[count] = needOf(permission) orelse try clean(self.json.scratch, permission, 32, false);
            count += 1;
        }
        entry.needs = try joinNeeds(self.json.scratch, needs[0..count]);
    }

    /// Reads one app, whose texts still lie in the registry or the scratch memory.
    fn readApp(self: *Builder) !Entry {
        const Key = enum { share_code, title, summary, description, categories, version, published_at, updated_at, download, permissions };
        var entry: Entry = .{ .package = "", .title = "", .version = "", .url = "", .sha256 = @splat(0), .size = 0 };
        var published: i64 = 0;
        while (try self.json.key()) |key| {
            switch (std.meta.stringToEnum(Key, key) orelse {
                try self.json.scanner.skipValue();
                continue;
            }) {
                .share_code => entry.code = try self.json.string() orelse "",
                .title => entry.title = try self.json.string() orelse "",
                .summary => entry.summary = try self.json.string() orelse "",
                .description => entry.description = try self.json.string() orelse "",
                .categories => try self.readCategories(&entry),
                .version => entry.version = try self.json.string() orelse "",
                .published_at => published = parseTime(try self.json.string() orelse "") catch 0,
                .updated_at => entry.date = parseTime(try self.json.string() orelse "") catch 0,
                .download => try self.readDownload(&entry),
                .permissions => try self.readNeeds(&entry),
            }
        }
        if (entry.date == 0) entry.date = published;
        return entry;
    }

    /// Checks an app and copies its texts into the arena.
    fn keep(self: *Builder, read: Entry) !Entry {
        if (!debian.isValidName(read.package)) return error.BadPackage;
        if (!debian.isValidVersion(read.version)) return error.BadVersion;
        if (!catalogues.isWebAddress(read.url) or read.url.len > max_place or std.mem.indexOfAny(u8, read.url, " \t\r\n") != null) return error.BadAddress;
        if (std.mem.allEqual(u8, &read.sha256, 0)) return error.NoChecksum;
        if (read.size == 0) return error.BadSize;
        var entry = read;
        entry.title = try clean(self.allocator, read.title, max_title, false);
        if (entry.title.len == 0) return error.NoTitle;
        entry.package = try self.allocator.dupe(u8, read.package);
        entry.version = try self.allocator.dupe(u8, read.version);
        entry.url = try self.allocator.dupe(u8, read.url);
        entry.code = if (catalogues.isValidCode(read.code)) try self.allocator.dupe(u8, read.code) else "";
        entry.needs = try self.allocator.dupe(u8, read.needs);
        entry.summary = try clean(self.allocator, read.summary, max_summary, false);
        entry.description = try clean(self.allocator, read.description, max_description, true);
        if (entry.categories == 0) {
            entry.main_category = try self.category(no_category);
            entry.categories = @as(u64, 1) << @intCast(entry.main_category);
        }
        return entry;
    }

    /// Reads the array of apps, and empties the scratch memory after each.
    fn readApps(self: *Builder, scratch: *std.heap.ArenaAllocator) !void {
        var seen: std.StringHashMapUnmanaged(void) = .empty;
        while (try self.json.hasMore()) : (_ = scratch.reset(.retain_capacity)) {
            if (!try self.json.enter(.object)) {
                self.left_out += 1;
                continue;
            }
            const read = try self.readApp();
            const entry = self.keep(read) catch |err| {
                if (err == error.OutOfMemory) return err;
                std.log.info("left out {s} from the official catalogue: {t}", .{ read.package, err });
                self.left_out += 1;
                continue;
            };
            const place = try seen.getOrPut(self.allocator, entry.package);
            if (place.found_existing or self.entries.items.len == max_entries) {
                std.log.info("left out {s} from the official catalogue: listed twice, or too many apps", .{entry.package});
                self.left_out += 1;
                continue;
            }
            try self.entries.append(self.allocator, entry);
        }
    }
};

fn isNewerEntry(_: void, a: Entry, b: Entry) bool {
    if (a.date != b.date) return a.date > b.date;
    return std.ascii.lessThanIgnoreCase(a.title, b.title);
}

pub const Catalogue = struct {
    arena: std.heap.ArenaAllocator,
    /// The newest first.
    entries: []const Entry = &.{},
    categories: []const []const u8 = &.{},
    by_package: std.StringHashMapUnmanaged(u16) = .empty,
    /// Apps that were left out.
    left_out: usize = 0,

    fn read(self: *Catalogue, text: []const u8) !void {
        const allocator = self.arena.allocator();
        var scratch: std.heap.ArenaAllocator = .init(self.arena.child_allocator);
        defer scratch.deinit();
        var builder: Builder = .{ .allocator = allocator, .json = .{
            .scanner = .initCompleteInput(self.arena.child_allocator, text),
            .scratch = scratch.allocator(),
        } };
        const json = &builder.json;
        defer json.scanner.deinit();
        if (!try json.enter(.object)) return error.NotACatalogue;
        while (try json.key()) |key| {
            if (std.mem.eql(u8, key, "apps")) {
                if (try json.enter(.array)) try builder.readApps(&scratch);
            } else try json.scanner.skipValue();
        }
        if (try json.scanner.next() != .end_of_document) return error.NotACatalogue;
        // A registry with nothing to offer is a broken one, and must not replace a good one.
        if (builder.entries.items.len == 0) return error.NotACatalogue;
        std.mem.sort(Entry, builder.entries.items, {}, isNewerEntry);
        self.entries = builder.entries.items;
        self.categories = builder.categories.items;
        self.left_out = builder.left_out;
        try self.by_package.ensureTotalCapacity(allocator, @intCast(self.entries.len));
        for (self.entries, 0..) |entry, index| self.by_package.putAssumeCapacity(entry.package, @intCast(index));
    }

    /// Reads a registry. The catalogue keeps copies, so the text can go.
    pub fn parse(gpa: Allocator, text: []const u8) !*Catalogue {
        const catalogue = try gpa.create(Catalogue);
        catalogue.* = .{ .arena = .init(gpa) };
        errdefer catalogue.destroy();
        catalogue.read(text) catch |err| return switch (err) {
            error.SyntaxError, error.UnexpectedEndOfInput => error.NotACatalogue,
            else => err,
        };
        return catalogue;
    }

    pub fn destroy(self: *Catalogue) void {
        const gpa = self.arena.child_allocator;
        self.arena.deinit();
        gpa.destroy(self);
    }

    pub fn find(self: *const Catalogue, package: []const u8) ?usize {
        return self.by_package.get(package) orelse null;
    }
};

const test_sum = "01" ++ @as([62]u8, @splat('0'));

/// One app of a registry, for the tests, with more fields before the end of its object.
fn testApp(comptime package: []const u8, comptime more: []const u8) []const u8 {
    return "{\"title\":\"T " ++ package ++ "\",\"version\":\"1.0\",\"download\":{\"type\":\"deb\",\"package\":\"" ++ package ++
        "\",\"url\":\"https://example.org/a.deb\",\"size\":2048,\"sha256\":\"" ++ test_sum ++ "\"}" ++ more ++ "}";
}

fn testDownload(comptime download: []const u8) []const u8 {
    return "{\"title\":\"A\",\"version\":\"1\",\"download\":{\"package\":\"two\"," ++ download ++ "}}";
}

fn registry(comptime apps: []const u8) []const u8 {
    return "{\"schema_version\":2,\"future\":{\"a\":[1,{}]},\"apps\":[" ++ apps ++ "],\"more\":null}";
}

test "a registry is read into entries, the newest first" {
    const text = comptime registry(testApp("old-app", ",\"updated_at\":\"2026-01-01T00:00:00+00:00\"") ++ "," ++
        testApp("dice",
            \\,"share_code":"DICE","summary":"Six–sided","description":"\r\nOne • two\r\n\r\n\r\nThree 🎲","categories":["Games","Lifestyle"],
            \\"permissions":{"camera":true,"imu":false,"network":true,"additional_hardware":true},"new_field":[[]],
            \\"published_at":"2026-12-01T01:00:00+08:00"
        ) ++ "," ++ testApp("undated", ",\"updated_at\":7"));
    const catalogue = try Catalogue.parse(std.testing.allocator, text);
    defer catalogue.destroy();
    try std.testing.expectEqual(3, catalogue.entries.len);
    const dice = catalogue.entries[0];
    try std.testing.expectEqualStrings("dice", dice.package);
    try std.testing.expectEqualStrings("DICE", dice.code);
    try std.testing.expectEqualStrings("Six-sided", dice.summary);
    try std.testing.expectEqualStrings("One - two\n\nThree", dice.description);
    try std.testing.expectEqualStrings("the camera, the network and extra hardware", dice.needs);
    try std.testing.expectEqual(2048, dice.size);
    try std.testing.expectEqual(1, dice.sha256[0]);
    try std.testing.expectEqualStrings("Games", catalogue.categories[dice.main_category]);
    try std.testing.expectEqual(2, @popCount(dice.categories));
    try std.testing.expectEqualStrings("old-app", catalogue.entries[1].package);
    try std.testing.expectEqualStrings("Other", catalogue.categories[catalogue.entries[2].main_category]);
    try std.testing.expectEqual(1, catalogue.find("old-app"));
    try std.testing.expectEqual(null, catalogue.find("wave-log"));
}

test "a bad app is left out and the others stay" {
    const good = comptime testApp("dice", "");
    const broken = [_][]const u8{
        "7",
        "{}",
        comptime testApp("../dice", ""),
        comptime testApp("-y", ""),
        comptime testApp("d", ""),
        comptime testApp("two", ",\"version\":\"v 1\""),
        comptime testApp("two", ",\"title\":\"\""),
        comptime testApp("two", ",\"title\":[\"a\"]"),
        comptime testApp("two", ",\"download\":\"none\",\"version\":null"),
        comptime testApp("dice", ",\"title\":\"Twice\""),
        comptime testDownload("\"type\":\"deb\",\"url\":\"file:///a.deb\",\"size\":1,\"sha256\":\"" ++ test_sum ++ "\""),
        comptime testDownload("\"type\":\"zip\",\"url\":\"https://example.org/a\",\"size\":1,\"sha256\":\"" ++ test_sum ++ "\""),
        comptime testDownload("\"type\":\"deb\",\"url\":\"https://example.org/a\",\"size\":1,\"sha256\":\"01\""),
        comptime testDownload("\"type\":\"deb\",\"url\":\"https://example.org/a\",\"size\":-1,\"sha256\":\"" ++ test_sum ++ "\""),
    };
    inline for (broken) |app| {
        const catalogue = try Catalogue.parse(std.testing.allocator, comptime registry(good ++ "," ++ app));
        defer catalogue.destroy();
        try std.testing.expectEqual(1, catalogue.entries.len);
        try std.testing.expectEqual(1, catalogue.left_out);
        try std.testing.expectEqualStrings("T dice", catalogue.entries[0].title);
    }
}

test "a file that isn't a registry, or ends early, is refused" {
    const whole = comptime registry(testApp("dice", ""));
    for ([_][]const u8{ "", "<html>", "[]", "{}", "{\"apps\":[]}", "{\"apps\":{}}", whole[0 .. whole.len - 1], whole[0 .. whole.len / 2], whole ++ "x" }) |text|
        try std.testing.expectError(error.NotACatalogue, Catalogue.parse(std.testing.allocator, text));
}

test "more categories than fit go together under Other" {
    var text: std.Io.Writer.Allocating = .init(std.testing.allocator);
    defer text.deinit();
    try text.writer.writeAll("{\"apps\":[" ++ comptime testApp("dice", ""));
    for (0..80) |index| {
        try text.writer.print(",{{\"title\":\"A\",\"version\":\"1\",\"categories\":[\"C{d}\"],\"download\":{{\"type\":\"deb\",\"package\":\"app{d}\",\"url\":\"https://example.org/a\",\"size\":1,\"sha256\":\"" ++ test_sum ++ "\"}}}}", .{ index, index });
    }
    try text.writer.writeAll("]}");
    const catalogue = try Catalogue.parse(std.testing.allocator, text.written());
    defer catalogue.destroy();
    try std.testing.expectEqual(81, catalogue.entries.len);
    try std.testing.expect(catalogue.categories.len <= max_categories);
    const last = catalogue.entries[catalogue.find("app79").?];
    try std.testing.expectEqualStrings("Other", catalogue.categories[last.main_category]);
}

test "text is made fit for the fonts" {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    const allocator = arena.allocator();
    try std.testing.expectEqualStrings("cafe (tm) \u{65d7}\u{8bed}", try clean(allocator, " caf\u{e9}\t\n\u{2122}  \u{1f525}\u{fe0f} \u{65d7}\u{8bed} ", 64, false));
    // A cut never splits a character.
    try std.testing.expectEqualStrings("a\u{65d7}", try clean(allocator, "a\u{65d7}\u{8bed}", 5, false));
    try std.testing.expectEqualStrings("a\n b", try clean(allocator, "a  \n   b", 64, true));
}

test "times with a zone, and without one" {
    try std.testing.expectEqual(0, try parseTime("1970-01-01T00:00:00Z"));
    try std.testing.expectEqual(951_782_400, try parseTime("2000-02-29T00:00:00+00:00"));
    try std.testing.expectEqual(try parseTime("2026-12-01T05:27:44+00:00"), try parseTime("2026-12-01T13:27:44.123+08:00"));
    try std.testing.expectEqual(try parseTime("2026-12-01T05:27:44"), try parseTime("2026-11-30T23:57:44-05:30"));
    for ([_][]const u8{ "", "yesterday", "2026-13-01T00:00:00Z", "2026-12-01", "2026-12-01T00:00:00+" }) |text|
        try std.testing.expectError(error.InvalidDate, parseTime(text));
}
