//! Content lines, the text format that vCard and iCalendar share: NAME;PARAM=VALUE:value.
//! Long lines are folded: a line break followed by a space continues the line before.

const std = @import("std");

/// The longest line in octets before it is folded, from RFC 5545 and RFC 6350.
const fold_at = 75;

pub const Line = struct {
    name: []const u8,
    /// The parameters after the name, each starting with ";", or empty.
    params: []const u8,
    value: []const u8,

    pub fn is(self: Line, name: []const u8) bool {
        return std.ascii.eqlIgnoreCase(self.name, name);
    }
};

/// Joins folded lines and ends every line with LF alone.
pub fn unfold(text: []const u8, out: []u8) error{NoSpace}![]u8 {
    var length: usize = 0;
    var at: usize = 0;
    while (at < text.len) {
        var line_end = at;
        while (line_end < text.len and text[line_end] != '\n') line_end += 1;
        var line = text[at..line_end];
        if (line.len > 0 and line[line.len - 1] == '\r') line = line[0 .. line.len - 1];
        const continues = length > 0 and line.len > 0 and (line[0] == ' ' or line[0] == '\t');
        if (continues) {
            // The line break before was a fold: take it back, and the one space after it.
            length -= 1;
            line = line[1..];
        }
        if (length + line.len + 1 > out.len) return error.NoSpace;
        @memcpy(out[length..][0..line.len], line);
        length += line.len;
        out[length] = '\n';
        length += 1;
        at = line_end + 1;
    }
    return out[0..length];
}

/// Splits one unfolded line. A group before the name, as in item1.TEL, is left out.
pub fn parseLine(line: []const u8) ?Line {
    var in_quotes = false;
    const colon = for (line, 0..) |character, index| {
        if (character == '"') in_quotes = !in_quotes;
        if (character == ':' and !in_quotes) break index;
    } else return null;
    const head = line[0..colon];
    const name_end = std.mem.indexOfScalar(u8, head, ';') orelse head.len;
    var name = head[0..name_end];
    if (std.mem.lastIndexOfScalar(u8, name, '.')) |dot| name = name[dot + 1 ..];
    if (name.len == 0) return null;
    return .{ .name = name, .params = head[name_end..], .value = line[colon + 1 ..] };
}

/// The value of a parameter, such as TZID in ";TZID=Europe/Lisbon", without quotes.
pub fn param(params: []const u8, key: []const u8) ?[]const u8 {
    var parts = std.mem.tokenizeScalar(u8, params, ';');
    while (parts.next()) |part| {
        const equals = std.mem.indexOfScalar(u8, part, '=') orelse continue;
        if (!std.ascii.eqlIgnoreCase(part[0..equals], key)) continue;
        return std.mem.trim(u8, part[equals + 1 ..], "\"");
    }
    return null;
}

/// A text value as written, with \n for a line break and \, \; \\ for those characters.
pub fn unescape(value: []const u8, out: []u8) []const u8 {
    var length: usize = 0;
    var at: usize = 0;
    while (at < value.len and length < out.len) : (at += 1) {
        var character = value[at];
        if (character == '\\' and at + 1 < value.len) {
            at += 1;
            character = switch (value[at]) {
                'n', 'N' => '\n',
                else => |escaped| escaped,
            };
        }
        out[length] = character;
        length += 1;
    }
    return out[0..length];
}

/// Writes content lines into a buffer, folding the long ones.
pub const Writer = struct {
    out: []u8,
    length: usize = 0,
    /// Octets on the line being written, to know where to fold.
    column: usize = 0,
    /// Off for a part of a line, which is folded once the line is whole.
    folds: bool = true,
    failed: bool = false,

    fn put(self: *Writer, bytes: []const u8) void {
        if (self.failed) return;
        if (bytes.len > self.out.len - self.length) {
            self.failed = true;
            return;
        }
        @memcpy(self.out[self.length..][0..bytes.len], bytes);
        self.length += bytes.len;
    }

    /// One octet of a line, folded before it when the line is full. A fold never splits the
    /// bytes of one UTF-8 character: continuation bytes start with the bits 10.
    fn octet(self: *Writer, byte: u8) void {
        if (self.folds and self.column >= fold_at and byte & 0xC0 != 0x80) {
            self.put("\r\n ");
            self.column = 1;
        }
        self.put(&.{byte});
        self.column += 1;
    }

    pub fn raw(self: *Writer, bytes: []const u8) void {
        for (bytes) |byte| self.octet(byte);
    }

    /// Text with line breaks, commas, semicolons and backslashes escaped.
    pub fn text(self: *Writer, value: []const u8) void {
        for (value) |byte| switch (byte) {
            '\n' => self.raw("\\n"),
            '\r' => {},
            ',', ';', '\\' => self.raw(&.{ '\\', byte }),
            else => self.octet(byte),
        };
    }

    pub fn end(self: *Writer) void {
        self.put("\r\n");
        self.column = 0;
    }

    /// A whole line whose value is written as it is.
    pub fn line(self: *Writer, name: []const u8, value: []const u8) void {
        self.raw(name);
        self.raw(":");
        self.raw(value);
        self.end();
    }

    /// A whole line with a text value.
    pub fn textLine(self: *Writer, name: []const u8, value: []const u8) void {
        self.raw(name);
        self.raw(":");
        self.text(value);
        self.end();
    }

    pub fn result(self: *const Writer) error{NoSpace}![]u8 {
        if (self.failed) return error.NoSpace;
        return self.out[0..self.length];
    }
};

/// The lines of the first component of a kind, such as VEVENT, one by one with what is around it.
const Walker = struct {
    const Place = enum { outside, inside, nested, end };
    const Step = struct {
        /// The line as it is in the text, with its folds and its end.
        raw: []const u8,
        line: ?Line,
        place: Place,
    };

    text: []const u8,
    component: []const u8,
    at: usize = 0,
    depth: usize = 0,
    is_done: bool = false,
    /// The line, unfolded. A longer one, such as a picture, isn't looked at.
    buffer: [1024]u8 = undefined,

    fn next(self: *Walker) ?Step {
        if (self.at >= self.text.len) return null;
        const start = self.at;
        while (true) {
            self.at = if (std.mem.indexOfScalarPos(u8, self.text, self.at, '\n')) |end| end + 1 else self.text.len;
            if (self.at >= self.text.len or (self.text[self.at] != ' ' and self.text[self.at] != '\t')) break;
        }
        var step: Step = .{ .raw = self.text[start..self.at], .line = null, .place = switch (self.depth) {
            0 => .outside,
            1 => .inside,
            else => .nested,
        } };
        const unfolded = unfold(step.raw, &self.buffer) catch return step;
        const line = parseLine(std.mem.trimEnd(u8, unfolded, "\n")) orelse return step;
        step.line = line;
        if (line.is("BEGIN") and (self.depth > 0 or (!self.is_done and std.ascii.eqlIgnoreCase(line.value, self.component)))) {
            if (self.depth > 0) step.place = .nested;
            self.depth += 1;
        } else if (line.is("END") and self.depth > 0) {
            self.depth -= 1;
            if (self.depth == 0) {
                self.is_done = true;
                step.place = .end;
            }
        }
        return step;
    }
};

/// Whether the parameters say that the value is a URI, as in TEL;VALUE=uri. A URI has no escapes.
fn saysUri(params: []const u8) bool {
    return std.ascii.eqlIgnoreCase(param(params, "VALUE") orelse return false, "uri");
}

/// A new value for a line, by its name. An empty one takes the line out.
pub const Change = struct {
    name: []const u8,
    value: []const u8,
    /// Text is escaped, unless the line says that it is a URI. Anything else is written as it is.
    is_text: bool = true,
    /// Parameters, such as ";VALUE=DATE", in place of those that the line has.
    params: ?[]const u8 = null,

    fn write(self: Change, writer: *Writer, head: []const u8) void {
        writer.raw(head);
        writer.raw(self.params orelse "");
        writer.raw(":");
        if (self.is_text and !saysUri(self.params orelse "")) writer.text(self.value) else writer.raw(self.value);
        writer.end();
    }
};

pub const max_changes = 12;

/// The line of the first component that shows for a name.
const Shown = struct {
    /// How many lines of this name come before it.
    before: usize,
    is_uri: bool,
};

/// Finds the line that shows for a name: the first with a value, or else the first.
fn findShown(text: []const u8, component: []const u8, name: []const u8) ?Shown {
    var walker: Walker = .{ .text = text, .component = component };
    var first: ?Shown = null;
    var before: usize = 0;
    while (walker.next()) |step| {
        const line = step.line orelse continue;
        if (step.place != .inside or !line.is(name)) continue;
        // With an encoding of its own the line loses its parameters when it is changed.
        const shown: Shown = .{ .before = before, .is_uri = param(line.params, "ENCODING") == null and saysUri(line.params) };
        if (line.value.len > 0) return shown;
        if (first == null) first = shown;
        before += 1;
    }
    return first;
}

/// Whether a new value of this line has to be a URI.
pub fn takesUri(text: []const u8, component: []const u8, name: []const u8) bool {
    return (findShown(text, component, name) orelse return false).is_uri;
}

/// Copies a card or a calendar with some lines of its first component changed: the line that shows
/// for each name, or a new one at the end. Every other line stays as it is, byte for byte, also the
/// ones that NFC doesn't know.
pub fn rewrite(text: []const u8, component: []const u8, changes: []const Change, out: []u8) error{NoSpace}![]u8 {
    var writer: Writer = .{ .out = out };
    var shown: [max_changes]?Shown = @splat(null);
    for (changes, shown[0..changes.len]) |change, *place| place.* = findShown(text, component, change.name);
    var seen: [max_changes]usize = @splat(0);
    var walker: Walker = .{ .text = text, .component = component };
    while (walker.next()) |step| {
        if (step.place == .end) for (changes, shown[0..changes.len]) |change, place| {
            if (place == null and change.value.len > 0) change.write(&writer, change.name);
        };
        const index = if (step.place == .inside and step.line != null) for (changes, 0..) |change, index| {
            if (!step.line.?.is(change.name)) continue;
            seen[index] += 1;
            if (seen[index] == shown[index].?.before + 1) break index;
        } else null else null;
        if (index) |found| {
            var change = changes[found];
            if (change.value.len == 0) continue;
            const line = step.line.?;
            // With an encoding of its own the line couldn't hold plain text.
            if (change.params == null and param(line.params, "ENCODING") == null) change.params = line.params;
            // The name with its group, as in item1.TEL.
            const unfolded_len = @intFromPtr(line.name.ptr) + line.name.len - @intFromPtr(&walker.buffer);
            change.write(&writer, walker.buffer[0..unfolded_len]);
        } else {
            writer.put(step.raw);
            if (step.raw[step.raw.len - 1] != '\n') writer.put("\r\n");
        }
    }
    return writer.result();
}

/// How many lines the first component has besides the first of each of these names.
pub fn countOthers(text: []const u8, component: []const u8, names: []const []const u8) usize {
    var is_seen: [32]bool = @splat(false);
    var walker: Walker = .{ .text = text, .component = component };
    var count: usize = 0;
    while (walker.next()) |step| {
        if (step.place != .inside) {
            // A part with lines of its own, such as a reminder, counts once.
            if (step.place == .nested and walker.depth == 2 and step.line != null and step.line.?.is("BEGIN")) count += 1;
            continue;
        }
        const is_known = step.line != null and for (names, 0..) |name, index| {
            if (step.line.?.is(name) and !is_seen[index]) {
                is_seen[index] = true;
                break true;
            }
        } else false;
        if (!is_known) count += 1;
    }
    return count;
}

test "one line is changed, taken out or added, and every other stays byte for byte" {
    const text = "BEGIN:VCARD\nVERSION:3.0\nitem1.TEL;TYPE=cell:+1000\n 0000000\nTEL:+2\nX-A:kept\r\n  folded\nEMAIL:a@example.org\nEND:VCARD\nBEGIN:VCARD\nTEL:+3\nEND:VCARD";
    var out: [512]u8 = undefined;
    const changed = try rewrite(text, "VCARD", &.{
        .{ .name = "TEL", .value = "+4" },
        .{ .name = "EMAIL", .value = "" },
        .{ .name = "NOTE", .value = "a, b" },
        .{ .name = "URL", .value = "" },
    }, &out);
    try std.testing.expectEqualStrings("BEGIN:VCARD\nVERSION:3.0\nitem1.TEL;TYPE=cell:+4\r\nTEL:+2\nX-A:kept\r\n  folded\nNOTE:a\\, b\r\nEND:VCARD\nBEGIN:VCARD\nTEL:+3\nEND:VCARD\r\n", changed);
    try std.testing.expectEqual(3, countOthers(text, "VCARD", &.{ "BEGIN", "END", "TEL", "EMAIL" }));
    try std.testing.expectError(error.NoSpace, rewrite(text, "VCARD", &.{}, out[0..20]));

    // A reminder in an event has lines of the same names.
    const event = "BEGIN:VCALENDAR\r\nBEGIN:VEVENT\r\nBEGIN:VALARM\r\nDESCRIPTION:ring\r\nEND:VALARM\r\nDESCRIPTION;ENCODING=QUOTED-PRINTABLE:a=20b\r\nEND:VEVENT\r\nEND:VCALENDAR\r\n";
    try std.testing.expectEqualStrings("BEGIN:VCALENDAR\r\nBEGIN:VEVENT\r\nBEGIN:VALARM\r\nDESCRIPTION:ring\r\nEND:VALARM\r\nDESCRIPTION:hall\r\nEND:VEVENT\r\nEND:VCALENDAR\r\n", try rewrite(event, "VEVENT", &.{.{ .name = "DESCRIPTION", .value = "hall" }}, &out));
    try std.testing.expectEqual(1, countOthers(event, "VEVENT", &.{ "BEGIN", "END", "DESCRIPTION" }));
}

test "the line that shows is the one that changes, and a URI has no escapes" {
    var out: [512]u8 = undefined;
    const text = "BEGIN:VCARD\nTEL:\nTEL;VALUE=\"URI\":tel:+1;ext=2\nTEL:+3\nEND:VCARD\n";
    try std.testing.expect(takesUri(text, "VCARD", "TEL") and !takesUri(text, "VCARD", "NOTE"));
    try std.testing.expectEqualStrings("BEGIN:VCARD\nTEL:\nTEL;VALUE=\"URI\":tel:+1;ext=4,5\r\nTEL:+3\nEND:VCARD\n", try rewrite(text, "VCARD", &.{.{ .name = "TEL", .value = "tel:+1;ext=4,5" }}, &out));
    // Only empty lines: the first one is filled in.
    try std.testing.expectEqualStrings("BEGIN:VCARD\nTEL:+4\r\nTEL:\nEND:VCARD\n", try rewrite("BEGIN:VCARD\nTEL:\nTEL:\nEND:VCARD\n", "VCARD", &.{.{ .name = "TEL", .value = "+4" }}, &out));
}

test "folded lines are joined, and a fold never splits a character" {
    var buffer: [256]u8 = undefined;
    var writer: Writer = .{ .out = &buffer };
    const long = "Kaffee und Kuchen für alle im großen Saal, gleich neben der Werkstatt, ab sechs Uhr";
    writer.textLine("SUMMARY", long);
    const written = try writer.result();
    try std.testing.expect(std.mem.indexOf(u8, written, "\r\n ") != null);
    var lines = std.mem.splitSequence(u8, written, "\r\n");
    while (lines.next()) |physical| {
        try std.testing.expect(physical.len <= fold_at);
        try std.testing.expect(std.unicode.utf8ValidateSlice(physical));
    }
    var unfolded_buffer: [256]u8 = undefined;
    const unfolded = try unfold(written, &unfolded_buffer);
    const parsed = parseLine(unfolded[0 .. unfolded.len - 1]).?;
    var value: [256]u8 = undefined;
    try std.testing.expectEqualStrings(long, unescape(parsed.value, &value));
}

test "lines are split into name, parameters and value" {
    const line = parseLine("item1.TEL;TYPE=\"work:main\";PREF=1:+10000000000").?;
    try std.testing.expect(line.is("tel"));
    try std.testing.expectEqualStrings("work:main", param(line.params, "type").?);
    try std.testing.expectEqualStrings("1", param(line.params, "PREF").?);
    try std.testing.expectEqual(null, param(line.params, "VALUE"));
    try std.testing.expectEqualStrings("+10000000000", line.value);
    try std.testing.expectEqual(null, parseLine("no colon here"));
    try std.testing.expectEqual(null, parseLine(":value without a name"));
    var out: [32]u8 = undefined;
    try std.testing.expectEqualStrings("a,b;c\\d\ne", unescape("a\\,b\\;c\\\\d\\ne", &out));
}
