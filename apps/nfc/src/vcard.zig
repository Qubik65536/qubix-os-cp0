//! Contact cards in the vCard format (version 3.0, RFC 2426, and 4.0, RFC 6350): the fields
//! that NFC shows, read from and written to text/vcard records.

const std = @import("std");
const contentline = @import("contentline.zig");

pub const Contact = struct {
    version: []const u8 = "3.0",
    /// FN, the name as shown.
    name: []const u8 = "",
    /// N, the name in parts: family;given;additional;prefixes;suffixes.
    parts: []const u8 = "",
    /// ORG, the organisation and its units, separated by semicolons.
    organisation: []const u8 = "",
    title: []const u8 = "",
    role: []const u8 = "",
    phone: []const u8 = "",
    email: []const u8 = "",
    url: []const u8 = "",
    note: []const u8 = "",
};

/// Reads the first card in `text`. Values stay escaped, as written; contentline.unescape
/// shows them. `buffer` holds the unfolded text that the values point into.
pub fn parse(text: []const u8, buffer: []u8) error{ NoSpace, NotVcard, Unfinished }!Contact {
    const unfolded = try contentline.unfold(text, buffer);
    var contact: Contact = .{};
    var lines = std.mem.splitScalar(u8, unfolded, '\n');
    var begun = false;
    while (lines.next()) |raw| {
        const line = contentline.parseLine(raw) orelse continue;
        if (!begun) {
            if (line.is("BEGIN") and std.ascii.eqlIgnoreCase(line.value, "VCARD")) begun = true;
            continue;
        }
        if (line.is("END") and std.ascii.eqlIgnoreCase(line.value, "VCARD")) return contact;
        // The first of each kind, which is the preferred one on most cards.
        const field: ?*[]const u8 = if (line.is("VERSION"))
            &contact.version
        else if (line.is("FN"))
            &contact.name
        else if (line.is("N"))
            &contact.parts
        else if (line.is("ORG"))
            &contact.organisation
        else if (line.is("TITLE"))
            &contact.title
        else if (line.is("ROLE"))
            &contact.role
        else if (line.is("TEL"))
            &contact.phone
        else if (line.is("EMAIL"))
            &contact.email
        else if (line.is("URL"))
            &contact.url
        else if (line.is("NOTE"))
            &contact.note
        else
            null;
        if (field) |slot| {
            if (slot.len == 0 or line.is("VERSION")) slot.* = line.value;
        }
    }
    return if (begun) error.Unfinished else error.NotVcard;
}

/// The name to show: FN, or the given and family names from N when a card has no FN.
pub fn displayName(contact: Contact, out: []u8) []const u8 {
    if (contact.name.len > 0) return contentline.unescape(contact.name, out);
    var parts = std.mem.splitScalar(u8, contact.parts, ';');
    const family = parts.first();
    const given = parts.next() orelse "";
    const joined = std.fmt.bufPrint(out, "{s}{s}{s}", .{ given, if (given.len > 0 and family.len > 0) " " else "", family }) catch return "";
    return joined;
}

/// Writes a card. N and ORG are written as they are, since their semicolons separate parts, and
/// URL too, as a URI has no escapes. Every other field is escaped text. Version 3.0 needs N, so an empty one is written.
pub fn write(contact: Contact, out: []u8) error{NoSpace}![]u8 {
    var writer: contentline.Writer = .{ .out = out };
    writer.line("BEGIN", "VCARD");
    writer.line("VERSION", contact.version);
    if (contact.parts.len > 0 or std.mem.eql(u8, contact.version, "3.0")) writer.line("N", if (contact.parts.len > 0) contact.parts else ";;;;");
    writer.textLine("FN", contact.name);
    if (contact.organisation.len > 0) writer.line("ORG", contact.organisation);
    for ([_]struct { []const u8, []const u8 }{
        .{ "TITLE", contact.title }, .{ "ROLE", contact.role }, .{ "TEL", contact.phone },
        .{ "EMAIL", contact.email }, .{ "URL", contact.url },   .{ "NOTE", contact.note },
    }) |field| {
        if (field[1].len == 0) continue;
        if (std.mem.eql(u8, field[0], "URL")) writer.line(field[0], field[1]) else writer.textLine(field[0], field[1]);
    }
    writer.line("END", "VCARD");
    return writer.result();
}

fn expectSameContact(want: Contact, got: Contact) !void {
    inline for (comptime std.meta.fieldNames(Contact)) |field| {
        var a: [256]u8 = undefined;
        var b: [256]u8 = undefined;
        // N and ORG keep their separators; the rest compare as text.
        try std.testing.expectEqualStrings(contentline.unescape(@field(want, field), &a), contentline.unescape(@field(got, field), &b));
    }
}

test "a card is written and read back, in both versions" {
    for ([_][]const u8{ "3.0", "4.0" }) |version| {
        const contact: Contact = .{
            .version = version,
            .name = "Workshop team",
            .parts = "Example;Alex;;;",
            .organisation = "Maker club",
            .title = "Host",
            .role = "Volunteer",
            .phone = "+10000000000",
            .email = "alex@example.org",
            .url = "https://example.org/club",
            .note = "Ask for the key, then sign in",
        };
        var out: [512]u8 = undefined;
        const text = try write(contact, &out);
        try std.testing.expect(std.mem.startsWith(u8, text, "BEGIN:VCARD\r\nVERSION:"));
        try std.testing.expect(std.mem.indexOf(u8, text, "NOTE:Ask for the key\\, then sign in\r\n") != null);
        var buffer: [512]u8 = undefined;
        try expectSameContact(contact, try parse(text, &buffer));
    }
}

test "a card from another device: folded lines, groups, parameters and lower case" {
    const text = "begin:vcard\nversion:4.0\nN:Example;Alex;;;\nitem1.TEL;TYPE=cell:+1000\n 0000000\n" ++
        "EMAIL;TYPE=work:alex@example.org\nEMAIL;TYPE=home:other@example.org\nX-UNKNOWN:kept out\nend:vcard\n";
    var buffer: [256]u8 = undefined;
    const contact = try parse(text, &buffer);
    try std.testing.expectEqualStrings("4.0", contact.version);
    try std.testing.expectEqualStrings("+10000000000", contact.phone);
    try std.testing.expectEqualStrings("alex@example.org", contact.email);
    var name: [64]u8 = undefined;
    try std.testing.expectEqualStrings("Alex Example", displayName(contact, &name));
}

test "text that is no card is refused" {
    var buffer: [128]u8 = undefined;
    try std.testing.expectError(error.NotVcard, parse("hello", &buffer));
    try std.testing.expectError(error.Unfinished, parse("BEGIN:VCARD\nFN:Alex\n", &buffer));
    try std.testing.expectError(error.NoSpace, parse("BEGIN:VCARD\nFN:Alex\nEND:VCARD", buffer[0..8]));
    var out: [16]u8 = undefined;
    try std.testing.expectError(error.NoSpace, write(.{ .name = "Alex Example" }, &out));
}
