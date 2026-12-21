//! The recent list: the source files in a language's folder, and for Rust the folders that
//! cargo builds, newest first. A project counts as changed when its main file is.

const builtin = @import("builtin");
const std = @import("std");
const language = @import("language.zig");

pub const max_entries = 64;
/// The longest file name of Linux and macOS.
pub const max_name = 255;

pub const Entry = struct {
    name: [max_name]u8 = undefined,
    name_len: usize = 0,
    kind: language.Kind = .file,
    /// When it last changed, in nanoseconds since 1970.
    changed: i96 = 0,

    pub fn slice(self: *const Entry) []const u8 {
        return self.name[0..self.name_len];
    }
};

fn newerFirst(_: void, a: Entry, b: Entry) bool {
    if (a.changed != b.changed) return a.changed > b.changed;
    return std.mem.lessThan(u8, a.slice(), b.slice());
}

pub const Scripts = struct {
    entries: [max_entries]Entry = undefined,
    count: usize = 0,

    pub fn find(self: *const Scripts, name: []const u8) ?usize {
        for (self.entries[0..self.count], 0..) |*entry, index| if (std.mem.eql(u8, entry.slice(), name)) return index;
        return null;
    }

    fn add(self: *Scripts, name: []const u8, kind: language.Kind, changed: i96) void {
        if (name.len > max_name) return;
        var entry: Entry = .{ .name_len = name.len, .kind = kind, .changed = changed };
        @memcpy(entry.name[0..name.len], name);
        if (self.count < max_entries) {
            self.entries[self.count] = entry;
            self.count += 1;
            return;
        }
        // The folder has more files than the list, in no order: the oldest makes room.
        var oldest: usize = 0;
        for (1..max_entries) |index| {
            if (newerFirst({}, self.entries[oldest], self.entries[index])) oldest = index;
        }
        if (newerFirst({}, entry, self.entries[oldest])) self.entries[oldest] = entry;
    }
};

/// The time a project last changed: the newest of its Cargo.toml and src/main.rs.
fn projectChanged(io: std.Io, folder: std.Io.Dir, name: []const u8) ?i96 {
    var project = folder.openDir(io, name, .{}) catch return null;
    defer project.close(io);
    const manifest = project.statFile(io, "Cargo.toml", .{}) catch return null;
    var changed = manifest.mtime.nanoseconds;
    if (project.statFile(io, "src/main.rs", .{})) |main| changed = @max(changed, main.mtime.nanoseconds) else |_| {}
    return changed;
}

/// Reads the entries of the language's folder, `path`. A missing folder has none.
pub fn read(io: std.Io, path: []const u8, chosen: language.Language, scripts: *Scripts) void {
    scripts.* = .{};
    const info = chosen.info();
    var folder = std.Io.Dir.cwd().openDir(io, path, .{ .iterate = true }) catch return;
    defer folder.close(io);
    var found = folder.iterate();
    while (found.next(io) catch null) |entry| {
        if (entry.name.len == 0 or entry.name[0] == '.') continue;
        if (entry.kind == .directory) {
            if (!info.projects) continue;
            scripts.add(entry.name, .project, projectChanged(io, folder, entry.name) orelse continue);
            continue;
        }
        if (!std.mem.endsWith(u8, entry.name, info.extension) or entry.name.len == info.extension.len) continue;
        const stat = folder.statFile(io, entry.name, .{}) catch continue;
        if (stat.kind != .file) continue;
        scripts.add(entry.name, .file, stat.mtime.nanoseconds);
    }
    std.mem.sort(Entry, scripts.entries[0..scripts.count], {}, newerFirst);
}

/// The first free name for a new file: untitled-1.py, untitled-2.py and so on.
pub fn newName(io: std.Io, path: []const u8, chosen: language.Language, buffer: []u8) ?[]const u8 {
    var folder = std.Io.Dir.cwd().openDir(io, path, .{}) catch return std.fmt.bufPrint(buffer, "untitled-1{s}", .{chosen.info().extension}) catch null;
    defer folder.close(io);
    for (1..1000) |number| {
        const name = std.fmt.bufPrint(buffer, "untitled-{d}{s}", .{ number, chosen.info().extension }) catch return null;
        _ = folder.statFile(io, name, .{}) catch return name;
    }
    return null;
}

// Too large for the stack.
var test_scripts: Scripts = .{};

/// The sample folder, from the app's folder or from the repository's, where the tests can run.
pub fn samplePath(buffer: []u8) []const u8 {
    for ([_][]const u8{ "sample", "apps/python/sample" }) |relative| {
        const length = std.Io.Dir.cwd().realPathFile(std.testing.io, relative, buffer) catch continue;
        return buffer[0..length];
    }
    @panic("no sample folder");
}

fn setChanged(directory: std.Io.Dir, name: []const u8, seconds: i96) !void {
    // Zig 0.17's std doesn't implement setTimestamps on Windows yet: it panics there.
    if (builtin.os.tag == .windows) return error.SkipZigTest;
    try directory.setTimestamps(std.testing.io, name, .{ .modify_timestamp = .{ .new = .fromNanoseconds(seconds * std.time.ns_per_s) } });
}

test "the newest file comes first, and other files and hidden ones are left out" {
    const io = std.testing.io;
    var directory = std.testing.tmpDir(.{});
    defer directory.cleanup();
    for ([_][]const u8{ "old.py", "new.py", "middle.py", "notes.txt", ".hidden.py", ".py" }) |name| {
        try directory.dir.writeFile(io, .{ .sub_path = name, .data = "print(1)\n" });
    }
    try directory.dir.createDirPath(io, "folder.py");
    try setChanged(directory.dir, "old.py", 1000);
    try setChanged(directory.dir, "middle.py", 2000);
    try setChanged(directory.dir, "new.py", 3000);
    var buffer: [1024]u8 = undefined;
    const path = buffer[0..try directory.dir.realPathFile(io, ".", &buffer)];
    read(io, path, .python, &test_scripts);
    try std.testing.expectEqual(3, test_scripts.count);
    for ([_][]const u8{ "new.py", "middle.py", "old.py" }, test_scripts.entries[0..3]) |name, *entry| try std.testing.expectEqualStrings(name, entry.slice());
    read(io, path, .ocaml, &test_scripts);
    try std.testing.expectEqual(0, test_scripts.count);
    read(io, "/no/such/folder", .python, &test_scripts);
    try std.testing.expectEqual(0, test_scripts.count);
}

test "a folder with more files than the list keeps the newest, in any order" {
    const io = std.testing.io;
    const total: usize = max_entries + 20;
    // The system gives a folder's files in an order of its own, so the newest are the last made
    // once and the first made once.
    for ([_]bool{ false, true }) |is_reversed| {
        var directory = std.testing.tmpDir(.{});
        defer directory.cleanup();
        var name_buffer: [64]u8 = undefined;
        for (0..total) |number| {
            const name = try std.fmt.bufPrint(&name_buffer, "s{d}.py", .{number});
            try directory.dir.writeFile(io, .{ .sub_path = name, .data = "" });
            try setChanged(directory.dir, name, @intCast(1000 + if (is_reversed) total - number else number));
        }
        var buffer: [1024]u8 = undefined;
        const path = buffer[0..try directory.dir.realPathFile(io, ".", &buffer)];
        read(io, path, .python, &test_scripts);
        try std.testing.expectEqual(max_entries, test_scripts.count);
        const newest = try std.fmt.bufPrint(&name_buffer, "s{d}.py", .{if (is_reversed) 0 else total - 1});
        try std.testing.expectEqualStrings(newest, test_scripts.entries[0].slice());
        const oldest = try std.fmt.bufPrint(&name_buffer, "s{d}.py", .{if (is_reversed) total - 1 else 0});
        try std.testing.expectEqual(null, test_scripts.find(oldest));
    }
}

test "a long Chinese file name is listed" {
    const io = std.testing.io;
    var directory = std.testing.tmpDir(.{});
    defer directory.cleanup();
    // 60 characters take 180 bytes.
    const characters: [60][3]u8 = @splat("\xe4\xbd\xa0".*);
    const name = std.mem.asBytes(&characters) ++ ".py";
    try directory.dir.writeFile(io, .{ .sub_path = name, .data = "" });
    var buffer: [1024]u8 = undefined;
    const path = buffer[0..try directory.dir.realPathFile(io, ".", &buffer)];
    read(io, path, .python, &test_scripts);
    try std.testing.expectEqualStrings(name, test_scripts.entries[0].slice());
}

test "Rust lists cargo projects beside its files, dated by their main file" {
    const io = std.testing.io;
    var directory = std.testing.tmpDir(.{});
    defer directory.cleanup();
    try directory.dir.writeFile(io, .{ .sub_path = "hello.rs", .data = "fn main() {}\n" });
    try directory.dir.createDirPath(io, "counter/src");
    try directory.dir.writeFile(io, .{ .sub_path = "counter/Cargo.toml", .data = "[package]\n" });
    try directory.dir.writeFile(io, .{ .sub_path = "counter/src/main.rs", .data = "fn main() {}\n" });
    try directory.dir.createDirPath(io, "not-a-project");
    try setChanged(directory.dir, "hello.rs", 2000);
    try setChanged(directory.dir, "counter/Cargo.toml", 1000);
    try setChanged(directory.dir, "counter/src/main.rs", 3000);
    var buffer: [1024]u8 = undefined;
    const path = buffer[0..try directory.dir.realPathFile(io, ".", &buffer)];
    read(io, path, .rust, &test_scripts);
    try std.testing.expectEqual(2, test_scripts.count);
    try std.testing.expectEqualStrings("counter", test_scripts.entries[0].slice());
    try std.testing.expectEqual(language.Kind.project, test_scripts.entries[0].kind);
    try std.testing.expectEqualStrings("hello.rs", test_scripts.entries[1].slice());
    // Python doesn't list folders.
    read(io, path, .python, &test_scripts);
    try std.testing.expectEqual(0, test_scripts.count);
}

test "a new file takes the first free untitled name" {
    const io = std.testing.io;
    var directory = std.testing.tmpDir(.{});
    defer directory.cleanup();
    try directory.dir.writeFile(io, .{ .sub_path = "untitled-1.py", .data = "" });
    try directory.dir.writeFile(io, .{ .sub_path = "untitled-3.py", .data = "" });
    var buffer: [1024]u8 = undefined;
    const path = buffer[0..try directory.dir.realPathFile(io, ".", &buffer)];
    var name: [64]u8 = undefined;
    try std.testing.expectEqualStrings("untitled-2.py", newName(io, path, .python, &name).?);
    try std.testing.expectEqualStrings("untitled-1.rs", newName(io, path, .rust, &name).?);
    try std.testing.expectEqualStrings("untitled-1.ml", newName(io, "/no/such/folder", .ocaml, &name).?);
}

test "the sample has files for each language" {
    var buffer: [1024]u8 = undefined;
    const sample = samplePath(&buffer);
    var path: [1100]u8 = undefined;
    for (std.enums.values(language.Language)) |chosen| {
        read(std.testing.io, try std.fmt.bufPrint(&path, "{s}/{s}", .{ sample, chosen.info().folder }), chosen, &test_scripts);
        try std.testing.expect(test_scripts.count > 0);
        if (chosen == .rust) try std.testing.expect(test_scripts.find("counter") != null);
    }
}
