//! Drafts: a copy of each unsaved document, written a few seconds after its last change, so
//! that a crash or a power cut loses little. The next start offers to recover a draft while
//! its file is as it was when the draft was written.
//!
//! Drafts lie in the folder that kit.paths.state("editor") finds: ~/.local/state/qubix/editor,
//! or $XDG_STATE_HOME/qubix/editor, or the one in QUBIX_HOME when that is set. Each is named
//! after a hash of its file's absolute path, and starts with a header that names the file, so
//! that a draft is never applied to another file, and records the file's time and size.
//! Comparing those, not the times of the draft and the file, works on file systems whose clock
//! is coarse. It also records what Editor knew of the file, so that saving a recovered draft still
//! notices what another program wrote before the crash.
//!
//! Two Editors can have the same file open. Each then has a draft of its own, the second one with
//! "-2" after the hash, and deletes or replaces only the version that it wrote or asked about.

const std = @import("std");
const files = @import("files.zig");
const text = @import("text.zig");

const header_start = "qubix editor draft\n";
pub const max_path = 1024;
/// The longest record of a file's state: its time in nanoseconds and its size.
const max_state = 48;
/// Starts the record of the content that the edits are based on, after the state. Drafts of older
/// versions don't have it.
const base_start = " base ";
const max_base = base_start.len + 20 + 1 + 16;
/// The longest header: the start, the file's path, and its state with the base, each on a line.
const max_header = header_start.len + max_path + 1 + max_state + max_base + 1;
/// The largest draft: the longest text and its header.
pub const max_draft = text.max_bytes + max_header;

/// How many Editors can keep a draft of the same file.
const max_drafts = 9;

/// A version of a draft that a document answers for: which of the file's drafts it is, and what
/// was in it. When the disk has something else there, it is the draft of another Editor.
pub const Kept = struct { number: usize, content: files.Content };

/// The absolute form of a path, so that the same file has the same draft from any folder.
fn absolute(io: std.Io, path: []const u8, buffer: []u8) ?[]const u8 {
    if (std.fs.path.isAbsolute(path)) return if (path.len <= buffer.len) path else null;
    var here: [max_path]u8 = undefined;
    const length = std.process.currentPath(io, &here) catch return null;
    const relative = if (std.mem.startsWith(u8, path, "./")) path[2..] else path;
    return std.fmt.bufPrint(buffer, "{s}/{s}", .{ here[0..length], relative }) catch null;
}

/// Where one of the drafts of a file lies. Older versions know only the first.
fn draftPath(io: std.Io, drafts: []const u8, file_path: []const u8, number: usize, buffer: []u8) ?[]const u8 {
    var absolute_buffer: [max_path]u8 = undefined;
    const full = absolute(io, file_path, &absolute_buffer) orelse return null;
    const hash = std.hash.Wyhash.hash(0, full);
    if (number == 1) return std.fmt.bufPrint(buffer, "{s}/{x:0>16}.draft", .{ drafts, hash }) catch null;
    return std.fmt.bufPrint(buffer, "{s}/{x:0>16}-{d}.draft", .{ drafts, hash, number }) catch null;
}

/// The first lines of a draft: what it is and the file it belongs to.
fn header(io: std.Io, file_path: []const u8, buffer: []u8) ?[]const u8 {
    var absolute_buffer: [max_path]u8 = undefined;
    const full = absolute(io, file_path, &absolute_buffer) orelse return null;
    // A name with a line break would end the header early.
    if (std.mem.findScalar(u8, full, '\n') != null) return null;
    return std.fmt.bufPrint(buffer, header_start ++ "{s}\n", .{full}) catch null;
}

/// The file as it is now: its time and size, or "none" when it doesn't exist yet.
fn fileState(io: std.Io, file_path: []const u8, buffer: *[max_state]u8) []const u8 {
    const stat = std.Io.Dir.cwd().statFile(io, file_path, .{}) catch return "none";
    return std.fmt.bufPrint(buffer, "{d} {d}", .{ stat.mtime.nanoseconds, stat.size }) catch unreachable;
}

fn writeBase(writer: *std.Io.Writer, base: files.Content) !void {
    try writer.writeAll(base_start);
    switch (base) {
        .missing => try writer.writeAll("none"),
        .bytes => |known| try writer.print("{d} {x}", .{ known.size, known.hash }),
    }
}

fn parseBase(record: []const u8) ?files.Content {
    if (std.mem.eql(u8, record, "none")) return .missing;
    const space = std.mem.findScalar(u8, record, ' ') orelse return null;
    return .{ .bytes = .{
        .size = std.fmt.parseInt(u64, record[0..space], 10) catch return null,
        .hash = std.fmt.parseInt(u64, record[space + 1 ..], 16) catch return null,
    } };
}

/// The text and the base in what a draft has, or null when it isn't one of this file as it is now.
fn parse(io: std.Io, file_path: []const u8, content: []const u8) ?struct { bytes: []const u8, base: ?files.Content } {
    var header_buffer: [max_header]u8 = undefined;
    const name = header(io, file_path, &header_buffer) orelse return null;
    if (!std.mem.startsWith(u8, content, name)) return null;
    const rest = content[name.len..];
    const end = std.mem.findScalar(u8, rest, '\n') orelse return null;
    var state_buffer: [max_state]u8 = undefined;
    const state = std.mem.find(u8, rest[0..end], base_start) orelse end;
    if (!std.mem.eql(u8, rest[0..state], fileState(io, file_path, &state_buffer))) return null;
    return .{ .bytes = rest[end + 1 ..], .base = if (state == end) null else parseBase(rest[state + base_start.len .. end]) };
}

/// Whether a draft may be written over: there is none, or the next start wouldn't offer it.
fn isFree(io: std.Io, path: []const u8, file_path: []const u8) bool {
    const file = std.Io.Dir.cwd().openFile(io, path, .{}) catch |err| return err == error.FileNotFound;
    defer file.close(io);
    var start: [max_header]u8 = undefined;
    const length = file.readPositionalAll(io, &start, 0) catch return false;
    return parse(io, file_path, start[0..length]) == null;
}

/// Writes the draft of a file, replacing the last one of this document only once the new one is
/// whole. The draft of another Editor stays, and this one gets another number. The base is the
/// content of the file that the edits started from, when it is known.
pub fn write(io: std.Io, drafts: []const u8, file_path: []const u8, bytes: []const u8, base: ?files.Content, last: ?Kept) !Kept {
    var header_buffer: [max_header]u8 = undefined;
    const name = header(io, file_path, &header_buffer) orelse return error.NameTooLong;
    var state_buffer: [max_state]u8 = undefined;
    const state = fileState(io, file_path, &state_buffer);
    var writer: std.Io.Writer = .fixed(header_buffer[name.len..]);
    writer.writeAll(state) catch unreachable;
    if (base) |known| writeBase(&writer, known) catch unreachable;
    writer.writeByte('\n') catch unreachable;
    const start = header_buffer[0 .. name.len + writer.end];
    try std.Io.Dir.cwd().createDirPath(io, drafts);
    var path_buffer: [max_path + 32]u8 = undefined;
    if (last) |own| {
        const path = draftPath(io, drafts, file_path, own.number, &path_buffer) orelse return error.NameTooLong;
        if (files.save(io, path, start, bytes, false, .{ .content = own.content })) |content| {
            return .{ .number = own.number, .content = content };
        } else |err| if (err != error.Changed) return err;
    }
    for (1..max_drafts + 1) |number| {
        const path = draftPath(io, drafts, file_path, number, &path_buffer) orelse return error.NameTooLong;
        // Looked at before, so that a draft that comes in between isn't written over.
        const there = files.contentAt(io, path) catch continue;
        if (!isFree(io, path, file_path)) continue;
        const content = files.save(io, path, start, bytes, false, .{ .content = there }) catch |err| if (err == error.Changed) continue else return err;
        return .{ .number = number, .content = content };
    }
    return error.TooManyDrafts;
}

/// Deletes a draft of a file, if it is still this version.
pub fn remove(io: std.Io, drafts: []const u8, file_path: []const u8, kept: Kept) void {
    var path_buffer: [max_path + 32]u8 = undefined;
    const path = draftPath(io, drafts, file_path, kept.number, &path_buffer) orelse return;
    const there = files.contentAt(io, path) catch return;
    if (there.eql(kept.content)) std.Io.Dir.cwd().deleteFile(io, path) catch {};
}

pub const Draft = struct { bytes: []const u8, base: ?files.Content, kept: Kept };

/// One of the drafts of a file, read into the buffer, or null when there is none or when the file
/// changed after the draft was written, such as by a save.
pub fn readNewer(io: std.Io, drafts: []const u8, file_path: []const u8, number: usize, buffer: *[max_draft]u8) ?Draft {
    var path_buffer: [max_path + 32]u8 = undefined;
    const path = draftPath(io, drafts, file_path, number, &path_buffer) orelse return null;
    const content = std.Io.Dir.cwd().readFile(io, path, buffer) catch return null;
    const found = parse(io, file_path, content) orelse return null;
    return .{ .bytes = found.bytes, .base = found.base, .kept = .{ .number = number, .content = .of(content) } };
}

/// The last written draft of a file that has something else than the file, to ask about.
pub fn findNewer(io: std.Io, drafts: []const u8, file_path: []const u8, text_now: []const u8, buffer: *[max_draft]u8) ?Kept {
    var newest: ?Kept = null;
    var written: i96 = 0;
    for (1..max_drafts + 1) |number| {
        const draft = readNewer(io, drafts, file_path, number, buffer) orelse continue;
        if (std.mem.eql(u8, draft.bytes, text_now)) continue;
        var path_buffer: [max_path + 32]u8 = undefined;
        const path = draftPath(io, drafts, file_path, number, &path_buffer) orelse continue;
        const stat = std.Io.Dir.cwd().statFile(io, path, .{}) catch continue;
        if (newest != null and stat.mtime.nanoseconds <= written) continue;
        newest = draft.kept;
        written = stat.mtime.nanoseconds;
    }
    return newest;
}

var test_draft: [max_draft]u8 = undefined;

fn testFolder(directory: *const std.testing.TmpDir, name: []const u8, buffer: []u8) ![]const u8 {
    return std.fmt.bufPrint(buffer, ".zig-cache/tmp/{s}/{s}", .{ directory.sub_path, name });
}

test "a draft is read back while it is newer than its file, and only for that file" {
    const io = std.testing.io;
    var directory = std.testing.tmpDir(.{});
    defer directory.cleanup();
    var drafts_buffer: [256]u8 = undefined;
    const drafts = try testFolder(&directory, "drafts", &drafts_buffer);
    var file_buffer: [256]u8 = undefined;
    const file_path = try testFolder(&directory, "notes.md", &file_buffer);
    var other_buffer: [256]u8 = undefined;
    const other = try testFolder(&directory, "other.md", &other_buffer);

    // A file that doesn't exist yet: any draft is newer.
    const one = try write(io, drafts, file_path, "draft one", null, null);
    try std.testing.expectEqualStrings("draft one", readNewer(io, drafts, file_path, 1, &test_draft).?.bytes);
    try std.testing.expectEqual(null, readNewer(io, drafts, other, 1, &test_draft));
    // A file saved after the draft wins.
    try directory.dir.writeFile(io, .{ .sub_path = "notes.md", .data = "saved" });
    try std.testing.expectEqual(null, readNewer(io, drafts, file_path, 1, &test_draft));
    // What the edits are based on comes back too.
    var last = one;
    for ([_]?files.Content{ null, .missing, .{ .bytes = .{ .size = std.math.maxInt(u64), .hash = std.math.maxInt(u64) } } }) |base| {
        last = try write(io, drafts, file_path, "draft two", base, last);
        const draft = readNewer(io, drafts, file_path, 1, &test_draft).?;
        try std.testing.expectEqualStrings("draft two", draft.bytes);
        try std.testing.expectEqual(base, draft.base);
    }
    // Only this version goes.
    remove(io, drafts, file_path, one);
    try std.testing.expectEqualStrings("draft two", readNewer(io, drafts, file_path, 1, &test_draft).?.bytes);
    remove(io, drafts, file_path, last);
    try std.testing.expectEqual(null, readNewer(io, drafts, file_path, 1, &test_draft));
}

test "a full disk keeps the last draft whole" {
    const io = std.testing.io;
    var directory = std.testing.tmpDir(.{});
    defer directory.cleanup();
    var drafts_buffer: [256]u8 = undefined;
    const drafts = try testFolder(&directory, "drafts", &drafts_buffer);
    var file_buffer: [256]u8 = undefined;
    const file_path = try testFolder(&directory, "notes.md", &file_buffer);
    const kept = try write(io, drafts, file_path, "kept", null, null);
    files.simulated_room = 10;
    defer files.simulated_room = null;
    try std.testing.expectError(error.NoSpaceLeft, write(io, drafts, file_path, "this one doesn't fit", null, kept));
    try std.testing.expectEqualStrings("kept", readNewer(io, drafts, file_path, 1, &test_draft).?.bytes);
}

test "two Editors keep a draft each, and the last written one is found first" {
    const io = std.testing.io;
    var directory = std.testing.tmpDir(.{});
    defer directory.cleanup();
    var drafts_buffer: [256]u8 = undefined;
    const drafts = try testFolder(&directory, "drafts", &drafts_buffer);
    var file_buffer: [256]u8 = undefined;
    const file_path = try testFolder(&directory, "notes.md", &file_buffer);
    try directory.dir.writeFile(io, .{ .sub_path = "notes.md", .data = "saved" });

    var one = try write(io, drafts, file_path, "first", null, null);
    const two = try write(io, drafts, file_path, "second", null, null);
    try std.testing.expectEqual(1, one.number);
    try std.testing.expectEqual(2, two.number);
    io.sleep(.fromMilliseconds(20), .awake) catch {};
    one = try write(io, drafts, file_path, "first again", null, one);
    try std.testing.expectEqual(1, one.number);
    try std.testing.expectEqual(one, findNewer(io, drafts, file_path, "saved", &test_draft).?);
    // A draft with the text of the file isn't one to ask about.
    try std.testing.expectEqual(two, findNewer(io, drafts, file_path, "first again", &test_draft).?);
    remove(io, drafts, file_path, one);
    try std.testing.expectEqualStrings("second", readNewer(io, drafts, file_path, two.number, &test_draft).?.bytes);
    // After a save nobody asks about the old one, so its place is free.
    try directory.dir.writeFile(io, .{ .sub_path = "notes.md", .data = "saved again" });
    try std.testing.expectEqual(null, findNewer(io, drafts, file_path, "saved again", &test_draft));
    try std.testing.expectEqual(1, (try write(io, drafts, file_path, "third", null, null)).number);
    try std.testing.expectEqual(2, (try write(io, drafts, file_path, "fourth", null, null)).number);
}
