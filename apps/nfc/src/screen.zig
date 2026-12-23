//! The NFC screens. Read shows what a tapped tag holds, Tab its tag information. S shares what
//! was read, and N writes a plain-text note to share: by writing it to a blank tag, checked by
//! reading it back, or by presenting it as a temporary card for one read, at most 30 seconds.
//! A music card shows its album. Enter on a web link asks, with its whole
//! address, before it opens it in the browser. The source tag's ID is shown, but never
//! written or shared.

const std = @import("std");
const kit = @import("kit");
const ndef = @import("ndef.zig");
const type2 = @import("type2.zig");
const content = @import("content.zig");
const contentline = @import("contentline.zig");
const vcard = @import("vcard.zig");
const icalendar = @import("icalendar.zig");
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
/// The longest note, in bytes: it fits one short NDEF text record, whose payload of at most
/// 255 bytes also holds a status byte and the two letters of the language.
pub const note_limit = 255 - 1 - 2;
const too_long = std.fmt.comptimePrint("A note holds {d} bytes.", .{note_limit});
/// What opens a web link: xdg-open hands it to the browser. QUBIX_OPENER names another
/// program, such as a stand-in for the tests.
pub const default_opener = "xdg-open";
/// The longest address the question shows whole, in five lines of the dialog. A longer one
/// isn't opened, as it couldn't be checked first.
const max_address = 150;
/// How long the browser has to take the link. The screen counts it in ticks, so that a test's
/// clock decides it; the job has the same limit in real time.
const open_timeout_ms = 10_000;
/// How long a line about an opened link shows.
const notice_ms = 3000;

/// The example of the system's tour that this app reports done; see kit/example.zig.
const example_name = "nfc-share";

pub const View = enum { read, info, music, share, write, tap, compose };
pub const Method = enum { write, tap };
pub const Found = enum { nothing, unreadable, tag };

pub const Step = enum { waiting, used, read_only, too_small, unreadable, confirm, other_data, writing, done, failed, removed, unknown };

/// The line at the bottom of Share, after a method has ended.
pub const Note = enum { choose, no_reader, not_built, written, write_cancelled, write_unfinished, write_unknown, card_read, card_timeout, card_cancelled, card_failed };

const months = [_][]const u8{ "Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec" };

fn isCharacter(event: kit.KeyEvent, character: u8) bool {
    return event.key == .character and event.key.character == character;
}

/// The language of a note's text record: "zh" when it has a Chinese character, else "en".
fn languageOf(text: []const u8) []const u8 {
    var characters = (std.unicode.Utf8View.init(text) catch return "en").iterator();
    while (characters.nextCodepoint()) |character| if (character >= 0x4E00 and character <= 0x9FFF) return "zh";
    return "en";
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

fn writeUid(uid: [7]u8, buffer: *[24]u8) []const u8 {
    return std.fmt.bufPrint(buffer, "{X:0>2} {X:0>2} {X:0>2} {X:0>2} {X:0>2} {X:0>2} {X:0>2}", .{ uid[0], uid[1], uid[2], uid[3], uid[4], uid[5], uid[6] }) catch unreachable;
}

fn writeLength(seconds: i64, lines: *Lines) []const u8 {
    if (seconds <= 0) return "None";
    if (@mod(seconds, 86_400) == 0) {
        const days = @divTrunc(seconds, 86_400);
        return lines.print("{d} day{s}", .{ days, if (days == 1) "" else "s" });
    }
    const minutes = @divTrunc(seconds, 60);
    if (minutes < 120) return lines.print("{d} min", .{minutes});
    if (@mod(minutes, 60) == 0) return lines.print("{d} h", .{@divTrunc(minutes, 60)});
    return lines.print("{d} h {d} min", .{ @divTrunc(minutes, 60), @mod(minutes, 60) });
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

/// What opening the cap's chip gave: a reader, or why there is none.
pub const Opened = union(enum) { reader: Reader, problem: ?[]const u8 };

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
    /// Why there is no reader, for the screen, when more is known than that.
    problem: ?[]const u8 = null,
    /// The music library's folder.
    library: []const u8 = "",
    view_kind: View = .read,
    /// Where Share and the tag information return to.
    back_to: View = .read,
    found: Found = .nothing,
    memory: [type2.max_bytes]u8 = undefined,
    memory_len: usize = 0,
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
    /// Pages of the plan written so far.
    written: usize = 0,
    /// The plan was begun and not finished, so a tag may hold a part of it.
    is_unfinished: bool = false,
    card_left_ms: u32 = 0,
    /// The note being written, in English or Pinyin.
    draft: kit.TextField = .{ .limit = note_limit, .wrap = true },
    /// Why the note didn't change or can't be shared, in place of its label.
    draft_notice: ?[]const u8 = null,
    /// The program that opens web links.
    opener: []const u8 = default_opener,
    /// The web link that the question asks to open, whole.
    address: [max_address]u8 = undefined,
    address_len: usize = 0,
    asking_open: bool = false,
    /// The question before the link opens, while asking. Cancel starts selected, so a stray
    /// Enter opens nothing.
    question: kit.Confirmation = undefined,
    /// The question's text, with the whole address: the question shows it from here.
    question_text: [max_address + 32]u8 = undefined,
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

    /// The message of the tag that was read, or nothing.
    fn message(self: *const Nfc) []const u8 {
        return type2.message(self.memory[0..self.memory_len], self.layout() orelse return "");
    }

    /// How many records the message of the tag has, or none for one that can't be read.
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

    fn readTag(self: *Nfc) void {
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
        self.record = if (ndef.parse(self.message())) |parsed| content.firstShown(parsed) else |_| 0;
        self.card = music.lookUp(self.io, self.library, read_layout.uid);
        if (self.card != null) self.view_kind = .music;
    }

    /// Whether a tag holds nothing but what it had before the last write and pages of that write.
    fn holdsOwnRest(self: *const Nfc, memory: []const u8) bool {
        if (!self.is_unfinished or memory.len != self.target_len or memory.len != self.plan.length) return false;
        var at: usize = 0;
        while (at < memory.len) : (at += type2.page_size) {
            const end = @min(at + type2.page_size, memory.len);
            const page = memory[at..end];
            if (!std.mem.eql(u8, page, self.target[at..end]) and !std.mem.eql(u8, page, self.plan.image[at..end])) return false;
        }
        return true;
    }

    fn askOverwrite(self: *Nfc) void {
        self.step = .other_data;
        self.question = .init(.{ .message = "This tag has no message, but other data. Overwrite it?", .confirm_label = "Overwrite", .cancel_label = "Cancel", .default_choice = .cancel });
    }

    /// Checks the tag on the reader as a destination: without a message, writable and large enough.
    fn checkTarget(self: *Nfc) void {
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
        const is_own = self.holdsOwnRest(memory);
        @memcpy(self.target[0..memory.len], memory);
        self.target_len = memory.len;
        self.is_unfinished = is_own;
        type2.plan(memory, target_layout, self.shareMessage(), &self.plan) catch |err| {
            self.step = switch (err) {
                error.Used => .used,
                error.ReadOnly => .read_only,
                error.TooLarge => .too_small,
            };
            return;
        };
        if (target_layout.has_other_data and !is_own) return self.askOverwrite();
        self.step = .confirm;
    }

    /// Whether the tag on the reader is the one that shows, with the same memory.
    fn isShownTag(self: *const Nfc) bool {
        if (self.found != .tag) return false;
        var memory: [type2.max_bytes]u8 = undefined;
        const again = self.reader.read(&memory) catch return false;
        return std.mem.eql(u8, again, self.memory[0..self.memory_len]);
    }

    /// Reads the tag of an unknown result again, and says what is on it. Another tag settles nothing.
    fn checkResult(self: *Nfc) void {
        var buffer: [type2.max_bytes]u8 = undefined;
        const memory = self.reader.read(&buffer) catch return;
        const found_layout = type2.read(memory) catch return;
        const wanted = type2.read(self.target[0..self.target_len]) catch return;
        if (!std.mem.eql(u8, &found_layout.uid, &wanted.uid)) return;
        self.step = if (std.mem.eql(u8, type2.message(memory, found_layout), self.shareMessage())) .done else if (found_layout.isEmpty()) .removed else .failed;
        if (self.step == .done) self.is_unfinished = false;
    }

    fn handleChange(self: *Nfc, change: readers.Change) void {
        // The field was off while NFC was away, so a tag that stayed is found again. It isn't news.
        const is_known = self.is_returning and change == .arrived and self.isShownTag();
        self.is_returning = false;
        switch (self.view_kind) {
            .read, .music, .info => if (change == .arrived and !is_known) self.readTag(),
            .write => switch (self.step) {
                .writing => self.step = .removed,
                .confirm, .other_data => if (change == .arrived) self.checkTarget() else {
                    self.step = .waiting;
                },
                // The result stays until Enter, also when the same tag is found again.
                .done => {},
                .unknown => if (change == .arrived) self.checkResult(),
                else => if (change == .arrived) self.checkTarget(),
            },
            .share, .tap, .compose => {},
        }
    }

    fn turnFieldOn(self: *Nfc) void {
        self.field_problem = null;
        self.reader.turnOn() catch |err| {
            std.log.info("the NFC field stays off: {t}", .{err});
            self.field_problem = if (err == error.OtherField) "Another reader's field is here." else "The NFC chip doesn't answer.";
        };
    }

    fn poll(self: *Nfc) void {
        if (self.is_away) return;
        if (self.field_problem != null) self.turnFieldOn();
        if (self.field_problem != null) return;
        if (self.reader.update(self.io)) |change| self.handleChange(change);
    }

    /// Reads the tag back and compares its message with the one written.
    fn verify(self: *Nfc) void {
        var memory: [type2.max_bytes]u8 = undefined;
        const read_back = self.reader.read(&memory) catch {
            self.step = .unknown;
            return;
        };
        const read_layout = type2.read(read_back) catch {
            self.step = .failed;
            return;
        };
        self.step = if (std.mem.eql(u8, type2.message(read_back, read_layout), self.shareMessage())) .done else .failed;
        if (self.step == .done) self.is_unfinished = false;
    }

    fn writeSome(self: *Nfc) void {
        for (0..pages_per_tick) |_| {
            if (self.written == self.plan.count) return self.verify();
            const page: usize = self.plan.pages[self.written];
            self.reader.writePage(page, self.plan.image[page * type2.page_size ..][0..type2.page_size].*) catch {
                // The last page makes the message count, and the tag may have taken it without an answer.
                self.step = if (self.written + 1 == self.plan.count) .unknown else .removed;
                return;
            };
            self.written += 1;
        }
        if (self.written == self.plan.count) self.verify();
    }

    /// Puts back the pages written so far. The header page goes last, so until then the tag
    /// reads as empty; this makes it the same, byte for byte, as before. False when the tag has gone.
    fn undoWrite(self: *Nfc) bool {
        var index = self.written;
        while (index > 0) {
            index -= 1;
            const page: usize = self.plan.pages[index];
            self.reader.writePage(page, self.target[page * type2.page_size ..][0..type2.page_size].*) catch return false;
        }
        self.written = 0;
        self.is_unfinished = false;
        return true;
    }

    /// Whether this reader can present a card. The cap's chip can't yet.
    fn canTap(self: *const Nfc) bool {
        return self.reader == .simulated;
    }

    fn endCard(self: *Nfc, note: Note) void {
        self.reader.stopCard();
        self.view_kind = .share;
        self.note = note;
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

    fn startShare(self: *Nfc) void {
        self.is_unfinished = false;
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

    /// Shares the note as a text record. An empty one can't be shared.
    fn shareNote(self: *Nfc) void {
        self.is_unfinished = false;
        const text = self.draft.text();
        if (text.len == 0) {
            self.draft_notice = "Type a note first.";
            return;
        }
        self.share_len = (content.textMessage(languageOf(text), text, &self.share) catch {
            self.draft_notice = too_long;
            return;
        }).len;
        self.back_to = .compose;
        self.view_kind = .share;
        self.method = .write;
        self.note = .choose;
    }

    /// Gives a key to the note. A character or a chosen word that doesn't fit says why; Enter
    /// shares the note and Esc drops it.
    fn composeKey(self: *Nfc, event: kit.KeyEvent) void {
        const before = self.draft.text().len;
        const was_composing = self.draft.isComposing();
        const spelling = self.draft.input.spelling().len;
        const outcome = self.draft.handleKey(event);
        if (outcome == .changed) self.draft_notice = null;
        if (outcome != .ignored) {
            if (outcome != .used or !event.down or event.ctrl or event.alt or self.draft.text().len != before) return;
            const inserts = event.key == .character or event.is(.space);
            const chose = event.is(.space) or (event.key == .character and event.key.character >= '1' and event.key.character <= '6');
            const refused = if (was_composing) chose and self.draft.input.spelling().len == spelling else inserts and !self.draft.isComposing();
            if (refused) self.draft_notice = too_long;
            return;
        }
        if (!event.down) return;
        if (event.is(.enter)) self.shareNote();
        if (event.is(.esc)) {
            self.draft.setText("");
            self.draft_notice = null;
            self.view_kind = .read;
        }
    }

    /// Starts the chosen method, or says why nothing here can share. A tag held to a cap that
    /// isn't there would never arrive.
    fn choose(self: *Nfc) void {
        switch (self.reader) {
            .none => {
                self.note = .no_reader;
                return;
            },
            .device => if (self.method == .tap) {
                self.note = .not_built;
                return;
            },
            .simulated => {},
        }
        switch (self.method) {
            .write => {
                self.view_kind = .write;
                self.step = .waiting;
                self.written = 0;
            },
            .tap => {
                self.reader.startCard(self.shareMessage()) catch {
                    self.note = .card_failed;
                    return;
                };
                self.view_kind = .tap;
                self.card_left_ms = card_ms;
            },
        }
    }

    fn startWriting(self: *Nfc) void {
        self.step = .writing;
        self.written = 0;
        self.is_unfinished = true;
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
            const was_writing = self.step == .writing;
            const is_back = !was_writing or self.undoWrite();
            self.view_kind = .share;
            self.note = if (self.step == .unknown) .write_unknown else if (!is_back) .write_unfinished else if (was_writing or self.step == .confirm) .write_cancelled else .choose;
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
            .too_small => if (self.canTap()) {
                self.view_kind = .share;
                self.method = .tap;
                self.choose();
            },
            else => {},
        }
    }

    fn say(self: *Nfc, comptime format: []const u8, arguments: anytype) void {
        self.notice_len = (std.fmt.bufPrint(&self.notice, format, arguments) catch return).len;
        self.notice_left_ms = notice_ms;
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
            .confirm, .other_data => self.step = .waiting,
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
                self.problem = std.fmt.bufPrint(&self.problem_buffer, "The chip needs an overlay, which root loads ({s}). Open NFC again to try.", .{self.password.reason()}) catch unreachable;
            return .none;
        }
        // The note has every key, releases too, so that letters and Pinyin reach it.
        if (self.view_kind == .compose) {
            self.composeKey(event);
            return .none;
        }
        // The question has every key, its repeats and releases too.
        if (self.view_kind == .read and self.asking_open) {
            self.handleOpenKey(event);
            return .none;
        }
        if (self.view_kind == .write and self.step == .other_data) {
            self.handleOverwriteKey(event);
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
            if (self.view_kind == .tap) simulator.phoneRead(true) else simulator.tapNext();
            self.poll();
            if (self.view_kind == .tap) if (self.reader.cardEvent()) |card_event| if (card_event == .read_complete) self.endCard(.card_read);
            return .none;
        };
        switch (self.view_kind) {
            .read => {
                if (event.is(.enter)) self.askOpen();
                // Held, it closed the prompt and does nothing more.
                if (event.is(.esc) and !event.repeat) return .quit;
                if (isCharacter(event, 's')) {
                    self.startShare();
                    if (self.view_kind == .share and self.holdsNote()) self.reachExample();
                }
                if (isCharacter(event, 'n') and !event.ctrl and !event.alt) {
                    self.view_kind = .compose;
                    self.draft_notice = null;
                }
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
                    self.is_unfinished = false;
                    // The same message was taken when Share opened.
                    self.takeFromTag() catch {};
                }
                if (event.is(.enter)) self.choose();
            },
            .write => self.handleWriteKey(event),
            .tap => if (event.is(.esc)) self.endCard(.card_cancelled),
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
            if (self.reader.cardEvent()) |card_event| if (card_event == .read_complete) return self.endCard(.card_read);
            self.card_left_ms -|= elapsed_ms;
            if (self.card_left_ms == 0) self.endCard(.card_timeout);
        }
    }

    fn waiting(self: *const Nfc, ui: *kit.Ui) void {
        if (self.password.isOpen()) {
            const body = ui.column().grow().child(ui.emptyState("The cap isn't set up yet.", .{}));
            ui.add(body);
            return self.password.show(ui, body);
        }
        if (self.is_opening) return ui.add(ui.emptyState("The cap is being set up.", .{}));
        if (self.field_problem) |problem| return ui.add(ui.emptyState("The reader is off.", .{ .detail = problem }));
        switch (self.reader) {
            .none => ui.add(ui.emptyState("There is no NFC reader.", .{ .detail = self.problem orelse "Plug in the CC1101 cap, which has one. QUBIX_NFC_SIM names a folder of sample tags to try it without." })),
            .device => ui.add(.{
                ui.emptyState("Hold a tag near the cap.", .{ .detail = "Reading leaves it unchanged." }),
                footer(ui, "Ready to Read a Tag", .highlight),
            }),
            .simulated => ui.add(.{
                ui.emptyState("Hold a tag near the cap.", .{ .detail = "Reading leaves it unchanged. With the simulated reader, T taps the next sample tag." }),
                footer(ui, "Ready to Read a Tag", .highlight),
            }),
        }
    }

    /// Under a tag that shows: whether the next one can come.
    fn readiness(self: *const Nfc) []const u8 {
        return self.field_problem orelse "Ready to Read Another Tag";
    }

    fn read(self: *const Nfc, ui: *kit.Ui) void {
        switch (self.found) {
            .nothing => return self.waiting(ui),
            .unreadable => return ui.add(.{
                ui.emptyState("This tag can't be read.", .{ .detail = "It may not hold NDEF, or it moved away too soon." }),
                footer(ui, self.readiness(), .highlight),
            }),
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
        const place = if (records > 1) ui.print("Record {d} of {d}", .{ self.record + 1, records }) else "";
        const visible = self.visibleLines();
        const first = @min(self.scroll, lines.count -| visible);
        const end = @min(lines.count, first + visible);
        if (shown != null and shown.? == .text) {
            // Text as the read sketch shows it: the tag above, the note below.
            var uid: [24]u8 = undefined;
            const note = ui.column().gap(.small).child(if (records > 1) field(ui, place, "NDEF Text", .text) else line(ui, "NDEF Text", .text));
            for (lines.items[first..end]) |each| _ = note.child(line(ui, each.value, .name));
            return ui.add(.{
                divided(ui, ui.column().gap(.medium).children(.{ field(ui, "Tag Type", "NFC-A", .name), field(ui, "Tag ID", writeUid(read_layout.uid, &uid), .name) })),
                note,
                footer(ui, self.readiness(), .highlight),
            });
        }
        const kind = if (bytes.len == 0) (if (read_layout.isBlank()) "Blank Tag" else "No Message") else if (shown) |found| found.label() else "Broken Message";
        const fields = ui.column().gap(.large);
        for (lines.items[first..end]) |each| {
            // A long value continues, indented, on the lines below its label.
            _ = fields.child(if (each.label.len == 0) line(ui, each.value, .name).paddingLeft(.px(kit.ui.Space.small.pixels() + 2 * kit.mono.advance)) else field(ui, each.label, each.value, .name));
        }
        const position = if (lines.count > visible) ui.print("{d}/{d}", .{ end, lines.count }) else "";
        ui.add(.{
            divided(ui, ui.row().paddingX(.small).children(.{ ui.text(if (records > 1) place else "NFC-A"), ui.spacer(), ui.text(kind).color(.highlight) })),
            fields,
            ui.spacer(),
            ui.row().paddingX(.small).alignment(.end).children(.{ ui.text(if (read_layout.read_only) "Read Only" else "Writable"), ui.spacer(), ui.text(position).font(.small) }),
        });
    }

    fn info(self: *const Nfc, ui: *kit.Ui) void {
        const read_layout = self.layout() orelse return;
        var uid: [24]u8 = undefined;
        ui.add(.{
            ui.column().gap(.medium).children(.{
                field(ui, "Tag Type", "NFC-A", .name),
                field(ui, "Tag ID", writeUid(read_layout.uid, &uid), .name),
                field(ui, "Chip", read_layout.chip.name(), .name),
                field(ui, "Message", ui.print("{d} of {d} bytes", .{ self.message().len, read_layout.data_size }), .name),
                field(ui, "Access", if (read_layout.read_only) "Read Only" else "Writable", .name),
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

    /// The kinds of the records that Share takes, such as "NDEF Text, HTTPS Link".
    fn recordKinds(ui: *kit.Ui, parsed: ndef.Message) []const u8 {
        var text: [160]u8 = undefined;
        var writer: std.Io.Writer = .fixed(&text);
        for (parsed.slice(), 0..) |record, index| {
            var buffer: content.Buffer = undefined;
            writer.print("{s}{s}", .{ if (index > 0) ", " else "", content.fromRecord(record, &buffer).label() }) catch break;
        }
        return ui.keepBytes(writer.buffered());
    }

    /// The top line of Share, Write and the card: the format and what the message says.
    fn shareHeader(self: *const Nfc, ui: *kit.Ui) ?*kit.ui.Element {
        const parsed = ndef.parse(self.shareMessage()) catch return null;
        if (parsed.count > 1) return divided(ui, field(ui, "Whole Tag", recordKinds(ui, parsed), .name));
        var buffer: content.Buffer = undefined;
        const shown = content.classify(parsed, &buffer);
        var summary_buffer: [256]u8 = undefined;
        return divided(ui, field(ui, shown.label(), summary(shown, &summary_buffer), .name));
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
            .no_reader => "This needs the CC1101 cap for NFC.",
            .not_built => "Tap isn't built for this cap yet.",
            .written => "Written and verified.",
            .write_cancelled => "Cancelled. The tag is unchanged.",
            .write_unfinished => "The tag left too soon. Write it again.",
            .write_unknown => "The tag may hold it. Read it to see.",
            .card_read => "Read once. The card has ended.",
            .card_timeout => "30 seconds passed. The card ended.",
            .card_cancelled => "Cancelled. The card has ended.",
            .card_failed => "This reader can't present a card.",
        };
        ui.add(.{ self.shareHeader(ui), ui.list(&.{ .selected = @backingInt(self.method) }, &options, .{}), footer(ui, note, .highlight) });
    }

    fn writeTag(self: *const Nfc, ui: *kit.Ui) void {
        const size = self.share_len;
        const target_layout = type2.read(self.target[0..self.target_len]) catch null;
        const chip = if (target_layout) |found| found.chip.name() else "tag";
        const room = if (target_layout) |found| type2.room(found) else 0;
        const texts: [3][]const u8 = switch (self.step) {
            .waiting => if (self.field_problem) |problem| .{ "The reader is off.", problem, "Not Ready" } else .{ "Hold a blank tag near the cap.", ui.print("The message takes {d} bytes.", .{size}), "Waiting for a Tag" },
            .used => .{ "This tag already holds a message.", "It stays unchanged. Try a blank one.", "Not Written" },
            .read_only => .{ "This tag is read-only.", "It stays unchanged.", "Not Written" },
            .too_small => .{ ui.print("It is {d} bytes, {s} holds {d}.", .{ size, chip, room }), if (self.canTap()) "Try a larger tag, or share by tap." else "Try a larger tag.", "Not Written" },
            .unreadable => .{ "This tag can't be read.", "Hold it still, or try another.", "Not Written" },
            .confirm => .{ ui.print("Write {d} bytes to this {s}?", .{ size, chip }), ui.print("It is blank, with room for {d}.", .{room}), "Enter writes, Esc cancels." },
            .other_data => .{ ui.print("This {s} isn't blank.", .{chip}), "It has no message, but other data.", "" },
            .writing => .{ "Keep the tag still while it writes.", "", ui.print("{d} of {d} Pages", .{ self.written, self.plan.count }) },
            .done => .{ "Written and verified.", "The tag reads back the same message.", "Enter finishes." },
            .failed => .{ "The tag reads back something else.", "Enter tries again.", "Not Verified" },
            .removed => .{ "Writing stopped before the end.", "Its message is empty. Try again.", "Not Written" },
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
        ui.add(.{
            self.shareHeader(ui),
            line(ui, "Hold a phone near the cap.", .name),
            ui.row().gap(.medium).alignment(.end).paddingX(.small).children(.{
                ui.textf("{d:0>2}", .{left_s}).font(.clock).color(.highlight),
                ui.text("Seconds Left").paddingBottom(.tiny),
            }),
            ui.progress(@intCast(@as(u64, self.card_left_ms) * 100 / card_ms), .{}),
            footer(ui, "It ends after one complete read.", .text),
        });
    }

    fn compose(self: *const Nfc, ui: *kit.Ui) void {
        ui.add(.{
            ui.row().paddingX(.small).children(.{
                ui.text(self.draft_notice orelse "Plain Text Note").ellipsis().grow().color(.highlight),
                // Bytes, not characters: a Chinese character takes three.
                ui.textf("{d}/{d} B", .{ self.draft.text().len, note_limit }),
            }),
            ui.input(&self.draft, ">").grow(),
        });
    }

    fn hints(self: *const Nfc) []const kit.widgets.Hint {
        const can_share = self.found == .tag and self.message().len > 0;
        var buffer: content.Buffer = undefined;
        const has_link = can_share and self.link(&buffer) != null;
        const has_records = self.recordCount() > 1;
        return switch (self.view_kind) {
            // The question gives its own.
            .read => if (self.asking_open)
                &.{}
                // Five don't fit the bar, so a link leaves N out: a new note is started more often
                // from a screen that shows no link, where its hint stays.
                // For several records Tab moves to the help too.
            else if (has_records and has_link)
                &.{ .{ .key = "Ent", .action = "Open" }, .{ .key = "S", .action = "Share" }, .{ .key = "Z/C", .action = "Next" }, .{ .key = "Esc", .action = "Back" } }
            else if (has_records)
                &.{ .{ .key = "S", .action = "Share" }, .{ .key = "Z/C", .action = "Next" }, .{ .key = "Tab", .action = "Info" }, .{ .key = "Esc", .action = "Back" } }
            else if (has_link)
                &.{ .{ .key = "Ent", .action = "Open" }, .{ .key = "S", .action = "Share" }, .{ .key = "Tab", .action = "Info" }, .{ .key = "Esc", .action = "Back" } }
            else if (can_share)
                &.{ .{ .key = "S", .action = "Share" }, .{ .key = "N", .action = "Note" }, .{ .key = "Tab", .action = "Info" }, .{ .key = "Esc", .action = "Back" } }
            else if (self.found == .tag)
                &.{ .{ .key = "N", .action = "Note" }, .{ .key = "Tab", .action = "Info" }, .{ .key = "Esc", .action = "Back" } }
            else if (self.reader == .simulated)
                &.{ .{ .key = "T", .action = "Tap" }, .{ .key = "N", .action = "Note" }, .{ .key = "Esc", .action = "Back" } }
            else
                &.{ .{ .key = "N", .action = "Note" }, .{ .key = "Esc", .action = "Back" } },
            .info => &.{.{ .key = "Esc", .action = "Back" }},
            .music => &.{ .{ .key = "S", .action = "Share" }, .{ .key = "Tab", .action = "Info" }, .{ .key = "Esc", .action = "Back" } },
            .share => &.{ .{ .key = "F/X", .action = "Method" }, .{ .key = "Ent", .action = "Next" }, .{ .key = "Esc", .action = "Back" } },
            .write => switch (self.step) {
                .confirm => &.{ .{ .key = "Ent", .action = "Write" }, .{ .key = "Esc", .action = "Cancel" } },
                .done => &.{.{ .key = "Ent", .action = "Done" }},
                .failed, .removed => &.{ .{ .key = "Ent", .action = "Retry" }, .{ .key = "Esc", .action = "Back" } },
                .unknown => &.{ .{ .key = "Ent", .action = "Read" }, .{ .key = "Esc", .action = "Back" } },
                .too_small => if (!self.canTap()) &.{.{ .key = "Esc", .action = "Back" }} else &.{ .{ .key = "Ent", .action = "Share by Tap" }, .{ .key = "Esc", .action = "Back" } },
                .writing => &.{.{ .key = "Esc", .action = "Cancel" }},
                // The question gives its own.
                .other_data => &.{},
                else => &.{.{ .key = "Esc", .action = "Back" }},
            },
            .tap => &.{.{ .key = "Esc", .action = "Cancel" }},
            .compose => &.{ .{ .key = "Ent", .action = "Share" }, .{ .key = "Esc", .action = "Back" } },
        };
    }

    /// The keys that the hint bar doesn't show, for the help.
    fn help(self: *const Nfc, ui: *kit.Ui) void {
        // A simulated tag comes on T, as the first hint says until one was read.
        const taps = self.reader == .simulated and self.view_kind != .compose;
        if (taps and (self.view_kind != .read or self.found == .tag)) ui.help(&.{.{ .key = "T", .action = "Tap" }});
        var buffer: content.Buffer = undefined;
        switch (self.view_kind) {
            .read => {
                if (self.found != .tag) return;
                if (self.maxScroll() > 0) ui.help(&.{.{ .key = "F/X", .action = "Scroll" }});
                const has_link = self.message().len > 0 and self.link(&buffer) != null;
                const has_records = self.recordCount() > 1;
                if (has_link or has_records) ui.help(&.{.{ .key = "N", .action = "Note" }});
                if (has_link and has_records) ui.help(&.{.{ .key = "Tab", .action = "Info" }});
            },
            .music => ui.help(&.{.{ .key = "Tab", .action = "Info" }}),
            .info => ui.help(&.{.{ .key = "Tab", .action = "Back" }}),
            .compose => ui.help(&.{.{ .key = "Ctrl+Spc", .action = "Input Language" }}),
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
            .compose => ui.print("NFC / Note {s}", .{self.draft.language().label()}),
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
            .compose => self.compose(ui),
        }
        if ((self.view_kind == .read and self.asking_open) or (self.view_kind == .write and self.step == .other_data)) ui.confirmation(&self.question);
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
            .compose => {
                _ = nfc.handleKey(.{ .key = .{ .character = 'n' }, .down = true });
                nfc.draft.setText("Doors open at 6");
            },
        }
        return nfc;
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
    /// to confirm.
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
    return type2.message(memory, type2.read(memory) catch return "");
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
        test_simulator.phoneRead(true);
        screen.tick(100);
        try std.testing.expectEqual(Note.card_read, screen.note);
        try std.testing.expectEqual(null, test_simulator.card());
        _ = pressNamed(screen, .esc);
        try std.testing.expectEqual(View.read, screen.view_kind);
    }
}

test "without a reader that can share, a note says so instead of waiting for a tag" {
    var device: @import("st25r3916.zig").Device = undefined;
    for ([_]struct { Reader, Note }{ .{ .none, .no_reader }, .{ .{ .device = &device }, .not_built } }) |case| {
        test_screen = .{ .io = std.testing.io, .reader = case[0] };
        const screen = &test_screen;
        _ = pressCharacter(screen, 'n');
        screen.draft.setText("Doors open at 6");
        _ = pressNamed(screen, .enter);
        for ([_]Method{ .write, .tap }) |method| {
            // Writing works with the cap's chip; being a card for a phone doesn't yet.
            if (case[0] == .device and method == .write) continue;
            screen.note = .choose;
            screen.method = method;
            _ = pressNamed(screen, .enter);
            try std.testing.expectEqual(View.share, screen.view_kind);
            try std.testing.expectEqual(case[1], screen.note);
            renderBoth(screen);
        }
    }
}

test "a message too large for the tag isn't offered by tap when the reader can't do that" {
    const screen = startSamples();
    var device: @import("st25r3916.zig").Device = undefined;
    screen.reader = .{ .device = &device };
    screen.view_kind = .write;
    screen.step = .too_small;
    for (screen.hints()) |hint| try std.testing.expect(!std.mem.eql(u8, hint.key, "Ent"));
    _ = pressNamed(screen, .enter);
    try std.testing.expectEqual(Step.too_small, screen.step);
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

test "a used, read-only, too small or unreadable tag stays unchanged" {
    const screen = startSamples();
    for ([_]struct { []const u8, []const u8, Step }{
        .{ "02-link.tag", "01-note.tag", .used },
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
    screen.tick(notice_ms);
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
    for ("snf") |character| _ = pressCharacter(screen, character);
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
    try std.testing.expectEqual(Step.other_data, screen.step);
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
        _ = pressCharacter(screen, 'n');
        screen.draft.setText("Hi");
        _ = pressNamed(screen, .enter);
        _ = pressNamed(screen, .enter);
        screen.checkTarget();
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
    try std.testing.expectEqual(Step.other_data, screen.step);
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
        test_simulator.phoneRead(false);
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
    try std.testing.expectEqual(View.compose, screen.view_kind);
    // An empty note can't be shared.
    _ = pressNamed(screen, .enter);
    try std.testing.expectEqual(View.compose, screen.view_kind);
    try std.testing.expectEqualStrings("Type a note first.", screen.draft_notice.?);
    // t types, rather than tapping a tag.
    typeKeys(screen, "Doors open at 6");
    try std.testing.expectEqualStrings("Doors open at 6", screen.draft.text());
    try std.testing.expectEqual(null, screen.draft_notice);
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
    // Esc goes back to the note, then drops it.
    _ = pressNamed(screen, .esc);
    try std.testing.expectEqual(View.compose, screen.view_kind);
    try std.testing.expectEqualStrings("Doors open at 6", screen.draft.text());
    _ = pressNamed(screen, .esc);
    try std.testing.expectEqual(View.read, screen.view_kind);
    try std.testing.expectEqualStrings("", screen.draft.text());
    // The tag, read again, holds the note.
    test_simulator.remove();
    screen.poll();
    tapSample(screen, "09-blank-ntag216.tag");
    var buffer: content.Buffer = undefined;
    const read_back = try noteOf(screen.message(), &buffer);
    try std.testing.expectEqualStrings("Doors open at 6", read_back.text);
    try std.testing.expectEqualStrings("en", read_back.language);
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
    _ = pressCharacter(screen, 'n');
    typeKeys(screen, "Hello");
    _ = pressNamed(screen, .enter);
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
    _ = pressCharacter(screen, 'n');
    try expectHelp(screen, "Ctrl+Spc");
}

test "a note in Pinyin is shared by tap" {
    const screen = startSamples();
    _ = pressCharacter(screen, 'n');
    _ = screen.handleKey(.{ .key = .{ .named = .space }, .down = true, .ctrl = true });
    _ = screen.handleKey(.{ .key = .{ .named = .space }, .down = false, .ctrl = true });
    try std.testing.expectEqualStrings("CN", screen.draft.language().label());
    typeKeys(screen, "nihao");
    try std.testing.expect(screen.draft.isComposing());
    renderBoth(screen);
    typeKeys(screen, "1");
    try std.testing.expectEqualStrings("\u{4f60}\u{597d}", screen.draft.text());
    _ = pressNamed(screen, .enter);
    try std.testing.expectEqual(View.share, screen.view_kind);
    screen.method = .tap;
    _ = pressNamed(screen, .enter);
    try std.testing.expectEqual(View.tap, screen.view_kind);
    var buffer: content.Buffer = undefined;
    const shared = try noteOf(test_simulator.card().?, &buffer);
    try std.testing.expectEqualStrings("\u{4f60}\u{597d}", shared.text);
    try std.testing.expectEqualStrings("zh", shared.language);
    test_simulator.phoneRead(true);
    screen.tick(100);
    try std.testing.expectEqual(Note.card_read, screen.note);
}

test "a note stops at the size of one short text record, and says so" {
    const screen = startSamples();
    _ = pressCharacter(screen, 'n');
    for (0..note_limit) |_| typeKeys(screen, "a");
    try std.testing.expectEqual(null, screen.draft_notice);
    typeKeys(screen, "b");
    try std.testing.expectEqual(note_limit, screen.draft.text().len);
    try std.testing.expectEqualStrings(too_long, screen.draft_notice.?);
    renderBoth(screen);
    _ = pressNamed(screen, .enter);
    try std.testing.expectEqual(View.share, screen.view_kind);
    // A short record: its header's SR flag, and a payload length that fits in one byte.
    const message = screen.shareMessage();
    try std.testing.expect(message[0] & 0x10 != 0);
    try std.testing.expectEqual(255, message[2]);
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
        var text: [24]u8 = undefined;
        try std.testing.expect(std.mem.indexOf(u8, bytes, writeUid(uid, &text)) == null);
    }
}

fn expectRules(screen: *const Nfc) !void {
    switch (screen.view_kind) {
        .music => try std.testing.expect(screen.card != null),
        .info => try std.testing.expect(screen.found == .tag),
        .share, .write, .tap => _ = try ndef.parse(screen.shareMessage()),
        .read => {},
        .compose => try std.testing.expect(screen.draft.text().len <= note_limit),
    }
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
        return if (works) .{ .reader = .{ .simulated = &test_simulator } } else .{ .problem = "The overlay didn't load." };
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
        if (!works) try std.testing.expectEqualStrings("The overlay didn't load.", screen.problem.?);
    }
    // Esc closes the prompt, not NFC, also while it is held.
    const screen = startSamples();
    screen.reader = .none;
    screen.open_cap = FakeCap.open;
    screen.askPassword(.{ .sudo = sudo });
    try std.testing.expectEqual(kit.Action.none, pressNamed(screen, .esc));
    try std.testing.expectEqual(kit.Action.none, screen.handleKey(.{ .key = .{ .named = .esc }, .down = true, .repeat = true }));
    try std.testing.expectEqualStrings("The chip needs an overlay, which root loads (Password Needed). Open NFC again to try.", screen.problem.?);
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
    _ = pressCharacter(screen, 'n');
    screen.draft.setText("Doors open at 6, and close when the last person has gone home");
    _ = pressNamed(screen, .enter);
    _ = pressNamed(screen, .enter);
    screen.checkTarget();
    try std.testing.expectEqual(Step.confirm, screen.step);
    _ = pressNamed(screen, .enter);
    screen.tick(40);
    try std.testing.expectEqual(Step.writing, screen.step);
    screen.focused(false);
    try std.testing.expect(!chip.hasField());
    try std.testing.expectEqual(Step.removed, screen.step);
    try std.testing.expectEqual(0, type2.message(chip.memory.?, try type2.read(chip.memory.?)).len);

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

test "random keys, taps and reads keep every rule" {
    var prng: std.Random.DefaultPrng = .init(0x4fc);
    const random = prng.random();
    const screen = startSamples();
    const keys = [_]@FieldType(kit.KeyEvent, "key"){
        .{ .character = 's' }, .{ .character = 'f' }, .{ .character = 'x' }, .{ .character = 't' },
        .{ .character = 'z' }, .{ .character = 'c' }, .{ .named = .enter },  .{ .named = .enter },
        .{ .named = .tab },    .{ .named = .up },     .{ .named = .down },   .{ .named = .esc },
        .{ .character = 'n' },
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
            3 => test_simulator.phoneRead(random.boolean()),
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
        while (pressNamed(&test_leaving, .esc) != .quit) : (presses += 1) try std.testing.expect(presses < 5);
    }
}
