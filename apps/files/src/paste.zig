//! Copies or moves a file or a folder into another folder, beside the screen: the app starts a
//! `Paste`, shows its progress on each tick and can cancel it.
//!
//! A move inside one file system is a rename. Everything else is copied under a hidden name in
//! the target folder first, and gets its own name when it is whole and on the disk. So a copy
//! that fails or is cancelled leaves nothing under that name, and an entry that is replaced stays
//! until then. The original of a move goes last.
//!
//! A link is copied as a link. Permissions and the time of the last change come along; the owner
//! is the user.

const builtin = @import("builtin");
const std = @import("std");
const paths = @import("paths.zig");

const Dir = std.Io.Dir;
const File = std.Io.File;

/// The longest name Linux allows.
pub const max_name = 255;
/// The hidden names in the target folder: a copy that isn't whole yet, and an entry that is
/// being replaced. What a crash leaves of the first is deleted by the next paste there. The
/// second may be the only copy of something, so it stays.
const part_prefix = ".qubix-paste-";
const aside_prefix = ".qubix-replaced-";
/// Folders inside each other. Each level keeps two of them open.
const max_depth = 100;
/// How much is copied between two looks at the cancel flag.
const chunk_size = 128 * 1024;

pub const Request = struct {
    /// Absolute paths.
    source_folder: []const u8,
    target_folder: []const u8,
    name: []const u8,
    target_name: []const u8,
    is_move: bool = false,
    /// The user agreed to replace what has the name in the target folder.
    replaces: bool = false,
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
};

pub const Paste = struct {
    io: std.Io = undefined,
    source_folder: Path = .{},
    target_folder: Path = .{},
    name: Name = .{},
    target_name: Name = .{},
    is_move: bool = false,
    replaces: bool = false,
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
    original_stays: ?anyerror = null,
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

    fn copyFile(self: *Paste, from: Dir, name: []const u8, to: Dir, new: []const u8) !void {
        const io = self.io;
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
        // FAT keeps no permissions, and a time that can't be set is no reason to fail.
        if (File.Permissions.has_executable_bit) target.setPermissions(io, .fromMode(stat.permissions.toMode() & 0o777)) catch {};
        target.setTimestamps(io, .{ .modify_timestamp = .init(stat.mtime) }) catch {};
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

    fn hiddenName(self: *const Paste, prefix: []const u8, buffer: *[40]u8) []const u8 {
        var random: [4]u8 = undefined;
        self.io.random(&random);
        return std.fmt.bufPrint(buffer, "{s}{x:0>8}", .{ prefix, std.mem.readInt(u32, &random, .little) }) catch unreachable;
    }

    /// Gives an entry its final name, and replaces the one that has it if the user agreed.
    fn place(self: *Paste, from: Dir, name: []const u8, to: Dir) !void {
        const io = self.io;
        const wanted = self.target_name.slice();
        if (!self.replaces) return renameEntry(io, from, name, to, wanted);
        const old = to.statFile(io, wanted, .{ .follow_symlinks = false }) catch |err| switch (err) {
            error.FileNotFound => return renameEntry(io, from, name, to, wanted),
            else => return err,
        };
        const new = try from.statFile(io, name, .{ .follow_symlinks = false });
        // The file system does this in one step.
        if (old.kind != .directory and new.kind != .directory) return from.rename(name, to, wanted, io);
        // A folder can't be replaced by a rename, so the old entry waits beside the new one.
        var buffer: [40]u8 = undefined;
        const aside = self.hiddenName(aside_prefix, &buffer);
        try renameEntry(io, to, wanted, to, aside);
        renameEntry(io, from, name, to, wanted) catch |err| {
            renameEntry(io, to, aside, to, wanted) catch |problem| std.log.info("{s} is now {s}: {t}", .{ wanted, aside, problem });
            return err;
        };
        remove(io, to, aside, 0) catch |err| std.log.info("can't delete {s}: {t}", .{ aside, err });
    }

    /// Deletes what a paste left in this folder when the power went or the app was killed.
    fn clearLeftovers(self: *Paste, folder: Dir) void {
        var entries = folder.iterate();
        while (entries.next(self.io) catch null) |entry| {
            if (std.mem.startsWith(u8, entry.name, part_prefix)) remove(self.io, folder, entry.name, 0) catch {};
        }
    }

    fn work(self: *Paste) !void {
        const io = self.io;
        const name = self.name.slice();
        var from = try Dir.cwd().openDir(io, self.source_folder.slice(), .{});
        defer from.close(io);
        var to = try Dir.cwd().openDir(io, self.target_folder.slice(), .{ .iterate = true });
        defer to.close(io);
        if (self.is_move and !self.trial.is_other_disk) {
            if (self.place(from, name, to)) return else |err| if (err != error.CrossDevice) return err;
        }
        try self.count(from, name, 0);
        self.clearLeftovers(to);
        self.phase.store(.copying, .release);
        var buffer: [40]u8 = undefined;
        const part = self.hiddenName(part_prefix, &buffer);
        errdefer remove(io, to, part, 0) catch |err| std.log.info("can't delete {s}: {t}", .{ part, err });
        try self.copy(from, name, to, part, 0);
        self.phase.store(.finishing, .release);
        try flush(to);
        try self.look();
        try self.place(to, part, to);
        if (!self.is_move) return;
        self.phase.store(.removing, .release);
        // The new name must be on the disk before the original goes.
        flush(to) catch |err| {
            self.original_stays = err;
            return;
        };
        remove(io, from, name, 0) catch |err| {
            self.original_stays = err;
        };
    }

    fn run(self: *Paste) void {
        defer self.done.store(true, .release);
        self.result = self.work();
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

    /// Starts. Without a second task it is done here and now. The strings are copied.
    pub fn start(self: *Paste, io: std.Io, request: Request) !void {
        std.debug.assert(self.future == null);
        self.io = io;
        try self.source_folder.set(request.source_folder);
        try self.target_folder.set(request.target_folder);
        try self.name.set(request.name);
        try self.target_name.set(request.target_name);
        self.is_move = request.is_move;
        self.replaces = request.replaces;
        self.trouble.length = 0;
        self.original_stays = null;
        self.phase.store(.counting, .release);
        for ([_]*std.atomic.Value(u64){ &self.bytes, &self.total_bytes, &self.entries, &self.total_entries }) |value| value.store(0, .monotonic);
        self.cancels.store(false, .release);
        self.done.store(false, .release);
        self.future = io.concurrent(run, .{self}) catch blk: {
            self.run();
            break :blk .{ .any_future = null, .result = {} };
        };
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

    fn init(self: *Trying) !void {
        const io = std.testing.io;
        self.* = .{ .directory = std.testing.tmpDir(.{}) };
        for ([_][]const u8{ "from", "to" }, [_]*Path{ &self.from, &self.to }) |name, path| {
            try self.directory.dir.createDir(io, name, .default_dir);
            path.length = try self.directory.dir.realPathFile(io, name, &path.bytes);
        }
        test_paste = .{};
    }

    fn write(self: *Trying, path: []const u8, data: []const u8) !void {
        try self.directory.dir.writeFile(std.testing.io, .{ .sub_path = path, .data = data });
    }

    /// Pastes an entry of "from" into "to", and waits for the end.
    fn paste(self: *Trying, name: []const u8, options: struct { is_move: bool = false, replaces: bool = false }) !void {
        try test_paste.start(std.testing.io, .{
            .source_folder = self.from.slice(),
            .target_folder = self.to.slice(),
            .name = name,
            .target_name = name,
            .is_move = options.is_move,
            .replaces = options.replaces,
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
    // The copy is whole but the original can't go: both stay, and the move says so.
    try trying.directory.dir.setFilePermissions(io, "from", .fromMode(0o555), .{});
    test_paste.trial.is_other_disk = true;
    try trying.write("from/trip/plan.md", "the plan");
    try trying.paste("trip", .{ .is_move = true });
    try expectTrip(&trying, "to");
    try std.testing.expectEqual(error.AccessDenied, test_paste.original_stays.?);
    try trying.directory.dir.setFilePermissions(io, "from", .fromMode(0o755), .{});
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

test "a paste deletes what a crash left of a copy, but not an entry that was put aside" {
    if (builtin.os.tag == .windows) return error.SkipZigTest;
    var trying: Trying = undefined;
    try trying.init();
    defer trying.deinit();
    try trying.directory.dir.createDirPath(std.testing.io, "to/" ++ part_prefix ++ "1/day");
    try trying.write("to/" ++ aside_prefix ++ "1", "old");
    try trying.write("from/a", "a");
    try trying.paste("a", .{});
    try trying.expectOnly("to", &.{ "a", aside_prefix ++ "1" });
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
