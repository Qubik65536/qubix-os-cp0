//! Recordings on disk: the folder, the names, the list, and a take being written.
//!
//! Recordings are mono 16-bit WAV files in ~/recordings (QUBIX_HOME, else HOME), named by the
//! local time the take started: 2026-12-20-140712.wav. A transcript has the same name with
//! .txt. A take is written to a hidden file, .2026-12-20-140712.wav.part, and renamed when it
//! is saved, so a recording is never seen half-written. Its lock says that it is still being
//! written, and ends with the program. A part file left by a crash or a power cut becomes a
//! recording the next time the app starts, if its name and its header are those of a take.
//! Recorder leaves every other file as it is, and never replaces one that it doesn't know.

const std = @import("std");
const kit = @import("kit");
const transcripts = @import("transcript.zig");
const wav = kit.wav;

const Dir = std.Io.Dir;
const Sha256 = std.crypto.hash.sha2.Sha256;

/// What is said into the device may be for nobody else, so a new take and a new text are for this user alone. Windows has no such rights.
const only_user: std.Io.File.Permissions = if (@hasDecl(std.Io.File.Permissions, "fromMode")) .fromMode(0o600) else .default_file;

/// Samples a second: what speech-to-text programs expect.
pub const rate = 16000;
/// The longest name of a recording: a file's name has up to 255 bytes with its ending.
pub const max_name = 255;
/// The newest recordings that the list shows. Older ones stay in the folder.
pub const max_recordings = 200;
/// Bars in a recording's outline: one every three pixels of the screen's width.
pub const outline_bars = 101;
/// The level of a bar, from the loudest sample it covers: -48 dBFS to 0 dBFS give 0 to 255,
/// so that quiet speech still shows.
const floor_db = 48.0;

pub fn level(peak: u16) u8 {
    if (peak == 0) return 0;
    const db = 20 * std.math.log10(@as(f64, @floatFromInt(peak)) / 32768.0);
    return @intFromFloat(std.math.clamp((db + floor_db) / floor_db, 0, 1) * 255);
}

/// The name for a take that starts at this local time.
pub fn nameAt(time: kit.time.DateTime, buffer: *[max_name]u8) []const u8 {
    return std.fmt.bufPrint(buffer, "{d}-{d:0>2}-{d:0>2}-{d:0>2}{d:0>2}{d:0>2}", .{
        time.year, time.month, time.day, time.hour, time.minute, time.second,
    }) catch unreachable;
}

/// Whether a take got this name by itself, from its time, and maybe a number after it.
pub fn isTimeName(name: []const u8) bool {
    // Six digits for the time, so that 2026-12-20-meeting is no time name.
    const has_time = name.len >= 17 and std.mem.indexOfNone(u8, name[11..17], "0123456789") == null;
    return has_time and name[4] == '-' and name[7] == '-' and name[10] == '-' and (name.len == 17 or name[17] == '-');
}

/// A name to show. A time name reads "Dec 20, 14:07"; another, such as packing-list, reads
/// "Packing list".
pub fn title(name: []const u8, buffer: *[max_name]u8) []const u8 {
    if (isTimeName(name)) {
        if (kit.Date.parse(name[0..10])) |date| {
            var date_text: [12]u8 = undefined;
            const shown = date.print(&date_text);
            // "Dec 20, 2026" without the year.
            return std.fmt.bufPrint(buffer, "{s}, {s}:{s}", .{ shown[0 .. shown.len - 6], name[11..13], name[13..15] }) catch name;
        } else |_| {}
    }
    const length = @min(name.len, buffer.len);
    for (name[0..length], buffer[0..length]) |from, *to| to.* = if (from == '-' or from == '_') ' ' else from;
    if (length > 0) buffer[0] = std.ascii.toUpper(buffer[0]);
    return buffer[0..length];
}

/// Writes "<folder>/<name><ending>" into the buffer.
pub fn pathOf(folder: []const u8, name: []const u8, ending: []const u8, buffer: []u8) ![]const u8 {
    return std.fmt.bufPrint(buffer, "{s}/{s}{s}", .{ folder, name, ending });
}

/// Formats a time as m:ss.
pub fn writeClock(ms: u64, buffer: *[16]u8) []const u8 {
    const seconds = ms / 1000;
    return std.fmt.bufPrint(buffer, "{d}:{d:0>2}", .{ seconds / 60, seconds % 60 }) catch unreachable;
}

/// What tells the file of a recording from another one that got its name, and from itself after a
/// change.
pub const Sound = struct {
    inode: std.Io.File.INode,
    kind: std.Io.File.Kind,
    size: u64,
    modified: i96,
    /// A new file can get the number of one that is gone, and the size and the time are easy to copy.
    changed: i96,
};

fn soundFrom(stat: std.Io.File.Stat) Sound {
    return .{ .inode = stat.inode, .kind = stat.kind, .size = stat.size, .modified = stat.mtime.nanoseconds, .changed = stat.ctime.nanoseconds };
}

pub fn soundOfFile(io: std.Io, file: std.Io.File) !Sound {
    return soundFrom(try file.stat(io));
}

fn soundOf(io: std.Io, folder: Dir, file_name: []const u8) !Sound {
    return soundFrom(try folder.statFile(io, file_name, .{}));
}

/// The sound that has this name now.
pub fn soundIn(io: std.Io, folder_path: []const u8, name: []const u8) !Sound {
    var path: [Dir.max_path_bytes]u8 = undefined;
    return soundOf(io, Dir.cwd(), try pathOf(folder_path, name, ".wav", &path));
}

pub const Entry = struct {
    name_buffer: [max_name]u8 = undefined,
    name_len: usize = 0,
    duration_ms: u64 = 0,
    has_transcript: bool = false,
    /// Null when it can't be told.
    sound: ?Sound = null,

    fn modified(self: *const Entry) i96 {
        return if (self.sound) |sound| sound.modified else 0;
    }

    pub fn name(self: *const Entry) []const u8 {
        return self.name_buffer[0..self.name_len];
    }
};

/// Reads the header of a recording. Null when it is not one this app can play.
pub fn readInfo(io: std.Io, folder: Dir, file_name: []const u8) ?wav.Info {
    const file = kit.paths.openFile(io, folder, file_name, .{}) catch return null;
    defer file.close(io);
    const size = file.length(io) catch return null;
    var head: [4096]u8 = undefined;
    const got = file.readPositionalAll(io, &head, 0) catch return null;
    return wav.parse(head[0..got], size) catch null;
}

/// What the .txt file with the name of a recording is.
pub const TextFile = enum {
    none,
    /// It belongs to the recording, and gets a new name or goes with it.
    transcript,
    /// It belongs to the user, or can't be read.
    other,
    /// It is longer than Recorder reads, so nobody knows whose it is. It is left alone like another text.
    too_large,
};

/// Tells one version of a text from another.
pub const Version = [Sha256.digest_length]u8;

pub fn versionOf(text: []const u8) Version {
    var version: Version = undefined;
    Sha256.hash(text, &version, .{});
    return version;
}

/// Room for the longest text file. One byte more says that a file is longer.
pub const TextRoom = [transcripts.max_file + 1]u8;
/// For a text that is only looked at.
var looked_at: TextRoom = undefined;

/// All of the .txt file of a recording, or error.FileTooBig.
fn readText(io: std.Io, folder: Dir, name: []const u8, room: *TextRoom) ![]const u8 {
    var file_name: [max_name + 8]u8 = undefined;
    const text = try kit.paths.readFile(io, folder, try std.fmt.bufPrint(&file_name, "{s}.txt", .{name}), room);
    return if (text.len == room.len) error.FileTooBig else text;
}

pub const Loaded = struct {
    kind: TextFile = .none,
    /// Of a transcript: what the file holds, and which version that is.
    text: []const u8 = "",
    version: ?Version = null,
};

/// Says what the text of a recording is, always from the whole file. The list, the notes, N, D and T
/// all ask here, so that they never disagree. It leaves out the version, which the list doesn't need.
fn textOf(io: std.Io, folder: Dir, name: []const u8, room: *TextRoom) Loaded {
    const text = readText(io, folder, name, room) catch |err| return .{ .kind = switch (err) {
        error.FileNotFound => .none,
        error.FileTooBig => .too_large,
        else => .other,
    } };
    return if (transcripts.isTranscript(text)) .{ .kind = .transcript, .text = text } else .{ .kind = .other };
}

/// Looks whether a recording has a transcript.
pub fn textFileIn(io: std.Io, folder_path: []const u8, name: []const u8) TextFile {
    var folder = Dir.cwd().openDir(io, folder_path, .{}) catch |err| return if (err == error.FileNotFound) .none else .other;
    defer folder.close(io);
    return textOf(io, folder, name, &looked_at).kind;
}

/// The recordings in the folder, newest first.
pub const List = struct {
    entries: [max_recordings]Entry = undefined,
    count: usize = 0,

    fn newerFirst(_: void, a: Entry, b: Entry) bool {
        if (a.modified() != b.modified()) return a.modified() > b.modified();
        return std.mem.order(u8, a.name(), b.name()) == .gt;
    }

    pub fn read(self: *List, io: std.Io, folder_path: []const u8) void {
        self.count = 0;
        var folder = Dir.cwd().openDir(io, folder_path, .{ .iterate = true }) catch return;
        defer folder.close(io);
        var iterator = folder.iterate();
        while (iterator.next(io) catch null) |found| {
            const name = found.name;
            if (name.len == 0 or name[0] == '.' or !std.mem.endsWith(u8, name, ".wav")) continue;
            const stem = name[0 .. name.len - 4];
            if (stem.len > max_name - 4) continue;
            const info = readInfo(io, folder, name) orelse continue;
            var entry: Entry = .{ .duration_ms = info.durationMs(), .name_len = stem.len, .sound = soundOf(io, folder, name) catch null };
            @memcpy(entry.name_buffer[0..stem.len], stem);
            var place = self.count;
            if (self.count == max_recordings) {
                // Full: the new one takes the place of the oldest, or is older still.
                place = 0;
                for (self.entries[1..], 1..) |other, index| if (newerFirst({}, self.entries[place], other)) {
                    place = index;
                };
                if (!newerFirst({}, entry, self.entries[place])) continue;
            } else self.count += 1;
            self.entries[place] = entry;
        }
        std.mem.sort(Entry, self.entries[0..self.count], {}, newerFirst);
        // Only for those that show, as it reads another file for each.
        for (self.entries[0..self.count]) |*entry| entry.has_transcript = textOf(io, folder, entry.name(), &looked_at).kind == .transcript;
    }

    pub fn find(self: *const List, name: []const u8) ?usize {
        for (self.entries[0..self.count], 0..) |*entry, index| if (std.mem.eql(u8, entry.name(), name)) return index;
        return null;
    }
};

/// Whether no file has this name. One that can't be looked at is there.
fn isAbsent(io: std.Io, folder: Dir, file_name: []const u8) bool {
    _ = folder.statFile(io, file_name, .{ .follow_symlinks = false }) catch |err| return err == error.FileNotFound;
    return false;
}

/// Gives a file another name, and never replaces one that is there.
fn renameNew(io: std.Io, folder: Dir, from: []const u8, to: []const u8) !void {
    folder.renamePreserve(from, folder, to, io) catch |err| {
        if (err != error.OperationUnsupported) return err;
        // The file system can't do both in one step.
        if (!isAbsent(io, folder, to)) return error.PathAlreadyExists;
        try folder.rename(from, folder, to, io);
    };
}

/// The most names that are tried: the wanted one, and with -2 to -99.
const max_tries = 99;

/// The wanted name, or with a number from the second try on. Null when a recording or a text has it:
/// a text alone would look like the transcript of a new recording.
fn freeName(io: std.Io, folder: Dir, wanted: []const u8, number: usize, buffer: *[max_name]u8) !?[]const u8 {
    const name = if (number == 1)
        try std.fmt.bufPrint(buffer, "{s}", .{wanted})
    else
        try std.fmt.bufPrint(buffer, "{s}-{d}", .{ wanted, number });
    for ([_][]const u8{ ".wav", ".txt" }) |ending| {
        var file_name: [max_name + 8]u8 = undefined;
        if (!isAbsent(io, folder, try std.fmt.bufPrint(&file_name, "{s}{s}", .{ name, ending }))) return null;
    }
    return name;
}

/// Writes the header of a part file with its real sizes, makes sure the file is on disk, and
/// renames it to its recording. Returns the name of the recording.
fn completePart(io: std.Io, folder: Dir, file: std.Io.File, part_name: []const u8, wanted: []const u8, buffer: *[max_name]u8) ![]const u8 {
    const size = try file.length(io);
    const data_size: u32 = @intCast(@min((size -| wav.header_size) / 2 * 2, std.math.maxInt(u32) - 64));
    try file.writePositionalAll(io, &wav.header(rate, data_size), 0);
    if (size > wav.header_size + data_size) try file.setLength(io, wav.header_size + data_size);
    // On disk before the rename, so that a power cut can't leave an empty recording.
    try file.sync(io);
    for (1..max_tries + 1) |number| {
        const name = try freeName(io, folder, wanted, number, buffer) orelse continue;
        var file_name: [max_name + 8]u8 = undefined;
        renameNew(io, folder, part_name, try std.fmt.bufPrint(&file_name, "{s}.wav", .{name})) catch |err| switch (err) {
            // Another program took the name meanwhile.
            error.PathAlreadyExists => continue,
            else => return err,
        };
        return name;
    }
    return error.PathAlreadyExists;
}

const part_ending = ".wav.part";
const time_name_length = "2026-12-20-140712".len;

/// The name that a part file gets as a recording, such as 2026-12-20-140712. Null for a file that
/// Recorder didn't name, as other programs call their unfinished files .part too.
fn takeName(part_name: []const u8) ?[]const u8 {
    if (part_name.len != 1 + time_name_length + part_ending.len) return null;
    if (part_name[0] != '.' or !std.mem.endsWith(u8, part_name, part_ending)) return null;
    const name = part_name[1..][0..time_name_length];
    if (name[4] != '-' or name[7] != '-' or name[10] != '-') return null;
    _ = kit.Date.parse(name[0..10]) catch return null;
    if (std.mem.indexOfNone(u8, name[11..], "0123456789") != null) return null;
    return name;
}

/// Whether a file starts as a take does: with exactly the header that Recorder writes. Its size is
/// zero while the take runs, and the real one from just before the file is renamed.
fn hasTakeHeader(io: std.Io, file: std.Io.File) bool {
    var head: [wav.header_size]u8 = undefined;
    if ((file.readPositionalAll(io, &head, 0) catch return false) != head.len) return false;
    const data_size = std.mem.readInt(u32, head[40..44], .little);
    return std.mem.eql(u8, &head, &wav.header(rate, data_size));
}

/// Turns the part files that a crash left into recordings. Returns how many. A take that another
/// Recorder still writes has a lock, and stays.
pub fn recover(io: std.Io, folder_path: []const u8) usize {
    var folder = Dir.cwd().openDir(io, folder_path, .{ .iterate = true }) catch return 0;
    defer folder.close(io);
    var names: [16][32]u8 = undefined;
    var lengths: [16]usize = undefined;
    var found_count: usize = 0;
    // Renaming while iterating could skip entries: collect first.
    var iterator = folder.iterate();
    while (iterator.next(io) catch null) |found| {
        const name = found.name;
        if (found_count == names.len or takeName(name) == null) continue;
        // One that can't be a take needs no place.
        if (found.kind != .file and found.kind != .unknown) continue;
        @memcpy(names[found_count][0..name.len], name);
        lengths[found_count] = name.len;
        found_count += 1;
    }
    var recovered: usize = 0;
    for (names[0..found_count], lengths[0..found_count]) |*name_buffer, length| {
        const part_name = name_buffer[0..length];
        // A link has the name, but it isn't a take.
        const file = kit.paths.openFile(io, folder, part_name, .{ .mode = .read_write, .follow_symlinks = false }) catch continue;
        defer file.close(io);
        if (!(file.tryLock(io, .exclusive) catch false)) continue;
        // The Recorder that had the lock may have saved the take before it let go.
        const locked = file.stat(io) catch continue;
        const named = folder.statFile(io, part_name, .{ .follow_symlinks = false }) catch continue;
        if (locked.inode != named.inode) continue;
        if (!hasTakeHeader(io, file)) continue;
        // A take that ended before its first sample holds nothing to keep.
        if ((file.length(io) catch continue) < wav.header_size + 2) {
            folder.deleteFile(io, part_name) catch {};
            continue;
        }
        var buffer: [max_name]u8 = undefined;
        _ = completePart(io, folder, file, part_name, takeName(part_name).?, &buffer) catch continue;
        recovered += 1;
    }
    return recovered;
}

/// A take being recorded: samples go straight to its part file.
pub const Take = struct {
    io: std.Io,
    folder: Dir,
    file: std.Io.File,
    part_buffer: [max_name + 16]u8 = undefined,
    part_len: usize = 0,
    name_buffer: [max_name]u8 = undefined,
    name_len: usize = 0,
    samples: u64 = 0,
    /// For tests: how many samples fit, before writing fails as on a full card.
    room: u64 = std.math.maxInt(u64),

    fn partName(self: *const Take) []const u8 {
        return self.part_buffer[0..self.part_len];
    }

    pub fn name(self: *const Take) []const u8 {
        return self.name_buffer[0..self.name_len];
    }

    pub fn durationMs(self: *const Take) u64 {
        return self.samples * 1000 / rate;
    }

    /// Creates the folder if needed and the part file, with a header of zero samples.
    pub fn begin(io: std.Io, folder_path: []const u8, wanted: []const u8) !Take {
        try Dir.cwd().createDirPath(io, folder_path);
        const folder = try Dir.cwd().openDir(io, folder_path, .{});
        errdefer folder.close(io);
        var take: Take = .{ .io = io, .folder = folder, .file = undefined };
        const part = try std.fmt.bufPrint(&take.part_buffer, ".{s}" ++ part_ending, .{wanted});
        take.part_len = part.len;
        @memcpy(take.name_buffer[0..wanted.len], wanted);
        take.name_len = wanted.len;
        take.file = try folder.createFile(io, part, .{ .exclusive = true, .read = true, .permissions = only_user });
        errdefer {
            take.file.close(io);
            folder.deleteFile(io, part) catch {};
        }
        // Before the header, without which nobody takes the file for one to recover. A file system
        // without locks says so when the file is recovered too, and it then stays.
        take.file.lock(io, .exclusive) catch {};
        try take.file.writePositionalAll(io, &wav.header(rate, 0), 0);
        return take;
    }

    pub fn append(self: *Take, samples: []const i16) !void {
        var bytes: [8192]u8 = undefined;
        var rest = samples;
        while (rest.len > 0) {
            const count = @min(rest.len, bytes.len / 2);
            const encoded = wav.encode(rest[0..count], &bytes);
            if (self.samples + count > self.room) return error.NoSpaceLeft;
            try self.file.writePositionalAll(self.io, encoded, wav.header_size + self.samples * 2);
            self.samples += count;
            rest = rest[count..];
        }
    }

    /// Completes the file and renames it to its recording. Returns the name it got, which has a
    /// number added when the name was taken meanwhile.
    pub fn save(self: *Take, buffer: *[max_name]u8) ![]const u8 {
        defer self.folder.close(self.io);
        defer self.file.close(self.io);
        return completePart(self.io, self.folder, self.file, self.partName(), self.name(), buffer);
    }

    pub fn discard(self: *Take) void {
        // The lock goes last, so that no other Recorder saves the take meanwhile.
        self.folder.deleteFile(self.io, self.partName()) catch {};
        self.file.close(self.io);
        self.folder.close(self.io);
    }
};

/// How much of a recording is read at a time for its outline, and how often for each bar.
const outline_chunk = 4096;
const chunks_per_bar = 16;

/// The distance between the chunks read for a bar of `frames`: a long recording is looked at
/// in places all along each bar, as reading all of it takes the device seconds.
fn outlineStep(frames: usize, chunk_frames: usize) usize {
    return @max(chunk_frames, std.math.divCeil(usize, frames, chunks_per_bar) catch unreachable);
}

/// Fills the outline of a recording: the level of each part. Returns the file's header.
pub fn readOutline(io: std.Io, folder_path: []const u8, name: []const u8, bars: *[outline_bars]u8) ?wav.Info {
    @memset(bars, 0);
    var folder = Dir.cwd().openDir(io, folder_path, .{}) catch return null;
    defer folder.close(io);
    var file_name: [max_name + 8]u8 = undefined;
    const wav_name = std.fmt.bufPrint(&file_name, "{s}.wav", .{name}) catch return null;
    const info = readInfo(io, folder, wav_name) orelse return null;
    const file = kit.paths.openFile(io, folder, wav_name, .{}) catch return null;
    defer file.close(io);
    const frames = info.frames();
    if (frames == 0) return info;
    var chunk: [outline_chunk]u8 = undefined;
    const frame_size = 2 * @as(usize, info.channels);
    const chunk_frames = chunk.len / frame_size;
    for (bars, 0..) |*bar, number| {
        const start = number * frames / outline_bars;
        const end = (number + 1) * frames / outline_bars;
        const step = outlineStep(end - start, chunk_frames);
        var peak: u16 = 0;
        var frame = start;
        while (frame < end) : (frame += step) {
            const wanted = chunk[0 .. @min(chunk_frames, end - frame) * frame_size];
            const got = file.readPositionalAll(io, wanted, info.data_start + frame * frame_size) catch break;
            for (0..got / frame_size) |index| {
                peak = @max(peak, @abs(std.mem.readInt(i16, chunk[index * frame_size ..][0..2], .little)));
            }
        }
        bar.* = level(peak);
    }
    return info;
}

/// The most that a quiet recording is made louder: 18 dB, so that a silent room doesn't roar.
const max_gain_db = 18.0;
/// A little below full scale, as the outline of a long recording may miss its loudest sample.
const target_db = -1.0;

/// What to multiply the samples of a recording by, so that its loudest part nearly has full scale.
/// The microphone records speech quietly, for a small speaker.
pub fn gainOf(bars: *const [outline_bars]u8) f32 {
    const loudest: f32 = @floatFromInt(std.mem.max(u8, bars));
    const peak_db = loudest / 255 * floor_db - floor_db;
    return std.math.pow(f32, 10, std.math.clamp(target_db - peak_db, 0, max_gain_db) / 20);
}

/// The longest name that a user can give: room for the ending and for a number.
pub const max_new_name = 200;

/// A name as it was typed, without spaces around it or an ending.
pub fn cleanName(typed: []const u8) []const u8 {
    const name = std.mem.trim(u8, typed, " ");
    return std.mem.trimEnd(u8, if (std.ascii.endsWithIgnoreCase(name, ".wav")) name[0 .. name.len - 4] else name, " ");
}

/// Why a recording can't have this name, or null when it can.
pub fn nameProblem(name: []const u8) ?[]const u8 {
    if (name.len == 0) return "Type a name.";
    if (name.len > max_new_name) return "The name is too long.";
    if (name[0] == '.') return "A name can't start with a full stop.";
    if (std.mem.indexOfAny(u8, name, "/\x00") != null) return "A name can't have /.";
    return null;
}

/// Gives the file of a recording another name.
fn renameFile(io: std.Io, folder: Dir, old: []const u8, new: []const u8, ending: []const u8) !void {
    var buffers: [2][max_name + 8]u8 = undefined;
    const from = try std.fmt.bufPrint(&buffers[0], "{s}{s}", .{ old, ending });
    const to = try std.fmt.bufPrint(&buffers[1], "{s}{s}", .{ new, ending });
    try renameNew(io, folder, from, to);
}

/// A recording and the text with its name, as they were at one time.
pub const Seen = struct {
    sound: Sound,
    text: TextFile,
    /// Of a transcript.
    version: ?Version,
};

fn seenIn(io: std.Io, folder: Dir, name: []const u8) !Seen {
    var file_name: [max_name + 8]u8 = undefined;
    const sound = try soundOf(io, folder, try std.fmt.bufPrint(&file_name, "{s}.wav", .{name}));
    const text = textOf(io, folder, name, &looked_at);
    return .{ .sound = sound, .text = text.kind, .version = if (text.kind == .transcript) versionOf(text.text) else null };
}

/// Looks at a recording that the user may delete or rename.
pub fn look(io: std.Io, folder_path: []const u8, name: []const u8) !Seen {
    var folder = try Dir.cwd().openDir(io, folder_path, .{});
    defer folder.close(io);
    return seenIn(io, folder, name);
}

/// Checks that a recording and its text are still what was seen, and returns what the text is.
/// Recorder itself may have saved the text `own` since. error.Changed says that they aren't.
fn expectSeen(io: std.Io, folder: Dir, name: []const u8, seen: Seen, own: ?Version) !TextFile {
    const now = seenIn(io, folder, name) catch |err| return if (err == error.FileNotFound) error.Changed else err;
    const is_own = own != null and now.version != null and std.mem.eql(u8, &own.?, &now.version.?);
    if (!std.meta.eql(now.sound, seen.sound)) return error.Changed;
    if (!is_own and (now.text != seen.text or !std.meta.eql(now.version, seen.version))) return error.Changed;
    return now.text;
}

/// Gives a recording and its transcript another name, both or neither. Only what was seen is
/// renamed, or error.Changed says that something else is there.
pub fn rename(io: std.Io, folder_path: []const u8, old: []const u8, new: []const u8, seen: Seen, own: ?Version) !void {
    var folder = try Dir.cwd().openDir(io, folder_path, .{});
    defer folder.close(io);
    const text = try expectSeen(io, folder, old, seen, own);
    // Any text with the new name would then look like the transcript.
    if (textOf(io, folder, new, &looked_at).kind != .none) return error.PathAlreadyExists;
    try renameFile(io, folder, old, new, ".wav");
    if (text != .transcript) return;
    renameFile(io, folder, old, new, ".txt") catch |err| {
        renameFile(io, folder, new, old, ".wav") catch {};
        return err;
    };
}

/// Deletes a recording and its transcript. Any other text with the same name stays. Only what
/// was seen is deleted, or error.Changed says that something else is there.
pub fn delete(io: std.Io, folder_path: []const u8, name: []const u8, seen: Seen, own: ?Version) !void {
    var folder = try Dir.cwd().openDir(io, folder_path, .{});
    defer folder.close(io);
    const text = try expectSeen(io, folder, name, seen, own);
    var file_name: [max_name + 8]u8 = undefined;
    try folder.deleteFile(io, try std.fmt.bufPrint(&file_name, "{s}.wav", .{name}));
    if (text != .transcript) return;
    try folder.deleteFile(io, try std.fmt.bufPrint(&file_name, "{s}.txt", .{name}));
}

/// Reads the text of a recording, and the sentences of a transcript.
pub fn loadText(io: std.Io, folder_path: []const u8, name: []const u8, transcript: *transcripts.Transcript, room: *TextRoom) Loaded {
    var folder = Dir.cwd().openDir(io, folder_path, .{}) catch |err| return .{ .kind = if (err == error.FileNotFound) .none else .other };
    defer folder.close(io);
    var loaded = textOf(io, folder, name, room);
    if (loaded.kind != .transcript) return loaded;
    transcript.parse(loaded.text);
    loaded.version = versionOf(loaded.text);
    return loaded;
}

/// Saves a text with the name of a recording, whole or not at all. It replaces only the version that
/// was seen, or nothing when none was. error.TextChanged says that another text is there.
pub fn saveText(io: std.Io, folder_path: []const u8, name: []const u8, text: []const u8, seen: ?Version) !Version {
    // Recorder couldn't read it any more.
    std.debug.assert(text.len <= transcripts.max_file);
    var folder = try Dir.cwd().openDir(io, folder_path, .{});
    defer folder.close(io);
    var buffer: [max_name + 8]u8 = undefined;
    const file_name = try std.fmt.bufPrint(&buffer, "{s}.txt", .{name});
    // A text that is there keeps the rights that the user gave it.
    const permissions = if (isAbsent(io, folder, file_name)) only_user else kit.paths.permissionsFor(io, folder, file_name);
    var file = try folder.createFileAtomic(io, file_name, .{ .permissions = permissions, .replace = true });
    defer file.deinit(io);
    try file.file.writeStreamingAll(io, text);
    // On disk first, so that a power cut can't leave an empty text.
    try file.file.sync(io);
    // Looked at last, so that a change by another program has the least time to go unseen.
    if (readText(io, folder, name, &looked_at)) |found| {
        if (!std.mem.eql(u8, &versionOf(found), &(seen orelse return error.TextChanged))) return error.TextChanged;
        try file.replace(io);
    } else |problem| {
        if (problem != error.FileNotFound) return error.TextChanged;
        file.link(io) catch |err| switch (err) {
            error.PathAlreadyExists => return error.TextChanged,
            error.OperationUnsupported => {
                // The file system can't do both in one step.
                if (!isAbsent(io, folder, file_name)) return error.TextChanged;
                try file.replace(io);
            },
            else => return err,
        };
    }
    return versionOf(text);
}

/// Saves a text beside another one that has its name, with a number after it. Returns its name.
pub fn saveTextBeside(io: std.Io, folder_path: []const u8, wanted: []const u8, text: []const u8, buffer: *[max_name]u8) ![]const u8 {
    var folder = try Dir.cwd().openDir(io, folder_path, .{});
    defer folder.close(io);
    for (2..max_tries + 1) |number| {
        const name = try freeName(io, folder, wanted, number, buffer) orelse continue;
        _ = saveText(io, folder_path, name, text, null) catch |err| if (err == error.TextChanged) continue else return err;
        return name;
    }
    return error.PathAlreadyExists;
}

/// Deletes a text that is exactly this version, once all of it is in another file.
pub fn dropText(io: std.Io, folder_path: []const u8, name: []const u8, version: Version) void {
    var folder = Dir.cwd().openDir(io, folder_path, .{}) catch return;
    defer folder.close(io);
    const found = readText(io, folder, name, &looked_at) catch return;
    if (!std.mem.eql(u8, &versionOf(found), &version)) return;
    var buffer: [max_name + 8]u8 = undefined;
    folder.deleteFile(io, std.fmt.bufPrint(&buffer, "{s}.txt", .{name}) catch return) catch {};
}

/// A path in a fresh folder for a test, relative to the working directory.
pub fn testFolder(directory: *const std.testing.TmpDir, buffer: []u8) ![]const u8 {
    return std.fmt.bufPrint(buffer, ".zig-cache/tmp/{s}", .{directory.sub_path});
}

/// Gives a recording of a test the transcript of the packing list.
pub fn saveSample(folder_path: []const u8, name: []const u8) !void {
    _ = try saveText(std.testing.io, folder_path, name, transcripts.sample, null);
}

var test_list: List = .{};

test "names follow the time, and titles read well" {
    var buffer: [max_name]u8 = undefined;
    // 2026-12-20 14:07:12 UTC, and 15:07:12 an hour east of it.
    try std.testing.expectEqualStrings("2026-12-20-140712", nameAt(kit.time.Zone.utc.local(1797775632), &buffer));
    const paris: kit.time.Zone = .{ .rule = try .parse("CET-1CEST,M3.5.0,M10.5.0/3") };
    try std.testing.expectEqualStrings("2026-12-20-150712", nameAt(paris.local(1797775632), &buffer));
    var shown: [max_name]u8 = undefined;
    try std.testing.expectEqualStrings("Dec 20, 14:07", title("2026-12-20-140712", &shown));
    try std.testing.expectEqualStrings("Dec 20, 14:07", title("2026-12-20-140712-2", &shown));
    try std.testing.expectEqualStrings("Packing list", title("packing-list", &shown));
    try std.testing.expectEqualStrings("2026 12 20 meeting notes", title("2026-12-20-meeting-notes", &shown));
    try std.testing.expectEqualStrings("2026 12 20 room 7", title("2026-12-20-room-7", &shown));
    try std.testing.expectEqualStrings("2026 1 012 140712", title("2026-1-012-140712", &shown));
    try std.testing.expectEqualStrings("2026 12 +2 140712", title("2026-12-+2-140712", &shown));
}

test "the outline of a long recording is read in places, a short one whole" {
    // A bar of 30 minutes, and one of 10 seconds.
    const long = 30 * 60 * rate / outline_bars;
    const step = outlineStep(long, outline_chunk / 2);
    try std.testing.expect(step > outline_chunk / 2);
    try std.testing.expect(long / step <= chunks_per_bar);
    try std.testing.expectEqual(outline_chunk / 2, outlineStep(10 * rate / outline_bars, outline_chunk / 2));
}

test "the list has the newest recordings of a full folder, and long names" {
    const io = std.testing.io;
    var directory = std.testing.tmpDir(.{});
    defer directory.cleanup();
    var path_buffer: [256]u8 = undefined;
    const folder = try testFolder(&directory, &path_buffer);
    const sound = wav.header(rate, 2) ++ [2]u8{ 1, 0 };
    var name_buffer: [16]u8 = undefined;
    for (0..2 * max_recordings) |number| {
        try directory.dir.writeFile(io, .{ .sub_path = try std.fmt.bufPrint(&name_buffer, "{d:0>4}.wav", .{number}), .data = &sound });
    }
    test_list.read(io, folder);
    try std.testing.expectEqual(max_recordings, test_list.count);
    for (test_list.entries[0..test_list.count], 0..) |*entry, index| {
        try std.testing.expectEqualStrings(try std.fmt.bufPrint(&name_buffer, "{d:0>4}", .{2 * max_recordings - 1 - index}), entry.name());
    }
    // 80 Chinese characters: 240 bytes.
    const characters: [80][3]u8 = @splat("音".*);
    const long: *const [240]u8 = @ptrCast(&characters);
    try directory.dir.writeFile(io, .{ .sub_path = long ++ ".wav", .data = &sound });
    test_list.read(io, folder);
    try std.testing.expect(test_list.find(long) != null);
}

test "levels: silence is zero and full scale is the top" {
    try std.testing.expectEqual(0, level(0));
    try std.testing.expectEqual(255, level(32768));
    try std.testing.expect(level(1000) > 0 and level(1000) < level(10000));
}

test "a take is saved whole, a second one with the same name gets a number" {
    const io = std.testing.io;
    var directory = std.testing.tmpDir(.{});
    defer directory.cleanup();
    var path_buffer: [256]u8 = undefined;
    const folder = try testFolder(&directory, &path_buffer);
    var name: [max_name]u8 = undefined;
    for (0..2) |round| {
        var take = try Take.begin(io, folder, "note");
        var samples: [5000]i16 = undefined;
        for (&samples, 0..) |*value, index| value.* = @intCast(@as(i32, @intCast(index % 200)) * 100 - 10000);
        try take.append(&samples);
        try take.append(samples[0..100]);
        try std.testing.expectEqual(5100, take.samples);
        const saved = try take.save(&name);
        try std.testing.expectEqualStrings(if (round == 0) "note" else "note-2", saved);
    }
    test_list.read(io, folder);
    try std.testing.expectEqual(2, test_list.count);
    const info = readInfo(io, directory.dir, "note.wav").?;
    try std.testing.expectEqual(5100, info.frames());
    try std.testing.expectEqual(5100 * 1000 / rate, test_list.entries[0].duration_ms);
    var bars: [outline_bars]u8 = undefined;
    _ = readOutline(io, folder, "note", &bars).?;
    // Peaks of 10000, about -10 dBFS.
    try std.testing.expect(bars[0] > 150 and bars[0] < 255);
}

test "a discarded take leaves nothing, and a crashed one is recovered" {
    const io = std.testing.io;
    var directory = std.testing.tmpDir(.{});
    defer directory.cleanup();
    var path_buffer: [256]u8 = undefined;
    const folder = try testFolder(&directory, &path_buffer);
    var take = try Take.begin(io, folder, "gone");
    try take.append(&.{ 1, 2, 3 });
    take.discard();
    test_list.read(io, folder);
    try std.testing.expectEqual(0, test_list.count);
    try std.testing.expectError(error.FileNotFound, directory.dir.access(io, ".gone.wav.part", .{}));

    // A crash: the file is left with a header of zero samples and an odd byte at the end.
    var crashed = try Take.begin(io, folder, "2026-12-20-140712");
    try crashed.append(&.{ 5, 6, 7, 8 });
    crashed.file.close(io);
    crashed.folder.close(io);
    const part = try directory.dir.openFile(io, ".2026-12-20-140712.wav.part", .{ .mode = .read_write });
    try part.writePositionalAll(io, "x", wav.header_size + 8);
    part.close(io);
    try std.testing.expectEqual(1, recover(io, folder));
    const info = readInfo(io, directory.dir, "2026-12-20-140712.wav").?;
    try std.testing.expectEqual(4, info.frames());
    const stat = try directory.dir.statFile(io, "2026-12-20-140712.wav", .{});
    try std.testing.expectEqual(wav.header_size + 8, stat.size);
    try std.testing.expectEqual(0, recover(io, folder));

    // One cut short before its first sample leaves no empty recording.
    var empty = try Take.begin(io, folder, "2026-12-20-150000");
    empty.file.close(io);
    empty.folder.close(io);
    try std.testing.expectEqual(0, recover(io, folder));
    try std.testing.expectError(error.FileNotFound, directory.dir.access(io, "2026-12-20-150000.wav", .{}));
    try std.testing.expectError(error.FileNotFound, directory.dir.access(io, ".2026-12-20-150000.wav.part", .{}));
}

test "a take whose header was complete before the crash is recovered beside a recording of its name" {
    const io = std.testing.io;
    var directory = std.testing.tmpDir(.{});
    defer directory.cleanup();
    var path_buffer: [256]u8 = undefined;
    const folder = try testFolder(&directory, &path_buffer);
    const whole = wav.header(rate, 4) ++ [4]u8{ 1, 0, 2, 0 };
    try directory.dir.writeFile(io, .{ .sub_path = "2026-12-20-140712.wav", .data = "kept" });
    try directory.dir.writeFile(io, .{ .sub_path = ".2026-12-20-140712.wav.part", .data = &whole });
    try std.testing.expectEqual(1, recover(io, folder));
    var read: [64]u8 = undefined;
    try std.testing.expectEqualStrings("kept", try directory.dir.readFile(io, "2026-12-20-140712.wav", &read));
    try std.testing.expectEqualSlices(u8, &whole, try directory.dir.readFile(io, "2026-12-20-140712-2.wav", &read));
}

test "a part file that isn't a take stays as it is" {
    const io = std.testing.io;
    var directory = std.testing.tmpDir(.{});
    defer directory.cleanup();
    var path_buffer: [256]u8 = undefined;
    const folder = try testFolder(&directory, &path_buffer);
    const take = wav.header(rate, 0) ++ [2]u8{ 1, 0 };
    const words: [90]u8 = @splat('w');
    const Other = struct { name: []const u8, data: []const u8 };
    for ([_]Other{
        // Other names, whatever is in them. The first is no more than the ending.
        .{ .name = ".wav.part", .data = &take },
        .{ .name = "..wav.part", .data = &take },
        .{ .name = ".a.wav.part", .data = &take },
        .{ .name = "x.wav.part", .data = &take },
        .{ .name = ".test.wav.part", .data = "short" },
        .{ .name = ".other.wav.part", .data = &words },
        .{ .name = ".meeting.wav.part", .data = &take },
        .{ .name = "2026-12-20-140712.wav.part", .data = &take },
        .{ .name = ".2026-12-20-meeting.wav.part", .data = &take },
        .{ .name = ".2026-13-20-140712.wav.part", .data = &take },
        .{ .name = ".2026-1_2-2-140712.wav.part", .data = &take },
        .{ .name = ".+2026-12-2-140712.wav.part", .data = &take },
        .{ .name = ".2026-12-+2-140712.wav.part", .data = &take },
        .{ .name = ".2026-1-012-140712.wav.part", .data = &take },
        // The name of a take, and something else in it.
        .{ .name = ".2026-12-20-140712.wav.part", .data = &words },
        .{ .name = ".2026-12-20-140713.wav.part", .data = "" },
        .{ .name = ".2026-12-20-140714.wav.part", .data = "RIFF" },
        .{ .name = ".2026-12-20-140715.wav.part", .data = &(wav.headerOf(48000, 2, 0) ++ [4]u8{ 1, 0, 2, 0 }) },
    }) |other| {
        try directory.dir.writeFile(io, .{ .sub_path = other.name, .data = other.data });
        try std.testing.expectEqual(0, recover(io, folder));
        var read: [128]u8 = undefined;
        try std.testing.expectEqualSlices(u8, other.data, try directory.dir.readFile(io, other.name, &read));
        try directory.dir.deleteFile(io, other.name);
        // Nothing else came into the folder.
        var listed = try directory.dir.openDir(io, ".", .{ .iterate = true });
        defer listed.close(io);
        var entries = listed.iterate();
        try std.testing.expectEqual(null, try entries.next(io));
    }
}

test "a transcript is saved beside its recording and read back" {
    const io = std.testing.io;
    var directory = std.testing.tmpDir(.{});
    defer directory.cleanup();
    var path_buffer: [256]u8 = undefined;
    const folder = try testFolder(&directory, &path_buffer);
    const Static = struct {
        var transcript: transcripts.Transcript = .{};
        var text: TextRoom = undefined;
    };
    // The user's own file, with a name that a save could want.
    try directory.dir.writeFile(io, .{ .sub_path = ".packing-list.txt.new", .data = "mine" });
    const first = try saveText(io, folder, "packing-list", transcripts.sample, null);
    // Whoever may not read the text now may not read the next one either.
    if (std.Io.File.Permissions.has_executable_bit) try directory.dir.setFilePermissions(io, "packing-list.txt", .fromMode(0o600), .{});
    _ = try saveText(io, folder, "packing-list", transcripts.sample, first);
    if (std.Io.File.Permissions.has_executable_bit) try std.testing.expectEqual(0o600, (try directory.dir.statFile(io, "packing-list.txt", .{})).permissions.toMode() & 0o777);
    var draft: [16]u8 = undefined;
    try std.testing.expectEqualStrings("mine", try directory.dir.readFile(io, ".packing-list.txt.new", &draft));
    const loaded = loadText(io, folder, "packing-list", &Static.transcript, &Static.text);
    try std.testing.expectEqual(.transcript, loaded.kind);
    try std.testing.expectEqual(first, loaded.version.?);
    try std.testing.expectEqualStrings(transcripts.sample, loaded.text);
    try std.testing.expectEqual(3, Static.transcript.count);
    try std.testing.expectEqual(.none, loadText(io, folder, "other", &Static.transcript, &Static.text).kind);
}

/// Sets which rights every new file loses, and gives the ones from before.
fn setMask(mask: u32) u32 {
    if (@import("builtin").os.tag == .linux) return @intCast(std.os.linux.syscall1(.umask, mask));
    return std.c.umask(@intCast(mask));
}

test "a new take, its text and a copy are for the user alone, and a text that is there keeps its rights" {
    if (@import("builtin").os.tag == .windows) return error.SkipZigTest;
    const io = std.testing.io;
    const old_mask = setMask(0o022);
    defer _ = setMask(old_mask);
    for ([_]u32{ 0o022, 0o002 }) |mask| {
        _ = setMask(mask);
        var directory = std.testing.tmpDir(.{});
        defer directory.cleanup();
        var path_buffer: [256]u8 = undefined;
        const folder = try testFolder(&directory, &path_buffer);
        const expectMode = struct {
            fn of(dir: Dir, name: []const u8, mode: u32) !void {
                errdefer std.debug.print("{s}\n", .{name});
                try std.testing.expectEqual(mode, (try dir.statFile(std.testing.io, name, .{})).permissions.toMode() & 0o777);
            }
        }.of;
        var take: Take = try .begin(io, folder, "talk");
        try expectMode(directory.dir, ".talk.wav.part", 0o600);
        try take.append(&.{ 1, 2, 3 });
        var saved: [max_name]u8 = undefined;
        _ = try take.save(&saved);
        try expectMode(directory.dir, "talk.wav", 0o600);
        const first = try saveText(io, folder, "talk", "one", null);
        try expectMode(directory.dir, "talk.txt", 0o600);
        const second = try saveText(io, folder, "talk", "two", first);
        try expectMode(directory.dir, "talk.txt", 0o600);
        var name: [max_name]u8 = undefined;
        try std.testing.expectEqualStrings("talk-2", try saveTextBeside(io, folder, "talk", "three", &name));
        try expectMode(directory.dir, "talk-2.txt", 0o600);
        // The user has shared it.
        try directory.dir.setFilePermissions(io, "talk.txt", .fromMode(0o644), .{});
        _ = try saveText(io, folder, "talk", "four", second);
        try expectMode(directory.dir, "talk.txt", 0o644);
    }
}

test "a text that wasn't seen is never replaced, and the new one goes beside it" {
    const io = std.testing.io;
    var directory = std.testing.tmpDir(.{});
    defer directory.cleanup();
    var path_buffer: [256]u8 = undefined;
    const folder = try testFolder(&directory, &path_buffer);
    var read: [64]u8 = undefined;
    // One that came before the first save, and one that changed after it.
    try directory.dir.writeFile(io, .{ .sub_path = "take.txt", .data = "mine" });
    try std.testing.expectError(error.TextChanged, saveText(io, folder, "take", "new", null));
    try std.testing.expectError(error.TextChanged, saveText(io, folder, "take", "new", versionOf("seen before")));
    try std.testing.expectEqualStrings("mine", try directory.dir.readFile(io, "take.txt", &read));
    // A name that a recording or another text has is no place for it.
    try directory.dir.writeFile(io, .{ .sub_path = "take-2.wav", .data = "sound" });
    try directory.dir.writeFile(io, .{ .sub_path = "take-3.txt", .data = "mine too" });
    var name: [max_name]u8 = undefined;
    try std.testing.expectEqualStrings("take-4", try saveTextBeside(io, folder, "take", "new", &name));
    try std.testing.expectEqualStrings("new", try directory.dir.readFile(io, "take-4.txt", &read));
    try std.testing.expectEqualStrings("mine too", try directory.dir.readFile(io, "take-3.txt", &read));
    // The version that was seen is replaced, and one that is gone comes back.
    const second = try saveText(io, folder, "take", "second", versionOf("mine"));
    try directory.dir.deleteFile(io, "take.txt");
    _ = try saveText(io, folder, "take", "third", second);
    try std.testing.expectEqualStrings("third", try directory.dir.readFile(io, "take.txt", &read));
    try std.testing.expectError(error.FileNotFound, saveText(io, "/no/such/folder", "take", "new", null));
}

test "a new take has the name of neither a recording nor a text" {
    const io = std.testing.io;
    var directory = std.testing.tmpDir(.{});
    defer directory.cleanup();
    var path_buffer: [256]u8 = undefined;
    const folder = try testFolder(&directory, &path_buffer);
    try directory.dir.writeFile(io, .{ .sub_path = "2026-12-20-140712.txt", .data = "mine" });
    try directory.dir.writeFile(io, .{ .sub_path = "2026-12-20-140712-2.wav", .data = "kept" });
    var take = try Take.begin(io, folder, "2026-12-20-140712");
    try take.append(&.{ 1, 2, 3 });
    var name: [max_name]u8 = undefined;
    try std.testing.expectEqualStrings("2026-12-20-140712-3", try take.save(&name));
    // The same after a crash.
    const crashed = wav.header(rate, 0) ++ [2]u8{ 1, 0 };
    try directory.dir.writeFile(io, .{ .sub_path = ".2026-12-20-140712.wav.part", .data = &crashed });
    try std.testing.expectEqual(1, recover(io, folder));
    try std.testing.expect(readInfo(io, directory.dir, "2026-12-20-140712-4.wav") != null);
    var read: [16]u8 = undefined;
    try std.testing.expectEqualStrings("mine", try directory.dir.readFile(io, "2026-12-20-140712.txt", &read));
    try std.testing.expectEqualStrings("kept", try directory.dir.readFile(io, "2026-12-20-140712-2.wav", &read));
    // The list tells a text of the user from a transcript, as the notes do.
    try directory.dir.writeFile(io, .{ .sub_path = "2026-12-20-140712-3.txt", .data = "mine" });
    try saveSample(folder, "2026-12-20-140712-4");
    test_list.read(io, folder);
    try std.testing.expect(!test_list.entries[test_list.find("2026-12-20-140712-3").?].has_transcript);
    try std.testing.expect(test_list.entries[test_list.find("2026-12-20-140712-4").?].has_transcript);
}

test "a second Recorder leaves a take alone that is still being written" {
    const io = std.testing.io;
    var directory = std.testing.tmpDir(.{});
    defer directory.cleanup();
    var path_buffer: [256]u8 = undefined;
    const folder = try testFolder(&directory, &path_buffer);
    var take = try Take.begin(io, folder, "2026-12-20-140712");
    // Before the first sample, and after some.
    try std.testing.expectEqual(0, recover(io, folder));
    try take.append(&.{ 1, 2, 3 });
    try std.testing.expectEqual(0, recover(io, folder));
    try take.append(&.{ 4, 5 });
    var name: [max_name]u8 = undefined;
    try std.testing.expectEqualStrings("2026-12-20-140712", try take.save(&name));
    try std.testing.expectEqual(5, readInfo(io, directory.dir, "2026-12-20-140712.wav").?.frames());
    // One that isn't finished before its Recorder ends is saved by the next.
    var left = try Take.begin(io, folder, "2026-12-20-150000");
    try left.append(&.{ 1, 2 });
    try std.testing.expectEqual(0, recover(io, folder));
    left.file.close(io);
    left.folder.close(io);
    try std.testing.expectEqual(1, recover(io, folder));
}

test "a recording and its transcript get a new name together, and nothing is replaced" {
    const io = std.testing.io;
    var directory = std.testing.tmpDir(.{});
    defer directory.cleanup();
    var path_buffer: [256]u8 = undefined;
    const folder = try testFolder(&directory, &path_buffer);
    const sound = wav.header(rate, 2) ++ [2]u8{ 1, 0 };
    try directory.dir.writeFile(io, .{ .sub_path = "a.wav", .data = &sound });
    try directory.dir.writeFile(io, .{ .sub_path = "a.txt", .data = transcripts.sample });
    try directory.dir.writeFile(io, .{ .sub_path = "taken.wav", .data = "kept" });
    try directory.dir.writeFile(io, .{ .sub_path = "notes.txt", .data = "mine" });
    try std.testing.expectError(error.PathAlreadyExists, rename(io, folder, "a", "taken", try look(io, folder, "a"), null));
    try std.testing.expectError(error.PathAlreadyExists, rename(io, folder, "a", "notes", try look(io, folder, "a"), null));
    try std.testing.expectEqual(.transcript, textFileIn(io, folder, "a"));
    try rename(io, folder, "a", "talk 1", try look(io, folder, "a"), null);
    try std.testing.expect(readInfo(io, directory.dir, "talk 1.wav") != null);
    try std.testing.expectEqual(.transcript, textFileIn(io, folder, "talk 1"));
    try std.testing.expectEqual(.none, textFileIn(io, folder, "a"));
    var read: [16]u8 = undefined;
    try std.testing.expectEqualStrings("kept", try directory.dir.readFile(io, "taken.wav", &read));
    // A text of the user stays with its own name, also when the recording goes.
    try rename(io, folder, "talk 1", "b", try look(io, folder, "talk 1"), null);
    try directory.dir.writeFile(io, .{ .sub_path = "b.txt", .data = "mine" });
    try rename(io, folder, "b", "c", try look(io, folder, "b"), null);
    try std.testing.expectEqual(.other, textFileIn(io, folder, "b"));
    try rename(io, folder, "c", "b2", try look(io, folder, "c"), null);
    try directory.dir.writeFile(io, .{ .sub_path = "b2.txt", .data = "mine" });
    try delete(io, folder, "b2", try look(io, folder, "b2"), null);
    try std.testing.expectError(error.FileNotFound, directory.dir.access(io, "b2.wav", .{}));
    try std.testing.expectEqualStrings("mine", try directory.dir.readFile(io, "b2.txt", &read));
    try std.testing.expectError(error.FileNotFound, look(io, folder, "b2"));
    // Its own transcript goes with it.
    try directory.dir.writeFile(io, .{ .sub_path = "d.wav", .data = &sound });
    try directory.dir.writeFile(io, .{ .sub_path = "d.txt", .data = transcripts.sample });
    try delete(io, folder, "d", try look(io, folder, "d"), null);
    try std.testing.expectEqual(.none, textFileIn(io, folder, "d"));
}

/// Text of a user that fills a file up to a size, with a timed line at one end or without one.
fn testNotes(size: usize, line: []const u8, is_first: bool) []const u8 {
    const Static = struct {
        var text: [transcripts.max_file + 1]u8 = undefined;
    };
    for (Static.text[0..size], 0..) |*byte, index| byte.* = if (index % 60 == 59) '\n' else 'n';
    const start = if (is_first) 0 else size - line.len;
    @memcpy(Static.text[start..][0..line.len], line);
    if (!is_first) Static.text[start - 1] = '\n';
    return Static.text[0..size];
}

test "all of a text says whose it is, and it then follows its recording or stays" {
    const io = std.testing.io;
    var directory = std.testing.tmpDir(.{});
    defer directory.cleanup();
    var path_buffer: [256]u8 = undefined;
    const folder = try testFolder(&directory, &path_buffer);
    const Static = struct {
        var transcript: transcripts.Transcript = .{};
        var room: TextRoom = undefined;
        var read: TextRoom = undefined;
    };
    const sound = wav.header(rate, 2) ++ [2]u8{ 1, 0 };
    const line = "[00:00:00.000 --> 00:00:01.000]  Hello.\n";
    const mark = "[Unfinished] The text goes up to 00:00:01.000.\n";
    const Case = struct { size: usize, line: []const u8 = line, is_first: bool = false, kind: TextFile };
    for ([_]Case{
        // Long notes before the first sentence, or before the mark.
        .{ .size = 6642, .kind = .transcript },
        .{ .size = 6642, .line = mark, .kind = .transcript },
        .{ .size = 6642, .line = "", .kind = .other },
        .{ .size = 102_342, .is_first = true, .kind = .transcript },
        // Both sides of the limit.
        .{ .size = transcripts.max_file, .kind = .transcript },
        .{ .size = transcripts.max_file, .line = "", .kind = .other },
        .{ .size = transcripts.max_file + 1, .is_first = true, .kind = .too_large },
        .{ .size = transcripts.max_file + 1, .line = "", .kind = .too_large },
    }) |case| {
        const text = testNotes(case.size, case.line, case.is_first);
        try directory.dir.writeFile(io, .{ .sub_path = "a.wav", .data = &sound });
        try directory.dir.writeFile(io, .{ .sub_path = "a.txt", .data = text });
        const belongs = case.kind == .transcript;
        // Everyone who asks gets the same answer.
        test_list.read(io, folder);
        try std.testing.expectEqual(belongs, test_list.entries[0].has_transcript);
        const loaded = loadText(io, folder, "a", &Static.transcript, &Static.room);
        const seen = try look(io, folder, "a");
        try std.testing.expectEqual(case.kind, loaded.kind);
        try std.testing.expectEqual(case.kind, seen.text);
        try std.testing.expectEqual(loaded.version, seen.version);
        if (belongs) try std.testing.expectEqualStrings(text, loaded.text);
        try rename(io, folder, "a", "b", seen, null);
        const now = if (belongs) "b.txt" else "a.txt";
        try std.testing.expectEqualStrings(text, try directory.dir.readFile(io, now, &Static.read));
        // A change far behind the start is noticed too.
        if (belongs) {
            const before = try look(io, folder, "b");
            const file = try directory.dir.openFile(io, now, .{ .mode = .read_write });
            try file.writePositionalAll(io, "x", text.len - case.line.len - 2);
            file.close(io);
            try std.testing.expectError(error.Changed, rename(io, folder, "b", "c", before, null));
            try std.testing.expectError(error.Changed, delete(io, folder, "b", before, null));
        }
        try delete(io, folder, "b", try look(io, folder, "b"), null);
        try std.testing.expectError(error.FileNotFound, directory.dir.access(io, "b.wav", .{}));
        if (belongs) {
            try std.testing.expectError(error.FileNotFound, directory.dir.access(io, now, .{}));
        } else try std.testing.expectEqualStrings(text, try directory.dir.readFile(io, now, &Static.read));
        directory.dir.deleteFile(io, "a.txt") catch {};
    }
}

test "pipes in the folder keep nobody waiting, and the recordings beside them are listed" {
    if (@import("builtin").os.tag == .windows) return error.SkipZigTest;
    const io = std.testing.io;
    var directory = std.testing.tmpDir(.{});
    defer directory.cleanup();
    var path_buffer: [256]u8 = undefined;
    const folder = try testFolder(&directory, &path_buffer);
    const sound = wav.header(rate, 2) ++ [2]u8{ 1, 0 };
    for ([_][]const u8{ "talk.wav", "note.wav", ".2026-12-20-140712.wav.part" }) |name| try directory.dir.writeFile(io, .{ .sub_path = name, .data = &sound });
    try saveSample(folder, "note");
    var paths: [3][160]u8 = undefined;
    var pipes: [3][]const u8 = undefined;
    for (&paths, &pipes, [_][]const u8{ "feed.wav", "talk.txt", ".2026-12-20-140711.wav.part" }) |*path, *pipe, name| pipe.* = try std.fmt.bufPrint(path, "{s}/{s}", .{ folder, name });
    var test_pipes: kit.paths.TestPipes = try .make(io, &pipes);
    try directory.dir.symLink(io, "feed.wav", "link.wav", .{});
    try directory.dir.symLink(io, "talk.txt", "feed.txt", .{});
    const Static = struct {
        var transcript: transcripts.Transcript = .{};
        var room: TextRoom = undefined;
    };
    const recovered = recover(io, folder);
    test_list.read(io, folder);
    const loaded = loadText(io, folder, "talk", &Static.transcript, &Static.room);
    var bars: [outline_bars]u8 = undefined;
    const outline = readOutline(io, folder, "feed", &bars);
    const saved = saveText(io, folder, "talk", "new", null);
    const renamed = rename(io, folder, "note", "talk", try look(io, folder, "note"), null);
    try rename(io, folder, "talk", "speech", try look(io, folder, "talk"), null);
    try test_pipes.expectNoWait();
    try std.testing.expectEqual(1, recovered);
    try std.testing.expectEqual(3, test_list.count);
    for ([_][]const u8{ "talk", "note", "2026-12-20-140712" }) |name| {
        const entry = &test_list.entries[test_list.find(name) orelse return error.NotListed];
        try std.testing.expectEqual(std.mem.eql(u8, name, "note"), entry.has_transcript);
    }
    try std.testing.expectEqual(.other, loaded.kind);
    try std.testing.expectEqual(null, outline);
    try std.testing.expectError(error.TextChanged, saved);
    try std.testing.expectError(error.PathAlreadyExists, renamed);
    // The pipe is no text of the recording, so it stays.
    try std.testing.expectEqual(.named_pipe, (try directory.dir.statFile(io, "talk.txt", .{})).kind);
}

test "a typed name loses its ending, and one that can't be a file is refused" {
    try std.testing.expectEqualStrings("Talk", cleanName("  Talk.WAV "));
    try std.testing.expectEqualStrings("", cleanName(" .wav"));
    try std.testing.expectEqual(null, nameProblem("会议 1"));
    for ([_][]const u8{ "", ".hidden", "a/b", &@as([max_new_name + 1]u8, @splat('x')) }) |name| try std.testing.expect(nameProblem(name) != null);
}

test "a quiet recording is played louder, a loud one as it is, and silence doesn't roar" {
    var bars: [outline_bars]u8 = @splat(0);
    try std.testing.expectApproxEqAbs(7.94, gainOf(&bars), 0.01);
    bars[50] = level(32768);
    try std.testing.expectEqual(1, gainOf(&bars));
    // -13 dBFS, 12 dB below the target.
    bars[50] = level(7336);
    try std.testing.expectApproxEqAbs(3.98, gainOf(&bars), 0.1);
}
