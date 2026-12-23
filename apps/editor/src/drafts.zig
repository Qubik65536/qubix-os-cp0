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

/// The absolute form of a path, so that the same file has the same draft from any folder.
fn absolute(io: std.Io, path: []const u8, buffer: []u8) ?[]const u8 {
    if (std.fs.path.isAbsolute(path)) return if (path.len <= buffer.len) path else null;
    var here: [max_path]u8 = undefined;
    const length = std.process.currentPath(io, &here) catch return null;
    const relative = if (std.mem.startsWith(u8, path, "./")) path[2..] else path;
    return std.fmt.bufPrint(buffer, "{s}/{s}", .{ here[0..length], relative }) catch null;
}

/// Where the draft of a file lies.
fn draftPath(io: std.Io, drafts: []const u8, file_path: []const u8, buffer: []u8) ?[]const u8 {
    var absolute_buffer: [max_path]u8 = undefined;
    const full = absolute(io, file_path, &absolute_buffer) orelse return null;
    return std.fmt.bufPrint(buffer, "{s}/{x:0>16}.draft", .{ drafts, std.hash.Wyhash.hash(0, full) }) catch null;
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

/// Writes the draft of a file, replacing the last one only once the new one is whole. The base is
/// the content of the file that the edits started from, when it is known.
pub fn write(io: std.Io, drafts: []const u8, file_path: []const u8, bytes: []const u8, base: ?files.Content) !void {
    var path_buffer: [max_path + 32]u8 = undefined;
    const path = draftPath(io, drafts, file_path, &path_buffer) orelse return error.NameTooLong;
    var header_buffer: [max_header]u8 = undefined;
    const name = header(io, file_path, &header_buffer) orelse return error.NameTooLong;
    var state_buffer: [max_state]u8 = undefined;
    const state = fileState(io, file_path, &state_buffer);
    var writer: std.Io.Writer = .fixed(header_buffer[name.len..]);
    writer.writeAll(state) catch unreachable;
    if (base) |known| writeBase(&writer, known) catch unreachable;
    writer.writeByte('\n') catch unreachable;
    try std.Io.Dir.cwd().createDirPath(io, drafts);
    _ = try files.save(io, path, header_buffer[0 .. name.len + writer.end], bytes, false, .anything);
}

/// Deletes the draft of a file, if there is one.
pub fn remove(io: std.Io, drafts: []const u8, file_path: []const u8) void {
    var path_buffer: [max_path + 32]u8 = undefined;
    const path = draftPath(io, drafts, file_path, &path_buffer) orelse return;
    std.Io.Dir.cwd().deleteFile(io, path) catch {};
}

pub const Draft = struct { bytes: []const u8, base: ?files.Content };

/// The draft of a file, read into the buffer, or null when there is none or when the file
/// changed after the draft was written, such as by a save.
pub fn readNewer(io: std.Io, drafts: []const u8, file_path: []const u8, buffer: *[max_draft]u8) ?Draft {
    var path_buffer: [max_path + 32]u8 = undefined;
    const path = draftPath(io, drafts, file_path, &path_buffer) orelse return null;
    const content = std.Io.Dir.cwd().readFile(io, path, buffer) catch return null;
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
    try write(io, drafts, file_path, "draft one", null);
    try std.testing.expectEqualStrings("draft one", readNewer(io, drafts, file_path, &test_draft).?.bytes);
    try std.testing.expectEqual(null, readNewer(io, drafts, other, &test_draft));
    // A file saved after the draft wins.
    try directory.dir.writeFile(io, .{ .sub_path = "notes.md", .data = "saved" });
    try std.testing.expectEqual(null, readNewer(io, drafts, file_path, &test_draft));
    // What the edits are based on comes back too.
    for ([_]?files.Content{ null, .missing, .{ .bytes = .{ .size = std.math.maxInt(u64), .hash = std.math.maxInt(u64) } } }) |base| {
        try write(io, drafts, file_path, "draft two", base);
        const draft = readNewer(io, drafts, file_path, &test_draft).?;
        try std.testing.expectEqualStrings("draft two", draft.bytes);
        try std.testing.expectEqual(base, draft.base);
    }
    remove(io, drafts, file_path);
    try std.testing.expectEqual(null, readNewer(io, drafts, file_path, &test_draft));
}

test "a full disk keeps the last draft whole" {
    const io = std.testing.io;
    var directory = std.testing.tmpDir(.{});
    defer directory.cleanup();
    var drafts_buffer: [256]u8 = undefined;
    const drafts = try testFolder(&directory, "drafts", &drafts_buffer);
    var file_buffer: [256]u8 = undefined;
    const file_path = try testFolder(&directory, "notes.md", &file_buffer);
    try write(io, drafts, file_path, "kept", null);
    files.simulated_room = 10;
    defer files.simulated_room = null;
    try std.testing.expectError(error.NoSpaceLeft, write(io, drafts, file_path, "this one doesn't fit", null));
    try std.testing.expectEqualStrings("kept", readNewer(io, drafts, file_path, &test_draft).?.bytes);
}
