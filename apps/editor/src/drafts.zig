//! Drafts: a copy of each unsaved document, written a few seconds after its last change, so
//! that a crash or a power cut loses little. The next start offers to recover it.
//!
//! Drafts lie in the folder that kit.paths.state("editor") finds: ~/.local/state/qubix/editor,
//! or $XDG_STATE_HOME/qubix/editor, or the one in QUBIX_HOME when that is set. Each is named
//! after a hash of its file's absolute path, and starts with a header that names the file, so
//! that a draft is never applied to another file, and records the file's time and size.
//! Comparing those, not the times of the draft and the file, works on file systems whose clock
//! is coarse, and tells whether the file was saved after the draft. It also records what Editor
//! knew of the file, so that saving a recovered draft still notices what another program wrote.
//!
//! Two Editors can have the same file open. Each then has a draft of its own, the second one with
//! "-2" after the hash. While an Editor runs, its drafts are locked, so another one leaves them
//! alone. The system gives the lock back when the Editor ends, however it does. A draft is never
//! written over by another one: it goes when its text is saved or the user discards it.

const builtin = @import("builtin");
const std = @import("std");
const kit = @import("kit");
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

/// How many drafts of the same file can be there.
const max_drafts = 9;
/// On Windows nobody else can read a locked file. There every draft counts as left behind.
pub const can_lock = builtin.os.tag != .windows;

/// A version of a draft that a document answers for: which of the file's drafts it is, and what
/// was in it. When the disk has something else there, it is the draft of another Editor.
pub const Kept = struct {
    number: usize,
    content: files.Content,
    /// The draft, open and locked, so that others can tell that it is in use.
    lock: ?std.Io.File = null,

    /// As if the Editor ended: the draft stays, and the next one may have it.
    pub fn release(self: Kept, io: std.Io) void {
        if (self.lock) |lock| lock.close(io);
    }
};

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

const Parsed = struct { bytes: []const u8, base: ?files.Content, is_older: bool };

/// What a draft has, or null when it isn't one of this file.
fn parse(io: std.Io, file_path: []const u8, content: []const u8) ?Parsed {
    var header_buffer: [max_header]u8 = undefined;
    const name = header(io, file_path, &header_buffer) orelse return null;
    if (!std.mem.startsWith(u8, content, name)) return null;
    const rest = content[name.len..];
    const end = std.mem.findScalar(u8, rest, '\n') orelse return null;
    var state_buffer: [max_state]u8 = undefined;
    const state = std.mem.find(u8, rest[0..end], base_start) orelse end;
    return .{
        .bytes = rest[end + 1 ..],
        .base = if (state == end) null else parseBase(rest[state + base_start.len .. end]),
        .is_older = !std.mem.eql(u8, rest[0..state], fileState(io, file_path, &state_buffer)),
    };
}

/// Takes a draft that no running Editor has. Null where files can't be locked, and error.InUse
/// when another one has it.
fn take(io: std.Io, path: []const u8) !?std.Io.File {
    if (!can_lock) return null;
    const file = try kit.paths.openFile(io, .cwd(), path, .{});
    errdefer file.close(io);
    const is_locked = file.tryLock(io, .exclusive) catch |err| {
        if (err != error.FileLocksUnsupported) return err;
        file.close(io);
        return null;
    };
    if (!is_locked) return error.InUse;
    // Its Editor may have replaced it between the two steps, and has the lock on the new one.
    if ((try file.stat(io)).inode != (try std.Io.Dir.cwd().statFile(io, path, .{})).inode) return error.InUse;
    return file;
}

/// Writes the draft of a file, replacing the last one of this document only once the new one is
/// whole. Only the user can read it. Every other draft stays, and this one gets another number. The base is the content of the
/// file that the edits started from, when it is known. The last one stays kept after an error.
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
    var lock: ?std.Io.File = null;
    const held = if (can_lock) &lock else null;
    if (last) |own| {
        const path = draftPath(io, drafts, file_path, own.number, &path_buffer) orelse return error.NameTooLong;
        if (files.saveFor(io, .owner, path, start, bytes, false, .{ .content = own.content }, held)) |content| {
            own.release(io);
            return .{ .number = own.number, .content = content, .lock = lock };
        } else |err| if (err != error.Changed) return err;
    }
    for (1..max_drafts + 1) |number| {
        const path = draftPath(io, drafts, file_path, number, &path_buffer) orelse return error.NameTooLong;
        const content = files.saveFor(io, .owner, path, start, bytes, false, .nothing, held) catch |err| if (err == error.PathAlreadyExists) continue else return err;
        if (last) |own| own.release(io);
        return .{ .number = number, .content = content, .lock = lock };
    }
    return error.TooManyDrafts;
}

/// Whether the disk still has this version of a draft.
pub fn isThere(io: std.Io, drafts: []const u8, file_path: []const u8, kept: Kept) bool {
    var path_buffer: [max_path + 32]u8 = undefined;
    const path = draftPath(io, drafts, file_path, kept.number, &path_buffer) orelse return false;
    const there = files.contentAt(io, path) catch return false;
    return there.eql(kept.content);
}

/// Deletes a draft of a file, if it is still this version, and lets go of it.
pub fn remove(io: std.Io, drafts: []const u8, file_path: []const u8, kept: Kept) void {
    defer kept.release(io);
    if (!isThere(io, drafts, file_path, kept)) return;
    var path_buffer: [max_path + 32]u8 = undefined;
    const path = draftPath(io, drafts, file_path, kept.number, &path_buffer) orelse return;
    std.Io.Dir.cwd().deleteFile(io, path) catch {};
}

pub const Draft = struct {
    bytes: []const u8,
    base: ?files.Content,
    content: files.Content,
    /// The file changed after the draft was written, such as by a save.
    is_older: bool,
};

/// One of the drafts of a file, read into the buffer, or null when there is none.
pub fn read(io: std.Io, drafts: []const u8, file_path: []const u8, number: usize, buffer: *[max_draft]u8) ?Draft {
    var path_buffer: [max_path + 32]u8 = undefined;
    const path = draftPath(io, drafts, file_path, number, &path_buffer) orelse return null;
    const content = kit.paths.readFile(io, .cwd(), path, buffer) catch return null;
    const found = parse(io, file_path, content) orelse return null;
    return .{ .bytes = found.bytes, .base = found.base, .content = .of(content), .is_older = found.is_older };
}

/// The drafts of a file that have something else than the file.
pub const Found = struct {
    /// The last written one that no running Editor has, to ask about. It is locked now.
    newest: ?Kept = null,
    newest_is_older: bool = false,
    /// How many there are beside it that no running Editor has.
    waiting: usize = 0,
    /// How many belong to an Editor that runs.
    in_use: usize = 0,
};

/// Looks for the unsaved texts of a file.
pub fn find(io: std.Io, drafts: []const u8, file_path: []const u8, text_now: ?[]const u8, buffer: *[max_draft]u8) Found {
    var found: Found = .{};
    var written: i96 = 0;
    for (1..max_drafts + 1) |number| {
        var path_buffer: [max_path + 32]u8 = undefined;
        const path = draftPath(io, drafts, file_path, number, &path_buffer) orelse continue;
        var is_in_use = false;
        const lock = take(io, path) catch |err| blk: {
            if (err == error.FileNotFound) continue;
            // In doubt it isn't touched.
            is_in_use = true;
            break :blk null;
        };
        const draft = read(io, drafts, file_path, number, buffer) orelse {
            if (lock) |file| file.close(io);
            continue;
        };
        const kept: Kept = .{ .number = number, .content = draft.content, .lock = lock };
        if (text_now != null and std.mem.eql(u8, draft.bytes, text_now.?)) {
            // The file has it all, so it only takes a place.
            if (lock != null) remove(io, drafts, file_path, kept);
            continue;
        }
        if (is_in_use) {
            found.in_use += 1;
            continue;
        }
        const time = if (std.Io.Dir.cwd().statFile(io, path, .{})) |stat| stat.mtime.nanoseconds else |_| 0;
        if (found.newest) |other| {
            found.waiting += 1;
            if (time <= written) {
                kept.release(io);
                continue;
            }
            other.release(io);
        }
        found.newest = kept;
        found.newest_is_older = draft.is_older;
        written = time;
    }
    return found;
}

var test_draft: [max_draft]u8 = undefined;

fn testFolder(directory: *const std.testing.TmpDir, name: []const u8, buffer: []u8) ![]const u8 {
    return std.fmt.bufPrint(buffer, ".zig-cache/tmp/{s}/{s}", .{ directory.sub_path, name });
}

test "a draft is read back only for its file, and says whether the file was saved after it" {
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
    try std.testing.expectEqualStrings("draft one", read(io, drafts, file_path, 1, &test_draft).?.bytes);
    try std.testing.expect(!read(io, drafts, file_path, 1, &test_draft).?.is_older);
    try std.testing.expectEqual(null, read(io, drafts, other, 1, &test_draft));
    try directory.dir.writeFile(io, .{ .sub_path = "notes.md", .data = "saved" });
    try std.testing.expect(read(io, drafts, file_path, 1, &test_draft).?.is_older);
    // What the edits are based on comes back too.
    var last = one;
    for ([_]?files.Content{ null, .missing, .{ .bytes = .{ .size = std.math.maxInt(u64), .hash = std.math.maxInt(u64) } } }) |base| {
        last = try write(io, drafts, file_path, "draft two", base, last);
        const draft = read(io, drafts, file_path, 1, &test_draft).?;
        try std.testing.expectEqualStrings("draft two", draft.bytes);
        try std.testing.expectEqual(base, draft.base);
    }
    // Only this version goes. The first write has let go of its own already.
    remove(io, drafts, file_path, .{ .number = one.number, .content = one.content });
    try std.testing.expectEqualStrings("draft two", read(io, drafts, file_path, 1, &test_draft).?.bytes);
    remove(io, drafts, file_path, last);
    try std.testing.expectEqual(null, read(io, drafts, file_path, 1, &test_draft));
}

test "only the user can read a draft, also one that replaces a draft of an older version" {
    if (builtin.os.tag == .windows) return error.SkipZigTest;
    const io = std.testing.io;
    var directory = std.testing.tmpDir(.{});
    defer directory.cleanup();
    var drafts_buffer: [256]u8 = undefined;
    const drafts = try testFolder(&directory, "drafts", &drafts_buffer);
    var file_buffer: [256]u8 = undefined;
    const file_path = try testFolder(&directory, "notes.md", &file_buffer);
    var path_buffer: [max_path + 32]u8 = undefined;
    const path = draftPath(io, drafts, file_path, 1, &path_buffer).?;
    var last: ?Kept = null;
    for ([_][]const u8{ "one", "two" }) |bytes| {
        last = try write(io, drafts, file_path, bytes, null, last);
        try std.testing.expectEqual(1, last.?.number);
        try std.testing.expectEqual(0o600, (try std.Io.Dir.cwd().statFile(io, path, .{})).permissions.toMode() & 0o777);
        // Older versions wrote them like this.
        try std.Io.Dir.cwd().setFilePermissions(io, path, .fromMode(0o644), .{});
    }
    last.?.release(io);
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
    defer kept.release(io);
    files.simulated_room = 10;
    defer files.simulated_room = null;
    try std.testing.expectError(error.NoSpaceLeft, write(io, drafts, file_path, "this one doesn't fit", null, kept));
    try std.testing.expectEqualStrings("kept", read(io, drafts, file_path, 1, &test_draft).?.bytes);
}

test "a pipe with the name of a draft isn't waited for, and the next draft is found" {
    if (builtin.os.tag == .windows) return error.SkipZigTest;
    const io = std.testing.io;
    var directory = std.testing.tmpDir(.{});
    defer directory.cleanup();
    var drafts_buffer: [256]u8 = undefined;
    const drafts = try testFolder(&directory, "drafts", &drafts_buffer);
    var file_buffer: [256]u8 = undefined;
    const file_path = try testFolder(&directory, "notes.md", &file_buffer);
    try directory.dir.createDirPath(io, "drafts");
    var path_buffer: [max_path + 32]u8 = undefined;
    var pipes: kit.paths.TestPipes = try .make(io, &.{draftPath(io, drafts, file_path, 1, &path_buffer).?});
    const kept = try write(io, drafts, file_path, "kept", null, null);
    kept.release(io);
    const found = find(io, drafts, file_path, null, &test_draft);
    try pipes.expectNoWait();
    try std.testing.expectEqual(2, kept.number);
    try std.testing.expectEqual(kept.content, found.newest.?.content);
    found.newest.?.release(io);
}

test "an Editor that runs keeps its draft, and one that ended leaves it to the next" {
    if (!can_lock) return error.SkipZigTest;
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
    try std.testing.expectEqual(Found{ .in_use = 2 }, find(io, drafts, file_path, "saved", &test_draft));
    // Both end. The last written one is found first, and is in use from then on.
    one.release(io);
    two.release(io);
    const found = find(io, drafts, file_path, "saved", &test_draft);
    try std.testing.expectEqual(one.content, found.newest.?.content);
    try std.testing.expectEqual(1, found.waiting);
    try std.testing.expect(!found.newest_is_older);
    const beside = find(io, drafts, file_path, null, &test_draft);
    beside.newest.?.release(io);
    try std.testing.expectEqual(1, beside.in_use);
    // A save changes nothing about them, and no other draft takes their place.
    try directory.dir.writeFile(io, .{ .sub_path = "notes.md", .data = "saved again" });
    const three = try write(io, drafts, file_path, "third", null, null);
    defer three.release(io);
    try std.testing.expectEqual(3, three.number);
    remove(io, drafts, file_path, found.newest.?);
    const older = find(io, drafts, file_path, "saved again", &test_draft);
    try std.testing.expectEqual(two.content, older.newest.?.content);
    try std.testing.expect(older.newest_is_older);
    older.newest.?.release(io);
    // One with the text of the file has nothing to lose.
    try std.testing.expectEqual(null, find(io, drafts, file_path, "second", &test_draft).newest);
    try std.testing.expectEqual(null, read(io, drafts, file_path, 2, &test_draft));
}
