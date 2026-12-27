//! A record being written or edited: the kinds that New offers, the fields of each, and the way
//! between the fields and the bytes of the record.
//!
//! Editing keeps what it has no field for. A field that didn't change leaves its part of the
//! record as it was, byte for byte, and lines and parts that NFC doesn't know stay in place.

const std = @import("std");
const kit = @import("kit");
const content = @import("content.zig");
const contentline = @import("contentline.zig");
const editors = @import("editor.zig");
const geo = @import("geo.zig");
const icalendar = @import("icalendar.zig");
const ndef = @import("ndef.zig");
const vcard = @import("vcard.zig");

const DateTime = icalendar.DateTime;
const Editor = editors.Editor;

/// The largest record that is taken apart or put together: more than any tag holds.
const max_bytes = editors.capacity;

pub const Kind = enum {
    text,
    link,
    contact,
    place,
    event,
    custom,

    pub fn name(self: Kind) []const u8 {
        return switch (self) {
            .text => "Text",
            .link => "Web Link",
            .contact => "Contact",
            .place => "Place",
            .event => "Event",
            .custom => "Custom Record",
        };
    }
};

pub const Field = struct {
    label: []const u8,
    /// What it takes, for the line under the form.
    help: []const u8,
    /// The options of a field that is a choice.
    options: []const []const u8 = &.{},
    /// It has the whole screen while it has the keys, over several lines.
    is_long: bool = false,
};

const link_fields = struct {
    const address = 0;
    const title = 1;
};
const contact_fields = struct {
    const name = 0;
    const phone = 1;
    const email = 2;
    const web = 3;
    const group = 4;
    const title = 5;
    const role = 6;
    const note = 7;
};
const place_fields = struct {
    const latitude = 0;
    const longitude = 1;
    const altitude = 2;
    const within = 3;
    const query = 4;
};
const event_fields = struct {
    const title = 0;
    const date = 1;
    const time = 2;
    const length = 3;
    const zone = 4;
    const place = 5;
    const note = 6;
};
const custom_fields = struct {
    const format = 0;
    const type_name = 1;
    const input = 2;
    const payload = 3;
};

/// How a zoned start stays in the zone it came with.
const zone_options = [_][]const u8{ "Local Time", "UTC", "As on the Tag" };
/// The formats that New offers, in the order of the options, and those that only a tag gives.
const formats = [_]ndef.Tnf{ .media, .external, .well_known };
const format_names = [_][]const u8{ "MIME Type", "External", "Well-Known" };
const inputs = [_][]const u8{ "Text", "Hex Bytes" };

/// The formats with the one that a read record has.
fn formatOptions(tnf: ndef.Tnf) []const []const u8 {
    return switch (tnf) {
        .absolute_uri => &(format_names ++ [_][]const u8{"Web Address"}),
        .unknown => &(format_names ++ [_][]const u8{"Unknown"}),
        .empty => &(format_names ++ [_][]const u8{"Empty"}),
        else => &format_names,
    };
}

pub fn fieldsOf(kind: Kind) []const Field {
    return switch (kind) {
        .text => &.{.{ .label = "Text", .help = "\\n is a line break.", .is_long = true }},
        .link => &.{
            .{ .label = "Address", .help = "Begin with https://, tel: or mailto:." },
            .{ .label = "Title", .help = "The name of the link, or nothing." },
        },
        .contact => &.{
            .{ .label = "Name", .help = "The name as it shows." },
            .{ .label = "Phone", .help = "Such as +10000000000." },
            .{ .label = "Email", .help = "Such as alex@example.org." },
            .{ .label = "Web", .help = "Such as https://example.org." },
            .{ .label = "Group", .help = "A company or a club." },
            .{ .label = "Title", .help = "Such as Host." },
            .{ .label = "Role", .help = "Such as Volunteer." },
            .{ .label = "Note", .help = "\\n is a line break." },
        },
        .place => &.{
            .{ .label = "Latitude", .help = "Degrees north, such as 48.2010." },
            .{ .label = "Longitude", .help = "Degrees east, such as 16.3695." },
            .{ .label = "Altitude", .help = "In metres, or nothing." },
            .{ .label = "Within", .help = "How exact it is in metres, if known." },
            .{ .label = "Query", .help = "For the map, such as q=Main+hall." },
        },
        .event => &.{
            .{ .label = "Title", .help = "What the event is." },
            .{ .label = "Date", .help = "Such as 2026-12-19." },
            .{ .label = "Time", .help = "Such as 18:30. Empty is a whole day." },
            .{ .label = "Length", .help = "Such as 90 min, 2 h or 1 day." },
            .{ .label = "Zone", .help = "Local Time is that of the reader.", .options = zone_options[0..2] },
            .{ .label = "Place", .help = "Where it is, or nothing." },
            .{ .label = "Note", .help = "\\n is a line break." },
        },
        .custom => &.{
            .{ .label = "Format", .help = "What the type is.", .options = &format_names },
            .{ .label = "Type", .help = "" },
            .{ .label = "Input", .help = "How you type the payload.", .options = &inputs },
            .{ .label = "Payload", .help = "", .is_long = true },
        },
    };
}

const max_fields = 8;

/// What is wrong with a field, in a sentence.
pub const Problem = struct { field: usize, text: []const u8 };

pub const Result = union(enum) { record: ndef.Record, problem: Problem };

/// Room for a record that is put together. Its parts point in here.
pub const Space = struct {
    payload: [max_bytes]u8 = undefined,
    inner: [max_bytes]u8 = undefined,
    values: [2 * max_bytes]u8 = undefined,
    used: usize = 0,

    fn rest(self: *Space) []u8 {
        return self.values[self.used..];
    }

    fn print(self: *Space, comptime format: []const u8, arguments: anytype) error{NoSpace}![]const u8 {
        const written = std.fmt.bufPrint(self.rest(), format, arguments) catch return error.NoSpace;
        self.used += written.len;
        return written;
    }
};

const too_long = "This is more than a tag holds.";

fn wrong(field: usize, text: []const u8) Result {
    return .{ .problem = .{ .field = field, .text = text } };
}

/// The language of a text: "zh" when it has a Chinese character, else "en".
pub fn languageOf(text: []const u8) []const u8 {
    var characters = (std.unicode.Utf8View.init(text) catch return "en").iterator();
    while (characters.nextCodepoint()) |character| if (character >= 0x4E00 and character <= 0x9FFF) return "zh";
    return "en";
}

/// The language for a changed text. The one that the tag gave stays, as long as the new text can be
/// in it.
fn languageFor(text: []const u8, old: ?ndef.Text) []const u8 {
    const language = languageOf(text);
    const before = old orelse return language;
    return if (std.mem.eql(u8, languageOf(before.text), language)) before.language else language;
}

/// What is wrong with an address, or nothing.
fn addressProblem(address: []const u8) ?[]const u8 {
    if (address.len == 0 or std.mem.eql(u8, address, new_address)) return "Type an address first.";
    for (address) |byte| {
        if (byte <= ' ' or byte == 0x7F) return "An address has no spaces.";
        if (byte == '\\') return "An address has no backslash.";
    }
    const colon = std.mem.indexOfScalar(u8, address, ':') orelse return "Begin with https://, tel: or mailto:.";
    for (address[0..colon], 0..) |byte, index| {
        const is_fine = std.ascii.isAlphabetic(byte) or (index > 0 and (std.ascii.isDigit(byte) or byte == '+' or byte == '-' or byte == '.'));
        if (!is_fine) return "Begin with https://, tel: or mailto:.";
    }
    const rest = address[colon + 1 ..];
    const is_web = std.ascii.eqlIgnoreCase(address[0..colon], "http") or std.ascii.eqlIgnoreCase(address[0..colon], "https");
    if (is_web and (!std.mem.startsWith(u8, rest, "//") or rest.len < 3 or rest[2] == '/')) return "After https: come // and a host.";
    return if (rest.len == 0) "Something has to follow the colon." else null;
}

const new_address = "https://";

/// Reads a length such as 90 min, 1 h 30 min, 45 s or 2 days, in seconds. A bare number is minutes.
fn parseLength(text: []const u8) ?i64 {
    var total: i64 = 0;
    var at: usize = 0;
    while (at < text.len) {
        if (text[at] == ' ') {
            at += 1;
            continue;
        }
        const start = at;
        while (at < text.len and std.ascii.isDigit(text[at])) at += 1;
        if (at == start or at - start > 6) return null;
        const amount = std.fmt.parseInt(i64, text[start..at], 10) catch return null;
        while (at < text.len and text[at] == ' ') at += 1;
        const unit_start = at;
        while (at < text.len and std.ascii.isAlphabetic(text[at])) at += 1;
        const unit = text[unit_start..at];
        const units = [_]struct { []const u8, i64 }{
            .{ "", 60 },      .{ "m", 60 },       .{ "min", 60 },      .{ "h", 3600 },
            .{ "d", 86_400 }, .{ "day", 86_400 }, .{ "days", 86_400 }, .{ "s", 1 },
            .{ "sec", 1 },
        };
        total += amount * for (units) |known| {
            if (std.ascii.eqlIgnoreCase(known[0], unit)) break known[1];
        } else return null;
    }
    return if (total > 0) total else null;
}

/// Reads 18:30, in minutes after midnight.
fn parseTime(text: []const u8) ?u16 {
    const colon = std.mem.indexOfScalar(u8, text, ':') orelse return null;
    if (colon == 0 or colon > 2 or text.len != colon + 3) return null;
    // The reader of numbers takes a sign too.
    if (std.mem.indexOfNone(u8, text, "0123456789:") != null) return null;
    const hour = std.fmt.parseInt(u8, text[0..colon], 10) catch return null;
    const minute = std.fmt.parseInt(u8, text[colon + 1 ..], 10) catch return null;
    return if (hour < 24 and minute < 60) @as(u16, hour) * 60 + minute else null;
}

/// Reads 2026-12-19, and refuses a day that its month doesn't have.
fn parseDate(text: []const u8) ?kit.Date {
    const date = kit.Date.parse(text) catch return null;
    const days = (DateTime{ .year = date.year, .month = date.month, .day = date.day }).days();
    return if (std.meta.eql(kit.Date.fromDays(@intCast(days)), date)) date else null;
}

/// Reads hexadecimal bytes, with or without spaces between them.
fn parseHex(text: []const u8, out: []u8) union(enum) { bytes: []u8, problem: []const u8 } {
    var length: usize = 0;
    var high: ?u8 = null;
    for (text) |character| {
        if (character == ' ') {
            if (high != null) return .{ .problem = "Each byte has two digits." };
            continue;
        }
        const digit = std.fmt.charToDigit(character, 16) catch return .{ .problem = "Hex digits are 0 to 9 and A to F." };
        if (high) |first| {
            if (length == out.len) return .{ .problem = too_long };
            out[length] = first << 4 | digit;
            length += 1;
            high = null;
        } else high = digit;
    }
    return if (high == null) .{ .bytes = out[0..length] } else .{ .problem = "Each byte has two digits." };
}

fn printHex(bytes: []const u8, out: []u8) ?[]const u8 {
    var writer: std.Io.Writer = .fixed(out);
    for (bytes, 0..) |byte, index| writer.print("{s}{X:0>2}", .{ if (index > 0) " " else "", byte }) catch return null;
    return writer.buffered();
}

/// What is wrong with the type of a record, or nothing.
fn typeProblem(tnf: ndef.Tnf, name: []const u8) ?[]const u8 {
    if (name.len > 255) return "A type has 255 bytes at most.";
    for (name) |byte| if (byte <= ' ' or byte >= 0x7F) return "A type has no spaces or accents.";
    switch (tnf) {
        .media => {
            const slash = std.mem.indexOfScalar(u8, name, '/') orelse return "A MIME type is like text/plain.";
            if (slash == 0 or slash + 1 == name.len) return "A MIME type is like text/plain.";
        },
        .external => {
            const colon = std.mem.indexOfScalar(u8, name, ':') orelse return "It has to be like example.org:thing.";
            if (colon == 0 or colon + 1 == name.len) return "It has to be like example.org:thing.";
        },
        .well_known, .absolute_uri => if (name.len == 0) return "Type the type first.",
        .unknown, .empty => if (name.len > 0) return "This format has no type.",
        .unchanged, .reserved => unreachable,
    }
    return null;
}

/// The value of ORG: text whose semicolons separate the units of a group, so they aren't escaped.
fn groupValue(group: []const u8, space: *Space) error{NoSpace}![]const u8 {
    var out: std.Io.Writer = .fixed(space.rest());
    for (group) |byte| {
        const written = switch (byte) {
            '\n' => out.writeAll("\\n"),
            ',', '\\' => out.writeAll(&.{ '\\', byte }),
            else => out.writeByte(byte),
        };
        written catch return error.NoSpace;
    }
    space.used += out.buffered().len;
    return out.buffered();
}

/// The family name and the given ones, as the parts of a vCard's N, from a whole name.
fn nameParts(name: []const u8, space: *Space) error{NoSpace}![]const u8 {
    const last = std.mem.lastIndexOfScalar(u8, name, ' ');
    // The folds belong to the whole line, which is written later.
    var writer: contentline.Writer = .{ .out = space.rest(), .folds = false };
    if (last) |at| writer.text(name[at + 1 ..]);
    writer.raw(";");
    writer.text(std.mem.trim(u8, name[0 .. last orelse name.len], " "));
    writer.raw(";;;");
    const written = try writer.result();
    space.used += written.len;
    return written;
}

/// The parameter that names a time zone. Only a name with a separator in it needs quotes.
fn zoneParameter(name: []const u8, space: *Space) error{NoSpace}![]const u8 {
    if (std.mem.indexOfAny(u8, name, ",:;") == null) return space.print(";TZID={s}", .{name});
    return space.print(";TZID=\"{s}\"", .{name});
}

const card_lines = [_][]const u8{ "BEGIN", "END", "VERSION", "N", "FN", "TEL", "EMAIL", "URL", "ORG", "TITLE", "ROLE", "NOTE" };
const event_lines = [_][]const u8{ "BEGIN", "END", "UID", "DTSTAMP", "SUMMARY", "DTSTART", "DTEND", "DURATION", "LOCATION", "DESCRIPTION" };

pub const Draft = struct {
    kind: Kind = .text,
    editors: [max_fields]Editor = @splat(.{}),
    choices: [max_fields]kit.ChoiceState = @splat(.{ .labels = &.{} }),
    /// A sum of each field as it was filled in, to tell which one changed.
    filled: [max_fields]u64 = @splat(0),
    focus: usize = 0,
    /// The field that a check found wrong.
    invalid: ?usize = null,
    is_new: bool = true,
    /// How many lines or parts of the record have no field. They stay as they are.
    kept: usize = 0,
    /// The record as it was read. A new contact or event starts from one without any fields.
    tnf: ndef.Tnf = .empty,
    stored: [max_bytes]u8 = undefined,
    type_len: usize = 0,
    id_len: usize = 0,
    payload_len: usize = 0,

    pub fn fields(self: *const Draft) []const Field {
        return fieldsOf(self.kind);
    }

    fn typeName(self: *const Draft) []const u8 {
        return self.stored[0..self.type_len];
    }

    fn id(self: *const Draft) []const u8 {
        return self.stored[self.type_len..][0..self.id_len];
    }

    fn payload(self: *const Draft) []const u8 {
        return self.stored[self.type_len + self.id_len ..][0..self.payload_len];
    }

    fn store(self: *Draft, record: ndef.Record) void {
        self.tnf = record.tnf;
        self.type_len = record.type.len;
        self.id_len = record.id.len;
        self.payload_len = record.payload.len;
        var at: usize = 0;
        for ([_][]const u8{ record.type, record.id, record.payload }) |part| {
            @memcpy(self.stored[at..][0..part.len], part);
            at += part.len;
        }
    }

    fn sum(self: *const Draft, index: usize) u64 {
        if (self.fields()[index].options.len > 0) return self.choices[index].value;
        return std.hash.Wyhash.hash(1, self.editors[index].text());
    }

    fn hasChanged(self: *const Draft, index: usize) bool {
        return self.sum(index) != self.filled[index];
    }

    /// Whether any field differs from how it was filled in.
    pub fn isChanged(self: *const Draft) bool {
        for (0..self.fields().len) |index| if (self.hasChanged(index)) return true;
        return false;
    }

    fn set(self: *Draft, index: usize, value: []const u8) void {
        var text: [editors.capacity]u8 = undefined;
        self.editors[index].setText(editors.escape(value, &text) orelse "");
    }

    /// Sets a value that a card or a calendar has with its own escapes.
    fn setEscaped(self: *Draft, index: usize, value: []const u8) void {
        var plain: [max_bytes]u8 = undefined;
        self.set(index, contentline.unescape(value, &plain));
    }

    /// The bytes that a field stands for.
    fn get(self: *const Draft, index: usize, space: *Space) error{NoSpace}![]const u8 {
        const value = editors.unescape(self.editors[index].text(), space.rest()) orelse return error.NoSpace;
        space.used += value.len;
        return value;
    }

    /// The same without spaces around it, as an address or a number has none.
    fn getTrimmed(self: *const Draft, index: usize, space: *Space) error{NoSpace}![]const u8 {
        return std.mem.trim(u8, try self.get(index, space), " ");
    }

    fn clear(self: *Draft, kind: Kind) void {
        self.kind = kind;
        self.invalid = null;
        self.kept = 0;
        for (self.fields(), 0..) |field, index| {
            self.editors[index].setText("");
            self.editors[index].window.wrap = field.is_long and index == 0;
            self.editors[index].window.leave();
            self.choices[index] = .{ .labels = field.options };
        }
        self.focus = 0;
    }

    /// Remembers the fields as they are now, and gives the first one the keys.
    fn settle(self: *Draft) void {
        for (0..self.fields().len) |index| self.filled[index] = self.sum(index);
        self.editors[0].enter(.english);
    }

    /// Starts a new record. An event needs an ID that no other has, and the time it was written, in
    /// UTC. The date that it proposes is `today` where the user is.
    pub fn begin(self: *Draft, kind: Kind, now: DateTime, today: kit.Date, random: [8]u8) void {
        self.clear(kind);
        self.is_new = true;
        self.store(.{ .tnf = .empty });
        switch (kind) {
            .link => self.set(link_fields.address, new_address),
            .contact => self.store(.{ .tnf = .media, .type = "text/vcard", .payload = "BEGIN:VCARD\r\nVERSION:3.0\r\nEND:VCARD\r\n" }),
            .event => {
                var stamp: [16]u8 = undefined;
                var text: [256]u8 = undefined;
                self.store(.{ .tnf = .media, .type = "text/calendar", .payload = std.fmt.bufPrint(&text, "BEGIN:VCALENDAR\r\nVERSION:2.0\r\nPRODID:-//Qubix OS//NFC//EN\r\nBEGIN:VEVENT\r\nUID:{x}\r\nDTSTAMP:{s}\r\nEND:VEVENT\r\nEND:VCALENDAR\r\n", .{ random, icalendar.writeDateTime(now, &stamp) }) catch unreachable });
                var date: [16]u8 = undefined;
                self.set(event_fields.date, std.fmt.bufPrint(&date, "{d:0>4}-{d:0>2}-{d:0>2}", .{ today.year, today.month, today.day }) catch unreachable);
            },
            .text, .place, .custom => {},
        }
        self.settle();
    }

    fn openCustom(self: *Draft, record: ndef.Record) void {
        self.clear(.custom);
        self.choices[custom_fields.format].labels = formatOptions(record.tnf);
        self.choices[custom_fields.format].value = for (formats, 0..) |offered, index| {
            if (offered == record.tnf) break index;
        } else formats.len;
        self.set(custom_fields.type_name, record.type);
        // Bytes that are plain text are typed as text.
        const is_text = std.unicode.utf8ValidateSlice(record.payload) and for (record.payload) |byte| {
            if (byte < ' ' and byte != '\n') break false;
        } else true;
        self.choices[custom_fields.input].value = @intFromBool(!is_text);
        if (is_text) return self.set(custom_fields.payload, record.payload);
        var text: [editors.capacity]u8 = undefined;
        self.editors[custom_fields.payload].setText(printHex(record.payload, &text) orelse "");
    }

    fn openLink(self: *Draft, record: ndef.Record, link: content.Link) void {
        self.clear(.link);
        self.set(link_fields.address, link.uri);
        self.set(link_fields.title, link.title);
        if (!record.isWellKnown("Sp")) return;
        const parts = (ndef.parse(record.payload) catch return).count;
        self.kept = parts -| (1 + @as(usize, @intFromBool(link.title.len > 0)));
    }

    fn openEvent(self: *Draft, record: ndef.Record, event: icalendar.Event) void {
        self.clear(.event);
        self.setEscaped(event_fields.title, event.summary);
        self.setEscaped(event_fields.place, event.location);
        self.setEscaped(event_fields.note, event.description);
        const start = event.start;
        var text: [40]u8 = undefined;
        self.set(event_fields.date, std.fmt.bufPrint(&text, "{d:0>4}-{d:0>2}-{d:0>2}", .{ start.year, start.month, start.day }) catch unreachable);
        if (start.form != .date) self.set(event_fields.time, std.fmt.bufPrint(&text, "{d:0>2}:{d:0>2}", .{ start.hour, start.minute }) catch unreachable);
        if (event.duration_seconds) |seconds| if (seconds > 0) self.set(event_fields.length, icalendar.printLength(seconds, &text));
        const zone = &self.choices[event_fields.zone];
        if (start.form == .zoned) zone.labels = &zone_options;
        zone.value = switch (start.form) {
            .floating, .date => 0,
            .utc => 1,
            .zoned => 2,
        };
        self.kept = contentline.countOthers(record.payload, "VEVENT", &event_lines);
    }

    /// Fills the fields in from a record that was read. One without a form shows its bytes.
    pub fn open(self: *Draft, record: ndef.Record) void {
        var buffer: content.Buffer = undefined;
        switch (content.fromRecord(record, &buffer)) {
            .text => |text| {
                self.clear(.text);
                self.set(0, text.text);
            },
            .link => |link| self.openLink(record, link),
            .contact => |contact| {
                self.clear(.contact);
                var name: [max_bytes]u8 = undefined;
                self.set(contact_fields.name, vcard.displayName(contact, &name));
                self.setEscaped(contact_fields.phone, contact.phone);
                self.setEscaped(contact_fields.email, contact.email);
                self.setEscaped(contact_fields.web, contact.url);
                self.setEscaped(contact_fields.group, contact.organisation);
                self.setEscaped(contact_fields.title, contact.title);
                self.setEscaped(contact_fields.role, contact.role);
                self.setEscaped(contact_fields.note, contact.note);
                self.kept = contentline.countOthers(record.payload, "VCARD", &card_lines);
            },
            .pin => |pin| {
                self.clear(.place);
                self.set(place_fields.latitude, pin.latitude_text);
                self.set(place_fields.longitude, pin.longitude_text);
                self.set(place_fields.altitude, pin.altitude_text);
                var uri_buffer: content.Buffer = undefined;
                const uri = ndef.expandUri(record.payload, &uri_buffer) catch unreachable;
                const query = std.mem.indexOfScalar(u8, uri, '?') orelse uri.len;
                if (query < uri.len) self.set(place_fields.query, uri[query + 1 ..]);
                var parameters = std.mem.splitScalar(u8, uri[0..query], ';');
                _ = parameters.next();
                while (parameters.next()) |parameter| {
                    if (std.ascii.startsWithIgnoreCase(parameter, "u=")) self.set(place_fields.within, parameter[2..]) else self.kept += 1;
                }
            },
            .event => |event| self.openEvent(record, event),
            .other => self.openCustom(record),
        }
        self.is_new = false;
        self.store(record);
        self.settle();
    }

    fn encodeText(self: *const Draft, space: *Space) error{NoSpace}!Result {
        const text = try self.get(0, space);
        if (text.len == 0) return wrong(0, "Type a text first.");
        const old: ?ndef.Text = if (self.is_new) null else ndef.parseText(self.payload()) catch null;
        const written = ndef.textPayload(languageFor(text, old), text, &space.payload) catch return error.NoSpace;
        return .{ .record = .{ .tnf = .well_known, .type = "T", .id = self.id(), .payload = written } };
    }

    fn encodeLink(self: *const Draft, space: *Space) error{NoSpace}!Result {
        const address = try self.getTrimmed(link_fields.address, space);
        const title = try self.get(link_fields.title, space);
        if (addressProblem(address)) |text| return wrong(link_fields.address, text);
        var parts: ndef.Message = .{};
        const is_poster = !self.is_new and std.mem.eql(u8, self.typeName(), "Sp");
        if (is_poster) parts = ndef.parse(self.payload()) catch .{};
        const link: ?usize = for (parts.slice(), 0..) |part, index| {
            if (part.isWellKnown("U")) break index;
        } else null;
        // Of several titles only the one in the form changes.
        const name = content.titleOf(parts);
        var uri: ndef.Record = .{ .tnf = .well_known, .type = "U" };
        if (self.is_new or self.hasChanged(link_fields.address)) {
            uri.payload = try ndef.uriPayload(address, space.rest());
            space.used += uri.payload.len;
        } else uri.payload = if (link) |index| parts.records[index].payload else self.payload();
        // Without a title it is a plain link, unless the tag gave it other parts.
        if (title.len == 0 and self.kept == 0) {
            uri.id = self.id();
            return .{ .record = uri };
        }
        if (link) |index| {
            uri.id = parts.records[index].id;
            parts.records[index] = uri;
        } else {
            parts.records[0] = uri;
            parts.count = 1;
        }
        if (self.is_new or self.hasChanged(link_fields.title)) {
            if (title.len > 0) {
                const at = if (name) |found| found.index else parts.count;
                if (at == ndef.max_records) return wrong(link_fields.title, "It has too many parts for a title.");
                const language = languageFor(title, if (name) |found| found.text else null);
                // Each title needs a language of its own, or a reader can't choose between them.
                if (name == null or !std.mem.eql(u8, language, name.?.text.language)) for (parts.slice(), 0..) |part, index| {
                    if (index != at and part.isWellKnown("T") and std.ascii.eqlIgnoreCase(ndef.textLanguage(part.payload), language)) return wrong(link_fields.title, "Another title has this language.");
                };
                const written = ndef.textPayload(language, title, space.rest()) catch return error.NoSpace;
                space.used += written.len;
                const old_id = if (name) |found| parts.records[found.index].id else "";
                parts.records[at] = .{ .tnf = .well_known, .type = "T", .id = old_id, .payload = written };
                parts.count = @max(parts.count, at + 1);
            } else if (name) |found| {
                @memmove(parts.records[found.index .. parts.count - 1], parts.records[found.index + 1 .. parts.count]);
                parts.count -= 1;
            }
        }
        const inner = ndef.write(parts.slice(), &space.payload) catch return error.NoSpace;
        return .{ .record = .{ .tnf = .well_known, .type = "Sp", .id = self.id(), .payload = inner } };
    }

    /// The form shows a semicolon in the name of a group like one between two units, so a change
    /// would split the name.
    fn hasGroupWithSemicolon(self: *const Draft) bool {
        var buffer: content.Buffer = undefined;
        const contact = vcard.parse(self.payload(), &buffer) catch return false;
        return std.mem.indexOf(u8, contact.organisation, "\\;") != null;
    }

    fn encodeContact(self: *const Draft, space: *Space) error{NoSpace}!Result {
        var changes: [10]contentline.Change = undefined;
        var count: usize = 0;
        const name = try self.getTrimmed(contact_fields.name, space);
        if (name.len == 0) return wrong(contact_fields.name, "Type a name first.");
        if (self.hasChanged(contact_fields.name)) {
            // Phones read the name in parts too, so both have to say the same.
            changes[0] = .{ .name = "N", .value = try nameParts(name, space), .is_text = false };
            changes[1] = .{ .name = "FN", .value = name };
            count = 2;
        }
        for ([_]struct { []const u8, usize }{
            .{ "TEL", contact_fields.phone },   .{ "EMAIL", contact_fields.email }, .{ "URL", contact_fields.web },   .{ "ORG", contact_fields.group },
            .{ "TITLE", contact_fields.title }, .{ "ROLE", contact_fields.role },   .{ "NOTE", contact_fields.note },
        }) |line| {
            if (!self.hasChanged(line[1])) continue;
            const value = try self.get(line[1], space);
            const is_group = line[1] == contact_fields.group;
            if (is_group and value.len > 0 and self.hasGroupWithSemicolon()) return wrong(line[1], "NFC can't change a group like this.");
            const is_uri = line[1] == contact_fields.web or contentline.takesUri(self.payload(), "VCARD", line[0]);
            if (is_uri and value.len > 0) if (addressProblem(value)) |text| return wrong(line[1], text);
            changes[count] = .{ .name = line[0], .value = if (is_group) try groupValue(value, space) else value, .is_text = !is_group and !is_uri };
            count += 1;
        }
        return .{ .record = .{ .tnf = .media, .type = self.typeName(), .id = self.id(), .payload = try contentline.rewrite(self.payload(), "VCARD", changes[0..count], &space.payload) } };
    }

    fn encodePlace(self: *const Draft, space: *Space) error{NoSpace}!Result {
        var values: [5][]const u8 = undefined;
        for (&values, 0..) |*value, index| value.* = try self.getTrimmed(index, space);
        for (values[0..4], 0..) |value, index| {
            if (value.len == 0 and index >= place_fields.altitude) continue;
            const amount = geo.number(value) catch return wrong(index, "Type a number such as 48.2010.");
            switch (index) {
                place_fields.latitude => if (@abs(amount) > 90) return wrong(index, "A latitude is from -90 to 90."),
                place_fields.longitude => if (@abs(amount) > 180) return wrong(index, "A longitude is from -180 to 180."),
                place_fields.within => if (amount < 0) return wrong(index, "It is 0 metres or more."),
                else => {},
            }
        }
        for (values[place_fields.query]) |byte| if (byte <= ' ' or byte >= 0x7F) return wrong(place_fields.query, "Write a space as +, in plain letters.");
        var writer: std.Io.Writer = .fixed(&space.inner);
        writer.print("geo:{s},{s}", .{ values[0], values[1] }) catch return error.NoSpace;
        if (values[2].len > 0) writer.print(",{s}", .{values[2]}) catch return error.NoSpace;
        // The other parameters stay in their order, as the first may name the system of the numbers.
        var has_within = values[3].len == 0;
        if (!self.is_new) {
            const old = ndef.expandUri(self.payload(), space.rest()) catch return error.NoSpace;
            var parameters = std.mem.splitScalar(u8, old[0 .. std.mem.indexOfScalar(u8, old, '?') orelse old.len], ';');
            _ = parameters.next();
            while (parameters.next()) |parameter| {
                if (!std.ascii.startsWithIgnoreCase(parameter, "u=")) {
                    writer.print(";{s}", .{parameter}) catch return error.NoSpace;
                } else if (!has_within) {
                    writer.print(";u={s}", .{values[3]}) catch return error.NoSpace;
                    has_within = true;
                }
            }
        }
        if (!has_within) writer.print(";u={s}", .{values[3]}) catch return error.NoSpace;
        if (values[4].len > 0) writer.print("?{s}", .{values[4]}) catch return error.NoSpace;
        return .{ .record = .{ .tnf = .well_known, .type = "U", .id = self.id(), .payload = try ndef.uriPayload(writer.buffered(), &space.payload) } };
    }

    fn encodeEvent(self: *const Draft, space: *Space) error{NoSpace}!Result {
        const event_text = event_fields;
        const title = try self.get(event_text.title, space);
        if (title.len == 0) return wrong(event_text.title, "Type a title first.");
        const date = parseDate(try self.getTrimmed(event_text.date, space)) orelse return wrong(event_text.date, "A date is like 2026-12-19.");
        const time_text = try self.getTrimmed(event_text.time, space);
        const minutes = parseTime(time_text);
        if (minutes == null and time_text.len > 0) return wrong(event_text.time, "A time is like 18:30.");
        const length_text = try self.getTrimmed(event_text.length, space);
        var buffer: content.Buffer = undefined;
        const old: ?icalendar.Event = if (self.is_new) null else icalendar.parse(self.payload(), &buffer) catch null;
        // What nobody has changed stays, whatever it is.
        const length = if (old != null and !self.hasChanged(event_text.length)) old.?.duration_seconds else parseLength(length_text) orelse
            if (length_text.len > 0) return wrong(event_text.length, "Write it like 90 min, 2 h or 1 day.") else null;
        const is_whole_day = minutes == null;
        if (is_whole_day and length != null and @rem(length.?, 86_400) != 0) return wrong(event_text.length, "A whole day event lasts whole days.");

        var changes: [7]contentline.Change = undefined;
        var count: usize = 0;
        for ([_]struct { []const u8, usize }{ .{ "SUMMARY", event_text.title }, .{ "LOCATION", event_text.place }, .{ "DESCRIPTION", event_text.note } }) |line| {
            if (!self.hasChanged(line[1])) continue;
            changes[count] = .{ .name = line[0], .value = try self.get(line[1], space) };
            count += 1;
        }
        const has_new_start = self.is_new or self.hasChanged(event_text.date) or self.hasChanged(event_text.time) or self.hasChanged(event_text.zone);
        if (has_new_start) {
            const zone = self.choices[event_text.zone].value;
            const form: icalendar.Form = if (is_whole_day) .date else switch (zone) {
                0 => .floating,
                1 => .utc,
                else => .zoned,
            };
            var value: [16]u8 = undefined;
            const at = minutes orelse 0;
            // The form shows no seconds. They stay with a time that isn't changed.
            const second = if (old != null and !is_whole_day and !self.hasChanged(event_text.time)) old.?.start.second else 0;
            const start: DateTime = .{ .year = date.year, .month = date.month, .day = date.day, .hour = @intCast(at / 60), .minute = @intCast(at % 60), .second = second, .form = form };
            changes[count] = .{
                .name = "DTSTART",
                .value = try space.print("{s}", .{icalendar.writeDateTime(start, &value)}),
                .is_text = false,
                .params = switch (form) {
                    .date => ";VALUE=DATE",
                    .zoned => try zoneParameter(old.?.zone.?.id, space),
                    .utc, .floating => "",
                },
            };
            count += 1;
        }
        if (has_new_start or self.hasChanged(event_text.length)) {
            // The end is a length from now on, so that a new start moves it along.
            changes[count] = .{ .name = "DTEND", .value = "" };
            var value: [32]u8 = undefined;
            changes[count + 1] = .{ .name = "DURATION", .value = if (length) |seconds| try space.print("{s}", .{icalendar.writeDuration(seconds, &value)}) else "", .is_text = false, .params = "" };
            count += 2;
        }
        return .{ .record = .{ .tnf = .media, .type = self.typeName(), .id = self.id(), .payload = try contentline.rewrite(self.payload(), "VEVENT", changes[0..count], &space.payload) } };
    }

    fn format(self: *const Draft) ndef.Tnf {
        const value = self.choices[custom_fields.format].value;
        return if (value < formats.len) formats[value] else self.tnf;
    }

    fn encodeCustom(self: *const Draft, space: *Space) error{NoSpace}!Result {
        const tnf = self.format();
        const type_name = try self.getTrimmed(custom_fields.type_name, space);
        if (typeProblem(tnf, type_name)) |text| return wrong(custom_fields.type_name, text);
        const text = self.editors[custom_fields.payload].text();
        const bytes: []const u8 = if (self.choices[custom_fields.input].value == 0)
            editors.unescape(text, &space.payload) orelse return error.NoSpace
        else switch (parseHex(text, &space.payload)) {
            .bytes => |bytes| bytes,
            .problem => |problem| return wrong(custom_fields.payload, problem),
        };
        if (tnf == .empty and bytes.len > 0) return wrong(custom_fields.payload, "This format has no payload.");
        return .{ .record = .{ .tnf = tnf, .type = type_name, .id = if (tnf == .empty) "" else self.id(), .payload = bytes } };
    }

    /// The record that the fields make, or what is wrong with one of them. Without a change it is
    /// the record as it was read.
    pub fn encode(self: *const Draft, space: *Space) Result {
        space.used = 0;
        if (!self.is_new and !self.isChanged()) return .{ .record = .{ .tnf = self.tnf, .type = self.typeName(), .id = self.id(), .payload = self.payload() } };
        if (self.kind != .custom) for (self.fields(), 0..) |field, index| {
            if (field.options.len > 0) continue;
            const value = editors.unescape(self.editors[index].text(), &space.inner) orelse return wrong(index, too_long);
            if (!std.unicode.utf8ValidateSlice(value)) return wrong(index, "Some of these bytes aren't text.");
        };
        return switch (self.kind) {
            .text => self.encodeText(space),
            .link => self.encodeLink(space),
            .contact => self.encodeContact(space),
            .place => self.encodePlace(space),
            .event => self.encodeEvent(space),
            .custom => self.encodeCustom(space),
        } catch wrong(self.focus, too_long);
    }

    /// The help of the field that has the keys.
    pub fn help(self: *const Draft) []const u8 {
        if (self.kind != .custom) return self.fields()[self.focus].help;
        return switch (self.focus) {
            custom_fields.type_name => switch (self.format()) {
                .media => "Such as text/plain.",
                .external => "Such as example.org:thing.",
                .well_known => "Such as T for text or U for a link.",
                else => "As on the tag.",
            },
            custom_fields.payload => if (self.choices[custom_fields.input].value == 0) "\\n is a line break, \\x00 any byte." else "Two digits for each byte.",
            else => self.fields()[self.focus].help,
        };
    }

    /// The field with the letters, or nothing on a choice.
    pub fn editor(self: *const Draft) ?*const Editor {
        return if (self.fields()[self.focus].options.len > 0) null else &self.editors[self.focus];
    }

    /// Gives a field the keys. The input language goes along.
    pub fn moveTo(self: *Draft, index: usize) void {
        if (index == self.focus) return;
        const language = self.editors[self.focus].window.language();
        // A long field has several lines only while it has the keys.
        if (self.editor() != null) {
            self.editors[self.focus].window.wrap = false;
            self.editors[self.focus].leave();
        }
        self.focus = index;
        self.editors[index].window.input.language = language;
        if (self.editor() != null) {
            self.editors[index].window.wrap = self.fields()[index].is_long;
            self.editors[index].enter(language);
        }
    }

    /// Marks a field as wrong, and gives it the keys.
    pub fn reject(self: *Draft, index: usize) void {
        self.moveTo(index);
        self.invalid = index;
    }

    /// The payload typed in the other way, with the same bytes. Bytes that are wrong stay as typed.
    fn convertPayload(self: *Draft) bool {
        var bytes: [max_bytes]u8 = undefined;
        var text: [editors.capacity]u8 = undefined;
        const field = &self.editors[custom_fields.payload];
        const typed = if (self.choices[custom_fields.input].value == 1)
            printHex(editors.unescape(field.text(), &bytes) orelse return false, &text)
        else switch (parseHex(field.text(), &bytes)) {
            .bytes => |found| editors.escape(found, &text),
            .problem => return false,
        };
        field.setText(typed orelse return false);
        return true;
    }

    /// Gives a key to the field in use, then moves between the fields: the arrows always, and F and
    /// X where no letters are typed.
    pub fn handleKey(self: *Draft, event: kit.KeyEvent) kit.TextField.Outcome {
        const is_choice = self.editor() == null;
        if (is_choice) {
            const choice = &self.choices[self.focus];
            const before = choice.value;
            switch (choice.handleKey(event)) {
                .changed => {
                    // Digits that make no bytes have to be put right first.
                    if (self.kind == .custom and self.focus == custom_fields.input and !self.convertPayload()) {
                        choice.value = before;
                        self.reject(custom_fields.payload);
                        return .used;
                    }
                    self.invalid = null;
                    return .changed;
                },
                .used => return .used,
                .ignored => {},
            }
        } else switch (self.editors[self.focus].handleKey(event)) {
            .changed => {
                self.invalid = null;
                return .changed;
            },
            .used => return .used,
            .ignored => {},
        }
        const count = self.fields().len;
        if (!event.down or event.ctrl or event.alt or count < 2) return .ignored;
        const letter = if (is_choice and event.key == .character) event.key.character else 0;
        const to = if (event.is(.up) or letter == 'f') self.focus -| 1 else if (event.is(.down) or letter == 'x') @min(self.focus + 1, count - 1) else if (event.is(.tab)) (self.focus + 1) % count else return .ignored;
        self.moveTo(to);
        return .used;
    }
};

/// Characters on the line under the form.
const max_line = 37;

var test_draft: Draft = .{};
var test_space: Space = .{};
var test_buffer: content.Buffer = undefined;

/// It is already the next day in UTC.
const test_now: DateTime = .{ .year = 2026, .month = 12, .day = 2, .hour = 4 };
const test_today: kit.Date = .{ .year = 2026, .month = 12, .day = 1 };

fn begin(kind: Kind) void {
    test_draft.begin(kind, test_now, test_today, .{ 1, 2, 3, 4, 5, 6, 7, 8 });
}

/// The record of the draft, written into a message and read again.
fn encoded(out: []u8) !ndef.Record {
    const record = switch (test_draft.encode(&test_space)) {
        .record => |record| record,
        .problem => |problem| {
            std.debug.print("{s}\n", .{problem.text});
            return error.Refused;
        },
    };
    return (try ndef.parse(try ndef.write(&.{record}, out))).records[0];
}

fn expectProblem(field: usize) !void {
    const problem = test_draft.encode(&test_space).problem;
    try std.testing.expectEqual(field, problem.field);
    try std.testing.expect(problem.text.len <= max_line and problem.text[problem.text.len - 1] == '.');
}

fn expectSameRecord(want: ndef.Record, got: ndef.Record) !void {
    try std.testing.expectEqual(want.tnf, got.tnf);
    try std.testing.expectEqualStrings(want.type, got.type);
    try std.testing.expectEqualStrings(want.id, got.id);
    try std.testing.expectEqualStrings(want.payload, got.payload);
}

test "each kind is filled in, written and read back" {
    var out: [2048]u8 = undefined;
    begin(.text);
    test_draft.set(0, "Doors open at 6\nBring a friend");
    const text = content.fromRecord(try encoded(&out), &test_buffer).text;
    try std.testing.expectEqualStrings("Doors open at 6\nBring a friend", text.text);
    try std.testing.expectEqualStrings("en", text.language);

    begin(.link);
    try std.testing.expectEqualStrings("https://", test_draft.editors[0].text());
    test_draft.set(0, " https://example.org/guide ");
    try std.testing.expect((try encoded(&out)).isWellKnown("U"));
    test_draft.set(1, "Workshop guide");
    const link = content.fromRecord(try encoded(&out), &test_buffer).link;
    try std.testing.expectEqualStrings("https://example.org/guide", link.uri);
    try std.testing.expectEqualStrings("Workshop guide", link.title);

    begin(.contact);
    for ([_][]const u8{ "Alex Example", "+10000000000", "alex@example.org", "https://example.org", "Maker, club;Workshop", "Host", "Volunteer", "Ask; then\nsign in" }, 0..) |value, index| test_draft.set(index, value);
    const contact = content.fromRecord(try encoded(&out), &test_buffer).contact;
    try std.testing.expectEqualStrings("Alex Example", contact.name);
    try std.testing.expectEqualStrings("Example;Alex;;;", contact.parts);
    try std.testing.expectEqualStrings("Maker\\, club;Workshop", contact.organisation);
    try std.testing.expectEqualStrings("Ask\\; then\\nsign in", contact.note);

    begin(.place);
    for ([_][]const u8{ "48.2010", "-16.3695", "183", "10", "q=Main+hall" }, 0..) |value, index| test_draft.set(index, value);
    var uri: [128]u8 = undefined;
    try std.testing.expectEqualStrings("geo:48.2010,-16.3695,183;u=10?q=Main+hall", try ndef.expandUri((try encoded(&out)).payload, &uri));
    test_draft.set(2, "");
    test_draft.set(3, "");
    test_draft.set(4, "");
    try std.testing.expectEqualStrings("geo:48.2010,-16.3695", try ndef.expandUri((try encoded(&out)).payload, &uri));

    begin(.event);
    // The date is the local one, and the stamp is in UTC.
    try std.testing.expectEqualStrings("2026-12-01", test_draft.editors[event_fields.date].text());
    try std.testing.expect(std.mem.indexOf(u8, test_draft.payload(), "DTSTAMP:20261202T040000Z\r\n") != null);
    for ([_][]const u8{ "Open workshop", "2026-12-19", "18:30", "1 h 30 min" }, 0..) |value, index| test_draft.set(index, value);
    test_draft.set(event_fields.place, "Main hall, ground floor");
    var event = content.fromRecord(try encoded(&out), &test_buffer).event;
    try std.testing.expectEqual(DateTime{ .year = 2026, .month = 12, .day = 19, .hour = 18, .minute = 30, .form = .floating }, event.start);
    try std.testing.expectEqual(5400, event.duration_seconds.?);
    try std.testing.expectEqualStrings("0102030405060708", event.uid);
    try std.testing.expectEqualStrings("Main hall\\, ground floor", event.location);
    test_draft.choices[event_fields.zone].value = 1;
    event = content.fromRecord(try encoded(&out), &test_buffer).event;
    try std.testing.expectEqual(.utc, event.start.form);
    test_draft.set(event_fields.time, "");
    test_draft.set(event_fields.length, "2 days");
    event = content.fromRecord(try encoded(&out), &test_buffer).event;
    try std.testing.expectEqual(.date, event.start.form);
    try std.testing.expectEqual(2 * 86_400, event.duration_seconds.?);

    begin(.custom);
    for ([_]struct { usize, []const u8 }{ .{ 0, "application/octet-stream" }, .{ 1, "example.org:thing" }, .{ 2, "T" } }) |case| {
        test_draft.choices[custom_fields.format].value = case[0];
        test_draft.set(custom_fields.type_name, case[1]);
        test_draft.choices[custom_fields.input].value = 0;
        test_draft.set(custom_fields.payload, "a\x00\nb");
        try expectSameRecord(.{ .tnf = formats[case[0]], .type = case[1], .payload = "a\x00\nb" }, try encoded(&out));
        test_draft.choices[custom_fields.input].value = 1;
        test_draft.editors[custom_fields.payload].setText("00fF 7E");
        try expectSameRecord(.{ .tnf = formats[case[0]], .type = case[1], .payload = &.{ 0x00, 0xFF, 0x7E } }, try encoded(&out));
    }
}

test "what is wrong with a field is said, and which field it is" {
    for ([_]struct { Kind, []const []const u8, usize }{
        .{ .text, &.{""}, 0 },
        .{ .text, &.{"\xFF"}, 0 },
        .{ .link, &.{"https://"}, 0 },
        .{ .link, &.{"example.org"}, 0 },
        .{ .link, &.{"https:example.org"}, 0 },
        .{ .link, &.{"https://example.org/a b"}, 0 },
        .{ .link, &.{"tel:"}, 0 },
        .{ .contact, &.{ "", "+10000000000" }, 0 },
        .{ .contact, &.{ "Ada", "", "", "example.org" }, 3 },
        .{ .contact, &.{ "Ada", "", "", "https://example.org/a\\b" }, 3 },
        .{ .place, &.{ "91", "0" }, 0 },
        .{ .place, &.{ "0", "east" }, 1 },
        .{ .place, &.{ "0", "0", "high" }, 2 },
        .{ .place, &.{ "0", "0", "", "-1" }, 3 },
        .{ .place, &.{ "0", "0", "", "", "q=a b" }, 4 },
        .{ .event, &.{""}, 0 },
        .{ .event, &.{ "Fair", "2027-02-29" }, 1 },
        .{ .event, &.{ "Fair", "2027-1_2-28" }, 1 },
        .{ .event, &.{ "Fair", "+2027-12-28" }, 1 },
        .{ .event, &.{ "Fair", "2027-02-28", "25:00" }, 2 },
        .{ .event, &.{ "Fair", "2027-02-28", "9:+5" }, 2 },
        .{ .event, &.{ "Fair", "2027-02-28", "9:00", "long" }, 3 },
        .{ .event, &.{ "Fair", "2027-02-28", "", "90 min" }, 3 },
        .{ .custom, &.{ "", "text" }, 1 },
        .{ .custom, &.{ "", "text/plain and more" }, 1 },
    }) |case| {
        begin(case[0]);
        for (case[1], 0..) |value, index| if (test_draft.fields()[index].options.len == 0) test_draft.set(index, value);
        try expectProblem(case[2]);
    }
    begin(.custom);
    test_draft.set(custom_fields.type_name, "text/plain");
    test_draft.choices[custom_fields.input].value = 1;
    for ([_][]const u8{ "0", "0 1", "0G" }) |digits| {
        test_draft.editors[custom_fields.payload].setText(digits);
        try expectProblem(custom_fields.payload);
    }
    // Every help is a sentence that fits on its line.
    for (std.enums.values(Kind)) |kind| for (fieldsOf(kind)) |field| {
        try std.testing.expect(field.help.len <= max_line and (field.help.len == 0 or field.help[field.help.len - 1] == '.'));
    };
}

test "a record that isn't changed stays byte for byte, whatever it is" {
    var out: [1024]u8 = undefined;
    const card = "BEGIN:VCARD\nVERSION:4.0\nN:Example;Alex;;;\nTEL:+1\nTEL:+2\nX-A:b\nEND:VCARD";
    const calendar = "BEGIN:VCALENDAR\nBEGIN:VEVENT\nDTSTART:20261219T180005Z\nDTEND:20261219T193007Z\nRRULE:FREQ=DAILY\nEND:VEVENT\nEND:VCALENDAR\n";
    for ([_]struct { ndef.Record, Kind, usize }{
        .{ .{ .tnf = .well_known, .type = "T", .id = "a", .payload = "\x05en-GBHello" }, .text, 0 },
        .{ .{ .tnf = .well_known, .type = "U", .payload = "\x00https://example.org/" }, .link, 0 },
        .{ .{ .tnf = .well_known, .type = "U", .payload = "\x00geo:1,2;crs=wgs84;u=5;x-a=b?q=c" }, .place, 2 },
        .{ .{ .tnf = .media, .type = "text/x-vCard", .payload = card }, .contact, 2 },
        .{ .{ .tnf = .media, .type = "text/calendar", .payload = calendar }, .event, 1 },
        .{ .{ .tnf = .media, .type = "text/vcard", .payload = "broken" }, .custom, 0 },
        .{ .{ .tnf = .well_known, .type = "T", .payload = &.{ 0x82, 'e', 'n', 0, 'A' } }, .custom, 0 },
        .{ .{ .tnf = .absolute_uri, .type = "https://example.org/", .payload = "x" }, .custom, 0 },
        .{ .{ .tnf = .unknown, .payload = "\xFF\x00" }, .custom, 0 },
        .{ .{ .tnf = .empty }, .custom, 0 },
    }) |case| {
        test_draft.open(case[0]);
        try std.testing.expectEqual(case[1], test_draft.kind);
        try std.testing.expectEqual(case[2], test_draft.kept);
        try std.testing.expect(!test_draft.isChanged());
        try expectSameRecord(case[0], try encoded(&out));
    }
}

test "an edit changes its field, and keeps what the form doesn't show" {
    var out: [2048]u8 = undefined;
    // The tag's own way to write the language, its ID and case.
    test_draft.open(.{ .tnf = .well_known, .type = "T", .id = "a", .payload = "\x05en-GBHello" });
    test_draft.set(0, "Goodbye");
    try expectSameRecord(.{ .tnf = .well_known, .type = "T", .id = "a", .payload = "\x05en-GBGoodbye" }, try encoded(&out));

    test_draft.open(.{ .tnf = .media, .type = "text/x-vCard", .payload = "BEGIN:VCARD\nVERSION:4.0\nFN:Alex Example\nN:Example;Alex;;Dr;\nTEL;TYPE=cell:+1\nTEL:+2\nX-A:b\nEND:VCARD\n" });
    test_draft.set(contact_fields.phone, "+3");
    try std.testing.expectEqualStrings("BEGIN:VCARD\nVERSION:4.0\nFN:Alex Example\nN:Example;Alex;;Dr;\nTEL;TYPE=cell:+3\r\nTEL:+2\nX-A:b\nEND:VCARD\n", (try encoded(&out)).payload);
    test_draft.set(contact_fields.name, "Sam Sample");
    try std.testing.expect(std.mem.indexOf(u8, (try encoded(&out)).payload, "FN:Sam Sample\r\nN:Sample;Sam;;;\r\n") != null);

    test_draft.open(.{ .tnf = .well_known, .type = "U", .payload = "\x00geo:1,2;crs=wgs84;u=5;x-a=b?q=c" });
    test_draft.set(place_fields.latitude, "3.50");
    test_draft.set(place_fields.within, "7");
    var uri: [128]u8 = undefined;
    try std.testing.expectEqualStrings("geo:3.50,2;crs=wgs84;u=7;x-a=b?q=c", try ndef.expandUri((try encoded(&out)).payload, &uri));

    // The end moves with the start, the reminder and the rule stay.
    test_draft.open(.{ .tnf = .media, .type = "text/calendar", .payload = "BEGIN:VCALENDAR\nBEGIN:VEVENT\nSUMMARY:Talk\nDTSTART;TZID=Europe/Lisbon:20261219T180000\nDTEND;TZID=Europe/Lisbon:20261219T193000\nRRULE:FREQ=DAILY\nBEGIN:VALARM\nDURATION:PT5M\nEND:VALARM\nEND:VEVENT\nEND:VCALENDAR\n" });
    try std.testing.expectEqualStrings("90 min", test_draft.editors[event_fields.length].text());
    try std.testing.expectEqual(2, test_draft.kept);
    test_draft.set(event_fields.date, "2026-12-20");
    try std.testing.expectEqualStrings("BEGIN:VCALENDAR\nBEGIN:VEVENT\nSUMMARY:Talk\nDTSTART;TZID=Europe/Lisbon:20261220T180000\r\nRRULE:FREQ=DAILY\nBEGIN:VALARM\nDURATION:PT5M\nEND:VALARM\nDURATION:P0DT1H30M0S\r\nEND:VEVENT\nEND:VCALENDAR\n", (try encoded(&out)).payload);

    // A link with an action besides its title.
    var inner: [256]u8 = undefined;
    const poster = try ndef.write(&.{
        .{ .tnf = .well_known, .type = "T", .payload = "\x02enGuide" },
        .{ .tnf = .well_known, .type = "act", .payload = "\x00" },
        .{ .tnf = .well_known, .type = "U", .payload = "\x04example.org" },
    }, &inner);
    test_draft.open(.{ .tnf = .well_known, .type = "Sp", .payload = poster });
    try std.testing.expectEqual(1, test_draft.kept);
    test_draft.set(link_fields.address, "https://example.org/new");
    test_draft.set(link_fields.title, "");
    const parts = try ndef.parse((try encoded(&out)).payload);
    try std.testing.expectEqual(2, parts.count);
    try std.testing.expectEqualStrings("act", parts.records[0].type);
    try std.testing.expectEqualStrings("\x04example.org/new", parts.records[1].payload);
}

/// Opens a smart poster with these records in it, and gives the parts of the one that comes out.
fn changedPoster(records: []const ndef.Record, title: []const u8, out: []u8) !ndef.Message {
    var inner: [256]u8 = undefined;
    test_draft.open(.{ .tnf = .well_known, .type = "Sp", .payload = try ndef.write(records, &inner) });
    test_draft.set(link_fields.title, title);
    return ndef.parse((try encoded(out)).payload);
}

test "of several titles of a link only the one in the form changes" {
    var out: [512]u8 = undefined;
    // The English title is in UTF-16, which the form can't show. The French one shows.
    const records = [_]ndef.Record{
        .{ .tnf = .well_known, .type = "U", .payload = "\x04example.org" },
        .{ .tnf = .well_known, .type = "T", .id = "a", .payload = "\x82en\xFE\xFF\x00H\x00i" },
        .{ .tnf = .well_known, .type = "T", .id = "b", .payload = "\x02frSalut" },
        .{ .tnf = .well_known, .type = "T", .id = "c", .payload = "\x02deHallo" },
    };
    var parts = try changedPoster(&records, "Salut!", &out);
    try std.testing.expectEqual(2, test_draft.kept);
    try std.testing.expectEqual(4, parts.count);
    for ([_]usize{ 0, 1, 3 }) |index| try expectSameRecord(records[index], parts.records[index]);
    try expectSameRecord(.{ .tnf = .well_known, .type = "T", .id = "b", .payload = "\x02frSalut!" }, parts.records[2]);
    // Taken out, the others stay in their order.
    parts = try changedPoster(&records, "", &out);
    try std.testing.expectEqual(3, parts.count);
    for ([_]usize{ 0, 1, 3 }, 0..) |index, at| try expectSameRecord(records[index], parts.records[at]);
    // A new title can't take the language of one that the form doesn't show.
    _ = try changedPoster(records[0..2], "", &out);
    test_draft.set(link_fields.title, "Hello");
    try expectProblem(link_fields.title);
    parts = try changedPoster(records[0..2], "\u{4f60}\u{597d}", &out);
    try expectSameRecord(records[1], parts.records[1]);
    try std.testing.expectEqualStrings("zh", ndef.textLanguage(parts.records[2].payload));
}

test "a phone number that is a URI stays one, and a web address has no escapes" {
    var out: [2048]u8 = undefined;
    test_draft.open(.{ .tnf = .media, .type = "text/vcard", .payload = "BEGIN:VCARD\r\nVERSION:4.0\r\nFN:Ada\r\nTEL;VALUE=uri;TYPE=work:tel:+1-555-555-5555;ext=11\r\nEND:VCARD\r\n" });
    test_draft.set(contact_fields.phone, "tel:+1-555-555-5555;ext=12");
    test_draft.set(contact_fields.web, "https://example.org/a,b;c");
    test_draft.set(contact_fields.note, "a, b");
    try std.testing.expectEqualStrings("BEGIN:VCARD\r\nVERSION:4.0\r\nFN:Ada\r\nTEL;VALUE=uri;TYPE=work:tel:+1-555-555-5555;ext=12\r\nURL:https://example.org/a,b;c\r\nNOTE:a\\, b\r\nEND:VCARD\r\n", (try encoded(&out)).payload);
    // Without its scheme it would be no URI.
    test_draft.set(contact_fields.phone, "+1-555-555-5555");
    try expectProblem(contact_fields.phone);

    // A semicolon in the name of a group looks like one between units.
    test_draft.open(.{ .tnf = .media, .type = "text/vcard", .payload = "BEGIN:VCARD\r\nVERSION:4.0\r\nFN:Ada\r\nORG:Bits\\; Bolts;Hall\r\nEND:VCARD\r\n" });
    test_draft.set(contact_fields.group, "Bits; Bolts;Yard");
    try expectProblem(contact_fields.group);
}

test "a long name has its parts too, and each line is folded once" {
    var out: [2048]u8 = undefined;
    begin(.contact);
    const name = "North Entrance Community Electronics and Computer Engineering Workshop Group";
    test_draft.set(contact_fields.name, name);
    const record = try encoded(&out);
    var lines = std.mem.splitSequence(u8, record.payload, "\r\n");
    while (lines.next()) |line| try std.testing.expect(line.len <= 75);
    const contact = content.fromRecord(record, &test_buffer).contact;
    try std.testing.expectEqualStrings(name, contact.name);
    try std.testing.expectEqualStrings("Group;North Entrance Community Electronics and Computer Engineering Workshop;;;", contact.parts);
}

test "the seconds of an event stay until its time is changed" {
    var out: [2048]u8 = undefined;
    const old: ndef.Record = .{ .tnf = .media, .type = "text/calendar", .payload = "BEGIN:VCALENDAR\r\nBEGIN:VEVENT\r\nSUMMARY:Talk\r\nDTSTART:20261219T183045Z\r\nDTEND:20261219T193050Z\r\nEND:VEVENT\r\nEND:VCALENDAR\r\n" };
    for ([_]struct { []const u8, []const u8, u8 }{ .{ "2026-12-20", "18:30", 45 }, .{ "2026-12-20", "18:31", 0 } }) |case| {
        test_draft.open(old);
        test_draft.set(event_fields.date, case[0]);
        test_draft.set(event_fields.time, case[1]);
        const event = content.fromRecord(try encoded(&out), &test_buffer).event;
        try std.testing.expectEqual(20, event.start.day);
        try std.testing.expectEqual(case[2], event.start.second);
        try std.testing.expectEqual(3605, event.duration_seconds.?);
    }
}

test "an event of any length opens in the form and keeps it, to the second" {
    var out: [2048]u8 = undefined;
    const lengths = [_]struct { i64, []const u8, []const u8 }{
        .{ 0, "", "183000" },
        .{ 30, "30 s", "183030" },
        .{ 60, "1 min", "183100" },
        .{ 90, "1 min 30 s", "183130" },
        .{ 3599, "59 min 59 s", "192959" },
        .{ 3600, "60 min", "193000" },
        .{ 3603, "60 min 3 s", "193003" },
        .{ 7201, "2 h 1 s", "203001" },
    };
    for (lengths) |case| for ([_]bool{ false, true }) |has_end| {
        const seconds, const shown, const end = case;
        errdefer std.debug.print("{d} s, end: {}\n", .{ seconds, has_end });
        var length_buffer: [40]u8 = undefined;
        const length = if (has_end) try std.fmt.bufPrint(&length_buffer, "DTEND:20261219T{s}Z", .{end}) else try std.fmt.bufPrint(&length_buffer, "DURATION:PT{d}S", .{seconds});
        var payload: [300]u8 = undefined;
        const old: ndef.Record = .{ .tnf = .media, .type = "text/calendar", .payload = try std.fmt.bufPrint(&payload, "BEGIN:VCALENDAR\r\nBEGIN:VEVENT\r\nSUMMARY:Talk\r\nDTSTART:20261219T183000Z\r\n{s}\r\nEND:VEVENT\r\nEND:VCALENDAR\r\n", .{length}) };
        // Only the title changes, and nothing is wrong with the rest.
        test_draft.open(old);
        try std.testing.expectEqualStrings(shown, test_draft.editors[event_fields.length].text());
        test_draft.set(event_fields.title, "Long Talk");
        const event = content.fromRecord(try encoded(&out), &test_buffer).event;
        try std.testing.expectEqualStrings("Long Talk", event.summary);
        try std.testing.expectEqual(seconds, event.duration_seconds orelse 0);
        // What the form shows it also takes, when it is typed.
        if (seconds > 0) try std.testing.expectEqual(seconds, parseLength(shown).?);
    };
    // A new length counts, and a wrong one is refused.
    test_draft.set(event_fields.length, "45 s");
    try std.testing.expectEqual(45, content.fromRecord(try encoded(&out), &test_buffer).event.duration_seconds.?);
    test_draft.set(event_fields.length, "0 min");
    try std.testing.expect(std.meta.isError(encoded(&out)));
}

fn press(key: @FieldType(kit.KeyEvent, "key")) kit.TextField.Outcome {
    const outcome = test_draft.handleKey(.{ .key = key, .down = true });
    _ = test_draft.handleKey(.{ .key = key, .down = false });
    return outcome;
}

test "the payload changes between text and digits, and the keys move between the fields" {
    begin(.custom);
    try std.testing.expectEqual(.changed, press(.{ .character = 'c' }));
    try std.testing.expectEqual(1, test_draft.choices[custom_fields.format].value);
    try std.testing.expectEqual(.used, press(.{ .character = 'x' }));
    for ("example.org:x") |letter| try std.testing.expectEqual(.changed, press(.{ .character = letter }));
    // Letters type here, so only the arrows move.
    _ = press(.{ .named = .down });
    try std.testing.expectEqual(custom_fields.input, test_draft.focus);
    _ = press(.{ .named = .down });
    for ("a\\n") |letter| _ = press(.{ .character = letter });
    // In the text the first press goes to its start.
    for (0..2) |_| _ = press(.{ .named = .up });
    try std.testing.expectEqual(.changed, press(.{ .character = 'c' }));
    try std.testing.expectEqualStrings("61 0A", test_draft.editors[custom_fields.payload].text());
    try std.testing.expectEqual(.changed, press(.{ .character = 'c' }));
    try std.testing.expectEqualStrings("a\\n", test_draft.editors[custom_fields.payload].text());
    // Half a byte has no text, so the field shows what is wrong.
    _ = press(.{ .character = 'c' });
    test_draft.editors[custom_fields.payload].setText("6");
    try std.testing.expectEqual(.used, press(.{ .character = 'c' }));
    try std.testing.expectEqual(custom_fields.payload, test_draft.invalid.?);
    try std.testing.expectEqual(custom_fields.payload, test_draft.focus);
    try std.testing.expectEqual(.used, press(.{ .named = .tab }));
    try std.testing.expectEqual(0, test_draft.focus);
}

test "random records open, change and close without a crash" {
    var prng: std.Random.DefaultPrng = .init(0xD4AF7);
    const random = prng.random();
    const types = [_]struct { ndef.Tnf, []const u8, []const u8 }{
        .{ .well_known, "T", "\x02enHello" },
        .{ .well_known, "U", "\x00geo:1,2,3;u=4?q=5" },
        .{ .well_known, "U", "\x04example.org" },
        .{ .media, "text/vcard", "BEGIN:VCARD\nFN:Alex\nORG:a;b\nTEL:+1\nEND:VCARD" },
        .{ .media, "text/calendar", "BEGIN:VEVENT\nDTSTART;TZID=a:20261219T180000\nDURATION:PT1H\nEND:VEVENT\n" },
        .{ .external, "example.org:thing", "\x01\x02" },
    };
    var out: [8000]u8 = undefined;
    for (0..6000) |_| {
        const kind = types[random.uintLessThan(usize, types.len)];
        var payload: [128]u8 = undefined;
        @memcpy(payload[0..kind[2].len], kind[2]);
        for (0..random.uintAtMost(usize, 3)) |_| payload[random.uintLessThan(usize, kind[2].len)] = random.int(u8);
        test_draft.open(.{ .tnf = kind[0], .type = kind[1], .payload = payload[0..kind[2].len] });
        for (0..random.uintAtMost(usize, 12)) |_| _ = press(switch (random.uintLessThan(u8, 5)) {
            0 => .{ .named = .down },
            1 => .{ .named = .backspace },
            2 => .{ .named = .tab },
            else => .{ .character = random.intRangeAtMost(u8, ' ', '~') },
        });
        switch (test_draft.encode(&test_space)) {
            .record => |record| _ = try ndef.parse(try ndef.write(&.{record}, &out)),
            .problem => |problem| {
                test_draft.reject(problem.field);
                try std.testing.expectEqual(problem.field, test_draft.focus);
            },
        }
    }
}
