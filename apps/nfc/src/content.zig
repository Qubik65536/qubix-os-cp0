//! What a message holds, as NFC shows it: a note, a web link, a contact card, a map pin or a
//! calendar event. Each comes from the first record of its kind; others are shown by type.

const std = @import("std");
const ndef = @import("ndef.zig");
const vcard = @import("vcard.zig");
const geo = @import("geo.zig");
const icalendar = @import("icalendar.zig");

pub const Link = struct {
    uri: []const u8,
    /// The title of a smart poster, a link with a name.
    title: []const u8 = "",

    /// Whether the browser may open it: only an http:// or https:// address. Any other URI,
    /// such as file: or tel:, or a value that starts with '-', which the opener would read as
    /// an option, is only shown. So is one with a space or a control character, which no valid
    /// address has: the question before opening breaks lines at spaces, and could cut it.
    pub fn canOpen(self: Link) bool {
        for (self.uri) |byte| if (byte <= ' ' or byte == 0x7F) return false;
        for ([_][]const u8{ "http://", "https://" }) |scheme| {
            if (self.uri.len > scheme.len and std.ascii.eqlIgnoreCase(self.uri[0..scheme.len], scheme)) return true;
        }
        return false;
    }
};

pub const Content = union(enum) {
    text: ndef.Text,
    link: Link,
    contact: vcard.Contact,
    pin: geo.Pin,
    event: icalendar.Event,
    /// A record of a kind NFC doesn't show, or one that is broken.
    other: struct { record: ndef.Record, problem: ?anyerror = null },

    /// The name of the format, for the top right of the screen.
    pub fn label(self: Content) []const u8 {
        return switch (self) {
            .text => "NDEF Text",
            .link => |link| linkLabel(link.uri),
            .contact => "vCard",
            .pin => "Geo URI",
            .event => "iCalendar",
            .other => |other| if (other.problem != null) "Broken Record" else "Other Record",
        };
    }
};

/// The kind of a link by its scheme, such as "HTTPS Link".
pub fn linkLabel(uri: []const u8) []const u8 {
    const kinds = [_]struct { []const u8, []const u8 }{
        .{ "https:", "HTTPS Link" }, .{ "http:", "HTTP Link" }, .{ "mailto:", "Email Link" },
        .{ "tel:", "Phone Link" },   .{ "sms:", "SMS Link" },
    };
    for (kinds) |kind| {
        if (uri.len >= kind[0].len and std.ascii.eqlIgnoreCase(uri[0..kind[0].len], kind[0])) return kind[1];
    }
    return "URI";
}

/// Room for the text that a content's fields point into: an expanded URI, or unfolded vCard
/// and iCalendar lines.
pub const Buffer = [4096]u8;

pub const Title = struct {
    /// Its place among the records of the smart poster.
    index: usize,
    text: ndef.Text,
};

/// The title of a smart poster, which may have one for each language: the first with letters in it
/// that can be read here, or else an empty one.
pub fn titleOf(parts: ndef.Message) ?Title {
    var empty: ?Title = null;
    for (parts.slice(), 0..) |part, index| {
        if (!part.isWellKnown("T")) continue;
        const title: Title = .{ .index = index, .text = ndef.parseText(part.payload) catch continue };
        if (title.text.text.len > 0) return title;
        if (empty == null) empty = title;
    }
    return empty;
}

/// What one record shows.
pub fn fromRecord(record: ndef.Record, buffer: *Buffer) Content {
    if (record.isWellKnown("T")) {
        return .{ .text = ndef.parseText(record.payload) catch |err| return .{ .other = .{ .record = record, .problem = err } } };
    }
    if (record.isWellKnown("U")) {
        const uri = ndef.expandUri(record.payload, buffer) catch |err| return .{ .other = .{ .record = record, .problem = err } };
        if (uri.len >= 4 and std.ascii.eqlIgnoreCase(uri[0..4], "geo:")) {
            return .{ .pin = geo.parse(uri) catch |err| return .{ .other = .{ .record = record, .problem = err } } };
        }
        return .{ .link = .{ .uri = uri } };
    }
    if (record.isWellKnown("Sp")) {
        // A smart poster holds a message of its own: a URI record and an optional title.
        const inner = ndef.parse(record.payload) catch |err| return .{ .other = .{ .record = record, .problem = err } };
        var link: ?Link = null;
        for (inner.slice()) |part| {
            if (part.isWellKnown("U") and link == null) {
                link = .{ .uri = ndef.expandUri(part.payload, buffer) catch |err| return .{ .other = .{ .record = record, .problem = err } } };
            }
        }
        var found = link orelse return .{ .other = .{ .record = record, .problem = error.NoUri } };
        if (titleOf(inner)) |title| found.title = title.text.text;
        return .{ .link = found };
    }
    if (record.isMedia("text/vcard") or record.isMedia("text/x-vcard")) {
        return .{ .contact = vcard.parse(record.payload, buffer) catch |err| return .{ .other = .{ .record = record, .problem = err } } };
    }
    if (record.isMedia("text/calendar")) {
        return .{ .event = icalendar.parse(record.payload, buffer) catch |err| return .{ .other = .{ .record = record, .problem = err } } };
    }
    return .{ .other = .{ .record = record } };
}

fn isKnown(record: ndef.Record) bool {
    return record.isWellKnown("T") or record.isWellKnown("U") or record.isWellKnown("Sp") or
        record.isMedia("text/vcard") or record.isMedia("text/x-vcard") or record.isMedia("text/calendar");
}

/// The record of a message that shows first: the first of a known kind, or else the first.
pub fn firstShown(message: ndef.Message) usize {
    for (message.slice(), 0..) |record, index| if (isKnown(record)) return index;
    return 0;
}

/// What a message shows first.
pub fn classify(message: ndef.Message, buffer: *Buffer) Content {
    return fromRecord(message.records[firstShown(message)], buffer);
}

/// A message of one Text record, such as the title of an album to share.
pub fn textMessage(language: []const u8, text: []const u8, out: []u8) ![]u8 {
    var payload: [512]u8 = undefined;
    return ndef.write(&.{.{ .tnf = .well_known, .type = "T", .payload = try ndef.textPayload(language, text, &payload) }}, out);
}

pub fn uriMessage(uri: []const u8, out: []u8) ![]u8 {
    var payload: [512]u8 = undefined;
    return ndef.write(&.{.{ .tnf = .well_known, .type = "U", .payload = try ndef.uriPayload(uri, &payload) }}, out);
}

pub fn mediaMessage(mime: []const u8, payload: []const u8, out: []u8) ![]u8 {
    return ndef.write(&.{.{ .tnf = .media, .type = mime, .payload = payload }}, out);
}

var test_buffer: Buffer = undefined;

fn classifyBytes(bytes: []const u8) !Content {
    return classify(try ndef.parse(bytes), &test_buffer);
}

test "every kind is built into a message and read back as the same kind" {
    var out: [1024]u8 = undefined;
    const note = try classifyBytes(try textMessage("en", "Doors open at 6", &out));
    try std.testing.expectEqualStrings("Doors open at 6", note.text.text);
    try std.testing.expectEqualStrings("NDEF Text", note.label());

    const link = try classifyBytes(try uriMessage("https://example.org/events/open-day", &out));
    try std.testing.expectEqualStrings("https://example.org/events/open-day", link.link.uri);
    try std.testing.expectEqualStrings("HTTPS Link", link.label());

    const pin = try classifyBytes(try uriMessage("geo:0.00000,0.00000", &out));
    try std.testing.expectEqualStrings("0.00000", pin.pin.latitude_text);
    try std.testing.expectEqualStrings("Geo URI", pin.label());

    var card: [512]u8 = undefined;
    const contact = try classifyBytes(try mediaMessage("text/vcard", try vcard.write(.{ .name = "Workshop team", .organisation = "Maker club", .title = "Host" }, &card), &out));
    try std.testing.expectEqualStrings("Maker club", contact.contact.organisation);

    var calendar: [512]u8 = undefined;
    const event: icalendar.Event = .{ .uid = "a@example.org", .summary = "Open workshop", .start = .{ .year = 2026, .month = 12, .day = 19, .hour = 18 }, .duration_seconds = 5400 };
    const read_event = try classifyBytes(try mediaMessage("text/calendar", try icalendar.write(event, event.start, &calendar), &out));
    try std.testing.expectEqual(5400, read_event.event.duration_seconds.?);
    try std.testing.expectEqualStrings("iCalendar", read_event.label());
}

test "a smart poster is a link with a title, and unknown or broken records say so" {
    var text_payload: [64]u8 = undefined;
    var uri_payload: [64]u8 = undefined;
    var inner: [128]u8 = undefined;
    const poster = try ndef.write(&.{
        .{ .tnf = .well_known, .type = "T", .payload = try ndef.textPayload("en", "Workshop guide", &text_payload) },
        .{ .tnf = .well_known, .type = "U", .payload = try ndef.uriPayload("https://example.org/guide", &uri_payload) },
    }, &inner);
    var out: [256]u8 = undefined;
    const link = try classifyBytes(try ndef.write(&.{.{ .tnf = .well_known, .type = "Sp", .payload = poster }}, &out));
    try std.testing.expectEqualStrings("Workshop guide", link.link.title);
    try std.testing.expectEqualStrings("https://example.org/guide", link.link.uri);

    const other = try classifyBytes(try ndef.write(&.{.{ .tnf = .external, .type = "example.org:thing", .payload = "x" }}, &out));
    try std.testing.expectEqualStrings("Other Record", other.label());
    const broken = try classifyBytes(try mediaMessage("text/vcard", "not a card", &out));
    try std.testing.expectEqualStrings("Broken Record", broken.label());
    // The first known record wins over an unknown one before it.
    const mixed = try classifyBytes(try ndef.write(&.{
        .{ .tnf = .external, .type = "example.org:thing", .payload = "x" },
        .{ .tnf = .well_known, .type = "U", .payload = try ndef.uriPayload("tel:+10000000000", &uri_payload) },
    }, &out));
    try std.testing.expectEqualStrings("Phone Link", mixed.label());
}

test "only http and https addresses can be opened" {
    for ([_][]const u8{ "http://example.org/", "https://example.org/events/open-day", "HTTPS://EXAMPLE.ORG/", "Http://example.org" }) |uri| {
        try std.testing.expect((Link{ .uri = uri }).canOpen());
    }
    for ([_][]const u8{ "file:///etc/passwd", "tel:+10000000000", "-x", "--help", "mailto:team@example.org", "https:example.org", "https://", "httpx://example.org", "javascript:alert(1)", "", "https://example.org/a b", "https://example.org/\n" }) |uri| {
        try std.testing.expect(!(Link{ .uri = uri }).canOpen());
    }
}
