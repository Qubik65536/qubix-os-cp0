//! Desktop entries: the files that name the installed official apps, with the command and the picture
//! of each. They are read as the Desktop Entry Specification of freedesktop.org says, without a shell.
//!
//! The folder is QUBIX_DESKTOP_ENTRIES, or on Linux the one of the stock launcher. The programs
//! start in the folder that it lies in.

const builtin = @import("builtin");
const std = @import("std");
const kit = @import("kit");
const apps = @import("apps.zig");
const Strings = @import("strings.zig").Strings;

const App = apps.App;
const Picture = kit.picture.Picture;

/// Only Linux can run these apps.
const default_folder: ?[]const u8 = if (builtin.os.tag == .linux) "/usr/share/APPLaunch/applications" else null;
const suffix = ".desktop";
/// The longest file that is read. An entry with its name in many languages has a few KB.
const max_file = 32 * 1024;

const Error = error{ NoCommand, UnclosedQuote, TooManyArguments, InvalidCommand, InvalidName, NotAnApp } || std.mem.Allocator.Error;

/// The folder of the desktop entries, or null where there is none.
pub fn folderPath(environment: *const std.process.Environ.Map) ?[]const u8 {
    return environment.get("QUBIX_DESKTOP_ENTRIES") orelse default_folder;
}

/// The value of a key in the group [Desktop Entry], as it is written there.
pub fn valueOf(text: []const u8, key: []const u8) ?[]const u8 {
    var in_group = false;
    var lines = std.mem.tokenizeAny(u8, text, "\r\n");
    while (lines.next()) |whole| {
        const line = std.mem.trim(u8, whole, " \t");
        if (line.len == 0 or line[0] == '#') continue;
        if (line[0] == '[') {
            // The groups after it describe actions, with names and commands of their own.
            if (in_group) return null;
            in_group = std.mem.eql(u8, line, "[Desktop Entry]");
            continue;
        }
        if (!in_group) continue;
        const equals = std.mem.indexOfScalar(u8, line, '=') orelse continue;
        if (std.mem.eql(u8, std.mem.trimEnd(u8, line[0..equals], " \t"), key)) return std.mem.trimStart(u8, line[equals + 1 ..], " \t");
    }
    return null;
}

fn isTrue(text: []const u8, key: []const u8) bool {
    return std.mem.eql(u8, valueOf(text, key) orelse return false, "true");
}

/// A string value with its escapes resolved. This comes before the quotes of a command.
fn unescape(arena: std.mem.Allocator, value: []const u8) Error![]const u8 {
    const buffer = try arena.alloc(u8, value.len);
    var length: usize = 0;
    var index: usize = 0;
    while (index < value.len) : (index += 1) {
        const escaped: ?u8 = if (value[index] != '\\' or index + 1 == value.len) null else switch (value[index + 1]) {
            's' => ' ',
            'n' => '\n',
            't' => '\t',
            'r' => '\r',
            '\\' => '\\',
            else => null,
        };
        buffer[length] = escaped orelse value[index];
        length += 1;
        if (escaped != null) index += 1;
    }
    return buffer[0..length];
}

/// The program and the arguments of a command. Field codes, such as %U for the files to open, are
/// left out, since Home opens an app without any.
fn split(arena: std.mem.Allocator, command: []const u8) Error![]const []const u8 {
    // It would end the word early for Linux.
    if (std.mem.indexOfScalar(u8, command, 0) != null) return error.InvalidCommand;
    var words: std.ArrayList([]const u8) = .empty;
    var word: std.ArrayList(u8) = .empty;
    // Quotes make a word also when nothing is between them.
    var has_word = false;
    var is_quoted = false;
    var index: usize = 0;
    while (index <= command.len) : (index += 1) {
        const at_end = index == command.len;
        if (at_end and is_quoted) return error.UnclosedQuote;
        if (at_end or (!is_quoted and std.ascii.isWhitespace(command[index]))) {
            if (!has_word) continue;
            if (words.items.len > kit.max_arguments) return error.TooManyArguments;
            try words.append(arena, try word.toOwnedSlice(arena));
            has_word = false;
            continue;
        }
        switch (command[index]) {
            '"' => {
                is_quoted = !is_quoted;
                has_word = true;
                continue;
            },
            '%' => {
                const next: u8 = if (index + 1 < command.len) command[index + 1] else ' ';
                if (next == '%' or std.ascii.isAlphabetic(next)) index += 1;
                if (next != '%') continue;
            },
            // Between quotes it only stands before these four, and else for itself.
            '\\' => if (index + 1 < command.len and (!is_quoted or std.mem.indexOfScalar(u8, "\"`$\\", command[index + 1]) != null)) {
                index += 1;
            },
            else => {},
        }
        try word.append(arena, command[index]);
        has_word = true;
    }
    if (words.items.len == 0 or words.items[0].len == 0) return error.NoCommand;
    return words.items;
}

fn appendQuoted(arena: std.mem.Allocator, line: *std.ArrayList(u8), word: []const u8) Error!void {
    try line.append(arena, '\'');
    for (word) |character| if (character == '\'') try line.appendSlice(arena, "'\\''") else try line.append(arena, character);
    try line.append(arena, '\'');
}

/// The words as one command line for the shell in Terminal, which starts in the home folder.
fn commandLine(arena: std.mem.Allocator, words: []const []const u8, folder: []const u8) Error![]const u8 {
    var line: std.ArrayList(u8) = .empty;
    try line.appendSlice(arena, "cd ");
    try appendQuoted(arena, &line, folder);
    try line.appendSlice(arena, " && exec");
    for (words) |word| {
        try line.append(arena, ' ');
        try appendQuoted(arena, &line, word);
    }
    return line.items;
}

/// The kit's icon for an app's categories. The first line that has one of them counts, so those
/// that say more come before the main categories.
fn iconOf(categories: []const u8) kit.Icon {
    const known = [_]struct { []const u8, kit.Icon }{
        .{ "TerminalEmulator", .terminal },
        .{ "FileManager", .files },
        .{ "TextEditor", .editor },
        .{ "Calculator", .calculator },
        .{ "Settings", .settings },
        .{ "Recorder", .recorder },
        .{ "Photography", .camera },
        .{ "Chat", .messages },
        .{ "InstantMessaging", .messages },
        .{ "HamRadio", .listener },
        .{ "Electronics", .sensors },
        .{ "Game", .trace },
        .{ "Music", .music },
        .{ "AudioVideo", .music },
        .{ "Audio", .music },
        .{ "Video", .tracker },
        .{ "Graphics", .drawing },
        .{ "Office", .editor },
        .{ "Education", .recipes },
        .{ "Science", .sensors },
        .{ "Development", .python },
        .{ "Network", .network },
        .{ "System", .tools },
        .{ "Utility", .tools },
    };
    for (known) |entry| {
        var names = std.mem.tokenizeAny(u8, categories, "; ");
        while (names.next()) |name| if (std.mem.eql(u8, name, entry[0])) return entry[1];
    }
    return .apps;
}

/// The kit's icon for an entry, for an app without a picture.
pub fn iconIn(text: []const u8) kit.Icon {
    return iconOf(valueOf(text, "Categories") orelse "");
}

/// Where the picture of an app is, if its entry names one: at a path from the folder that programs
/// start in, or by its name alone among the pictures there.
fn picturePath(arena: std.mem.Allocator, text: []const u8, folder: []const u8) Error!?[]const u8 {
    const value = try unescape(arena, valueOf(text, "Icon") orelse return null);
    if (value.len == 0) return null;
    // Such a path is a mistake, and a zero would end it early for Linux.
    for (value) |character| if (std.ascii.isControl(character)) return null;
    if (std.fs.path.isAbsolute(value)) return value;
    if (std.mem.indexOfScalar(u8, value, '/') != null) return try std.fs.path.join(arena, &.{ folder, value });
    return try std.fs.path.join(arena, &.{ folder, "share", "images", value });
}

/// The name for the tile, on one line. Without a usable one it is the name of the file.
fn nameOf(arena: std.mem.Allocator, text: []const u8, stem: []const u8) Error![]const u8 {
    const name = try arena.dupe(u8, try unescape(arena, valueOf(text, "Name") orelse ""));
    for (name) |*character| if (std.ascii.isControl(character.*)) {
        character.* = ' ';
    };
    const shown = std.mem.trim(u8, name, " ");
    return kit.utf8.cut(if (shown.len == 0 or !std.unicode.utf8ValidateSlice(shown)) stem else shown, apps.max_name);
}

/// Some editors on Windows start a file with a byte order mark.
fn withoutMark(text: []const u8) []const u8 {
    return std.mem.cutPrefix(u8, text, "\u{FEFF}") orelse text;
}

/// The app of an entry, or null for one that isn't meant to be shown. `stem` is the name of its file
/// without .desktop, and `folder` where its program starts. One with Terminal=true has a command
/// line for Terminal and no program yet.
fn parse(arena: std.mem.Allocator, text: []const u8, stem: []const u8, folder: []const u8) Error!?App {
    if (isTrue(text, "NoDisplay") or isTrue(text, "Hidden")) return null;
    if (valueOf(text, "Type")) |kind| if (!std.mem.eql(u8, kind, "Application")) return error.NotAnApp;
    // home.conf keeps the id in a list, so it has to come back from there as it was.
    if (stem.len == 0 or std.mem.trim(u8, stem, " ,").len != stem.len) return error.InvalidName;
    for (stem) |character| if (std.ascii.isControl(character)) return error.InvalidName;
    const id = try std.mem.concat(arena, u8, &.{ apps.official_prefix, stem });
    if (id.len > apps.max_id) return error.InvalidName;
    const words = try split(arena, try unescape(arena, valueOf(text, "Exec") orelse return error.NoCommand));
    var app: App = .{
        .id = id,
        .name = try nameOf(arena, text, stem),
        .icon = iconIn(text),
    };
    if (isTrue(text, "Terminal")) {
        app.argument = try commandLine(arena, words, folder);
        // As the shell in Terminal does.
        app.background = true;
    } else {
        app.program = words[0];
        app.arguments = words[1..];
        app.folder = folder;
        app.foreign = true;
    }
    return app;
}

fn byName(_: void, one: App, other: App) bool {
    return switch (std.ascii.orderIgnoreCase(one.name, other.name)) {
        .lt => true,
        .gt => false,
        .eq => std.mem.lessThan(u8, one.id, other.id),
    };
}

/// The tile that opens Qubix from the stock launcher.
const own_entry = "qubix.desktop";

/// The official apps, in order of name.
pub const Entries = struct {
    list: [apps.max_installed]App = undefined,
    count: usize = 0,
    /// The pictures of the apps. Two sets, as Home shows the list before while the next is read.
    pictures: [2][apps.max_installed]Picture = undefined,
    set: u1 = 0,
    /// Where the pictures are that the entries name, also those that aren't there.
    picture_paths: [apps.max_installed][]const u8 = undefined,
    picture_count: usize = 0,
    /// What tells the files that were read from any others: their names, sizes and times. Null when the
    /// folder wasn't there.
    seen: ?u64 = null,

    const Found = struct { app: App, picture_path: ?[]const u8 };

    /// What changes when a file does, without reading it.
    fn fingerprint(name: []const u8, stat: ?std.Io.File.Stat) u64 {
        var hasher: std.hash.Wyhash = .init(0);
        hasher.update(name);
        if (stat) |found| std.hash.autoHash(&hasher, .{ found.size, found.inode, found.mtime.nanoseconds, found.ctime.nanoseconds });
        return hasher.final();
    }

    fn isEntry(name: []const u8) bool {
        // Also passes over templates, whose names go on after .desktop, and the tile that opens Qubix
        // from the stock launcher.
        return std.mem.endsWith(u8, name, suffix) and !std.mem.eql(u8, name, own_entry);
    }

    /// The fingerprint of all entries. A sum, as a folder gives its files in any order.
    fn entryFiles(io: std.Io, folder: std.Io.Dir) u64 {
        var sum: u64 = 0;
        var files = folder.iterate();
        while (files.next(io) catch null) |file| {
            if (isEntry(file.name)) sum +%= fingerprint(file.name, folder.statFile(io, file.name, .{}) catch null);
        }
        return sum;
    }

    fn pictureFile(io: std.Io, path: []const u8) u64 {
        return fingerprint(path, std.Io.Dir.cwd().statFile(io, path, .{}) catch null);
    }

    /// The fingerprint of the pictures that the last entries name.
    fn pictureFiles(self: *const Entries, io: std.Io) u64 {
        var sum: u64 = 0;
        for (self.picture_paths[0..self.picture_count]) |path| sum +%= pictureFile(io, path);
        return sum;
    }

    /// The app with texts that stay.
    fn kept(strings: *Strings, gpa: std.mem.Allocator, app: App) !App {
        var own = app;
        own.id = try strings.keep(gpa, app.id);
        own.name = try strings.keep(gpa, app.name);
        if (app.program) |program| own.program = try strings.keep(gpa, program);
        if (app.argument) |argument| own.argument = try strings.keep(gpa, argument);
        own.arguments = try strings.keepList(gpa, app.arguments);
        if (app.folder) |folder| own.folder = try strings.keep(gpa, folder);
        return own;
    }

    /// Reads one file, if it is an entry.
    fn read(arena: std.mem.Allocator, io: std.Io, folder: std.Io.Dir, file: []const u8, start_folder: []const u8) !?Found {
        // Reading a pipe would wait for ever.
        const stat = try folder.statFile(io, file, .{});
        if (stat.kind != .file) return null;
        var buffer: [max_file]u8 = undefined;
        if (stat.size >= buffer.len) return error.FileTooBig;
        const stem = try arena.dupe(u8, file[0 .. file.len - suffix.len]);
        const text = withoutMark(try folder.readFile(io, file, &buffer));
        const app = try parse(arena, text, stem, start_folder) orelse return null;
        return .{ .app = app, .picture_path = try picturePath(arena, text, start_folder) };
    }

    /// Puts an app into the list, with its picture. Without a readable one its tile has the icon for
    /// its categories.
    fn add(self: *Entries, gpa: std.mem.Allocator, io: std.Io, strings: *Strings, loader: ?*kit.picture.Loader, found: Found) !void {
        const app = &self.list[self.count];
        app.* = try kept(strings, gpa, found.app);
        const place = &self.pictures[self.set][self.count];
        self.count += 1;
        const path = try strings.keep(gpa, found.picture_path orelse return);
        self.picture_paths[self.picture_count] = path;
        self.picture_count += 1;
        place.* = (loader orelse return).load(io, path) catch |err| {
            std.log.info("no picture for {s}: {s}: {t}", .{ app.id, path, err });
            return;
        };
        app.picture = place;
    }

    /// Reads the entries when one of them, or a picture, has changed since the last time, as when a
    /// package is installed, updated or removed. One that can't be read is left out, and the log says
    /// why. Without the folder there are no apps. The strings live as long as `gpa`, and the pictures
    /// until the entries have been read twice more.
    pub fn refresh(self: *Entries, gpa: std.mem.Allocator, scratch: std.mem.Allocator, io: std.Io, environment: *const std.process.Environ.Map, strings: *Strings) void {
        const path = folderPath(environment) orelse return;
        var folder = std.Io.Dir.cwd().openDir(io, path, .{ .iterate = true }) catch {
            self.count = 0;
            self.picture_count = 0;
            self.seen = null;
            return;
        };
        defer folder.close(io);
        // Taken before reading, so that a change meanwhile is seen the next time.
        const entry_files = entryFiles(io, folder);
        if (self.seen) |seen| if (seen == entry_files +% self.pictureFiles(io)) return;
        var picture_files: u64 = 0;
        self.count = 0;
        self.picture_count = 0;
        self.set +%= 1;
        // Only needed now, so its memory goes back.
        const loader = std.heap.page_allocator.create(kit.picture.Loader) catch null;
        defer if (loader) |made| std.heap.page_allocator.destroy(made);
        const start_folder = std.fs.path.dirname(path) orelse ".";
        var files = folder.iterate();
        while (files.next(io) catch null) |file| {
            if (!isEntry(file.name)) continue;
            const found = read(scratch, io, folder, file.name, start_folder) catch |err| {
                std.log.info("left out the app in {s}/{s}: {t}", .{ path, file.name, err });
                continue;
            } orelse continue;
            if (self.count == self.list.len) {
                std.log.info("left out the app in {s}/{s}: Home has {d} already", .{ path, file.name, self.list.len });
                continue;
            }
            if (found.picture_path) |picture| picture_files +%= pictureFile(io, picture);
            self.add(gpa, io, strings, loader, found) catch continue;
        }
        self.seen = entry_files +% picture_files;
        std.mem.sort(App, self.list[0..self.count], {}, byName);
    }

    pub fn all(self: *const Entries) []const App {
        return self.list[0..self.count];
    }
};

const testing = std.testing;

fn expectWords(expected: []const []const u8, command: []const u8) !void {
    var arena: std.heap.ArenaAllocator = .init(testing.allocator);
    defer arena.deinit();
    const words = try split(arena.allocator(), try unescape(arena.allocator(), command));
    try testing.expectEqual(expected.len, words.len);
    for (expected, words) |wanted, word| try testing.expectEqualStrings(wanted, word);
}

fn expectNoWords(expected: Error, command: []const u8) !void {
    var arena: std.heap.ArenaAllocator = .init(testing.allocator);
    defer arena.deinit();
    try testing.expectError(expected, split(arena.allocator(), command));
}

test "a command is split at spaces outside quotes, and nothing in it is for a shell" {
    try expectWords(&.{"/opt/pet/pet"}, "/opt/pet/pet");
    try expectWords(&.{ "/usr/bin/sudo", "-n", "--", "/opt/pet/pet" }, "/usr/bin/sudo -n -- /opt/pet/pet");
    try expectWords(&.{ "/opt/my pet/pet", "", "a b" }, "  \"/opt/my pet/pet\"\t\"\"  \"a b\" ");
    try expectWords(&.{ "pet", "--name=a b" }, "pet --name=\"a b\"");
    try expectWords(&.{ "pet", "$HOME;", "&&", "*", "'a", "b'" }, "pet $HOME; && * 'a b'");
    // Escaped twice: once as a string, once between quotes.
    try expectWords(&.{ "pet", "\"$`\\", "\\x" }, "pet \"\\\\\"\\\\$\\\\`\\\\\\\\\" \"\\\\x\"");
    try expectWords(&.{ "my pet", "a b" }, "my\\\\ pet a\\\\\\sb");
}

test "field codes are left out, and %% is a percent sign" {
    try expectWords(&.{ "pet", "--file=", "100%", "x" }, "pet %U --file=%f 100%% %i \"%c\"x%k");
    try expectWords(&.{ "pet", "a" }, "pet a%");
    try expectWords(&.{"pet"}, "pet %");
    try expectWords(&.{ "pet", "100", "a b" }, "pet 100% \"a b%\"");
}

test "a broken command is refused" {
    const most: [kit.max_arguments][2]u8 = @splat(" a".*);
    try expectNoWords(error.UnclosedQuote, "pet \"a b");
    try expectNoWords(error.UnclosedQuote, "pet \"a %");
    try expectNoWords(error.NoCommand, "");
    try expectNoWords(error.NoCommand, "  %U ");
    try expectNoWords(error.NoCommand, "\"\" a");
    try expectNoWords(error.InvalidCommand, "pet a\x00b");
    try expectNoWords(error.TooManyArguments, "pet a" ++ @as(*const [2 * kit.max_arguments]u8, @ptrCast(&most)));
    const words: [kit.max_arguments][]const u8 = @splat("a");
    try expectWords(&([_][]const u8{"pet"} ++ words), "pet" ++ @as(*const [2 * kit.max_arguments]u8, @ptrCast(&most)));
}

fn parsed(arena: std.mem.Allocator, text: []const u8) Error!?App {
    return parse(arena, withoutMark(text), "star-chart", "/share/launcher");
}

test "an entry becomes an app with an id of its own" {
    var arena: std.heap.ArenaAllocator = .init(testing.allocator);
    defer arena.deinit();
    const app = (try parsed(arena.allocator(), "\u{FEFF}# made up\r\n[Desktop Entry]\r\nType = Application\r\nName[de]=Sternkarte\r\nName = Star\\sChart \r\n" ++
        "Exec=/opt/star/chart %U --night\r\nIcon=share/images/star.png\r\nCategories=Utility;Science;\r\nTerminal=false\r\n" ++
        "[Desktop Action new]\r\nName=New\r\nExec=/opt/star/new\r\n")).?;
    try testing.expectEqualStrings("official:star-chart", app.key());
    try testing.expectEqualStrings("Star Chart", app.name);
    try testing.expectEqual(kit.Icon.sensors, app.icon);
    try testing.expectEqual(null, app.kind);
    const program = app.launch().?;
    try testing.expect(program.foreign and !program.background);
    try testing.expectEqualStrings("/opt/star/chart", program.path);
    try testing.expectEqual(1, program.arguments.len);
    try testing.expectEqualStrings("--night", program.arguments[0]);
    try testing.expectEqualStrings("/share/launcher", program.folder.?);
    try testing.expectEqualStrings("official:star-chart", program.name.?);
}

test "an entry for a terminal has a command line for Terminal" {
    var arena: std.heap.ArenaAllocator = .init(testing.allocator);
    defer arena.deinit();
    const app = (try parsed(arena.allocator(), "[Desktop Entry]\nName=Log\nExec=/usr/bin/tail -f \"it's a log\"\nTerminal=true\n")).?;
    try testing.expectEqualStrings("cd '/share/launcher' && exec '/usr/bin/tail' '-f' 'it'\\''s a log'", app.argument.?);
    try testing.expect(!app.foreign and app.background and app.program == null);
}

test "entries that aren't for Home are passed over, and broken ones are refused" {
    var arena: std.heap.ArenaAllocator = .init(testing.allocator);
    defer arena.deinit();
    const gpa = arena.allocator();
    const start = "[Desktop Entry]\nName=Pet\n";
    try testing.expectEqual(null, try parsed(gpa, start ++ "Exec=pet\nNoDisplay=true\n"));
    try testing.expectEqual(null, try parsed(gpa, start ++ "Exec=pet\nHidden=true\n"));
    try testing.expect(try parsed(gpa, start ++ "Exec=pet\nHidden=false\n") != null);
    try testing.expectError(error.NotAnApp, parsed(gpa, start ++ "Exec=pet\nType=Link\n"));
    for ([_][]const u8{ "", "\x00\xff[", "=\n[]\n=x", "Name=Pet\nExec=pet\n", start, "[Other]\nExec=pet\n", start ++ "[Other]\nExec=pet\n" }) |text| {
        try testing.expectError(error.NoCommand, parsed(gpa, text));
    }
    for ([_][]const u8{ "", " pet", "pet,", "a\nb", &@as([250]u8, @splat('p')) }) |stem| {
        try testing.expectError(error.InvalidName, parse(gpa, start ++ "Exec=pet\n", stem, "/"));
    }
}

test "a missing, broken or very long name still gives a tile a name" {
    var arena: std.heap.ArenaAllocator = .init(testing.allocator);
    defer arena.deinit();
    for ([_]struct { []const u8, []const u8 }{
        .{ "", "star-chart" },
        .{ "Name=\n", "star-chart" },
        .{ "Name=\\n\\t\n", "star-chart" },
        .{ "Name=\xff\xfe\n", "star-chart" },
        .{ "Name=Two\\nlines\n", "Two lines" },
        .{ "Name=" ++ @as([200]u8, @splat('n')) ++ "\n", &@as([apps.max_name]u8, @splat('n')) },
    }) |case| {
        const text = try std.mem.concat(arena.allocator(), u8, &.{ "[Desktop Entry]\nExec=pet\n", case[0] });
        try testing.expectEqualStrings(case[1], (try parsed(arena.allocator(), text)).?.name);
    }
}

test "the icon follows the category that says the most" {
    try testing.expectEqual(kit.Icon.trace, iconOf("Game;"));
    try testing.expectEqual(kit.Icon.calculator, iconOf("Utility;Calculator"));
    try testing.expectEqual(kit.Icon.apps, iconOf(""));
    try testing.expectEqual(kit.Icon.apps, iconOf("X-Unheard-Of;;"));
}

test "a picture is found by its path or by its name" {
    var arena: std.heap.ArenaAllocator = .init(testing.allocator);
    defer arena.deinit();
    const separator = std.fs.path.sep_str;
    for ([_]struct { []const u8, ?[]const u8 }{
        .{ "Icon=share/images/star.png\n", "/share/launcher" ++ separator ++ "share/images/star.png" },
        .{ "Icon=my\\sstar.png\n", "/share/launcher" ++ separator ++ "share" ++ separator ++ "images" ++ separator ++ "my star.png" },
        .{ "Icon=/opt/star/star.png\n", "/opt/star/star.png" },
        .{ "Icon=\n", null },
        .{ "", null },
        .{ "Icon=a\x00b.png\n", null },
        .{ "Icon=a\\nb.png\n", null },
    }) |case| {
        const text = try std.mem.concat(arena.allocator(), u8, &.{ "[Desktop Entry]\n", case[0] });
        const path = try picturePath(arena.allocator(), text, "/share/launcher");
        if (case[1]) |expected| try testing.expectEqualStrings(expected, path.?) else try testing.expectEqual(null, path);
    }
}

test "random bytes never break the reader" {
    var arena: std.heap.ArenaAllocator = .init(testing.allocator);
    defer arena.deinit();
    var prng: std.Random.DefaultPrng = .init(0xde5c);
    const random = prng.random();
    const parts = [_][]const u8{ "[Desktop Entry]", "Exec=", "Name=", "Terminal=true", "\n", "\r\n", "\\", "\"", "%", "%U", " ", "=", "[", "]", "#", ";", "pet", "\x00", "\xff", "Categories=Game" };
    for (0..3000) |_| {
        var text: std.ArrayList(u8) = .empty;
        if (random.boolean()) try text.appendSlice(arena.allocator(), "[Desktop Entry]\nExec=");
        for (0..random.uintLessThan(usize, 30)) |_| try text.appendSlice(arena.allocator(), parts[random.uintLessThan(usize, parts.len)]);
        const app = parsed(arena.allocator(), text.items) catch continue orelse continue;
        try testing.expect(app.name.len > 0 and app.name.len <= apps.max_name);
        if (app.program) |program| try testing.expect(program.len > 0) else try testing.expect(app.argument != null);
        _ = arena.reset(.retain_capacity);
    }
}
