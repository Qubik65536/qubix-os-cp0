//! One folder's entries as Files lists them: folders first, then files, each in alphabetical
//! order without regard to case. Entries that can't be opened stay in the list, marked.

const std = @import("std");

pub const max_entries = 2048;
const names_size = 128 * 1024;

pub const Kind = enum { folder, file };

pub const Entry = struct {
    name_start: u32,
    name_len: u32,
    kind: Kind,
    /// A link to a folder or a file elsewhere. Deleting it leaves what it points to.
    is_link: bool = false,
    /// In bytes, for files.
    size: u64 = 0,
    /// False for an entry that can't be opened, such as a folder without permission or a link
    /// to nothing.
    readable: bool = true,
};

pub const Listing = struct {
    entries: [max_entries]Entry = undefined,
    count: usize = 0,
    names: [names_size]u8 = undefined,
    names_len: usize = 0,
    /// Entries left out because their names start with a dot.
    hidden: usize = 0,
    /// Entries left out because the listing was full.
    left_out: usize = 0,
    /// The folder itself couldn't be read.
    failed: bool = false,

    pub fn name(self: *const Listing, index: usize) []const u8 {
        const entry = self.entries[index];
        return self.names[entry.name_start..][0..entry.name_len];
    }

    pub fn find(self: *const Listing, wanted: []const u8) ?usize {
        for (0..self.count) |index| if (std.mem.eql(u8, self.name(index), wanted)) return index;
        return null;
    }

    pub fn add(self: *Listing, entry_name: []const u8, entry: Entry) void {
        if (self.count == max_entries or self.names_len + entry_name.len > names_size) {
            self.left_out += 1;
            return;
        }
        var added = entry;
        added.name_start = @intCast(self.names_len);
        added.name_len = @intCast(entry_name.len);
        @memcpy(self.names[self.names_len..][0..entry_name.len], entry_name);
        self.names_len += entry_name.len;
        self.entries[self.count] = added;
        self.count += 1;
    }

    fn before(self: *const Listing, a: Entry, b: Entry) bool {
        if (a.kind != b.kind) return a.kind == .folder;
        const a_name = self.names[a.name_start..][0..a.name_len];
        const b_name = self.names[b.name_start..][0..b.name_len];
        return switch (std.ascii.orderIgnoreCase(a_name, b_name)) {
            .lt => true,
            .gt => false,
            // The same but for case: a fixed order, so the list never shuffles.
            .eq => std.mem.lessThan(u8, a_name, b_name),
        };
    }

    pub fn sort(self: *Listing) void {
        std.mem.sort(Entry, self.entries[0..self.count], self, before);
    }
};

pub fn isHidden(entry_name: []const u8) bool {
    return entry_name.len > 0 and entry_name[0] == '.';
}

/// What an entry is, its size and whether it opens. Links are followed, so a link to a folder
/// is a folder.
fn describe(io: std.Io, folder: std.Io.Dir, found: std.Io.Dir.Entry) Entry {
    var entry: Entry = .{ .name_start = 0, .name_len = 0, .kind = if (found.kind == .directory) .folder else .file, .is_link = found.kind == .sym_link };
    if (found.kind != .directory) {
        const stat = folder.statFile(io, found.name, .{}) catch {
            entry.readable = false;
            return entry;
        };
        if (stat.kind == .directory) entry.kind = .folder else entry.size = stat.size;
    }
    // A folder needs execute permission to be entered, and read permission to be listed.
    const needs: std.Io.Dir.AccessOptions = if (entry.kind == .folder) .{ .read = true, .execute = true } else .{ .read = true };
    folder.access(io, found.name, needs) catch {
        entry.readable = false;
    };
    return entry;
}

/// Reads the folder at an absolute path into `listing`.
pub fn read(io: std.Io, path: []const u8, show_hidden: bool, listing: *Listing) void {
    listing.* = .{};
    var folder = std.Io.Dir.cwd().openDir(io, path, .{ .iterate = true }) catch {
        listing.failed = true;
        return;
    };
    defer folder.close(io);
    var entries = folder.iterate();
    while (entries.next(io) catch null) |found| {
        if (isHidden(found.name) and !show_hidden) {
            listing.hidden += 1;
            continue;
        }
        listing.add(found.name, describe(io, folder, found));
    }
    listing.sort();
}

/// A size as a few characters: "512 B", "4.2 K", "15 K", "3.0 M". One decimal while the
/// number is under 10.
pub fn formatSize(size: u64, buffer: *[16]u8) []const u8 {
    if (size < 1024) return std.fmt.bufPrint(buffer, "{d} B", .{size}) catch unreachable;
    const units = "KMGTPE";
    var unit: usize = 0;
    var unit_size: u64 = 1024;
    while (unit + 1 < units.len and size / unit_size >= 1024) : (unit += 1) unit_size *= 1024;
    const tenths = (@as(u128, size) * 10 + unit_size / 2) / unit_size;
    if (tenths < 100) return std.fmt.bufPrint(buffer, "{d}.{d} {c}", .{ tenths / 10, tenths % 10, units[unit] }) catch unreachable;
    const whole = (@as(u128, size) + unit_size / 2) / unit_size;
    // Rounding can reach the next unit: 1023.6 K is 1.0 M.
    if (whole >= 1024 and unit + 1 < units.len) return std.fmt.bufPrint(buffer, "1.0 {c}", .{units[unit + 1]}) catch unreachable;
    return std.fmt.bufPrint(buffer, "{d} {c}", .{ whole, units[unit] }) catch unreachable;
}

// Too large for the stack.
var test_listing: Listing = .{};

test "sizes are short, with one decimal under 10" {
    var buffer: [16]u8 = undefined;
    try std.testing.expectEqualStrings("0 B", formatSize(0, &buffer));
    try std.testing.expectEqualStrings("1023 B", formatSize(1023, &buffer));
    try std.testing.expectEqualStrings("1.0 K", formatSize(1024, &buffer));
    try std.testing.expectEqualStrings("4.2 K", formatSize(4300, &buffer));
    try std.testing.expectEqualStrings("15 K", formatSize(15 * 1024 + 100, &buffer));
    try std.testing.expectEqualStrings("1.0 M", formatSize(1024 * 1024 - 200, &buffer));
    try std.testing.expectEqualStrings("3.5 M", formatSize(3 * 1024 * 1024 + 512 * 1024, &buffer));
    try std.testing.expectEqualStrings("2.0 G", formatSize(2 * 1024 * 1024 * 1024, &buffer));
    try std.testing.expectEqualStrings("16 E", formatSize(std.math.maxInt(u64), &buffer));
}

test "folders come first, then files, in alphabetical order without regard to case" {
    const listing = &test_listing;
    listing.* = .{};
    for ([_]struct { []const u8, Kind }{
        .{ "zeta.txt", .file }, .{ "Beta", .folder },    .{ "README.md", .file }, .{ "alpha", .folder },
        .{ "main.zig", .file }, .{ "readme.md", .file },
    }) |item| listing.add(item[0], .{ .name_start = 0, .name_len = 0, .kind = item[1] });
    listing.sort();
    const expected = [_][]const u8{ "alpha", "Beta", "main.zig", "README.md", "readme.md", "zeta.txt" };
    for (expected, 0..) |wanted, index| try std.testing.expectEqualStrings(wanted, listing.name(index));
}

test "a full listing counts what it left out" {
    const listing = &test_listing;
    listing.* = .{};
    var buffer: [8]u8 = undefined;
    for (0..max_entries + 3) |number| listing.add(std.fmt.bufPrint(&buffer, "{d}", .{number}) catch unreachable, .{ .name_start = 0, .name_len = 0, .kind = .file });
    try std.testing.expectEqual(max_entries, listing.count);
    try std.testing.expectEqual(3, listing.left_out);
}

/// The sample folder, from the app's folder or from the repository's, where the tests can run.
pub fn samplePath(buffer: []u8) []const u8 {
    for ([_][]const u8{ "sample", "apps/files/sample" }) |relative| {
        const length = std.Io.Dir.cwd().realPathFile(std.testing.io, relative, buffer) catch continue;
        return buffer[0..length];
    }
    @panic("no sample folder");
}

test "the sample folder reads with its hidden folder left out" {
    var path: [4096]u8 = undefined;
    const sample = samplePath(&path);
    const listing = &test_listing;
    listing.* = .{};
    read(std.testing.io, sample, false, listing);
    const expected = [_][]const u8{ "photos", "projects", "notes.md", "todo.txt" };
    try std.testing.expectEqual(expected.len, listing.count);
    for (expected, 0..) |wanted, index| try std.testing.expectEqualStrings(wanted, listing.name(index));
    try std.testing.expectEqual(1, listing.hidden);
    try std.testing.expect(listing.entries[2].size > 0);
    read(std.testing.io, sample, true, listing);
    try std.testing.expectEqualStrings(".config", listing.name(0));
}

test "a link to nothing is listed but can't be opened, and a missing folder fails" {
    const io = std.testing.io;
    var directory = std.testing.tmpDir(.{});
    defer directory.cleanup();
    try directory.dir.symLink(io, "nowhere", "broken", .{});
    try directory.dir.writeFile(io, .{ .sub_path = "fine.txt", .data = "hello" });
    var path: [4096]u8 = undefined;
    const length = try directory.dir.realPathFile(io, ".", &path);
    const listing = &test_listing;
    listing.* = .{};
    read(io, path[0..length], false, listing);
    try std.testing.expectEqual(2, listing.count);
    try std.testing.expect(!listing.entries[listing.find("broken").?].readable);
    try std.testing.expect(listing.entries[listing.find("fine.txt").?].readable);
    try std.testing.expectEqual(5, listing.entries[listing.find("fine.txt").?].size);
    read(io, "/no/such/folder", false, listing);
    try std.testing.expect(listing.failed);
}
