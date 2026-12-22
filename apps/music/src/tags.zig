//! Reads the title, artist, album, track, length and cover of a song from its file: ID3 in MP3
//! and WAV, comments in FLAC, Ogg Vorbis and Opus, and the atoms of M4A.
//!
//! Files come from anywhere, so nothing in them is trusted. Every part is read through a Window,
//! which gives nothing past the end of the file and only so much of one file. A file that is cut
//! or made to confuse gives fewer tags, and never an error.

const std = @import("std");
const kit = @import("kit");

/// The longest title, artist or album in bytes. The screen shows far less.
pub const max_text = 160;

pub const Kind = enum {
    mp3,
    flac,
    ogg,
    opus,
    m4a,
    wav,

    /// The kind of a file by its name, such as "song.mp3".
    pub fn of(name: []const u8) ?Kind {
        const extension = std.fs.path.extension(name);
        if (extension.len < 2) return null;
        for (std.enums.values(Kind)) |kind| if (std.ascii.eqlIgnoreCase(extension[1..], @tagName(kind))) return kind;
        return null;
    }
};

/// A line of valid UTF-8 without control characters.
pub const Text = struct {
    buffer: [max_text]u8 = undefined,
    length: u8 = 0,

    pub fn slice(self: *const Text) []const u8 {
        return std.mem.trimEnd(u8, self.buffer[0..self.length], " ");
    }

    pub fn isEmpty(self: *const Text) bool {
        return self.slice().len == 0;
    }

    /// Adds a character. False when the line is full.
    fn add(self: *Text, code: u21) bool {
        const shown: u21 = if (code < ' ' or code == 0x7F or (code >= 0x80 and code < 0xA0)) ' ' else code;
        if (shown == ' ' and self.length == 0) return true;
        var bytes: [4]u8 = undefined;
        const length = std.unicode.utf8Encode(shown, &bytes) catch return true;
        if (self.length + length > self.buffer.len) return false;
        @memcpy(self.buffer[self.length..][0..length], bytes[0..length]);
        self.length += length;
        return true;
    }

    /// Takes text of one byte or more for each character. Bytes that aren't valid UTF-8 are taken
    /// as Latin-1, as old files have it, whatever they claim.
    pub fn set(self: *Text, bytes: []const u8) void {
        self.length = 0;
        const text = bytes[0 .. std.mem.indexOfScalar(u8, bytes, 0) orelse bytes.len];
        // The last character of a long text may be cut where reading stopped.
        const whole = if (text.len < max_text) text else kit.utf8.cut(text, text.len - 3);
        const is_utf8 = std.unicode.utf8ValidateSlice(whole);
        var at: usize = 0;
        while (at < text.len) {
            if (is_utf8) {
                const decoded = kit.utf8.decode(text, at);
                if (decoded.code == kit.utf8.replacement and at >= whole.len) return;
                if (!self.add(decoded.code)) return;
                at += decoded.length;
            } else {
                if (!self.add(text[at])) return;
                at += 1;
            }
        }
    }

    fn setUtf16(self: *Text, bytes: []const u8, default: std.lang.Endian) void {
        self.length = 0;
        var endian = default;
        var at: usize = 0;
        while (at + 2 <= bytes.len) {
            const unit = std.mem.readInt(u16, bytes[at..][0..2], endian);
            at += 2;
            if (at == 2 and (unit == 0xFEFF or unit == 0xFFFE)) {
                if (unit == 0xFFFE) endian = if (endian == .little) .big else .little;
                continue;
            }
            if (unit == 0) return;
            var code: u21 = unit;
            if (unit >= 0xD800 and unit < 0xE000) {
                code = kit.utf8.replacement;
                if (unit < 0xDC00 and at + 2 <= bytes.len) {
                    const low = std.mem.readInt(u16, bytes[at..][0..2], endian);
                    if (low >= 0xDC00 and low < 0xE000) {
                        code = 0x10000 + ((@as(u21, unit) - 0xD800) << 10) + (low - 0xDC00);
                        at += 2;
                    }
                }
            }
            if (!self.add(code)) return;
        }
    }
};

/// Where a cover is in the file.
pub const Picture = struct {
    /// Null when its bytes don't lie together: then only ffmpeg can take it out.
    offset: ?u64 = null,
    length: u32 = 0,
    is_png: bool = false,
};

pub const Tags = struct {
    title: Text = .{},
    artist: Text = .{},
    album: Text = .{},
    track: u16 = 0,
    /// 0 when the file doesn't say.
    seconds: u32 = 0,
    picture: ?Picture = null,
};

/// The bytes of a song: a file, or memory in tests.
pub const Source = union(enum) {
    file: struct { io: std.Io, file: std.Io.File, size: u64 },
    bytes: []const u8,

    fn size(self: *const Source) u64 {
        return switch (self.*) {
            .file => |file| file.size,
            .bytes => |bytes| bytes.len,
        };
    }

    fn read(self: *const Source, offset: u64, buffer: []u8) usize {
        switch (self.*) {
            .file => |file| return file.file.readPositionalAll(file.io, buffer, offset) catch 0,
            .bytes => |bytes| {
                if (offset >= bytes.len) return 0;
                const part = bytes[@intCast(offset)..][0..@min(buffer.len, bytes.len - offset)];
                @memcpy(buffer[0..part.len], part);
                return part.len;
            },
        }
    }
};

/// How many times a file is read at most, at window_size each.
const max_reads = 400;
const window_size = 4096;

/// A part of a file in memory, which moves to where the next bytes are asked for.
const Window = struct {
    source: Source,
    size: u64,
    start: u64 = 0,
    length: usize = 0,
    reads: usize = 0,
    bytes: [window_size]u8 = undefined,

    fn init(source: Source) Window {
        return .{ .source = source, .size = source.size() };
    }

    /// These bytes of the file, until the next call. Null when they aren't all there.
    fn get(self: *Window, offset: u64, count: usize) ?[]const u8 {
        if (count > window_size or offset > self.size or count > self.size - offset) return null;
        if (offset < self.start or offset + count > self.start + self.length) {
            if (self.reads == max_reads) return null;
            self.reads += 1;
            self.start = offset;
            self.length = self.source.read(offset, &self.bytes);
            if (count > self.length) return null;
        }
        return self.bytes[@intCast(offset - self.start)..][0..count];
    }

    /// As many of these bytes as there are.
    fn some(self: *Window, offset: u64, count: usize) []const u8 {
        if (offset >= self.size) return "";
        return self.get(offset, @intCast(@min(count, window_size, self.size - offset))) orelse "";
    }

    fn int(self: *Window, comptime T: type, offset: u64, endian: std.lang.Endian) ?T {
        const count = @divExact(@typeInfo(T).int.bits, 8);
        const bytes = self.get(offset, count) orelse return null;
        return std.mem.readInt(T, bytes[0..count], endian);
    }

    fn has(self: *Window, offset: u64, text: []const u8) bool {
        return std.mem.eql(u8, self.get(offset, text.len) orelse return false, text);
    }
};

const png_start = "\x89PNG\r\n\x1a\n";

fn pictureAt(window: *Window, offset: u64, length: u64) ?Picture {
    if (length < 16 or offset > window.size or length > window.size - offset) return null;
    return .{ .offset = offset, .length = std.math.cast(u32, length) orelse return null, .is_png = window.has(offset, png_start) };
}

/// The number at the start of a text such as "3/12".
fn leadingNumber(text: []const u8) u16 {
    const trimmed = std.mem.trimStart(u8, text, " \x00");
    var end: usize = 0;
    while (end < trimmed.len and std.ascii.isDigit(trimmed[end])) end += 1;
    return std.fmt.parseInt(u16, trimmed[0..end], 10) catch 0;
}

fn secondsOf(count: u64, rate: u64) u32 {
    if (rate == 0) return 0;
    const seconds = (count +| rate / 2) / rate;
    // Longer than a day is a wrong number, not a song.
    return if (seconds > 86_400) 0 else @intCast(seconds);
}

// ID3

/// Four bytes of seven bits each, as ID3 writes sizes.
fn syncSafe(bytes: *const [4]u8) ?u32 {
    var value: u32 = 0;
    for (bytes) |byte| {
        if (byte >= 0x80) return null;
        value = value << 7 | byte;
    }
    return value;
}

/// The bytes of a tag in order. With unsynchronisation a zero was put after each 0xFF, which is
/// left out here.
const Bytes = struct {
    window: *Window,
    at: u64,
    end: u64,
    has_zeros: bool,

    fn next(self: *Bytes) ?u8 {
        if (self.at >= self.end) return null;
        const byte = (self.window.get(self.at, 1) orelse return null)[0];
        self.at += 1;
        if (self.has_zeros and byte == 0xFF and self.at < self.end) {
            if ((self.window.get(self.at, 1) orelse return null)[0] == 0) self.at += 1;
        }
        return byte;
    }

    fn fill(self: *Bytes, buffer: []u8) []u8 {
        for (buffer, 0..) |*byte, index| byte.* = self.next() orelse return buffer[0..index];
        return buffer;
    }

    fn skip(self: *Bytes, count: u64) void {
        if (!self.has_zeros) {
            self.at = @min(self.end, self.at +| count);
        } else for (0..@intCast(@min(count, self.end - self.at))) |_| _ = self.next() orelse return;
    }
};

const Frame = enum { title, artist, album, track, picture };

fn frameOf(name: []const u8) ?Frame {
    const names = [_]struct { []const u8, Frame }{
        .{ "TIT2", .title }, .{ "TT2", .title },  .{ "TPE1", .artist }, .{ "TP1", .artist },   .{ "TALB", .album },
        .{ "TAL", .album },  .{ "TRCK", .track }, .{ "TRK", .track },   .{ "APIC", .picture }, .{ "PIC", .picture },
    };
    for (names) |each| if (std.mem.eql(u8, name, each[0])) return each[1];
    return null;
}

/// Text in the encoding that its first byte names.
fn frameText(bytes: *Bytes, into: *Text) void {
    const encoding = bytes.next() orelse return;
    var buffer: [2 * max_text + 2]u8 = undefined;
    const text = bytes.fill(&buffer);
    switch (encoding) {
        1 => into.setUtf16(text, .little),
        2 => into.setUtf16(text, .big),
        else => into.set(text),
    }
}

/// A picture frame. Only the front cover replaces a picture that came before.
fn framePicture(bytes: *Bytes, is_old: bool, tags: *Tags) void {
    const encoding = bytes.next() orelse return;
    // The type of the file: three letters in the oldest version, else a line that ends in zero.
    if (is_old) bytes.skip(3) else for (0..64) |_| {
        if ((bytes.next() orelse return) == 0) break;
    } else return;
    const is_front = (bytes.next() orelse return) == 3;
    if (tags.picture != null and !is_front) return;
    // The description, in characters of one or two bytes.
    const is_wide = encoding == 1 or encoding == 2;
    for (0..512) |_| {
        const first = bytes.next() orelse return;
        const second = if (is_wide) bytes.next() orelse return else 0;
        if (first == 0 and second == 0) break;
    } else return;
    if (bytes.has_zeros) {
        tags.picture = .{};
    } else if (pictureAt(bytes.window, bytes.at, bytes.end - bytes.at)) |picture| tags.picture = picture;
}

/// Reads an ID3 tag of version 2. Returns where it ends, or null when there is none.
fn readId3(window: *Window, start: u64, tags: *Tags) ?u64 {
    const header = (window.get(start, 10) orelse return null)[0..10].*;
    if (!std.mem.startsWith(u8, &header, "ID3")) return null;
    const version = header[3];
    const size = syncSafe(header[6..10]) orelse return null;
    const end = start + 10 + size;
    if (version < 2 or version > 4) return end;
    var bytes: Bytes = .{ .window = window, .at = start + 10, .end = @min(end, window.size), .has_zeros = header[5] & 0x80 != 0 and version < 4 };
    if (header[5] & 0x40 != 0 and version > 2) {
        // An extended header. Its size counts itself only in version 4.
        var length: [4]u8 = undefined;
        if (bytes.fill(&length).len < 4) return end;
        if (version == 4) bytes.skip((syncSafe(&length) orelse return end) -| 4) else bytes.skip(std.mem.readInt(u32, &length, .big));
    }
    const name_length: usize = if (version == 2) 3 else 4;
    while (true) {
        var frame_header: [10]u8 = undefined;
        const head = frame_header[0..if (version == 2) 6 else 10];
        if (bytes.fill(head).len < head.len or head[0] == 0) break;
        const length: u32 = switch (version) {
            2 => std.mem.readInt(u24, head[3..6], .big),
            3 => std.mem.readInt(u32, head[4..8], .big),
            // Some programs write a plain number where version 4 wants seven bits a byte.
            else => syncSafe(head[4..8]) orelse std.mem.readInt(u32, head[4..8], .big),
        };
        const flags: u8 = if (version == 2) 0 else head[9];
        // Compressed or encrypted.
        const is_packed = if (version == 3) flags & 0xC0 != 0 else flags & 0x0C != 0;
        var content = bytes;
        bytes.skip(length);
        content.end = bytes.at;
        if (version == 4) {
            content.has_zeros = flags & 0x02 != 0;
            // The size without the zeros comes first.
            if (flags & 0x01 != 0) content.skip(4);
        }
        if (is_packed) continue;
        switch (frameOf(head[0..name_length]) orelse continue) {
            .title => frameText(&content, &tags.title),
            .artist => frameText(&content, &tags.artist),
            .album => frameText(&content, &tags.album),
            .track => {
                var text: Text = .{};
                frameText(&content, &text);
                tags.track = leadingNumber(text.slice());
            },
            .picture => framePicture(&content, version == 2, tags),
        }
    }
    return end;
}

/// The old tag in the last 128 bytes, for what the new one didn't say.
fn readId3v1(window: *Window, tags: *Tags) bool {
    if (window.size < 128) return false;
    const found = window.get(window.size - 128, 128) orelse return false;
    if (!std.mem.startsWith(u8, found, "TAG")) return false;
    if (tags.title.isEmpty()) tags.title.set(found[3..33]);
    if (tags.artist.isEmpty()) tags.artist.set(found[33..63]);
    if (tags.album.isEmpty()) tags.album.set(found[63..93]);
    if (tags.track == 0 and found[125] == 0) tags.track = found[126];
    return true;
}

// MP3

const Mpeg = struct {
    size: u32,
    samples: u32,
    rate: u32,
    bits: u32,
    is_mono: bool,
    is_first_version: bool,

    fn parse(bytes: *const [4]u8) ?Mpeg {
        const head = std.mem.readInt(u32, bytes, .big);
        // Only layer 3 of versions 1, 2 and 2.5.
        if (head >> 21 != 0x7FF or head >> 17 & 3 != 1) return null;
        const version = head >> 19 & 3;
        const rate_index = head >> 10 & 3;
        const bits_index = head >> 12 & 15;
        if (version == 1 or rate_index == 3 or bits_index == 0 or bits_index == 15) return null;
        const is_first = version == 3;
        const kilobits: u32 = if (is_first)
            ([_]u16{ 0, 32, 40, 48, 56, 64, 80, 96, 112, 128, 160, 192, 224, 256, 320 })[bits_index]
        else
            ([_]u16{ 0, 8, 16, 24, 32, 40, 48, 56, 64, 80, 96, 112, 128, 144, 160 })[bits_index];
        const rate = ([_]u32{ 44100, 48000, 32000 })[rate_index] >> (if (is_first) 0 else if (version == 2) 1 else 2);
        const samples: u32 = if (is_first) 1152 else 576;
        return .{
            .size = samples / 8 * kilobits * 1000 / rate + (head >> 9 & 1),
            .samples = samples,
            .rate = rate,
            .bits = kilobits * 1000,
            .is_mono = head >> 6 & 3 == 3,
            .is_first_version = is_first,
        };
    }
};

/// The length of the MPEG audio from here to the end. The first frame may say how many follow;
/// otherwise all are taken to be as large as the first.
fn mpegSeconds(window: *Window, start: u64, end: u64) u32 {
    var at = start;
    // Some files have a little rubbish before the first frame.
    const mpeg = while (at < @min(end, start + (64 << 10))) : (at += 1) {
        const bytes = window.get(at, 4) orelse return 0;
        if (bytes[0] != 0xFF) continue;
        const found = Mpeg.parse(bytes[0..4]) orelse continue;
        // A second frame follows, so this isn't chance.
        const next = window.get(at + found.size, 4) orelse if (at + found.size == end) break found else continue;
        if (Mpeg.parse(next[0..4])) |second| if (second.rate == found.rate) break found;
    } else return 0;
    const side: u64 = if (mpeg.is_first_version) (if (mpeg.is_mono) 17 else 32) else (if (mpeg.is_mono) 9 else 17);
    if (window.has(at + 4 + side, "Xing") or window.has(at + 4 + side, "Info")) {
        const flags = window.int(u32, at + 4 + side + 4, .big) orelse 0;
        if (flags & 1 != 0) if (window.int(u32, at + 4 + side + 8, .big)) |count| return secondsOf(@as(u64, count) * mpeg.samples, mpeg.rate);
    }
    if (window.has(at + 36, "VBRI")) if (window.int(u32, at + 36 + 14, .big)) |count| return secondsOf(@as(u64, count) * mpeg.samples, mpeg.rate);
    return secondsOf((end - at) * 8, mpeg.bits);
}

fn readMp3(window: *Window, tags: *Tags) void {
    var start: u64 = 0;
    // Some files have more than one tag.
    for (0..4) |_| start = readId3(window, start, tags) orelse break;
    const has_old = readId3v1(window, tags);
    const end = window.size - @as(u64, if (has_old) 128 else 0);
    if (start < end) tags.seconds = mpegSeconds(window, start, end);
}

// FLAC and Ogg

/// The bytes of a packet of an Ogg file, which its pages cut into pieces, or of a block of a
/// FLAC file, which lies in one piece.
const Pieces = struct {
    window: *Window,
    at: u64,
    left: u64,
    /// The number of the stream in an Ogg file.
    stream: ?u32 = null,

    /// Goes to the page that starts here, if it belongs to the stream.
    fn openPage(self: *Pieces) bool {
        const head = (self.window.get(self.at, 27) orelse return false)[0..27].*;
        if (!std.mem.startsWith(u8, &head, "OggS")) return false;
        const stream = std.mem.readInt(u32, head[14..18], .little);
        if (self.stream) |known| if (known != stream) return false;
        self.stream = stream;
        self.left = 0;
        for (self.window.get(self.at + 27, head[26]) orelse return false) |length| self.left += length;
        self.at += 27 + @as(u64, head[26]);
        return true;
    }

    fn skip(self: *Pieces, count: u64) bool {
        var rest = count;
        while (true) {
            const step = @min(rest, self.left);
            self.at += step;
            self.left -= step;
            rest -= step;
            if (rest == 0) return true;
            if (self.stream == null or !self.openPage()) return false;
        }
    }

    fn fill(self: *Pieces, buffer: []u8) bool {
        var done: usize = 0;
        while (done < buffer.len) {
            if (self.left == 0 and (self.stream == null or !self.openPage())) return false;
            const step: usize = @intCast(@min(buffer.len - done, self.left, 1024));
            @memcpy(buffer[done..][0..step], self.window.get(self.at, step) orelse return false);
            self.at += step;
            self.left -= step;
            done += step;
        }
        return true;
    }

    fn int(self: *Pieces, endian: std.lang.Endian) ?u32 {
        var bytes: [4]u8 = undefined;
        return if (self.fill(&bytes)) std.mem.readInt(u32, &bytes, endian) else null;
    }
};

/// Comments as Vorbis writes them, such as "TITLE=Night Bus".
fn readComments(pieces: *Pieces, tags: *Tags) void {
    if (!pieces.skip(pieces.int(.little) orelse return)) return; // the name of the program
    const count = pieces.int(.little) orelse return;
    for (0..@min(count, 1000)) |_| {
        const length = pieces.int(.little) orelse return;
        var buffer: [max_text + 32]u8 = undefined;
        const line = buffer[0..@min(length, buffer.len)];
        if (!pieces.fill(line) or !pieces.skip(length - line.len)) return;
        const equals = std.mem.indexOfScalar(u8, line, '=') orelse continue;
        const name, const value = .{ line[0..equals], line[equals + 1 ..] };
        if (std.ascii.eqlIgnoreCase(name, "TITLE") and tags.title.isEmpty()) tags.title.set(value);
        if (std.ascii.eqlIgnoreCase(name, "ARTIST") and tags.artist.isEmpty()) tags.artist.set(value);
        if (std.ascii.eqlIgnoreCase(name, "ALBUM") and tags.album.isEmpty()) tags.album.set(value);
        if (std.ascii.eqlIgnoreCase(name, "TRACKNUMBER")) tags.track = leadingNumber(value);
        // Written as text, so ffmpeg has to take it out.
        if (std.ascii.eqlIgnoreCase(name, "METADATA_BLOCK_PICTURE") and tags.picture == null) tags.picture = .{};
    }
}

/// A picture block: its type, two texts with their lengths, four numbers, and the picture.
fn readFlacPicture(window: *Window, start: u64, tags: *Tags) void {
    const is_front = (window.int(u32, start, .big) orelse return) == 3;
    if (tags.picture != null and !is_front) return;
    var at = start + 4;
    for (0..2) |_| at += 4 + @as(u64, window.int(u32, at, .big) orelse return);
    at += 16;
    const length = window.int(u32, at, .big) orelse return;
    if (pictureAt(window, at + 4, length)) |picture| tags.picture = picture;
}

fn readFlac(window: *Window, tags: *Tags) void {
    var at = readId3(window, 0, tags) orelse 0;
    if (!window.has(at, "fLaC")) return;
    at += 4;
    while (true) {
        const head = window.int(u32, at, .big) orelse return;
        const length: u64 = head & 0xFF_FFFF;
        at += 4;
        switch (head >> 24 & 0x7F) {
            0 => if (window.int(u64, at + 10, .big)) |found| {
                // 20 bits of rate, 3 and 5 of others, and 36 of samples.
                tags.seconds = secondsOf(found & 0xF_FFFF_FFFF, found >> 44);
            },
            4 => {
                var pieces: Pieces = .{ .window = window, .at = at, .left = @min(length, window.size - at) };
                readComments(&pieces, tags);
            },
            6 => readFlacPicture(window, at, tags),
            else => {},
        }
        if (head >> 31 != 0) return;
        at += length;
    }
}

/// How far from the end the last page of an Ogg file is looked for: a page is at most this large.
const max_page = 65_307;

/// The count of samples that the last page of a stream gives.
fn lastPosition(window: *Window, stream: u32) ?u64 {
    var position: ?u64 = null;
    var at = window.size -| max_page;
    while (at + 27 <= window.size) {
        const bytes = window.some(at, window_size);
        if (bytes.len < 27) break;
        var from: usize = 0;
        while (std.mem.indexOfPos(u8, bytes, from, "OggS")) |found| : (from = found + 1) {
            if (found + 27 > bytes.len) break;
            if (std.mem.readInt(u32, bytes[found + 14 ..][0..4], .little) != stream) continue;
            const value = std.mem.readInt(u64, bytes[found + 6 ..][0..8], .little);
            // All ones: no packet ends on that page.
            if (value != std.math.maxInt(u64)) position = value;
        }
        // The next part starts so early that a page across the edge is whole in it.
        at += bytes.len - 26;
    }
    return position;
}

fn readOgg(window: *Window, tags: *Tags) void {
    var pieces: Pieces = .{ .window = window, .at = 0, .left = 0 };
    if (!pieces.openPage()) return;
    var head: [16]u8 = undefined;
    if (!pieces.fill(&head)) return;
    const is_opus = std.mem.startsWith(u8, &head, "OpusHead");
    if (!is_opus and !std.mem.startsWith(u8, &head, "\x01vorbis")) return;
    const rate: u32 = if (is_opus) 48_000 else std.mem.readInt(u32, head[12..16], .little);
    const early: u64 = if (is_opus) std.mem.readInt(u16, head[10..12], .little) else 0;
    // The comments start on the second page.
    _ = pieces.skip(pieces.left);
    var name: [8]u8 = undefined;
    const length: usize = if (is_opus) 8 else 7;
    if (pieces.openPage() and pieces.fill(name[0..length]) and std.mem.eql(u8, name[0..length], if (is_opus) "OpusTags" else "\x03vorbis")) {
        readComments(&pieces, tags);
    }
    if (lastPosition(window, pieces.stream.?)) |position| tags.seconds = secondsOf(position -| early, rate);
}

// M4A

const Atom = struct { name: [4]u8, start: u64, end: u64 };

/// The atom at a place inside another, or null at the end of that.
fn atomAt(window: *Window, at: u64, end: u64) ?Atom {
    if (at + 8 > end) return null;
    const size = window.int(u32, at, .big) orelse return null;
    const name = (window.get(at + 4, 4) orelse return null)[0..4].*;
    const start, const length = switch (size) {
        // To the end, and a size of 64 bits.
        0 => .{ at + 8, end - at },
        1 => .{ at + 16, window.int(u64, at + 8, .big) orelse return null },
        else => .{ at + 8, size },
    };
    if (length < start - at or length > end - at) return null;
    return .{ .name = name, .start = start, .end = at + length };
}

/// The first atom of this name inside a part of the file.
fn findAtom(window: *Window, from: u64, end: u64, name: *const [4]u8) ?Atom {
    var at = from;
    while (atomAt(window, at, end)) |atom| : (at = atom.end) if (std.mem.eql(u8, &atom.name, name)) return atom;
    return null;
}

fn readM4a(window: *Window, tags: *Tags) void {
    const movie = findAtom(window, 0, window.size, "moov") orelse return;
    if (findAtom(window, movie.start, movie.end, "mvhd")) |header| {
        const is_long = (window.get(header.start, 1) orelse return)[0] == 1;
        const rate = window.int(u32, header.start + @as(u64, if (is_long) 20 else 12), .big) orelse 0;
        const count: u64 = if (is_long) window.int(u64, header.start + 24, .big) orelse 0 else window.int(u32, header.start + 16, .big) orelse 0;
        tags.seconds = secondsOf(count, rate);
    }
    const user = findAtom(window, movie.start, movie.end, "udta") orelse return;
    const meta = findAtom(window, user.start, user.end, "meta") orelse return;
    // Four bytes of version come before what is in it.
    const list = findAtom(window, meta.start + 4, meta.end, "ilst") orelse return;
    var at = list.start;
    while (atomAt(window, at, list.end)) |item| : (at = item.end) {
        const data = findAtom(window, item.start, item.end, "data") orelse continue;
        // The type and the language of the value come first.
        const start = data.start + 8;
        if (start > data.end) continue;
        const value = window.some(start, @intCast(@min(data.end - start, max_text + 1)));
        if (std.mem.eql(u8, &item.name, "\xa9nam")) tags.title.set(value);
        if (std.mem.eql(u8, &item.name, "\xa9ART")) tags.artist.set(value);
        if (std.mem.eql(u8, &item.name, "aART") and tags.artist.isEmpty()) tags.artist.set(value);
        if (std.mem.eql(u8, &item.name, "\xa9alb")) tags.album.set(value);
        if (std.mem.eql(u8, &item.name, "trkn") and value.len >= 4) tags.track = std.mem.readInt(u16, value[2..4], .big);
        if (std.mem.eql(u8, &item.name, "covr") and tags.picture == null) tags.picture = pictureAt(window, start, data.end - start);
    }
}

// WAV

fn readWavInfo(window: *Window, start: u64, end: u64, tags: *Tags) void {
    if (!window.has(start, "INFO")) return;
    var at = start + 4;
    while (at + 8 <= end) {
        const name = (window.get(at, 4) orelse return)[0..4].*;
        const size = window.int(u32, at + 4, .little) orelse return;
        const value = window.some(at + 8, @min(size, max_text + 1));
        if (std.mem.eql(u8, &name, "INAM")) tags.title.set(value);
        if (std.mem.eql(u8, &name, "IART")) tags.artist.set(value);
        if (std.mem.eql(u8, &name, "IPRD")) tags.album.set(value);
        if (std.mem.eql(u8, &name, "ITRK") or std.mem.eql(u8, &name, "IPRT")) tags.track = leadingNumber(value);
        at += 8 + @as(u64, size) + size % 2;
    }
}

fn readWav(window: *Window, tags: *Tags) void {
    if (!window.has(0, "RIFF") or !window.has(8, "WAVE")) return;
    var bytes_a_second: u32 = 0;
    var at: u64 = 12;
    while (at + 8 <= window.size) {
        const name = (window.get(at, 4) orelse return)[0..4].*;
        const size = window.int(u32, at + 4, .little) orelse return;
        const start = at + 8;
        if (std.mem.eql(u8, &name, "fmt ")) bytes_a_second = window.int(u32, start + 8, .little) orelse 0;
        if (std.mem.eql(u8, &name, "data")) tags.seconds = secondsOf(@min(size, window.size - start), bytes_a_second);
        if (std.mem.eql(u8, &name, "LIST")) readWavInfo(window, start, start + size, tags);
        if (std.ascii.eqlIgnoreCase(&name, "id3 ")) _ = readId3(window, start, tags);
        at = start + size + size % 2;
    }
}

/// Reads what the file of a song says about it.
pub fn read(source: Source, kind: Kind) Tags {
    var window: Window = .init(source);
    var tags: Tags = .{};
    switch (kind) {
        .mp3 => readMp3(&window, &tags),
        .flac => readFlac(&window, &tags),
        .ogg, .opus => readOgg(&window, &tags),
        .m4a => readM4a(&window, &tags),
        .wav => readWav(&window, &tags),
    }
    return tags;
}

/// Files of each format, made by hand. Other tests of the app use them too.
pub const sample_files = if (!@import("builtin").is_test) struct {} else struct {
    const Io = std.Io.Writer;

    pub const png = png_start ++ "not a whole picture";

    fn frame(writer: *Io, name: []const u8, content: []const u8) !void {
        try writer.writeAll(name);
        try writer.writeInt(u32, @intCast(content.len), .big);
        try writer.writeAll("\x00\x00");
        try writer.writeAll(content);
    }

    fn id3Header(size: usize, version: u8, flags: u8) [10]u8 {
        return .{ 'I', 'D', '3', version, 0, flags, @intCast(size >> 21 & 0x7F), @intCast(size >> 14 & 0x7F), @intCast(size >> 7 & 0x7F), @intCast(size & 0x7F) };
    }

    /// Ten seconds of empty frames at 128 kbit/s and 44.1 kHz: 383 of 417 bytes.
    const mp3_frame = "\xff\xfb\x90\x00";

    pub fn mp3(buffer: []u8) ![]const u8 {
        var content_buffer: [512]u8 = undefined;
        var content: Io = .fixed(&content_buffer);
        try frame(&content, "TIT2", "\x00Night Bus");
        // UTF-16 with its byte order, and a letter that Latin-1 hasn't.
        try frame(&content, "TPE1", "\x01\xff\xfeM\x00a\x00r\x00l\x00\x51\x01w\x00");
        try frame(&content, "TALB", "\x03Last Stop\x00");
        try frame(&content, "TRCK", "\x003/9");
        try frame(&content, "APIC", "\x00image/png\x00\x03\x00" ++ png);
        var writer: Io = .fixed(buffer);
        try writer.writeAll(&id3Header(content.end, 3, 0));
        try writer.writeAll(content.buffered());
        for (0..383) |_| {
            try writer.writeAll(mp3_frame);
            try writer.splatByteAll(0, 417 - 4);
        }
        return writer.buffered();
    }

    fn comments(writer: *Io) !void {
        try writer.writeInt(u32, 4, .little);
        try writer.writeAll("test");
        const lines = [_][]const u8{ "title=Low Tide", "ARTIST=The Quiet Rooms", "Album=Shoreline", "TRACKNUMBER=02" };
        try writer.writeInt(u32, lines.len, .little);
        for (lines) |line| {
            try writer.writeInt(u32, @intCast(line.len), .little);
            try writer.writeAll(line);
        }
    }

    pub fn flac(buffer: []u8) ![]const u8 {
        var writer: Io = .fixed(buffer);
        try writer.writeAll("fLaC\x00\x00\x00\x22");
        try writer.splatByteAll(0, 10);
        // 44100 Hz, two channels of 16 bits, 187 seconds.
        try writer.writeInt(u64, @as(u64, 44100) << 44 | 1 << 41 | 15 << 36 | 187 * 44100, .big);
        try writer.splatByteAll(0, 16);
        var content_buffer: [512]u8 = undefined;
        var content: Io = .fixed(&content_buffer);
        try comments(&content);
        try writer.writeInt(u32, @intCast(4 << 24 | content.end), .big);
        try writer.writeAll(content.buffered());
        try writer.writeInt(u32, @as(u32, 0x86) << 24 | (32 + 9 + png.len), .big);
        try writer.writeInt(u32, 3, .big);
        try writer.writeInt(u32, 9, .big);
        try writer.writeAll("image/png");
        try writer.splatByteAll(0, 4 + 16);
        try writer.writeInt(u32, png.len, .big);
        try writer.writeAll(png);
        return writer.buffered();
    }

    fn page(writer: *Io, position: u64, content: []const u8) !void {
        try writer.writeAll("OggS\x00\x00");
        try writer.writeInt(u64, position, .little);
        try writer.writeInt(u32, 77, .little);
        try writer.splatByteAll(0, 8);
        const count = content.len / 255 + 1;
        try writer.writeByte(@intCast(count));
        try writer.splatByteAll(255, count - 1);
        try writer.writeByte(@intCast(content.len % 255));
        try writer.writeAll(content);
    }

    /// The comments are cut over two pages.
    pub fn ogg(buffer: []u8, is_opus: bool) ![]const u8 {
        var writer: Io = .fixed(buffer);
        if (is_opus)
            try page(&writer, 0, "OpusHead\x01\x02\x38\x01\x80\xbb\x00\x00\x00\x00\x00")
        else
            try page(&writer, 0, "\x01vorbis\x00\x00\x00\x00\x02\x44\xac\x00\x00" ++ "\x00\x00\x00\x00\x00\x00\x00\x00\x00\x00\x00\x00\x00\x01");
        var content_buffer: [512]u8 = undefined;
        var content: Io = .fixed(&content_buffer);
        try content.writeAll(if (is_opus) "OpusTags" else "\x03vorbis");
        try comments(&content);
        try page(&writer, std.math.maxInt(u64), content.buffered()[0..40]);
        try page(&writer, 0, content.buffered()[40..]);
        try page(&writer, if (is_opus) 187 * 48000 + 312 else 187 * 44100, "sound");
        return writer.buffered();
    }

    fn atom(writer: *Io, name: []const u8, parts: []const []const u8) !void {
        var size: usize = 8;
        for (parts) |part| size += part.len;
        try writer.writeInt(u32, @intCast(size), .big);
        try writer.writeAll(name);
        for (parts) |part| try writer.writeAll(part);
    }

    pub fn m4a(buffer: []u8) ![]const u8 {
        var buffers: [4][1024]u8 = undefined;
        var list: Io = .fixed(&buffers[0]);
        for ([_][2][]const u8{ .{ "\xa9nam", "Glass Garden" }, .{ "\xa9ART", "Nora Vale" }, .{ "\xa9alb", "Glasshouse" }, .{ "trkn", "\x00\x00\x00\x07\x00\x09\x00\x00" }, .{ "covr", png } }) |item| {
            var data: Io = .fixed(&buffers[1]);
            try atom(&data, "data", &.{ "\x00\x00\x00\x01\x00\x00\x00\x00", item[1] });
            try atom(&list, item[0], &.{data.buffered()});
        }
        var user: Io = .fixed(&buffers[2]);
        // The lengths of what is inside: ilst in meta, after its version, in udta.
        const listed = list.buffered();
        try user.writeInt(u32, @intCast(8 + 8 + 4 + 8 + listed.len), .big);
        try user.writeAll("udta");
        try user.writeInt(u32, @intCast(8 + 4 + 8 + listed.len), .big);
        try user.writeAll("meta\x00\x00\x00\x00");
        try atom(&user, "ilst", &.{listed});
        var header: Io = .fixed(&buffers[3]);
        try header.splatByteAll(0, 12);
        try header.writeInt(u32, 1000, .big);
        try header.writeInt(u32, 226_000, .big);
        var writer: Io = .fixed(buffer);
        try atom(&writer, "ftyp", &.{"M4A \x00\x00\x00\x00"});
        try atom(&writer, "mdat", &.{"sound"});
        try writer.writeInt(u32, @intCast(8 + 8 + header.end + user.end), .big);
        try writer.writeAll("moov");
        try atom(&writer, "mvhd", &.{header.buffered()});
        try writer.writeAll(user.buffered());
        return writer.buffered();
    }

    pub fn wav(buffer: []u8) ![]const u8 {
        var writer: Io = .fixed(buffer);
        try writer.writeAll("RIFF\x00\x00\x00\x00WAVEfmt \x10\x00\x00\x00\x01\x00\x01\x00");
        try writer.writeInt(u32, 8000, .little);
        try writer.writeInt(u32, 16000, .little);
        try writer.writeAll("\x02\x00\x10\x00LIST");
        const info = "INFOINAM\x0c\x00\x00\x00Paper Boats\x00IART\x07\x00\x00\x00Ada Q.\x00\x00";
        try writer.writeInt(u32, info.len, .little);
        try writer.writeAll(info ++ "data");
        try writer.writeInt(u32, 32000, .little);
        try writer.splatByteAll(0, 32000);
        return writer.buffered();
    }

    pub fn of(kind: Kind, buffer: []u8) ![]const u8 {
        return switch (kind) {
            .mp3 => mp3(buffer),
            .flac => flac(buffer),
            .ogg => ogg(buffer, false),
            .opus => ogg(buffer, true),
            .m4a => m4a(buffer),
            .wav => wav(buffer),
        };
    }
};

/// Room for a sample of any format.
pub const sample_size = 200 << 10;
var test_file: [sample_size]u8 = undefined;

fn expectTags(tags: *const Tags, title: []const u8, artist: []const u8, album: []const u8, track: u16, seconds: u32) !void {
    try std.testing.expectEqualStrings(title, tags.title.slice());
    try std.testing.expectEqualStrings(artist, tags.artist.slice());
    try std.testing.expectEqualStrings(album, tags.album.slice());
    try std.testing.expectEqual(track, tags.track);
    try std.testing.expectEqual(seconds, tags.seconds);
}

test "the kind of a file comes from its name" {
    try std.testing.expectEqual(Kind.mp3, Kind.of("Night Bus.MP3"));
    try std.testing.expectEqual(Kind.opus, Kind.of("a.b.opus"));
    for ([_][]const u8{ "cover.jpg", "mp3", ".mp3", "song.", "" }) |name| try std.testing.expectEqual(null, Kind.of(name));
}

test "tags of every format" {
    var tags = read(.{ .bytes = try sample_files.mp3(&test_file) }, .mp3);
    try expectTags(&tags, "Night Bus", "Marl\u{151}w", "Last Stop", 3, 10);
    try std.testing.expect(tags.picture.?.is_png);
    for ([_]Kind{ .flac, .ogg, .opus }) |kind| {
        tags = read(.{ .bytes = try sample_files.of(kind, &test_file) }, kind);
        try expectTags(&tags, "Low Tide", "The Quiet Rooms", "Shoreline", 2, 187);
        try std.testing.expectEqual(kind == .flac, tags.picture != null);
    }
    const file = try sample_files.m4a(&test_file);
    tags = read(.{ .bytes = file }, .m4a);
    try expectTags(&tags, "Glass Garden", "Nora Vale", "Glasshouse", 7, 226);
    const picture = tags.picture.?;
    try std.testing.expectEqualStrings(sample_files.png, file[@intCast(picture.offset.?)..][0..picture.length]);
    tags = read(.{ .bytes = try sample_files.wav(&test_file) }, .wav);
    try expectTags(&tags, "Paper Boats", "Ada Q.", "", 0, 2);
}

test "old tags, zeros put between, and the first frame that counts the others" {
    // Version 2.2 with short names, and a tag at the end for the artist.
    var writer: std.Io.Writer = .fixed(&test_file);
    try writer.writeAll(&sample_files.id3Header(6 + 10, 2, 0));
    try writer.writeAll("TT2\x00\x00\x0a\x00Slow Rain");
    try writer.splatByteAll(0, 700);
    try writer.writeAll("TAGignored");
    try writer.splatByteAll(' ', 23);
    try writer.writeAll("Ad\xe8le Vey");
    try writer.splatByteAll(0, 128 - 33 - 9 - 3);
    try writer.writeAll("\x00\x05\x00");
    try std.testing.expectEqual(16 + 10 + 700 + 128, writer.end);
    var tags = read(.{ .bytes = writer.buffered() }, .mp3);
    try expectTags(&tags, "Slow Rain", "Ad\u{e8}le Vey", "", 5, 0);

    // Version 2.3 with a zero after each 0xFF, here in the byte order of the text.
    writer = .fixed(&test_file);
    const content = "TIT2\x00\x00\x00\x07\x00\x00\x01\xff\x00\xfeA\x00\x42\x01" ++ "TPE1\x00\x00\x00\x03\x00\x00\x00Bo";
    try writer.writeAll(&sample_files.id3Header(content.len, 3, 0x80));
    try writer.writeAll(content);
    // A first frame that says that 1000 follow.
    try writer.writeAll(sample_files.mp3_frame);
    try writer.splatByteAll(0, 32);
    try writer.writeAll("Xing\x00\x00\x00\x01\x00\x00\x03\xe8");
    try writer.splatByteAll(0, 417 - 4 - 32 - 12);
    try writer.writeAll(sample_files.mp3_frame);
    tags = read(.{ .bytes = writer.buffered() }, .mp3);
    try expectTags(&tags, "A\u{142}", "Bo", "", 0, 26);
}

test "text is always valid, short, and without control characters" {
    var text: Text = .{};
    for ([_][2][]const u8{
        .{ "  Night\nBus \x07", "Night Bus" },
        .{ "Caf\xc3\xa9", "Caf\u{e9}" },
        .{ "Caf\xe9", "Caf\u{e9}" },
        .{ "\u{591c}\u{3044}\u{ff}\x00rest", "\u{591c}\u{3044}\u{ff}" },
        .{ "", "" },
    }) |each| {
        text.set(each[0]);
        try std.testing.expectEqualStrings(each[1], text.slice());
    }
    const long: [500]u8 = @splat(0xE4);
    text.set(&long);
    try std.testing.expect(std.unicode.utf8ValidateSlice(text.slice()) and text.slice().len <= max_text);
    // A lone half of a pair, and a pair.
    text.setUtf16("\x00\xd8a\x00\x3d\xd8\x00\xde", .little);
    try std.testing.expectEqualStrings("\u{fffd}a\u{1f600}", text.slice());
}

test "cut and hostile files give fewer tags, and no crash" {
    var copy: [sample_size]u8 = undefined;
    var prng: std.Random.DefaultPrng = .init(11);
    const random = prng.random();
    for (std.enums.values(Kind)) |kind| {
        const file = try sample_files.of(kind, &test_file);
        // Cut everywhere in the part with the tags.
        for (0..@min(file.len, 700)) |length| _ = read(.{ .bytes = file[0..length] }, kind);
        // Bytes changed, and lengths of all ones, zeros and sizes past the end.
        for (0..4000) |_| {
            const part = copy[0..@min(file.len, 1500)];
            @memcpy(part, file[0..part.len]);
            for (0..1 + random.uintLessThan(usize, 6)) |_| {
                const at = random.uintLessThan(usize, part.len - 8);
                switch (random.uintLessThan(u8, 4)) {
                    0 => part[at] = random.int(u8),
                    1 => @memset(part[at..][0..4], 0xFF),
                    2 => @memset(part[at..][0..8], 0),
                    else => std.mem.writeInt(u32, part[at..][0..4], random.uintLessThan(u32, 4000), if (random.boolean()) .big else .little),
                }
            }
            const tags = read(.{ .bytes = part }, kind);
            for ([_]*const Text{ &tags.title, &tags.artist, &tags.album }) |text| try std.testing.expect(std.unicode.utf8ValidateSlice(text.slice()));
            if (tags.picture) |picture| if (picture.offset) |offset| try std.testing.expect(offset + picture.length <= part.len);
        }
        // The file of one kind with the name of another.
        for (std.enums.values(Kind)) |other| _ = read(.{ .bytes = file }, other);
    }
}

test "a file of tiny parts is read only so far" {
    // Atoms of the smallest size, for ever.
    for (0..test_file.len / 8) |index| test_file[index * 8 ..][0..8].* = "\x00\x00\x00\x08free".*;
    const Endless = struct {
        fn count(kind: Kind) usize {
            var window: Window = .init(.{ .bytes = &test_file });
            var tags: Tags = .{};
            if (kind == .m4a) readM4a(&window, &tags) else readMp3(&window, &tags);
            return window.reads;
        }
    };
    try std.testing.expect(Endless.count(.m4a) <= max_reads);
    try std.testing.expect(Endless.count(.mp3) <= max_reads);
}
