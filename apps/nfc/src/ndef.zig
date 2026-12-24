//! NDEF, the NFC Data Exchange Format: messages made of records, parsed and built.
//!
//! A record starts with a header byte of flags and a type name format (TNF), then the lengths
//! of its type, payload and optional ID. Short records (SR) give the payload length in one
//! byte instead of four. Well-known Text and URI records have their own payload layouts.

const std = @import("std");

/// What the type field of a record means.
pub const Tnf = enum(u3) {
    empty = 0,
    /// A type defined by the NFC Forum, such as "T" for text and "U" for a URI.
    well_known = 1,
    /// A MIME type, such as text/vcard.
    media = 2,
    absolute_uri = 3,
    /// A type of the form domain:name.
    external = 4,
    unknown = 5,
    /// Only in the middle of a chunked record.
    unchanged = 6,
    reserved = 7,
};

const flag_message_begin = 0x80;
const flag_message_end = 0x40;
const flag_chunk = 0x20;
const flag_short = 0x10;
const flag_id_length = 0x08;

pub const Record = struct {
    tnf: Tnf,
    type: []const u8 = "",
    id: []const u8 = "",
    payload: []const u8 = "",

    pub fn isWellKnown(self: Record, name: []const u8) bool {
        return self.tnf == .well_known and std.mem.eql(u8, self.type, name);
    }

    /// MIME types are compared without regard to case, as RFC 2045 says.
    pub fn isMedia(self: Record, name: []const u8) bool {
        return self.tnf == .media and std.ascii.eqlIgnoreCase(self.type, name);
    }
};

pub const max_records = 8;

pub const Message = struct {
    records: [max_records]Record = undefined,
    count: usize = 0,

    pub fn slice(self: *const Message) []const Record {
        return self.records[0..self.count];
    }
};

pub const ParseError = error{ Empty, Truncated, BadFlags, Chunked, BadEmptyRecord, TooManyRecords, TrailingBytes };

/// Parses a whole message. Its records point into `bytes`.
pub fn parse(bytes: []const u8) ParseError!Message {
    if (bytes.len == 0) return error.Empty;
    var message: Message = .{};
    var at: usize = 0;
    while (true) {
        if (at + 3 > bytes.len) return error.Truncated;
        const header = bytes[at];
        const first = message.count == 0;
        if (((header & flag_message_begin) != 0) != first) return error.BadFlags;
        // Chunks of one payload spread over records. Tags in practice don't use them.
        if (header & flag_chunk != 0) return error.Chunked;
        const tnf: Tnf = @fromBackingInt(@intCast(@as(u3, @truncate(header))));
        if (tnf == .unchanged or tnf == .reserved) return error.BadFlags;
        at += 1;
        const type_length = bytes[at];
        at += 1;
        var payload_length: usize = undefined;
        if (header & flag_short != 0) {
            payload_length = bytes[at];
            at += 1;
        } else {
            if (at + 4 > bytes.len) return error.Truncated;
            payload_length = std.mem.readInt(u32, bytes[at..][0..4], .big);
            at += 4;
        }
        var id_length: usize = 0;
        if (header & flag_id_length != 0) {
            if (at >= bytes.len) return error.Truncated;
            id_length = bytes[at];
            at += 1;
        }
        // Compared one by one, so that a huge payload length can't overflow the sum.
        if (type_length > bytes.len - at) return error.Truncated;
        const record_type = bytes[at..][0..type_length];
        at += type_length;
        if (id_length > bytes.len - at) return error.Truncated;
        const id = bytes[at..][0..id_length];
        at += id_length;
        if (payload_length > bytes.len - at) return error.Truncated;
        const payload = bytes[at..][0..payload_length];
        at += payload_length;
        if (tnf == .empty and (type_length != 0 or id_length != 0 or payload_length != 0)) return error.BadEmptyRecord;
        if (message.count == max_records) return error.TooManyRecords;
        message.records[message.count] = .{ .tnf = tnf, .type = record_type, .id = id, .payload = payload };
        message.count += 1;
        if (header & flag_message_end != 0) {
            if (at != bytes.len) return error.TrailingBytes;
            return message;
        }
    }
}

/// The size of a record once encoded.
pub fn encodedSize(record: Record) usize {
    const short = record.payload.len < 256;
    return 3 + @as(usize, if (short) 0 else 3) + @intFromBool(record.id.len > 0) + record.type.len + record.id.len + record.payload.len;
}

/// Writes records as one message, with short records where the payload allows.
pub fn write(records: []const Record, out: []u8) error{ NoSpace, TooLong, Empty }![]u8 {
    if (records.len == 0) return error.Empty;
    var at: usize = 0;
    for (records, 0..) |record, index| {
        if (record.type.len > 255 or record.id.len > 255 or record.payload.len > std.math.maxInt(u32)) return error.TooLong;
        if (encodedSize(record) > out.len - at) return error.NoSpace;
        var header: u8 = @backingInt(record.tnf);
        if (index == 0) header |= flag_message_begin;
        if (index == records.len - 1) header |= flag_message_end;
        const short = record.payload.len < 256;
        if (short) header |= flag_short;
        if (record.id.len > 0) header |= flag_id_length;
        out[at] = header;
        out[at + 1] = @intCast(record.type.len);
        at += 2;
        if (short) {
            out[at] = @intCast(record.payload.len);
            at += 1;
        } else {
            std.mem.writeInt(u32, out[at..][0..4], @intCast(record.payload.len), .big);
            at += 4;
        }
        if (record.id.len > 0) {
            out[at] = @intCast(record.id.len);
            at += 1;
        }
        for ([_][]const u8{ record.type, record.id, record.payload }) |part| {
            @memcpy(out[at..][0..part.len], part);
            at += part.len;
        }
    }
    return out[0..at];
}

/// A well-known Text record: a language code such as "en", and the text.
pub const Text = struct {
    language: []const u8,
    text: []const u8,
};

const text_utf16 = 0x80;

/// Reads the payload of a Text record. Text in UTF-16 is refused: tags written today use UTF-8.
pub fn parseText(payload: []const u8) error{ Truncated, Utf16, NotUtf8 }!Text {
    if (payload.len == 0) return error.Truncated;
    const status = payload[0];
    if (status & text_utf16 != 0) return error.Utf16;
    const language_length: usize = status & 0x3F;
    if (1 + language_length > payload.len) return error.Truncated;
    const text = payload[1 + language_length ..];
    if (!std.unicode.utf8ValidateSlice(text)) return error.NotUtf8;
    return .{ .language = payload[1..][0..language_length], .text = text };
}

/// The language of a Text record, also of one whose text can't be read here.
pub fn textLanguage(payload: []const u8) []const u8 {
    if (payload.len == 0) return "";
    return payload[1..][0..@min(payload[0] & 0x3F, payload.len - 1)];
}

pub fn textPayload(language: []const u8, text: []const u8, out: []u8) error{ NoSpace, TooLong }![]u8 {
    if (language.len > 0x3F) return error.TooLong;
    if (1 + language.len + text.len > out.len) return error.NoSpace;
    out[0] = @intCast(language.len);
    @memcpy(out[1..][0..language.len], language);
    @memcpy(out[1 + language.len ..][0..text.len], text);
    return out[0 .. 1 + language.len + text.len];
}

/// The URI record's abbreviations: its first byte stands for one of these beginnings.
pub const uri_prefixes = [_][]const u8{
    "",            "http://www.",                "https://www.", "http://",      "https://",    "tel:",
    "mailto:",     "ftp://anonymous:anonymous@", "ftp://ftp.",   "ftps://",      "sftp://",     "smb://",
    "nfs://",      "ftp://",                     "dav://",       "news:",        "telnet://",   "imap:",
    "rtsp://",     "urn:",                       "pop:",         "sip:",         "sips:",       "tftp:",
    "btspp://",    "btl2cap://",                 "btgoep://",    "tcpobex://",   "irdaobex://", "file://",
    "urn:epc:id:", "urn:epc:tag:",               "urn:epc:pat:", "urn:epc:raw:", "urn:epc:",    "urn:nfc:",
};

/// Writes the full URI of a URI record's payload. Codes past the table are reserved and read
/// as no abbreviation, as the specification asks.
pub fn expandUri(payload: []const u8, out: []u8) error{ Truncated, NoSpace }![]u8 {
    if (payload.len == 0) return error.Truncated;
    const prefix = if (payload[0] < uri_prefixes.len) uri_prefixes[payload[0]] else "";
    const rest = payload[1..];
    if (prefix.len + rest.len > out.len) return error.NoSpace;
    @memcpy(out[0..prefix.len], prefix);
    @memcpy(out[prefix.len..][0..rest.len], rest);
    return out[0 .. prefix.len + rest.len];
}

/// The payload of a URI record, with the longest abbreviation that fits.
pub fn uriPayload(uri: []const u8, out: []u8) error{NoSpace}![]u8 {
    var best: usize = 0;
    for (uri_prefixes, 0..) |prefix, code| {
        if (prefix.len > uri_prefixes[best].len and std.mem.startsWith(u8, uri, prefix)) best = code;
    }
    const rest = uri[uri_prefixes[best].len..];
    if (1 + rest.len > out.len) return error.NoSpace;
    out[0] = @intCast(best);
    @memcpy(out[1..][0..rest.len], rest);
    return out[0 .. 1 + rest.len];
}

test "a short text record is built and read back" {
    var payload_buffer: [64]u8 = undefined;
    const payload = try textPayload("en", "Doors open at 6", &payload_buffer);
    var buffer: [64]u8 = undefined;
    const bytes = try write(&.{.{ .tnf = .well_known, .type = "T", .payload = payload }}, &buffer);
    // MB, ME and SR set, TNF 1: the header byte every one-record tag starts with.
    try std.testing.expectEqual(0xD1, bytes[0]);
    try std.testing.expectEqual(bytes.len, encodedSize(.{ .tnf = .well_known, .type = "T", .payload = payload }));
    const message = try parse(bytes);
    try std.testing.expectEqual(1, message.count);
    try std.testing.expect(message.records[0].isWellKnown("T"));
    const text = try parseText(message.records[0].payload);
    try std.testing.expectEqualStrings("en", text.language);
    try std.testing.expectEqualStrings("Doors open at 6", text.text);
}

test "a long record uses four length bytes, and an ID survives" {
    var long: [300]u8 = undefined;
    @memset(&long, 'a');
    var buffer: [400]u8 = undefined;
    const records = [_]Record{
        .{ .tnf = .media, .type = "text/plain", .id = "first", .payload = &long },
        .{ .tnf = .external, .type = "example.org:thing", .payload = "x" },
        .{ .tnf = .empty },
    };
    const bytes = try write(&records, &buffer);
    try std.testing.expectEqual(0, bytes[0] & flag_short);
    const message = try parse(bytes);
    try std.testing.expectEqual(3, message.count);
    for (records, message.slice()) |want, got| {
        try std.testing.expectEqual(want.tnf, got.tnf);
        try std.testing.expectEqualStrings(want.type, got.type);
        try std.testing.expectEqualStrings(want.id, got.id);
        try std.testing.expectEqualStrings(want.payload, got.payload);
    }
    try std.testing.expect(message.records[0].isMedia("TEXT/Plain"));
    try std.testing.expectError(error.NoSpace, write(&records, buffer[0..100]));
}

test "broken messages are refused" {
    try std.testing.expectError(error.Empty, parse(""));
    try std.testing.expectError(error.Truncated, parse(&.{ 0xD1, 0x01 }));
    try std.testing.expectError(error.Truncated, parse(&.{ 0xD1, 0x01, 0x05, 'T', 0x02 }));
    try std.testing.expectError(error.BadFlags, parse(&.{ 0x51, 0x01, 0x00, 'T' })); // no MB
    try std.testing.expectError(error.Chunked, parse(&.{ 0xB1, 0x01, 0x00, 'T' }));
    try std.testing.expectError(error.TrailingBytes, parse(&.{ 0xD1, 0x01, 0x00, 'T', 0x00 }));
    try std.testing.expectError(error.BadEmptyRecord, parse(&.{ 0xD0, 0x01, 0x00, 'T' }));
    // Two records that both begin the message.
    try std.testing.expectError(error.BadFlags, parse(&.{ 0x91, 0x01, 0x00, 'T', 0xD1, 0x01, 0x00, 'T' }));
    // A payload length of four billion.
    try std.testing.expectError(error.Truncated, parse(&.{ 0xC1, 0x01, 0xFF, 0xFF, 0xFF, 0xFF, 'T' }));
    try std.testing.expectError(error.Utf16, parseText(&.{ 0x82, 'e', 'n' }));
    try std.testing.expectEqualStrings("en", textLanguage(&.{ 0x82, 'e', 'n', 0 }));
    try std.testing.expectEqualStrings("e", textLanguage(&.{ 0x05, 'e' }));
    try std.testing.expectEqualStrings("", textLanguage(""));
    try std.testing.expectError(error.Truncated, parseText(&.{ 0x05, 'e', 'n' }));
    try std.testing.expectError(error.NotUtf8, parseText(&.{ 0x00, 0xFF }));
}

test "URIs use the longest abbreviation and expand to the same text" {
    const cases = [_]struct { []const u8, u8 }{
        .{ "https://example.org/events/open-day", 0x04 },
        .{ "https://www.example.org/", 0x02 },
        .{ "http://www.example.org/", 0x01 },
        .{ "mailto:alex@example.org", 0x06 },
        .{ "tel:+10000000000", 0x05 },
        .{ "geo:0.00000,0.00000", 0x00 },
        .{ "urn:epc:id:sgtin:0", 0x1E },
        .{ "urn:nfc:sn:example", 0x23 },
        .{ "ftp://anonymous:anonymous@example.org", 0x07 },
    };
    for (cases) |case| {
        var payload_buffer: [96]u8 = undefined;
        const payload = try uriPayload(case[0], &payload_buffer);
        try std.testing.expectEqual(case[1], payload[0]);
        var out: [96]u8 = undefined;
        try std.testing.expectEqualStrings(case[0], try expandUri(payload, &out));
    }
    var out: [16]u8 = undefined;
    // A reserved code reads as no abbreviation.
    try std.testing.expectEqualStrings("abc", try expandUri(&.{ 0x40, 'a', 'b', 'c' }, &out));
    try std.testing.expectEqual(36, uri_prefixes.len);
}

test "random bytes are parsed or refused, never a crash" {
    var prng: std.Random.DefaultPrng = .init(0x4def);
    const random = prng.random();
    var bytes: [96]u8 = undefined;
    var out: [512]u8 = undefined;
    // A valid message to mutate, so that many inputs get deep into the parser.
    var payload_buffer: [32]u8 = undefined;
    const valid_length = (try write(&.{
        .{ .tnf = .well_known, .type = "T", .payload = try textPayload("en", "hello", &payload_buffer) },
        .{ .tnf = .well_known, .type = "U", .id = "1", .payload = "\x04example.org" },
    }, &bytes)).len;
    var valid: [96]u8 = undefined;
    @memcpy(valid[0..valid_length], bytes[0..valid_length]);
    var parsed: usize = 0;
    for (0..60_000) |round| {
        var length: usize = undefined;
        if (round % 2 == 0) {
            length = random.uintAtMost(usize, bytes.len);
            random.bytes(bytes[0..length]);
        } else {
            length = valid_length;
            @memcpy(bytes[0..length], valid[0..length]);
            for (0..random.uintAtMost(usize, 2)) |_| bytes[random.uintLessThan(usize, length)] = random.int(u8);
            if (random.uintLessThan(u8, 4) == 0) length = random.uintAtMost(usize, length);
        }
        const message = parse(bytes[0..length]) catch continue;
        parsed += 1;
        for (message.slice()) |record| {
            _ = parseText(record.payload) catch {};
            _ = expandUri(record.payload, &out) catch {};
        }
    }
    try std.testing.expect(parsed > 1000);
}
