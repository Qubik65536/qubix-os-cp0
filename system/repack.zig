//! Makes a Debian package again from the files of an installed one, so that an app that no store has
//! can come back after it was removed. It also asks dpkg and apt about a package beforehand.
//!
//! dpkg keeps the list of a package's files, its scripts and its checksums. tar packs the files with
//! their owners, modes and links, gzip compresses them, and this file puts the parts together: a .deb
//! is an ar archive of a version number, a tar of the control files and a tar of the files. Then
//! dpkg-deb reads the finished package back, and every file is compared with the list.
//!
//! All of it runs as the user, but for the files that only root can read, such as a rule in
//! /etc/sudoers.d. For those alone tar runs once more with sudo. It gets their paths as arguments and
//! writes to a file that is already open, so root opens nothing in a folder of the user. A path
//! counts only when no other user can change a folder on the way to it (see isSafeForRoot).
//!
//! These functions wait for programs, so they run in a task beside the screen (see removal.zig).

const builtin = @import("builtin");
const std = @import("std");
const kit = @import("kit");
const desktop = @import("desktop.zig");

const debian = kit.debian;
const Allocator = std.mem.Allocator;
const Md5 = std.crypto.hash.Md5;
const Text = kit.Text;

/// How long dpkg or apt may be silent.
const answer_seconds = 60;
/// The most that one of them may answer: the list of a large package's files.
const max_answer = 8 << 20;
/// Room to leave on the disk beside the copy.
const spare_room = 16 << 20;
/// More files that only root can read than any app has, and few enough for one command.
const max_secrets = 256;
const max_path = 1024;
/// The largest desktop entry that is read.
pub const max_entry = 32 * 1024;
/// The stock launcher's own package.
const launcher_package = "applaunch";
const block_size = 512;
/// tar ends an archive with two empty blocks.
const tar_end = 2 * block_size;

/// Only the user can read the copy, since it may hold files that others can't.
pub const private_file: std.Io.File.Permissions = if (std.Io.File.Permissions.has_executable_bit) .fromMode(0o600) else .default_file;
pub const private_folder: std.Io.File.Permissions = if (std.Io.File.Permissions.has_executable_bit) .fromMode(0o700) else .default_dir;

/// The programs that removing an app runs. Tests give their own.
pub const Tools = struct {
    query: []const u8 = "dpkg-query",
    deb: []const u8 = "dpkg-deb",
    gzip: []const u8 = "gzip",
    tar: []const []const u8 = &.{"tar"},
    /// The two programs that run as root: tar for the files that only root can read, and apt-get.
    root_tar: []const []const u8 = &(kit.apt.as_root ++ [_][]const u8{"tar"}),
    apt: []const []const u8 = &kit.apt.program,
    /// apt-get when it only says what it would do, which needs no root.
    simulate: []const []const u8 = &.{ "env", "LC_ALL=C", "apt-get", "-s" },
    /// The folder that the paths of packages start in.
    root: []const u8 = "/",
    /// Where dpkg keeps which packages are installed.
    status: []const u8 = "/var/lib/dpkg/status",
    /// The user whose folders root may read: root itself.
    trusted: u32 = 0,
    /// Whether to ask for the password when sudo wants one. The emulator doesn't.
    asks: bool = true,
    /// The official apps are packages for the device.
    is_device: bool = builtin.os.tag == .linux and builtin.cpu.arch == .aarch64,
};

/// The question about an app has two lines for the names of the other apps that go.
const max_names = 40;

/// What the menu shows about the package of an app.
pub const Facts = struct {
    package: Text(debian.max_name) = .{},
    version: Text(debian.max_version) = .{},
    architecture: Text(16) = .{},
    /// What its files take on the disk, in bytes.
    size: u64 = 0,
    /// How many other desktop entries the package has: those apps go with it. Their names are for the question, which says
    /// how many there are when not all fit.
    other_apps: usize = 0,
    other_names: Text(max_names) = .{},
    /// Tells other entries apart, also when only a path differs.
    entries_hash: u64 = 0,

    /// Whether removing takes the same away as these facts said.
    pub fn isSame(self: *const Facts, other: *const Facts) bool {
        return std.mem.eql(u8, self.package.get(), other.package.get()) and std.mem.eql(u8, self.version.get(), other.version.get()) and
            self.other_apps == other.other_apps and self.entries_hash == other.entries_hash;
    }

    fn addOther(self: *Facts, path: []const u8, name: []const u8) void {
        self.other_apps += 1;
        self.entries_hash = std.hash.Wyhash.hash(self.entries_hash, path);
        const comma = if (self.other_names.length > 0) ", " else "";
        // Whole names only. The first one is cut when it is too long.
        const room = self.other_names.bytes.len - self.other_names.length;
        if (comma.len > 0 and comma.len + name.len > room) return;
        var both: Text(max_names) = .{};
        both.print("{s}{s}{s}", .{ self.other_names.get(), comma, kit.utf8.cut(name, room - comma.len) });
        self.other_names = both;
    }
};

const Kind = enum { folder, file, link, unknown };

/// A file or folder of the package.
const Item = struct {
    /// From the root folder, such as /opt/dice/dice. The root folder itself is "/".
    path: []const u8,
    kind: Kind,
    size: u64 = 0,
    mode: u32 = 0,
    /// Only root can read it.
    is_secret: bool = false,
    /// The checksum from dpkg's list, for a file that nobody should have changed.
    expected: ?[Md5.digest_length]u8 = null,
    /// What the finished copy has.
    found: ?[Md5.digest_length]u8 = null,
    is_seen: bool = false,
};

/// Whether a path is one that dpkg-query takes as it is. It would read these characters as a pattern,
/// which could match a file of another package.
fn isPlainPath(path: []const u8) bool {
    if (path.len < 2 or path.len > max_path or path[0] != '/') return false;
    for (path) |character| if (std.ascii.isControl(character) or std.mem.indexOfScalar(u8, "*?[]\\", character) != null) return false;
    return true;
}

/// Whether a path of a package's list can be used: from the root folder, without a step back.
fn isSafePath(path: []const u8) bool {
    if (path.len == 0 or path.len > max_path or path[0] != '/') return false;
    var parts = std.mem.splitScalar(u8, path[1..], '/');
    while (parts.next()) |part| if (part.len == 0 or std.mem.eql(u8, part, ".") or std.mem.eql(u8, part, "..")) return false;
    return true;
}

/// The one package that owns a path, from lines such as "dice: /opt/dice/dice" or "dice:arm64: ...".
fn ownerIn(answer: []const u8, path: []const u8) ?[]const u8 {
    var owner: ?[]const u8 = null;
    var lines = std.mem.tokenizeScalar(u8, answer, '\n');
    while (lines.next()) |line| {
        const names = std.mem.cutSuffix(u8, std.mem.cutSuffix(u8, line, path) orelse continue, ": ") orelse continue;
        // Several names have a comma between them, and a file that dpkg moved has words.
        const name = names[0 .. std.mem.indexOfScalar(u8, names, ':') orelse names.len];
        if (owner != null or !debian.isValidName(name)) return null;
        owner = name;
    }
    return owner;
}

/// Whether a path is a program or a service of the stock launcher, whatever its package is called.
fn isLauncherPart(path: []const u8) bool {
    const name = std.fs.path.basenamePosix(path);
    if (std.ascii.findIgnoreCase(name, "applaunch") == null) return false;
    const folder = std.fs.path.basenamePosix(std.fs.path.dirnamePosix(path) orelse "");
    return std.mem.endsWith(u8, name, ".service") or std.mem.eql(u8, folder, "bin") or std.mem.eql(u8, folder, "sbin");
}

/// The packages other than "name" that apt would remove, from the lines "Remv dice [1.0]". Null when
/// it wouldn't remove that one.
fn othersIn(arena: Allocator, answer: []const u8, name: []const u8) !?[]const []const u8 {
    var others: std.ArrayList([]const u8) = .empty;
    var is_removed = false;
    var lines = std.mem.tokenizeScalar(u8, answer, '\n');
    while (lines.next()) |line| {
        const rest = std.mem.cutPrefix(u8, line, "Remv ") orelse std.mem.cutPrefix(u8, line, "Purg ") orelse continue;
        const each = rest[0 .. std.mem.indexOfScalar(u8, rest, ' ') orelse rest.len];
        if (std.mem.eql(u8, each, name)) is_removed = true else try others.append(arena, each);
    }
    return if (is_removed) others.items else null;
}

/// The control file of a package from what dpkg knows of the installed one: the same fields without
/// those that dpkg adds. A field goes on in the lines that start with a space.
fn controlFrom(arena: Allocator, status: []const u8) ![]const u8 {
    const added = [_][]const u8{ "Status:", "Conffiles:", "Config-Version:", "Triggers-Awaited:", "Triggers-Pending:" };
    var control: std.ArrayList(u8) = .empty;
    var is_kept = false;
    var lines = std.mem.tokenizeScalar(u8, status, '\n');
    while (lines.next()) |line| {
        if (line[0] != ' ' and line[0] != '\t') {
            is_kept = for (added) |field| {
                if (std.ascii.startsWithIgnoreCase(line, field)) break false;
            } else true;
        }
        if (!is_kept) continue;
        try control.appendSlice(arena, line);
        try control.append(arena, '\n');
    }
    return control.items;
}

/// Whether the package has settings files now. One marked obsolete was in an older version.
fn hasSettings(status: []const u8) bool {
    var is_field = false;
    var lines = std.mem.splitScalar(u8, status, '\n');
    while (lines.next()) |line| {
        if (!std.mem.startsWith(u8, line, " ")) {
            is_field = std.mem.startsWith(u8, line, "Conffiles:");
        } else if (is_field and !std.mem.endsWith(u8, line, " obsolete")) return true;
    }
    return false;
}

/// Whether a control file is one that dpkg-deb puts into a package: a plain name.
fn isControlName(name: []const u8) bool {
    if (name.len == 0 or name.len > 32) return false;
    for (name) |character| switch (character) {
        'a'...'z', '0'...'9', '-' => {},
        else => return false,
    };
    return true;
}

fn isScript(name: []const u8) bool {
    for ([_][]const u8{ "preinst", "postinst", "prerm", "postrm", "config" }) |script| if (std.mem.eql(u8, name, script)) return true;
    return false;
}

const Owner = struct { is_folder: bool, uid: u32, mode: u32 };

/// Who owns a file, without following a link. std.Io doesn't say.
fn ownerOf(folder: std.Io.Dir, path: []const u8) !Owner {
    var buffer: [max_path + 8]u8 = undefined;
    const name = std.fmt.bufPrintSentinel(&buffer, "{s}", .{path}, 0) catch return error.UnusualFile;
    if (builtin.os.tag == .linux) {
        const linux = std.os.linux;
        var stat: linux.Statx = undefined;
        return switch (linux.errno(linux.statx(folder.handle, name, linux.AT.SYMLINK_NOFOLLOW, .{ .TYPE = true, .MODE = true, .UID = true }, &stat))) {
            .SUCCESS => .{ .is_folder = linux.S.ISDIR(stat.mode), .uid = stat.uid, .mode = stat.mode & 0o7777 },
            .ACCES => error.AccessDenied,
            else => error.MissingFile,
        };
    }
    if (builtin.os.tag != .macos) return error.AccessUnknown;
    var stat: std.c.Stat = undefined;
    if (std.c.fstatat(folder.handle, name, &stat, std.c.AT.SYMLINK_NOFOLLOW) != 0)
        return if (std.c.errno(@as(c_int, -1)) == .ACCES) error.AccessDenied else error.MissingFile;
    return .{ .is_folder = std.c.S.ISDIR(stat.mode), .uid = stat.uid, .mode = stat.mode & 0o7777 };
}

/// A header of a tar archive for an entry of root's.
fn writeHeader(out: *std.Io.Writer, name: []const u8, size: u64, mode: u32, seconds: u64) !void {
    var header: std.tar.Writer.Header = .init(if (std.mem.endsWith(u8, name, "/")) .directory else .regular);
    try header.setPath("", name);
    header.uid = "0000000".*;
    header.gid = "0000000".*;
    try header.setMode(mode);
    try header.setSize(size);
    try header.setMtime(seconds);
    try header.write(out);
}

/// Reads the entries of a tar archive one after the other: those that tar itself writes, and long
/// names as GNU writes them.
const TarReader = struct {
    in: *std.Io.Reader,
    /// What is left of the entry's content, and of its last block.
    left: u64 = 0,
    padding: usize = 0,
    path: [max_path + 2]u8 = undefined,
    link: [max_path + 2]u8 = undefined,

    const Entry = struct {
        /// As in Item, "/" for the root folder.
        path: []const u8,
        link: []const u8,
        type: u8,
        size: u64,
        mode: u32,
    };

    fn number(field: []const u8) !u64 {
        if (field[0] & 0x80 != 0) {
            // A number too large for the text of a field, such as the size of a huge file.
            var value: u64 = 0;
            for (field[1..]) |byte| value = (std.math.shlExact(u64, value, 8) catch return error.BadCopy) | byte;
            return value;
        }
        const digits = std.mem.trim(u8, field, " \x00");
        return if (digits.len == 0) 0 else std.fmt.parseInt(u64, digits, 8) catch error.BadCopy;
    }

    fn textOf(field: []const u8) []const u8 {
        return field[0 .. std.mem.indexOfScalar(u8, field, 0) orelse field.len];
    }

    /// Keeps the name of an entry as the path of a package's list: without the dot in front.
    fn keep(buffer: *[max_path + 2]u8, prefix: []const u8, name: []const u8) ![]const u8 {
        const whole = std.fmt.bufPrint(buffer, "{s}{s}{s}", .{ prefix, if (prefix.len > 0) "/" else "", name }) catch return error.BadCopy;
        const rest = std.mem.trimEnd(u8, std.mem.cutPrefix(u8, whole, ".") orelse return error.BadCopy, "/");
        return if (rest.len == 0) "/" else rest;
    }

    /// Content that is a name of its own, for the entry after it.
    fn readName(self: *TarReader, buffer: *[max_path + 2]u8) ![]const u8 {
        if (self.left > buffer.len) return error.BadCopy;
        const name = buffer[0..@intCast(self.left)];
        try self.in.readSliceAll(name);
        self.left = 0;
        return textOf(name);
    }

    fn next(self: *TarReader) !?Entry {
        var long_path: [max_path + 2]u8 = undefined;
        var long_link: [max_path + 2]u8 = undefined;
        var given_path: ?[]const u8 = null;
        var given_link: ?[]const u8 = null;
        while (true) {
            try self.in.discardAll64(self.left);
            try self.in.discardAll(self.padding);
            var block: [block_size]u8 = undefined;
            try self.in.readSliceAll(&block);
            if (std.mem.allEqual(u8, &block, 0)) return null;
            var sum: u64 = 8 * ' ';
            for (block, 0..) |byte, index| if (index < 148 or index >= 156) {
                sum += byte;
            };
            if (try number(block[148..156]) != sum) return error.BadCopy;
            const size = try number(block[124..136]);
            const entry_type = block[156];
            self.left = switch (entry_type) {
                // The size of a link says nothing.
                '1', '2', '5' => 0,
                else => size,
            };
            self.padding = @intCast((block_size - self.left % block_size) % block_size);
            switch (entry_type) {
                'L' => given_path = try self.readName(&long_path),
                'K' => given_link = try self.readName(&long_link),
                else => {
                    // GNU's own format has other fields where the POSIX one has the start of a path.
                    const prefix = if (std.mem.eql(u8, block[257..263], "ustar\x00")) textOf(block[345..500]) else "";
                    const target = given_link orelse textOf(block[157..257]);
                    return .{
                        .path = if (given_path) |name| try keep(&self.path, "", name) else try keep(&self.path, prefix, textOf(block[0..100])),
                        // Another name of a file is a path of the archive; a symbolic link has any text.
                        .link = if (entry_type == '1') try keep(&self.link, "", target) else std.fmt.bufPrint(&self.link, "{s}", .{target}) catch return error.BadCopy,
                        .type = if (entry_type == 0) '0' else entry_type,
                        .size = self.left,
                        .mode = @intCast(try number(block[100..108]) & 0o7777),
                    };
                },
            }
        }
    }

    /// The checksum of the entry's content.
    fn digest(self: *TarReader) ![Md5.digest_length]u8 {
        var hash: Md5 = .init(.{});
        while (self.left > 0) {
            const available = try self.in.peekGreedy(1);
            const part = available[0..@intCast(@min(available.len, self.left))];
            hash.update(part);
            self.left -= part.len;
            self.in.toss(part.len);
        }
        var result: [Md5.digest_length]u8 = undefined;
        hash.final(&result);
        return result;
    }
};

/// A package on its way into a copy. What it finds lives in the arena.
pub const Repack = struct {
    io: std.Io,
    arena: Allocator,
    tools: *const Tools,
    /// The private folder where the copy is made.
    folder: std.Io.Dir = undefined,
    facts: Facts = .{},
    items: []Item = &.{},
    /// Where each path is in items.
    places: std.StringHashMapUnmanaged(usize) = .empty,
    /// The files that only root can read.
    secrets: []const []const u8 = &.{},
    /// The tar of the control files.
    control: []const u8 = "",
    /// Which file or package is in the way, or what a program said, for the user.
    detail: []const u8 = "",
    /// How far making the copy is, from 0 to 100.
    percent: *std.atomic.Value(u8),

    pub const deb_name = "copy.deb";
    const files_name = "files.tar";
    const secrets_name = "secrets.tar";
    const errors_name = "errors";

    const Answer = struct { code: u8, output: []const u8, errors: []const u8 };

    fn exitOf(term: std.process.Child.Term) u8 {
        return switch (term) {
            .exited => |code| code,
            else => 255,
        };
    }

    fn join(self: *Repack, parts: []const []const []const u8) ![]const []const u8 {
        return std.mem.concat(self.arena, []const u8, parts);
    }

    /// Runs a program that answers, and waits for it.
    fn ask(self: *Repack, arguments: []const []const u8) !Answer {
        const result = std.process.run(self.arena, self.io, .{
            .argv = arguments,
            .stdout_limit = .limited(max_answer),
            .stderr_limit = .limited(max_answer),
            .timeout = .{ .duration = .{ .raw = .fromSeconds(answer_seconds), .clock = .awake } },
        }) catch |err| return if (err == error.FileNotFound) error.NoDpkg else err;
        return .{ .code = exitOf(result.term), .output = result.stdout, .errors = result.stderr };
    }

    fn query(self: *Repack, arguments: []const []const u8) ![]const u8 {
        const answer = try self.ask(try self.join(&.{ &.{self.tools.query}, arguments }));
        if (answer.code != 0) return error.DpkgFailed;
        return answer.output;
    }

    /// Runs a program that writes to a file, and gives it its input. detail has what it said.
    fn runInto(self: *Repack, arguments: []const []const u8, input: []const u8, output: std.Io.File) !u8 {
        // A file and not a pipe: a program that says much would wait for a reader.
        const errors = try self.folder.createFile(self.io, errors_name, .{ .read = true, .permissions = private_file });
        defer errors.close(self.io);
        var child = std.process.spawn(self.io, .{
            .argv = arguments,
            .stdin = if (input.len > 0) .pipe else .ignore,
            .stdout = .{ .file = output },
            .stderr = .{ .file = errors },
        }) catch |err| return if (err == error.FileNotFound) error.NoDpkg else err;
        defer child.kill(self.io);
        if (child.stdin) |pipe| {
            // One that ended early says why with its exit code.
            pipe.writeStreamingAll(self.io, input) catch |err| if (err == error.Canceled) return err;
            pipe.close(self.io);
            child.stdin = null;
        }
        const code = exitOf(try child.wait(self.io));
        const said = try self.arena.alloc(u8, 4096);
        self.detail = said[0..try errors.readPositionalAll(self.io, said, 0)];
        return code;
    }

    /// What a desktop entry of the package calls its app, or the name of the file.
    fn nameOf(self: *Repack, path: []const u8) []const u8 {
        const stem = std.mem.cutSuffix(u8, std.fs.path.basenamePosix(path), ".desktop").?;
        const root = std.Io.Dir.cwd().openDir(self.io, self.tools.root, .{}) catch return stem;
        defer root.close(self.io);
        const buffer = self.arena.alloc(u8, max_entry + 1) catch return stem;
        const text = kit.paths.readFile(self.io, root, path[1..], buffer) catch return stem;
        if (text.len > max_entry) return stem;
        return desktop.valueOf(text, "Name") orelse stem;
    }

    /// Finds the package of an app by its desktop entry. The error says why the app can't be removed.
    pub fn find(self: *Repack, entry: []const u8) !void {
        if (!isPlainPath(entry)) return error.NoPackage;
        // dpkg-query fails when nobody owns the path.
        const owner = ownerIn((try self.ask(&.{ self.tools.query, "--search", entry })).output, entry) orelse return error.NoPackage;
        const format = "--showformat=${Version}\\n${Architecture}\\n${Installed-Size}\\n${Essential}\\n${Protected}\\n${db:Status-Status}\\n";
        const shown = try self.query(&.{ format, "--show", owner });
        // More lines are a second package of that name, for another architecture.
        if (std.mem.count(u8, shown, "\n") != 6) return error.NoPackage;
        var fields = std.mem.splitScalar(u8, shown, '\n');
        const version = fields.next() orelse "";
        const architecture = fields.next() orelse "";
        const kilobytes = std.fmt.parseInt(u32, fields.next() orelse "", 10) catch 0;
        const essential = fields.next() orelse "";
        const protected = fields.next() orelse "";
        const status = fields.next() orelse "";
        if (!std.mem.eql(u8, status, "installed") or !debian.isValidVersion(version)) return error.NoPackage;
        if (std.mem.eql(u8, essential, "yes") or std.mem.eql(u8, protected, "yes")) return error.Essential;
        if (std.mem.eql(u8, owner, launcher_package)) return error.Launcher;
        self.facts = .{ .package = .init(owner), .version = .init(version), .architecture = .init(architecture), .size = @as(u64, kilobytes) << 10 };
        const applications = std.fs.path.dirnamePosix(entry) orelse "/";
        var paths = std.mem.tokenizeScalar(u8, try self.query(&.{ "--listfiles", owner }), '\n');
        while (paths.next()) |path| {
            if (isLauncherPart(path)) return error.Launcher;
            const is_entry = std.mem.endsWith(u8, path, ".desktop") and std.mem.eql(u8, std.fs.path.dirnamePosix(path) orelse "", applications);
            if (is_entry and !std.mem.eql(u8, path, entry)) self.facts.addOther(path, self.nameOf(path));
        }
    }

    /// Asks apt what removing the package would do. detail names what else would go.
    pub fn simulate(self: *Repack) !void {
        const name = self.facts.package.get();
        const answer = try self.ask(try self.join(&.{ self.tools.simulate, &.{ "remove", name } }));
        if (answer.code != 0) {
            self.detail = kit.apt.lastError(answer.errors);
            return kit.apt.reasonIn(answer.errors);
        }
        const others = try othersIn(self.arena, answer.output, name) orelse return error.NotRemovable;
        if (others.len == 0) return;
        const shown = others[0..@min(others.len, 4)];
        const names = try std.mem.join(self.arena, ", ", shown);
        self.detail = if (others.len == shown.len) names else try std.fmt.allocPrint(self.arena, "{s} and {d} more", .{ names, others.len - shown.len });
        return error.OthersGo;
    }

    /// Reads what one file of the package is. Whatever the user can't look at is for root.
    fn look(self: *Repack, root: std.Io.Dir, path: []const u8) !Item {
        const name = if (path.len == 1) "." else path[1..];
        const secret: Item = .{ .path = path, .kind = .unknown, .is_secret = true };
        const stat = root.statFile(self.io, name, .{ .follow_symlinks = false }) catch |err| switch (err) {
            error.AccessDenied, error.PermissionDenied => return secret,
            error.FileNotFound, error.NotDir => return error.MissingFile,
            else => return err,
        };
        var item: Item = .{ .path = path, .kind = .link, .size = stat.size };
        if (std.Io.File.Permissions.has_executable_bit) item.mode = @intCast(stat.permissions.toMode() & 0o7777);
        switch (stat.kind) {
            .sym_link => return item,
            .file => {
                item.kind = .file;
                const file = root.openFile(self.io, name, .{ .follow_symlinks = false }) catch |err| switch (err) {
                    error.AccessDenied, error.PermissionDenied => {
                        item.is_secret = true;
                        return item;
                    },
                    else => return err,
                };
                file.close(self.io);
            },
            .directory => {
                item.kind = .folder;
                item.size = 0;
                var folder = root.openDir(self.io, name, .{ .iterate = true, .follow_symlinks = false }) catch |err| switch (err) {
                    error.AccessDenied, error.PermissionDenied => {
                        item.is_secret = true;
                        return item;
                    },
                    else => return err,
                };
                folder.close(self.io);
            },
            // No package has a pipe or a device, and reading one could wait for ever.
            else => return error.UnusualFile,
        }
        return item;
    }

    /// Whether root may read a path: only root can change the folders on the way to it. In a folder of
    /// the user a link could lead tar to any file of the system. What lies in a folder that the user
    /// can't enter is out of reach already.
    fn isSafeForRoot(self: *Repack, root: std.Io.Dir, path: []const u8) !bool {
        var end: usize = 0;
        while (true) {
            const folder = ownerOf(root, if (end == 0) "." else path[1..end]) catch |err| return if (err == error.AccessDenied) true else err;
            if (!folder.is_folder or folder.uid != self.tools.trusted or folder.mode & 0o022 != 0) return false;
            end = std.mem.indexOfScalarPos(u8, path, end + 1, '/') orelse return true;
        }
    }

    /// Lists the files of the package, with what dpkg knows of them.
    pub fn list(self: *Repack) !void {
        const root = try std.Io.Dir.cwd().openDir(self.io, self.tools.root, .{});
        defer root.close(self.io);
        const name = self.facts.package.get();
        const answer = try self.query(&.{ "--listfiles", name });
        // Each folder that has something of the package in it.
        var parents: std.StringHashMapUnmanaged(void) = .empty;
        var lines = std.mem.tokenizeScalar(u8, answer, '\n');
        while (lines.next()) |line| try parents.put(self.arena, std.fs.path.dirnamePosix(line) orelse "/", {});
        var items: std.ArrayList(Item) = .empty;
        var secrets: std.ArrayList([]const u8) = .empty;
        lines.reset();
        while (lines.next()) |line| {
            const path = if (std.mem.eql(u8, line, "/.")) "/" else line;
            self.detail = path;
            // Other lines are about a file that dpkg keeps in another place.
            if (path.len > 1 and !isSafePath(path)) return error.UnusualFile;
            if (self.places.contains(path)) continue;
            var item = try self.look(root, path);
            // A link that stands for a folder, such as /lib, belongs to the system.
            if (item.kind == .link and parents.contains(path)) continue;
            if (self.places.get(std.fs.path.dirnamePosix(path) orelse "/")) |parent| {
                // So the files of such a folder come after it.
                if (path.len > 1 and items.items[parent].is_secret) item.is_secret = true;
            }
            if (item.is_secret) {
                if (secrets.items.len == max_secrets) return error.UnusualFile;
                if (!try self.isSafeForRoot(root, path)) return error.UnsafeFolder;
                try secrets.append(self.arena, try std.fmt.allocPrint(self.arena, ".{s}", .{path}));
            }
            try self.places.put(self.arena, path, items.items.len);
            try items.append(self.arena, item);
        }
        self.detail = "";
        if (items.items.len == 0) return error.UnusualFile;
        self.items = items.items;
        self.secrets = secrets.items;
        try self.readControl();
    }

    /// Reads the checksums. A settings file isn't checked, since the user may change it.
    fn readSums(self: *Repack, sums: []const u8, settings: []const u8) !void {
        var lines = std.mem.tokenizeScalar(u8, sums, '\n');
        while (lines.next()) |line| {
            // "<32 digits>  opt/dice/dice"
            if (line.len < 35) continue;
            var sum: [Md5.digest_length]u8 = undefined;
            _ = std.fmt.hexToBytes(&sum, line[0..32]) catch continue;
            const relative = std.mem.cutPrefix(u8, line[34..], "./") orelse line[34..];
            const path = try std.fmt.allocPrint(self.arena, "/{s}", .{relative});
            if (self.places.get(path)) |index| self.items[index].expected = sum;
        }
        lines = std.mem.tokenizeScalar(u8, settings, '\n');
        while (lines.next()) |line| {
            const path = std.mem.trim(u8, std.mem.cutPrefix(u8, line, "remove-on-upgrade ") orelse line, " ");
            if (self.places.get(path)) |index| self.items[index].expected = null;
        }
    }

    /// Makes the tar of the control files: the fields, and what else dpkg kept, such as scripts.
    fn readControl(self: *Repack) !void {
        const name = self.facts.package.get();
        const status = try self.query(&.{ "--status", name });
        const control = try controlFrom(self.arena, status);
        const seconds: u64 = @intCast(@max(0, std.Io.Clock.real.now(self.io).toSeconds()));
        var out: std.Io.Writer.Allocating = .init(self.arena);
        var archive: std.tar.Writer = .{ .underlying_writer = &out.writer };
        var sums: []const u8 = "";
        var settings: []const u8 = "";
        try writeHeader(&out.writer, "./", 0, 0o755, seconds);
        // dpkg-query shows the list of settings files, but leaves it out of the names.
        const listed = try std.mem.concat(self.arena, u8, &.{ "control\n", if (hasSettings(status)) "conffiles\n" else "", try self.query(&.{ "--control-list", name }) });
        var names = std.mem.tokenizeScalar(u8, listed, '\n');
        while (names.next()) |file| {
            const is_control = std.mem.eql(u8, file, "control");
            if (!isControlName(file)) return error.UnusualFile;
            const text = if (is_control) control else try self.query(&.{ "--control-show", name, file });
            if (std.mem.eql(u8, file, "md5sums")) sums = text;
            if (std.mem.eql(u8, file, "conffiles")) settings = text;
            var path: [40]u8 = undefined;
            try writeHeader(&out.writer, try std.fmt.bufPrint(&path, "./{s}", .{file}), text.len, if (isScript(file)) 0o755 else 0o644, seconds);
            try out.writer.writeAll(text);
            try out.writer.splatByteAll(0, (block_size - text.len % block_size) % block_size);
        }
        try archive.finishPedantically();
        self.control = out.written();
        try self.readSums(sums, settings);
    }

    /// What the files take, for the space on the disk and the progress.
    pub fn size(self: *const Repack) u64 {
        var total: u64 = 0;
        for (self.items) |item| total += item.size + block_size;
        return @max(total, self.facts.size);
    }

    /// How much room the disk needs: for the files packed as they are, and packed small.
    pub fn neededSpace(self: *const Repack) u64 {
        return 2 * self.size() + spare_room;
    }

    fn tarOptions(self: *Repack) ![]const []const u8 {
        const folder = try std.fmt.allocPrint(self.arena, "--directory={s}", .{self.tools.root});
        // One block at a time, so that the end is two blocks and the two archives can be joined.
        return self.join(&.{ &.{ "--create", "--file=-", "--format=gnu", "--blocking-factor=1", "--no-recursion", "--no-unquote" }, &.{folder} });
    }

    /// Packs the files that the user can read.
    pub fn pack(self: *Repack) !void {
        var names: std.ArrayList(u8) = .empty;
        for (self.items) |item| if (!item.is_secret) {
            try names.append(self.arena, '.');
            try names.appendSlice(self.arena, item.path);
            try names.append(self.arena, 0);
        };
        const output = try self.folder.createFile(self.io, files_name, .{ .permissions = private_file });
        defer output.close(self.io);
        if (names.items.len == 0) return error.UnusualFile;
        const code = try self.runInto(try self.join(&.{ self.tools.tar, try self.tarOptions(), &.{ "--null", "--files-from=-" } }), names.items, output);
        if (code != 0) return error.TarFailed;
    }

    /// Packs the files that only root can read. This is all that root does for a copy: tar reads the
    /// paths in its arguments and writes to the file opened here. error.NoRoot when sudo refused.
    pub fn packSecrets(self: *Repack) !void {
        const root = try std.Io.Dir.cwd().openDir(self.io, self.tools.root, .{});
        defer root.close(self.io);
        // Again, since the user may have taken their time with the password.
        for (self.secrets) |path| if (!try self.isSafeForRoot(root, path[1..])) return error.UnsafeFolder;
        const output = try self.folder.createFile(self.io, secrets_name, .{ .permissions = private_file });
        defer output.close(self.io);
        const code = try self.runInto(try self.join(&.{ self.tools.root_tar, try self.tarOptions(), &.{"--"}, self.secrets }), "", output);
        if (code == 0) return;
        return if (kit.apt.isOnlySudo(self.detail)) error.NoRoot else error.TarFailed;
    }

    /// Passes a tar on to gzip without its end, so that another can follow.
    fn pass(self: *Repack, name: []const u8, pipe: std.Io.File, done: *u64, whole: u64) !void {
        const file = try self.folder.openFile(self.io, name, .{ .follow_symlinks = false });
        defer file.close(self.io);
        const length = try file.length(self.io);
        if (length < tar_end or length % block_size != 0) return error.TarFailed;
        const end = length - tar_end;
        var buffer: [64 * 1024]u8 = undefined;
        if (try file.readPositionalAll(self.io, buffer[0..tar_end], end) != tar_end or !std.mem.allEqual(u8, buffer[0..tar_end], 0)) return error.TarFailed;
        var offset: u64 = 0;
        while (offset < end) {
            const count = try file.readPositionalAll(self.io, buffer[0..@intCast(@min(buffer.len, end - offset))], offset);
            if (count == 0) return error.TarFailed;
            pipe.writeStreamingAll(self.io, buffer[0..count]) catch |err| return if (err == error.Canceled) err else error.PackFailed;
            offset += count;
            done.* += count;
            self.percent.store(@intCast(@min(70, done.* * 70 / whole)), .release);
        }
    }

    fn memberHeader(name: []const u8, length: u64, buffer: *[60]u8) []const u8 {
        return std.fmt.bufPrint(buffer, "{s: <16}{d: <12}{d: <6}{d: <6}{s: <8}{d: <10}`\n", .{ name, 0, 0, 0, "100644", length }) catch unreachable;
    }

    /// Puts the package together: the ar archive with the version of the format, the control files and
    /// the files, which gzip writes straight into it.
    pub fn build(self: *Repack) !void {
        const deb = try self.folder.createFile(self.io, deb_name, .{ .read = true, .permissions = private_file });
        defer deb.close(self.io);
        var header: [60]u8 = undefined;
        try deb.writeStreamingAll(self.io, "!<arch>\n");
        try deb.writeStreamingAll(self.io, memberHeader("debian-binary", 4, &header));
        try deb.writeStreamingAll(self.io, "2.0\n");
        // A tar has whole blocks, so the next member starts at an even place, as ar wants.
        try deb.writeStreamingAll(self.io, memberHeader("control.tar", self.control.len, &header));
        try deb.writeStreamingAll(self.io, self.control);
        const place = try deb.length(self.io);
        try deb.writeStreamingAll(self.io, memberHeader("data.tar.gz", 0, &header));
        const start = try deb.length(self.io);

        var child = std.process.spawn(self.io, .{
            .argv = &.{ self.tools.gzip, "-n" },
            .stdin = .pipe,
            .stdout = .{ .file = deb },
            .stderr = .ignore,
        }) catch |err| return if (err == error.FileNotFound) error.NoDpkg else err;
        defer child.kill(self.io);
        const pipe = child.stdin.?;
        var done: u64 = 0;
        const whole = @max(1, self.size());
        try self.pass(files_name, pipe, &done, whole);
        if (self.secrets.len > 0) try self.pass(secrets_name, pipe, &done, whole);
        const end: [tar_end]u8 = @splat(0);
        pipe.writeStreamingAll(self.io, &end) catch |err| return if (err == error.Canceled) err else error.PackFailed;
        pipe.close(self.io);
        child.stdin = null;
        if (exitOf(try child.wait(self.io)) != 0) return error.PackFailed;

        const length = try deb.length(self.io) - start;
        if (length % 2 == 1) try deb.writePositionalAll(self.io, "\n", start + length);
        // The size is known only now.
        try deb.writePositionalAll(self.io, memberHeader("data.tar.gz", length, &header), place);
        // The app goes once this file is on the disk.
        try deb.sync(self.io);
        for ([_][]const u8{ files_name, secrets_name, errors_name }) |name| self.folder.deleteFile(self.io, name) catch {};
    }

    /// Whether the package file says that it is this package at this version.
    pub fn checkFields(self: *Repack, path: []const u8, facts: *const Facts) !void {
        const answer = try self.ask(&.{ self.tools.deb, "--field", path, "Package", "Version", "Architecture" });
        if (answer.code != 0) return error.BadCopy;
        var is_right: [3]bool = @splat(false);
        var lines = std.mem.tokenizeScalar(u8, answer.output, '\n');
        while (lines.next()) |line| {
            const values = [_][2][]const u8{ .{ "Package: ", facts.package.get() }, .{ "Version: ", facts.version.get() }, .{ "Architecture: ", facts.architecture.get() } };
            for (values, &is_right) |value, *right| if (std.mem.cutPrefix(u8, line, value[0])) |found| {
                if (!std.mem.eql(u8, found, value[1])) return error.WrongPackage;
                right.* = true;
            };
        }
        if (!std.mem.allEqual(bool, &is_right, true)) return error.BadCopy;
    }

    /// Compares one entry of the finished copy with the installed file.
    fn checkEntry(self: *Repack, root: std.Io.Dir, reader: *TarReader, entry: TarReader.Entry) !void {
        const item = &self.items[self.places.get(entry.path) orelse return error.BadCopy];
        self.detail = item.path;
        if (item.is_seen) return error.BadCopy;
        item.is_seen = true;
        const kind: Kind = switch (entry.type) {
            '0', '1' => .file,
            '2' => .link,
            '5' => .folder,
            else => return error.BadCopy,
        };
        if (item.kind != .unknown and item.kind != kind) return error.BadCopy;
        if (item.mode != 0 and kind != .link and item.mode != entry.mode) return error.BadCopy;
        switch (entry.type) {
            '0' => {
                if (!item.is_secret and item.size != entry.size) return error.ChangedFile;
                item.found = try reader.digest();
            },
            '1' => item.found = self.items[self.places.get(entry.link) orelse return error.BadCopy].found orelse return error.BadCopy,
            '2' => if (!item.is_secret) {
                var target: [max_path]u8 = undefined;
                const length = root.readLink(self.io, item.path[1..], &target) catch return error.ChangedFile;
                if (!std.mem.eql(u8, target[0..length], entry.link)) return error.ChangedFile;
            },
            else => {},
        }
        if (item.expected) |*expected| if (item.found) |*found| if (!std.mem.eql(u8, expected, found)) return error.ChangedFile;
    }

    /// The reason that reading the copy stopped. An early end says nothing about the file at hand.
    fn brokenBy(self: *Repack, err: anyerror, read_error: ?anyerror) anyerror {
        if (err != error.EndOfStream and err != error.ReadFailed) return err;
        self.detail = "";
        return read_error orelse error.BadCopy;
    }

    fn checkFiles(self: *Repack, path: []const u8) !void {
        const root = try std.Io.Dir.cwd().openDir(self.io, self.tools.root, .{});
        defer root.close(self.io);
        var child = std.process.spawn(self.io, .{ .argv = &.{ self.tools.deb, "--fsys-tarfile", path }, .stdin = .ignore, .stdout = .pipe, .stderr = .ignore }) catch |err| return if (err == error.FileNotFound) error.NoDpkg else err;
        defer child.kill(self.io);
        var buffer: [64 * 1024]u8 = undefined;
        var output = child.stdout.?.readerStreaming(self.io, &buffer);
        var reader: TarReader = .{ .in = &output.interface };
        var done: u64 = 0;
        const whole = @max(1, self.size());
        while (reader.next() catch |err| return self.brokenBy(err, output.err)) |entry| {
            self.checkEntry(root, &reader, entry) catch |err| return self.brokenBy(err, output.err);
            done += entry.size + block_size;
            self.percent.store(@intCast(@min(100, 70 + done * 30 / whole)), .release);
        }
        // dpkg-deb ends when all is read.
        _ = output.interface.discardRemaining() catch return output.err orelse error.BadCopy;
        if (exitOf(try child.wait(self.io)) != 0) return error.BadCopy;
        for (self.items) |*item| if (!item.is_seen) {
            self.detail = item.path;
            return error.BadCopy;
        };
        self.detail = "";
    }

    /// Reads the finished package back with dpkg-deb: its name and version, its control files, and
    /// each file with its checksum. Nothing may be removed before this has passed.
    pub fn check(self: *Repack) !void {
        const path = try self.folder.realPathFileAlloc(self.io, deb_name, self.arena);
        try self.checkFields(path, &self.facts);
        const control = try self.ask(&.{ self.tools.deb, "--ctrl-tarfile", path });
        if (control.code != 0 or !std.mem.eql(u8, control.output, self.control)) return error.BadCopy;
        try self.checkFiles(path);
    }
};

const testing = std.testing;

test "the owner of a path is one package with a valid name" {
    const path = "/opt/dice/dice";
    try testing.expectEqualStrings("dice", ownerIn("dice: /opt/dice/dice\n", path).?);
    try testing.expectEqualStrings("dice", ownerIn("dice:arm64: /opt/dice/dice\n", path).?);
    for ([_][]const u8{ "", "dice, cup: /opt/dice/dice\n", "dice: /opt/dice/dice.old\n", "dice: /opt/dice/dice\ncup: /opt/dice/dice\n", "diversion by cup from: /opt/dice/dice\ndice: /opt/dice/dice\n", "--force: /opt/dice/dice\n", ": /opt/dice/dice\n", "/opt/dice/dice\n" }) |answer|
        try testing.expectEqual(null, ownerIn(answer, path));
}

test "paths with patterns, ends of lines or steps back are refused" {
    for ([_][]const u8{ "/opt/dice", "/opt/my app/a,b" }) |path| try testing.expect(isPlainPath(path) and isSafePath(path));
    for ([_][]const u8{ "", "/", "opt", "-S", "/opt/*", "/opt/a?", "/opt/[a]", "/opt/a\\b", "/opt/a\nb" }) |path| try testing.expect(!isPlainPath(path));
    for ([_][]const u8{ "", "/", "opt", "/opt/", "/opt//a", "/opt/../etc", "/./opt", "/opt/." }) |path| try testing.expect(!isSafePath(path));
    // A name in a package's list may have any character.
    try testing.expect(isSafePath("/opt/[a]*\\b"));
}

test "the stock launcher is known by its programs and services" {
    for ([_][]const u8{ "/usr/lib/systemd/user/APPLaunch.service", "/usr/share/APPLaunch/bin/Sample-AppLaunch", "/usr/sbin/applaunchd" }) |path| try testing.expect(isLauncherPart(path));
    for ([_][]const u8{ "/usr/share/APPLaunch", "/usr/share/APPLaunch/bin/dice", "/usr/share/APPLaunch/applications/dice.desktop", "/usr/share/doc/for-applaunch" }) |path| try testing.expect(!isLauncherPart(path));
}

test "what apt would remove beside the app" {
    var arena: std.heap.ArenaAllocator = .init(testing.allocator);
    defer arena.deinit();
    const gpa = arena.allocator();
    try testing.expectEqual(0, (try othersIn(gpa, "Reading...\nRemv dice [1.0]\n", "dice")).?.len);
    const others = (try othersIn(gpa, "Remv cup [1.0] [dice:arm64 ]\nRemv dice [1.0]\nPurg box [2]\n", "dice")).?;
    try testing.expectEqual(2, others.len);
    try testing.expectEqualStrings("cup", others[0]);
    try testing.expectEqualStrings("box", others[1]);
    try testing.expectEqual(null, try othersIn(gpa, "Package 'dice' is not installed, so not removed\nRemv dice-tools [1]\n", "dice"));
}

test "the control file keeps the package's own fields" {
    var arena: std.heap.ArenaAllocator = .init(testing.allocator);
    defer arena.deinit();
    const status = "Package: dice\nStatus: install ok installed\nVersion: 1.0\nConfig-Version: 0.9\nConffiles:\n /etc/dice 0123\n /etc/cup 4567\nDepends: libc6\nTriggers-Pending: cup\nDescription: dice\n Status: is a word here.\n";
    try testing.expectEqualStrings("Package: dice\nVersion: 1.0\nDepends: libc6\nDescription: dice\n Status: is a word here.\n", try controlFrom(arena.allocator(), status));
}

test "settings files are found, without those of older versions" {
    try testing.expect(hasSettings("Package: dice\nConffiles:\n /etc/cup 4567 obsolete\n /etc/dice 0123\nDescription: dice\n"));
    try testing.expect(!hasSettings("Package: dice\nConffiles:\n /etc/cup 4567 obsolete\nDescription: dice\n Longer.\n"));
    try testing.expect(!hasSettings("Package: dice\nDescription: dice\n Conffiles: none\n"));
}

test "a broken tar gives an error and never an entry of its own making" {
    var bytes: [8 * block_size]u8 = undefined;
    var out: std.Io.Writer = .fixed(&bytes);
    try writeHeader(&out, "./", 0, 0o755, 0);
    try writeHeader(&out, "./opt/dice", 5, 0o4755, 0);
    try out.writeAll("dice\n");
    try out.splatByteAll(0, block_size - 5 + tar_end);
    const whole = out.buffered();
    var in: std.Io.Reader = .fixed(whole);
    var reader: TarReader = .{ .in = &in };
    try testing.expectEqualStrings("/", (try reader.next()).?.path);
    const dice = (try reader.next()).?;
    try testing.expectEqualStrings("/opt/dice", dice.path);
    try testing.expectEqual(0o4755, dice.mode);
    var sum: [16]u8 = undefined;
    Md5.hash("dice\n", &sum, .{});
    try testing.expectEqualSlices(u8, &sum, &try reader.digest());
    try testing.expectEqual(null, try reader.next());

    var prng: std.Random.DefaultPrng = .init(0x7a2);
    const random = prng.random();
    for (0..2000) |_| {
        var broken: [8 * block_size]u8 = undefined;
        @memcpy(broken[0..whole.len], whole);
        for (0..random.intRangeAtMost(usize, 1, 6)) |_| broken[random.uintLessThan(usize, whole.len)] = random.int(u8);
        in = .fixed(broken[0..random.intRangeAtMost(usize, 1, whole.len)]);
        reader = .{ .in = &in };
        while (reader.next() catch null) |entry| {
            try testing.expect(entry.path.len > 0);
            _ = reader.digest() catch break;
        }
    }
}
