//! The Messages screen: Chat, the conversation and a draft, and Radio, push-to-talk with a brief
//! banner for each incoming text. Tab switches between them and keeps the draft.
//!
//! Voice sends silent frames for now: the state, timing and airtime are real, the audio is
//! planned.

const std = @import("std");
const kit = @import("kit");
const airtime = @import("airtime.zig");
const frame = @import("frame.zig");
const links = @import("link.zig");
const Peer = @import("peer.zig").Peer;
const sim = @import("sim.zig");

pub const View = enum { chat, radio };

pub const Status = enum {
    /// Queued until the channel is clear.
    waiting,
    /// Sent, and waiting for an acknowledgement.
    sent,
    delivered,
    failed,
    /// From the peer.
    received,
};

pub const Message = struct {
    mine: bool,
    sender: u16,
    sequence: u16,
    status: Status,
    bytes: [frame.max_text]u8,
    len: usize,

    pub fn text(self: *const Message) []const u8 {
        return self.bytes[0..self.len];
    }
};

pub const max_messages = 64;
/// How long an incoming text shows in Radio. The design's example.
pub const banner_ms = 5000;
/// Talk time per turn, also the design's example.
pub const talk_limit_ms = 6000;
/// One voice frame carries 160 ms of speech.
pub const voice_frame_ms = 160;
/// Without a voice frame for this long, the peer has stopped talking.
const listen_timeout_ms = 600;
const notice_ms = 4000;

const Talk = struct { session: u8, elapsed_ms: u32 = 0, next_frame_ms: u32 = 0 };
const Banner = struct { message: usize, left_ms: u32 };
const Notice = struct { bytes: [48]u8, len: usize, left_ms: u32 };

/// Chat's layout: four lines of messages above the label and the input line.
const message_lines = 4;
const line_top = 26;
const line_pitch = 18;
const text_left = 56;
const text_columns = 28;
const label_top = 99;
const field: kit.Rect = .{ .x = 5, .y = 112, .w = 310, .h = 28 };
const field_columns = 34;
/// Radio's layout.
const status_box: kit.Rect = .{ .x = 5, .y = 24, .w = 310, .h = 54 };
const banner_box: kit.Rect = .{ .x = 5, .y = 101, .w = 310, .h = 47 };

/// The text as the font can draw it: each character beyond ASCII becomes one '?'.
fn visible(text: []const u8, buffer: []u8) []const u8 {
    var length: usize = 0;
    var at: usize = 0;
    while (at < text.len and length < buffer.len) {
        const size = std.unicode.utf8ByteSequenceLength(text[at]) catch 1;
        buffer[length] = if (size == 1 and text[at] < 0x80) text[at] else '?';
        length += 1;
        at += @min(size, text.len - at);
    }
    return buffer[0..length];
}

/// Characters, not bytes: what the screen shows of the text.
fn columns(text: []const u8) usize {
    var count: usize = 0;
    for (text) |byte| count += @intFromBool(byte & 0xC0 != 0x80);
    return count;
}

/// Where the line that starts at `start` ends: after at most `width` characters, at the last
/// space if the text goes on.
pub fn lineEnd(text: []const u8, start: usize, width: usize) usize {
    var at = start;
    var count: usize = 0;
    var last_space: ?usize = null;
    while (at < text.len) {
        if (text[at] & 0xC0 != 0x80) {
            if (count == width) break;
            count += 1;
        }
        if (text[at] == ' ') last_space = at;
        at += 1;
    }
    if (at >= text.len) return text.len;
    if (text[at] == ' ') return at;
    if (last_space) |space| if (space > start) return space;
    return at;
}

/// The start of the next line: past the space a line broke at.
fn nextLine(text: []const u8, end: usize) usize {
    return if (end < text.len and text[end] == ' ') end + 1 else end;
}

fn lineCount(text: []const u8) usize {
    var count: usize = 0;
    var start: usize = 0;
    while (true) {
        const end = lineEnd(text, start, text_columns);
        count += 1;
        start = nextLine(text, end);
        if (start >= text.len) return count;
    }
}

/// The end of the text that fits `width` characters, starting at a character.
fn tail(text: []const u8, width: usize) []const u8 {
    var start = text.len;
    var count: usize = 0;
    while (start > 0) {
        var previous = start - 1;
        while (previous > 0 and text[previous] & 0xC0 == 0x80) previous -= 1;
        if (count == width) break;
        count += 1;
        start = previous;
    }
    return text[start..];
}

/// The last character of a text, whatever its length in bytes.
fn withoutLastCharacter(text: []const u8) usize {
    if (text.len == 0) return 0;
    var end = text.len - 1;
    while (end > 0 and text[end] & 0xC0 == 0x80) end -= 1;
    return end;
}

fn drawText(canvas: *kit.Canvas, font: anytype, x: i32, y: i32, text: []const u8, color: kit.Color) void {
    var buffer: [frame.max_text]u8 = undefined;
    font.draw(canvas, x, y, visible(text, &buffer), color);
}

fn formatTenths(buffer: []u8, value: u64, unit: []const u8) []const u8 {
    return std.fmt.bufPrint(buffer, "{d}.{d} {s}", .{ value / 10, value % 10, unit }) catch "";
}

/// The states of the design sketches, for showExample.
pub const Example = enum { chat, talking, incoming };

var example_air: sim.Air = .{};
var example_radio: sim.Sim = undefined;

pub const Messages = struct {
    link: ?links.Link = null,
    /// The simulated peer, which needs the time as much as the app.
    peer: ?*Peer = null,
    view: View = .chat,
    history: [max_messages]Message = undefined,
    /// Messages ever added. The last max_messages are kept.
    total: usize = 0,
    /// Texts received, for the tests: each must appear once.
    received_total: usize = 0,
    draft: [frame.max_text]u8 = undefined,
    draft_len: usize = 0,
    /// Lines scrolled up from the newest.
    scroll: usize = 0,
    now_ms: u64 = 0,
    banner: ?Banner = null,
    notice: ?Notice = null,
    talk: ?Talk = null,
    session: u8 = 0,
    peer_talking_until_ms: u64 = 0,

    fn oldest(self: *const Messages) usize {
        return self.total -| max_messages;
    }

    pub fn message(self: *const Messages, index: usize) *const Message {
        return &self.history[index % max_messages];
    }

    pub fn draftText(self: *const Messages) []const u8 {
        return self.draft[0..self.draft_len];
    }

    fn add(self: *Messages, added: Message) usize {
        self.history[self.total % max_messages] = added;
        self.total += 1;
        return self.total - 1;
    }

    fn say(self: *Messages, comptime format: []const u8, arguments: anytype) void {
        var notice: Notice = .{ .bytes = undefined, .len = 0, .left_ms = notice_ms };
        notice.len = (std.fmt.bufPrint(&notice.bytes, format, arguments) catch return).len;
        self.notice = notice;
    }

    fn sayAirtimeSpent(self: *Messages, link: *const links.Link, cost_us: u64) void {
        const minutes = (link.budget.waitMs(self.now_ms, cost_us) + 59_999) / 60_000;
        self.say("Airtime spent: wait {d} min", .{minutes});
    }

    fn mine(self: *Messages, sequence: u16) ?*Message {
        var index = self.total;
        while (index > self.oldest()) {
            index -= 1;
            const found = &self.history[index % max_messages];
            if (found.mine and found.sequence == sequence) return found;
        }
        return null;
    }

    fn insert(self: *Messages, character: u8) void {
        if (self.draft_len == frame.max_text) return self.say("A text holds {d} bytes", .{frame.max_text});
        self.draft[self.draft_len] = character;
        self.draft_len += 1;
    }

    fn sendDraft(self: *Messages) void {
        if (self.draft_len == 0) return;
        const link = if (self.link) |*link| link else return self.say("No radio: plug in the LoRa cap", .{});
        const sequence = link.sendText(self.draftText(), self.now_ms) catch |err| return switch (err) {
            error.AirtimeSpent => self.sayAirtimeSpent(link, link.textAirtimeUs(self.draft_len)),
            error.Full => self.say("Wait: earlier texts are on their way", .{}),
            error.Empty, error.TooLong, error.NotUtf8 => self.say("This text can't be sent", .{}),
        };
        var sent: Message = .{ .mine = true, .sender = link.id, .sequence = sequence, .status = .waiting, .bytes = undefined, .len = self.draft_len };
        @memcpy(sent.bytes[0..self.draft_len], self.draftText());
        _ = self.add(sent);
        self.draft_len = 0;
        self.scroll = 0;
    }

    fn startTalking(self: *Messages) void {
        if (self.talk != null) return; // a repeated key while held
        const link = if (self.link) |*link| link else return self.say("No radio: plug in the LoRa cap", .{});
        if (self.now_ms < self.peer_talking_until_ms) return self.say("Peer has the channel", .{});
        if (!link.budget.allows(self.now_ms, link.voiceAirtimeUs())) return self.sayAirtimeSpent(link, link.voiceAirtimeUs());
        self.session +%= 1;
        self.talk = .{ .session = self.session };
        self.notice = null;
    }

    /// Ends the turn on release, at the time limit, or when Radio loses focus.
    fn stopTalking(self: *Messages) void {
        const talk = self.talk orelse return;
        self.talk = null;
        if (self.link) |*link| link.sendVoice(talk.session, true, self.now_ms) catch {};
    }

    fn talkFor(self: *Messages, elapsed_ms: u32) void {
        const talk = &(self.talk orelse return);
        const link = &(self.link orelse return);
        talk.elapsed_ms += elapsed_ms;
        while (talk.next_frame_ms <= talk.elapsed_ms and talk.elapsed_ms < talk_limit_ms) : (talk.next_frame_ms += voice_frame_ms) {
            // Speech that can't go now is lost: sending it late would only add delay.
            link.sendVoice(talk.session, false, self.now_ms) catch |err| switch (err) {
                error.Busy => {},
                error.AirtimeSpent => {
                    self.stopTalking();
                    return self.sayAirtimeSpent(link, link.voiceAirtimeUs());
                },
                error.RegionNotVerified => {
                    self.stopTalking();
                    return self.say("Sending waits for a verified region", .{});
                },
            };
        }
        if (talk.elapsed_ms >= talk_limit_ms) {
            self.stopTalking();
            self.say("Talk limit: {d} s per turn", .{talk_limit_ms / 1000});
        }
    }

    fn apply(self: *Messages, event: links.Event) void {
        switch (event) {
            .received => |received| {
                const index = self.add(.{ .mine = false, .sender = received.sender, .sequence = received.sequence, .status = .received, .bytes = received.bytes, .len = received.len });
                self.received_total += 1;
                // A newer text replaces the banner and restarts its timer.
                if (self.view == .radio) self.banner = .{ .message = index, .left_ms = banner_ms };
            },
            .sent => |sequence| if (self.mine(sequence)) |found| {
                if (found.status == .waiting) found.status = .sent;
            },
            .delivered => |sequence| if (self.mine(sequence)) |found| {
                found.status = .delivered;
            },
            .failed => |failed| if (self.mine(failed.sequence)) |found| {
                if (found.status != .delivered) found.status = .failed;
                switch (failed.failure) {
                    .no_ack => {},
                    .airtime => self.say("Airtime spent: a text failed", .{}),
                    .region => self.say("Sending waits for a verified region", .{}),
                }
            },
            .voice => |voice| self.peer_talking_until_ms = if (voice.last) 0 else self.now_ms + listen_timeout_ms,
        }
    }

    fn switchView(self: *Messages, view: View) void {
        self.stopTalking();
        self.view = view;
        self.banner = null;
        self.notice = null;
    }

    fn totalLines(self: *const Messages) usize {
        var count: usize = 0;
        for (self.oldest()..self.total) |index| count += lineCount(self.message(index).text());
        return count;
    }

    pub fn handleKey(self: *Messages, event: kit.KeyEvent) kit.Action {
        if (!event.down) {
            if (event.is(.space)) self.stopTalking();
            return .none;
        }
        if (event.is(.tab)) {
            self.switchView(if (self.view == .chat) .radio else .chat);
            return .none;
        }
        // Ctrl and Alt are for shortcuts, such as Ctrl+Space for the input language.
        if (event.ctrl or event.alt) return .none;
        switch (self.view) {
            .chat => switch (event.key) {
                .character => |character| self.insert(character),
                .named => |named| switch (named) {
                    .esc => return .quit,
                    .enter => self.sendDraft(),
                    .space => self.insert(' '),
                    .backspace => self.draft_len = withoutLastCharacter(self.draftText()),
                    .up => self.scroll = @min(self.scroll + 1, self.totalLines() -| message_lines),
                    .down => self.scroll -|= 1,
                    else => {},
                },
            },
            .radio => if (event.is(.esc)) self.switchView(.chat) else if (event.is(.space)) self.startTalking(),
        }
        return .none;
    }

    pub fn tickInterval(self: *const Messages) ?u32 {
        if (self.talk != null) return 20;
        if (self.link != null) return 50;
        if (self.banner != null or self.notice != null) return 100;
        return null;
    }

    pub fn tick(self: *Messages, elapsed_ms: u32) void {
        self.now_ms += elapsed_ms;
        if (self.peer) |peer| peer.tick(self.now_ms);
        if (self.link) |*link| {
            link.update(self.now_ms);
            while (link.nextEvent()) |event| self.apply(event);
        }
        self.talkFor(elapsed_ms);
        if (self.banner) |*banner| {
            banner.left_ms -|= elapsed_ms;
            if (banner.left_ms == 0) self.banner = null;
        }
        if (self.notice) |*notice| {
            notice.left_ms -|= elapsed_ms;
            if (notice.left_ms == 0) self.notice = null;
        }
    }

    fn renderLine(self: *const Messages, canvas: *kit.Canvas, theme: *const kit.Theme, index: usize, start: usize, end: usize, row: usize) void {
        const shown = self.message(index);
        const y = line_top + @as(i32, @intCast(row)) * line_pitch;
        if (start == 0) kit.mono.draw(canvas, 8, y, if (shown.mine) "You" else "Peer", theme.text);
        drawText(canvas, kit.mono, text_left, y, shown.text()[start..end], theme.name);
        if (!shown.mine or end < shown.len) return;
        const mark: []const u8 = switch (shown.status) {
            .waiting => "wait",
            .sent => "..",
            .delivered => "ok",
            .failed => "fail",
            .received => "",
        };
        kit.small.drawRightAligned(canvas, 314, y + 1, mark, if (shown.status == .failed) theme.highlight else theme.text);
    }

    fn renderChat(self: *const Messages, canvas: *kit.Canvas, theme: *const kit.Theme) void {
        if (self.total == 0) {
            if (self.link == null) {
                kit.mono.draw(canvas, 8, line_top, "No radio.", theme.name);
                kit.mono.draw(canvas, 8, line_top + line_pitch, "Plug in the LoRa cap, or set", theme.text);
                kit.mono.draw(canvas, 8, line_top + 2 * line_pitch, "QUBIX_LORA_SIM=peer to try it.", theme.text);
            } else kit.mono.draw(canvas, 8, line_top, "No texts yet.", theme.text);
        }
        // Lines from the newest up, skipping those scrolled past. A short conversation starts
        // at the top.
        var skip = self.scroll;
        var row: usize = @min(message_lines, self.totalLines() -| self.scroll);
        var index = self.total;
        while (index > self.oldest() and row > 0) {
            index -= 1;
            const text = self.message(index).text();
            var ends: [frame.max_text + 1]usize = undefined;
            var count: usize = 0;
            var start: usize = 0;
            while (true) {
                const end = lineEnd(text, start, text_columns);
                ends[count] = end;
                count += 1;
                start = nextLine(text, end);
                if (start >= text.len) break;
            }
            var line = count;
            while (line > 0 and row > 0) {
                line -= 1;
                if (skip > 0) {
                    skip -= 1;
                    continue;
                }
                row -= 1;
                const line_start = if (line == 0) 0 else nextLine(text, ends[line - 1]);
                self.renderLine(canvas, theme, index, line_start, ends[line], row);
            }
        }

        if (self.notice) |notice| {
            kit.mono.draw(canvas, 8, label_top, notice.bytes[0..notice.len], theme.highlight);
        } else kit.mono.draw(canvas, 8, label_top, if (self.scroll > 0) "Older texts" else "Text entry", theme.highlight);
        var size: [16]u8 = undefined;
        kit.mono.drawRightAligned(canvas, 312, label_top, std.fmt.bufPrint(&size, "{d} B", .{self.draft_len}) catch "", theme.text);
        var shown: [frame.max_text]u8 = undefined;
        kit.widgets.drawTextField(canvas, theme, field, ">", visible(tail(self.draftText(), field_columns), &shown));
    }

    fn renderStatus(self: *const Messages, canvas: *kit.Canvas, theme: *const kit.Theme) void {
        canvas.fill(status_box, theme.tile);
        canvas.strokeCorners(status_box, 4, theme.main);
        var buffer: [48]u8 = undefined;
        const top = status_box.y + 8;
        const link = if (self.link) |*link| link else null;
        // The share of the bar that is lit, in thirtieths.
        var lit: usize = 0;
        if (self.talk) |talk| {
            const left = talk_limit_ms -| talk.elapsed_ms;
            const text = std.fmt.bufPrint(&buffer, "Talking / {d}.{d} s left", .{ left / 1000, left / 100 % 10 }) catch "";
            kit.mono.draw(canvas, 12, top, text, theme.highlight);
            lit = (left * 30 + talk_limit_ms - 1) / talk_limit_ms;
        } else if (self.notice) |notice| {
            kit.mono.draw(canvas, 12, top, notice.bytes[0..notice.len], theme.highlight);
        } else if (link == null) {
            kit.mono.draw(canvas, 12, top, "No radio", theme.name);
        } else if (self.now_ms < self.peer_talking_until_ms) {
            kit.mono.draw(canvas, 12, top, "Listening / Peer", theme.highlight);
        } else if (link.?.radio.channelBusy(self.now_ms)) {
            kit.mono.draw(canvas, 12, top, "Channel busy", theme.name);
        } else kit.mono.draw(canvas, 12, top, "Ready", theme.name);
        if (self.talk != null) kit.small.drawRightAligned(canvas, status_box.x + status_box.w - 8, top + 1, "audio planned", theme.text);
        for (0..30) |segment| {
            const x = status_box.x + 6 + @as(i32, @intCast(segment)) * 10;
            const bottom = status_box.y + status_box.h - 8;
            if (segment < lit) {
                canvas.fill(.{ .x = x, .y = bottom - 12, .w = 7, .h = 12 }, theme.highlight);
            } else canvas.fill(.{ .x = x, .y = bottom - 3, .w = 7, .h = 3 }, theme.main);
        }
    }

    fn renderBanner(self: *const Messages, canvas: *kit.Canvas, theme: *const kit.Theme, banner: Banner) void {
        if (banner.message < self.oldest()) return;
        const shown = self.message(banner.message);
        canvas.fill(banner_box, theme.tile);
        canvas.strokeCorners(banner_box, 4, theme.main);
        kit.mono.draw(canvas, 12, banner_box.y + 7, "New text / Peer", theme.highlight);
        kit.mono.drawRightAligned(canvas, banner_box.x + banner_box.w - 8, banner_box.y + 7, "Tab: Chat", theme.text);
        const text = shown.text();
        const end = lineEnd(text, 0, 35);
        drawText(canvas, kit.mono, 12, banner_box.y + 25, text[0..end], theme.name);
        if (end < text.len) kit.mono.draw(canvas, 12 + @as(i32, @intCast(columns(text[0..end]))) * kit.mono.advance, banner_box.y + 25, "~", theme.name);
        const width = @divTrunc(@as(i32, @intCast(banner.left_ms)) * (banner_box.w - 2), banner_ms);
        canvas.fill(.{ .x = banner_box.x + 1, .y = banner_box.y + banner_box.h - 3, .w = width, .h = 2 }, theme.highlight);
    }

    fn renderRadio(self: *const Messages, canvas: *kit.Canvas, theme: *const kit.Theme) void {
        self.renderStatus(canvas, theme);
        var buffers: [4][32]u8 = undefined;
        const settings: airtime.Settings = if (self.link) |link| link.settings else .{};
        const voice_us = settings.timeOnAirUs(frame.voice_size);
        const voice = std.fmt.bufPrint(&buffers[0], "{d}.{d} ms / {d} ms", .{ voice_us / 1000, voice_us / 100 % 10, voice_frame_ms }) catch "";
        const budget: []const u8 = if (self.link) |*link| text: {
            const left = link.budget.remaining(self.now_ms);
            if (left < voice_us) break :text "spent";
            break :text formatTenths(&buffers[1], left / 100_000, "s left");
        } else "--";
        const talk_limit = std.fmt.bufPrint(&buffers[2], "{d} s per turn", .{talk_limit_ms / 1000}) catch "";
        const rows = [_][2][]const u8{
            .{ "Voice", voice },
            .{ "Airtime", budget },
            .{ "Talk limit", talk_limit },
            .{ "Messages", if (self.draft_len > 0) "draft saved" else "no draft" },
        };
        for (rows, 0..) |row, index| {
            const y = 85 + @as(i32, @intCast(index)) * 17;
            kit.mono.draw(canvas, 10, y, row[0], theme.text);
            const color = if (index == 3 and self.draft_len > 0) theme.highlight else theme.name;
            kit.mono.drawRightAligned(canvas, 312, y, row[1], color);
        }
        if (self.banner) |banner| self.renderBanner(canvas, theme, banner);
    }

    pub fn render(self: *const Messages, canvas: *kit.Canvas, context: kit.Context) void {
        const theme = context.theme;
        canvas.clear(theme.background);
        kit.wallpaper.drawDots(canvas, theme);
        switch (self.view) {
            .chat => self.renderChat(canvas, theme),
            .radio => self.renderRadio(canvas, theme),
        }
        kit.widgets.drawTitleBar(canvas, theme, if (self.view == .chat) "messages / chat" else "messages / radio", context.status);
        const hints: []const kit.widgets.Hint = switch (self.view) {
            .chat => &.{ .{ .key = "ent", .action = "send" }, .{ .key = "tab", .action = "radio" }, .{ .key = "esc", .action = "back" } },
            .radio => &.{ .{ .key = "tab", .action = "chat" }, .{ .key = "spc", .action = if (self.talk != null) "release" else "hold to talk" } },
        };
        kit.widgets.drawHintBar(canvas, theme, hints, null);
    }

    /// Puts the app in the state of a design sketch, for the pictures of the documents. The
    /// radio is simulated and hears nothing.
    pub fn showExample(self: *Messages, example: Example) void {
        example_air = .{};
        example_radio = .init(.{ .memory = .{ .air = &example_air, .side = 0 } }, .{}, .{}, 1);
        self.* = .{ .link = .init(.{ .simulated = &example_radio }, 0xA11C, .{}, .eu868, 1), .now_ms = 60_000 };
        for ([_][]const u8{ "Are you there?", "Waiting at the gate.", "Bring the spare battery." }, 1..) |text, sequence| {
            var received: Message = .{ .mine = false, .sender = 0x5A44, .sequence = @intCast(sequence), .status = .received, .bytes = undefined, .len = text.len };
            @memcpy(received.bytes[0..text.len], text);
            _ = self.add(received);
        }
        @memcpy(self.draft[0..6], "Got it");
        self.draft_len = 6;
        switch (example) {
            .chat => {},
            .talking => {
                self.view = .radio;
                self.talk = .{ .session = 1, .elapsed_ms = 2000, .next_frame_ms = 2080 };
            },
            .incoming => {
                self.view = .radio;
                self.banner = .{ .message = self.total - 1, .left_ms = 3500 };
            },
        }
    }
};

var test_canvas: kit.Canvas = .{};
var test_apps: [2]Messages = .{ .{}, .{} };
var test_air: sim.Air = .{};
var test_radios: [2]sim.Sim = undefined;
var test_peer: Peer = undefined;

fn press(app: *Messages, key: @FieldType(kit.KeyEvent, "key")) kit.Action {
    return app.handleKey(.{ .key = key, .down = true });
}

fn release(app: *Messages, key: @FieldType(kit.KeyEvent, "key")) void {
    _ = app.handleKey(.{ .key = key, .down = false });
}

fn typeText(app: *Messages, text: []const u8) void {
    for (text) |character| _ = press(app, if (character == ' ') .{ .named = .space } else .{ .character = character });
}

fn renderBoth(app: *const Messages) void {
    for ([_]kit.BuiltInTheme{ .default, .orange }) |name| {
        const theme = name.load();
        app.render(&test_canvas, .{ .theme = &theme, .status = .{} });
    }
}

/// Two copies of the app that hear each other.
fn setUpPair(faults: sim.Faults, seed: u64) void {
    test_air = .{};
    test_radios = sim.pair(&test_air, .{}, faults, seed);
    test_apps = .{
        .{ .link = .init(.{ .simulated = &test_radios[0] }, 0xA11C, .{}, .eu868, seed) },
        .{ .link = .init(.{ .simulated = &test_radios[1] }, 0x5A44, .{}, .eu868, seed + 1) },
    };
}

fn runPair(ms: u32) void {
    var elapsed: u32 = 0;
    while (elapsed < ms) : (elapsed += 20) for (&test_apps) |*app| app.tick(20);
}

fn expectEachOnce(app: *const Messages) !void {
    for (app.oldest()..app.total) |first| {
        const a = app.message(first);
        if (a.mine) continue;
        for (first + 1..app.total) |second| {
            const b = app.message(second);
            try std.testing.expect(b.mine or a.sender != b.sender or a.sequence != b.sequence);
        }
    }
}

test "every example renders in both themes" {
    for (std.enums.values(Example)) |example| {
        test_apps[0].showExample(example);
        renderBoth(&test_apps[0]);
        test_apps[0].tick(100);
        renderBoth(&test_apps[0]);
    }
    test_apps[0] = .{};
    renderBoth(&test_apps[0]);
    test_apps[0].view = .radio;
    renderBoth(&test_apps[0]);
}

test "Tab keeps the draft, and Esc leads out" {
    test_apps[0] = .{};
    const app = &test_apps[0];
    typeText(app, "Got it");
    try std.testing.expectEqual(kit.Action.none, press(app, .{ .named = .tab }));
    try std.testing.expectEqual(View.radio, app.view);
    // Letters and Enter don't touch the draft in Radio.
    typeText(app, "xyz");
    _ = press(app, .{ .named = .enter });
    _ = press(app, .{ .named = .tab });
    try std.testing.expectEqualStrings("Got it", app.draftText());
    _ = press(app, .{ .named = .backspace });
    try std.testing.expectEqualStrings("Got i", app.draftText());
    _ = press(app, .{ .named = .tab });
    try std.testing.expectEqual(kit.Action.none, press(app, .{ .named = .esc }));
    try std.testing.expectEqual(View.chat, app.view);
    try std.testing.expectEqual(kit.Action.quit, press(app, .{ .named = .esc }));
    // Without a radio the draft stays and a notice says why.
    _ = press(app, .{ .named = .enter });
    try std.testing.expectEqualStrings("Got i", app.draftText());
    try std.testing.expect(app.notice != null);
}

test "a draft holds 120 bytes" {
    test_apps[0] = .{};
    const app = &test_apps[0];
    for (0..130) |_| _ = press(app, .{ .character = 'x' });
    try std.testing.expectEqual(frame.max_text, app.draft_len);
    try std.testing.expect(app.notice != null);
}

test "two copies exchange texts through a lossy, late link, each text once" {
    setUpPair(.{ .loss_percent = 20, .late_ms = 300, .busy_percent = 5 }, 0x7e57);
    const lines = [_][]const u8{ "Are you there?", "Waiting at the gate.", "Bring the spare battery.", "Got it", "On my way", "Meet at the north gate after the rain stops" };
    for (lines, 0..) |line, index| {
        typeText(&test_apps[index % 2], line);
        _ = press(&test_apps[index % 2], .{ .named = .enter });
        runPair(700);
    }
    runPair(20_000);
    for (&test_apps, 0..) |*app, side| {
        try expectEachOnce(app);
        const other = &test_apps[1 - side];
        for (app.oldest()..app.total) |index| {
            const sent = app.message(index);
            if (!sent.mine) continue;
            // Nothing is left waiting, and what is delivered arrived.
            try std.testing.expect(sent.status == .delivered or sent.status == .failed);
            if (sent.status != .delivered) continue;
            const arrived = for (other.oldest()..other.total) |at| {
                const copy = other.message(at);
                if (!copy.mine and copy.sequence == sent.sequence) break std.mem.eql(u8, copy.text(), sent.text());
            } else false;
            try std.testing.expect(arrived);
        }
    }
    // With this seed every text gets through, some after retries.
    try std.testing.expectEqual(3, test_apps[0].received_total);
    try std.testing.expectEqual(3, test_apps[1].received_total);
    renderBoth(&test_apps[0]);
}

test "two texts in Radio: the newer banner expires without stopping talk, and both stay in Chat" {
    setUpPair(.{}, 0xba22);
    const app = &test_apps[0];
    const other = &test_apps[1];
    _ = press(app, .{ .named = .tab });
    typeText(other, "Are you there?");
    _ = press(other, .{ .named = .enter });
    runPair(400);
    try std.testing.expectEqual(0, app.banner.?.message);
    typeText(other, "Bring the spare battery.");
    _ = press(other, .{ .named = .enter });
    runPair(400);
    try std.testing.expectEqual(1, app.banner.?.message);
    // Talk while the banner shows. It never takes the keys or ends the turn.
    _ = press(app, .{ .named = .space });
    try std.testing.expect(app.talk != null);
    runPair(banner_ms);
    try std.testing.expect(app.banner == null);
    try std.testing.expect(app.talk != null);
    try std.testing.expect(other.now_ms < other.peer_talking_until_ms);
    release(app, .{ .named = .space });
    try std.testing.expect(app.talk == null);
    runPair(100);
    try std.testing.expect(other.now_ms >= other.peer_talking_until_ms);
    try std.testing.expectEqual(2, app.received_total);
    // The other side can't talk over a peer.
    _ = press(other, .{ .named = .tab });
    _ = press(app, .{ .named = .space });
    runPair(100);
    _ = press(other, .{ .named = .space });
    try std.testing.expect(other.talk == null);
    try std.testing.expect(other.notice != null);
}

test "a turn ends at the talk limit" {
    setUpPair(.{}, 0x7a1c);
    const app = &test_apps[0];
    _ = press(app, .{ .named = .tab });
    _ = press(app, .{ .named = .space });
    runPair(talk_limit_ms + 100);
    try std.testing.expect(app.talk == null);
    // About one frame every 160 ms, each 38.5 ms on air.
    const used = app.link.?.budget.used(app.now_ms);
    try std.testing.expect(used > 35 * 38_000 and used < 40 * 39_000);
}

test "a spent budget refuses a text and keeps the draft" {
    setUpPair(.{}, 0xb0d6);
    const app = &test_apps[0];
    const link = &app.link.?;
    link.budget.spend(app.now_ms, link.budget.limit_us - 1000);
    typeText(app, "Got it");
    _ = press(app, .{ .named = .enter });
    try std.testing.expectEqualStrings("Got it", app.draftText());
    try std.testing.expectEqualStrings("Airtime spent: wait 60 min", app.notice.?.bytes[0..app.notice.?.len]);
    _ = press(app, .{ .named = .tab });
    _ = press(app, .{ .named = .space });
    try std.testing.expect(app.talk == null);
    renderBoth(app);
}

fn rule(kept: bool, comptime name: []const u8, step: usize) !void {
    if (kept) return;
    std.debug.print("broken after key {d}: {s}\n", .{ step, name });
    return error.RuleBroken;
}

test "random keys keep every rule while the peer texts and talks" {
    test_air = .{};
    test_radios[0] = .init(.{ .memory = .{ .air = &test_air, .side = 0 } }, .{}, .{ .loss_percent = 15, .late_ms = 400, .busy_percent = 10 }, 0xfee1);
    test_peer.init(&test_air, 0x5A44, .{}, .eu868, .{ .loss_percent = 15, .late_ms = 400, .busy_percent = 10 }, 0xfee2);
    test_apps[0] = .{ .link = .init(.{ .simulated = &test_radios[0] }, 0xA11C, .{}, .eu868, 0xfee3), .peer = &test_peer };
    const app = &test_apps[0];
    var prng: std.Random.DefaultPrng = .init(0x4e55);
    const random = prng.random();
    const named = [_]kit.NamedKey{ .enter, .tab, .space, .backspace, .up, .down, .esc, .left, .right, .delete };
    for (0..4000) |step| {
        const before = app.draftText().len;
        var saved: [frame.max_text]u8 = undefined;
        @memcpy(saved[0..before], app.draftText());
        const view = app.view;
        const choice = random.uintLessThan(u8, 10);
        var key: @FieldType(kit.KeyEvent, "key") = undefined;
        if (choice < 6) {
            key = .{ .character = "abcdefghijklmnopqrstuvwxyz0123456789.,!?"[random.uintLessThan(usize, 40)] };
        } else key = .{ .named = named[random.uintLessThan(usize, named.len)] };
        const down = random.uintLessThan(u8, 5) != 0;
        const action = app.handleKey(.{ .key = key, .down = down, .ctrl = random.uintLessThan(u8, 30) == 0 });
        if (random.boolean()) app.tick(random.uintLessThan(u32, 400));

        // Tab keeps the draft. Esc quits from Chat, and goes from Radio to Chat.
        if (down and key == .named and key.named == .tab) try rule(std.mem.eql(u8, saved[0..before], app.draftText()), "Tab keeps the draft", step);
        if (action == .quit) try rule(view == .chat and key == .named and key.named == .esc, "only Esc in Chat quits", step);
        if (down and view == .radio and key == .named and key.named == .esc) try rule(app.view == .chat, "Esc in Radio opens Chat", step);
        // Radio never changes the draft.
        if (view == .radio) try rule(std.mem.eql(u8, saved[0..before], app.draftText()), "Radio leaves the draft alone", step);
        try rule(app.draft_len <= frame.max_text, "the draft fits a text", step);
        // The budget never goes below zero.
        const link = &app.link.?;
        try rule(link.budget.used(app.now_ms) <= link.budget.limit_us, "the budget stays above zero", step);
        // Each text that the peer knows arrived appears once.
        try rule(app.received_total >= test_peer.delivered, "texts the peer saw delivered arrived", step);
        try rule(app.received_total <= test_peer.sent, "no text arrives twice", step);
        try expectEachOnce(app);
        if (step % 50 == 0) renderBoth(app);
    }
    try std.testing.expect(test_peer.sent > 10);
    try std.testing.expect(app.received_total > 5);
    // Esc leads out from anywhere in at most two presses.
    if (press(app, .{ .named = .esc }) != .quit) try std.testing.expectEqual(kit.Action.quit, press(app, .{ .named = .esc }));
}

test "lines break at spaces, and long words where they must" {
    try std.testing.expectEqual(24, lineEnd("Bring the spare battery.", 0, 28));
    const text = "Meet at the north gate after the rain stops";
    const end = lineEnd(text, 0, 28);
    try std.testing.expectEqualStrings("Meet at the north gate after", text[0..end]);
    try std.testing.expectEqualStrings("the rain stops", text[nextLine(text, end)..]);
    try std.testing.expectEqual(2, lineCount(text));
    const word: [40]u8 = @splat('x');
    try std.testing.expectEqual(28, lineEnd(&word, 0, 28));
    try std.testing.expectEqual(2, lineCount(&word));
    // Characters, not bytes: each of these is three bytes.
    try std.testing.expectEqual(6, lineEnd("\u{4f60}\u{597d}", 0, 28));
    try std.testing.expectEqual(3, lineEnd("\u{4f60}\u{597d}", 0, 1));
}

test "the screen shows ASCII, and a question mark for what the font lacks" {
    var buffer: [16]u8 = undefined;
    try std.testing.expectEqualStrings("A??B", visible("A\u{4f60}\u{597d}B", &buffer));
    try std.testing.expectEqualStrings("\u{597d}B", tail("A\u{4f60}\u{597d}B", 2));
    try std.testing.expectEqual(4, withoutLastCharacter("A\u{4f60}B"));
    try std.testing.expectEqual(1, withoutLastCharacter("A\u{4f60}"));
}
