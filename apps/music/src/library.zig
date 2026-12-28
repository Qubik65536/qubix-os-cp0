//! The library: the songs in the user's Music folder and the folders in it, sorted by artist,
//! album and track.
//!
//! Reading a large folder takes longer than a frame may, so work does a little on each tick. What
//! was read is kept in a file. The next start shows the list from there at once, looks through the
//! folder again, and reads only the songs that are new or have changed. A link in the folder isn't
//! followed: what it leads to is outside, or is found by its own name.

const builtin = @import("builtin");
const std = @import("std");
const kit = @import("kit");
const tags = @import("tags.zig");

const Dir = std.Io.Dir;

/// The most songs the library holds. The rest of a larger folder is left out, and it says so.
pub const max_songs = 5000;
const max_folders = 2000;
/// Folders in folders, down to this many.
const max_depth = 10;
/// Room for the paths and the tags of the songs.
const max_text = 2 << 20;
/// How long one call of work may take. One slow file can still take longer.
const slice_ms = 12;
const probe_ms = 20_000;
/// The first line of the file with what was read. Another version is read anew.
const cache_header = "qubix music 1";

/// A piece of the text of a list.
const Piece = struct { start: u32 = 0, length: u16 = 0 };

/// Where the cover of a song comes from.
pub const Cover = enum(u8) {
    none,
    /// A PNG picture in the file, at an offset.
    png,
    /// Another picture in the file, for ffmpeg.
    other,
    /// An invented cover of the samples, by its number. See sample_art.zig.
    drawn,
};

const Song = struct {
    path: Piece = .{},
    title: Piece = .{},
    artist: Piece = .{},
    album: Piece = .{},
    /// A picture in the same folder.
    beside: Piece = .{},
    size: u64 = 0,
    changed_ms: i64 = 0,
    /// 0 when it isn't known.
    seconds: u32 = 0,
    track: u16 = 0,
    /// ffprobe was asked for the length.
    is_probed: bool = false,
    cover: Cover = .none,
    cover_length: u32 = 0,
    cover_offset: u64 = 0,
};

/// A song as the rest of the app sees it. Its texts live until the library changes.
pub const Entry = struct {
    /// From the Music folder on.
    path: []const u8,
    title: []const u8,
    artist: []const u8,
    album: []const u8,
    beside: []const u8,
    seconds: u32,
    cover: Cover,
    cover_offset: u64,
    cover_length: u32,
};

/// Songs and their text. Large, so there are two of them in static memory: the list on the
/// screen and the one being read.
const List = struct {
    songs: [max_songs]Song = undefined,
    count: usize = 0,
    text: [max_text]u8 = undefined,
    used: usize = 0,
    /// Finds a song by its path: the number of the song plus one, at a place that its path gives.
    places: [max_songs * 2]u16 = undefined,

    fn clear(self: *List) void {
        self.count = 0;
        self.used = 0;
    }

    fn of(self: *const List, piece: Piece) []const u8 {
        return self.text[piece.start..][0..piece.length];
    }

    fn keep(self: *List, bytes: []const u8) error{Full}!Piece {
        if (bytes.len > std.math.maxInt(u16) or bytes.len > self.text.len - self.used) return error.Full;
        const piece: Piece = .{ .start = @intCast(self.used), .length = @intCast(bytes.len) };
        @memcpy(self.text[self.used..][0..bytes.len], bytes);
        self.used += bytes.len;
        return piece;
    }

    /// The same text as the song before, which is common for the artist and the album, is kept once.
    fn keepLike(self: *List, bytes: []const u8, before: Piece) error{Full}!Piece {
        return if (std.mem.eql(u8, self.of(before), bytes)) before else self.keep(bytes);
    }

    fn placeOf(self: *const List, path: []const u8) usize {
        return @intCast(std.hash.Wyhash.hash(0, path) % self.places.len);
    }

    /// Makes find work, once every song is in.
    fn index(self: *List) void {
        @memset(&self.places, 0);
        for (self.songs[0..self.count], 1..) |*song, number| {
            var place = self.placeOf(self.of(song.path));
            while (self.places[place] != 0) place = (place + 1) % self.places.len;
            self.places[place] = @intCast(number);
        }
    }

    fn find(self: *const List, path: []const u8) ?usize {
        if (self.count == 0) return null;
        var place = self.placeOf(path);
        while (self.places[place] != 0) : (place = (place + 1) % self.places.len) {
            const number = self.places[place] - 1;
            if (std.mem.eql(u8, self.of(self.songs[number].path), path)) return number;
        }
        return null;
    }

    fn comesBefore(self: *const List, a: Song, b: Song) bool {
        // Songs without an artist come last.
        if ((a.artist.length == 0) != (b.artist.length == 0)) return b.artist.length == 0;
        for ([_][2]Piece{ .{ a.artist, b.artist }, .{ a.album, b.album } }) |pair| {
            const order = std.ascii.orderIgnoreCase(self.of(pair[0]), self.of(pair[1]));
            if (order != .eq) return order == .lt;
        }
        if (a.track != b.track) return a.track < b.track;
        for ([_][2]Piece{ .{ a.title, b.title }, .{ a.path, b.path } }) |pair| {
            const order = std.ascii.orderIgnoreCase(self.of(pair[0]), self.of(pair[1]));
            if (order != .eq) return order == .lt;
        }
        return false;
    }

    fn sort(self: *List) void {
        std.mem.sortUnstable(Song, self.songs[0..self.count], @as(*const List, self), comesBefore);
    }
};

/// The title that the name of a file gives, and the number in front of it: "03 - Night Bus".
fn titleOf(name: []const u8) struct { []const u8, u16 } {
    const stem = std.fs.path.stem(name);
    var end: usize = 0;
    while (end < stem.len and end < 3 and std.ascii.isDigit(stem[end])) end += 1;
    const rest = std.mem.trimStart(u8, stem[end..], " ._-");
    if (end == 0 or rest.len == 0 or rest.len == stem.len - end) return .{ stem, 0 };
    return .{ rest, std.fmt.parseInt(u16, stem[0..end], 10) catch 0 };
}

/// How well the name of a picture says that it is the cover, or null.
fn rankOf(name: []const u8) ?usize {
    for ([_][]const u8{ "cover.jpg", "cover.png", "cover.jpeg", "folder.jpg", "folder.png", "folder.jpeg" }, 0..) |known, rank| {
        if (std.ascii.eqlIgnoreCase(name, known)) return rank;
    }
    return null;
}

/// Whether the text can be a part of a line of the cache.
fn fitsLine(text: []const u8) bool {
    return std.mem.indexOfAny(u8, text, "\t\r\n") == null;
}

/// What a library works in. Large, so keep it in static memory, and undefined: then only what is
/// used takes memory.
pub const Storage = struct {
    lists: [2]List,
    folders: [max_folders]Folder,
    folder_text: [128 << 10]u8,

    const Folder = struct { path: Piece, depth: u8 };
};

/// What ffmpeg and ffprobe may open: files, and only of these formats. A playlist that is named
/// like a song could otherwise make them read others.
pub const safe_formats = "mp3,flac,ogg,mov,mp4,m4a,wav,w64,aac,aiff";

/// Whether a path from the cache stays in the Music folder.
fn isInside(path: []const u8) bool {
    if (std.fs.path.isAbsolute(path)) return false;
    var parts = std.mem.splitAny(u8, path, "/\\");
    while (parts.next()) |part| if (std.mem.eql(u8, part, "..")) return false;
    return true;
}

pub const Library = struct {
    io: std.Io,
    storage: *Storage,
    root: []const u8,
    /// Where the cache is, or null to keep none.
    cache_path: ?[]const u8 = null,
    /// Which of the two lists is on the screen.
    shown: u1 = 0,
    state: enum { idle, walking, probing } = .idle,
    /// Goes up each time the list on the screen is another one: the numbers of songs are others.
    generation: u32 = 0,
    /// The Music folder isn't there, or can't be read.
    is_missing: bool = false,
    /// There were more songs than fit.
    is_cut: bool = false,
    /// There is something that the cache hasn't.
    is_changed: bool = false,

    root_folder: ?Dir = null,
    folder_count: usize = 0,
    folder_text_used: usize = 0,
    /// The next folder to read, the one being read, and the songs before it.
    next_folder: usize = 0,
    folder: ?Dir = null,
    entries: Dir.Iterator = undefined,
    first_song: usize = 0,
    /// The picture beside the songs of this folder, and how good its name is.
    beside: Piece = .{},
    beside_rank: usize = 0,

    probe: ?kit.Job = null,
    probe_output: [64]u8 = undefined,
    probed: usize = 0,

    fn list(self: *const Library) *List {
        return &self.storage.lists[self.shown];
    }

    fn fresh(self: *const Library) *List {
        return &self.storage.lists[self.shown ^ 1];
    }

    pub fn count(self: *const Library) usize {
        return self.list().count;
    }

    pub fn entry(self: *const Library, number: usize) Entry {
        const songs = self.list();
        const song = &songs.songs[number];
        return .{
            .path = songs.of(song.path),
            .title = songs.of(song.title),
            .artist = songs.of(song.artist),
            .album = songs.of(song.album),
            .beside = songs.of(song.beside),
            .seconds = song.seconds,
            .cover = song.cover,
            .cover_offset = song.cover_offset,
            .cover_length = song.cover_length,
        };
    }

    /// The number of the song with this path, or null when it is gone.
    pub fn find(self: *const Library, path: []const u8) ?usize {
        return self.list().find(path);
    }

    /// The path of a song or a picture for a program, or null when it is too long.
    pub fn pathOf(self: *const Library, path: []const u8, buffer: []u8) ?[]const u8 {
        return std.fmt.bufPrint(buffer, "{s}/{s}", .{ self.root, path }) catch null;
    }

    pub fn isBusy(self: *const Library) bool {
        return self.state != .idle;
    }

    /// When work wants to be called again, in milliseconds.
    pub fn interval(self: *const Library) ?u32 {
        return switch (self.state) {
            .idle => null,
            .walking => slice_ms,
            .probing => 250,
        };
    }

    /// How many songs have been found so far.
    pub fn progress(self: *const Library) usize {
        return if (self.state == .walking) self.fresh().count else self.count();
    }

    /// Reads a song from a line of the cache. The list holds the text of the whole file, and the
    /// song takes its pieces from there.
    fn readLine(songs: *List, line: []const u8) !void {
        var parts = std.mem.splitScalar(u8, line, '\t');
        var song: Song = .{};
        song.size = try std.fmt.parseInt(u64, parts.first(), 10);
        song.changed_ms = try std.fmt.parseInt(i64, parts.next() orelse return error.Short, 10);
        song.seconds = try std.fmt.parseInt(u32, parts.next() orelse return error.Short, 10);
        song.track = try std.fmt.parseInt(u16, parts.next() orelse return error.Short, 10);
        song.is_probed = std.mem.eql(u8, parts.next() orelse return error.Short, "1");
        song.cover = std.meta.stringToEnum(Cover, parts.next() orelse return error.Short) orelse return error.UnknownCover;
        song.cover_offset = try std.fmt.parseInt(u64, parts.next() orelse return error.Short, 10);
        song.cover_length = try std.fmt.parseInt(u32, parts.next() orelse return error.Short, 10);
        for ([_]*Piece{ &song.title, &song.artist, &song.album, &song.beside, &song.path }) |piece| {
            const text = parts.next() orelse return error.Short;
            piece.* = .{ .start = @intCast(@intFromPtr(text.ptr) - @intFromPtr(&songs.text)), .length = std.math.cast(u16, text.len) orelse return error.TooLong };
        }
        if (parts.next() != null or song.path.length == 0 or songs.count == max_songs) return error.TooLong;
        for ([_]Piece{ song.path, song.beside }) |piece| {
            // Another system can have written the file, with longer paths than this one opens. Nothing here has room for them.
            if (piece.length > Dir.max_path_bytes) return error.TooLong;
            if (!isInside(songs.of(piece))) return error.NotInside;
        }
        for ([_]Piece{ song.title, song.artist, song.album }) |piece| if (!std.unicode.utf8ValidateSlice(songs.of(piece))) return error.NotText;
        songs.songs[songs.count] = song;
        songs.count += 1;
    }

    /// Shows what the last start has read. A broken file is an empty one.
    fn loadCache(self: *Library) void {
        const songs = self.list();
        songs.clear();
        const path = self.cache_path orelse return;
        const text = kit.paths.readFile(self.io, .cwd(), path, &songs.text) catch return;
        // A file that fills the room may have been cut.
        if (text.len == songs.text.len) return;
        songs.used = text.len;
        var lines = std.mem.splitScalar(u8, text, '\n');
        if (std.mem.eql(u8, lines.first(), cache_header)) while (lines.next()) |line| {
            if (line.len > 0) readLine(songs, line) catch {
                songs.count = 0;
                break;
            };
        };
        songs.index();
    }

    fn writeCache(self: *Library, path: []const u8) !void {
        var file = try Dir.cwd().createFileAtomic(self.io, path, .{ .permissions = kit.paths.permissionsFor(self.io, .cwd(), path), .make_path = true, .replace = true });
        defer file.deinit(self.io);
        var buffer: [16 << 10]u8 = undefined;
        var file_writer = file.file.writer(self.io, &buffer);
        const writer = &file_writer.interface;
        const songs = self.list();
        try writer.writeAll(cache_header ++ "\n");
        for (songs.songs[0..songs.count]) |*song| {
            const texts = [_][]const u8{ songs.of(song.title), songs.of(song.artist), songs.of(song.album), songs.of(song.beside), songs.of(song.path) };
            // A song with such a name is read again each time.
            for (texts) |text| {
                if (!fitsLine(text)) break;
            } else {
                try writer.print("{d}\t{d}\t{d}\t{d}\t{d}\t{t}\t{d}\t{d}", .{ song.size, song.changed_ms, song.seconds, song.track, @intFromBool(song.is_probed), song.cover, song.cover_offset, song.cover_length });
                for (texts) |text| try writer.print("\t{s}", .{text});
                try writer.writeByte('\n');
            }
        }
        try writer.flush();
        try file.replace(self.io);
    }

    fn save(self: *Library) void {
        const path = self.cache_path orelse return;
        self.writeCache(path) catch |err| std.log.info("can't keep the list of songs in {s}: {t}", .{ path, err });
        self.is_changed = false;
    }

    fn folderPath(self: *const Library, number: usize) []const u8 {
        const piece = self.storage.folders[number].path;
        return self.storage.folder_text[piece.start..][0..piece.length];
    }

    fn addFolder(self: *Library, path: []const u8, depth: u8) void {
        if (depth > max_depth) return;
        if (self.folder_count == max_folders or path.len > self.storage.folder_text.len - self.folder_text_used) {
            self.is_cut = true;
            return;
        }
        @memcpy(self.storage.folder_text[self.folder_text_used..][0..path.len], path);
        self.storage.folders[self.folder_count] = .{ .path = .{ .start = @intCast(self.folder_text_used), .length = @intCast(path.len) }, .depth = depth };
        self.folder_text_used += path.len;
        self.folder_count += 1;
    }

    /// A song that isn't a file. See sample_songs.zig.
    pub const Sample = struct { title: []const u8, artist: []const u8, album: []const u8, seconds: u32, cover: ?u8 };

    /// Shows invented songs instead of the folder, in the order that they come.
    pub fn showSamples(self: *Library, samples: []const Sample) void {
        self.state = .idle;
        self.shown ^= 1;
        const songs = self.list();
        songs.clear();
        for (samples, songs.songs[0..samples.len], 0..) |sample, *song, number| {
            song.* = .{ .seconds = sample.seconds, .cover = if (sample.cover != null) .drawn else .none, .cover_offset = sample.cover orelse 0 };
            var name: [8]u8 = undefined;
            for ([_]*Piece{ &song.title, &song.artist, &song.album, &song.path }, [_][]const u8{
                sample.title, sample.artist, sample.album, std.fmt.bufPrint(&name, "{d}", .{number}) catch unreachable,
            }) |piece, text| piece.* = songs.keep(text) catch unreachable;
            songs.count += 1;
        }
        songs.index();
        self.is_missing = false;
        self.generation += 1;
    }

    /// Shows what is known, and starts to look through the folder.
    pub fn start(self: *Library) void {
        self.loadCache();
        self.generation += 1;
        self.fresh().clear();
        self.state = .walking;
        self.root_folder = Dir.cwd().openDir(self.io, self.root, .{ .iterate = true }) catch |err| {
            std.log.info("no music folder at {s}: {t}", .{ self.root, err });
            // The cache stays for when the folder is back, as with a card that was taken out.
            self.list().clear();
            self.is_missing = true;
            self.state = .idle;
            return;
        };
        self.addFolder("", 0);
    }

    fn closeFolders(self: *Library) void {
        // The first folder is the root itself, opened once more.
        for ([_]*?Dir{ &self.folder, &self.root_folder }) |folder| {
            if (folder.*) |open| open.close(self.io);
            folder.* = null;
        }
    }

    pub fn close(self: *Library) void {
        if (self.probe) |*job| job.cancel();
        self.probe = null;
        self.closeFolders();
        self.state = .idle;
        if (self.is_changed and !self.is_missing) self.save();
    }

    /// The walk is over: the songs it found are sorted, and shown if they aren't the same.
    fn finish(self: *Library) void {
        self.closeFolders();
        const found = self.fresh();
        if (found.count != self.list().count) self.is_changed = true;
        if (self.is_changed) {
            found.sort();
            found.index();
            self.shown ^= 1;
            self.generation += 1;
            self.save();
        }
        self.state = .probing;
        self.probed = 0;
    }

    fn openNext(self: *Library) void {
        while (self.next_folder < self.folder_count) {
            const path = self.folderPath(self.next_folder);
            self.next_folder += 1;
            const folder = self.root_folder.?.openDir(self.io, if (path.len == 0) "." else path, .{ .iterate = true, .follow_symlinks = false }) catch |err| {
                std.log.info("can't read {s}: {t}", .{ path, err });
                continue;
            };
            self.folder = folder;
            self.entries = folder.iterate();
            self.first_song = self.fresh().count;
            self.beside = .{};
            self.beside_rank = std.math.maxInt(usize);
            return;
        }
        self.finish();
    }

    /// Every file of a folder was seen, so its songs can have the picture beside them.
    fn leaveFolder(self: *Library) void {
        self.folder.?.close(self.io);
        self.folder = null;
        const found = self.fresh();
        for (found.songs[self.first_song..found.count]) |*song| {
            song.beside = self.beside;
            // A new picture beside an old song.
            if (!self.is_changed) if (self.list().find(found.of(song.path))) |number| {
                const known = self.list();
                if (!std.mem.eql(u8, known.of(known.songs[number].beside), found.of(self.beside))) self.is_changed = true;
            };
        }
    }

    /// Reads the tags of a song and says what the name of its file says when they don't.
    fn readSong(self: *Library, name: []const u8, kind: tags.Kind, song: *Song) error{Full}!void {
        const found = self.fresh();
        const before: Song = if (found.count > 0) found.songs[found.count - 1] else .{};
        const file = kit.paths.openFile(self.io, self.folder.?, name, .{ .follow_symlinks = false }) catch null;
        defer if (file) |open| open.close(self.io);
        const read: tags.Tags = if (file) |open| tags.read(.{ .file = .{ .io = self.io, .file = open, .size = song.size } }, kind) else .{};
        const by_name, const number = titleOf(name);
        var title = read.title;
        if (title.isEmpty()) title.set(by_name);
        var album = read.album;
        const folder_path = self.folderPath(self.next_folder - 1);
        if (album.isEmpty() and folder_path.len > 0) album.set(std.fs.path.basename(folder_path));
        song.title = try found.keep(title.slice());
        song.artist = try found.keepLike(read.artist.slice(), before.artist);
        song.album = try found.keepLike(album.slice(), before.album);
        song.seconds = read.seconds;
        song.track = if (read.track > 0) read.track else number;
        if (read.picture) |picture| {
            song.cover = if (picture.is_png and picture.offset != null) .png else .other;
            song.cover_offset = picture.offset orelse 0;
            song.cover_length = picture.length;
        }
    }

    fn addSong(self: *Library, path: []const u8, name: []const u8, kind: tags.Kind) error{Full}!void {
        const found = self.fresh();
        if (found.count == max_songs) return error.Full;
        const stat = self.folder.?.statFile(self.io, name, .{ .follow_symlinks = false }) catch return;
        var song: Song = .{ .size = stat.size, .changed_ms = stat.mtime.toMilliseconds() };
        const known = self.list();
        const old: ?*const Song = if (known.find(path)) |number| &known.songs[number] else null;
        if (old != null and old.?.size == song.size and old.?.changed_ms == song.changed_ms) {
            const before: Song = if (found.count > 0) found.songs[found.count - 1] else .{};
            song = old.?.*;
            song.title = try found.keep(known.of(old.?.title));
            song.artist = try found.keepLike(known.of(old.?.artist), before.artist);
            song.album = try found.keepLike(known.of(old.?.album), before.album);
        } else {
            self.is_changed = true;
            try self.readSong(name, kind, &song);
        }
        song.path = try found.keep(path);
        found.songs[found.count] = song;
        found.count += 1;
    }

    /// One folder opened, or one file or folder in it looked at.
    fn step(self: *Library) void {
        const folder = self.folder orelse return self.openNext();
        const found = (self.entries.next(self.io) catch null) orelse return self.leaveFolder();
        // Hidden files, such as the ones a Mac leaves beside each song.
        if (found.name.len == 0 or found.name[0] == '.') return;
        const kind = if (found.kind != .unknown) found.kind else (folder.statFile(self.io, found.name, .{ .follow_symlinks = false }) catch return).kind;
        var buffer: [Dir.max_path_bytes]u8 = undefined;
        const number = self.next_folder - 1;
        const above = self.folderPath(number);
        const path = if (above.len == 0) found.name else std.fmt.bufPrint(&buffer, "{s}/{s}", .{ above, found.name }) catch return;
        if (kind == .directory) return self.addFolder(path, self.storage.folders[number].depth + 1);
        if (kind != .file) return;
        if (rankOf(found.name)) |rank| if (rank < self.beside_rank) {
            self.beside = self.fresh().keep(path) catch return;
            self.beside_rank = rank;
        };
        self.addSong(path, found.name, tags.Kind.of(found.name) orelse return) catch {
            self.is_cut = true;
            self.next_folder = self.folder_count;
            self.leaveFolder();
        };
    }

    /// Asks ffprobe for the length of songs that don't say it, one after the other. It takes
    /// much longer than reading the tags here, so only those are asked for.
    fn askLengths(self: *Library) void {
        const songs = self.list();
        if (self.probe) |*job| {
            if (!job.finished()) return;
            const song = &songs.songs[self.probed];
            if (job.outcome == .missing) {
                self.state = .idle;
            } else {
                song.is_probed = true;
                self.is_changed = true;
                const seconds = std.fmt.parseFloat(f64, std.mem.trim(u8, job.output(), " \r\n")) catch 0;
                if (seconds >= 0.5 and seconds < 86_400) song.seconds = @intFromFloat(@round(seconds));
            }
            self.probe = null;
            return;
        }
        while (self.probed < songs.count) : (self.probed += 1) {
            const song = &songs.songs[self.probed];
            if (song.seconds > 0 or song.is_probed) continue;
            var buffer: [Dir.max_path_bytes + 8]u8 = undefined;
            const path = std.fmt.bufPrint(&buffer, "file:{s}/{s}", .{ self.root, songs.of(song.path) }) catch continue;
            self.probe = .init(self.io, &self.probe_output);
            _ = self.probe.?.start(&.{ "ffprobe", "-v", "error", "-protocol_whitelist", "file", "-format_whitelist", safe_formats, "-show_entries", "format=duration", "-of", "default=nw=1:nk=1", path }, probe_ms);
            return;
        }
        self.state = .idle;
        if (self.is_changed) self.save();
    }

    /// Does a little of what is left.
    pub fn work(self: *Library) void {
        if (self.state == .probing) return self.askLengths();
        const now = std.Io.Clock.awake.now(self.io).toMilliseconds();
        while (self.state == .walking) {
            self.step();
            if (std.Io.Clock.awake.now(self.io).toMilliseconds() - now >= slice_ms) return;
        }
    }
};

test "the name of a file gives a title and a track" {
    for ([_]struct { []const u8, []const u8, u16 }{
        .{ "03 - Night Bus.mp3", "Night Bus", 3 },
        .{ "12.Low Tide.flac", "Low Tide", 12 },
        .{ "99 Red.mp3", "Red", 99 },
        .{ "7th Street.ogg", "7th Street", 0 },
        .{ "1999.mp3", "1999", 0 },
        .{ "Song.old.wav", "Song.old", 0 },
    }) |each| {
        const title, const track = titleOf(each[0]);
        try std.testing.expectEqualStrings(each[1], title);
        try std.testing.expectEqual(each[2], track);
    }
}

var test_storage: Storage = undefined;
var test_file: [tags.sample_size]u8 = undefined;

/// A Music folder with a song of each format, for the tests of the app.
pub const TestFolder = if (!builtin.is_test) void else struct {
    directory: std.testing.TmpDir,
    root_buffer: [Dir.max_path_bytes]u8 = undefined,
    root: []const u8 = "",
    cache_buffer: [Dir.max_path_bytes]u8 = undefined,
    cache: []const u8 = "",

    pub fn init(self: *@This()) !void {
        self.* = .{ .directory = std.testing.tmpDir(.{ .iterate = true }) };
        const base = self.root_buffer[0..try self.directory.dir.realPathFile(std.testing.io, ".", &self.root_buffer)];
        self.cache = try std.fmt.bufPrint(&self.cache_buffer, "{s}/state/songs", .{base});
        self.root = try std.fmt.bufPrint(self.root_buffer[base.len..], "/Music", .{});
        self.root = self.root_buffer[0 .. base.len + "/Music".len];
        try self.directory.dir.createDirPath(std.testing.io, "Music");
    }

    pub fn deinit(self: *@This()) void {
        self.directory.cleanup();
    }

    pub fn put(self: *@This(), path: []const u8, bytes: []const u8) !void {
        var buffer: [512]u8 = undefined;
        const name = try std.fmt.bufPrint(&buffer, "Music/{s}", .{path});
        try self.directory.dir.createDirPath(std.testing.io, std.fs.path.dirname(name).?);
        try self.directory.dir.writeFile(std.testing.io, .{ .sub_path = name, .data = bytes });
    }

    pub fn fill(self: *@This()) !void {
        try self.put("Night Bus.mp3", try tags.sample_files.mp3(&test_file));
        try self.put("The Quiet Rooms/Shoreline/02 Low Tide.flac", try tags.sample_files.flac(&test_file));
        try self.put("The Quiet Rooms/Shoreline/Folder.jpg", "a picture");
        try self.put("The Quiet Rooms/Shoreline/cover.png", "a better one");
        try self.put("glass.m4a", try tags.sample_files.m4a(&test_file));
        try self.put("Field Work/03 - Untitled.wav", "RIFF no song");
        try self.put("notes.txt", "no song");
        try self.put(".hidden.mp3", "no song");
    }
};

fn libraryOf(folder: *TestFolder) Library {
    return .{ .io = std.testing.io, .storage = &test_storage, .root = folder.root, .cache_path = folder.cache };
}

/// Works until the walk is over. The tests don't ask ffprobe.
fn walk(library: *Library) void {
    library.start();
    while (library.state == .walking) library.work();
    library.state = .idle;
}

fn expectSongs(library: *const Library, titles: []const []const u8) !void {
    try std.testing.expectEqual(titles.len, library.count());
    for (titles, 0..) |title, number| try std.testing.expectEqualStrings(title, library.entry(number).title);
}

test "songs are found in all folders, sorted, and kept for the next start" {
    const io = std.testing.io;
    var folder: TestFolder = undefined;
    try folder.init();
    defer folder.deinit();
    try folder.fill();
    var library = libraryOf(&folder);
    walk(&library);
    // By artist, and those without one last.
    const titles = [_][]const u8{ "Night Bus", "Glass Garden", "Low Tide", "Untitled" };
    try expectSongs(&library, &titles);
    const tide = library.entry(2);
    try std.testing.expectEqualStrings("The Quiet Rooms/Shoreline/02 Low Tide.flac", tide.path);
    try std.testing.expectEqualStrings("The Quiet Rooms/Shoreline/cover.png", tide.beside);
    try std.testing.expectEqual(Cover.png, tide.cover);
    try std.testing.expectEqual(187, tide.seconds);
    // The folder names the album when the file doesn't.
    try std.testing.expectEqualStrings("Field Work", library.entry(3).album);
    try std.testing.expectEqual(2, library.find(tide.path));
    try std.testing.expectEqual(null, library.find("gone.mp3"));

    // The next start shows them before it has looked, and then finds nothing new.
    var again = libraryOf(&folder);
    again.start();
    try expectSongs(&again, &titles);
    const generation = again.generation;
    while (again.state == .walking) again.work();
    try std.testing.expectEqual(generation, again.generation);
    try std.testing.expectEqualStrings("The Quiet Rooms/Shoreline/cover.png", again.entry(2).beside);
    again.close();

    // A song gone, a new one, and a changed one.
    try folder.directory.dir.deleteFile(io, "Music/glass.m4a");
    try folder.put("Field Work/03 - Untitled.wav", try tags.sample_files.wav(&test_file));
    try folder.put("Field Work/04 Later.mp3", "");
    walk(&again);
    try expectSongs(&again, &.{ "Paper Boats", "Night Bus", "Low Tide", "Later" });
    try std.testing.expect(again.generation > generation);
}

test "a list that only the user can read stays private" {
    // Windows has no such rights.
    if (!std.Io.File.Permissions.has_executable_bit) return error.SkipZigTest;
    const io = std.testing.io;
    var folder: TestFolder = undefined;
    try folder.init();
    defer folder.deinit();
    var library = libraryOf(&folder);
    library.save();
    try Dir.cwd().setFilePermissions(io, folder.cache, .fromMode(0o600), .{});
    library.save();
    try std.testing.expectEqual(0o600, (try Dir.cwd().statFile(io, folder.cache, .{})).permissions.toMode() & 0o777);
}

test "links aren't followed" {
    if (builtin.os.tag == .windows) return error.SkipZigTest;
    const io = std.testing.io;
    var folder: TestFolder = undefined;
    try folder.init();
    defer folder.deinit();
    try folder.put("a/song.mp3", "");
    try folder.directory.dir.writeFile(io, .{ .sub_path = "outside.mp3", .data = "" });
    const music = try folder.directory.dir.openDir(io, "Music", .{});
    defer music.close(io);
    try music.symLink(io, "../outside.mp3", "out.mp3", .{});
    try music.symLink(io, "..", "up", .{ .is_directory = true });
    try music.symLink(io, "..", "a/loop", .{ .is_directory = true });
    var library = libraryOf(&folder);
    walk(&library);
    try expectSongs(&library, &.{"song"});
}

test "a missing folder, an empty one, and a broken cache" {
    const io = std.testing.io;
    const long: [Dir.max_path_bytes + 1]u8 = @splat('a');
    var folder: TestFolder = undefined;
    try folder.init();
    defer folder.deinit();
    var library = libraryOf(&folder);
    walk(&library);
    try std.testing.expectEqual(0, library.count());
    try std.testing.expect(!library.is_missing);
    try folder.put("song.mp3", "");
    walk(&library);
    for ([_][]const u8{
        "",
        "another file",
        cache_header ++ "\nnonsense\n",
        cache_header ++ "\n0\t0\t0\t0\t0\tnone\t0\t0\tA\tB\tC\t\t/etc/passwd\n",
        cache_header ++ "\n0\t0\t0\t0\t0\tnone\t0\t0\tA\tB\tC\t\t../../x.mp3\n",
        cache_header ++ "\n0\t0\t0\t0\t0\tnone\t0\t0\t\xff\tB\tC\t\tx.mp3\n",
        cache_header ++ "\n0\t0\t0\t0\t0\tnone\t0\t0\tA\tB\tC\t\t" ++ long ++ "\n",
        cache_header ++ "\n0\t0\t0\t0\t0\tother\t0\t0\tA\tB\tC\t" ++ long ++ "\tsong.mp3\n",
        cache_header ++ "\n99999999999999999999\t0\t0\n",
    }) |text| {
        try Dir.cwd().writeFile(io, .{ .sub_path = folder.cache, .data = text });
        library = libraryOf(&folder);
        library.start();
        try std.testing.expectEqual(0, library.count());
        while (library.state == .walking) library.work();
        library.state = .idle;
        try expectSongs(&library, &.{"song"});
    }
    library = libraryOf(&folder);
    library.root = "/no/such/folder";
    library.start();
    try std.testing.expect(library.is_missing and !library.isBusy());
    library.close();
    // The cache is still there for when the folder is back.
    library = libraryOf(&folder);
    library.start();
    try expectSongs(&library, &.{"song"});
    library.close();
}

test "more songs than fit are left out" {
    var folder: TestFolder = undefined;
    try folder.init();
    defer folder.deinit();
    var library = libraryOf(&folder);
    try folder.put("one.mp3", "");
    try folder.put("two.mp3", "");
    library.start();
    // As if so many had been read before.
    const found = library.fresh();
    while (found.count < max_songs - 1) : (found.count += 1) found.songs[found.count] = .{};
    while (library.state == .walking) library.work();
    library.state = .idle;
    try std.testing.expect(library.is_cut);
    try std.testing.expectEqual(max_songs, library.count());
}
