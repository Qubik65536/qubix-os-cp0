//! Where apps keep their files: the home folder, settings, and state.
//!
//! QUBIX_HOME stands in for the home folder, so that a test or a try of an app with sample
//! files never touches the real one. Without it, the folders of the XDG Base Directory
//! specification apply: XDG_CONFIG_HOME, XDG_STATE_HOME and XDG_DATA_HOME when set, else
//! ~/.config, ~/.local/state and ~/.local/share. Qubix files go into a "qubix" folder there.
//!
//!     settings an app keeps    ~/.config/qubix/terminal.conf       config("terminal.conf")
//!     state it can rebuild     ~/.local/state/qubix/editor         state("editor")
//!     data that would be lost  ~/.local/share/qubix/rime           data("rime")

const builtin = @import("builtin");
const std = @import("std");

const Map = std.process.Environ.Map;

fn nonEmpty(text: ?[]const u8) ?[]const u8 {
    const value = text orelse return null;
    return if (value.len == 0) null else value;
}

/// The home folder: QUBIX_HOME, else HOME, else USERPROFILE on Windows. Null when there is
/// none, as for a service with no user.
pub fn home(environment: *const Map) ?[]const u8 {
    return nonEmpty(environment.get("QUBIX_HOME")) orelse nonEmpty(environment.get("HOME")) orelse
        nonEmpty(environment.get("USERPROFILE"));
}

/// The folder of the installed apps: QUBIX_APPS, else the one in HOME, or in USERPROFILE on Windows. QUBIX_HOME
/// doesn't move it. Null without one: then no app is installed. ./qubix and the emulator look in the same place.
pub fn installedApps(allocator: std.mem.Allocator, environment: *const Map) ?[]const u8 {
    if (nonEmpty(environment.get("QUBIX_APPS"))) |folder| return folder;
    const names: []const []const u8 = if (builtin.os.tag == .windows) &.{ "HOME", "USERPROFILE" } else &.{"HOME"};
    for (names) |name| {
        const folder = environment.get(name) orelse continue;
        // A relative one would be another folder for each program, so it counts as none.
        if (std.fs.path.isAbsolute(folder)) return std.fs.path.join(allocator, &.{ folder, ".local", "share", "qubix", "apps" }) catch null;
    }
    return null;
}

/// A file or folder in one of the user's base folders: `variable`'s folder when set, else
/// `fallback` in the home folder. QUBIX_HOME wins over both.
fn inBase(environment: *const Map, variable: []const u8, fallback: []const u8, name: []const u8, buffer: []u8) ?[]const u8 {
    if (nonEmpty(environment.get("QUBIX_HOME"))) |folder|
        return std.fmt.bufPrint(buffer, "{s}/{s}/qubix/{s}", .{ folder, fallback, name }) catch null;
    if (nonEmpty(environment.get(variable))) |folder|
        return std.fmt.bufPrint(buffer, "{s}/qubix/{s}", .{ folder, name }) catch null;
    const folder = home(environment) orelse return null;
    return std.fmt.bufPrint(buffer, "{s}/{s}/qubix/{s}", .{ folder, fallback, name }) catch null;
}

/// A settings file of an app, such as "infrared.conf": what the user chose, kept when the app
/// is updated. Null without a home folder or when the buffer is too small.
pub fn config(environment: *const Map, name: []const u8, buffer: []u8) ?[]const u8 {
    return inBase(environment, "XDG_CONFIG_HOME", ".config", name, buffer);
}

/// A file or folder of state, such as Editor's drafts: what the app keeps for itself and
/// could do without.
pub fn state(environment: *const Map, name: []const u8, buffer: []u8) ?[]const u8 {
    return inBase(environment, "XDG_STATE_HOME", ".local/state", name, buffer);
}

/// A file or folder of the user's data, such as the words that Pinyin learned: what no program
/// can make again.
pub fn data(environment: *const Map, name: []const u8, buffer: []u8) ?[]const u8 {
    return inBase(environment, "XDG_DATA_HOME", ".local/share", name, buffer);
}

/// A file that is only for now, such as the clipboard: in $XDG_RUNTIME_DIR/qubix, which only the user
/// can read and which is gone after a restart. Without that folder, and with QUBIX_HOME, it is with the
/// state. A relative XDG_RUNTIME_DIR counts as unset, as its specification says.
pub fn runtime(environment: *const Map, name: []const u8, buffer: []u8) ?[]const u8 {
    const moved: []const u8 = environment.get("QUBIX_HOME") orelse "";
    if (moved.len == 0) {
        const folder: []const u8 = environment.get("XDG_RUNTIME_DIR") orelse "";
        if (std.fs.path.isAbsolute(folder)) return std.fmt.bufPrint(buffer, "{s}/qubix/{s}", .{ folder, name }) catch null;
    }
    return state(environment, name, buffer);
}

/// The lines that count of a text file with up to `limit` bytes. Read it into a buffer with one byte more, which tells a file
/// that is too long from one that just fits. Of a longer one these are the lines that are whole within the limit: the rest of
/// a line that is cut could make "brightness 100" a 10, or an address another one.
pub fn wholeLines(text: []const u8, limit: usize) []const u8 {
    if (text.len <= limit) return text;
    return text[0 .. std.mem.lastIndexOfAny(u8, text[0..limit], "\r\n") orelse 0];
}

/// How much of user-dirs.dirs is read.
const max_user_dirs = 4096;

/// The folder that a line of user-dirs.dirs gives, such as XDG_MUSIC_DIR="$HOME/Music".
fn userFolder(text: []const u8, name: []const u8, home_folder: []const u8, buffer: []u8) ?[]const u8 {
    var lines = std.mem.tokenizeAny(u8, text, "\r\n");
    while (lines.next()) |raw| {
        const line = std.mem.trim(u8, raw, " \t");
        if (!std.mem.startsWith(u8, line, name) or line.len == name.len or line[name.len] != '=') continue;
        const value = std.mem.trim(u8, line[name.len + 1 ..], "\"");
        const in_home = "$HOME/";
        // The file has a path in the home folder or a whole one, and nothing else.
        if (std.mem.startsWith(u8, value, in_home)) return std.fmt.bufPrint(buffer, "{s}/{s}", .{ home_folder, value[in_home.len..] }) catch null;
        return if (std.mem.startsWith(u8, value, "/") and value.len > 1) std.fmt.bufPrint(buffer, "{s}", .{value}) catch null else null;
    }
    return null;
}

/// The user's folder of music: QUBIX_MUSIC, for samples. Else Music in QUBIX_HOME. Else the one
/// of the XDG user folders, from XDG_MUSIC_DIR or from ~/.config/user-dirs.dirs, or ~/Music.
pub fn music(io: std.Io, environment: *const Map, buffer: []u8) ?[]const u8 {
    if (nonEmpty(environment.get("QUBIX_MUSIC"))) |folder| return folder;
    const home_folder = home(environment) orelse return null;
    if (nonEmpty(environment.get("QUBIX_HOME")) == null) {
        if (nonEmpty(environment.get("XDG_MUSIC_DIR"))) |folder| return folder;
        var path_buffer: [1024]u8 = undefined;
        const path = if (nonEmpty(environment.get("XDG_CONFIG_HOME"))) |folder|
            std.fmt.bufPrint(&path_buffer, "{s}/user-dirs.dirs", .{folder})
        else
            std.fmt.bufPrint(&path_buffer, "{s}/.config/user-dirs.dirs", .{home_folder});
        var text: [max_user_dirs + 1]u8 = undefined;
        if (readFile(io, .cwd(), path catch return null, &text) catch null) |found| {
            if (userFolder(wholeLines(found, max_user_dirs), "XDG_MUSIC_DIR", home_folder, buffer)) |folder| return folder;
        }
    }
    return std.fmt.bufPrint(buffer, "{s}/Music", .{home_folder}) catch null;
}

/// PATH with ~/.local/bin in front, where a user puts programs of their own, such as yaegi. A
/// login shell adds it, but a service starts Qubix without one. Null when nothing changes.
pub fn withUserPrograms(allocator: std.mem.Allocator, environment: *const Map) !?[]const u8 {
    if (builtin.os.tag == .windows) return null;
    const user = nonEmpty(environment.get("HOME")) orelse return null;
    const path = environment.get("PATH") orelse "";
    const folder = try std.fmt.allocPrint(allocator, "{s}/.local/bin", .{user});
    var folders = std.mem.tokenizeScalar(u8, path, ':');
    while (folders.next()) |each| if (std.mem.eql(u8, each, folder)) return null;
    return if (path.len == 0) folder else try std.fmt.allocPrint(allocator, "{s}:{s}", .{ folder, path });
}

/// Makes the folder that holds a file, and the folders above it, so that the file can be
/// written.
pub fn makeParent(io: std.Io, path: []const u8) !void {
    const parent = std.fs.path.dirname(path) orelse return;
    try std.Io.Dir.cwd().createDirPath(io, parent);
}

/// How `openFile` opens a file.
pub const OpenOptions = struct {
    mode: std.Io.Dir.OpenFileOptions.Mode = .read_only,
    /// Without them, a link is no ordinary file.
    follow_symlinks: bool = true,
};

/// Opens whatever has the name without waiting for it, and keeps only an ordinary file.
fn openAtOnce(io: std.Io, folder: std.Io.Dir, path: []const u8, options: OpenOptions) !std.Io.File {
    const file: std.Io.File = if (builtin.os.tag == .windows)
        try folder.openFile(io, path, .{ .mode = options.mode, .allow_directory = false, .follow_symlinks = options.follow_symlinks })
    else
        .{
            .handle = try std.posix.openat(folder.handle, path, .{
                .ACCMODE = switch (options.mode) {
                    .read_only => .RDONLY,
                    .write_only => .WRONLY,
                    .read_write => .RDWR,
                },
                // For an ordinary file it changes nothing.
                .NONBLOCK = true,
                .NOFOLLOW = !options.follow_symlinks,
                .NOCTTY = true,
                .CLOEXEC = true,
            }, 0),
            .flags = .{ .nonblocking = false },
        };
    errdefer file.close(io);
    if ((try file.stat(io)).kind != .file) return error.NotAFile;
    return file;
}

/// Opens an ordinary file that is there already. error.NotAFile says that the name belongs to something
/// else. Use it for each file that an app finds in a folder of the user: a plain open of a named pipe
/// waits until another program writes to it, which may never happen.
pub fn openFile(io: std.Io, folder: std.Io.Dir, path: []const u8, options: OpenOptions) !std.Io.File {
    // Only opening a pipe or a device can already disturb the program that uses it, so this looks first.
    const named = try folder.statFile(io, path, .{ .follow_symlinks = options.follow_symlinks });
    if (named.kind != .file) return error.NotAFile;
    // Something else can have got the name since.
    return openAtOnce(io, folder, path, options);
}

/// Reads an ordinary file into the buffer, as `openFile` opens it. A file that fills the buffer may be longer.
pub fn readFile(io: std.Io, folder: std.Io.Dir, path: []const u8, buffer: []u8) ![]u8 {
    const file = try openFile(io, folder, path, .{});
    defer file.close(io);
    return buffer[0..try file.readPositionalAll(io, buffer, 0)];
}

/// Reads all of an ordinary file, as `openFile` opens it, into memory of its own. One that reaches the limit gives error.StreamTooLong.
pub fn readFileAlloc(io: std.Io, folder: std.Io.Dir, path: []const u8, gpa: std.mem.Allocator, limit: std.Io.Limit) ![]u8 {
    const file = try openFile(io, folder, path, .{});
    defer file.close(io);
    var reader = file.reader(io, &.{});
    return reader.interface.allocRemaining(gpa, limit) catch |err| if (err == error.ReadFailed) reader.err.? else err;
}

/// For the tests of the kit and of apps: named pipes to which no program writes. If an open does wait for
/// one, it goes on after a while, so that the test fails and doesn't hang.
pub const TestPipes = struct {
    io: std.Io,
    began: std.Io.Timestamp,
    rescue: std.process.Child,

    const longest_s = 10;
    /// It writes nothing, but whoever waits for a pipe then finds its end.
    const script = std.fmt.comptimePrint("sleep {d}; for round in 1 2 3 4 5 6 7 8 9; do for pipe; do exec 3<>\"$pipe\"; sleep 0.1; exec 3>&-; done; done", .{longest_s});

    fn start(io: std.Io, command: []const []const u8, pipes: []const []const u8) !std.process.Child {
        var argv: [16][]const u8 = undefined;
        @memcpy(argv[0..command.len], command);
        @memcpy(argv[command.len..][0..pipes.len], pipes);
        return std.process.spawn(io, .{ .argv = argv[0 .. command.len + pipes.len], .stdin = .ignore, .stdout = .ignore, .stderr = .ignore });
    }

    pub fn make(io: std.Io, pipes: []const []const u8) !TestPipes {
        if (builtin.os.tag == .windows) return error.SkipZigTest;
        var maker = try start(io, &.{"mkfifo"}, pipes);
        try std.testing.expectEqual(std.process.Child.Term{ .exited = 0 }, try maker.wait(io));
        return .{ .io = io, .began = std.Io.Clock.awake.now(io), .rescue = try start(io, &.{ "sh", "-c", script, "sh" }, pipes) };
    }

    /// Fails when something has waited for a pipe.
    pub fn expectNoWait(self: *TestPipes) !void {
        self.rescue.kill(self.io);
        try std.testing.expect(self.began.durationTo(std.Io.Clock.awake.now(self.io)).toSeconds() < longest_s);
    }
};

const Permissions = std.Io.File.Permissions;
/// Windows has no such rights: there a file takes those of its folder.
const has_modes = @hasDecl(Permissions, "fromMode");

/// For a new file that only its owner may read, such as a copy of a file that may be private.
pub const private_file: Permissions = if (has_modes) .fromMode(0o600) else .default_file;

/// The permissions for a new file that is to replace the one at a path. Other users get no more than they
/// had, so a private file stays private. Create the new file with them: a change afterwards would leave a
/// moment in which others can open it. Without an old file it is what every new file gets.
pub fn permissionsFor(io: std.Io, folder: std.Io.Dir, path: []const u8) Permissions {
    if (!has_modes) return .default_file;
    const stat = folder.statFile(io, path, .{}) catch |err|
        // What can't be seen may be private.
        return if (err == error.FileNotFound) .default_file else private_file;
    // The owner reads and writes the file in any case, as the app that saves it does.
    return .fromMode(0o600 | (stat.permissions.toMode() & 0o066));
}

/// Gives a file new contents, whole or not at all, and makes its folder. The text goes into a new
/// file beside the old one first, whose random name no other file has, and a rename replaces the old
/// one in a single step. So a failed save leaves the old file, two programs that save at once don't mix
/// their texts, and nothing else in the folder is touched. A private file stays private.
pub fn replaceFile(io: std.Io, path: []const u8, text: []const u8) !void {
    const folder = std.Io.Dir.cwd();
    var file = try folder.createFileAtomic(io, path, .{ .permissions = permissionsFor(io, folder, path), .make_path = true, .replace = true });
    defer file.deinit(io);
    try file.file.writeStreamingAll(io, text);
    try file.replace(io);
}

test "of a text that is too long only whole lines count" {
    for ([_][2][]const u8{
        // The last line needs no end when all of it is there.
        .{ "", "" },               .{ "one\ntwo", "one\ntwo" },  .{ "one\nseven", "one\nseven" }, .{ "one\nfour\n", "one\nfour\n" },
        .{ "one\neleven", "one" }, .{ "one\r\neight", "one\r" }, .{ "one\rtwelve", "one" },       .{ "seventeen", "seventeen" },
        .{ "one hundred", "" },
    }) |case| try std.testing.expectEqualStrings(case[1], wholeLines(case[0], 9));
}

test "settings go to the configuration folder, and QUBIX_HOME wins" {
    var environment: Map = .init(std.testing.allocator);
    defer environment.deinit();
    var buffer: [256]u8 = undefined;
    try std.testing.expectEqual(null, config(&environment, "infrared.conf", &buffer));
    try environment.put("HOME", "/home/pi");
    try std.testing.expectEqualStrings("/home/pi/.config/qubix/infrared.conf", config(&environment, "infrared.conf", &buffer).?);
    try environment.put("XDG_CONFIG_HOME", "/config");
    try std.testing.expectEqualStrings("/config/qubix/infrared.conf", config(&environment, "infrared.conf", &buffer).?);
    try environment.put("QUBIX_HOME", "sample");
    try std.testing.expectEqualStrings("sample/.config/qubix/infrared.conf", config(&environment, "infrared.conf", &buffer).?);
    try std.testing.expectEqualStrings("sample", home(&environment).?);
    // An empty variable counts as unset.
    try environment.put("QUBIX_HOME", "");
    try std.testing.expectEqualStrings("/home/pi", home(&environment).?);
    var small: [8]u8 = undefined;
    try std.testing.expectEqual(null, config(&environment, "infrared.conf", &small));
}

test "the installed apps are in QUBIX_APPS, or in a home folder with a whole path" {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    const allocator = arena.allocator();
    var environment: Map = .init(allocator);
    const usual = try std.fs.path.join(allocator, &.{ "/home/ada", ".local", "share", "qubix", "apps" });
    try std.testing.expectEqual(null, installedApps(allocator, &environment));
    try environment.put("USERPROFILE", "/home/ada");
    // Only Windows names the home folder like this.
    for ([_][]const u8{ "", "ada" }) |none| {
        try environment.put("HOME", none);
        if (builtin.os.tag == .windows) {
            try std.testing.expectEqualStrings(usual, installedApps(allocator, &environment).?);
        } else {
            try std.testing.expectEqual(null, installedApps(allocator, &environment));
        }
    }
    try environment.put("HOME", "/home/ada");
    try environment.put("QUBIX_HOME", "sample");
    try std.testing.expectEqualStrings(usual, installedApps(allocator, &environment).?);
    try environment.put("QUBIX_APPS", "");
    try std.testing.expectEqualStrings(usual, installedApps(allocator, &environment).?);
    try environment.put("QUBIX_APPS", "try/apps");
    try std.testing.expectEqualStrings("try/apps", installedApps(allocator, &environment).?);
}

test "state goes to the state folder" {
    var environment: Map = .init(std.testing.allocator);
    defer environment.deinit();
    var buffer: [256]u8 = undefined;
    try environment.put("HOME", "/home/pi");
    try std.testing.expectEqualStrings("/home/pi/.local/state/qubix/editor", state(&environment, "editor", &buffer).?);
    try environment.put("XDG_STATE_HOME", "/state");
    try std.testing.expectEqualStrings("/state/qubix/editor", state(&environment, "editor", &buffer).?);
    try environment.put("QUBIX_HOME", "/tmp/try");
    try std.testing.expectEqualStrings("/tmp/try/.local/state/qubix/editor", state(&environment, "editor", &buffer).?);
}

test "data goes to the data folder" {
    var environment: Map = .init(std.testing.allocator);
    defer environment.deinit();
    var buffer: [256]u8 = undefined;
    try environment.put("HOME", "/home/pi");
    try std.testing.expectEqualStrings("/home/pi/.local/share/qubix/rime", data(&environment, "rime", &buffer).?);
    try environment.put("XDG_DATA_HOME", "/data");
    try std.testing.expectEqualStrings("/data/qubix/rime", data(&environment, "rime", &buffer).?);
}

test "the music folder is the user's, wherever that is" {
    const text = "# made by the desktop\nXDG_DESKTOP_DIR=\"$HOME/Desktop\"\nXDG_MUSIC_DIR=\"$HOME/Musik\"\n";
    var buffer: [256]u8 = undefined;
    try std.testing.expectEqualStrings("/home/pi/Musik", userFolder(text, "XDG_MUSIC_DIR", "/home/pi", &buffer).?);
    try std.testing.expectEqualStrings("/media/music", userFolder("XDG_MUSIC_DIR=\"/media/music\"", "XDG_MUSIC_DIR", "/home/pi", &buffer).?);
    for ([_][]const u8{ "", "XDG_MUSIC_DIR", "XDG_MUSIC_DIR=\"music\"", "XDG_MUSIC_DIR=\"/\"" }) |line| try std.testing.expectEqual(null, userFolder(line, "XDG_MUSIC_DIR", "/home/pi", &buffer));
    var environment: Map = .init(std.testing.allocator);
    defer environment.deinit();
    const io = std.testing.io;
    try std.testing.expectEqual(null, music(io, &environment, &buffer));
    try environment.put("HOME", "/no/such/home");
    try std.testing.expectEqualStrings("/no/such/home/Music", music(io, &environment, &buffer).?);
    try environment.put("XDG_MUSIC_DIR", "/songs");
    try std.testing.expectEqualStrings("/songs", music(io, &environment, &buffer).?);
    try environment.put("QUBIX_HOME", "sample");
    try std.testing.expectEqualStrings("sample/Music", music(io, &environment, &buffer).?);
    try environment.put("QUBIX_MUSIC", "try");
    try std.testing.expectEqualStrings("try", music(io, &environment, &buffer).?);
}

test "a music folder that is cut off in a long file isn't the user's" {
    const io = std.testing.io;
    var directory = std.testing.tmpDir(.{});
    defer directory.cleanup();
    var path: [128]u8 = undefined;
    var environment: Map = .init(std.testing.allocator);
    defer environment.deinit();
    try environment.put("HOME", "/home/pi");
    try environment.put("XDG_CONFIG_HOME", try std.fmt.bufPrint(&path, ".zig-cache/tmp/{s}", .{directory.sub_path}));
    const line = "\nXDG_MUSIC_DIR=\"$HOME/Mus";
    var text: [max_user_dirs + 4]u8 = @splat('#');
    @memcpy(text[max_user_dirs - line.len ..][0..line.len], line);
    @memcpy(text[max_user_dirs..], "ik\"\n");
    var buffer: [256]u8 = undefined;
    for ([_]struct { usize, []const u8 }{ .{ max_user_dirs, "/home/pi/Mus" }, .{ text.len, "/home/pi/Music" } }) |case| {
        try directory.dir.writeFile(io, .{ .sub_path = "user-dirs.dirs", .data = text[0..case[0]] });
        try std.testing.expectEqualStrings(case[1], music(io, &environment, &buffer).?);
    }
}

test "the user's own programs come first in PATH, once" {
    if (builtin.os.tag == .windows) return error.SkipZigTest;
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    var environment: Map = .init(arena.allocator());
    try environment.put("PATH", "/usr/bin:/bin");
    try std.testing.expectEqual(null, try withUserPrograms(arena.allocator(), &environment));
    try environment.put("HOME", "/home/pi");
    const path = (try withUserPrograms(arena.allocator(), &environment)).?;
    try std.testing.expectEqualStrings("/home/pi/.local/bin:/usr/bin:/bin", path);
    try environment.put("PATH", path);
    try std.testing.expectEqual(null, try withUserPrograms(arena.allocator(), &environment));
}

test "the folder of a file is made" {
    const io = std.testing.io;
    var directory = std.testing.tmpDir(.{});
    defer directory.cleanup();
    var folder: [1024]u8 = undefined;
    const root = folder[0..try directory.dir.realPathFile(io, ".", &folder)];
    var buffer: [1100]u8 = undefined;
    const path = try std.fmt.bufPrint(&buffer, "{s}/.config/qubix/keyboard.conf", .{root});
    try makeParent(io, path);
    try directory.dir.writeFile(io, .{ .sub_path = ".config/qubix/keyboard.conf", .data = "x" });
}

test "a save replaces its own file, and leaves its neighbours alone" {
    const io = std.testing.io;
    var directory = std.testing.tmpDir(.{ .iterate = true });
    defer directory.cleanup();
    var folder: [std.fs.max_path_bytes]u8 = undefined;
    const length = try directory.dir.realPathFile(io, ".", &folder);
    var buffer: [std.fs.max_path_bytes]u8 = undefined;
    const path = try std.fmt.bufPrint(&buffer, "{s}/app/list.conf", .{folder[0..length]});
    try replaceFile(io, path, "one");
    // The user's own draft, with a name that a save could want.
    try directory.dir.writeFile(io, .{ .sub_path = "app/list.conf.new", .data = "a draft" });
    try replaceFile(io, path, "two");
    var text: [16]u8 = undefined;
    try std.testing.expectEqualStrings("two", try directory.dir.readFile(io, "app/list.conf", &text));
    try std.testing.expectEqualStrings("a draft", try directory.dir.readFile(io, "app/list.conf.new", &text));
    // A folder can't be replaced, and the failed save leaves nothing behind.
    try directory.dir.createDirPath(io, "app/taken/inside");
    const taken = try std.fmt.bufPrint(&buffer, "{s}/app/taken", .{folder[0..length]});
    if (replaceFile(io, taken, "three")) return error.TestUnexpectedResult else |_| {}
    var app = try directory.dir.openDir(io, "app", .{ .iterate = true });
    defer app.close(io);
    var entries = app.iterate();
    var count: usize = 0;
    while (try entries.next(io)) |_| count += 1;
    try std.testing.expectEqual(3, count);
}

test "a save never gives other users more than they had" {
    if (!has_modes) return error.SkipZigTest;
    const io = std.testing.io;
    var directory = std.testing.tmpDir(.{});
    defer directory.cleanup();
    var folder: [std.fs.max_path_bytes]u8 = undefined;
    const length = try directory.dir.realPathFile(io, ".", &folder);
    var buffer: [std.fs.max_path_bytes]u8 = undefined;
    const path = try std.fmt.bufPrint(&buffer, "{s}/list.conf", .{folder[0..length]});
    // What a new file gets here depends on the umask, so an ordinary file is compared with one.
    try directory.dir.writeFile(io, .{ .sub_path = "ordinary", .data = "" });
    const ordinary = (try directory.dir.statFile(io, "ordinary", .{})).permissions.toMode() & 0o777;
    try replaceFile(io, path, "new");
    try std.testing.expectEqual(ordinary, (try directory.dir.statFile(io, "list.conf", .{})).permissions.toMode() & 0o777);
    for ([_][2]std.posix.mode_t{ .{ 0o600, 0o600 }, .{ 0o640, 0o640 & ordinary }, .{ 0o400, 0o600 }, .{ 0o777, ordinary } }) |modes| {
        const before, const after = modes;
        try directory.dir.setFilePermissions(io, "list.conf", .fromMode(before), .{});
        // The temporary file has these rights from its first byte.
        try std.testing.expectEqual(0, permissionsFor(io, .cwd(), path).toMode() & 0o066 & ~before);
        try replaceFile(io, path, "saved");
        try std.testing.expectEqual(after, (try directory.dir.statFile(io, "list.conf", .{})).permissions.toMode() & 0o777);
    }
    // Behind a link, the private file is meant. A link to nothing is no file.
    try directory.dir.writeFile(io, .{ .sub_path = "secret", .data = "", .flags = .{ .permissions = .fromMode(0o600) } });
    try directory.dir.symLink(io, "secret", "link", .{});
    try std.testing.expectEqual(0o600, permissionsFor(io, directory.dir, "link").toMode());
    try directory.dir.deleteFile(io, "secret");
    try std.testing.expectEqual(Permissions.default_file, permissionsFor(io, directory.dir, "link"));
}

test "only an ordinary file is opened, and a pipe is never waited for" {
    const io = std.testing.io;
    var directory = std.testing.tmpDir(.{});
    defer directory.cleanup();
    const folder = directory.dir;
    var buffer: [16]u8 = undefined;
    try folder.writeFile(io, .{ .sub_path = "notes", .data = "mine" });
    try std.testing.expectEqualStrings("mine", try readFile(io, folder, "notes", &buffer));
    try std.testing.expectEqualStrings("mi", try readFile(io, folder, "notes", buffer[0..2]));
    try std.testing.expectError(error.FileNotFound, readFile(io, folder, "gone", &buffer));
    try folder.createDirPath(io, "inside");
    try std.testing.expectError(error.NotAFile, openFile(io, folder, "inside", .{}));
    const file = try openFile(io, folder, "notes", .{ .mode = .read_write });
    try file.writePositionalAll(io, "M", 0);
    file.close(io);
    try std.testing.expectEqualStrings("Mine", try readFile(io, folder, "notes", &buffer));
    const all = try readFileAlloc(io, folder, "notes", std.testing.allocator, .limited(5));
    defer std.testing.allocator.free(all);
    try std.testing.expectEqualStrings("Mine", all);
    try std.testing.expectError(error.StreamTooLong, readFileAlloc(io, folder, "notes", std.testing.allocator, .limited(3)));
    if (builtin.os.tag == .windows) return;
    var path: [128]u8 = undefined;
    var pipes: TestPipes = try .make(io, &.{try std.fmt.bufPrint(&path, ".zig-cache/tmp/{s}/pipe", .{directory.sub_path})});
    try folder.symLink(io, "pipe", "to-pipe", .{});
    try folder.symLink(io, "notes", "to-notes", .{});
    const problems = .{
        openFile(io, folder, "pipe", .{}),
        openFile(io, folder, "to-pipe", .{}),
        // It got the name after the look.
        openAtOnce(io, folder, "pipe", .{}),
        openAtOnce(io, folder, "to-pipe", .{}),
        openFile(io, folder, "to-notes", .{ .follow_symlinks = false }),
        readFileAlloc(io, folder, "pipe", std.testing.allocator, .limited(5)),
    };
    try pipes.expectNoWait();
    inline for (problems) |problem| try std.testing.expectError(error.NotAFile, problem);
    try std.testing.expectEqualStrings("Mine", try readFile(io, folder, "to-notes", &buffer));
}
