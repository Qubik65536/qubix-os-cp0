//! The NFC screens. Read shows what a tapped tag holds, Tab its tag information. N makes a new
//! message, and E edits what was read. S shares either: by writing it to a tag, checked by reading
//! it back, or as a temporary card that a phone reads once, for at most 30 seconds. A tag that
//! holds something is overwritten only after a question about just that. A music card shows its
//! album. Enter on a web link asks, with its whole address, before it opens it in the browser.
//! The source tag's ID is shown, but never written or shared.

const std = @import("std");
const kit = @import("kit");
const ndef = @import("ndef.zig");
const type2 = @import("type2.zig");
const content = @import("content.zig");
const contentline = @import("contentline.zig");
const vcard = @import("vcard.zig");
const icalendar = @import("icalendar.zig");
const drafts = @import("draft.zig");
const music = @import("music.zig");
const readers = @import("reader.zig");

/// For the pictures of the documents, which tap a sample tag.
pub const Simulator = readers.Simulator;

const Reader = readers.Reader;

/// How long a temporary card lasts.
pub const card_ms = 30_000;
/// Pages written each tick, so that a write takes a moment and can be cut short.
const pages_per_tick = 4;
/// Cells on one line between the margins.
const line_chars = 37;
/// The most a message has, in bytes: what the largest tag holds. A card takes as much.
const max_message = type2.max_message;
/// Fields of a form in view at once.
const form_rows = 3;
/// What opens a web link: xdg-open hands it to the browser. QUBIX_OPENER names another
/// program, such as a stand-in for the tests.
pub const default_opener = "xdg-open";
/// The longest address the question shows whole, in five lines of the dialog. A longer one
/// isn't opened, as it couldn't be checked first.
const max_address = 150;
/// How much the question before an overwrite shows of the tag, in bytes.
const max_summary = 48;
/// How long the browser has to take the link. The screen counts it in ticks, so that a test's
/// clock decides it; the job has the same limit in real time.
const open_timeout_ms = 10_000;
/// How long a line about an opened link shows.
const notice_ms = 3000;
/// Why a tag may not be readable when nothing more is known of it.
const no_content = "It may not hold NDEF, or it moved away too soon.";

/// The example of the system's tour that this app reports done; see kit/example.zig.
const example_name = "nfc-share";

pub const View = enum { read, info, music, share, write, tap, kinds, compose };
pub const Method = enum { write, tap };
pub const Found = enum { nothing, unreadable, tag };

pub const Step = enum { waiting, same, read_only, reserved, partial, too_small, unreadable, confirm, overwrite, writing, done, failed, removed, unknown };

/// The line at the bottom of Share, after a method has ended.
pub const Note = enum { choose, no_reader, written, write_cancelled, write_unfinished, write_unknown, write_failed, card_read, card_unconfirmed, card_timeout, card_cancelled, card_failed };

const months = [_][]const u8{ "Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec" };

fn isCharacter(event: kit.KeyEvent, character: u8) bool {
    return event.key == .character and event.key.character == character;
}

/// The bytes at the start of a text that fit in a width in cells. A Chinese character takes two
/// cells, and none is cut in half.
fn fitting(text: []const u8, width: usize) usize {
    var at: usize = 0;
    var used: usize = 0;
    while (at < text.len) {
        const decoded = kit.utf8.decode(text, at);
        used += kit.cellsOf(decoded.code);
        if (used > width) break;
        at += decoded.length;
    }
    return at;
}

/// Lines of fields to show, with their text kept in a buffer of their own.
const Lines = struct {
    const Line = struct { label: []const u8, value: []const u8 };

    items: [32]Line = undefined,
    count: usize = 0,
    scratch: [3072]u8 = undefined,
    used: usize = 0,

    fn keep(self: *Lines, text: []const u8) []const u8 {
        const length = @min(text.len, self.scratch.len - self.used);
        @memcpy(self.scratch[self.used..][0..length], text[0..length]);
        self.used += length;
        return self.scratch[self.used - length .. self.used];
    }

    fn print(self: *Lines, comptime format: []const u8, arguments: anytype) []const u8 {
        const written = std.fmt.bufPrint(self.scratch[self.used..], format, arguments) catch return "";
        self.used += written.len;
        return written;
    }

    fn add(self: *Lines, label: []const u8, value: []const u8) void {
        if (self.count == self.items.len) return;
        self.items[self.count] = .{ .label = label, .value = value };
        self.count += 1;
    }

    /// Text in lines that fit, broken between words where it can.
    fn wrap(self: *Lines, label: []const u8, text: []const u8, width: usize) void {
        var rest = std.mem.trim(u8, text, " ");
        var first = true;
        while (rest.len > 0) : (first = false) {
            var length = fitting(rest, width);
            if (std.mem.indexOfScalar(u8, rest[0..length], '\n')) |newline| {
                length = newline;
            } else if (length < rest.len) {
                if (std.mem.lastIndexOfScalar(u8, rest[0..length], ' ')) |space| if (space > 0) {
                    length = space;
                };
            }
            self.add(if (first) label else "", rest[0..length]);
            rest = std.mem.trimStart(u8, rest[length..], " \n");
        }
    }

    /// A label and its value on one line, or the value on the lines below when it is long.
    fn field(self: *Lines, label: []const u8, value: []const u8) void {
        if (value.len == 0) return;
        const is_short = fitting(value, line_chars - @min(line_chars, label.len + 2)) == value.len;
        if (is_short and std.mem.indexOfScalar(u8, value, '\n') == null) return self.add(label, value);
        self.add(label, "");
        self.wrap("", value, line_chars - 2);
    }

    /// An escaped vCard or iCalendar value, shown as text.
    fn escaped(self: *Lines, label: []const u8, value: []const u8) void {
        var buffer: [512]u8 = undefined;
        self.field(label, self.keep(contentline.unescape(value, &buffer)));
    }
};

/// What is wrong with a record or a message, in plain words.
fn problemText(problem: anyerror) []const u8 {
    return switch (problem) {
        error.Truncated, error.Unfinished => "Cut Short",
        error.Utf16, error.NotUtf8 => "Not UTF-8 Text",
        error.NoSpace, error.TooLong, error.TooManyRecords => "Too Large to Show",
        error.BadNumber, error.OutOfRange, error.UnsupportedCrs => "Not a Place on the Map",
        error.BadDate, error.BadDuration => "Unreadable Date",
        error.NoUri => "No Address in It",
        else => "Not in Its Format",
    };
}

/// An ID has 10 bytes at most, and each takes up to three characters.
fn writeUid(uid: []const u8, buffer: *[30]u8) []const u8 {
    var writer: std.Io.Writer = .fixed(buffer);
    for (uid, 0..) |byte, index| writer.print("{s}{X:0>2}", .{ if (index == 0) "" else " ", byte }) catch unreachable;
    return writer.buffered();
}

/// What a tag is that can't be read. Only one of type 2 may work at the next try.
fn aboutUnread(kind: readers.Kind) []const u8 {
    return switch (kind) {
        .type2 => no_content,
        .classic_mini => "It is a MIFARE Classic Mini card, which NFC can't read.",
        .classic_1k => "It is a MIFARE Classic 1K card, which NFC can't read.",
        .classic_4k => "It is a MIFARE Classic 4K card, which NFC can't read.",
        .iso14443_4 => "It is a smart card, such as a bank card, or a phone.",
        .felica => "It is a FeliCa card, such as a travel card, or a phone.",
        .other => "It is an NFC-A card of another kind.",
    };
}

fn writeLength(seconds: i64, lines: *Lines) []const u8 {
    var text: [40]u8 = undefined;
    return lines.keep(icalendar.printLength(seconds, &text));
}

fn eventLines(event: icalendar.Event, lines: *Lines) void {
    lines.escaped("Event", event.summary);
    const start = event.start;
    const date = lines.print("{d} {s} {d}", .{ start.day, months[start.month - 1], start.year });
    switch (start.form) {
        .date => lines.field("When", date),
        .utc => lines.field("When", lines.print("{s}  {d:0>2}:{d:0>2} UTC", .{ date, start.hour, start.minute })),
        .floating, .zoned => lines.field("When", lines.print("{s}  {d:0>2}:{d:0>2}", .{ date, start.hour, start.minute })),
    }
    if (start.form == .floating) lines.field("Zone", "Local Time");
    if (event.zone) |zone| {
        if (zone.offset_minutes) |offset| {
            const value: u32 = @abs(offset);
            lines.field("Zone", lines.print("{s} {s}{d:0>2}:{d:0>2}", .{ zone.id, if (offset < 0) "-" else "+", value / 60, value % 60 }));
        } else lines.field("Zone", zone.id);
    }
    if (event.duration_seconds) |seconds| lines.field("Length", writeLength(seconds, lines));
    lines.escaped("Place", event.location);
    lines.escaped("Note", event.description);
}

fn linkLines(link: content.Link, lines: *Lines) void {
    // The kind of link is in the top line, so the fields are the whole destination.
    const colon = std.mem.indexOfScalar(u8, link.uri, ':') orelse 0;
    lines.field("Page", link.title);
    const rest = link.uri[@min(colon + 1, link.uri.len)..];
    if (std.mem.startsWith(u8, rest, "//")) {
        const address = rest[2..];
        const slash = std.mem.indexOfScalar(u8, address, '/') orelse address.len;
        lines.field("Host", address[0..slash]);
        lines.field("Path", if (slash < address.len) address[slash..] else "/");
    } else lines.field("Address", rest);
}

/// The fields of a message, for Read.
fn messageLines(shown: content.Content, lines: *Lines) void {
    switch (shown) {
        .text => |text| {
            lines.wrap("", text.text, line_chars);
        },
        .link => |link| linkLines(link, lines),
        .contact => |contact| {
            var name: [256]u8 = undefined;
            lines.field("Name", lines.keep(vcard.displayName(contact, &name)));
            var organisation: [256]u8 = undefined;
            const group = lines.keep(contentline.unescape(contact.organisation, &organisation));
            // ORG separates the organisation and its units with semicolons.
            lines.field("Group", std.mem.trimEnd(u8, group, ";"));
            lines.escaped("Title", contact.title);
            lines.escaped("Role", contact.role);
            lines.escaped("Phone", contact.phone);
            lines.escaped("Email", contact.email);
            lines.escaped("Web", contact.url);
            lines.escaped("Note", contact.note);
        },
        .pin => |pin| {
            lines.field("Latitude", pin.latitude_text);
            lines.field("Longitude", pin.longitude_text);
            if (pin.altitude_text.len > 0) lines.field("Altitude", lines.print("{s} m", .{pin.altitude_text}));
            if (pin.uncertainty) |metres| lines.field("Within", lines.print("{d:.0} m", .{metres}));
        },
        .event => |event| eventLines(event, lines),
        .other => |other| {
            lines.field("Format", @tagName(other.record.tnf));
            var printable: [64]u8 = undefined;
            for (other.record.type[0..@min(other.record.type.len, printable.len)], 0..) |byte, index| {
                printable[index] = if (std.ascii.isPrint(byte)) byte else '?';
            }
            lines.field("Type", lines.keep(printable[0..@min(other.record.type.len, printable.len)]));
            lines.field("Size", lines.print("{d} bytes", .{other.record.payload.len}));
            if (other.problem) |problem| lines.field("Problem", problemText(problem));
        },
    }
}

/// Whether NFC can write to a tag, in a word.
fn accessOf(layout: type2.Layout) []const u8 {
    return if (layout.read_only) "Read Only" else if (layout.is_reserved or layout.is_partial) "Not Writable" else "Writable";
}

/// A short summary of a message for the top line of Share.
fn summary(shown: content.Content, buffer: []u8) []const u8 {
    return switch (shown) {
        .text => |text| text.text,
        .link => |link| link.uri,
        .contact => |contact| vcard.displayName(contact, buffer),
        .pin => |pin| std.fmt.bufPrint(buffer, "{s}, {s}", .{ pin.latitude_text, pin.longitude_text }) catch "",
        .event => |event| contentline.unescape(event.summary, buffer),
        .other => |other| other.record.type,
    };
}

/// What a tag holds, for the question before it is overwritten: a link "https://example.org".
fn writeContents(shown: content.Content, writer: *std.Io.Writer) !void {
    var buffer: [256]u8 = undefined;
    const text = summary(shown, &buffer);
    try writer.writeAll(switch (shown) {
        .text => "a text",
        .link => "a link",
        .contact => "a contact",
        .pin => "a place",
        .event => "an event",
        .other => "a record",
    });
    if (text.len == 0) return;
    try writer.writeAll(" \"");
    const short = kit.utf8.cut(text, max_summary);
    for (short) |byte| try writer.writeByte(if (byte < ' ' or byte == 0x7F) ' ' else byte);
    try writer.writeAll(if (short.len < text.len) "...\"" else "\"");
}

/// The width inside the content box, less the margins of a line.
const line_width = kit.width - 2 * (kit.ui.screen_padding.left + kit.ui.Space.small.pixels());

/// A label on the left and its value on the right. A value too long for the line ends in "...".
fn field(ui: *kit.Ui, label: []const u8, value: []const u8, value_role: kit.Role) *kit.ui.Element {
    const kept = ui.keepBytes(value);
    const row = ui.row().gap(.large).paddingX(.small).child(ui.text(ui.keepBytes(label)));
    if (kit.mono.measure(label) + kit.ui.Space.large.pixels() + kit.mono.measure(kept) <= line_width) {
        return row.children(.{ ui.spacer(), ui.text(kept).color(value_role) });
    }
    return row.child(ui.text(kept).grow().ellipsis().color(value_role));
}

/// A line of text with the margins of the screen's lines.
fn line(ui: *kit.Ui, text: []const u8, role: kit.Role) *kit.ui.Element {
    return ui.text(ui.keepBytes(text)).ellipsis().paddingX(.small).color(role);
}

/// What is above a line in the main colour, as the line under a header.
fn divided(ui: *kit.Ui, header: *kit.ui.Element) *kit.ui.Element {
    return ui.column().paddingBottom(.small).borderBottom(.main).child(header);
}

/// The note at the bottom of a screen, with the room above it.
fn footer(ui: *kit.Ui, text: []const u8, role: kit.Role) *kit.ui.Element {
    return ui.column().grow().justify(.end).child(line(ui, text, role));
}

/// Bars in the place of an album's cover, muted when the album is missing.
const Art = struct { missing: bool };

fn drawArt(art: Art, canvas: *kit.Canvas, rect: kit.Rect, theme: *const kit.Theme) void {
    canvas.fill(rect, theme.tile);
    const heights = [_]i32{ 21, 39, 52, 31, 47, 26, 14 };
    for (heights, 0..) |height, index| {
        const x = rect.x + 7 + @as(i32, @intCast(index)) * 9;
        const color = if (art.missing) theme.wallpaper else if (index % 2 == 0) theme.highlight else theme.icon;
        canvas.fill(.{ .x = x, .y = rect.y + @divTrunc(rect.h - height, 2), .w = 6, .h = height }, color);
    }
}

/// Why there is no reader: what is missing, what to do, and last a detail for who wants to look further.
pub const Problem = struct {
    title: []const u8 = "There is no NFC reader.",
    advice: []const u8 = "Turn the device off, then put on the CC1101 Cap (Cap-CC1101).",
    detail: []const u8 = "",
};

/// What opening the cap's chip gave: a reader, or why there is none.
pub const Opened = union(enum) { reader: Reader, problem: Problem };

pub const Nfc = struct {
    io: std.Io,
    reader: Reader = .none,
    /// Asks for the user's password when sudo wants it before it sets up the cap.
    password: kit.Password = .{},
    /// Opens the cap again once the password was given. The first call starts it, and the others
    /// give null until it is open or can't be.
    open_cap: ?*const fn (io: std.Io, is_first: bool) ?Opened = null,
    is_opening: bool = false,
    problem_buffer: [160]u8 = undefined,
    /// Why there is no reader, for the screen.
    problem: Problem = .{},
    /// The music library's folder.
    library: []const u8 = "",
    /// Where the user is, for the date of a new event.
    zone: kit.time.Zone = .utc,
    view_kind: View = .read,
    /// Where Share and the tag information return to.
    back_to: View = .read,
    found: Found = .nothing,
    /// The tag that was tried last, when it has an ID beside its memory.
    unread: ?readers.Tag = null,
    memory: [type2.max_bytes]u8 = undefined,
    memory_len: usize = 0,
    /// The message of that tag, in one piece.
    source: [type2.max_bytes]u8 = undefined,
    source_len: usize = 0,
    card: ?music.Card = null,
    scroll: usize = 0,
    /// The record of the message that shows.
    record: usize = 0,
    /// Share takes the whole message, not only the record that shows.
    takes_all: bool = false,
    method: Method = .write,
    note: Note = .choose,
    /// The message to share. It never holds the source tag's ID.
    share: [type2.max_bytes]u8 = undefined,
    share_len: usize = 0,
    step: Step = .waiting,
    /// The destination tag as it was before writing, to check it and to undo a cancelled write.
    target: [type2.max_bytes]u8 = undefined,
    target_len: usize = 0,
    plan: type2.Plan = .{},
    /// Pages of the plan that the tag has for certain.
    written: usize = 0,
    /// The page after those was sent without an answer. The tag may have it.
    is_unanswered: bool = false,
    card_left_ms: u32 = 0,
    /// The tag holds what a write that was cut off left there, and nothing else.
    is_rest: bool = false,
    /// Counts the tags that were checked, to tell the one a question was about.
    checks: u32 = 0,
    /// The phone left before it had the whole message.
    left_early: bool = false,
    /// The kinds that New offers.
    kind_list: kit.ListState = .{ .rows = kit.ui.rowsThatFit(kit.ui.roomLeft(&.{14}), kit.ui.compact_height) },
    /// Share was asked for with nothing to share, so New says that first.
    has_nothing: bool = false,
    /// The record being written or edited.
    draft: drafts.Draft = .{},
    /// Why the draft can't be shared.
    draft_problem: union(enum) { none, field: []const u8, size: usize } = .none,
    /// The message of the tag with the edits, while there are any. The tag's own stays in `memory`.
    edited: [max_message]u8 = undefined,
    edited_len: ?usize = null,
    /// The records of the edited message with a change that no tag and no phone has yet.
    unsent: [ndef.max_records]bool = @splat(false),
    /// Which of them have an edit at all: they aren't what the tag had.
    edited_records: [ndef.max_records]bool = @splat(false),
    /// The new record that was typed went to a tag or a phone, so leaving it loses nothing.
    is_draft_sent: bool = false,
    /// The question before typed work is dropped.
    asking_drop: bool = false,
    /// The program that opens web links.
    opener: []const u8 = default_opener,
    /// The web link that the question asks to open, whole.
    address: [max_address]u8 = undefined,
    address_len: usize = 0,
    asking_open: bool = false,
    /// The question before the link opens, while asking. Cancel starts selected, so a stray
    /// Enter opens nothing.
    question: kit.Confirmation = undefined,
    /// The question's text, with the whole address or what a tag holds: the question shows it from
    /// here.
    question_text: [max_address + 48]u8 = undefined,
    /// The opener while it hands the link on.
    opening: ?kit.Job = null,
    opening_output: [256]u8 = undefined,
    opening_left_ms: u32 = 0,
    /// What happened to the last link, over the top for a few seconds.
    notice: [64]u8 = undefined,
    notice_len: usize = 0,
    notice_left_ms: u32 = 0,
    /// Another app has the screen, and the field is off.
    is_away: bool = false,
    /// NFC came back, and no tag has arrived or left since.
    is_returning: bool = false,
    /// Why the field didn't come back on. Every look at the reader tries again.
    field_problem: ?[]const u8 = null,
    /// The result of the tour's example was seen, for the tests.
    example_reached: bool = false,

    fn layout(self: *const Nfc) ?type2.Layout {
        if (self.found != .tag) return null;
        return type2.read(self.memory[0..self.memory_len]) catch null;
    }

    /// The message of the tag as it was read, or nothing.
    fn tagMessage(self: *const Nfc) []const u8 {
        return if (self.found == .tag) self.source[0..self.source_len] else "";
    }

    /// The message that shows: that of the tag, with the edits.
    fn message(self: *const Nfc) []const u8 {
        return if (self.edited_len) |length| self.edited[0..length] else self.tagMessage();
    }

    /// How many records the message has, or none for one that can't be read.
    fn recordCount(self: *const Nfc) usize {
        return (ndef.parse(self.message()) catch return 0).count;
    }

    /// What the chosen record of the tag shows, or nothing without a message that can be read.
    fn shownContent(self: *const Nfc, buffer: *content.Buffer) ?content.Content {
        const parsed = ndef.parse(self.message()) catch return null;
        return content.fromRecord(parsed.records[@min(self.record, parsed.count - 1)], buffer);
    }

    fn shareMessage(self: *const Nfc) []const u8 {
        return self.share[0..self.share_len];
    }

    /// Whether an edit would be lost with the edited message.
    fn hasUnsent(self: *const Nfc) bool {
        return self.edited_len != null and std.mem.indexOfScalar(bool, &self.unsent, true) != null;
    }

    /// Whether the record that shows is edited. Another one can be, too.
    fn isRecordEdited(self: *const Nfc) bool {
        return self.edited_len != null and self.edited_records[self.record];
    }

    /// Whether a record of this message is still the one that the tag has in its place.
    fn isAsOnTag(self: *const Nfc, bytes: []const u8, index: usize) bool {
        const new = ndef.parse(bytes) catch return false;
        const old = ndef.parse(self.tagMessage()) catch return false;
        // One of the records may be all that the tag has since it was written.
        if (old.count != new.count) return false;
        const now = new.records[index];
        const before = old.records[index];
        return now.tnf == before.tnf and std.mem.eql(u8, now.type, before.type) and std.mem.eql(u8, now.id, before.id) and std.mem.eql(u8, now.payload, before.payload);
    }

    fn forgetEdits(self: *Nfc) void {
        self.edited_len = null;
        self.unsent = @splat(false);
        self.edited_records = @splat(false);
    }

    fn dropEdits(self: *Nfc) void {
        self.forgetEdits();
        self.scroll = 0;
        self.record = @min(self.record, self.recordCount() -| 1);
    }

    /// Keeps the message of the memory that was just read.
    fn takeSource(self: *Nfc, read_layout: type2.Layout) void {
        var buffer: [type2.max_bytes]u8 = undefined;
        const bytes = type2.message(self.memory[0..self.memory_len], read_layout, &buffer);
        @memcpy(self.source[0..bytes.len], bytes);
        self.source_len = bytes.len;
    }

    fn readTag(self: *Nfc) void {
        self.unread = self.reader.tag();
        self.forgetEdits();
        self.scroll = 0;
        self.asking_open = false;
        self.card = null;
        self.view_kind = .read;
        const memory = self.reader.read(&self.memory) catch {
            self.found = .unreadable;
            return;
        };
        self.memory_len = memory.len;
        const read_layout = type2.read(memory) catch {
            self.found = .unreadable;
            return;
        };
        self.found = .tag;
        self.takeSource(read_layout);
        self.record = if (ndef.parse(self.message())) |parsed| content.firstShown(parsed) else |_| 0;
        self.card = music.lookUp(self.io, self.library, read_layout.uid);
        if (self.card != null) self.view_kind = .music;
    }

    /// Asks before what is on the tag goes, and says what that is. Cancel is selected.
    fn askOverwrite(self: *Nfc, memory: []const u8, target_layout: type2.Layout) void {
        self.step = .overwrite;
        var writer: std.Io.Writer = .fixed(&self.question_text);
        var buffer: [type2.max_bytes]u8 = undefined;
        self.writeQuestion(&writer, type2.message(memory, target_layout, &buffer), target_layout.has_other_data) catch {};
        self.question = .init(.{ .message = writer.buffered(), .confirm_label = "Overwrite", .cancel_label = "Cancel", .default_choice = .cancel });
    }

    fn writeQuestion(_: *const Nfc, writer: *std.Io.Writer, bytes: []const u8, has_other_data: bool) !void {
        try writer.writeAll("This tag has ");
        if (bytes.len == 0) {
            try writer.writeAll("no message, but other data");
        } else if (ndef.parse(bytes)) |parsed| {
            var buffer: content.Buffer = undefined;
            try writeContents(content.classify(parsed, &buffer), writer);
            if (parsed.count > 1) try writer.print(" and {d} more record{s}", .{ parsed.count - 1, if (parsed.count == 2) "" else "s" });
        } else |_| try writer.writeAll("a message that can't be read");
        if (bytes.len > 0 and has_other_data) try writer.writeAll(", and other data");
        try writer.writeAll(". It will be replaced and can't be brought back.");
    }

    /// Forgets what a write may have left on a tag, as another message is shared now.
    fn forgetWrite(self: *Nfc) void {
        self.target_len = 0;
        self.written = 0;
        self.is_unanswered = false;
        self.is_rest = false;
    }

    /// Whether a memory is exactly what the write that was cut off can have left. It has an empty
    /// message then. The ID is a part of the memory, so it is the same tag.
    fn isRest(self: *const Nfc, memory: []const u8) bool {
        const before = self.target[0..self.target_len];
        for (self.written..self.written + 1 + @intFromBool(self.is_unanswered)) |count| {
            // Without a single page it is as before, which may be the rest of a write itself. With all
            // of them it is no rest any more.
            if (self.plan.isAfter(memory, before, count)) return if (count == 0) self.is_rest else count < self.plan.count;
        }
        return false;
    }

    /// What the write that was cut off left on the tag, as far as it is known.
    fn leftOnTag(self: *const Nfc) enum { unchanged, empty, unknown } {
        if (self.written == 0) {
            if (!self.is_unanswered) return if (self.is_rest) .empty else .unchanged;
            const before = type2.read(self.target[0..self.target_len]) catch return .unknown;
            // The first page makes the message empty.
            if (!before.isEmpty()) return .unknown;
        }
        return .empty;
    }

    /// The shared message is somewhere else now. What it holds of an edit isn't lost any more.
    fn markSent(self: *Nfc) void {
        switch (self.back_to) {
            .read => if (self.takes_all) {
                self.unsent = @splat(false);
            } else {
                self.unsent[@min(self.record, self.recordCount() -| 1)] = false;
            },
            .compose => self.is_draft_sent = true,
            else => {},
        }
    }

    /// The tag with this memory holds the shared message. If it is the tag that shows, NFC shows what
    /// is on it now. Edits that weren't sent stay beside it.
    fn finishWrite(self: *Nfc, memory: []const u8) void {
        self.markSent();
        const shown = self.layout() orelse return;
        const now = type2.read(memory) catch return;
        if (!std.mem.eql(u8, &shown.uid, &now.uid)) return;
        @memcpy(self.memory[0..memory.len], memory);
        self.memory_len = memory.len;
        self.takeSource(now);
        if (!self.hasUnsent()) self.dropEdits();
    }

    /// Checks the tag on the reader as a destination: writable and large enough. One that holds
    /// something needs a question first.
    fn checkTarget(self: *Nfc) void {
        self.checks +%= 1;
        var buffer: [type2.max_bytes]u8 = undefined;
        const memory = self.reader.read(&buffer) catch {
            self.step = .unreadable;
            return;
        };
        const target_layout = type2.read(memory) catch {
            self.step = .unreadable;
            return;
        };
        // What an unfinished write left there may be covered without a question.
        self.is_rest = self.isRest(memory);
        self.written = 0;
        self.is_unanswered = false;
        @memcpy(self.target[0..memory.len], memory);
        self.target_len = memory.len;
        var message_buffer: [type2.max_bytes]u8 = undefined;
        if (std.mem.eql(u8, type2.message(memory, target_layout, &message_buffer), self.shareMessage())) {
            self.step = .same;
            return self.finishWrite(memory);
        }
        type2.plan(memory, target_layout, self.shareMessage(), &self.plan) catch |err| {
            self.step = switch (err) {
                error.ReadOnly => .read_only,
                error.Reserved => .reserved,
                error.Partial => .partial,
                error.TooLarge => .too_small,
            };
            return;
        };
        if (!target_layout.isBlank() and !self.is_rest) return self.askOverwrite(memory, target_layout);
        self.step = .confirm;
    }

    /// Whether the tag on the reader is the one that shows, with the same memory.
    fn isShownTag(self: *const Nfc) bool {
        if (self.found != .tag) return false;
        var memory: [type2.max_bytes]u8 = undefined;
        const again = self.reader.read(&memory) catch return false;
        return std.mem.eql(u8, again, self.memory[0..self.memory_len]);
    }

    /// Compares the whole memory of the tag with what the plan makes of it.
    fn settle(self: *Nfc, memory: []const u8) void {
        self.step = if (self.plan.isDone(memory)) .done else .failed;
        if (self.step == .done) self.finishWrite(memory);
    }

    /// Reads the tag of an unknown result again, and says what is on it. Another tag settles nothing.
    fn checkResult(self: *Nfc) void {
        var buffer: [type2.max_bytes]u8 = undefined;
        const memory = self.reader.read(&buffer) catch return;
        const found_layout = type2.read(memory) catch return;
        const wanted = type2.read(self.target[0..self.target_len]) catch return;
        if (!std.mem.eql(u8, &found_layout.uid, &wanted.uid)) return;
        if (self.plan.isAfter(memory, self.target[0..self.target_len], self.written)) {
            // The tag didn't take the last page.
            self.is_unanswered = false;
            if (self.written < self.plan.count) {
                self.step = .removed;
                return;
            }
        }
        self.settle(memory);
    }

    fn say(self: *Nfc, comptime format: []const u8, arguments: anytype) void {
        self.notice_len = (std.fmt.bufPrint(&self.notice, format, arguments) catch return).len;
        self.notice_left_ms = kit.readingMs(self.notice[0..self.notice_len], notice_ms);
    }

    fn handleChange(self: *Nfc, change: readers.Change) void {
        // The field was off while NFC was away, so a tag that stayed is found again. It isn't news.
        const is_known = self.is_returning and change == .arrived and self.isShownTag();
        self.is_returning = false;
        switch (self.view_kind) {
            .read, .music, .info => if (change == .arrived and !is_known) {
                // The next tag would take the place of what was typed.
                if (self.edited_len != null) self.say("This is edited. Esc drops it first.", .{}) else self.readTag();
            },
            .write => switch (self.step) {
                .writing => self.step = .removed,
                .confirm, .overwrite => if (change == .arrived) self.checkTarget() else {
                    self.step = .waiting;
                },
                // The result stays until Enter, also when the same tag is found again.
                .done => {},
                .unknown => if (change == .arrived) self.checkResult(),
                else => if (change == .arrived) self.checkTarget(),
            },
            .share, .tap, .kinds, .compose => {},
        }
    }

    fn reportField(self: *Nfc, err: anyerror) void {
        std.log.info("the NFC field stays off: {t}", .{err});
        self.field_problem = if (err == error.OtherField) "Another reader's field is here." else "The NFC chip doesn't answer.";
    }

    fn turnFieldOn(self: *Nfc) void {
        self.field_problem = null;
        self.reader.turnOn() catch |err| self.reportField(err);
    }

    fn poll(self: *Nfc) void {
        if (self.is_away) return;
        if (self.field_problem != null) self.turnFieldOn();
        if (self.field_problem != null) return;
        const change = self.reader.update(self.io) catch |err| return self.reportField(err);
        if (change) |news| self.handleChange(news);
    }

    /// Reads the tag back and compares it with what was written.
    fn verify(self: *Nfc) void {
        var memory: [type2.max_bytes]u8 = undefined;
        self.settle(self.reader.read(&memory) catch {
            self.step = .unknown;
            return;
        });
    }

    fn writeSome(self: *Nfc) void {
        for (0..pages_per_tick) |_| {
            if (self.written == self.plan.count) return self.verify();
            const next = self.plan.write(self.written);
            self.reader.writePage(next.page, next.bytes) catch {
                self.is_unanswered = true;
                // The last page makes the message count, and the tag may have taken it without an answer.
                self.step = if (self.written + 1 == self.plan.count) .unknown else .removed;
                return;
            };
            self.written += 1;
        }
        if (self.written == self.plan.count) self.verify();
    }

    /// Puts back the pages written so far, and reads the tag to see that it is as before. The message
    /// is empty until the last of them. Gives what to say about the tag.
    fn undoWrite(self: *Nfc) Note {
        const before = self.target[0..self.target_len];
        const was_touched = self.written > 0;
        while (self.written > 0) {
            const next = self.plan.undo(self.written - 1, before);
            // Lost on its way or done, the tag is one page further back at most.
            self.written -= 1;
            self.reader.writePage(next.page, next.bytes) catch {
                self.is_unanswered = true;
                return self.noteOfRest();
            };
        }
        if (was_touched) {
            var buffer: [type2.max_bytes]u8 = undefined;
            const memory = self.reader.read(&buffer) catch return .write_unknown;
            if (!std.mem.eql(u8, memory, before)) return .write_failed;
        }
        return self.noteOfRest();
    }

    /// The line for a write that was given up: what it left on the tag.
    fn noteOfRest(self: *const Nfc) Note {
        return switch (self.leftOnTag()) {
            .unchanged => .write_cancelled,
            .empty => .write_unfinished,
            .unknown => .write_unknown,
        };
    }

    /// Ends the card, and makes the chip a reader again unless another app has the screen.
    fn endCard(self: *Nfc, note: Note) void {
        self.reader.stopCard();
        if (!self.is_away) self.turnFieldOn();
        if (note == .card_read) self.markSent();
        self.view_kind = .share;
        self.note = note;
    }

    /// Looks for what the phone did.
    fn checkCard(self: *Nfc) void {
        switch (self.reader.cardEvent() orelse return) {
            .read_complete => self.endCard(.card_read),
            .read_unconfirmed => self.endCard(.card_unconfirmed),
            .read_partial => self.left_early = true,
            .failed => self.endCard(.card_failed),
        }
    }

    fn openKinds(self: *Nfc, has_nothing: bool) void {
        self.has_nothing = has_nothing;
        self.kind_list.selected = 0;
        self.kind_list.clamp(std.enums.values(drafts.Kind).len);
        self.view_kind = .kinds;
    }

    /// Takes over what the tag holds: the record that shows, or the whole message. A message of one
    /// record goes unchanged, and so does a whole one.
    fn takeFromTag(self: *Nfc) !void {
        const bytes = self.message();
        // Only a message that reads as one is shared.
        const parsed = try ndef.parse(bytes);
        if (parsed.count == 1 or self.takes_all) {
            @memcpy(self.share[0..bytes.len], bytes);
            self.share_len = bytes.len;
        } else self.share_len = (try ndef.write(parsed.records[@min(self.record, parsed.count - 1)..][0..1], &self.share)).len;
    }

    /// Whether Share can take one record or all of them.
    fn hasShareChoice(self: *const Nfc) bool {
        return self.back_to == .read and self.recordCount() > 1;
    }

    /// Opens Share for what shows. Without a message, New makes one.
    fn startShare(self: *Nfc) void {
        if (self.view_kind == .read and self.recordCount() == 0) return self.openKinds(true);
        self.forgetWrite();
        self.takes_all = false;
        if (self.view_kind == .music) {
            const card = self.card orelse return;
            self.share_len = (content.textMessage("en", card.album(), &self.share) catch return).len;
        } else {
            self.takeFromTag() catch return;
        }
        self.back_to = self.view_kind;
        self.view_kind = .share;
        self.method = .write;
        self.note = .choose;
    }

    /// Starts a record of a kind, or takes the one that shows into the form.
    fn openDraft(self: *Nfc, kind: ?drafts.Kind) void {
        if (kind) |new| {
            const seconds = std.Io.Clock.real.now(self.io).toSeconds();
            const now = kit.time.DateTime.fromSeconds(seconds);
            var random: [8]u8 = undefined;
            self.io.random(&random);
            self.draft.begin(new, .{ .year = now.year, .month = now.month, .day = now.day, .hour = now.hour, .minute = now.minute, .second = now.second }, self.zone.local(seconds).date(), random);
        } else {
            const parsed = ndef.parse(self.message()) catch return;
            self.record = @min(self.record, parsed.count - 1);
            self.draft.open(parsed.records[self.record]);
        }
        self.draft_problem = .none;
        self.is_draft_sent = false;
        self.view_kind = .compose;
    }

    /// The message with the record of the draft in it: alone when it is new, or in its place among
    /// the others.
    const Composed = union(enum) {
        message: []const u8,
        problem: drafts.Problem,
        /// More bytes than a tag holds.
        size: usize,
    };

    fn composed(self: *const Nfc, space: *drafts.Space, out: *[max_message]u8) Composed {
        const record = switch (self.draft.encode(space)) {
            .record => |record| record,
            .problem => |problem| return .{ .problem = problem },
        };
        var parts: ndef.Message = .{ .count = 1 };
        var at: usize = 0;
        if (!self.draft.is_new) {
            parts = ndef.parse(self.message()) catch parts;
            at = @min(self.record, parts.count - 1);
        }
        parts.records[at] = record;
        var size: usize = 0;
        for (parts.slice()) |part| size += ndef.encodedSize(part);
        return .{ .message = ndef.write(parts.slice(), out) catch return .{ .size = size } };
    }

    /// Takes over what was typed and opens Share for it, or says what is wrong.
    fn finishDraft(self: *Nfc) void {
        var space: drafts.Space = .{};
        var out: [max_message]u8 = undefined;
        const bytes = switch (self.composed(&space, &out)) {
            .message => |bytes| bytes,
            .problem => |problem| {
                self.draft.reject(problem.field);
                self.draft_problem = .{ .field = problem.text };
                return;
            },
            .size => |size| {
                self.draft_problem = .{ .size = size };
                return;
            },
        };
        if (!self.draft.is_new) {
            // Without a change it is still sent, or not.
            if (!std.mem.eql(u8, bytes, self.message())) {
                @memcpy(self.edited[0..bytes.len], bytes);
                self.edited_len = bytes.len;
                const is_edited = !self.isAsOnTag(bytes, self.record);
                self.edited_records[self.record] = is_edited;
                self.unsent[self.record] = is_edited;
                // Back at what the tag says, nothing is edited.
                if (std.mem.indexOfScalar(bool, &self.edited_records, true) == null) self.dropEdits();
            }
            self.scroll = 0;
            self.view_kind = .read;
            return self.startShare();
        }
        @memcpy(self.share[0..bytes.len], bytes);
        self.share_len = bytes.len;
        self.forgetWrite();
        self.takes_all = false;
        self.back_to = .compose;
        self.view_kind = .share;
        self.method = .write;
        self.note = .choose;
    }

    /// Says which edits would be lost: the record that shows may be another one.
    fn dropQuestion(self: *Nfc) []const u8 {
        const count = std.mem.count(bool, &self.unsent, &.{true});
        const again = "The tag's own message shows again.";
        return (if (count > 1)
            std.fmt.bufPrint(&self.question_text, "Drop {d} edits? {s}", .{ count, again })
        else if (self.recordCount() > 1)
            std.fmt.bufPrint(&self.question_text, "Drop the edit of record {d}? {s}", .{ std.mem.indexOfScalar(bool, &self.unsent, true).? + 1, again })
        else
            std.fmt.bufPrint(&self.question_text, "Drop the edit? {s}", .{again})) catch unreachable;
    }

    fn askDrop(self: *Nfc) void {
        self.asking_drop = true;
        self.question = .init(.{ .message = if (self.view_kind == .read) self.dropQuestion() else "Drop what you typed?", .confirm_label = "Drop", .cancel_label = "Keep", .default_choice = .cancel, .escape = .confirm });
    }

    /// Leaves the form: to the kinds, or to the tag.
    fn leaveDraft(self: *Nfc) void {
        self.view_kind = if (self.draft.is_new) .kinds else .read;
    }

    fn handleDropKey(self: *Nfc, event: kit.KeyEvent) void {
        switch (self.question.handleKey(event)) {
            .pending => return,
            .cancelled => {},
            .confirmed => if (self.view_kind == .read) self.dropEdits() else self.leaveDraft(),
        }
        self.asking_drop = false;
    }

    /// Gives a key to the form. Enter shares what it says, and Esc drops it, after a question when
    /// something was typed.
    fn composeKey(self: *Nfc, event: kit.KeyEvent) void {
        switch (self.draft.handleKey(event)) {
            .changed => {
                self.draft_problem = .none;
                self.is_draft_sent = false;
                return;
            },
            .used => {
                if (self.draft.invalid != null and self.draft_problem == .none) self.draft_problem = .{ .field = "These digits make no bytes yet." };
                return;
            },
            .ignored => {},
        }
        if (event.phase() != .press) return;
        if (event.is(.enter)) self.finishDraft();
        if (event.is(.esc)) if (self.draft.isChanged() and !self.is_draft_sent) self.askDrop() else self.leaveDraft();
    }

    fn kindsKey(self: *Nfc, event: kit.KeyEvent) void {
        const offered = std.enums.values(drafts.Kind);
        switch (self.kind_list.handleKey(event, offered.len) orelse return) {
            .select => {},
            .confirm => |index| self.openDraft(offered[index]),
            .cancel => self.view_kind = .read,
        }
    }

    /// Starts the chosen method, or says why nothing here can share. A tag held to a cap that
    /// isn't there would never arrive.
    fn choose(self: *Nfc) void {
        if (self.reader == .none) {
            self.note = .no_reader;
            return;
        }
        switch (self.method) {
            .write => {
                self.view_kind = .write;
                self.step = .waiting;
                // The tag that was read may still be here, to write an edit back to it.
                if (self.field_problem == null and self.reader.isPresent()) self.checkTarget();
            },
            .tap => {
                self.left_early = false;
                self.reader.startCard(self.io, self.shareMessage()) catch return self.endCard(.card_failed);
                self.view_kind = .tap;
                self.card_left_ms = card_ms;
            },
        }
    }

    /// Starts to write, as long as the tag is the one that was shown, with the same on it. Any other
    /// is checked anew, so what a question allowed never goes to another tag.
    fn startWriting(self: *Nfc) void {
        const checked = self.checks;
        self.poll();
        if (self.checks != checked or (self.step != .confirm and self.step != .overwrite)) return;
        var buffer: [type2.max_bytes]u8 = undefined;
        const memory = self.reader.read(&buffer) catch return self.checkTarget();
        if (!std.mem.eql(u8, memory, self.target[0..self.target_len])) return self.checkTarget();
        self.step = .writing;
    }

    fn handleOverwriteKey(self: *Nfc, event: kit.KeyEvent) void {
        switch (self.question.handleKey(event)) {
            .pending => {},
            .cancelled => {
                self.view_kind = .share;
                self.note = .write_cancelled;
            },
            .confirmed => self.startWriting(),
        }
    }

    fn handleWriteKey(self: *Nfc, event: kit.KeyEvent) void {
        if (event.is(.esc)) {
            // A tag that was swapped meanwhile must not get the old tag's pages.
            self.poll();
            self.note = switch (self.step) {
                .writing => self.undoWrite(),
                .confirm, .removed => self.noteOfRest(),
                .unknown => .write_unknown,
                .failed => .write_failed,
                .done => .written,
                // No tag took part, or it stayed as it was. A write before may have left something.
                else => if (self.noteOfRest() == .write_cancelled) .choose else self.noteOfRest(),
            };
            self.view_kind = .share;
            return;
        }
        if (!event.is(.enter)) return;
        switch (self.step) {
            .confirm => self.startWriting(),
            .done => {
                self.view_kind = .share;
                self.note = .written;
            },
            // After a failed check the tag is still there, and no new one arrives to start on.
            .failed, .removed => if (self.reader.isPresent()) self.checkTarget() else {
                self.step = .waiting;
            },
            .unknown => if (self.reader.isPresent()) self.checkResult(),
            // A message too large for the tag can still go by tap, which has no size to fill.
            .too_small => {
                self.view_kind = .share;
                self.method = .tap;
                self.choose();
            },
            else => {},
        }
    }

    /// The web link the tag holds that the browser may open, or nothing.
    fn link(self: *const Nfc, buffer: *content.Buffer) ?content.Link {
        return switch (self.shownContent(buffer) orelse return null) {
            .link => |found| if (found.canOpen()) found else null,
            else => null,
        };
    }

    /// Asks before opening the link, with its whole address.
    fn askOpen(self: *Nfc) void {
        if (self.opening != null) return;
        var buffer: content.Buffer = undefined;
        const found = self.link(&buffer) orelse return;
        if (found.uri.len > self.address.len) return self.say("The address is too long to open.", .{});
        @memcpy(self.address[0..found.uri.len], found.uri);
        self.address_len = found.uri.len;
        // The text has room for the longest address.
        const question = std.fmt.bufPrint(&self.question_text, "Open {s} in the browser?", .{found.uri}) catch unreachable;
        self.question = .init(.{ .message = question, .confirm_label = "Open", .cancel_label = "Cancel", .default_choice = .cancel });
        self.asking_open = true;
    }

    fn handleOpenKey(self: *Nfc, event: kit.KeyEvent) void {
        switch (self.question.handleKey(event)) {
            .pending => {},
            .cancelled => self.asking_open = false,
            .confirmed => {
                self.asking_open = false;
                self.opening = kit.Job.init(self.io, &self.opening_output);
                _ = self.opening.?.start(&.{ self.opener, self.address[0..self.address_len] }, open_timeout_ms);
                self.opening_left_ms = open_timeout_ms;
                self.say("The browser opens the link.", .{});
            },
        }
    }

    /// Says how the opener ended, once it has, or stops it once its time is up.
    fn checkOpening(self: *Nfc, elapsed_ms: u32) void {
        const job = if (self.opening) |*running| running else return;
        self.opening_left_ms -|= elapsed_ms;
        if (!job.finished()) {
            if (self.opening_left_ms > 0) return;
            job.cancel();
            self.opening = null;
            return self.say("The browser didn't answer.", .{});
        }
        // Read before the job goes: clearing it may leave nothing of it.
        const outcome = job.outcome;
        const code = job.code;
        self.opening = null;
        switch (outcome) {
            .exited => if (code == 0) self.say("The link is open in the browser.", .{}) else self.say("No browser could open it.", .{}),
            .missing => self.say("No browser is found without {s}.", .{self.opener}),
            .timed_out => self.say("The browser didn't answer.", .{}),
            .failed => self.say("No browser could open it.", .{}),
        }
    }

    fn readLines(self: *const Nfc, lines: *Lines, buffer: *content.Buffer) void {
        const bytes = self.message();
        if (bytes.len == 0) {
            const read_layout = self.layout() orelse return;
            lines.field("Chip", read_layout.chip.name());
            lines.field("Room", lines.print("{d} bytes", .{type2.room(read_layout)}));
            if (read_layout.has_other_data) lines.field("Other Data", "Not Shown");
            return;
        }
        _ = ndef.parse(bytes) catch |err| {
            lines.field("Problem", problemText(err));
            return;
        };
        messageLines(self.shownContent(buffer).?, lines);
    }

    /// How many lines of fields Read shows at once.
    fn visibleLines(self: *const Nfc) usize {
        return if (self.holdsNote()) 2 else 3;
    }

    /// How many lines Read can scroll down.
    fn maxScroll(self: *const Nfc) usize {
        var lines: Lines = .{};
        var buffer: content.Buffer = undefined;
        self.readLines(&lines, &buffer);
        return lines.count -| self.visibleLines();
    }

    fn scrollBy(self: *Nfc, down: bool) void {
        const most = self.maxScroll();
        self.scroll = if (down) @min(self.scroll + 1, most) else self.scroll -| 1;
    }

    /// Whether what shows of the tag is a note: plain text.
    fn holdsNote(self: *const Nfc) bool {
        var buffer: content.Buffer = undefined;
        return (self.shownContent(&buffer) orelse return false) == .text;
    }

    /// Share shows the note of a tag. Only when the system's tour opened
    /// the app for this example.
    fn reachExample(self: *Nfc) void {
        if (!std.mem.eql(u8, kit.example.name() orelse return, example_name)) return;
        self.example_reached = true;
        kit.example.done();
    }

    /// Asks for the password, over Read. A program as `sudo` stands in for it in the tests.
    pub fn askPassword(self: *Nfc, options: kit.Password.Options) void {
        self.password.open(self.io, options, "The NFC cap needs your password.", .{});
    }

    /// The app leaves the front or is back, or ends. Linux pauses NFC behind another app, and its field
    /// would stay on: it takes power, and phones notice it. So the field goes off here, and a write
    /// stops. There is no time to put back its pages, and the message of the tag is still empty.
    pub fn focused(self: *Nfc, on: bool) void {
        if (!on) self.password.leave();
        if (on != self.is_away) return;
        self.is_away = !on;
        if (on) {
            self.is_returning = true;
            return self.turnFieldOn();
        }
        if (self.view_kind == .tap) self.endCard(.card_cancelled);
        if (self.view_kind == .write) switch (self.step) {
            .writing => self.step = .removed,
            .confirm, .overwrite => self.step = .waiting,
            else => {},
        };
        self.reader.turnOff();
    }

    /// Opens the cap once sudo has the password.
    fn openCap(self: *Nfc, elapsed_ms: u32) void {
        const open = self.open_cap orelse return;
        const is_first = self.password.tick(elapsed_ms) == .allowed;
        if (!is_first and !self.is_opening) return;
        self.is_opening = true;
        const opened = open(self.io, is_first) orelse return;
        self.is_opening = false;
        switch (opened) {
            .reader => |reader| {
                self.reader = reader;
                if (self.is_away) reader.turnOff();
            },
            .problem => |problem| self.problem = problem,
        }
    }

    pub fn handleKey(self: *Nfc, event: kit.KeyEvent) kit.Action {
        // The prompt has every key, releases too.
        if (self.password.isOpen()) {
            if (self.password.handleKey(event) == .cancelled)
                self.problem = .{
                    .title = "The cap isn't set up yet.",
                    .advice = std.fmt.bufPrint(&self.problem_buffer, "The chip needs an overlay, which root loads ({s}). Open NFC again to try.", .{self.password.reason()}) catch unreachable,
                };
            return .none;
        }
        // A question has every key, its repeats and releases too.
        if (self.view_kind == .read and self.asking_open) {
            self.handleOpenKey(event);
            return .none;
        }
        if (self.asking_drop) {
            self.handleDropKey(event);
            return .none;
        }
        if (self.view_kind == .write and self.step == .overwrite) {
            self.handleOverwriteKey(event);
            return .none;
        }
        // The form has every key, releases too, so that letters and Pinyin reach it.
        if (self.view_kind == .compose) {
            self.composeKey(event);
            return .none;
        }
        if (!event.down) return .none;
        // Held from the step before, Enter would confirm a write that nobody has read about.
        if (event.is(.enter) and event.repeat) return .none;
        const up = event.is(.up) or isCharacter(event, 'f');
        const down = event.is(.down) or isCharacter(event, 'x');
        const back = event.is(.left) or isCharacter(event, 'z');
        const next = event.is(.right) or isCharacter(event, 'c');
        if (isCharacter(event, 't')) if (self.reader == .simulated) {
            // The simulator's tap: a phone reads the card, or the next sample tag arrives.
            const simulator = self.reader.simulated;
            if (self.view_kind == .tap) {
                simulator.phoneRead(.read_complete);
                self.checkCard();
            } else simulator.tapNext();
            self.poll();
            return .none;
        };
        switch (self.view_kind) {
            .read => {
                if (event.is(.enter)) self.askOpen();
                // Held, it closed the prompt and does nothing more.
                if (event.is(.esc) and !event.repeat) {
                    if (self.edited_len == null) return .quit;
                    if (self.hasUnsent()) self.askDrop() else self.dropEdits();
                    self.scroll = 0;
                    return .none;
                }
                if (isCharacter(event, 's')) {
                    self.startShare();
                    if (self.view_kind == .share and self.holdsNote()) self.reachExample();
                }
                if (event.ctrl or event.alt) return .none;
                if (isCharacter(event, 'n')) self.openKinds(false);
                if (isCharacter(event, 'e') and self.recordCount() > 0) self.openDraft(null);
                if (event.is(.tab) and self.found == .tag) {
                    self.back_to = .read;
                    self.view_kind = .info;
                }
                if (up or down) self.scrollBy(down);
                const count = self.recordCount();
                if (count > 1 and (back or next)) {
                    self.record = if (next) @min(self.record + 1, count - 1) else self.record -| 1;
                    self.scroll = 0;
                }
            },
            .music => {
                if (event.is(.esc)) {
                    self.view_kind = .read;
                    self.found = .nothing;
                    self.card = null;
                }
                if (isCharacter(event, 's')) self.startShare();
                if (event.is(.tab)) {
                    self.back_to = .music;
                    self.view_kind = .info;
                }
            },
            .info => if (event.is(.esc) or event.is(.tab)) {
                self.view_kind = self.back_to;
            },
            .share => {
                if (event.is(.esc)) self.view_kind = self.back_to;
                if (up) self.method = .write;
                if (down) self.method = .tap;
                if ((back or next) and self.hasShareChoice()) {
                    self.takes_all = next;
                    self.forgetWrite();
                    // The same message was taken when Share opened.
                    self.takeFromTag() catch {};
                }
                if (event.is(.enter)) self.choose();
            },
            .write => self.handleWriteKey(event),
            .tap => if (event.is(.esc)) self.endCard(.card_cancelled),
            .kinds => self.kindsKey(event),
            .compose => {},
        }
        return .none;
    }

    pub fn tickInterval(self: *const Nfc) ?u32 {
        if (self.opening != null or self.is_opening) return 50;
        if (self.password.tickInterval()) |interval| return interval;
        if (self.notice_left_ms > 0 and self.reader != .simulated) return 250;
        if (self.view_kind == .write and self.step == .writing) return 40;
        if (self.view_kind == .tap) return 100;
        return switch (self.reader) {
            .simulated, .device => 250,
            .none => null,
        };
    }

    pub fn tick(self: *Nfc, elapsed_ms: u32) void {
        self.notice_left_ms -|= elapsed_ms;
        self.checkOpening(elapsed_ms);
        self.openCap(elapsed_ms);
        self.poll();
        if (self.view_kind == .write and self.step == .writing) self.writeSome();
        if (self.view_kind == .tap) {
            self.checkCard();
            if (self.view_kind != .tap) return;
            self.card_left_ms -|= elapsed_ms;
            if (self.card_left_ms == 0) self.endCard(.card_timeout);
        }
    }

    /// A key and what it does, as the hint bar shows them, for the actions in the content.
    fn action(ui: *kit.Ui, key: []const u8, name: []const u8) *kit.ui.Element {
        return ui.row().gap(.small).alignment(.center).children(.{ ui.keyBadge(key), ui.text(name).color(.highlight) });
    }

    /// The last line of Read: what can be done with what shows, or why the reader is off. `position`
    /// says how far the fields are scrolled.
    fn actions(self: *const Nfc, ui: *kit.Ui, position: []const u8) *kit.ui.Element {
        if (self.field_problem) |problem| return footer(ui, problem, .highlight);
        // Without a tag to show, the content says it already.
        if (self.found != .nothing and self.reader.hasSeveral()) return footer(ui, "Hold only one tag near the cap.", .highlight);
        const row = ui.row().gap(.large).paddingX(.small).alignment(.center);
        if (self.recordCount() > 0) {
            _ = row.children(.{ action(ui, "N", "New"), action(ui, "E", "Edit"), action(ui, "S", "Write or Share") });
        } else _ = row.child(action(ui, "N", "New Message to Write or Share"));
        if (position.len > 0) _ = row.children(.{ ui.spacer(), ui.text(position).font(.small) });
        return ui.column().grow().justify(.end).child(row);
    }

    /// Why the simulated reader has no tag to tap. Null when it has one, and for the real one.
    fn sampleProblem(self: *const Nfc) ?[]const u8 {
        return switch (self.reader) {
            .simulated => |simulator| simulator.problem(),
            .none, .device => null,
        };
    }

    fn waiting(self: *const Nfc, ui: *kit.Ui) void {
        if (self.password.isOpen()) {
            const body = ui.column().grow().child(ui.emptyState("The cap isn't set up yet.", .{}));
            ui.add(body);
            return self.password.show(ui, body);
        }
        if (self.is_opening) return ui.add(ui.emptyState("The cap is being set up.", .{}));
        if (self.field_problem) |problem| return ui.add(ui.emptyState("The reader is off.", .{ .detail = problem }));
        if (self.reader.hasSeveral()) return ui.add(.{
            ui.emptyState("There is more than one tag.", .{ .detail = "Hold only one near the cap. A wallet can hold several." }),
            self.actions(ui, ""),
        });
        switch (self.reader) {
            .none => ui.add(.{
                ui.emptyState(self.problem.title, .{ .detail = self.problem.advice }).child(if (self.problem.detail.len > 0) ui.text(self.problem.detail).font(.small) else null),
                self.actions(ui, ""),
            }),
            .device => ui.add(.{
                ui.emptyState("Hold a tag near the cap.", .{ .detail = "Reading leaves it unchanged. You can write to it or edit what it holds after that." }),
                self.actions(ui, ""),
            }),
            .simulated => if (self.sampleProblem()) |problem| ui.add(.{
                ui.emptyState("There are no sample tags.", .{ .detail = ui.print("{s} QUBIX_NFC_SIM names the folder. New and Share work without tags.", .{problem}) }),
                self.actions(ui, ""),
            }) else ui.add(.{
                if (self.reader.simulated.awaited()) |name|
                    ui.emptyState("The sample tag isn't there yet.", .{ .detail = ui.print("The file field names {s}. It is tapped as soon as the folder has it.", .{name}) })
                else if (self.reader.simulated.is_field_long)
                    ui.emptyState("No sample tag has that name.", .{ .detail = "The file field has more than a name of 64 bytes." })
                else
                    ui.emptyState("Hold a tag near the cap.", .{ .detail = "Reading leaves it unchanged. With the simulated reader, T taps the next sample tag." }),
                self.actions(ui, ""),
            }),
        }
    }

    /// Whether the edit of the record that shows is only here so far.
    fn editState(self: *const Nfc) []const u8 {
        return if (self.unsent[self.record]) "Not Shared" else "Shared";
    }

    /// The first line of Read for a text: about the edit of this record, about that of another one, or about the tag.
    fn textState(self: *const Nfc, ui: *kit.Ui) *kit.ui.Element {
        if (self.isRecordEdited()) return field(ui, "Edited", self.editState(), .highlight);
        if (self.edited_len != null) return field(ui, "Another Record", if (self.hasUnsent()) "Edited, Not Shared" else "Edited, Shared", .name);
        return field(ui, "Tag Type", "NFC-A", .name);
    }

    /// The same for the other kinds, in half a line.
    fn recordState(self: *const Nfc, ui: *kit.Ui, records: usize, access: []const u8) []const u8 {
        const number = self.record + 1;
        if (records < 2) return if (self.isRecordEdited()) ui.print("Edited, {s}", .{self.editState()}) else ui.print("NFC-A, {s}", .{access});
        if (self.isRecordEdited()) return ui.print("Edited {d}/{d}, {s}", .{ number, records, self.editState() });
        return ui.print("Record {d}/{d}, {s}", .{ number, records, if (self.edited_len != null) "Not Edited" else access });
    }

    fn read(self: *const Nfc, ui: *kit.Ui) void {
        switch (self.found) {
            .nothing => return self.waiting(ui),
            .unreadable => {
                var id: [30]u8 = undefined;
                const detail = if (self.unread) |tag| aboutUnread(tag.kind()) else no_content;
                return ui.add(.{
                    ui.emptyState("This tag can't be read.", .{ .detail = detail }),
                    if (self.unread) |tag| field(ui, "Tag ID", writeUid(tag.uid.slice(), &id), .name) else null,
                    self.actions(ui, ""),
                });
            },
            .tag => {},
        }
        const read_layout = self.layout().?;
        var lines: Lines = .{};
        var buffer: content.Buffer = undefined;
        self.readLines(&lines, &buffer);
        const bytes = self.message();
        var classify_buffer: content.Buffer = undefined;
        const shown = self.shownContent(&classify_buffer);
        const records = self.recordCount();
        const place = if (records > 1) ui.print("Record {d}/{d}", .{ self.record + 1, records }) else "";
        const visible = self.visibleLines();
        const first = @min(self.scroll, lines.count -| visible);
        const end = @min(lines.count, first + visible);
        const position = if (lines.count > visible) ui.print("{d}/{d}", .{ end, lines.count }) else "";
        if (shown != null and shown.? == .text) {
            // Text as the read sketch shows it: the tag above, the note below.
            var uid: [30]u8 = undefined;
            const note = ui.column().gap(.small).child(if (records > 1) field(ui, place, "NDEF Text", .text) else line(ui, "NDEF Text", .text));
            for (lines.items[first..end]) |each| _ = note.child(line(ui, each.value, .name));
            return ui.add(.{
                divided(ui, ui.column().gap(.medium).children(.{
                    self.textState(ui),
                    field(ui, "Tag ID", writeUid(&read_layout.uid, &uid), .name),
                })),
                note,
                self.actions(ui, position),
            });
        }
        const kind = if (bytes.len == 0) (if (read_layout.isBlank()) "Blank Tag" else "No Message") else if (shown) |found| found.label() else "Broken Message";
        const fields = ui.column().gap(.large);
        for (lines.items[first..end]) |each| {
            // A long value continues, indented, on the lines below its label.
            _ = fields.child(if (each.label.len == 0) line(ui, each.value, .name).paddingLeft(.px(kit.ui.Space.small.pixels() + 2 * kit.mono.advance)) else field(ui, each.label, each.value, .name));
        }
        // An edit is about the message, so it takes the place of what the tag allows.
        const about = self.recordState(ui, records, accessOf(read_layout));
        ui.add(.{
            divided(ui, ui.row().paddingX(.small).children(.{ ui.text(about).color(if (self.isRecordEdited()) .highlight else .text), ui.spacer(), ui.text(kind).color(.highlight) })),
            fields,
            self.actions(ui, position),
        });
    }

    fn info(self: *const Nfc, ui: *kit.Ui) void {
        const read_layout = self.layout() orelse return;
        var uid: [30]u8 = undefined;
        ui.add(.{
            ui.column().gap(.medium).children(.{
                field(ui, "Tag Type", "NFC-A", .name),
                field(ui, "Tag ID", writeUid(&read_layout.uid, &uid), .name),
                field(ui, "Chip", read_layout.chip.name(), .name),
                field(ui, "Message", ui.print("{d} of {d} bytes", .{ self.tagMessage().len, read_layout.data_size }), .name),
                field(ui, "Access", accessOf(read_layout), .name),
            }),
            footer(ui, "The tag ID stays on this device.", .text),
        });
    }

    fn musicCard(self: *const Nfc, ui: *kit.Ui) void {
        const card = self.card orelse return;
        const about = ui.column().grow().gap(.large).paddingTop(.small).child(ui.text(ui.keepBytes(card.album())).ellipsis().color(.name));
        if (card.tracks) |tracks| {
            _ = about.children(.{
                ui.textf("{d} Track{s}", .{ tracks, if (tracks == 1) "" else "s" }),
                ui.text(if (tracks == 0) "No Tracks to Play" else "Play It in Music").color(.highlight),
            });
        } else _ = about.children(.{ ui.text("Album Missing"), ui.text("Not in ~/Music").color(.highlight) });
        ui.add(.{
            field(ui, "Album Card", card.number(), .highlight),
            ui.row().gap(.large).paddingX(.small).children(.{ ui.paint(Art{ .missing = card.tracks == null }, drawArt).size(75, 75), about }),
            footer(ui, "NFC can't start an album yet.", .text),
        });
    }

    /// The lines that name every kind of record in the shared message, such as
    /// "NDEF Text (2), HTTPS Link". A kind that is cut off could be one that nobody wanted to share.
    const Kinds = struct {
        const max_lines = 4;

        items: [ndef.max_records]struct { label: []const u8, count: usize, line: usize } = undefined,
        count: usize = 0,
        used: [max_lines]usize = @splat(0),

        fn of(parsed: ndef.Message) Kinds {
            var self: Kinds = .{};
            for (parsed.slice()) |record| {
                var buffer: content.Buffer = undefined;
                const label = content.fromRecord(record, &buffer).label();
                const known = for (self.items[0..self.count]) |*item| {
                    if (std.mem.eql(u8, item.label, label)) break item;
                } else null;
                if (known) |item| {
                    item.count += 1;
                    continue;
                }
                self.items[self.count] = .{ .label = label, .count = 1, .line = 0 };
                self.count += 1;
            }
            // Each goes into the first line with room, so that eight kinds need three lines at most.
            for (self.items[0..self.count]) |*item| {
                const width = item.label.len + @as(usize, if (item.count > 1) ", (8)".len + 1 else ", ".len);
                item.line = for (self.used, 0..) |used, index| {
                    // The last space of a line doesn't show.
                    if (used + width <= line_chars + 1) break index;
                } else max_lines - 1;
                self.used[item.line] += width;
            }
            return self;
        }

        fn lines(self: *const Kinds) usize {
            return std.mem.indexOfScalar(usize, &self.used, 0) orelse max_lines;
        }

        fn view(self: *const Kinds, ui: *kit.Ui) *kit.ui.Element {
            const rows = ui.column();
            var left = self.count;
            for (0..self.lines()) |index| {
                var text: []const u8 = "";
                for (self.items[0..self.count]) |item| {
                    if (item.line != index) continue;
                    left -= 1;
                    const comma = if (left > 0) "," else "";
                    const space = if (text.len > 0) " " else "";
                    text = if (item.count > 1) ui.print("{s}{s}{s} ({d}){s}", .{ text, space, item.label, item.count, comma }) else ui.print("{s}{s}{s}{s}", .{ text, space, item.label, comma });
                }
                _ = rows.child(line(ui, text, .name));
            }
            return rows;
        }
    };

    /// How many lines the kinds of the shared records take on the screen.
    fn kindLines(self: *const Nfc) usize {
        const parsed = ndef.parse(self.shareMessage()) catch return 0;
        return if (parsed.count > 1) Kinds.of(parsed).lines() else 0;
    }

    /// The top of Share, Write and the card: the format and what the message says, or how many
    /// records there are and of which kinds.
    fn shareHeader(self: *const Nfc, ui: *kit.Ui) ?*kit.ui.Element {
        const parsed = ndef.parse(self.shareMessage()) catch return null;
        const has_edits = self.back_to == .read and self.edited_len != null;
        // One record is called edited only if it is.
        const is_edited = has_edits and self.isRecordEdited();
        if (parsed.count > 1) return divided(ui, ui.column().gap(.small).children(.{
            field(ui, if (has_edits) "Edited Tag" else "Whole Tag", ui.print("{d} Records", .{parsed.count}), .name),
            Kinds.of(parsed).view(ui),
        }));
        var buffer: content.Buffer = undefined;
        const shown = content.classify(parsed, &buffer);
        var summary_buffer: [256]u8 = undefined;
        return divided(ui, field(ui, if (is_edited) ui.print("Edited {s}", .{shown.label()}) else shown.label(), summary(shown, &summary_buffer), .name));
    }

    fn shareMethods(self: *const Nfc, ui: *kit.Ui) void {
        const options = [_]kit.ui.ListItem{ .{ .label = "Write a Tag", .value = "Persistent" }, .{ .label = "Share by Tap", .value = "30 s" } };
        const note = switch (self.note) {
            .choose => if (!self.hasShareChoice())
                "Choose how to share."
            else if (self.takes_all)
                ui.print("All {d} records. Z takes record {d} only.", .{ self.recordCount(), self.record + 1 })
            else
                ui.print("Record {d} of {d}. C takes all of them.", .{ self.record + 1, self.recordCount() }),
            .no_reader => "This needs the CC1101 Cap (Cap-CC1101).",
            .written => "Written and verified.",
            .write_cancelled => "Cancelled. The tag is unchanged.",
            .write_unfinished => "Its message is empty. Write it again.",
            .write_unknown => "Read the tag to see what it holds.",
            .write_failed => "The tag has something else on it.",
            .card_read => "Read once. The card has ended.",
            .card_unconfirmed => "The phone may have it. Check there.",
            .card_timeout => "30 seconds passed. The card ended.",
            .card_cancelled => "Cancelled. The card has ended.",
            .card_failed => "The chip doesn't work as a card now.",
        };
        ui.add(.{ self.shareHeader(ui), ui.list(&.{ .selected = @backingInt(self.method) }, &options, .{ .compact = self.kindLines() > 2 }), footer(ui, note, .highlight) });
    }

    fn writeTag(self: *const Nfc, ui: *kit.Ui) void {
        const size = self.share_len;
        const target_layout = type2.read(self.target[0..self.target_len]) catch null;
        const chip = if (target_layout) |found| found.chip.name() else "tag";
        const room = if (target_layout) |found| type2.room(found) else 0;
        const texts: [3][]const u8 = switch (self.step) {
            .waiting => if (self.field_problem) |problem| .{ "The reader is off.", problem, "Not Ready" } else if (self.sampleProblem()) |problem| .{ "There are no sample tags.", problem, "Esc goes back. Share by Tap works." } else if (self.reader.hasSeveral()) .{ "There is more than one tag.", "Hold only one near the cap.", "Waiting for One Tag" } else .{ "Hold a tag near the cap.", ui.print("The message takes {d} bytes.", .{size}), "Waiting for a Tag" },
            .same => .{ "This tag already holds this message.", "Hold another one to write it there.", "Nothing to Write" },
            .read_only => .{ "This tag is read-only.", "It stays unchanged.", "Not Written" },
            .reserved => .{ "NFC can't write to this tag safely.", "Some of its memory may be reserved.", "Not Written" },
            .partial => .{ "Only a part of this tag is here.", "NFC can't read the rest of it.", "Not Written" },
            .too_small => .{ ui.print("It is {d} bytes, {s} holds {d}.", .{ size, chip, room }), "Try a larger tag, or share by tap.", "Not Written" },
            .unreadable => .{ "This tag can't be read.", "Hold it still, or try another.", "Not Written" },
            .confirm => .{ ui.print("Write {d} bytes to this {s}?", .{ size, chip }), if (self.is_rest) "It has the start of this message." else ui.print("It is blank, with room for {d}.", .{room}), "Enter writes, Esc cancels." },
            .overwrite => .{ ui.print("This {s} isn't blank.", .{chip}), ui.print("It has room for {d} bytes.", .{room}), "" },
            .writing => .{ "Keep the tag still while it writes.", "", ui.print("{d} of {d} Pages", .{ self.written, self.plan.count }) },
            .done => .{ "Written and verified.", "The tag reads back the same message.", "Enter finishes." },
            .failed => .{ "The tag reads back something else.", "Enter tries again.", "Not Verified" },
            .removed => switch (self.leftOnTag()) {
                .unchanged => .{ "Writing stopped before it began.", "Nothing on the tag has changed.", "Not Written" },
                .empty => .{ "Writing stopped before the end.", "Its message is empty. Try again.", "Not Written" },
                .unknown => .{ "Writing stopped at the first page.", "Its message may be empty now.", "Not Verified" },
            },
            .unknown => .{ "The result is unknown.", "Hold the same tag again to read it.", "Not Verified" },
        };
        const percent: u8 = if (self.plan.count == 0) 0 else @intCast(self.written * 100 / self.plan.count);
        ui.add(.{
            self.shareHeader(ui),
            ui.column().gap(.medium).children(.{
                line(ui, texts[0], .name),
                if (self.step == .writing) ui.progress(percent, .{}) else line(ui, texts[1], .text),
            }),
            footer(ui, texts[2], .highlight),
        });
    }

    fn tapCard(self: *const Nfc, ui: *kit.Ui) void {
        const left_s = (self.card_left_ms + 999) / 1000;
        // Under several lines of kinds the seconds go beside the first line, in small figures.
        const is_tight = self.kindLines() > 1;
        ui.add(.{
            self.shareHeader(ui),
            if (is_tight) field(ui, "Hold a phone near the cap.", ui.print("{d:0>2} s", .{left_s}), .highlight) else line(ui, "Hold a phone near the cap.", .name),
            if (is_tight) null else ui.row().gap(.medium).alignment(.end).paddingX(.small).children(.{
                ui.textf("{d:0>2}", .{left_s}).font(.clock).color(.highlight),
                ui.text("Seconds Left").paddingBottom(.tiny),
            }),
            ui.progress(@intCast(@as(u64, self.card_left_ms) * 100 / card_ms), .{}),
            footer(ui, if (self.left_early) "The phone left too soon. Hold it again." else "It ends after one complete read.", if (self.left_early) .highlight else .text),
        });
    }

    fn kinds(self: *const Nfc, ui: *kit.Ui) void {
        var items: [std.enums.values(drafts.Kind).len]kit.ui.ListItem = undefined;
        const values = [_][]const u8{ "A Note", "Page, Phone or Email", "vCard", "Map Pin", "Calendar", "Any Type and Bytes" };
        for (&items, std.enums.values(drafts.Kind), values) |*item, kind, value| item.* = .{ .label = kind.name(), .value = value };
        ui.add(.{
            line(ui, if (self.has_nothing) "Nothing is read yet. Make a message." else "What do you want to write or share?", .text),
            ui.list(&self.kind_list, &items, .{ .compact = true, .scroll_bar = true }),
        });
    }

    /// The line over the form: which record it is, or what it keeps, and the size of the message.
    fn composeHeader(self: *const Nfc, ui: *kit.Ui) *kit.ui.Element {
        var space: drafts.Space = .{};
        var out: [max_message]u8 = undefined;
        const size: ?usize = switch (self.composed(&space, &out)) {
            .message => |bytes| bytes.len,
            .size => |size| size,
            .problem => null,
        };
        const kept = self.draft.kept;
        const records = self.recordCount();
        const about = if (kept > 0)
            ui.print("{d} other part{s} stay{s}.", .{ kept, if (kept == 1) "" else "s", if (kept == 1) "s" else "" })
        else if (!self.draft.is_new and records > 1)
            ui.print("Record {d}/{d}", .{ self.record + 1, records })
        else
            self.draft.kind.name();
        // Until the fields make a record there is only the limit to show.
        const count = if (size) |bytes| ui.print("{d}/{d} B", .{ bytes, max_message }) else ui.print("At Most {d} B", .{max_message});
        const is_over = size != null and size.? > max_message;
        return ui.row().paddingX(.small).children(.{ ui.text(about), ui.spacer(), ui.text(count).color(if (is_over) .highlight else .name) });
    }

    /// The fields in view around the one that has the keys, each with its label.
    fn composeRows(self: *const Nfc, ui: *kit.Ui) *kit.ui.Element {
        const fields = self.draft.fields();
        var label_width: i32 = 0;
        for (fields) |each| label_width = @max(label_width, kit.mono.measure(each.label));
        const shown = @min(form_rows, fields.len);
        const first = @min(self.draft.focus -| 1, fields.len - shown);
        const rows = ui.column().gap(.screen);
        const b = ui.builder();
        for (fields[first..][0..shown], first..) |each, index| {
            const is_active = index == self.draft.focus;
            const invalid = index == self.draft.invalid;
            const control = if (each.options.len > 0) b.choice(&self.draft.choices[index]) else b.inputWith(&self.draft.editors[index].window, "", .{ .active = is_active, .invalid = invalid });
            _ = rows.child(kit.ui.forms.fieldRow(b, each.label, label_width, control, is_active, invalid));
        }
        if (shown < fields.len) _ = rows.child(ui.scrollBar(first, shown, fields.len).at(.top_right, .px(-3), .none).fillHeight());
        return rows;
    }

    fn compose(self: *const Nfc, ui: *kit.Ui) void {
        const draft = &self.draft;
        const editor = draft.editor();
        const is_long = draft.fields()[draft.focus].is_long;
        const below = switch (self.draft_problem) {
            .none => line(ui, draft.help(), .text),
            .field => |text| line(ui, text, .highlight),
            .size => |size| line(ui, ui.print("It has {d} bytes. A tag holds {d}.", .{ size, max_message }), .highlight),
        };
        ui.add(.{
            self.composeHeader(ui),
            if (is_long) ui.input(&editor.?.window, ">").grow() else self.composeRows(ui),
            if (is_long) below else ui.column().grow().justify(.end).child(below),
        });
        ui.focus = if (editor) |field_editor| &field_editor.window else null;
    }

    /// The keys in the bar. Those of the actions on Read are in its content.
    fn hints(self: *const Nfc) []const kit.widgets.Hint {
        var buffer: content.Buffer = undefined;
        const has_link = self.found == .tag and self.link(&buffer) != null;
        const has_records = self.recordCount() > 1;
        return switch (self.view_kind) {
            // The question gives its own.
            .read => if (self.asking_open or self.asking_drop)
                &.{}
            else if (has_records and has_link)
                &.{ .{ .key = "Ent", .action = "Open" }, .{ .key = "Z/C", .action = "Next" }, .{ .key = "Tab", .action = "Info" }, .{ .key = "Esc", .action = "Back" } }
            else if (has_records)
                &.{ .{ .key = "Z/C", .action = "Next" }, .{ .key = "Tab", .action = "Info" }, .{ .key = "Esc", .action = "Back" } }
            else if (has_link)
                &.{ .{ .key = "Ent", .action = "Open" }, .{ .key = "Tab", .action = "Info" }, .{ .key = "Esc", .action = "Back" } }
            else if (self.found == .tag)
                &.{ .{ .key = "Tab", .action = "Info" }, .{ .key = "Esc", .action = "Back" } }
            else if (self.reader == .simulated and self.sampleProblem() == null)
                &.{ .{ .key = "T", .action = "Tap" }, .{ .key = "Esc", .action = "Back" } }
            else
                &.{.{ .key = "Esc", .action = "Back" }},
            .info => &.{.{ .key = "Esc", .action = "Back" }},
            .music => &.{ .{ .key = "S", .action = "Share" }, .{ .key = "Tab", .action = "Info" }, .{ .key = "Esc", .action = "Back" } },
            .share => &.{ .{ .key = "F/X", .action = "Method" }, .{ .key = "Ent", .action = "Next" }, .{ .key = "Esc", .action = "Back" } },
            .write => switch (self.step) {
                .confirm => &.{ .{ .key = "Ent", .action = "Write" }, .{ .key = "Esc", .action = "Cancel" } },
                .done => &.{.{ .key = "Ent", .action = "Done" }},
                .failed, .removed => &.{ .{ .key = "Ent", .action = "Retry" }, .{ .key = "Esc", .action = "Back" } },
                .unknown => &.{ .{ .key = "Ent", .action = "Read" }, .{ .key = "Esc", .action = "Back" } },
                .too_small => &.{ .{ .key = "Ent", .action = "Share by Tap" }, .{ .key = "Esc", .action = "Back" } },
                .writing => &.{.{ .key = "Esc", .action = "Cancel" }},
                // The question gives its own.
                .overwrite => &.{},
                else => &.{.{ .key = "Esc", .action = "Back" }},
            },
            .tap => &.{.{ .key = "Esc", .action = "Cancel" }},
            .kinds => &.{ .{ .key = "F/X", .action = "Select" }, .{ .key = "Ent", .action = "Choose" }, .{ .key = "Esc", .action = "Back" } },
            .compose => if (self.asking_drop)
                &.{}
            else if (self.draft.fields().len == 1)
                &.{ .{ .key = "Ent", .action = "Share" }, .{ .key = "Esc", .action = "Back" } }
            else
                &.{ .{ .key = "Fn+F/X", .action = "Field" }, .{ .key = "Ent", .action = "Share" }, .{ .key = "Esc", .action = "Back" } },
        };
    }

    /// The keys that the hint bar doesn't show, for the help.
    fn help(self: *const Nfc, ui: *kit.Ui) void {
        // A simulated tag comes on T, as the first hint says until one was read.
        // Without sample tags it only does something for Share by Tap, where it is the phone.
        const taps = self.reader == .simulated and self.view_kind != .compose and (self.view_kind == .tap or self.sampleProblem() == null);
        if (taps and (self.view_kind != .read or self.found == .tag)) ui.help(&.{.{ .key = "T", .action = "Tap" }});
        switch (self.view_kind) {
            .read => {
                ui.help(&.{ .{ .key = "N", .action = "New Message" }, .{ .key = "S", .action = "Write or Share" } });
                if (self.found != .tag) return;
                if (self.recordCount() > 0) ui.help(&.{.{ .key = "E", .action = "Edit" }});
                if (self.maxScroll() > 0) ui.help(&.{.{ .key = "F/X", .action = "Scroll" }});
            },
            .music => ui.help(&.{.{ .key = "Tab", .action = "Info" }}),
            .info => ui.help(&.{.{ .key = "Tab", .action = "Back" }}),
            .compose => {
                ui.help(&.{.{ .key = "Ctrl+Spc", .action = "Input Language" }});
                if (self.draft.fields().len > 1) ui.help(&.{.{ .key = "Tab", .action = "Next Field" }});
                if (self.draft.editor() == null) ui.help(&.{.{ .key = "Z/C", .action = "Choose" }});
            },
            .kinds => {},
            .share => if (self.hasShareChoice()) ui.help(&.{.{ .key = "Z/C", .action = "One or All Records" }}),
            .write, .tap => {},
        }
    }

    pub fn view(self: *const Nfc, ui: *kit.Ui) void {
        ui.title(switch (self.view_kind) {
            .read => "NFC / Read",
            .info => "NFC / Tag",
            .music => "NFC / Music",
            .share => "NFC / Share",
            .write => "NFC / Write",
            .tap => "NFC / Tap",
            .kinds => "NFC / New",
            .compose => ui.print("NFC / {s} {s}", .{ if (self.draft.is_new) "New" else "Edit", if (self.draft.editor()) |editor| editor.window.language().label() else "" }),
        });
        // The prompt gives its own.
        if (!self.password.isOpen()) ui.hints(self.hints());
        self.help(ui);
        switch (self.view_kind) {
            .read => self.read(ui),
            .info => self.info(ui),
            .music => self.musicCard(ui),
            .share => self.shareMethods(ui),
            .write => self.writeTag(ui),
            .tap => self.tapCard(ui),
            .kinds => self.kinds(ui),
            .compose => self.compose(ui),
        }
        const asks = switch (self.view_kind) {
            .read => self.asking_open or self.asking_drop,
            .compose => self.asking_drop,
            .write => self.step == .overwrite,
            else => false,
        };
        if (asks) {
            ui.focus = null;
            ui.confirmation(&self.question);
        }
        if (self.notice_left_ms > 0) ui.notification(self.notice[0..self.notice_len]);
    }

    /// The whole frame, for the snapshots, which draw NFC outside the runtime.
    pub fn render(self: *const Nfc, canvas: *kit.Canvas, context: kit.Context) void {
        kit.ui.draw(self, canvas, context);
    }

    /// The screen in a given state, for the pictures of the documents: the tag on the reader is
    /// read, then Share, Write or the card start as if their keys had been pressed.
    pub fn showing(io: std.Io, reader: Reader, library: []const u8, shown_view: View) Nfc {
        var nfc: Nfc = .{ .io = io, .reader = reader, .library = library };
        if (reader.isPresent()) nfc.readTag();
        switch (shown_view) {
            .read, .music => {},
            .info => _ = nfc.handleKey(.{ .key = .{ .named = .tab }, .down = true }),
            .share, .write, .tap => {
                nfc.startShare();
                if (shown_view == .tap) nfc.method = .tap;
                if (shown_view != .share) nfc.choose();
            },
            .kinds => _ = nfc.handleKey(.{ .key = .{ .character = 'n' }, .down = true }),
            .compose => {
                nfc.openDraft(.text);
                nfc.typeText("Doors open at 6");
            },
        }
        return nfc;
    }

    /// Types into the form, for the pictures and the tests.
    pub fn typeText(self: *Nfc, text: []const u8) void {
        for (text) |character| for ([_]bool{ true, false }) |is_down| {
            _ = self.handleKey(.{ .key = if (character == ' ') .{ .named = .space } else .{ .character = character }, .down = is_down });
        };
    }

    /// Opens the form for the record that shows, or for a new one, with the keys on a field.
    pub fn showDraft(self: *Nfc, kind: ?drafts.Kind, index: usize) void {
        self.openDraft(kind);
        self.draft.moveTo(index);
    }

    /// Asks for the password, with some of it typed, for the pictures.
    pub fn showPassword(self: *Nfc) void {
        self.askPassword(.{ .user = "sample" });
        self.password.showTyped(false);
    }

    /// Asks to open the link on the reader, with Open focused, for the pictures.
    pub fn showOpenQuestion(self: *Nfc) void {
        self.askOpen();
        self.question.selected = .confirm;
    }

    /// Holds a sample tag to the simulated reader in Write, for the pictures: a blank one asks
    /// to confirm, and any other whether to overwrite it.
    pub fn showConfirm(self: *Nfc, name: []const u8) void {
        if (self.reader != .simulated) return;
        const simulator = self.reader.simulated;
        for (simulator.images[0..simulator.count], 0..) |*image, index| if (std.mem.eql(u8, image.name(), name)) {
            simulator.remove();
            simulator.tap(index);
            self.poll();
            return;
        };
    }
};

// The tests: the sample tags and library, a simulated reader, and every rule of the screens.

var test_simulator: readers.Simulator = .{};
var test_originals: readers.Simulator = .{};
var test_copy: readers.Simulator = .{};
var test_screen: Nfc = undefined;
var test_leaving: Nfc = undefined;
var test_canvas: kit.Canvas = .{};
var test_plan: type2.Plan = .{};
var test_message: [type2.max_bytes]u8 = undefined;
var test_paths: [2][1024]u8 = undefined;

/// The sample folder, from the app's folder or from the repository's.
fn samplePath(relative: []const u8, buffer: *[1024]u8) []const u8 {
    for ([_][]const u8{ "sample/", "apps/nfc/sample/", "../sample/" }) |prefix| {
        var joined: [256]u8 = undefined;
        const path = std.fmt.bufPrint(&joined, "{s}{s}", .{ prefix, relative }) catch unreachable;
        const length = std.Io.Dir.cwd().realPathFile(std.testing.io, path, buffer) catch continue;
        return buffer[0..length];
    }
    @panic("no sample folder");
}

/// The simulator with the sample tags, and a screen that reads them.
fn startSamples() *Nfc {
    test_simulator = .{};
    test_simulator.load(std.testing.io, samplePath("tags", &test_paths[0]));
    test_originals = test_simulator;
    // No browser opens in the tests, even when random keys answer Open.
    test_screen = .{ .io = std.testing.io, .reader = .{ .simulated = &test_simulator }, .library = samplePath("music", &test_paths[1]), .opener = "qubix-no-such-program" };
    return &test_screen;
}

fn tapSample(screen: *Nfc, name: []const u8) void {
    for (test_simulator.images[0..test_simulator.count], 0..) |*image, index| {
        if (std.mem.eql(u8, image.name(), name)) {
            test_simulator.remove();
            test_simulator.tap(index);
            screen.poll();
            return;
        }
    }
    @panic("no such sample");
}

fn press(screen: *Nfc, key: @FieldType(kit.KeyEvent, "key")) kit.Action {
    return screen.handleKey(.{ .key = key, .down = true });
}

fn pressCharacter(screen: *Nfc, character: u8) kit.Action {
    return press(screen, .{ .character = character });
}

fn pressNamed(screen: *Nfc, named: kit.NamedKey) kit.Action {
    return press(screen, .{ .named = named });
}

fn imageOf(name: []const u8) *readers.Image {
    for (test_simulator.images[0..test_simulator.count]) |*image| if (std.mem.eql(u8, image.name(), name)) return image;
    @panic("no such sample");
}

fn messageOf(image: *const readers.Image) []const u8 {
    const memory = image.memory[0..image.len];
    return type2.message(memory, type2.read(memory) catch return "", &test_message);
}

/// Why the largest tag can't take the message to share, or nothing.
fn type2ProblemOf(screen: *const Nfc) ?type2.PlanError {
    var memory: [type2.max_bytes]u8 = undefined;
    const blank = type2.blank(.ntag216, .{ 0x04, 0, 0, 0, 0, 0, 0x0D }, &memory);
    type2.plan(blank, type2.read(blank) catch unreachable, screen.shareMessage(), &test_plan) catch |err| return err;
    return null;
}

fn renderBoth(screen: *const Nfc) void {
    for ([_]kit.BuiltInTheme{ .default, .orange }) |name| {
        const theme = name.load();
        screen.render(&test_canvas, .{ .theme = &theme, .status = .{} });
    }
}

/// As if the system opened the app for this example of its tour, or for none with "".
fn setExample(name: []const u8) !void {
    var environment: std.process.Environ.Map = .init(std.testing.allocator);
    defer environment.deinit();
    try environment.put("QUBIX_EXAMPLE", name);
    kit.example.load(null, &environment);
}

/// The help on Fn+H has this key beside the hints, and no key twice.
fn expectHelp(subject: anytype, key: []const u8) !void {
    const theme = kit.BuiltInTheme.default.load();
    var ui: kit.Ui = .begin(&test_canvas, .{ .theme = &theme, .status = .{} });
    kit.ui.build(&ui, subject);
    var keys: [32][]const u8 = undefined;
    var count: usize = 0;
    var found = false;
    for ([_][]const kit.widgets.Hint{ ui.hint_buffer[0..ui.hint_count], ui.help_buffer[0..ui.help_count] }, 0..) |list, part| for (list) |hint| {
        for (keys[0..count]) |other| try std.testing.expect(!std.mem.eql(u8, other, hint.key));
        keys[count] = hint.key;
        count += 1;
        if (part == 1 and std.mem.eql(u8, hint.key, key)) found = true;
    };
    try std.testing.expect(found);
}

/// Lays out a frame and checks that every text shows whole and every part has its place.
fn expectWhole(screen: *const Nfc) !void {
    const theme = kit.BuiltInTheme.default.load();
    var ui: kit.Ui = .begin(&test_canvas, .{ .theme = &theme, .status = .{} });
    screen.view(&ui);
    ui.end();
    try std.testing.expectEqual(null, ui.problem);
    for (0..ui.count) |index| {
        const element = ui.element(@intCast(index));
        if (element.content != .text) continue;
        // The header has only the start of a message, as Read shows it whole.
        if (std.mem.indexOf(u8, screen.shareMessage(), element.content.text[@min(element.content.text.len, 12)..]) != null) continue;
        if (element.resolved.font.face().measure(element.content.text) <= element.rect.w or element.style.wrap) continue;
        std.debug.print("cut: {s}\n", .{element.content.text});
        return error.Cut;
    }
}

/// Whether a frame has a text with this in it.
fn shows(screen: *const Nfc, text: []const u8) bool {
    const theme = kit.BuiltInTheme.default.load();
    var ui: kit.Ui = .begin(&test_canvas, .{ .theme = &theme, .status = .{} });
    screen.view(&ui);
    ui.end();
    for (0..ui.count) |index| {
        const element = ui.element(@intCast(index));
        if (element.content == .text and std.mem.indexOf(u8, element.content.text, text) != null) return true;
    }
    return false;
}

/// Starts a new text with the keys, as far as Share.
fn shareNote(screen: *Nfc, text: []const u8) void {
    _ = pressCharacter(screen, 'n');
    _ = pressNamed(screen, .enter);
    screen.typeText(text);
    _ = pressNamed(screen, .enter);
}

/// Writes the message read from one sample to another, as the keys do.
fn writeTo(screen: *Nfc, target: []const u8) void {
    _ = pressCharacter(screen, 's');
    screen.method = .write;
    _ = pressNamed(screen, .enter);
    tapSample(screen, target);
    if (screen.step != .confirm) return;
    _ = pressNamed(screen, .enter);
    while (screen.step == .writing) screen.tick(40);
}

test "without sample tags NFC says why, doesn't offer T, and New and Share still work" {
    const screen = startSamples();
    try std.testing.expect(shows(screen, "Hold a tag near the cap."));
    try std.testing.expectEqualStrings("Tap", screen.hints()[0].action);
    test_simulator = .{ .state = .missing };
    try std.testing.expect(shows(screen, "There are no sample tags."));
    try std.testing.expect(!shows(screen, "Hold a tag near the cap."));
    try std.testing.expectEqualStrings("Back", screen.hints()[0].action);
    _ = pressCharacter(screen, 't');
    try std.testing.expect(shows(screen, "There are no sample tags."));
    renderBoth(screen);
    _ = pressCharacter(screen, 'n');
    try std.testing.expectEqual(.kinds, screen.view_kind);
}

test "a name that is too long in the file field has its own words" {
    const screen = startSamples();
    test_simulator.is_field_long = true;
    try std.testing.expect(shows(screen, "No sample tag has that name."));
    try std.testing.expect(!shows(screen, "Hold a tag near the cap."));
    try expectWhole(screen);
    renderBoth(screen);
}

test "a tag with more memory than NFC reads says that it isn't writable" {
    const screen = startSamples();
    const image = imageOf("01-note.tag");
    var memory: [type2.max_bytes]u8 = undefined;
    const large = type2.blank(.ntag216, .{ 0x04, 0, 0, 0, 0, 0, 0x0E }, &memory);
    large[14] = 0x80;
    @memcpy(image.memory[0..large.len], large);
    image.len = large.len;
    try std.testing.expectEqualStrings("Not Writable", accessOf(try type2.read(large)));
    shareNote(screen, "hello");
    _ = pressNamed(screen, .enter);
    tapSample(screen, "01-note.tag");
    try std.testing.expect(screen.step != .writing and screen.step != .confirm);
    screen.tick(40);
    try std.testing.expectEqualSlices(u8, large, image.memory[0..image.len]);
}

test "Write doesn't ask for a tag when there are no sample tags, and takes one that comes later" {
    if (@import("builtin").os.tag == .windows) return error.SkipZigTest;
    const io = std.testing.io;
    var directory = std.testing.tmpDir(.{});
    defer directory.cleanup();
    var home_buffer: [std.fs.max_path_bytes]u8 = undefined;
    const screen = startSamples();
    test_simulator = .{};
    test_simulator.load(io, home_buffer[0..try directory.dir.realPath(io, &home_buffer)]);
    shareNote(screen, "hello");
    _ = pressNamed(screen, .enter);
    try std.testing.expect(screen.view_kind == .write and screen.step == .waiting);
    try std.testing.expect(shows(screen, "There are no sample tags.") and shows(screen, "The folder has no .tag file."));
    try std.testing.expect(!shows(screen, "Hold a tag near the cap.") and !shows(screen, "Waiting for a Tag"));
    renderBoth(screen);
    // Esc keeps the message, and Share by Tap works.
    _ = pressNamed(screen, .esc);
    try std.testing.expectEqual(.share, screen.view_kind);
    try std.testing.expect(screen.share_len > 0);
    _ = pressNamed(screen, .down);
    _ = pressNamed(screen, .enter);
    try std.testing.expectEqual(.tap, screen.view_kind);
    _ = pressNamed(screen, .esc);
    // A tag that comes while Write waits is asked about like any other.
    screen.method = .write;
    _ = pressNamed(screen, .enter);
    try std.testing.expect(screen.view_kind == .write and screen.step == .waiting);
    var samples = try std.Io.Dir.cwd().openDir(io, samplePath("tags", &test_paths[0]), .{});
    defer samples.close(io);
    var image: [4096]u8 = undefined;
    try directory.dir.writeFile(io, .{ .sub_path = "new.tag", .data = try samples.readFile(io, "01-note.tag", &image) });
    try directory.dir.writeFile(io, .{ .sub_path = "field", .data = "new.tag" });
    screen.poll();
    try std.testing.expectEqual(.overwrite, screen.step);
    try std.testing.expect(!shows(screen, "There are no sample tags."));
}

test "long Chinese text wraps between characters, by the cells they take" {
    // 30 characters of three bytes and two cells: 18 fit in 37 cells.
    var text: [30 * 3]u8 = undefined;
    for (0..30) |index| text[index * 3 ..][0..3].* = "\u{4f60}".*;
    var lines: Lines = .{};
    lines.wrap("", &text, line_chars);
    try std.testing.expectEqual(2, lines.count);
    try std.testing.expectEqual(18 * 3, lines.items[0].value.len);
    try std.testing.expectEqual(12 * 3, lines.items[1].value.len);
    for (lines.items[0..lines.count]) |each| {
        try std.testing.expect(std.unicode.utf8ValidateSlice(each.value));
        try std.testing.expect(kit.mono.measure(each.value) <= line_width);
    }
    // 14 characters take 42 bytes but only 28 cells, so they stay beside a label.
    lines = .{};
    lines.field("Name", text[0 .. 14 * 3]);
    try std.testing.expectEqual(1, lines.count);
    lines = .{};
    lines.field("Name", text[0 .. 16 * 3]);
    try std.testing.expectEqual(2, lines.count);
}

test "a broken record names its problem in plain words" {
    // A text record whose first byte says UTF-16, and a map pin off the globe.
    for ([_]struct { ndef.Record, []const u8 }{
        .{ .{ .tnf = .well_known, .type = "T", .payload = &.{ 0x82, 'e', 'n', 0, 'A' } }, "Not UTF-8 Text" },
        .{ .{ .tnf = .well_known, .type = "U", .payload = "\x00geo:91.0,0.0" }, "Not a Place on the Map" },
    }) |case| {
        var bytes: [64]u8 = undefined;
        const message = try ndef.write(&.{case[0]}, &bytes);
        var buffer: content.Buffer = undefined;
        var lines: Lines = .{};
        messageLines(content.classify(try ndef.parse(message), &buffer), &lines);
        const last = lines.items[lines.count - 1];
        try std.testing.expectEqualStrings("Problem", last.label);
        try std.testing.expectEqualStrings(case[1], last.value);
    }
}

test "every kind is read, then shared by writing and by tap, record for record" {
    const screen = startSamples();
    for ([_][]const u8{ "01-note.tag", "02-link.tag", "03-contact.tag", "04-pin.tag", "05-event.tag" }) |source| {
        test_simulator = test_originals;
        tapSample(screen, source);
        try std.testing.expectEqual(View.read, screen.view_kind);
        const original = messageOf(imageOf(source));
        try std.testing.expect(original.len > 0);
        renderBoth(screen);

        writeTo(screen, "09-blank-ntag216.tag");
        try std.testing.expectEqual(Step.done, screen.step);
        renderBoth(screen);
        const written = messageOf(imageOf("09-blank-ntag216.tag"));
        try std.testing.expectEqualSlices(u8, original, written);
        // The same kind and fields, the event's time zone included.
        var a: content.Buffer = undefined;
        var b: content.Buffer = undefined;
        const before = content.classify(try ndef.parse(original), &a);
        const after = content.classify(try ndef.parse(written), &b);
        try std.testing.expectEqualStrings(before.label(), after.label());
        _ = pressNamed(screen, .enter);
        try std.testing.expectEqual(Note.written, screen.note);

        screen.method = .tap;
        _ = pressNamed(screen, .enter);
        try std.testing.expectEqual(View.tap, screen.view_kind);
        try std.testing.expectEqualSlices(u8, original, test_simulator.card().?);
        renderBoth(screen);
        test_simulator.phoneRead(.read_complete);
        screen.tick(100);
        try std.testing.expectEqual(Note.card_read, screen.note);
        try std.testing.expectEqual(null, test_simulator.card());
        _ = pressNamed(screen, .esc);
        try std.testing.expectEqual(View.read, screen.view_kind);
    }
}

test "a message is made without a tag and without a reader, which only Share asks for" {
    test_screen = .{ .io = std.testing.io };
    const screen = &test_screen;
    renderBoth(screen);
    // S has nothing to share, so it offers to make something.
    _ = pressCharacter(screen, 's');
    try std.testing.expectEqual(View.kinds, screen.view_kind);
    try std.testing.expect(screen.has_nothing);
    renderBoth(screen);
    _ = pressNamed(screen, .esc);
    shareNote(screen, "Doors open at 6");
    try std.testing.expectEqual(View.share, screen.view_kind);
    for ([_]Method{ .write, .tap }) |method| {
        screen.note = .choose;
        screen.method = method;
        _ = pressNamed(screen, .enter);
        try std.testing.expectEqual(View.share, screen.view_kind);
        try std.testing.expectEqual(Note.no_reader, screen.note);
        renderBoth(screen);
    }
}

test "a held Enter doesn't confirm a write" {
    const screen = startSamples();
    tapSample(screen, "01-note.tag");
    _ = pressCharacter(screen, 's');
    _ = pressNamed(screen, .enter);
    tapSample(screen, "09-blank-ntag216.tag");
    try std.testing.expectEqual(Step.confirm, screen.step);
    _ = screen.handleKey(.{ .key = .{ .named = .enter }, .down = true, .repeat = true });
    try std.testing.expectEqual(Step.confirm, screen.step);
    _ = pressNamed(screen, .enter);
    try std.testing.expectEqual(Step.writing, screen.step);
}

test "a read-only, too small or unreadable tag, and one that has the same, stays unchanged" {
    const screen = startSamples();
    for ([_]struct { []const u8, []const u8, Step }{
        .{ "02-link.tag", "02-link.tag", .same },
        .{ "01-note.tag", "02-link.tag", .read_only },
        .{ "05-event.tag", "08-blank-ntag213.tag", .too_small },
        .{ "01-note.tag", "10-unreadable.tag", .unreadable },
    }) |case| {
        test_simulator = test_originals;
        screen.view_kind = .read;
        tapSample(screen, case[0]);
        const before = imageOf(case[1]).*;
        writeTo(screen, case[1]);
        try std.testing.expectEqual(case[2], screen.step);
        renderBoth(screen);
        try std.testing.expectEqualSlices(u8, before.memory[0..before.len], imageOf(case[1]).memory[0..before.len]);
        _ = pressNamed(screen, .esc);
        try std.testing.expectEqual(View.share, screen.view_kind);
    }
}

test "a message too large for the tag is offered by tap instead" {
    const screen = startSamples();
    tapSample(screen, "05-event.tag");
    writeTo(screen, "08-blank-ntag213.tag");
    try std.testing.expectEqual(Step.too_small, screen.step);
    _ = pressNamed(screen, .enter);
    try std.testing.expectEqual(View.tap, screen.view_kind);
    try std.testing.expectEqualSlices(u8, messageOf(imageOf("05-event.tag")), test_simulator.card().?);
    const small = imageOf("08-blank-ntag213.tag");
    try std.testing.expect((try type2.read(small.memory[0..small.len])).isBlank());
    renderBoth(screen);
    _ = pressNamed(screen, .esc);
    try std.testing.expectEqual(Note.card_cancelled, screen.note);
}

/// Ticks until the opener has ended, as the runtime would.
fn waitForOpener(screen: *Nfc) void {
    for (0..2000) |_| {
        if (screen.opening == null) return;
        screen.tick(50);
        std.testing.io.sleep(.fromMilliseconds(5), .awake) catch {};
    }
}

fn noticeOf(screen: *const Nfc) []const u8 {
    return screen.notice[0..screen.notice_len];
}

test "Enter on a link asks with its whole address, and Cancel or Esc open nothing" {
    const screen = startSamples();
    tapSample(screen, "02-link.tag");
    _ = pressNamed(screen, .enter);
    try std.testing.expect(screen.asking_open);
    try std.testing.expectEqualStrings("https://example.org/events/open-day", screen.address[0..screen.address_len]);
    renderBoth(screen);
    // Cancel has the focus, so a second Enter opens nothing.
    _ = pressNamed(screen, .enter);
    try std.testing.expect(!screen.asking_open);
    try std.testing.expectEqual(null, screen.opening);
    _ = pressNamed(screen, .enter);
    _ = pressCharacter(screen, 'c');
    try std.testing.expectEqual(kit.Action.none, pressNamed(screen, .esc));
    try std.testing.expect(!screen.asking_open);
    try std.testing.expectEqual(View.read, screen.view_kind);
    try std.testing.expectEqual(null, screen.opening);
    // Other kinds have nothing to open.
    tapSample(screen, "04-pin.tag");
    _ = pressNamed(screen, .enter);
    try std.testing.expect(!screen.asking_open);
    // Without a browser, Open says so.
    tapSample(screen, "02-link.tag");
    screen.opener = "qubix-no-such-program";
    _ = pressNamed(screen, .enter);
    _ = pressCharacter(screen, 'c');
    _ = pressNamed(screen, .enter);
    waitForOpener(screen);
    try std.testing.expectEqualStrings("No browser is found without qubix-no-such-program.", noticeOf(screen));
    renderBoth(screen);
    // A long sentence stays longer than a short one, and then it goes.
    try std.testing.expect(screen.notice_left_ms > notice_ms);
    screen.tick(screen.notice_left_ms);
    try std.testing.expectEqual(0, screen.notice_left_ms);
}

test "the Enter that asks answers nothing, and the question keeps every key until answered" {
    const screen = startSamples();
    tapSample(screen, "02-link.tag");
    _ = pressNamed(screen, .enter);
    try std.testing.expect(screen.asking_open);
    try std.testing.expectEqual(.cancel, screen.question.selected);
    _ = pressCharacter(screen, 'c');
    // The Enter that asked, held and let go, opens nothing; S, N and Tab reach nothing behind.
    _ = screen.handleKey(.{ .key = .{ .named = .enter }, .down = true, .repeat = true });
    _ = screen.handleKey(.{ .key = .{ .named = .enter }, .down = false });
    for ("snfe") |character| _ = pressCharacter(screen, character);
    _ = pressNamed(screen, .tab);
    try std.testing.expect(screen.asking_open);
    try std.testing.expectEqual(View.read, screen.view_kind);
    try std.testing.expectEqual(null, screen.opening);
    // Esc cancels with Open selected.
    try std.testing.expectEqual(kit.Action.none, pressNamed(screen, .esc));
    try std.testing.expect(!screen.asking_open);
    try std.testing.expectEqual(null, screen.opening);
}

test "Open hands the whole address to the opener, and says how it went" {
    if (@import("builtin").os.tag == .windows) return error.SkipZigTest;
    const screen = startSamples();
    tapSample(screen, "02-link.tag");
    for ([_]struct { []const u8, []const u8 }{
        .{ "echo", "The link is open in the browser." },
        .{ "false", "No browser could open it." },
    }) |case| {
        screen.opener = case[0];
        _ = pressNamed(screen, .enter);
        _ = pressCharacter(screen, 'c');
        _ = pressNamed(screen, .enter);
        try std.testing.expect(screen.opening != null);
        try std.testing.expectEqualStrings("The browser opens the link.", noticeOf(screen));
        // A second Enter while it opens asks nothing.
        _ = pressNamed(screen, .enter);
        try std.testing.expect(!screen.asking_open);
        waitForOpener(screen);
        try std.testing.expectEqualStrings(case[1], noticeOf(screen));
    }
    try std.testing.expect(std.mem.startsWith(u8, &screen.opening_output, "https://example.org/events/open-day\n"));
}

/// Holds a tag with one link to the reader: a blank NTAG216 with the link planned onto it. A
/// second call replaces the first tag.
fn tapLink(screen: *Nfc, uri: []const u8) !void {
    var memory: [type2.max_bytes]u8 = undefined;
    const blank = type2.blank(.ntag216, .{ 0x04, 0, 0, 0, 0, 0, 0x0C }, &memory);
    var bytes: [512]u8 = undefined;
    try type2.plan(blank, try type2.read(blank), try content.uriMessage(uri, &bytes), &test_plan);
    const image = test_plan.image[0..test_plan.length];
    const index = for (test_simulator.images[0..test_simulator.count], 0..) |*each, at| {
        if (!std.mem.eql(u8, each.name(), "link.tag")) continue;
        @memcpy(each.memory[0..image.len], image);
        each.len = image.len;
        break at;
    } else test_simulator.add("link.tag", image) orelse return error.TooManyTags;
    test_simulator.remove();
    test_simulator.tap(index);
    screen.poll();
}

/// Lays out a frame and checks that the hint bar holds every hint the screen gives.
fn expectHintsFit(screen: *const Nfc) !void {
    const theme = kit.BuiltInTheme.default.load();
    var ui: kit.Ui = .begin(&test_canvas, .{ .theme = &theme, .status = .{} });
    screen.view(&ui);
    ui.end();
    try std.testing.expectEqual(screen.hints().len, ui.fittingHints().len);
}

/// Lays out a frame and checks that the question lies between the bars, so that no line of
/// it is cut.
fn expectQuestionFits(screen: *const Nfc) !void {
    const theme = kit.BuiltInTheme.default.load();
    var ui: kit.Ui = .begin(&test_canvas, .{ .theme = &theme, .status = .{} });
    screen.view(&ui);
    ui.end();
    try std.testing.expect(ui.overlay_count > 0);
    const box = ui.element(ui.overlays[0].index).rect;
    const room = kit.widgets.content;
    try std.testing.expect(box.x >= 0 and box.x + box.w <= room.w);
    try std.testing.expect(box.y >= room.y and box.y + box.h <= room.y + room.h);
}

test "only an http or https link is opened, and other URIs are only shown" {
    const screen = startSamples();
    for ([_][]const u8{ "file:///etc/passwd", "tel:+10000000000", "-x", "https://example.org/a b" }) |uri| {
        try tapLink(screen, uri);
        try std.testing.expectEqual(Found.tag, screen.found);
        _ = pressNamed(screen, .enter);
        try std.testing.expect(!screen.asking_open);
        try std.testing.expectEqual(null, screen.opening);
        for (screen.hints()) |hint| try std.testing.expect(!std.mem.eql(u8, hint.action, "open"));
        renderBoth(screen);
    }
    for ([_][]const u8{ "http://example.org/", "HTTPS://example.org/guide" }) |uri| {
        try tapLink(screen, uri);
        try expectHintsFit(screen);
        _ = pressNamed(screen, .enter);
        try std.testing.expect(screen.asking_open);
        try std.testing.expectEqualStrings(uri, screen.address[0..screen.address_len]);
        _ = pressNamed(screen, .esc);
    }
}

test "an address of 150 bytes is asked about whole, and a longer one isn't opened" {
    const screen = startSamples();
    tapSample(screen, "11-long-link.tag");
    _ = pressNamed(screen, .enter);
    try std.testing.expect(screen.asking_open);
    try std.testing.expectEqual(max_address, screen.address_len);
    try std.testing.expect(std.mem.indexOfScalar(u8, screen.address[0..screen.address_len], ' ') == null);
    try expectQuestionFits(screen);
    _ = pressCharacter(screen, 'c');
    try expectQuestionFits(screen);
    renderBoth(screen);
    _ = pressNamed(screen, .esc);

    var longer: [max_address + 1]u8 = undefined;
    @memcpy(longer[0..max_address], screen.address[0..max_address]);
    longer[max_address] = 'x';
    try tapLink(screen, &longer);
    _ = pressNamed(screen, .enter);
    try std.testing.expect(!screen.asking_open);
    try std.testing.expectEqual(null, screen.opening);
    try std.testing.expectEqualStrings("The address is too long to open.", noticeOf(screen));
    renderBoth(screen);

    // Every shorter one fits too, however its lines fall.
    for ("https://x".len..max_address) |length| {
        try tapLink(screen, longer[0..length]);
        _ = pressNamed(screen, .enter);
        try std.testing.expect(screen.asking_open);
        try expectQuestionFits(screen);
        _ = pressNamed(screen, .esc);
    }
}

test "an opener that doesn't answer in 10 seconds is stopped" {
    if (@import("builtin").os.tag == .windows) return error.SkipZigTest;
    const io = std.testing.io;
    var directory = std.testing.tmpDir(.{});
    defer directory.cleanup();
    // A stand-in for xdg-open that never answers.
    try directory.dir.writeFile(io, .{ .sub_path = "slow", .data = "#!/bin/sh\nexec sleep 30\n", .flags = .{ .permissions = .executable_file } });
    var path: [256]u8 = undefined;
    const screen = startSamples();
    screen.opener = try std.fmt.bufPrint(&path, ".zig-cache/tmp/{s}/slow", .{directory.sub_path});
    tapSample(screen, "02-link.tag");
    _ = pressNamed(screen, .enter);
    _ = pressCharacter(screen, 'c');
    _ = pressNamed(screen, .enter);
    try std.testing.expect(screen.opening != null);
    screen.tick(open_timeout_ms - 50);
    try std.testing.expect(screen.opening != null);
    try std.testing.expectEqualStrings("The browser opens the link.", noticeOf(screen));
    screen.tick(50);
    try std.testing.expectEqual(null, screen.opening);
    try std.testing.expectEqualStrings("The browser didn't answer.", noticeOf(screen));
}

test "a cancelled write changes nothing, before or while writing" {
    const screen = startSamples();
    tapSample(screen, "05-event.tag");
    _ = pressCharacter(screen, 's');
    for ([_]usize{ 0, 1, 3 }) |ticks| {
        test_simulator.images[8] = test_originals.images[8];
        const before = imageOf("09-blank-ntag216.tag").*;
        screen.method = .write;
        _ = pressNamed(screen, .enter);
        tapSample(screen, "09-blank-ntag216.tag");
        try std.testing.expectEqual(Step.confirm, screen.step);
        if (ticks > 0) _ = pressNamed(screen, .enter);
        for (0..ticks) |_| screen.tick(40);
        if (ticks > 0) try std.testing.expectEqual(Step.writing, screen.step);
        _ = pressNamed(screen, .esc);
        try std.testing.expectEqual(Note.write_cancelled, screen.note);
        try std.testing.expectEqualSlices(u8, before.memory[0..before.len], imageOf("09-blank-ntag216.tag").memory[0..before.len]);
    }
}

test "a tag taken away while writing is left empty, and a failed check says so" {
    const screen = startSamples();
    tapSample(screen, "05-event.tag");
    _ = pressCharacter(screen, 's');
    _ = pressNamed(screen, .enter);
    tapSample(screen, "09-blank-ntag216.tag");
    _ = pressNamed(screen, .enter);
    screen.tick(40);
    screen.tick(40);
    test_simulator.remove();
    screen.tick(40);
    try std.testing.expectEqual(Step.removed, screen.step);
    renderBoth(screen);
    const image = imageOf("09-blank-ntag216.tag");
    try std.testing.expect((try type2.read(image.memory[0..image.len])).isEmpty());

    // Enter tries again; this time the tag keeps what it is given wrong.
    _ = pressNamed(screen, .enter);
    try std.testing.expectEqual(Step.waiting, screen.step);
    test_simulator.garble_writes = true;
    tapSample(screen, "09-blank-ntag216.tag");
    _ = pressNamed(screen, .enter);
    while (screen.step == .writing) screen.tick(40);
    try std.testing.expectEqual(Step.failed, screen.step);
    renderBoth(screen);
    // Enter looks at the tag that is still there, and asks again. What it holds isn't known now.
    _ = pressNamed(screen, .enter);
    try std.testing.expectEqual(Step.overwrite, screen.step);
}

test "a tag with several records shows each, and Share says what it copies" {
    const screen = startSamples();
    tapSample(screen, "13-three-records.tag");
    const whole = messageOf(imageOf("13-three-records.tag"));
    var buffer: content.Buffer = undefined;
    try std.testing.expectEqualStrings("Open 9 to 6", (try noteOf(whole, &buffer)).text);
    try expectHintsFit(screen);
    try expectHelp(screen, "N");
    // The shown record is what Share takes, alone.
    _ = pressCharacter(screen, 's');
    try std.testing.expectEqualStrings("Open 9 to 6", (try noteOf(screen.shareMessage(), &buffer)).text);
    try std.testing.expectEqual(1, (try ndef.parse(screen.shareMessage())).count);
    try expectHintsFit(screen);
    renderBoth(screen);
    _ = pressNamed(screen, .esc);
    // C goes on to the link, which Enter opens, and to the second note. There it ends.
    _ = pressCharacter(screen, 'c');
    try expectHintsFit(screen);
    renderBoth(screen);
    _ = pressNamed(screen, .enter);
    try std.testing.expect(screen.asking_open);
    _ = pressNamed(screen, .esc);
    for (0..2) |_| _ = pressNamed(screen, .right);
    try std.testing.expectEqual(2, screen.record);
    _ = pressCharacter(screen, 's');
    try std.testing.expectEqualStrings("Draft: closed on Monday", (try noteOf(screen.shareMessage(), &buffer)).text);
    // C takes the whole tag, byte for byte, and Z the record again.
    _ = pressCharacter(screen, 'c');
    try std.testing.expectEqualSlices(u8, whole, screen.shareMessage());
    try expectHintsFit(screen);
    renderBoth(screen);
    _ = pressCharacter(screen, 'z');
    try std.testing.expectEqual(1, (try ndef.parse(screen.shareMessage())).count);
    _ = pressCharacter(screen, 'c');
    _ = pressNamed(screen, .enter);
    tapSample(screen, "08-blank-ntag213.tag");
    renderBoth(screen);
    _ = pressNamed(screen, .enter);
    while (screen.step == .writing) screen.tick(40);
    try std.testing.expectEqual(Step.done, screen.step);
    try std.testing.expectEqualSlices(u8, whole, messageOf(imageOf("08-blank-ntag213.tag")));
    // A tag with one record is shared as it is, and offers no choice.
    _ = pressNamed(screen, .enter);
    _ = pressNamed(screen, .esc);
    tapSample(screen, "02-link.tag");
    _ = pressCharacter(screen, 's');
    _ = pressCharacter(screen, 'c');
    try std.testing.expect(!screen.takes_all);
    try std.testing.expectEqualSlices(u8, messageOf(imageOf("02-link.tag")), screen.shareMessage());
}

test "a lost check says that the result is unknown, and reading the tag again settles it" {
    const chips = @import("st25r3916.zig");
    const Case = struct { is_written: bool, step: Step };
    // The tag leaves before the last page, or right after it. The chip can't tell which.
    for ([_]Case{ .{ .is_written = false, .step = .removed }, .{ .is_written = true, .step = .done } }) |case| {
        var chip: chips.FakeChip = .{};
        var device = try chips.startFake(&chip);
        var buffer: [type2.max_bytes]u8 = undefined;
        chip.memory = type2.blank(.ntag213, chip.uid, &buffer);
        test_screen = .{ .io = std.testing.io, .reader = .{ .device = &device } };
        const screen = &test_screen;
        screen.poll();
        shareNote(screen, "Hi");
        // The blank tag is still here, so Write looks at it at once.
        _ = pressNamed(screen, .enter);
        try std.testing.expectEqual(Step.confirm, screen.step);
        _ = pressNamed(screen, .enter);
        try std.testing.expectEqual(Step.writing, screen.step);
        chip.writes_left = screen.plan.count - @intFromBool(!case.is_written);
        while (screen.step == .writing) screen.tick(40);
        try std.testing.expectEqual(Step.unknown, screen.step);
        renderBoth(screen);
        // Esc doesn't claim more, on a copy of the screen.
        test_leaving = screen.*;
        _ = pressNamed(&test_leaving, .esc);
        try std.testing.expectEqual(Note.write_unknown, test_leaving.note);
        renderBoth(&test_leaving);
        // Another tag settles nothing, and gets nothing written.
        const memory = chip.memory.?;
        const uid = chip.uid;
        var other: [type2.max_bytes]u8 = undefined;
        chip.uid[6] = 0x77;
        chip.memory = type2.blank(.ntag213, chip.uid, &other);
        chip.writes_left = null;
        for (0..5) |_| screen.tick(250);
        try std.testing.expectEqual(Step.unknown, screen.step);
        try std.testing.expect((try type2.read(chip.memory.?)).isBlank());
        chip.uid = uid;
        chip.memory = memory;
        chip.state = .idle;
        for (0..5) |_| screen.tick(250);
        try std.testing.expectEqual(case.step, screen.step);
        renderBoth(screen);
    }
}

test "a tag with other data is overwritten only after a question, and Cancel is selected" {
    const screen = startSamples();
    const name = "12-other-data.tag";
    const image = imageOf(name);
    tapSample(screen, name);
    renderBoth(screen);
    const before = image.*;
    tapSample(screen, "01-note.tag");
    writeTo(screen, name);
    try std.testing.expectEqual(Step.overwrite, screen.step);
    renderBoth(screen);
    try expectQuestionFits(screen);
    _ = pressNamed(screen, .enter);
    try std.testing.expectEqual(Note.write_cancelled, screen.note);
    screen.tick(40);
    try std.testing.expectEqualSlices(u8, before.memory[0..before.len], image.memory[0..image.len]);
    // Overwrite, but the tag leaves: the rest of this write needs no second question.
    _ = pressNamed(screen, .enter);
    tapSample(screen, name);
    _ = pressCharacter(screen, 'c');
    _ = pressNamed(screen, .enter);
    try std.testing.expectEqual(Step.writing, screen.step);
    screen.tick(40);
    test_simulator.remove();
    screen.tick(40);
    try std.testing.expectEqual(Step.removed, screen.step);
    tapSample(screen, name);
    try std.testing.expectEqual(Step.confirm, screen.step);
    _ = pressNamed(screen, .enter);
    while (screen.step == .writing) screen.tick(40);
    try std.testing.expectEqual(Step.done, screen.step);
    try std.testing.expectEqualSlices(u8, messageOf(imageOf("01-note.tag")), messageOf(image));
}

test "a temporary card ends after one complete read, 30 seconds, or Esc" {
    const screen = startSamples();
    tapSample(screen, "01-note.tag");
    _ = pressCharacter(screen, 's');
    for ([_]Note{ .card_read, .card_timeout, .card_cancelled }) |ending| {
        screen.method = .tap;
        _ = pressNamed(screen, .enter);
        try std.testing.expect(test_simulator.card() != null);
        // A phone that leaves before the end of the message doesn't end the card.
        test_simulator.phoneRead(.read_partial);
        screen.tick(100);
        try std.testing.expectEqual(View.tap, screen.view_kind);
        switch (ending) {
            .card_read => _ = pressCharacter(screen, 't'),
            .card_timeout => {
                screen.tick(card_ms - 1000);
                try std.testing.expectEqual(View.tap, screen.view_kind);
                screen.tick(1000);
            },
            else => _ = pressNamed(screen, .esc),
        }
        try std.testing.expectEqual(ending, screen.note);
        try std.testing.expectEqual(View.share, screen.view_kind);
        try std.testing.expectEqual(null, test_simulator.card());
    }
}

test "a music card shows its album, and says when it is missing" {
    const screen = startSamples();
    tapSample(screen, "06-music-card.tag");
    try std.testing.expectEqual(View.music, screen.view_kind);
    try std.testing.expectEqual(12, screen.card.?.tracks.?);
    renderBoth(screen);
    tapSample(screen, "07-missing-album.tag");
    try std.testing.expectEqual(null, screen.card.?.tracks);
    renderBoth(screen);
    // S shares the album's title as text.
    tapSample(screen, "06-music-card.tag");
    _ = pressCharacter(screen, 's');
    var buffer: content.Buffer = undefined;
    const shared = content.classify(try ndef.parse(screen.shareMessage()), &buffer);
    try std.testing.expectEqualStrings("Night Shift", shared.text.text);
    try std.testing.expectEqual(View.music, (blk: {
        _ = pressNamed(screen, .esc);
        break :blk screen.view_kind;
    }));
}

test "without a music library every tag is read as what it holds" {
    const screen = startSamples();
    screen.library = "";
    for ([_][]const u8{ "01-note.tag", "02-link.tag", "03-contact.tag", "04-pin.tag", "05-event.tag", "06-music-card.tag" }) |source| {
        tapSample(screen, source);
        try std.testing.expectEqual(View.read, screen.view_kind);
        try std.testing.expectEqual(null, screen.card);
        renderBoth(screen);
    }
}

/// Presses and lets go of each key, so that the input method sees a release between them.
fn typeKeys(screen: *Nfc, text: []const u8) void {
    for (text) |character| {
        const key: @FieldType(kit.KeyEvent, "key") = if (character == ' ') .{ .named = .space } else .{ .character = character };
        _ = screen.handleKey(.{ .key = key, .down = true });
        _ = screen.handleKey(.{ .key = key, .down = false });
    }
}

/// The text record of a message, and its language.
fn noteOf(bytes: []const u8, buffer: *content.Buffer) !ndef.Text {
    return switch (content.classify(try ndef.parse(bytes), buffer)) {
        .text => |text| text,
        else => error.NotText,
    };
}

test "a note is written, shared on a blank tag, and reads back" {
    const screen = startSamples();
    tapSample(screen, "01-note.tag");
    typeKeys(screen, "n");
    try std.testing.expectEqual(View.kinds, screen.view_kind);
    renderBoth(screen);
    _ = pressNamed(screen, .enter);
    try std.testing.expectEqual(View.compose, screen.view_kind);
    // An empty note can't be shared, and a held Enter does nothing.
    _ = screen.handleKey(.{ .key = .{ .named = .enter }, .down = true, .repeat = true });
    try std.testing.expect(screen.draft_problem == .none);
    _ = pressNamed(screen, .enter);
    try std.testing.expectEqual(View.compose, screen.view_kind);
    try std.testing.expectEqualStrings("Type a text first.", screen.draft_problem.field);
    renderBoth(screen);
    // t types, rather than tapping a tag.
    typeKeys(screen, "Doors open at 6");
    try std.testing.expect(screen.draft_problem == .none);
    renderBoth(screen);
    _ = pressNamed(screen, .enter);
    try std.testing.expectEqual(View.share, screen.view_kind);
    renderBoth(screen);
    screen.method = .write;
    _ = pressNamed(screen, .enter);
    tapSample(screen, "09-blank-ntag216.tag");
    try std.testing.expectEqual(Step.confirm, screen.step);
    _ = pressNamed(screen, .enter);
    while (screen.step == .writing) screen.tick(40);
    try std.testing.expectEqual(Step.done, screen.step);
    _ = pressNamed(screen, .enter);
    try std.testing.expectEqual(Note.written, screen.note);
    // Esc goes back to the note, then to the kinds. Nothing is lost, so nothing is asked.
    _ = pressNamed(screen, .esc);
    try std.testing.expectEqual(View.compose, screen.view_kind);
    try std.testing.expectEqualStrings("Doors open at 6", screen.draft.editors[0].text());
    _ = pressNamed(screen, .esc);
    try std.testing.expectEqual(View.kinds, screen.view_kind);
    _ = pressNamed(screen, .esc);
    try std.testing.expectEqual(View.read, screen.view_kind);
    // The tag, read again, holds the note.
    test_simulator.remove();
    screen.poll();
    tapSample(screen, "09-blank-ntag216.tag");
    var buffer: content.Buffer = undefined;
    const read_back = try noteOf(screen.message(), &buffer);
    try std.testing.expectEqualStrings("Doors open at 6", read_back.text);
    try std.testing.expectEqualStrings("en", read_back.language);
}

test "typed work is dropped only after a question" {
    const screen = startSamples();
    _ = pressCharacter(screen, 'n');
    _ = pressNamed(screen, .enter);
    typeKeys(screen, "Hello");
    _ = pressNamed(screen, .esc);
    try std.testing.expect(screen.asking_drop);
    renderBoth(screen);
    try expectQuestionFits(screen);
    // Keep is selected, and no letter reaches the text.
    typeKeys(screen, "x");
    _ = pressNamed(screen, .enter);
    try std.testing.expectEqual(View.compose, screen.view_kind);
    try std.testing.expectEqualStrings("Hello", screen.draft.editors[0].text());
    // A second Esc drops it.
    _ = pressNamed(screen, .esc);
    _ = pressNamed(screen, .esc);
    try std.testing.expectEqual(View.kinds, screen.view_kind);
}

test "every kind is made with the keys, and shows as what it is" {
    const screen = startSamples();
    const Case = struct { keys: usize, fields: []const []const u8, label: []const u8 };
    for ([_]Case{
        .{ .keys = 0, .fields = &.{"Doors open at 6"}, .label = "NDEF Text" },
        .{ .keys = 1, .fields = &.{ "example.org/guide", "Guide" }, .label = "HTTPS Link" },
        .{ .keys = 2, .fields = &.{ "Alex Example", "+10000000000" }, .label = "vCard" },
        .{ .keys = 3, .fields = &.{ "48.2010", "16.3695" }, .label = "Geo URI" },
        .{ .keys = 4, .fields = &.{"Open workshop"}, .label = "iCalendar" },
        .{ .keys = 5, .fields = &.{ "cx", "example.org:thing" }, .label = "Other Record" },
    }) |case| {
        _ = pressCharacter(screen, 'n');
        for (0..case.keys) |_| _ = pressCharacter(screen, 'x');
        renderBoth(screen);
        _ = pressNamed(screen, .enter);
        for (case.fields, 0..) |text, index| {
            if (index > 0 and case.keys != 5) _ = pressNamed(screen, .down);
            typeKeys(screen, text);
            renderBoth(screen);
            try expectHintsFit(screen);
        }
        for (0..screen.draft.fields().len) |index| {
            screen.draft.moveTo(index);
            renderBoth(screen);
            try expectHintsFit(screen);
            try expectHelp(screen, "Ctrl+Spc");
        }
        _ = pressNamed(screen, .enter);
        try std.testing.expectEqual(View.share, screen.view_kind);
        var buffer: content.Buffer = undefined;
        try std.testing.expectEqualStrings(case.label, content.classify(try ndef.parse(screen.shareMessage()), &buffer).label());
        try std.testing.expectEqual(null, type2ProblemOf(screen));
        renderBoth(screen);
        for (0..2) |_| _ = pressNamed(screen, .esc);
        _ = pressNamed(screen, .esc);
        _ = pressNamed(screen, .esc);
        try std.testing.expectEqual(View.read, screen.view_kind);
    }
}

test "one record among three is edited, and the others stay" {
    const screen = startSamples();
    tapSample(screen, "13-three-records.tag");
    const before = ndef.parse(messageOf(imageOf("13-three-records.tag"))) catch unreachable;
    _ = pressCharacter(screen, 'c');
    _ = pressCharacter(screen, 'e');
    try std.testing.expectEqual(View.compose, screen.view_kind);
    try std.testing.expectEqual(drafts.Kind.link, screen.draft.kind);
    renderBoth(screen);
    // Without a change Enter shares it as it is, and nothing is edited.
    _ = pressNamed(screen, .enter);
    try std.testing.expectEqual(View.share, screen.view_kind);
    try std.testing.expectEqual(null, screen.edited_len);
    _ = pressNamed(screen, .esc);
    _ = pressCharacter(screen, 'e');
    typeKeys(screen, "/new");
    _ = pressNamed(screen, .enter);
    // Share takes the record, and C the whole tag with it.
    try std.testing.expectEqual(1, (try ndef.parse(screen.shareMessage())).count);
    renderBoth(screen);
    _ = pressCharacter(screen, 'c');
    renderBoth(screen);
    const after = try ndef.parse(screen.shareMessage());
    try std.testing.expectEqual(3, after.count);
    for ([_]usize{ 0, 2 }) |index| try std.testing.expectEqualStrings(before.records[index].payload, after.records[index].payload);
    var uri: [256]u8 = undefined;
    try std.testing.expect(std.mem.endsWith(u8, try ndef.expandUri(after.records[1].payload, &uri), "/new"));
    // Read shows the edit and says so. The tag's own memory is as it was read.
    _ = pressNamed(screen, .esc);
    try std.testing.expectEqual(View.read, screen.view_kind);
    try std.testing.expectEqual(1, screen.record);
    renderBoth(screen);
    try std.testing.expectEqualStrings(messageOf(imageOf("13-three-records.tag")), screen.tagMessage());
    // Another tag doesn't take its place, and Esc asks before it goes.
    tapSample(screen, "02-link.tag");
    try std.testing.expect(screen.edited_len != null);
    try std.testing.expect(screen.notice_left_ms > 0);
    try std.testing.expectEqual(kit.Action.none, pressNamed(screen, .esc));
    try std.testing.expect(screen.asking_drop);
    try expectQuestionFits(screen);
    _ = pressNamed(screen, .enter);
    try std.testing.expect(screen.edited_len != null);
    _ = pressNamed(screen, .esc);
    _ = pressNamed(screen, .esc);
    try std.testing.expectEqual(null, screen.edited_len);
    try std.testing.expectEqualStrings(screen.tagMessage(), screen.message());
}

test "an edit goes back to the same tag, after the question" {
    const screen = startSamples();
    tapSample(screen, "01-note.tag");
    _ = pressCharacter(screen, 'e');
    typeKeys(screen, "!");
    _ = pressNamed(screen, .enter);
    // The tag is still here.
    _ = pressNamed(screen, .enter);
    try std.testing.expectEqual(Step.overwrite, screen.step);
    renderBoth(screen);
    try expectQuestionFits(screen);
    _ = pressCharacter(screen, 'c');
    _ = pressNamed(screen, .enter);
    while (screen.step == .writing) screen.tick(40);
    try std.testing.expectEqual(Step.done, screen.step);
    try std.testing.expectEqualStrings(screen.shareMessage(), messageOf(imageOf("01-note.tag")));
    try std.testing.expect(std.mem.endsWith(u8, messageOf(imageOf("01-note.tag")), "!"));
    // It was written, so Esc drops the edit without a question.
    _ = pressNamed(screen, .enter);
    _ = pressNamed(screen, .esc);
    renderBoth(screen);
    _ = pressNamed(screen, .esc);
    try std.testing.expect(!screen.asking_drop);
    try std.testing.expectEqual(null, screen.edited_len);
}

test "a tag with a message is overwritten only after its own question" {
    const screen = startSamples();
    tapSample(screen, "02-link.tag");
    _ = pressCharacter(screen, 's');
    _ = pressNamed(screen, .enter);
    tapSample(screen, "01-note.tag");
    try std.testing.expectEqual(Step.overwrite, screen.step);
    // It says what is on the tag, what happens to it, and Cancel is selected.
    try std.testing.expect(std.mem.indexOf(u8, screen.question.message, "a text \"") != null);
    try std.testing.expect(std.mem.endsWith(u8, screen.question.message, "It will be replaced and can't be brought back."));
    try std.testing.expectEqual(.cancel, screen.question.selected);
    const before = imageOf("01-note.tag").*;
    const other = imageOf("11-long-link.tag").*;
    // A held Enter answers nothing, also with Overwrite selected.
    _ = pressCharacter(screen, 'c');
    for (0..3) |_| _ = screen.handleKey(.{ .key = .{ .named = .enter }, .down = true, .repeat = true });
    try std.testing.expectEqual(Step.overwrite, screen.step);
    // Another tag takes its place: the question starts again, about that one.
    tapSample(screen, "11-long-link.tag");
    try std.testing.expectEqual(Step.overwrite, screen.step);
    try std.testing.expect(std.mem.indexOf(u8, screen.question.message, "a link \"") != null);
    try std.testing.expectEqual(.cancel, screen.question.selected);
    // The swap comes right before the answer, so only the write itself can notice it.
    _ = pressCharacter(screen, 'c');
    for (test_simulator.images[0..test_simulator.count], 0..) |*image, index| if (std.mem.eql(u8, image.name(), "01-note.tag")) {
        test_simulator.remove();
        test_simulator.tap(index);
    };
    _ = pressNamed(screen, .enter);
    try std.testing.expectEqual(Step.overwrite, screen.step);
    try std.testing.expectEqual(.cancel, screen.question.selected);
    try std.testing.expect(std.mem.indexOf(u8, screen.question.message, "a text \"") != null);
    // The same tag with something else on it is another question too.
    _ = pressCharacter(screen, 'c');
    imageOf("01-note.tag").memory[30] ^= 0x01;
    _ = pressNamed(screen, .enter);
    try std.testing.expectEqual(Step.overwrite, screen.step);
    imageOf("01-note.tag").memory[30] ^= 0x01;
    try std.testing.expectEqual(0, test_simulator.pages_written);
    try std.testing.expectEqualSlices(u8, before.memory[0..before.len], imageOf("01-note.tag").memory[0..before.len]);
    try std.testing.expectEqualSlices(u8, other.memory[0..other.len], imageOf("11-long-link.tag").memory[0..other.len]);
    // Overwrite and a fresh Enter write it. Cut off, the tag has an empty message.
    tapSample(screen, "01-note.tag");
    _ = pressCharacter(screen, 'c');
    _ = pressNamed(screen, .enter);
    try std.testing.expectEqual(Step.writing, screen.step);
    screen.tick(40);
    try std.testing.expectEqual(0, messageOf(imageOf("01-note.tag")).len);
    // Esc puts back what was there.
    _ = pressNamed(screen, .esc);
    try std.testing.expectEqual(Note.write_cancelled, screen.note);
    try std.testing.expectEqualSlices(u8, before.memory[0..before.len], imageOf("01-note.tag").memory[0..before.len]);
    // Taken away in the middle, the rest needs no second question, but it is no longer unchanged.
    _ = pressNamed(screen, .enter);
    try std.testing.expectEqual(Step.overwrite, screen.step);
    _ = pressCharacter(screen, 'c');
    _ = pressNamed(screen, .enter);
    screen.tick(40);
    test_simulator.remove();
    screen.tick(40);
    try std.testing.expectEqual(Step.removed, screen.step);
    tapSample(screen, "01-note.tag");
    try std.testing.expectEqual(Step.confirm, screen.step);
    renderBoth(screen);
    _ = pressNamed(screen, .esc);
    try std.testing.expectEqual(Note.write_unfinished, screen.note);
    _ = pressNamed(screen, .enter);
    _ = pressNamed(screen, .enter);
    while (screen.step == .writing) screen.tick(40);
    try std.testing.expectEqual(Step.done, screen.step);
    try std.testing.expectEqualSlices(u8, messageOf(imageOf("02-link.tag")), messageOf(imageOf("01-note.tag")));
}

/// Shares the link over the note, as far as the first look for a page to write.
fn startOverwrite(screen: *Nfc) !*readers.Image {
    tapSample(screen, "02-link.tag");
    _ = pressCharacter(screen, 's');
    _ = pressNamed(screen, .enter);
    tapSample(screen, "01-note.tag");
    try std.testing.expectEqual(Step.overwrite, screen.step);
    _ = pressCharacter(screen, 'c');
    _ = pressNamed(screen, .enter);
    try std.testing.expectEqual(Step.writing, screen.step);
    return imageOf("01-note.tag");
}

test "a tag with reserved memory is read, but never written" {
    const screen = startSamples();
    var buffer: [type2.max_bytes]u8 = undefined;
    const index = test_simulator.add("reserved.tag", type2.reservedTag(&buffer)).?;
    const before = test_simulator.images[index];
    tapSample(screen, "reserved.tag");
    try std.testing.expect(shows(screen, "Not Writable"));
    try expectWhole(screen);
    tapSample(screen, "01-note.tag");
    writeTo(screen, "reserved.tag");
    try std.testing.expectEqual(Step.reserved, screen.step);
    try expectWhole(screen);
    _ = pressNamed(screen, .enter);
    screen.tick(40);
    try std.testing.expectEqual(0, test_simulator.pages_written);
    try std.testing.expectEqualSlices(u8, before.memory[0..before.len], test_simulator.images[index].memory[0..before.len]);
}

test "a write that took no page changed nothing, and the tag gets its question again" {
    const screen = startSamples();
    const image = try startOverwrite(screen);
    const before = image.*;
    test_simulator.remove();
    screen.tick(40);
    try std.testing.expectEqual(Step.removed, screen.step);
    try std.testing.expect(shows(screen, "Nothing on the tag has changed."));
    try expectWhole(screen);
    test_leaving = screen.*;
    _ = pressNamed(&test_leaving, .esc);
    try std.testing.expectEqual(Note.write_cancelled, test_leaving.note);
    tapSample(screen, "01-note.tag");
    try std.testing.expectEqual(Step.overwrite, screen.step);
    try std.testing.expectEqual(.cancel, screen.question.selected);
    try std.testing.expectEqual(0, test_simulator.pages_written);
    try std.testing.expectEqualSlices(u8, before.memory[0..before.len], image.memory[0..image.len]);
}

test "only the exact rest of a write is covered without the question" {
    const screen = startSamples();
    var image = try startOverwrite(screen);
    // One page of the write is there, but not the first ones, so something else put it there.
    test_simulator.remove();
    screen.tick(40);
    const third = screen.plan.write(2);
    image.memory[third.page * 4 ..][0..4].* = third.bytes;
    tapSample(screen, "01-note.tag");
    try std.testing.expectEqual(Step.overwrite, screen.step);

    // The rest with one more byte changed by somebody else.
    test_simulator = test_originals;
    screen.view_kind = .read;
    image = try startOverwrite(screen);
    screen.tick(40);
    test_simulator.remove();
    screen.tick(40);
    try std.testing.expect(shows(screen, "Its message is empty. Try again."));
    image.memory[100] = 0xAB;
    tapSample(screen, "01-note.tag");
    try std.testing.expectEqual(Step.overwrite, screen.step);
    image.memory[100] = 0;
    tapSample(screen, "01-note.tag");
    // It was forgotten when the question came, so this one is asked about as well.
    try std.testing.expectEqual(Step.overwrite, screen.step);

    // The exact rest stays one, also after it was looked at.
    test_simulator = test_originals;
    screen.view_kind = .read;
    image = try startOverwrite(screen);
    screen.tick(40);
    test_simulator.remove();
    screen.tick(40);
    for (0..2) |_| {
        tapSample(screen, "01-note.tag");
        try std.testing.expectEqual(Step.confirm, screen.step);
        try std.testing.expect(screen.is_rest);
        test_simulator.remove();
        screen.poll();
    }
    // Written whole, it is no rest any more.
    tapSample(screen, "01-note.tag");
    _ = pressNamed(screen, .enter);
    while (screen.step == .writing) screen.tick(40);
    try std.testing.expectEqual(Step.done, screen.step);
    _ = pressNamed(screen, .enter);
    _ = pressNamed(screen, .enter);
    try std.testing.expectEqual(Step.same, screen.step);
    try std.testing.expect(!screen.is_rest);
    _ = pressNamed(screen, .esc);
    try std.testing.expectEqual(Note.choose, screen.note);
}

test "a first page without an answer says that it isn't known, and the tag settles it" {
    const chips = @import("st25r3916.zig");
    // The page was lost, or only its answer.
    for ([_]bool{ false, true }) |is_taken| {
        _ = startSamples();
        const image = imageOf("01-note.tag");
        var chip: chips.FakeChip = .{ .uid = .{ 0x04, 0x12, 0x34, 0x56, 0x78, 0x9A, 0xBC } };
        var device = try chips.startFake(&chip);
        chip.memory = image.memory[0..image.len];
        test_screen = .{ .io = std.testing.io, .reader = .{ .device = &device } };
        const screen = &test_screen;
        screen.poll();
        shareNote(screen, "Hi");
        _ = pressNamed(screen, .enter);
        try std.testing.expectEqual(Step.overwrite, screen.step);
        _ = pressCharacter(screen, 'c');
        _ = pressNamed(screen, .enter);
        try std.testing.expectEqual(Step.writing, screen.step);
        // As if the tag left between the look for it and the first page.
        chip.writes_left = 0;
        screen.writeSome();
        try std.testing.expectEqual(Step.removed, screen.step);
        try std.testing.expect(shows(screen, "Its message may be empty now."));
        try expectWhole(screen);
        test_leaving = screen.*;
        _ = pressNamed(&test_leaving, .esc);
        try std.testing.expectEqual(Note.write_unknown, test_leaving.note);
        try expectWhole(&test_leaving);
        const first = screen.plan.write(0);
        if (is_taken) image.memory[first.page * 4 ..][0..4].* = first.bytes;
        for (0..5) |_| screen.tick(250);
        chip.writes_left = null;
        for (0..5) |_| screen.tick(250);
        try std.testing.expectEqual(if (is_taken) Step.confirm else Step.overwrite, screen.step);
    }
}

test "after Esc and after a write every byte of the tag is checked" {
    const screen = startSamples();
    // The tag keeps the old pages wrong when they come back.
    var image = try startOverwrite(screen);
    const before = image.*;
    screen.tick(40);
    test_simulator.garble_writes = true;
    _ = pressNamed(screen, .esc);
    try std.testing.expect(!std.mem.eql(u8, before.memory[0..before.len], image.memory[0..image.len]));
    try std.testing.expectEqual(Note.write_failed, screen.note);
    try expectWhole(screen);

    // A byte behind the message isn't what the write made of it.
    test_simulator = test_originals;
    screen.view_kind = .read;
    image = try startOverwrite(screen);
    screen.tick(40);
    image.memory[100] = 0xDB;
    while (screen.step == .writing) screen.tick(40);
    try std.testing.expectEqualStrings(screen.shareMessage(), messageOf(image));
    try std.testing.expectEqual(Step.failed, screen.step);
    _ = pressNamed(screen, .esc);
    try std.testing.expectEqual(Note.write_failed, screen.note);
}

test "a tag that leaves while its pages come back isn't said to be unchanged" {
    const chips = @import("st25r3916.zig");
    // How many pages come back before it goes, of the four that were written.
    for ([_]struct { usize, Note }{ .{ 1, .write_unfinished }, .{ 3, .write_unknown }, .{ 4, .write_unknown } }) |case| {
        _ = startSamples();
        const image = imageOf("01-note.tag");
        var chip: chips.FakeChip = .{ .uid = .{ 0x04, 0x12, 0x34, 0x56, 0x78, 0x9A, 0xBC } };
        var device = try chips.startFake(&chip);
        chip.memory = image.memory[0..image.len];
        test_screen = .{ .io = std.testing.io, .reader = .{ .device = &device } };
        const screen = &test_screen;
        screen.poll();
        shareNote(screen, "The hall is closed on Monday");
        _ = pressNamed(screen, .enter);
        _ = pressCharacter(screen, 'c');
        _ = pressNamed(screen, .enter);
        screen.tick(40);
        try std.testing.expectEqual(Step.writing, screen.step);
        try std.testing.expectEqual(4, screen.written);
        chip.writes_left = case[0];
        try std.testing.expectEqual(case[1], screen.undoWrite());
    }
}

test "an edit that wasn't in the shared message is dropped only after a question" {
    const screen = startSamples();
    tapSample(screen, "13-three-records.tag");
    _ = pressCharacter(screen, 'e');
    typeKeys(screen, " new");
    _ = pressNamed(screen, .enter);
    _ = pressNamed(screen, .esc);
    // Only the link goes to a phone.
    _ = pressCharacter(screen, 'c');
    const shareToPhone = struct {
        fn run(nfc: *Nfc, event: readers.CardEvent) void {
            _ = pressCharacter(nfc, 's');
            _ = pressCharacter(nfc, 'x');
            _ = pressNamed(nfc, .enter);
            test_simulator.phoneRead(event);
            nfc.tick(100);
            _ = pressNamed(nfc, .esc);
        }
    }.run;
    shareToPhone(screen, .read_complete);
    try std.testing.expectEqual(Note.card_read, screen.note);
    try std.testing.expect(screen.hasUnsent());
    _ = pressNamed(screen, .esc);
    try std.testing.expect(screen.asking_drop);
    _ = pressNamed(screen, .enter);
    // So does a new text, which has nothing to do with the edit.
    shareNote(screen, "Hi");
    screen.method = .tap;
    _ = pressNamed(screen, .enter);
    test_simulator.phoneRead(.read_complete);
    screen.tick(100);
    for (0..3) |_| _ = pressNamed(screen, .esc);
    try std.testing.expectEqual(View.read, screen.view_kind);
    try std.testing.expect(screen.hasUnsent());
    // A phone that may not have it doesn't count.
    _ = pressCharacter(screen, 'z');
    shareToPhone(screen, .read_unconfirmed);
    try std.testing.expectEqual(Note.card_unconfirmed, screen.note);
    try std.testing.expect(screen.hasUnsent());
    // With two edits both have to go, one by one or together.
    _ = pressCharacter(screen, 'c');
    _ = pressCharacter(screen, 'e');
    typeKeys(screen, "/new");
    _ = pressNamed(screen, .enter);
    _ = pressNamed(screen, .esc);
    _ = pressCharacter(screen, 'z');
    shareToPhone(screen, .read_complete);
    try std.testing.expect(screen.hasUnsent());
    _ = pressCharacter(screen, 'c');
    shareToPhone(screen, .read_complete);
    try std.testing.expect(!screen.hasUnsent() and screen.edited_len != null);
    // Opened again without a change it is still shared, and with one it isn't.
    _ = pressCharacter(screen, 'e');
    _ = pressNamed(screen, .enter);
    try std.testing.expect(!screen.hasUnsent());
    _ = pressNamed(screen, .esc);
    _ = pressCharacter(screen, 'e');
    typeKeys(screen, "er");
    _ = pressNamed(screen, .enter);
    try std.testing.expect(screen.hasUnsent());
    // The whole tag has every edit in it.
    _ = pressCharacter(screen, 'c');
    screen.method = .tap;
    _ = pressNamed(screen, .enter);
    test_simulator.phoneRead(.read_complete);
    screen.tick(100);
    _ = pressNamed(screen, .esc);
    _ = pressNamed(screen, .esc);
    try std.testing.expect(!screen.asking_drop);
    try std.testing.expectEqual(null, screen.edited_len);
}

test "with several records each one says whether it is edited and shared itself" {
    const screen = startSamples();
    tapSample(screen, "13-three-records.tag");
    _ = pressCharacter(screen, 'e');
    typeKeys(screen, " new");
    _ = pressNamed(screen, .enter);
    _ = pressNamed(screen, .esc);
    try std.testing.expect(screen.isRecordEdited());
    try std.testing.expectEqualStrings("Not Shared", screen.editState());
    renderBoth(screen);
    // The second one is as on the tag, and is shared as that.
    _ = pressCharacter(screen, 'c');
    try std.testing.expect(!screen.isRecordEdited() and screen.hasUnsent());
    renderBoth(screen);
    _ = pressCharacter(screen, 's');
    try std.testing.expect(!screen.takes_all and !screen.isRecordEdited());
    renderBoth(screen);
    _ = pressNamed(screen, .esc);
    // With an edit of its own that has gone to a phone, each says its own state.
    _ = pressCharacter(screen, 'e');
    typeKeys(screen, "/new");
    _ = pressNamed(screen, .enter);
    screen.method = .tap;
    _ = pressNamed(screen, .enter);
    test_simulator.phoneRead(.read_complete);
    screen.tick(100);
    for (0..2) |_| if (screen.view_kind != .read) {
        _ = pressNamed(screen, .esc);
    };
    try std.testing.expectEqual(View.read, screen.view_kind);
    try std.testing.expectEqual(1, screen.record);
    try std.testing.expect(screen.isRecordEdited());
    try std.testing.expectEqualStrings("Shared", screen.editState());
    renderBoth(screen);
    _ = pressCharacter(screen, 'z');
    try std.testing.expect(screen.isRecordEdited());
    try std.testing.expectEqualStrings("Not Shared", screen.editState());
    // The question names the record that would be lost, also from another one.
    _ = pressCharacter(screen, 'c');
    _ = pressNamed(screen, .esc);
    try std.testing.expect(screen.asking_drop);
    try std.testing.expectEqualStrings("Drop the edit of record 1? The tag's own message shows again.", screen.question.message);
    renderBoth(screen);
    _ = pressNamed(screen, .enter);
    // Typed back to what the tag has, a record isn't edited any more, and the other one still is.
    _ = pressCharacter(screen, 'z');
    _ = pressCharacter(screen, 'e');
    for (0..4) |_| _ = pressNamed(screen, .backspace);
    _ = pressNamed(screen, .enter);
    _ = pressNamed(screen, .esc);
    try std.testing.expect(!screen.isRecordEdited() and screen.edited_len != null and !screen.hasUnsent());
    renderBoth(screen);
}

test "after a write to the tag that shows, Read and Share have what is on it now" {
    const screen = startSamples();
    const name = "13-three-records.tag";
    const Case = struct { other_edit: bool, target: []const u8 };
    for ([_]Case{
        .{ .other_edit = false, .target = name },
        .{ .other_edit = true, .target = name },
        .{ .other_edit = true, .target = "09-blank-ntag216.tag" },
    }) |case| {
        test_simulator = test_originals;
        screen.view_kind = .read;
        screen.dropEdits();
        tapSample(screen, name);
        const old = imageOf(name).*;
        if (case.other_edit) {
            _ = pressCharacter(screen, 'e');
            typeKeys(screen, " new");
            _ = pressNamed(screen, .enter);
            _ = pressNamed(screen, .esc);
        }
        _ = pressCharacter(screen, 'c');
        _ = pressCharacter(screen, 'e');
        typeKeys(screen, "/new");
        _ = pressNamed(screen, .enter);
        // Only the link goes to the tag, in the place of all three records.
        if (std.mem.eql(u8, case.target, name)) {
            _ = pressNamed(screen, .enter);
            _ = pressCharacter(screen, 'c');
        } else {
            _ = pressNamed(screen, .enter);
            tapSample(screen, case.target);
        }
        _ = pressNamed(screen, .enter);
        while (screen.step == .writing) screen.tick(40);
        try std.testing.expectEqual(Step.done, screen.step);
        const is_same = std.mem.eql(u8, case.target, name);
        try std.testing.expectEqualStrings(if (is_same) messageOf(imageOf(name)) else messageOf(&old), screen.tagMessage());
        _ = pressNamed(screen, .enter);
        _ = pressNamed(screen, .esc);
        try std.testing.expectEqual(View.read, screen.view_kind);
        // An edit that wasn't sent stays, with the records around it.
        try std.testing.expectEqual(case.other_edit, screen.edited_len != null);
        try std.testing.expectEqual(case.other_edit, screen.hasUnsent());
        try std.testing.expectEqual(@as(usize, if (case.other_edit) 3 else 1), screen.recordCount());
        renderBoth(screen);
        _ = pressCharacter(screen, 's');
        if (!case.other_edit) try std.testing.expectEqualStrings(messageOf(imageOf(name)), screen.shareMessage());
        _ = pressNamed(screen, .esc);
    }
}

test "a new event has the date of where the user is" {
    const screen = startSamples();
    // Together they are 26 hours apart, so one of them has another date than UTC.
    for ([_][]const u8{ "ABC12", "ABC-14" }) |rule| {
        screen.* = .{ .io = std.testing.io, .zone = .{ .rule = try .parse(rule) } };
        const before = screen.zone.local(std.Io.Clock.real.now(std.testing.io).toSeconds()).date();
        screen.showDraft(.event, 1);
        const after = screen.zone.local(std.Io.Clock.real.now(std.testing.io).toSeconds()).date();
        const proposed = try kit.Date.parse(screen.draft.editors[1].text());
        try std.testing.expect(std.meta.eql(proposed, before) or std.meta.eql(proposed, after));
    }
}

test "before a whole tag is shared, every kind of record in it shows" {
    const screen = startSamples();
    tapSample(screen, "13-three-records.tag");
    _ = pressCharacter(screen, 's');
    _ = pressCharacter(screen, 'c');
    try std.testing.expect(shows(screen, "3 Records"));
    try std.testing.expect(shows(screen, "NDEF Text (2), HTTPS Link"));
    try expectWhole(screen);

    // Eight records with the longest names, and with none twice.
    const uri = struct {
        fn of(comptime text: []const u8) ndef.Record {
            return .{ .tnf = .well_known, .type = "U", .payload = "\x00" ++ text };
        }
    }.of;
    const records = [_]ndef.Record{
        .{ .tnf = .external, .type = "example.org:thing", .payload = "x" }, .{ .tnf = .media, .type = "text/vcard", .payload = "x" },
        uri("https://a"),                                                   uri("mailto:a"),
        uri("tel:1"),                                                       uri("http://a"),
        .{ .tnf = .well_known, .type = "T", .payload = "\x02enHi" },        uri("sms:1"),
    };
    var bytes: [256]u8 = undefined;
    const whole = try ndef.write(&records, &bytes);
    @memcpy(screen.share[0..whole.len], whole);
    screen.share_len = whole.len;
    // In any order they need three lines at most.
    var orders: std.Random.DefaultPrng = .init(7);
    for (0..100) |_| {
        var mixed = records;
        orders.random().shuffle(ndef.Record, &mixed);
        var mixed_bytes: [256]u8 = undefined;
        const kinds_found: Nfc.Kinds = .of(try ndef.parse(try ndef.write(&mixed, &mixed_bytes)));
        try std.testing.expect(kinds_found.lines() <= 3);
        for (kinds_found.used) |used| try std.testing.expect(used <= line_chars + 1);
    }
    for ([_]View{ .share, .write, .tap }) |view| {
        screen.view_kind = view;
        for (std.enums.values(Step)) |step| {
            if (view != .write or step == .overwrite) continue;
            screen.step = step;
            try expectWhole(screen);
        }
        screen.step = .waiting;
        for (std.enums.values(Note)) |note| {
            screen.note = note;
            if (view == .share) try expectWhole(screen);
        }
        try expectWhole(screen);
        for ([_][]const u8{ "Other Record", "Broken Record", "HTTPS Link", "Email Link", "Phone Link", "HTTP Link", "NDEF Text", "SMS Link" }) |kind| try std.testing.expect(shows(screen, kind));
    }
}

test "the question fits whatever the tag has" {
    const screen = startSamples();
    var text: [400]u8 = @splat('w');
    var payload: [420]u8 = undefined;
    var bytes: [600]u8 = undefined;
    tapSample(screen, "01-note.tag");
    _ = pressCharacter(screen, 's');
    for ([_]bool{ false, true }) |has_spaces| for ([_]usize{ 1, 47, 48, 49, 400 }) |length| {
        if (has_spaces) for (&text, 0..) |*byte, index| {
            byte.* = if (index % 9 == 8) '\n' else 'w';
        };
        const record: ndef.Record = .{ .tnf = .media, .type = "text/vcard", .payload = "BEGIN:VCARD\nEND:VCARD" };
        const note: ndef.Record = .{ .tnf = .well_known, .type = "T", .payload = try ndef.textPayload("en", text[0..length], &payload) };
        const image = imageOf("09-blank-ntag216.tag");
        image.* = test_originals.images[8];
        const memory = image.memory[0..image.len];
        try type2.plan(memory, try type2.read(memory), try ndef.write(&.{ note, record, record }, &bytes), &test_plan);
        @memcpy(memory, test_plan.image[0..memory.len]);
        memory[860] = 0xAB;
        screen.view_kind = .share;
        _ = pressNamed(screen, .enter);
        tapSample(screen, "09-blank-ntag216.tag");
        try std.testing.expectEqual(Step.overwrite, screen.step);
        try std.testing.expect(std.mem.indexOf(u8, screen.question.message, " and 2 more records, and other data. It will") != null);
        try expectQuestionFits(screen);
        renderBoth(screen);
    };
}

test "the tour's example is done when Share opens for the note of a tag, and only then" {
    defer setExample("") catch {};
    const Case = struct { example: []const u8, sample: []const u8, done: bool };
    for ([_]Case{
        .{ .example = example_name, .sample = "01-note.tag", .done = true },
        .{ .example = example_name, .sample = "02-link.tag", .done = false },
        .{ .example = "camera-zoom", .sample = "01-note.tag", .done = false },
        .{ .example = "", .sample = "01-note.tag", .done = false },
    }) |case| {
        try setExample(case.example);
        const screen = startSamples();
        tapSample(screen, case.sample);
        try std.testing.expect(!screen.example_reached);
        _ = pressCharacter(screen, 's');
        try std.testing.expectEqual(View.share, screen.view_kind);
        try std.testing.expectEqual(case.done, screen.example_reached);
    }
    // A note typed here isn't the note of a tag.
    try setExample(example_name);
    const screen = startSamples();
    shareNote(screen, "Hello");
    try std.testing.expectEqual(View.share, screen.view_kind);
    try std.testing.expect(!screen.example_reached);
}

test "the help on Fn+H has the keys that the hints leave out" {
    const screen = startSamples();
    tapSample(screen, "02-link.tag");
    try expectHelp(screen, "N");
    try expectHelp(screen, "T");
    tapSample(screen, "03-contact.tag");
    try expectHelp(screen, "F/X");
    _ = pressNamed(screen, .tab);
    try expectHelp(screen, "Tab");
    _ = pressNamed(screen, .esc);
    try expectHelp(screen, "E");
    _ = pressCharacter(screen, 'n');
    _ = pressNamed(screen, .enter);
    try expectHelp(screen, "Ctrl+Spc");
}

test "a note in Pinyin is shared by tap" {
    const screen = startSamples();
    _ = pressCharacter(screen, 'n');
    _ = pressNamed(screen, .enter);
    _ = screen.handleKey(.{ .key = .{ .named = .space }, .down = true, .ctrl = true });
    _ = screen.handleKey(.{ .key = .{ .named = .space }, .down = false, .ctrl = true });
    try std.testing.expectEqualStrings("CN", screen.draft.editors[0].window.language().label());
    typeKeys(screen, "nihao");
    try std.testing.expect(screen.draft.editors[0].window.isComposing());
    renderBoth(screen);
    typeKeys(screen, "1");
    try std.testing.expectEqualStrings("\u{4f60}\u{597d}", screen.draft.editors[0].text());
    _ = pressNamed(screen, .enter);
    try std.testing.expectEqual(View.share, screen.view_kind);
    screen.method = .tap;
    _ = pressNamed(screen, .enter);
    try std.testing.expectEqual(View.tap, screen.view_kind);
    var buffer: content.Buffer = undefined;
    const shared = try noteOf(test_simulator.card().?, &buffer);
    try std.testing.expectEqualStrings("\u{4f60}\u{597d}", shared.text);
    try std.testing.expectEqualStrings("zh", shared.language);
    test_simulator.phoneRead(.read_complete);
    screen.tick(100);
    try std.testing.expectEqual(Note.card_read, screen.note);
}

test "a message stops at what the largest tag holds, and says so" {
    const screen = startSamples();
    screen.showDraft(.text, 0);
    // The record around the text takes ten bytes.
    const text: [max_message]u8 = @splat('a');
    screen.draft.editors[0].setText(text[0 .. max_message - 10]);
    screen.draft.editors[0].enter(.english);
    renderBoth(screen);
    typeKeys(screen, "b");
    renderBoth(screen);
    _ = pressNamed(screen, .enter);
    try std.testing.expectEqual(View.compose, screen.view_kind);
    try std.testing.expectEqual(max_message + 1, screen.draft_problem.size);
    renderBoth(screen);
    _ = pressNamed(screen, .backspace);
    try std.testing.expect(screen.draft_problem == .none);
    _ = pressNamed(screen, .enter);
    try std.testing.expectEqual(View.share, screen.view_kind);
    try std.testing.expectEqual(max_message, screen.share_len);
    try std.testing.expectEqual(null, type2ProblemOf(screen));
}

test "without a reader or tag, and in every state for the pictures, it renders" {
    var screen: Nfc = .{ .io = std.testing.io };
    renderBoth(&screen);
    try std.testing.expectEqual(null, screen.tickInterval());
    try std.testing.expectEqual(kit.Action.quit, pressNamed(&screen, .esc));
    _ = startSamples();
    for (std.enums.values(View)) |view| {
        tapSample(&test_screen, if (view == .music) "06-music-card.tag" else "05-event.tag");
        const shown = Nfc.showing(std.testing.io, test_screen.reader, test_screen.library, view);
        if (view != .read) try std.testing.expectEqual(view, shown.view_kind);
        try expectHintsFit(&shown);
        renderBoth(&shown);
    }
}

/// The source tags' IDs, as bytes and as the screen writes them.
fn expectNoTagIds(bytes: []const u8) !void {
    for (test_originals.images[0..test_originals.count]) |*image| {
        if (image.len < 8) continue;
        const uid = [7]u8{ image.memory[0], image.memory[1], image.memory[2], image.memory[4], image.memory[5], image.memory[6], image.memory[7] };
        try std.testing.expect(std.mem.indexOf(u8, bytes, &uid) == null);
        var text: [30]u8 = undefined;
        try std.testing.expect(std.mem.indexOf(u8, bytes, writeUid(&uid, &text)) == null);
    }
}

fn expectRules(screen: *const Nfc) !void {
    switch (screen.view_kind) {
        .music => try std.testing.expect(screen.card != null),
        .info => try std.testing.expect(screen.found == .tag),
        .share, .write, .tap => _ = try ndef.parse(screen.shareMessage()),
        .read => {},
        .kinds, .compose => {},
    }
    if (screen.edited_len != null) _ = try ndef.parse(screen.message());
    try std.testing.expectEqual(screen.view_kind == .tap, test_simulator.card() != null);
    try std.testing.expect(screen.written <= screen.plan.count);
    // The tag ID never leaves: not in what is shared, written or presented as a card.
    try expectNoTagIds(screen.shareMessage());
    if (test_simulator.card()) |card| try expectNoTagIds(card);
    for (test_simulator.images[0..test_simulator.count]) |*image| {
        if (image.len > 16) try expectNoTagIds(image.memory[16..image.len]);
    }
}

/// Stands in for the cap: it needs three looks to open, or never opens.
const FakeCap = struct {
    var looks: usize = 0;
    var works = true;

    fn open(_: std.Io, is_first: bool) ?Opened {
        looks = if (is_first) 0 else looks + 1;
        if (looks < 2) return null;
        return if (works) .{ .reader = .{ .simulated = &test_simulator } } else .{ .problem = .{ .title = "The overlay didn't load." } };
    }
};

test "the cap opens after the password, and without it the screen says why there is no reader" {
    if (!kit.helper.supported) return error.SkipZigTest;
    const io = std.testing.io;
    var directory = std.testing.tmpDir(.{});
    defer directory.cleanup();
    try directory.dir.writeFile(io, .{ .sub_path = "sudo", .data = "#!/bin/sh\nread line\n[ \"$line\" = sample ] || { echo 'Sorry, try again.' >&2; exit 1; }\n", .flags = .{ .permissions = .fromMode(0o755) } });
    var buffer: [1024]u8 = undefined;
    const sudo = buffer[0..try directory.dir.realPathFile(io, "sudo", &buffer)];
    for ([_]bool{ true, false }) |works| {
        const screen = startSamples();
        screen.reader = .none;
        screen.open_cap = FakeCap.open;
        FakeCap.works = works;
        screen.askPassword(.{ .sudo = sudo });
        defer screen.password.close();
        // Neither N nor S acts behind the prompt.
        for ("sample") |character| _ = pressCharacter(screen, character);
        screen.focused(false);
        try std.testing.expectEqual(0, screen.password.count);
        for ("nssample") |character| _ = pressCharacter(screen, character);
        try std.testing.expectEqual(View.read, screen.view_kind);
        renderBoth(screen);
        _ = pressNamed(screen, .backspace);
        for (0..7) |_| _ = pressNamed(screen, .backspace);
        for ("sample") |character| _ = pressCharacter(screen, character);
        _ = pressNamed(screen, .enter);
        for (0..2000) |_| {
            if (!screen.password.isOpen()) break;
            try std.testing.expect(screen.tickInterval() != null);
            screen.tick(5);
            try io.sleep(.fromMilliseconds(5), .awake);
        }
        try std.testing.expect(screen.is_opening);
        renderBoth(screen);
        while (screen.is_opening) screen.tick(50);
        renderBoth(screen);
        try std.testing.expectEqual(works, screen.reader == .simulated);
        if (!works) try std.testing.expectEqualStrings("The overlay didn't load.", screen.problem.title);
    }
    // Esc closes the prompt, not NFC, also while it is held.
    const screen = startSamples();
    screen.reader = .none;
    screen.open_cap = FakeCap.open;
    screen.askPassword(.{ .sudo = sudo });
    try std.testing.expectEqual(kit.Action.none, pressNamed(screen, .esc));
    try std.testing.expectEqual(kit.Action.none, screen.handleKey(.{ .key = .{ .named = .esc }, .down = true, .repeat = true }));
    try std.testing.expectEqualStrings("The chip needs an overlay, which root loads (Password Needed). Open NFC again to try.", screen.problem.advice);
    try std.testing.expectEqual(null, screen.tickInterval());
    renderBoth(screen);
    try std.testing.expectEqual(kit.Action.quit, pressNamed(screen, .esc));
}

test "the field goes off when NFC leaves the front, and comes back with it" {
    const chips = @import("st25r3916.zig");
    var chip: chips.FakeChip = .{};
    var device = try chips.startFake(&chip);
    var buffer: [type2.max_bytes]u8 = undefined;
    chip.memory = type2.blank(.ntag213, chip.uid, &buffer);
    test_screen = .{ .io = std.testing.io, .reader = .{ .device = &device } };
    const screen = &test_screen;
    screen.poll();
    try std.testing.expectEqual(Found.tag, screen.found);
    _ = pressNamed(screen, .tab);

    screen.focused(false);
    try std.testing.expect(!chip.hasField());
    screen.tick(250);
    try std.testing.expect(!chip.hasField());
    // What the same tag shows stays as it was left.
    screen.focused(true);
    try std.testing.expect(chip.hasField());
    screen.poll();
    try std.testing.expectEqual(View.info, screen.view_kind);
    screen.focused(true);
    screen.poll();
    try std.testing.expectEqual(View.info, screen.view_kind);

    // In the middle of a write the tag keeps its empty message, and Enter starts over.
    _ = pressNamed(screen, .esc);
    shareNote(screen, "Doors open at 6, and close when the last person has gone home");
    _ = pressNamed(screen, .enter);
    try std.testing.expectEqual(Step.confirm, screen.step);
    _ = pressNamed(screen, .enter);
    screen.tick(40);
    try std.testing.expectEqual(Step.writing, screen.step);
    screen.focused(false);
    try std.testing.expect(!chip.hasField());
    try std.testing.expectEqual(Step.removed, screen.step);
    try std.testing.expectEqual(0, type2.message(chip.memory.?, try type2.read(chip.memory.?), &test_message).len);

    // Another reader is near on the return: the field stays off until it has gone.
    chip.has_other_field = true;
    screen.focused(true);
    try std.testing.expect(!chip.hasField());
    screen.tick(250);
    try std.testing.expect(!chip.hasField());
    for ([_]View{ .write, .read }) |view| {
        screen.view_kind = view;
        screen.step = .waiting;
        screen.found = .nothing;
        renderBoth(screen);
    }
    chip.has_other_field = false;
    screen.tick(250);
    try std.testing.expect(chip.hasField());
    try std.testing.expectEqual(null, screen.field_problem);
}

test "a card that NFC can't read is named with its ID, which is never written or shared" {
    const chips = @import("st25r3916.zig");
    var buffer: [type2.max_bytes]u8 = undefined;
    const card = [16]u8{ 0x01, 0x10, 0x20, 0x30, 0x40, 0x50, 0x60, 0x70, 0, 0, 0, 0, 0, 0, 0, 0 };
    for ([_]struct { chips.FakeChip, []const u8, []const u8 }{
        .{ .{ .sak = 0x08 }, "MIFARE Classic 1K", "04 01 02 03 04 05 06" },
        .{ .{ .sak = 0x09 }, "MIFARE Classic Mini", "04 01 02 03 04 05 06" },
        .{ .{ .sak = 0x20 }, "such as a bank card", "04 01 02 03 04 05 06" },
        .{ .{ .felica = card }, "a FeliCa card", "01 10 20 30 40 50 60 70" },
        // The right kind, but not set up for messages.
        .{ .{}, no_content, "04 01 02 03 04 05 06" },
    }) |case| {
        var chip, const kind, const id = case;
        var device = try chips.startFake(&chip);
        if (chip.felica == null) {
            chip.memory = type2.blank(.ntag213, chip.uid, &buffer);
            chip.memory.?[12] = 0;
        }
        test_screen = .{ .io = std.testing.io, .reader = .{ .device = &device } };
        const screen = &test_screen;
        for (0..2) |_| screen.tick(250);
        try std.testing.expectEqual(Found.unreadable, screen.found);
        try std.testing.expect(shows(screen, kind) and shows(screen, id));
        try expectWhole(screen);
        renderBoth(screen);
        // Nothing of it is there to share, and as a target it stays as it is.
        _ = pressCharacter(screen, 's');
        try std.testing.expectEqual(View.kinds, screen.view_kind);
        _ = pressNamed(screen, .enter);
        screen.typeText("Hi");
        _ = pressNamed(screen, .enter);
        _ = pressNamed(screen, .enter);
        try std.testing.expectEqual(Step.unreadable, screen.step);
        _ = pressNamed(screen, .enter);
        screen.tick(40);
        try std.testing.expectEqual(Step.unreadable, screen.step);
        try std.testing.expectEqual(0, chip.writes);
    }
    // The longest text there can be, with an ID of ten bytes.
    test_screen = .{ .io = std.testing.io, .reader = .none, .found = .unreadable, .unread = .{ .sak = 0x20 } };
    test_screen.unread.?.uid = .{ .bytes = @splat(0xDD), .len = 10 };
    try expectWhole(&test_screen);
    renderBoth(&test_screen);
}

test "several tags at once are said in Read and in Write, and one alone is taken" {
    const chips = @import("st25r3916.zig");
    var chip: chips.FakeChip = .{ .has_second_tag = true };
    var device = try chips.startFake(&chip);
    var buffer: [type2.max_bytes]u8 = undefined;
    chip.memory = type2.blank(.ntag213, chip.uid, &buffer);
    test_screen = .{ .io = std.testing.io, .reader = .{ .device = &device } };
    const screen = &test_screen;
    for (0..2) |_| screen.tick(250);
    try std.testing.expect(shows(screen, "There is more than one tag."));
    try expectWhole(screen);
    renderBoth(screen);
    shareNote(screen, "Hi");
    _ = pressNamed(screen, .enter);
    try std.testing.expectEqual(Step.waiting, screen.step);
    screen.tick(250);
    try std.testing.expect(shows(screen, "Hold only one near the cap."));
    try expectWhole(screen);
    _ = pressNamed(screen, .enter);
    try std.testing.expectEqual(0, chip.writes);
    chip.has_second_tag = false;
    screen.tick(250);
    try std.testing.expectEqual(Step.confirm, screen.step);
    // Beside a tag that still shows, the bottom line says it.
    _ = pressNamed(screen, .esc);
    _ = pressNamed(screen, .esc);
    _ = pressNamed(screen, .esc);
    screen.view_kind = .read;
    screen.readTag();
    try std.testing.expectEqual(Found.tag, screen.found);
    chip.has_second_tag = true;
    chip.state = .idle;
    for (0..6) |_| screen.tick(250);
    try std.testing.expect(shows(screen, "Hold only one tag near the cap."));
    try expectWhole(screen);
}

test "a chip that stops working is said, and works again without a restart of NFC" {
    const chips = @import("st25r3916.zig");
    var chip: chips.FakeChip = .{};
    var device = try chips.startFake(&chip);
    var buffer: [type2.max_bytes]u8 = undefined;
    test_screen = .{ .io = std.testing.io, .reader = .{ .device = &device } };
    const screen = &test_screen;
    screen.tick(250);
    try std.testing.expect(shows(screen, "Hold a tag near the cap."));
    chip.is_unplugged = true;
    for (0..2) |_| {
        screen.tick(250);
        try std.testing.expect(shows(screen, "The NFC chip doesn't answer."));
    }
    chip.is_unplugged = false;
    chip.registers = @splat(0);
    chip.memory = type2.blank(.ntag213, chip.uid, &buffer);
    screen.tick(250);
    try std.testing.expectEqual(null, screen.field_problem);
    try std.testing.expectEqual(Found.tag, screen.found);
}

test "a temporary card ends when NFC leaves the front" {
    const screen = startSamples();
    tapSample(screen, "01-note.tag");
    _ = pressCharacter(screen, 's');
    screen.method = .tap;
    _ = pressNamed(screen, .enter);
    try std.testing.expect(test_simulator.card() != null);
    screen.focused(false);
    try std.testing.expectEqual(null, test_simulator.card());
    try std.testing.expectEqual(Note.card_cancelled, screen.note);
}

test "the chip gives an edited tag to a phone, with the field off, and is a reader again after" {
    const chips = @import("st25r3916.zig");
    const Phone = @import("phone.zig").Phone;
    var phone: Phone = .{ .leaves_after = 6 };
    var chip: chips.FakeChip = .{ .phone = &phone };
    var device = try chips.startFake(&chip);
    _ = startSamples();
    const image = imageOf("01-note.tag");
    chip.memory = image.memory[0..image.len];
    test_screen = .{ .io = std.testing.io, .reader = .{ .device = &device } };
    const screen = &test_screen;
    screen.poll();
    _ = pressCharacter(screen, 'e');
    typeKeys(screen, "!");
    _ = pressNamed(screen, .enter);
    // Share offers both, and Tap needs no tag.
    screen.method = .tap;
    _ = pressNamed(screen, .enter);
    try std.testing.expectEqual(View.tap, screen.view_kind);
    try std.testing.expect(!chip.hasField());
    // Its ID is made up, and not that of the tag.
    try std.testing.expectEqual(0x08, chip.identity[0]);
    try expectNoTagIds(chip.identity[0..4]);
    // The first phone leaves too soon, and the screen says so.
    screen.tick(250);
    try std.testing.expectEqual(View.tap, screen.view_kind);
    try std.testing.expect(screen.left_early);
    renderBoth(screen);
    phone = .{ .deaf_every = 4 };
    screen.tick(250);
    try std.testing.expectEqual(View.share, screen.view_kind);
    try std.testing.expectEqual(Note.card_read, screen.note);
    try std.testing.expectEqualStrings(screen.shareMessage(), phone.text());
    try std.testing.expect(std.mem.endsWith(u8, phone.text(), "!"));
    try std.testing.expect(chip.hasField());
    // Nobody comes: it ends after 30 seconds, on Esc, and when NFC leaves the front.
    chip.phone = null;
    for (0..3) |way| {
        _ = pressNamed(screen, .enter);
        try std.testing.expectEqual(View.tap, screen.view_kind);
        try std.testing.expect(!chip.hasField());
        switch (way) {
            0 => for (0..120) |_| screen.tick(250),
            1 => _ = pressNamed(screen, .esc),
            else => screen.focused(false),
        }
        try std.testing.expectEqual(View.share, screen.view_kind);
        try std.testing.expectEqual(way != 2, chip.hasField());
    }
    // A chip that fails says so.
    screen.focused(true);
    _ = pressNamed(screen, .enter);
    chip.is_broken = true;
    screen.tick(250);
    try std.testing.expectEqual(Note.card_failed, screen.note);
    renderBoth(screen);
}

test "random keys, taps and reads keep every rule" {
    var prng: std.Random.DefaultPrng = .init(0x4fc);
    const random = prng.random();
    const screen = startSamples();
    const keys = [_]@FieldType(kit.KeyEvent, "key"){
        .{ .character = 's' }, .{ .character = 'f' }, .{ .character = 'x' }, .{ .character = 't' },
        .{ .character = 'z' }, .{ .character = 'c' }, .{ .named = .enter },  .{ .named = .enter },
        .{ .named = .tab },    .{ .named = .up },     .{ .named = .down },   .{ .named = .esc },
        .{ .character = 'n' }, .{ .character = 'e' },
    };
    for (0..4000) |step| {
        // Fresh tags now and then, or every blank one would soon be written.
        if (step % 300 == 0) test_simulator.images = test_originals.images;
        const writing = screen.view_kind == .write and (screen.step == .confirm or screen.step == .writing);
        const target = test_simulator.present;
        const choice = random.uintLessThan(usize, keys.len + 7);
        if (choice < keys.len) {
            if (press(screen, keys[choice]) == .quit) screen.* = .{ .io = screen.io, .reader = screen.reader, .library = screen.library };
        } else switch (choice - keys.len) {
            0, 1 => test_simulator.tapNext(),
            2 => test_simulator.remove(),
            3 => test_simulator.phoneRead(random.enumValue(readers.CardEvent)),
            4 => {
                screen.focused(false);
                screen.tick(20);
                try expectRules(screen);
                screen.focused(true);
            },
            else => screen.tick(random.uintAtMost(u32, 3000)),
        }
        if (writing and screen.view_kind == .share and screen.note == .write_cancelled and target != null) {
            // The tag that was checked, found by its ID, is as it was.
            for (test_simulator.images[0..test_simulator.count]) |*image| {
                if (image.len < 8 or !std.mem.eql(u8, image.memory[0..8], screen.target[0..8])) continue;
                try std.testing.expectEqualSlices(u8, screen.target[0..screen.target_len], image.memory[0..screen.target_len]);
            }
        }
        try expectRules(screen);
        renderBoth(screen);
        // Esc leads out from anywhere, on copies of the screen and the reader.
        test_copy = test_simulator;
        test_leaving = screen.*;
        test_leaving.reader = .{ .simulated = &test_copy };
        var presses: usize = 0;
        while (pressNamed(&test_leaving, .esc) != .quit) : (presses += 1) try std.testing.expect(presses < 9);
    }
}
