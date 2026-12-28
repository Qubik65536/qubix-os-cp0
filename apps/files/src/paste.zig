//! Copies or moves a file or a folder into another folder, beside the screen: the app starts a
//! `Paste`, shows its progress on each tick and can cancel it.
//!
//! A move inside one file system is a rename. Everything else is copied under a hidden name in
//! the target folder first, and gets its own name when it is whole and on the disk. So a copy
//! that fails or is cancelled leaves nothing under that name, and an entry that is replaced stays
//! until then. The original of a move goes last, and only if it and its copy are still the same.
//!
//! A crash can leave a hidden copy behind. Each copy therefore has a record in the state folder of
//! the app while it runs, and the next paste deletes the copies whose records are still there.
//! It deletes nothing else, whatever its name is.
//!
//! A link is copied as a link. Permissions and the time of the last change come along; the owner
//! is the user.

const builtin = @import("builtin");
const std = @import("std");
const paths = @import("paths.zig");
const Identity = @import("identity.zig").Identity;

const Dir = std.Io.Dir;
const File = std.Io.File;

/// The longest name Linux allows.
pub const max_name = 255;
/// The hidden names in the target folder: a copy that isn't whole yet, and an entry that is
/// being replaced. What a crash leaves of the first is deleted by the next paste, if there is a
/// record of it. The second may be the only copy of something, so it stays.
const part_prefix = ".qubix-paste-";
const aside_prefix = ".qubix-replaced-";
/// A record is named by the number of its hidden copy, and holds the folder where that is.
const record_ending = ".paste";
/// A random number in hexadecimal digits, so long that no other entry has it by chance.
const Number = [16]u8;
/// Folders inside each other. Each level keeps two of them open.
const max_depth = 100;
/// How much is copied between two looks at the cancel flag.
const chunk_size = 128 * 1024;
/// A file that changed this shortly before it was copied can change again without a new time, as FAT
/// counts in steps of two seconds.
const lately_ns = 3 * std.time.ns_per_s;
/// For what is kept of each file of a move. Without memory the files are compared instead.
const allocator = std.heap.page_allocator;

pub const Request = struct {
    /// Absolute paths.
    source_folder: []const u8,
    target_folder: []const u8,
    name: []const u8,
    target_name: []const u8,
    is_move: bool = false,
    /// What had the name in the source folder when the user took it. Nothing else is pasted.
    source: ?Identity = null,
    /// What had the name in the target folder when the user agreed to replace it.
    replaces: ?Identity = null,
    /// Where the records of running copies are, or "" to keep none.
    records_folder: []const u8 = "",
};

pub const Phase = enum(u8) {
    counting,
    copying,
    /// Waiting until the disk has everything.
    finishing,
    /// The copy has its name, and the original of a move goes. Too late to cancel.
    removing,
};

pub const Progress = struct { phase: Phase, bytes: u64, total_bytes: u64, entries: u64, total_entries: u64 };

/// What is in the way in the target folder.
pub const Conflict = enum {
    none,
    /// The name is taken by a file or a link, which can be replaced.
    taken,
    /// The name is taken by a folder, which can be replaced with everything in it.
    taken_by_folder,
    /// It is in this folder already.
    itself,
    /// The name is taken by a folder that has the entry inside. Replacing it would delete both.
    around,
};

/// A path or a name that a job keeps for itself.
fn Text(comptime size: usize) type {
    return struct {
        bytes: [size]u8 = undefined,
        length: usize = 0,

        const Self = @This();

        pub fn slice(self: *const Self) []const u8 {
            return self.bytes[0..self.length];
        }

        pub fn set(self: *Self, text: []const u8) !void {
            if (text.len > size) return error.NameTooLong;
            // The text may lie in here already.
            @memmove(self.bytes[0..text.len], text);
            self.length = text.len;
        }
    };
}

pub const Path = Text(paths.max_path);
pub const Name = Text(max_name);

/// Whether a real path is `folder` or inside it.
pub fn isInside(real: []const u8, folder: []const u8) bool {
    if (!std.mem.startsWith(u8, real, folder)) return false;
    return real.len == folder.len or std.mem.endsWith(u8, folder, "/") or real[folder.len] == '/';
}

/// Fails unless an entry is still the one that the user agreed to replace. error.Unsure when only
/// the user can say so.
fn expectSame(agreed: Identity, found: Identity) !void {
    return switch (agreed.compare(found)) {
        .same => {},
        .other => error.Changed,
        .unsure => error.Unsure,
    };
}

/// Holds an entry open where numbers don't last, so that it keeps its number until then.
fn hold(io: std.Io, folder: Dir, name: []const u8, entry: Identity) ?File {
    if (entry.has_lasting_number or (entry.kind != .file and entry.kind != .directory)) return null;
    return folder.openFile(io, name, .{ .follow_symlinks = false }) catch null;
}

/// Gives an entry a new place without replacing one that is there.
pub fn renameEntry(io: std.Io, from: Dir, old: []const u8, to: Dir, new: []const u8) !void {
    from.renamePreserve(old, to, new, io) catch |err| switch (err) {
        error.OperationUnsupported => {
            if (to.statFile(io, new, .{ .follow_symlinks = false })) |_| return error.PathAlreadyExists else |_| {}
            try from.rename(old, to, new, io);
        },
        else => return err,
    };
}

/// Looks whether an entry can go into a folder, before the user is asked anything.
/// error.IntoItself for a folder that would go into itself.
pub fn check(io: std.Io, source_folder: []const u8, name: []const u8, target_folder: []const u8) !Conflict {
    var from = try Dir.cwd().openDir(io, source_folder, .{});
    defer from.close(io);
    var to = try Dir.cwd().openDir(io, target_folder, .{});
    defer to.close(io);
    const source = try from.statFile(io, name, .{ .follow_symlinks = false });
    var source_buffer: [paths.max_path]u8 = undefined;
    const source_real = source_buffer[0..try from.realPath(io, &source_buffer)];
    var target_buffer: [paths.max_path]u8 = undefined;
    const target_real = target_buffer[0..try to.realPath(io, &target_buffer)];
    if (source.kind == .directory) {
        var entry_buffer: [paths.max_path]u8 = undefined;
        @memcpy(entry_buffer[0..source_real.len], source_real);
        const length = paths.join(&entry_buffer, source_real.len, name) orelse return error.NameTooLong;
        if (isInside(target_real, entry_buffer[0..length])) return error.IntoItself;
    }
    const old = to.statFile(io, name, .{ .follow_symlinks = false }) catch |err| return if (err == error.FileNotFound) .none else err;
    if (std.mem.eql(u8, source_real, target_real)) return .itself;
    const length = paths.join(&target_buffer, target_real.len, name) orelse return error.NameTooLong;
    if (isInside(source_real, target_buffer[0..length])) return .around;
    return if (old.kind == .directory) .taken_by_folder else .taken;
}

/// Where the ending of a name starts, such as ".md", or ".tar.gz". A folder and a hidden name
/// such as ".profile" have none.
fn endingStart(name: []const u8, is_folder: bool) usize {
    if (is_folder) return name.len;
    const dot = std.mem.lastIndexOfScalar(u8, name, '.') orelse return name.len;
    if (dot == 0) return name.len;
    return if (std.mem.endsWith(u8, name[0..dot], ".tar") and dot > ".tar".len) dot - ".tar".len else dot;
}

/// The first free name of the form "notes 2.md" in a folder.
pub fn freeName(io: std.Io, folder: []const u8, name: []const u8, is_folder: bool, buffer: *[max_name]u8) ![]const u8 {
    var to = try Dir.cwd().openDir(io, folder, .{});
    defer to.close(io);
    const start = endingStart(name, is_folder);
    for (2..10_000) |number| {
        var suffix_buffer: [max_name + 8]u8 = undefined;
        const suffix = std.fmt.bufPrint(&suffix_buffer, " {d}{s}", .{ number, name[start..] }) catch return error.NameTooLong;
        if (suffix.len >= max_name) return error.NameTooLong;
        // A long name loses its end, on a whole character.
        var length = @min(start, max_name - suffix.len);
        while (length < start and length > 0 and name[length] & 0xC0 == 0x80) length -= 1;
        @memcpy(buffer[0..length], name[0..length]);
        @memcpy(buffer[length..][0..suffix.len], suffix);
        const wanted = buffer[0 .. length + suffix.len];
        _ = to.statFile(io, wanted, .{ .follow_symlinks = false }) catch |err| return if (err == error.FileNotFound) wanted else err;
    }
    return error.PathAlreadyExists;
}

/// Deletes an entry with everything in it. A link goes, not what it points to.
fn remove(io: std.Io, parent: Dir, name: []const u8, depth: usize) !void {
    const stat = parent.statFile(io, name, .{ .follow_symlinks = false }) catch |err| return if (err == error.FileNotFound) {} else err;
    if (stat.kind != .directory) return parent.deleteFile(io, name);
    if (depth == max_depth) return error.TooDeep;
    // Nothing can be deleted in a folder without write permission, such as a copy of one.
    if (File.Permissions.has_executable_bit and stat.permissions.toMode() & 0o700 != 0o700) parent.setFilePermissions(io, name, .fromMode(0o700), .{}) catch {};
    var folder = try parent.openDir(io, name, .{ .iterate = true, .follow_symlinks = false });
    defer folder.close(io);
    // Some file systems skip entries when others are deleted meanwhile, so it looks again.
    for (0..16) |_| {
        var entries = folder.iterate();
        while (try entries.next(io)) |entry| try remove(io, folder, entry.name, depth + 1);
        parent.deleteDir(io, name) catch |err| if (err == error.DirNotEmpty) continue else return err;
        return;
    }
    return error.DirNotEmpty;
}

/// What a file was. Not the same after it was written, replaced or renamed.
fn mark(name: []const u8, stat: File.Stat) u64 {
    var hash: std.hash.Wyhash = .init(0);
    hash.update(name);
    for ([_]i128{ stat.inode, stat.size, stat.mtime.nanoseconds, stat.ctime.nanoseconds }) |value| hash.update(std.mem.asBytes(&value));
    return hash.final();
}

/// Waits until the disk has what was written to the file system of a folder. Without it, a
/// power cut after a move could leave neither the original nor the copy.
fn flush(folder: Dir) !void {
    if (builtin.os.tag != .linux) return;
    const linux = std.os.linux;
    switch (linux.errno(linux.syscall1(.syncfs, @bitCast(@as(isize, folder.handle))))) {
        .SUCCESS => {},
        .NOSPC => return error.NoSpaceLeft,
        .DQUOT => return error.DiskQuota,
        else => return error.InputOutput,
    }
}

/// What the tests change to meet trouble that a normal disk doesn't have.
const Trial = struct {
    /// Renames say that the target is on another file system.
    is_other_disk: bool = false,
    /// The bytes that fit before the disk is full.
    room: ?u64 = null,
    /// The copy waits after its first piece.
    holds: std.atomic.Value(bool) = .init(false),
    /// The copy of a move has its name, and the original waits before it is compared.
    holds_original: std.atomic.Value(bool) = .init(false),
    /// No file may be read again to compare it, so the marks alone have to say that nothing changed.
    has_only_marks: bool = false,
    /// How many entries of the original go before the disk fails.
    removals: ?u64 = null,
};

/// Says on the disk, before there is a hidden copy, which one it will be. While the copy runs the
/// file is locked, so that a second Files leaves it alone.
const Record = struct {
    folder: Dir,
    file: File,
    name: [@typeInfo(Number).array.len + record_ending.len]u8,

    fn begin(io: std.Io, records: []const u8, number: *const Number, target: Dir) !Record {
        var record: Record = .{ .folder = try Dir.cwd().createDirPathOpen(io, records, .{}), .file = undefined, .name = number.* ++ record_ending.* };
        errdefer record.folder.close(io);
        record.file = try record.folder.createFile(io, &record.name, .{ .exclusive = true, .lock = .exclusive, .lock_nonblocking = true });
        errdefer record.end(io, true);
        var path: [paths.max_path]u8 = undefined;
        try record.file.writeStreamingAll(io, path[0..try target.realPath(io, &path)]);
        try record.file.sync(io);
        return record;
    }

    fn end(self: *Record, io: std.Io, is_done: bool) void {
        if (is_done) self.folder.deleteFile(io, &self.name) catch {};
        self.file.close(io);
    }

    fn close(self: *Record, io: std.Io, is_done: bool) void {
        self.end(io, is_done);
        self.folder.close(io);
    }
};

/// The number in the name of a record, or null when it isn't one.
fn recordNumber(name: []const u8) ?*const Number {
    const length = @typeInfo(Number).array.len;
    if (name.len != length + record_ending.len or !std.mem.endsWith(u8, name, record_ending)) return null;
    if (std.mem.indexOfNone(u8, name[0..length], "0123456789abcdef") != null) return null;
    return name[0..length];
}

/// Deletes the hidden copy that a record names, unless it is still being made. The record goes
/// too, but it stays while its folder can't be reached, as on a card that isn't there.
fn clearLeftover(io: std.Io, records: Dir, name: []const u8) !void {
    const number = recordNumber(name) orelse return;
    const file = try records.openFile(io, name, .{ .mode = .read_write, .lock = .exclusive, .lock_nonblocking = true });
    defer file.close(io);
    var path: [paths.max_path]u8 = undefined;
    const target = path[0..try file.readPositionalAll(io, &path, 0)];
    // Empty when the crash came before it was written, and then there is no copy yet.
    if (std.fs.path.isAbsolute(target)) {
        var folder = try Dir.cwd().openDir(io, target, .{});
        defer folder.close(io);
        try remove(io, folder, part_prefix ++ number, 0);
    }
    try records.deleteFile(io, name);
}

fn clearLeftovers(io: std.Io, records_folder: []const u8) void {
    if (records_folder.len == 0) return;
    var records = Dir.cwd().openDir(io, records_folder, .{ .iterate = true }) catch return;
    defer records.close(io);
    var entries = records.iterate();
    while (entries.next(io) catch null) |entry| clearLeftover(io, records, entry.name) catch |err| std.log.info("{s} stays: {t}", .{ entry.name, err });
}

pub const Paste = struct {
    io: std.Io = undefined,
    source_folder: Path = .{},
    target_folder: Path = .{},
    records_folder: Path = .{},
    name: Name = .{},
    target_name: Name = .{},
    is_move: bool = false,
    source: ?Identity = null,
    replaces: ?Identity = null,
    chunk: [chunk_size]u8 = undefined,
    phase: std.atomic.Value(Phase) = .init(.counting),
    bytes: std.atomic.Value(u64) = .init(0),
    total_bytes: std.atomic.Value(u64) = .init(0),
    entries: std.atomic.Value(u64) = .init(0),
    total_entries: std.atomic.Value(u64) = .init(0),
    cancels: std.atomic.Value(bool) = .init(false),
    done: std.atomic.Value(bool) = .init(false),
    future: ?std.Io.Future(void) = null,
    /// Once `finished` says true: how it ended.
    result: anyerror!void = {},
    /// The entry of the source that couldn't be read, for the message.
    trouble: Name = .{},
    /// The move made a whole copy, but the original couldn't be deleted for this reason.
    /// error.Changed when the two aren't the same any more.
    original_stays: ?anyerror = null,
    /// How many entries of the original are gone. If it stays, more than none means that only a part of it does.
    removed: u64 = 0,
    /// The files of a move as they were copied: the mark of each original, and that of its copy without a name.
    copied: std.AutoHashMapUnmanaged(u64, u64) = .empty,
    /// The entries of the original that are still what was copied.
    compared: u64 = 0,
    trial: Trial = .{},

    fn look(self: *const Paste) !void {
        if (self.cancels.load(.acquire)) return error.Cancelled;
    }

    /// Keeps the name of an entry of the source that can't be read, the innermost one.
    fn blame(self: *Paste, name: []const u8, err: anyerror) anyerror {
        if (self.trouble.length == 0) self.trouble.set(name) catch {};
        return err;
    }

    /// Adds up what there is to copy.
    fn count(self: *Paste, from: Dir, name: []const u8, depth: usize) !void {
        try self.look();
        const io = self.io;
        const stat = from.statFile(io, name, .{ .follow_symlinks = false }) catch |err| return self.blame(name, err);
        _ = self.total_entries.fetchAdd(1, .monotonic);
        switch (stat.kind) {
            .file => _ = self.total_bytes.fetchAdd(stat.size, .monotonic),
            .sym_link => {},
            .directory => {
                if (depth == max_depth) return error.TooDeep;
                var folder = from.openDir(io, name, .{ .iterate = true, .follow_symlinks = false }) catch |err| return self.blame(name, err);
                defer folder.close(io);
                var inner = folder.iterate();
                while (inner.next(io) catch |err| return self.blame(name, err)) |entry| try self.count(folder, entry.name, depth + 1);
            },
            // A pipe would wait for a writer, and a device would never end.
            else => return self.blame(name, error.SpecialFile),
        }
    }

    /// Keeps that a file and its copy are the same. If either changed lately, it may still do so unseen, so they aren't kept, and
    /// are compared again.
    fn keepMarks(self: *Paste, name: []const u8, original: File.Stat, made: File.Stat, began: std.Io.Timestamp) void {
        for ([_]File.Stat{ original, made }) |stat| if (stat.mtime.nanoseconds + lately_ns > began.nanoseconds) return;
        self.copied.put(allocator, mark(name, original), mark("", made)) catch {};
    }

    /// Many file systems note the time of a rename in the file. So a copy that is a single file gets a new mark when it has its name,
    /// if nothing else about it changed.
    fn keepRenamed(self: *Paste, from: Dir, name: []const u8, to: Dir, before: File.Stat) !void {
        const original = try from.statFile(self.io, name, .{ .follow_symlinks = false });
        const kept = self.copied.getPtr(mark(name, original)) orelse return;
        var after = try to.statFile(self.io, self.target_name.slice(), .{ .follow_symlinks = false });
        const renamed = after.ctime;
        after.ctime = before.ctime;
        if (kept.* != mark("", before) or kept.* != mark("", after)) return;
        after.ctime = renamed;
        kept.* = mark("", after);
    }

    fn copyFile(self: *Paste, from: Dir, name: []const u8, to: Dir, new: []const u8) !void {
        const io = self.io;
        const began = std.Io.Clock.real.now(io);
        const source = from.openFile(io, name, .{ .allow_directory = false, .follow_symlinks = false }) catch |err| return self.blame(name, err);
        defer source.close(io);
        const stat = source.stat(io) catch |err| return self.blame(name, err);
        // Nobody else reads it before it has the permissions of the original.
        const private: File.Permissions = if (File.Permissions.has_executable_bit) .fromMode(0o600) else .default_file;
        const target = try to.createFile(io, new, .{ .exclusive = true, .permissions = private });
        defer target.close(io);
        var at: u64 = 0;
        while (true) {
            try self.look();
            const got = source.readPositionalAll(io, &self.chunk, at) catch |err| return self.blame(name, err);
            if (got == 0) break;
            if (self.trial.room) |*room| {
                if (got > room.*) return error.NoSpaceLeft;
                room.* -= got;
            }
            try target.writePositionalAll(io, self.chunk[0..got], at);
            at += got;
            _ = self.bytes.fetchAdd(got, .monotonic);
            while (self.trial.holds.load(.acquire)) {
                try self.look();
                io.sleep(.fromMilliseconds(1), .awake) catch {};
            }
        }
        const read = source.stat(io);
        // FAT keeps no permissions, and a time that can't be set is no reason to fail.
        if (File.Permissions.has_executable_bit) target.setPermissions(io, .fromMode(stat.permissions.toMode() & 0o777)) catch {};
        target.setTimestamps(io, .{ .modify_timestamp = .init(stat.mtime) }) catch {};
        if (!self.is_move or mark(name, stat) != mark(name, read catch return)) return;
        self.keepMarks(name, stat, target.stat(io) catch return, began);
    }

    fn copyFolder(self: *Paste, from: Dir, name: []const u8, to: Dir, new: []const u8, depth: usize) !void {
        const io = self.io;
        if (depth == max_depth) return error.TooDeep;
        var source = from.openDir(io, name, .{ .iterate = true, .follow_symlinks = false }) catch |err| return self.blame(name, err);
        defer source.close(io);
        const stat = source.stat(io) catch |err| return self.blame(name, err);
        try to.createDir(io, new, if (File.Permissions.has_executable_bit) .fromMode(0o700) else .default_dir);
        var target = try to.openDir(io, new, .{});
        defer target.close(io);
        var entries = source.iterate();
        while (entries.next(io) catch |err| return self.blame(name, err)) |entry| try self.copy(source, entry.name, target, entry.name, depth + 1);
        // Last, as a folder without write permission takes no entries, and each changes its time.
        if (File.Permissions.has_executable_bit) to.setFilePermissions(io, new, .fromMode(stat.permissions.toMode() & 0o777), .{}) catch {};
        to.setTimestamps(io, new, .{ .modify_timestamp = .init(stat.mtime) }) catch {};
    }

    fn copy(self: *Paste, from: Dir, name: []const u8, to: Dir, new: []const u8, depth: usize) anyerror!void {
        try self.look();
        const io = self.io;
        const stat = from.statFile(io, name, .{ .follow_symlinks = false }) catch |err| return self.blame(name, err);
        switch (stat.kind) {
            .file => try self.copyFile(from, name, to, new),
            .directory => try self.copyFolder(from, name, to, new, depth),
            .sym_link => {
                var buffer: [paths.max_path]u8 = undefined;
                const length = from.readLink(io, name, &buffer) catch |err| return self.blame(name, err);
                try to.symLink(io, buffer[0..length], new, .{});
            },
            else => return self.blame(name, error.SpecialFile),
        }
        _ = self.entries.fetchAdd(1, .monotonic);
    }

    fn randomNumber(self: *const Paste) Number {
        var random: u64 = undefined;
        self.io.random(@ptrCast(&random));
        return std.fmt.hex(random);
    }

    /// Whether a file has the same bytes as its copy.
    fn hasSameBytes(self: *Paste, from: Dir, name: []const u8, to: Dir, new: []const u8) !bool {
        if (self.trial.has_only_marks) return error.NoMark;
        const io = self.io;
        const file = try from.openFile(io, name, .{ .allow_directory = false, .follow_symlinks = false });
        defer file.close(io);
        const copied = try to.openFile(io, new, .{ .allow_directory = false, .follow_symlinks = false });
        defer copied.close(io);
        const one, const two = .{ self.chunk[0 .. chunk_size / 2], self.chunk[chunk_size / 2 ..] };
        var at: u64 = 0;
        while (true) {
            try self.look();
            const got = try file.readPositionalAll(io, one, at);
            if (got != try copied.readPositionalAll(io, two, at) or !std.mem.eql(u8, one[0..got], two[0..got])) return false;
            if (got == 0) return true;
            at += got;
        }
    }

    /// Fails with error.Changed when a file or a link and its copy aren't the same. Another program may have written either.
    fn compareEntry(self: *Paste, from: Dir, name: []const u8, stat: File.Stat, to: Dir, new: []const u8) !void {
        const io = self.io;
        switch (stat.kind) {
            .file => {
                const made = try to.statFile(io, new, .{ .follow_symlinks = false });
                if (made.kind != .file) return error.Changed;
                if (self.copied.get(mark(name, stat))) |kept| if (kept == mark("", made)) return;
                const began = std.Io.Clock.real.now(io);
                if (!try self.hasSameBytes(from, name, to, new)) return error.Changed;
                const after = .{ try from.statFile(io, name, .{ .follow_symlinks = false }), try to.statFile(io, new, .{ .follow_symlinks = false }) };
                if (mark(name, stat) != mark(name, after[0]) or mark(new, made) != mark(new, after[1])) return error.Changed;
                self.keepMarks(name, stat, made, began);
            },
            .sym_link => {
                var buffers: [2][paths.max_path]u8 = undefined;
                const length = try from.readLink(io, name, &buffers[0]);
                const copied = try to.readLink(io, new, &buffers[1]);
                if (!std.mem.eql(u8, buffers[0][0..length], buffers[1][0..copied])) return error.Changed;
            },
            else => return error.Changed,
        }
    }

    /// Compares the original with the copy before anything of it goes, and counts its entries.
    fn compare(self: *Paste, from: Dir, name: []const u8, to: Dir, new: []const u8, depth: usize) !void {
        try self.look();
        const io = self.io;
        const stat = try from.statFile(io, name, .{ .follow_symlinks = false });
        self.compared += 1;
        if (stat.kind != .directory) return self.compareEntry(from, name, stat, to, new);
        if (depth == max_depth) return error.Changed;
        var folder = try from.openDir(io, name, .{ .iterate = true, .follow_symlinks = false });
        defer folder.close(io);
        var copied = try to.openDir(io, new, .{ .follow_symlinks = false });
        defer copied.close(io);
        var entries = folder.iterate();
        while (try entries.next(io)) |entry| try self.compare(folder, entry.name, copied, entry.name, depth + 1);
    }

    /// Deletes a file, a link or an empty folder of the original.
    fn drop(self: *Paste, from: Dir, name: []const u8, is_folder: bool) !void {
        if (self.trial.removals) |most| if (self.removed >= most) return error.InputOutput;
        try if (is_folder) from.deleteDir(self.io, name) else from.deleteFile(self.io, name);
        self.removed += 1;
    }

    /// Deletes the original, entry by entry, each only if its copy is still the same. One that came
    /// meanwhile stays, and so do the folders around it.
    fn retire(self: *Paste, from: Dir, name: []const u8, to: Dir, new: []const u8, depth: usize) !void {
        const io = self.io;
        const stat = from.statFile(io, name, .{ .follow_symlinks = false }) catch |err| return if (err == error.FileNotFound) {} else err;
        if (stat.kind != .directory) {
            try self.compareEntry(from, name, stat, to, new);
            return self.drop(from, name, false);
        }
        if (depth == max_depth) return error.Changed;
        var copied = try to.openDir(io, new, .{ .follow_symlinks = false });
        defer copied.close(io);
        // With something in it, this deletes nothing, but the system looks first whether the folder itself may go. If not, as in a
        // folder without write permission, everything in it stays too.
        if (self.drop(from, name, true)) return else |err| if (err != error.DirNotEmpty) return err;
        // Nothing can be deleted in a folder without write permission. It gets its own permissions back if it stays.
        const is_closed = File.Permissions.has_executable_bit and stat.permissions.toMode() & 0o700 != 0o700;
        if (is_closed) from.setFilePermissions(io, name, .fromMode(0o700), .{}) catch {};
        errdefer if (is_closed) from.setFilePermissions(io, name, .fromMode(stat.permissions.toMode() & 0o7777), .{}) catch {};
        var folder = try from.openDir(io, name, .{ .iterate = true, .follow_symlinks = false });
        defer folder.close(io);
        // Some file systems skip entries when others are deleted meanwhile, so it looks again.
        for (0..16) |_| {
            var entries = folder.iterate();
            while (try entries.next(io)) |entry| try self.retire(folder, entry.name, copied, entry.name, depth + 1);
            self.drop(from, name, true) catch |err| if (err == error.DirNotEmpty) continue else return err;
            return;
        }
        return error.DirNotEmpty;
    }

    /// The end of a move to another disk: the original goes if it and the copy are still the same.
    fn retireOriginal(self: *Paste, from: Dir, to: Dir) !void {
        const name = self.name.slice();
        const new = self.target_name.slice();
        // The new name must be on the disk before the original goes.
        try flush(to);
        self.compared = 0;
        try self.compare(from, name, to, new, 0);
        // An entry that went from the original is still in the copy, so they differ too.
        if (self.compared != self.entries.load(.monotonic)) return error.Changed;
        try self.retire(from, name, to, new, 0);
    }

    /// Gives an entry its final name after the old one went aside, if that is what the user saw.
    fn takePlace(self: *Paste, from: Dir, name: []const u8, to: Dir, aside: []const u8, agreed: Identity) !void {
        try expectSame(agreed, try .of(self.io, to, aside));
        try renameEntry(self.io, from, name, to, self.target_name.slice());
    }

    /// Gives an entry its final name, and replaces the one that has it if the user agreed.
    fn place(self: *Paste, from: Dir, name: []const u8, to: Dir) !void {
        const io = self.io;
        const wanted = self.target_name.slice();
        const agreed = self.replaces orelse return renameEntry(io, from, name, to, wanted);
        const old = Identity.of(io, to, wanted) catch |err| switch (err) {
            error.FileNotFound => return renameEntry(io, from, name, to, wanted),
            else => return err,
        };
        try expectSame(agreed, old);
        const new = try from.statFile(io, name, .{ .follow_symlinks = false });
        // The file system does this in one step.
        if (old.kind != .directory and new.kind != .directory) return from.rename(name, to, wanted, io);
        // A folder can't be replaced by a rename, so the old entry waits beside the new one.
        const aside: []const u8 = &(aside_prefix.* ++ self.randomNumber());
        try renameEntry(io, to, wanted, to, aside);
        self.takePlace(from, name, to, aside, agreed) catch |err| {
            renameEntry(io, to, aside, to, wanted) catch |problem| std.log.info("{s} is now {s}: {t}", .{ wanted, aside, problem });
            return err;
        };
        remove(io, to, aside, 0) catch |err| std.log.info("can't delete {s}: {t}", .{ aside, err });
    }

    /// Copies the entry under a hidden name, and gives it its own once it is whole.
    fn copyWhole(self: *Paste, from: Dir, name: []const u8, to: Dir, part: []const u8) !void {
        const io = self.io;
        if (to.statFile(io, part, .{ .follow_symlinks = false })) |_| return error.PathAlreadyExists else |_| {}
        errdefer remove(io, to, part, 0) catch |err| std.log.info("can't delete {s}: {t}", .{ part, err });
        try self.copy(from, name, to, part, 0);
        self.phase.store(.finishing, .release);
        try flush(to);
        try self.look();
        const made = to.statFile(io, part, .{ .follow_symlinks = false });
        try self.place(to, part, to);
        // Without it the file is compared again.
        if (self.is_move) self.keepRenamed(from, name, to, made catch return) catch {};
    }

    fn work(self: *Paste) !void {
        const io = self.io;
        const name = self.name.slice();
        var from = try Dir.cwd().openDir(io, self.source_folder.slice(), .{});
        defer from.close(io);
        // Without .iterate, Linux gets a handle that names the folder only, and flush fails with it.
        var to = try Dir.cwd().openDir(io, self.target_folder.slice(), .{ .iterate = true });
        defer to.close(io);
        // The app has asked about a doubt before, so here it is a change.
        if (self.source) |taken| if (taken.compare(try .of(io, from, name)) != .same) return error.SourceChanged;
        if (self.is_move and !self.trial.is_other_disk) {
            if (self.place(from, name, to)) return else |err| if (err != error.CrossDevice) return err;
        }
        // Said now rather than after minutes of copying. It is looked at again in the end.
        var held: ?File = null;
        defer if (held) |file| file.close(io);
        if (self.replaces) |agreed| if (Identity.of(io, to, self.target_name.slice())) |old| {
            try expectSame(agreed, old);
            held = hold(io, to, self.target_name.slice(), old);
        } else |err| if (err != error.FileNotFound) return err;
        try self.count(from, name, 0);
        clearLeftovers(io, self.records_folder.slice());
        self.phase.store(.copying, .release);
        const number = self.randomNumber();
        const part = part_prefix.* ++ number;
        // Without a record, as on a full card, a crash leaves the copy for the user to delete.
        var record: ?Record = if (self.records_folder.length == 0) null else Record.begin(io, self.records_folder.slice(), &number, to) catch |err| blk: {
            std.log.info("no record of {s}: {t}", .{ &part, err });
            break :blk null;
        };
        defer if (record) |*kept| {
            const is_gone = if (to.statFile(io, &part, .{ .follow_symlinks = false })) |_| false else |err| err == error.FileNotFound;
            kept.close(io, is_gone);
        };
        try self.copyWhole(from, name, to, &part);
        if (!self.is_move) return;
        self.phase.store(.removing, .release);
        while (self.trial.holds_original.load(.acquire)) io.sleep(.fromMilliseconds(1), .awake) catch {};
        self.retireOriginal(from, to) catch |err| {
            self.original_stays = err;
        };
    }

    fn run(self: *Paste) void {
        defer self.done.store(true, .release);
        self.result = self.work();
        self.copied.clearAndFree(allocator);
    }

    pub fn isRunning(self: *const Paste) bool {
        return self.future != null;
    }

    pub fn progress(self: *const Paste) Progress {
        return .{
            .phase = self.phase.load(.acquire),
            .bytes = self.bytes.load(.monotonic),
            .total_bytes = self.total_bytes.load(.monotonic),
            .entries = self.entries.load(.monotonic),
            .total_entries = self.total_entries.load(.monotonic),
        };
    }

    /// Starts. It fails without room for a second task: here a large copy would stop the whole app, and nothing could cancel it.
    /// The strings are copied.
    pub fn start(self: *Paste, io: std.Io, request: Request) !void {
        std.debug.assert(self.future == null);
        self.io = io;
        try self.source_folder.set(request.source_folder);
        try self.target_folder.set(request.target_folder);
        try self.records_folder.set(request.records_folder);
        try self.name.set(request.name);
        try self.target_name.set(request.target_name);
        self.is_move = request.is_move;
        self.source = request.source;
        self.replaces = request.replaces;
        self.trouble.length = 0;
        self.original_stays = null;
        self.removed = 0;
        self.phase.store(.counting, .release);
        for ([_]*std.atomic.Value(u64){ &self.bytes, &self.total_bytes, &self.entries, &self.total_entries }) |value| value.store(0, .monotonic);
        self.cancels.store(false, .release);
        self.done.store(false, .release);
        self.future = try io.concurrent(run, .{self});
    }

    /// Asks it to stop. `finished` says when it has, and cleaned up.
    pub fn cancel(self: *Paste) void {
        self.cancels.store(true, .release);
    }

    fn end(self: *Paste) void {
        self.future.?.await(self.io);
        self.future = null;
    }

    /// True once, when it has ended.
    pub fn finished(self: *Paste) bool {
        if (self.future == null or !self.done.load(.acquire)) return false;
        self.end();
        return true;
    }

    /// Cancels it and waits until it has cleaned up, before the app ends.
    pub fn close(self: *Paste) void {
        if (self.future == null) return;
        self.cancel();
        self.end();
    }
};

// Too large for the stack.
var test_paste: Paste = .{};

/// A temporary folder with the folders "from" and "to", for a paste between them.
const Trying = struct {
    directory: std.testing.TmpDir,
    from: Path = .{},
    to: Path = .{},
    /// Outside of both.
    records: Path = .{},

    fn init(self: *Trying) !void {
        const io = std.testing.io;
        self.* = .{ .directory = std.testing.tmpDir(.{}) };
        for ([_][]const u8{ "from", "to" }, [_]*Path{ &self.from, &self.to }) |name, path| {
            try self.directory.dir.createDir(io, name, .default_dir);
            path.length = try self.directory.dir.realPathFile(io, name, &path.bytes);
        }
        self.records.length = try self.directory.dir.realPathFile(io, ".", &self.records.bytes);
        self.records.length = paths.join(&self.records.bytes, self.records.length, "records").?;
        test_paste = .{};
    }

    fn write(self: *Trying, path: []const u8, data: []const u8) !void {
        try self.directory.dir.writeFile(std.testing.io, .{ .sub_path = path, .data = data });
    }

    /// Pastes an entry of "from" into "to", and waits for the end.
    fn paste(self: *Trying, name: []const u8, options: struct { is_move: bool = false, replaces: bool = false }) !void {
        var buffer: [max_name + 3]u8 = undefined;
        try test_paste.start(std.testing.io, .{
            .source_folder = self.from.slice(),
            .target_folder = self.to.slice(),
            .name = name,
            .target_name = name,
            .is_move = options.is_move,
            .replaces = if (options.replaces) try .of(std.testing.io, self.directory.dir, try std.fmt.bufPrint(&buffer, "to/{s}", .{name})) else null,
            .records_folder = self.records.slice(),
        });
        while (!test_paste.finished()) std.testing.io.sleep(.fromMilliseconds(1), .awake) catch {};
        return test_paste.result;
    }

    fn expectFile(self: *Trying, path: []const u8, data: []const u8) !void {
        var buffer: [256]u8 = undefined;
        try std.testing.expectEqualStrings(data, try self.directory.dir.readFile(std.testing.io, path, &buffer));
    }

    /// A folder has these entries and no others, such as a copy that isn't whole.
    fn expectOnly(self: *Trying, path: []const u8, names: []const []const u8) !void {
        const io = std.testing.io;
        var folder = try self.directory.dir.openDir(io, path, .{ .iterate = true });
        defer folder.close(io);
        var entries = folder.iterate();
        var count: usize = 0;
        while (try entries.next(io)) |entry| : (count += 1) {
            for (names) |name| {
                if (std.mem.eql(u8, name, entry.name)) break;
            } else {
                std.debug.print("{s} is in {s}\n", .{ entry.name, path });
                return error.TestUnexpectedResult;
            }
        }
        try std.testing.expectEqual(names.len, count);
    }

    fn deinit(self: *Trying) void {
        test_paste.close();
        remove(std.testing.io, self.directory.dir, "from", 0) catch {};
        remove(std.testing.io, self.directory.dir, "to", 0) catch {};
        self.directory.cleanup();
    }
};

/// A folder with a file, a file in a folder without write permission, an empty folder and a link.
fn makeTrip(trying: *Trying) !void {
    const io = std.testing.io;
    const dir = trying.directory.dir;
    try dir.createDirPath(io, "from/trip/day");
    try dir.createDirPath(io, "from/trip/empty");
    try trying.write("from/trip/plan.md", "the plan");
    try trying.write("from/trip/day/one.txt", "one");
    try dir.symLink(io, "plan.md", "from/trip/link", .{});
    try dir.setFilePermissions(io, "from/trip/day", .fromMode(0o555), .{});
}

fn expectTrip(trying: *Trying, folder: []const u8) !void {
    var buffer: [128]u8 = undefined;
    var link: [64]u8 = undefined;
    const io = std.testing.io;
    try trying.expectOnly(try std.fmt.bufPrint(&buffer, "{s}/trip", .{folder}), &.{ "day", "empty", "plan.md", "link" });
    try trying.expectFile(try std.fmt.bufPrint(&buffer, "{s}/trip/plan.md", .{folder}), "the plan");
    try trying.expectFile(try std.fmt.bufPrint(&buffer, "{s}/trip/day/one.txt", .{folder}), "one");
    const length = try trying.directory.dir.readLink(io, try std.fmt.bufPrint(&buffer, "{s}/trip/link", .{folder}), &link);
    try std.testing.expectEqualStrings("plan.md", link[0..length]);
    const day = try trying.directory.dir.statFile(io, try std.fmt.bufPrint(&buffer, "{s}/trip/day", .{folder}), .{});
    try std.testing.expectEqual(0o555, day.permissions.toMode() & 0o777);
}

test "without room for a second task nothing is copied or moved, and the next try works" {
    var trying: Trying = undefined;
    try trying.init();
    defer trying.deinit();
    try trying.write("from/a", "new");
    var threaded: std.Io.Threaded = .init(std.testing.allocator, .{ .concurrent_limit = .limited(0) });
    defer threaded.deinit();
    for ([_]bool{ false, true }) |is_move| {
        try std.testing.expectError(error.ConcurrencyUnavailable, test_paste.start(threaded.io(), .{ .source_folder = trying.from.slice(), .target_folder = trying.to.slice(), .name = "a", .target_name = "a", .is_move = is_move }));
        try std.testing.expect(!test_paste.isRunning() and !test_paste.finished());
        try trying.expectOnly("to", &.{});
        try trying.expectFile("from/a", "new");
    }
    try trying.paste("a", .{ .is_move = true });
    try trying.expectFile("to/a", "new");
}

test "a file is copied with its permissions and its time" {
    if (builtin.os.tag == .windows) return error.SkipZigTest;
    const io = std.testing.io;
    var trying: Trying = undefined;
    try trying.init();
    defer trying.deinit();
    try trying.write("from/run.sh", "echo hi");
    try trying.directory.dir.setFilePermissions(io, "from/run.sh", .fromMode(0o750), .{});
    try trying.directory.dir.setTimestamps(io, "from/run.sh", .{ .modify_timestamp = .{ .new = .fromNanoseconds(1_700_000_000 * std.time.ns_per_s) } });
    try trying.paste("run.sh", .{});
    try trying.expectFile("from/run.sh", "echo hi");
    try trying.expectFile("to/run.sh", "echo hi");
    try trying.expectOnly("to", &.{"run.sh"});
    const stat = try trying.directory.dir.statFile(io, "to/run.sh", .{});
    try std.testing.expectEqual(0o750, stat.permissions.toMode() & 0o777);
    try std.testing.expectEqual(1_700_000_000, stat.mtime.toSeconds());
    const progress = test_paste.progress();
    try std.testing.expectEqual(Progress{ .phase = .finishing, .bytes = 7, .total_bytes = 7, .entries = 1, .total_entries = 1 }, progress);
}

test "a folder is copied and moved whole, also to another file system" {
    if (builtin.os.tag == .windows) return error.SkipZigTest;
    for ([_]struct { is_move: bool, is_other_disk: bool }{
        .{ .is_move = false, .is_other_disk = false },
        .{ .is_move = true, .is_other_disk = false },
        .{ .is_move = true, .is_other_disk = true },
    }) |case| {
        var trying: Trying = undefined;
        try trying.init();
        defer trying.deinit();
        try makeTrip(&trying);
        test_paste.trial.is_other_disk = case.is_other_disk;
        try trying.paste("trip", .{ .is_move = case.is_move });
        try expectTrip(&trying, "to");
        try trying.expectOnly("to", &.{"trip"});
        if (case.is_move) try trying.expectOnly("from", &.{}) else try expectTrip(&trying, "from");
        try std.testing.expectEqual(null, test_paste.original_stays);
    }
}

test "a taken name is never replaced unless the user agreed, and then the old entry goes last" {
    if (builtin.os.tag == .windows) return error.SkipZigTest;
    for ([_]bool{ false, true }) |is_move| {
        var trying: Trying = undefined;
        try trying.init();
        defer trying.deinit();
        try trying.write("from/a", "new");
        try trying.write("to/a", "old");
        try std.testing.expectError(error.PathAlreadyExists, trying.paste("a", .{ .is_move = is_move }));
        try trying.expectFile("to/a", "old");
        try trying.expectFile("from/a", "new");
        try trying.expectOnly("to", &.{"a"});
        try trying.paste("a", .{ .is_move = is_move, .replaces = true });
        try trying.expectFile("to/a", "new");
        // A folder in place of a folder, whole: what the old one held is gone.
        try makeTrip(&trying);
        try trying.directory.dir.createDirPath(std.testing.io, "to/trip/old");
        try trying.paste("trip", .{ .is_move = is_move, .replaces = true });
        try expectTrip(&trying, "to");
        try trying.expectOnly("to", &.{ "a", "trip" });
    }
}

test "only what had the name when the user agreed is replaced" {
    if (builtin.os.tag == .windows) return error.SkipZigTest;
    const io = std.testing.io;
    for ([_]bool{ false, true }) |is_other_disk| {
        var trying: Trying = undefined;
        try trying.init();
        defer trying.deinit();
        test_paste.trial.is_other_disk = is_other_disk;
        try trying.write("from/a", "new");
        try trying.write("to/a", "old");
        const seen: Identity = try .of(io, trying.directory.dir, "to/a");
        const request: Request = .{ .source_folder = trying.from.slice(), .target_folder = trying.to.slice(), .name = "a", .target_name = "a", .is_move = true, .replaces = seen };
        // The file moves away, and a folder takes its name.
        try trying.directory.dir.rename("to/a", trying.directory.dir, "to/b", io);
        try trying.directory.dir.createDir(io, "to/a", .default_dir);
        try trying.write("to/a/personal.md", "mine");
        try test_paste.start(io, request);
        while (!test_paste.finished()) io.sleep(.fromMilliseconds(1), .awake) catch {};
        try std.testing.expectError(error.Changed, test_paste.result);
        try trying.expectFile("to/a/personal.md", "mine");
        try trying.expectFile("from/a", "new");
        try trying.expectOnly("to", &.{ "a", "b" });
        // Nothing has the name now, so nothing is lost.
        try trying.directory.dir.deleteTree(io, "to/a");
        try test_paste.start(io, request);
        while (!test_paste.finished()) io.sleep(.fromMilliseconds(1), .awake) catch {};
        try test_paste.result;
        try trying.expectFile("to/a", "new");
    }
}

test "an entry that takes the name while a copy runs isn't replaced" {
    if (builtin.os.tag == .windows) return error.SkipZigTest;
    const io = std.testing.io;
    var trying: Trying = undefined;
    try trying.init();
    defer trying.deinit();
    try trying.write("from/a", "new");
    try trying.write("to/a", "old");
    const seen: Identity = try .of(io, trying.directory.dir, "to/a");
    test_paste.trial.holds.store(true, .release);
    try test_paste.start(io, .{ .source_folder = trying.from.slice(), .target_folder = trying.to.slice(), .name = "a", .target_name = "a", .replaces = seen });
    while (test_paste.progress().bytes == 0) io.sleep(.fromMilliseconds(1), .awake) catch {};
    try trying.write("to/saved", "saved meanwhile");
    try trying.directory.dir.rename("to/saved", trying.directory.dir, "to/a", io);
    test_paste.trial.holds.store(false, .release);
    while (!test_paste.finished()) io.sleep(.fromMilliseconds(1), .awake) catch {};
    try std.testing.expectError(error.Changed, test_paste.result);
    try trying.expectFile("to/a", "saved meanwhile");
    try trying.expectOnly("to", &.{"a"});
}

/// A folder with two files, one of them in a folder, and a link.
fn makeNotes(trying: *Trying) !void {
    try trying.directory.dir.createDirPath(std.testing.io, "from/notes/more");
    try trying.write("from/notes/one", "abc");
    try trying.write("from/notes/more/two", "def");
    try trying.directory.dir.symLink(std.testing.io, "one", "from/notes/link", .{});
}

test "a move to another disk keeps files that were saved while it copied" {
    if (builtin.os.tag == .windows) return error.SkipZigTest;
    const io = std.testing.io;
    const files = [_][]const u8{ "from/notes/one", "from/notes/more/two" };
    const old: Dir.SetTimestampsOptions = .{ .modify_timestamp = .{ .new = .fromNanoseconds(1_700_000_000 * std.time.ns_per_s) } };
    // Files that changed lately are compared, and the others are known by their marks.
    for ([_]bool{ false, true }) |is_old| for ([_]enum { nothing, renamed_over, written, written_with_old_time }{ .nothing, .renamed_over, .written, .written_with_old_time }) |change| {
        var trying: Trying = undefined;
        try trying.init();
        defer trying.deinit();
        const dir = trying.directory.dir;
        try makeNotes(&trying);
        if (is_old) for (files) |path| try dir.setTimestamps(io, path, old);
        test_paste.trial.is_other_disk = true;
        test_paste.trial.holds.store(true, .release);
        try test_paste.start(io, .{ .source_folder = trying.from.slice(), .target_folder = trying.to.slice(), .name = "notes", .target_name = "notes", .is_move = true });
        // The first file has been read now, and the other hasn't.
        while (test_paste.progress().bytes == 0) io.sleep(.fromMilliseconds(1), .awake) catch {};
        for (files) |path| switch (change) {
            .nothing => {},
            .renamed_over => {
                try trying.write("xyz", "xyz");
                try dir.rename("xyz", dir, path, io);
            },
            .written, .written_with_old_time => {
                try trying.write(path, "xyz");
                if (change == .written_with_old_time) try dir.setTimestamps(io, path, old);
            },
        };
        test_paste.trial.holds.store(false, .release);
        while (!test_paste.finished()) io.sleep(.fromMilliseconds(1), .awake) catch {};
        try test_paste.result;
        try trying.expectOnly("to/notes", &.{ "one", "more", "link" });
        if (change == .nothing) {
            try std.testing.expectEqual(null, test_paste.original_stays);
            try trying.expectOnly("from", &.{});
            continue;
        }
        try std.testing.expectEqual(error.Changed, test_paste.original_stays.?);
        try trying.expectOnly("from/notes", &.{ "one", "more", "link" });
        for (files) |path| try trying.expectFile(path, "xyz");
    };
}

/// What another program does to a file that is there.
const Meddling = enum {
    nothing,
    renamed_over,
    written,
    written_with_old_time,
    deleted,

    const old: Dir.SetTimestampsOptions = .{ .modify_timestamp = .{ .new = .fromNanoseconds(1_700_000_000 * std.time.ns_per_s) } };

    fn act(self: Meddling, trying: *Trying, path: []const u8) !void {
        const dir = trying.directory.dir;
        switch (self) {
            .nothing => {},
            .renamed_over => {
                try trying.write("xyz", "xyz");
                try dir.rename("xyz", dir, path, std.testing.io);
            },
            .written, .written_with_old_time => {
                // Linux counts the times of a file in steps of some milliseconds, and here only the last of them tells.
                try std.testing.io.sleep(.fromMilliseconds(20), .awake);
                try trying.write(path, "xyz");
                if (self == .written_with_old_time) try dir.setTimestamps(std.testing.io, path, old);
            },
            .deleted => try dir.deleteFile(std.testing.io, path),
        }
    }
};

test "a move to another disk keeps the original when its copy was changed before the original goes" {
    if (builtin.os.tag == .windows) return error.SkipZigTest;
    const io = std.testing.io;
    // One file alone gets its name by a rename of its own, and one in a folder doesn't.
    for ([_][]const u8{ "notes/more/two", "alone" }) |path| for ([_]bool{ false, true }) |is_old| for (std.enums.values(Meddling)) |meddling| {
        errdefer std.debug.print("{s}, old {}, {t}\n", .{ path, is_old, meddling });
        var trying: Trying = undefined;
        try trying.init();
        defer trying.deinit();
        const dir = trying.directory.dir;
        try makeNotes(&trying);
        try trying.write("from/alone", "def");
        var buffers: [2][32]u8 = undefined;
        const source = try std.fmt.bufPrint(&buffers[0], "from/{s}", .{path});
        const target = try std.fmt.bufPrint(&buffers[1], "to/{s}", .{path});
        if (is_old) for ([_][]const u8{ "from/notes/one", "from/notes/more/two", "from/alone" }) |file| try dir.setTimestamps(io, file, Meddling.old);
        const name = path[0 .. std.mem.indexOfScalar(u8, path, '/') orelse path.len];
        test_paste.trial.is_other_disk = true;
        // Files that are old and unchanged aren't read twice.
        test_paste.trial.has_only_marks = is_old and meddling == .nothing;
        test_paste.trial.holds_original.store(true, .release);
        try test_paste.start(io, .{ .source_folder = trying.from.slice(), .target_folder = trying.to.slice(), .name = name, .target_name = name, .is_move = true });
        while (test_paste.progress().phase != .removing and !test_paste.done.load(.acquire)) io.sleep(.fromMilliseconds(1), .awake) catch {};
        try meddling.act(&trying, target);
        test_paste.trial.holds_original.store(false, .release);
        while (!test_paste.finished()) io.sleep(.fromMilliseconds(1), .awake) catch {};
        try test_paste.result;
        if (meddling == .nothing) {
            try std.testing.expectEqual(null, test_paste.original_stays);
            try std.testing.expectError(error.FileNotFound, dir.statFile(io, source, .{}));
            try trying.expectFile(target, "def");
            continue;
        }
        try std.testing.expect(test_paste.original_stays != null);
        // The whole folder stays, not only the one file.
        try trying.expectOnly("from/notes", &.{ "one", "more", "link" });
        try trying.expectFile(source, "def");
        if (meddling != .deleted) try trying.expectFile(target, "xyz");
    };
}

test "each file is looked at again right before it goes, and so is its copy" {
    if (builtin.os.tag == .windows) return error.SkipZigTest;
    const io = std.testing.io;
    for ([_]bool{ false, true }) |is_old| for ([_][]const u8{ "from", "to" }) |side| for (std.enums.values(Meddling)) |meddling| {
        if (meddling == .deleted and std.mem.eql(u8, side, "from")) continue;
        errdefer std.debug.print("old {}, {s}, {t}\n", .{ is_old, side, meddling });
        var trying: Trying = undefined;
        try trying.init();
        defer trying.deinit();
        defer test_paste.copied.clearAndFree(allocator);
        const dir = trying.directory.dir;
        try trying.write("from/alone", "def");
        if (is_old) try dir.setTimestamps(io, "from/alone", Meddling.old);
        try trying.paste("alone", .{});
        var from = try dir.openDir(io, "from", .{});
        defer from.close(io);
        var to = try dir.openDir(io, "to", .{});
        defer to.close(io);
        try test_paste.compare(from, "alone", to, "alone", 0);
        try std.testing.expectEqual(is_old, test_paste.copied.count() == 1);
        var buffer: [16]u8 = undefined;
        try meddling.act(&trying, try std.fmt.bufPrint(&buffer, "{s}/alone", .{side}));
        const gone = test_paste.retire(from, "alone", to, "alone", 0);
        if (meddling == .nothing) {
            try gone;
            try trying.expectOnly("from", &.{});
            continue;
        }
        try std.testing.expect(std.meta.isError(gone));
        try trying.expectFile("from/alone", if (std.mem.eql(u8, side, "from")) "xyz" else "def");
    };
}

test "the original stays whole when its list changed after it was copied" {
    if (builtin.os.tag == .windows) return error.SkipZigTest;
    const io = std.testing.io;
    for ([_]enum { file_came, folder_came, file_went, link_changed, folder_is_file }{ .file_came, .folder_came, .file_went, .link_changed, .folder_is_file }) |change| {
        var trying: Trying = undefined;
        try trying.init();
        defer trying.deinit();
        const dir = trying.directory.dir;
        try makeNotes(&trying);
        try trying.paste("notes", .{});
        switch (change) {
            .file_came => try trying.write("from/notes/more/three", "new"),
            .folder_came => try dir.createDir(io, "from/notes/more/three", .default_dir),
            .file_went => try dir.deleteFile(io, "from/notes/more/two"),
            .link_changed => {
                try dir.deleteFile(io, "from/notes/link");
                try dir.symLink(io, "two", "from/notes/link", .{});
            },
            .folder_is_file => {
                try dir.deleteTree(io, "from/notes/more");
                try trying.write("from/notes/more", "a file");
            },
        }
        var from = try dir.openDir(io, "from", .{});
        defer from.close(io);
        var to = try dir.openDir(io, "to", .{ .iterate = true });
        defer to.close(io);
        try std.testing.expect(std.meta.isError(test_paste.retireOriginal(from, to)));
        try trying.expectOnly("from/notes", &.{ "one", "more", "link" });
        try trying.expectFile("from/notes/one", "abc");
        // What comes at the last moment, when the rest goes already, stays too.
        test_paste.retire(from, "notes", to, "notes", 0) catch {};
        switch (change) {
            .file_came => try trying.expectFile("from/notes/more/three", "new"),
            .folder_came => _ = try dir.statFile(io, "from/notes/more/three", .{}),
            .link_changed => _ = try dir.statFile(io, "from/notes/link", .{ .follow_symlinks = false }),
            .folder_is_file => try trying.expectFile("from/notes/more", "a file"),
            .file_went => {},
        }
    }
}

test "a full disk leaves the original, the old entry and nothing else" {
    if (builtin.os.tag == .windows) return error.SkipZigTest;
    for ([_]bool{ false, true }) |is_move| {
        var trying: Trying = undefined;
        try trying.init();
        defer trying.deinit();
        try makeTrip(&trying);
        try trying.directory.dir.createDir(std.testing.io, "to/trip", .default_dir);
        test_paste.trial = .{ .is_other_disk = true, .room = 5 };
        try std.testing.expectError(error.NoSpaceLeft, trying.paste("trip", .{ .is_move = is_move, .replaces = true }));
        try expectTrip(&trying, "from");
        try trying.expectOnly("to", &.{"trip"});
        try trying.expectOnly("to/trip", &.{});
    }
}

test "a cancelled copy shows its progress until then, and leaves nothing" {
    if (builtin.os.tag == .windows) return error.SkipZigTest;
    const io = std.testing.io;
    var trying: Trying = undefined;
    try trying.init();
    defer trying.deinit();
    const film = try trying.directory.dir.createFile(io, "from/film", .{});
    try film.setLength(io, 10 * chunk_size);
    film.close(io);
    test_paste.trial.holds.store(true, .release);
    try test_paste.start(io, .{ .source_folder = trying.from.slice(), .target_folder = trying.to.slice(), .name = "film", .target_name = "film" });
    while (test_paste.progress().bytes == 0) io.sleep(.fromMilliseconds(1), .awake) catch {};
    try std.testing.expect(!test_paste.finished());
    try std.testing.expectEqual(Progress{ .phase = .copying, .bytes = chunk_size, .total_bytes = 10 * chunk_size, .entries = 0, .total_entries = 1 }, test_paste.progress());
    // The final name isn't there while the copy grows.
    try std.testing.expectError(error.FileNotFound, trying.directory.dir.statFile(io, "to/film", .{}));
    test_paste.cancel();
    while (!test_paste.finished()) io.sleep(.fromMilliseconds(1), .awake) catch {};
    try std.testing.expectError(error.Cancelled, test_paste.result);
    try trying.expectOnly("to", &.{});
    try trying.expectOnly("from", &.{"film"});
}

/// Whether permissions count here: they don't for root, as in a container.
fn permissionsCount(trying: *Trying) bool {
    const io = std.testing.io;
    const file = trying.directory.dir.createFile(io, "closed", .{ .permissions = .fromMode(0) }) catch return false;
    file.close(io);
    const opened = trying.directory.dir.openFile(io, "closed", .{}) catch return true;
    opened.close(io);
    return false;
}

test "a missing right stops the paste, names the file and leaves nothing half done" {
    if (builtin.os.tag == .windows) return error.SkipZigTest;
    const io = std.testing.io;
    var trying: Trying = undefined;
    try trying.init();
    defer trying.deinit();
    if (!permissionsCount(&trying)) return error.SkipZigTest;
    try makeTrip(&trying);
    try trying.directory.dir.setFilePermissions(io, "from/trip/plan.md", .fromMode(0), .{});
    try std.testing.expectError(error.AccessDenied, trying.paste("trip", .{}));
    try std.testing.expectEqualStrings("plan.md", test_paste.trouble.slice());
    try trying.expectOnly("to", &.{});
    // Into a folder that takes nothing: no file is to blame.
    try trying.directory.dir.setFilePermissions(io, "from/trip/plan.md", .fromMode(0o644), .{});
    try trying.directory.dir.setFilePermissions(io, "to", .fromMode(0o555), .{});
    try std.testing.expectError(error.AccessDenied, trying.paste("trip", .{}));
    try std.testing.expectEqualStrings("", test_paste.trouble.slice());
    try trying.directory.dir.setFilePermissions(io, "to", .fromMode(0o755), .{});
}

test "a folder that may not go from its own folder stays whole, with its permissions" {
    if (builtin.os.tag == .windows) return error.SkipZigTest;
    const io = std.testing.io;
    for ([_]std.posix.mode_t{ 0o755, 0o555 }) |mode| for ([_]std.posix.mode_t{ 0o555, 0o755 }) |around| {
        errdefer std.debug.print("{o} in {o}\n", .{ mode, around });
        var trying: Trying = undefined;
        try trying.init();
        defer trying.deinit();
        if (!permissionsCount(&trying)) return error.SkipZigTest;
        const dir = trying.directory.dir;
        try makeTrip(&trying);
        try dir.setFilePermissions(io, "from/trip", .fromMode(mode), .{});
        try dir.setFilePermissions(io, "from", .fromMode(around), .{});
        test_paste.trial.is_other_disk = true;
        try trying.paste("trip", .{ .is_move = true });
        try dir.setFilePermissions(io, "from", .fromMode(0o755), .{});
        try expectTrip(&trying, "to");
        try std.testing.expectEqual(mode, (try dir.statFile(io, "to/trip", .{})).permissions.toMode() & 0o777);
        if (around == 0o755) {
            try std.testing.expectEqual(null, test_paste.original_stays);
            try trying.expectOnly("from", &.{});
            continue;
        }
        try std.testing.expectEqual(error.AccessDenied, test_paste.original_stays.?);
        try std.testing.expectEqual(0, test_paste.removed);
        try expectTrip(&trying, "from");
        try std.testing.expectEqual(mode, (try dir.statFile(io, "from/trip", .{})).permissions.toMode() & 0o777);
    };
}

test "a removal that fails halfway says so, and what stays keeps its permissions" {
    if (builtin.os.tag == .windows) return error.SkipZigTest;
    const io = std.testing.io;
    // The trip has six entries with itself.
    for (0..7) |removals| {
        errdefer std.debug.print("after {d}\n", .{removals});
        var trying: Trying = undefined;
        try trying.init();
        defer trying.deinit();
        const dir = trying.directory.dir;
        try makeTrip(&trying);
        try dir.setFilePermissions(io, "from/trip", .fromMode(0o555), .{});
        test_paste.trial.is_other_disk = true;
        test_paste.trial.removals = removals;
        try trying.paste("trip", .{ .is_move = true });
        try expectTrip(&trying, "to");
        try std.testing.expectEqual(removals, test_paste.removed);
        if (removals == 6) {
            try std.testing.expectEqual(null, test_paste.original_stays);
            try trying.expectOnly("from", &.{});
            continue;
        }
        try std.testing.expectEqual(error.InputOutput, test_paste.original_stays.?);
        for ([_][]const u8{ "from/trip", "from/trip/day" }) |path| {
            const stat = dir.statFile(io, path, .{}) catch |err| if (err == error.FileNotFound and !std.mem.eql(u8, path, "from/trip")) continue else return err;
            try std.testing.expectEqual(0o555, stat.permissions.toMode() & 0o777);
        }
        if (removals == 0) try expectTrip(&trying, "from");
    }
}

test "a pipe is refused rather than waited for" {
    if (builtin.os.tag == .windows) return error.SkipZigTest;
    const io = std.testing.io;
    var trying: Trying = undefined;
    try trying.init();
    defer trying.deinit();
    var path_buffer: [paths.max_path + 8]u8 = undefined;
    const path = try std.fmt.bufPrint(&path_buffer, "{s}/pipe", .{trying.from.slice()});
    var child = std.process.spawn(io, .{ .argv = &.{ "mkfifo", path } }) catch return error.SkipZigTest;
    _ = try child.wait(io);
    try std.testing.expectError(error.SpecialFile, trying.paste("pipe", .{}));
    try std.testing.expectEqualStrings("pipe", test_paste.trouble.slice());
    try trying.expectOnly("to", &.{});
}

test "a folder doesn't go into itself, and a folder that holds the entry can't be replaced by it" {
    if (builtin.os.tag == .windows) return error.SkipZigTest;
    const io = std.testing.io;
    var trying: Trying = undefined;
    try trying.init();
    defer trying.deinit();
    const dir = trying.directory.dir;
    try dir.createDirPath(io, "from/a/b/a");
    try dir.createDirPath(io, "from/ab");
    try dir.symLink(io, "a/b", "from/link", .{ .is_directory = true });
    var buffer: [paths.max_path]u8 = undefined;
    const from = trying.from.slice();
    const Case = struct { folder: []const u8, name: []const u8, target: []const u8, expected: anyerror!Conflict };
    for ([_]Case{
        .{ .folder = "from", .name = "a", .target = "from/a", .expected = error.IntoItself },
        .{ .folder = "from", .name = "a", .target = "from/a/b", .expected = error.IntoItself },
        // Through a link it is the same folder.
        .{ .folder = "from", .name = "a", .target = "from/link", .expected = error.IntoItself },
        // Only the start of the name is the same.
        .{ .folder = "from", .name = "a", .target = "from/ab", .expected = .none },
        .{ .folder = "from", .name = "a", .target = "from", .expected = .itself },
        .{ .folder = "from/a/b", .name = "a", .target = "from", .expected = .around },
        .{ .folder = "from/a/b", .name = "a", .target = "to", .expected = .none },
        // A link to the folder is only a link.
        .{ .folder = "from", .name = "link", .target = "from/a/b", .expected = .none },
        .{ .folder = "from", .name = "gone", .target = "to", .expected = error.FileNotFound },
    }) |case| {
        var target_buffer: [paths.max_path]u8 = undefined;
        const folder = buffer[0..try dir.realPathFile(io, case.folder, &buffer)];
        const target = target_buffer[0..try dir.realPathFile(io, case.target, &target_buffer)];
        try std.testing.expectEqual(case.expected, check(io, folder, case.name, target));
    }
    try trying.write("to/ab", "a file");
    try std.testing.expectEqual(Conflict.taken, try check(io, from, "ab", trying.to.slice()));
    try dir.createDir(io, "to/a", .default_dir);
    try std.testing.expectEqual(Conflict.taken_by_folder, try check(io, from, "a", trying.to.slice()));
}

test "a free name keeps the ending" {
    if (builtin.os.tag == .windows) return error.SkipZigTest;
    var trying: Trying = undefined;
    try trying.init();
    defer trying.deinit();
    try trying.write("to/notes 2.md", "");
    var buffer: [max_name]u8 = undefined;
    const io = std.testing.io;
    const to = trying.to.slice();
    try std.testing.expectEqualStrings("notes 3.md", try freeName(io, to, "notes.md", false, &buffer));
    try std.testing.expectEqualStrings("songs 2.tar.gz", try freeName(io, to, "songs.tar.gz", false, &buffer));
    try std.testing.expectEqualStrings(".profile 2", try freeName(io, to, ".profile", false, &buffer));
    try std.testing.expectEqualStrings("site.org 2", try freeName(io, to, "site.org", true, &buffer));
    // A name as long as Linux allows loses its end, on a whole character.
    const character: [3]u8 = "\u{4f60}".*;
    const characters: [84][3]u8 = @splat(character);
    const shorter = try freeName(io, to, std.mem.asBytes(&characters) ++ ".md", false, &buffer);
    try std.testing.expect(shorter.len <= max_name and std.mem.endsWith(u8, shorter, "\u{4f60} 2.md"));
}

test "a paste keeps every hidden entry that it has no record of" {
    if (builtin.os.tag == .windows) return error.SkipZigTest;
    var trying: Trying = undefined;
    try trying.init();
    defer trying.deinit();
    const number = "0123456789abcdef";
    try trying.directory.dir.createDirPath(std.testing.io, "to/" ++ part_prefix ++ "archive/day");
    try trying.write("to/" ++ part_prefix ++ "archive/day/film", "mine");
    try trying.write("to/" ++ part_prefix ++ number, "mine too");
    try trying.write("to/" ++ aside_prefix ++ number, "old");
    try trying.write("from/a", "a");
    try trying.write("from/b", "b");
    for ([_][]const u8{ "a", "b" }) |name| try trying.paste(name, .{});
    try trying.expectOnly("to", &.{ "a", "b", part_prefix ++ "archive", part_prefix ++ number, aside_prefix ++ number });
    try trying.expectFile("to/" ++ part_prefix ++ "archive/day/film", "mine");
    try trying.expectFile("to/" ++ part_prefix ++ number, "mine too");
    try trying.expectOnly("records", &.{});
}

test "a paste deletes what a crash left of a copy, in whatever folder it is" {
    if (builtin.os.tag == .windows) return error.SkipZigTest;
    const io = std.testing.io;
    var trying: Trying = undefined;
    try trying.init();
    defer trying.deinit();
    const dir = trying.directory.dir;
    const left, const running, const unreachable_, const early = .{ "00000000000000aa", "00000000000000bb", "00000000000000cc", "00000000000000dd" };
    // The crash: a record and a copy that isn't whole, in another folder than the next paste.
    try dir.createDirPath(io, "from/" ++ part_prefix ++ left ++ "/day");
    try dir.createDirPath(io, "records");
    try trying.write("records/" ++ left ++ record_ending, trying.from.slice());
    try trying.write("records/" ++ early ++ record_ending, "");
    // A record of a folder that isn't there now, and files that are no records.
    try trying.write("records/" ++ unreachable_ ++ record_ending, "/no/such/folder");
    try trying.write("records/notes" ++ record_ending, trying.from.slice());
    // A second Files makes a copy at the same time.
    var other = try Dir.cwd().openDir(io, trying.from.slice(), .{});
    defer other.close(io);
    try trying.write("from/" ++ part_prefix ++ running, "half");
    var record: Record = try .begin(io, trying.records.slice(), running, other);
    try trying.write("from/a", "a");
    try trying.paste("a", .{});
    try trying.expectOnly("to", &.{"a"});
    try trying.expectOnly("from", &.{ "a", part_prefix ++ running });
    try trying.expectOnly("records", &.{ running ++ record_ending, unreachable_ ++ record_ending, "notes" ++ record_ending });
    // It crashes too.
    record.close(io, false);
    try trying.paste("a", .{ .replaces = true });
    try trying.expectOnly("from", &.{"a"});
    try trying.expectOnly("records", &.{ unreachable_ ++ record_ending, "notes" ++ record_ending });
}

test "a copy has its record from before it starts until it is whole or gone" {
    if (builtin.os.tag == .windows) return error.SkipZigTest;
    const io = std.testing.io;
    var trying: Trying = undefined;
    try trying.init();
    defer trying.deinit();
    const film = try trying.directory.dir.createFile(io, "from/film", .{});
    try film.setLength(io, 10 * chunk_size);
    film.close(io);
    for ([_]bool{ true, false }) |cancels| {
        test_paste.trial.holds.store(true, .release);
        try test_paste.start(io, .{ .source_folder = trying.from.slice(), .target_folder = trying.to.slice(), .name = "film", .target_name = "film", .records_folder = trying.records.slice() });
        while (test_paste.progress().bytes == 0) io.sleep(.fromMilliseconds(1), .awake) catch {};
        var records = try Dir.cwd().openDir(io, trying.records.slice(), .{ .iterate = true });
        defer records.close(io);
        var entries = records.iterate();
        const entry = (try entries.next(io)).?;
        var buffer: [64]u8 = undefined;
        _ = try trying.directory.dir.statFile(io, try std.fmt.bufPrint(&buffer, "to/" ++ part_prefix ++ "{s}", .{recordNumber(entry.name).?}), .{});
        if (cancels) test_paste.cancel();
        test_paste.trial.holds.store(false, .release);
        while (!test_paste.finished()) io.sleep(.fromMilliseconds(1), .awake) catch {};
        try trying.expectOnly("records", &.{});
        try trying.expectOnly("to", if (cancels) &.{} else &.{"film"});
    }
}

/// A small file system of its own, such as a container gives with --tmpfs. Without it the test
/// below is skipped.
const small_disk = "/mnt/qubix-small";

test "with a real second file system: a move, and a disk that fills up" {
    if (builtin.os.tag == .windows) return error.SkipZigTest;
    const io = std.testing.io;
    var small = Dir.cwd().openDir(io, small_disk, .{ .iterate = true }) catch return error.SkipZigTest;
    defer small.close(io);
    var trying: Trying = undefined;
    try trying.init();
    defer trying.deinit();
    try makeTrip(&trying);
    const home = trying.to;
    try trying.to.set(small_disk);
    try trying.paste("trip", .{ .is_move = true });
    try trying.expectOnly("from", &.{});
    // Back again, and it is whole.
    const from = trying.from;
    try trying.from.set(small_disk);
    trying.to = home;
    try trying.paste("trip", .{ .is_move = true });
    try expectTrip(&trying, "to");
    // More than the small disk holds.
    trying.from = from;
    try trying.to.set(small_disk);
    const film = try trying.directory.dir.createFile(io, "from/film", .{});
    try film.setLength(io, 64 * 1024 * 1024);
    film.close(io);
    for ([_]bool{ false, true }) |is_move| {
        try std.testing.expectError(error.NoSpaceLeft, trying.paste("film", .{ .is_move = is_move }));
        try trying.expectOnly("from", &.{"film"});
        var entries = small.iterate();
        try std.testing.expectEqual(null, try entries.next(io));
    }
}
