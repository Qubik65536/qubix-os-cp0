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

/// The notices. Each must fit beside the byte count of a full draft.
const no_radio = "No radio: needs the LoRa cap";
const not_verified = "Not sent: region unverified";
const outbox_full = "Wait: 8 texts on their way";
const airtime_failed = "Airtime spent: a text failed";

/// The example of the system's tour that this app reports done; see kit/example.zig.
const example_name = "messages-radio";

const Talk = struct { session: u8, elapsed_ms: u32 = 0, next_frame_ms: u32 = 0 };
const Banner = struct { message: usize, left_ms: u32 };
const Notice = struct { bytes: [48]u8, len: usize, left_ms: u32 };

/// Chat shows five lines of messages above the label and the field.
const message_lines = 5;
/// Cells of a message line: the width left by the sender and the delivery mark.
const text_columns = 28;

/// Whether a voice frame takes less time on air than the speech it carries. If not, live
/// speech can't keep up on these settings, and only text works.
fn voiceFits(link: *const links.Link) bool {
    return link.voiceAirtimeUs() < voice_frame_ms * 1000;
}

/// Where the line that starts at `start` ends: after at most `width` cells, at the last space
/// if the text goes on. A Chinese character takes two cells.
pub fn lineEnd(text: []const u8, start: usize, width: usize) usize {
    var at = start;
    var used: usize = 0;
    var last_space: ?usize = null;
    while (at < text.len) {
        const decoded = kit.utf8.decode(text, at);
        const cells = kit.cellsOf(decoded.code);
        if (used + cells > width) break;
        used += cells;
        if (text[at] == ' ') last_space = at;
        at += decoded.length;
    }
    if (at >= text.len) return text.len;
    if (text[at] == ' ') return at;
    if (last_space) |space| if (space > start) return space;
    // A line always takes a character, so a narrow width can't stop the text.
    return if (at == start) kit.utf8.next(text, start) else at;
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

fn formatTenths(buffer: []u8, value: u64, unit: []const u8) []const u8 {
    return std.fmt.bufPrint(buffer, "{d}.{d} {s}", .{ value / 10, value % 10, unit }) catch "";
}

/// The bar of the talk time left, in thirtieths: lit segments tall, the rest low.
const TalkBar = struct { lit: usize };

fn drawTalkBar(bar: TalkBar, canvas: *kit.Canvas, rect: kit.Rect, theme: *const kit.Theme) void {
    // Segments 3 pixels apart, the row of them in the middle of the rect.
    const pitch = @divTrunc(rect.w + 3, 30);
    const left = rect.x + @divTrunc(rect.w + 3 - 30 * pitch, 2);
    for (0..30) |segment| {
        const x = left + @as(i32, @intCast(segment)) * pitch;
        const bottom = rect.y + rect.h;
        if (segment < bar.lit) {
            canvas.fill(.{ .x = x, .y = rect.y, .w = pitch - 3, .h = rect.h }, theme.highlight);
        } else canvas.fill(.{ .x = x, .y = bottom - 3, .w = pitch - 3, .h = 3 }, theme.main);
    }
}

/// How long the banner of an incoming text still shows.
const TimeLeft = struct { left_ms: u32 };

fn drawTimeLeft(time: TimeLeft, canvas: *kit.Canvas, rect: kit.Rect, theme: *const kit.Theme) void {
    canvas.fill(.{ .x = rect.x, .y = rect.y, .w = @divTrunc(@as(i32, @intCast(time.left_ms)) * rect.w, banner_ms), .h = rect.h }, theme.highlight);
}

/// The states of the design sketches, for showExample.
pub const Example = enum { chat, talking, incoming };

var example_air: sim.Air = .{};
var example_radio: sim.Sim = undefined;

pub const Messages = struct {
    link: ?links.Link = null,
    /// Why there is no radio, for the screen, when more is known than that.
    problem: ?[]const u8 = null,
    /// The simulated peer, which needs the time as much as the app.
    peer: ?*Peer = null,
    current: View = .chat,
    history: [max_messages]Message = undefined,
    /// Messages ever added. The last max_messages are kept.
    total: usize = 0,
    /// Texts received, for the tests: each must appear once.
    received_total: usize = 0,
    /// The draft, in English or Pinyin. Its limit is the bytes a text frame holds.
    draft: kit.TextField = .init(frame.max_text),
    /// Lines scrolled up from the newest.
    scroll: usize = 0,
    now_ms: u64 = 0,
    banner: ?Banner = null,
    notice: ?Notice = null,
    talk: ?Talk = null,
    session: u8 = 0,
    peer_talking_until_ms: u64 = 0,
    /// Speech went out since the app opened.
    has_talked: bool = false,
    /// The result of the tour's example was seen, for the tests.
    example_reached: bool = false,

    fn oldest(self: *const Messages) usize {
        return self.total -| max_messages;
    }

    pub fn message(self: *const Messages, index: usize) *const Message {
        return &self.history[index % max_messages];
    }

    pub fn draftText(self: *const Messages) []const u8 {
        return self.draft.text();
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

    /// Gives a key to the draft. A character or a chosen word that doesn't fit says why.
    fn edit(self: *Messages, event: kit.KeyEvent) kit.TextField.Outcome {
        const before = self.draft.text().len;
        const was_composing = self.draft.isComposing();
        const spelling = self.draft.input.spelling().len;
        const outcome = self.draft.handleKey(event);
        if (outcome != .used or !event.down or event.ctrl or event.alt or self.draft.text().len != before) return outcome;
        const inserts = event.key == .character or event.is(.space);
        const chose = event.is(.space) or (event.key == .character and event.key.character >= '1' and event.key.character <= '6');
        const refused = if (was_composing) chose and self.draft.input.spelling().len == spelling else inserts and !self.draft.isComposing();
        if (refused) self.say("A text holds {d} bytes", .{frame.max_text});
        return outcome;
    }

    fn sendDraft(self: *Messages) void {
        const draft = self.draftText();
        if (draft.len == 0) return;
        const link = if (self.link) |*link| link else return self.say(no_radio, .{});
        const sequence = link.sendText(draft, self.now_ms) catch |err| return switch (err) {
            error.AirtimeSpent => self.sayAirtimeSpent(link, link.textAirtimeUs(draft.len)),
            error.PacketTooLong => {
                var buffer: [24]u8 = undefined;
                self.say("Too long at {s}", .{link.settings.describe(&buffer)});
            },
            error.Full => self.say(outbox_full, .{}),
            error.Empty, error.TooLong, error.NotUtf8 => self.say("This text can't be sent", .{}),
        };
        var sent: Message = .{ .mine = true, .sender = link.id, .sequence = sequence, .status = .waiting, .bytes = undefined, .len = draft.len };
        @memcpy(sent.bytes[0..draft.len], draft);
        _ = self.add(sent);
        self.draft.setText("");
        self.scroll = 0;
    }

    fn startTalking(self: *Messages) void {
        if (self.talk != null) return;
        const link = if (self.link) |*link| link else return self.say(no_radio, .{});
        if (!voiceFits(link)) {
            var buffer: [24]u8 = undefined;
            return self.say("{s} is too slow for voice", .{link.settings.describe(&buffer)});
        }
        if (self.now_ms < self.peer_talking_until_ms) return self.say("Peer has the channel", .{});
        if (!link.budget.allows(self.now_ms, link.voiceAirtimeUs())) return self.sayAirtimeSpent(link, link.voiceAirtimeUs());
        self.session +%= 1;
        self.talk = .{ .session = self.session };
        self.notice = null;
    }

    /// Ends the turn on release, at the time limit, or when Radio or the app loses focus.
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
            if (link.sendVoice(talk.session, false, self.now_ms)) {
                self.has_talked = true;
            } else |err| switch (err) {
                // Voice is offered only on settings where a frame takes less than 160 ms.
                error.Busy, error.PacketTooLong => {},
                error.AirtimeSpent => {
                    self.stopTalking();
                    return self.sayAirtimeSpent(link, link.voiceAirtimeUs());
                },
                error.RegionNotVerified => {
                    self.stopTalking();
                    return self.say(not_verified, .{});
                },
            }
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
                // Someone reading older texts keeps them in view.
                if (self.scroll > 0) self.scroll = @min(self.scroll + lineCount(received.text()), self.totalLines() -| message_lines);
                // A newer text replaces the banner and restarts its timer.
                if (self.current == .radio) self.banner = .{ .message = index, .left_ms = banner_ms };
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
                    .airtime => self.say(airtime_failed, .{}),
                    .region => self.say(not_verified, .{}),
                }
            },
            .voice => |voice| self.peer_talking_until_ms = if (voice.last) 0 else self.now_ms + listen_timeout_ms,
        }
    }

    fn switchView(self: *Messages, next: View) void {
        self.stopTalking();
        self.current = next;
        self.banner = null;
        self.notice = null;
    }

    /// A talk was sent, and Tab went back to Chat. Only when the system's tour opened
    /// the app for this example.
    fn reachExample(self: *Messages) void {
        if (!std.mem.eql(u8, kit.example.name() orelse return, example_name)) return;
        self.example_reached = true;
        kit.example.done();
    }

    fn totalLines(self: *const Messages) usize {
        var count: usize = 0;
        for (self.oldest()..self.total) |index| count += lineCount(self.message(index).text());
        return count;
    }

    pub fn handleKey(self: *Messages, event: kit.KeyEvent) kit.Action {
        // In Chat the draft has the keys first: while a word is spelled, every key is its own.
        if (self.current == .chat and self.edit(event) != .ignored) return .none;
        if (!event.down) {
            if (event.is(.space)) self.stopTalking();
            return .none;
        }
        if (event.is(.tab)) {
            self.switchView(if (self.current == .chat) .radio else .chat);
            if (self.current == .chat and self.has_talked) self.reachExample();
            return .none;
        }
        // Ctrl and Alt are for shortcuts, such as Ctrl+Space for the input language.
        if (event.ctrl or event.alt) return .none;
        switch (self.current) {
            .chat => switch (event.key) {
                .character => {},
                .named => |named| switch (named) {
                    .esc => return .quit,
                    .enter => self.sendDraft(),
                    .up => self.scroll = @min(self.scroll + 1, self.totalLines() -| message_lines),
                    .down => self.scroll -|= 1,
                    else => {},
                },
            },
            .radio => if (event.is(.esc)) self.switchView(.chat) else if (event.is(.space) and !event.repeat) self.startTalking(),
        }
        return .none;
    }

    /// The system says the app left the front or came back. A turn ends when it leaves: the
    /// release of Space would go to another app.
    pub fn focused(self: *Messages, on: bool) void {
        if (!on) self.stopTalking();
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

    /// A line of a message: the sender on its first line, and the delivery mark of a text of
    /// mine on its last.
    fn messageLine(self: *const Messages, ui: *kit.Ui, index: usize, start: usize, end: usize) *kit.ui.Element {
        const shown = self.message(index);
        const mark: []const u8 = if (!shown.mine or end < shown.len) "" else switch (shown.status) {
            .waiting => "wait",
            .sent => "..",
            .delivered => "ok",
            .failed => "fail",
            .received => "",
        };
        return ui.row().gap(.large).alignment(.center).children(.{
            ui.text(if (start > 0) "" else if (shown.mine) "You" else "Peer").width(kit.mono.measure("Peer")),
            ui.text(shown.text()[start..end]).grow().color(.name),
            ui.text(mark).font(.small).color(if (shown.status == .failed) .highlight else .text),
        });
    }

    /// The lines of the conversation in view: the newest at the bottom, less those scrolled
    /// past. A short conversation starts at the top.
    fn conversation(self: *const Messages, ui: *kit.Ui) *kit.ui.Element {
        const column = ui.column().grow().gap(.small).paddingX(.small);
        if (self.total == 0) {
            if (self.link == null) return ui.emptyState("No radio.", .{ .detail = self.problem orelse "Plug in the LoRa cap, or set QUBIX_LORA_SIM=peer to try it." }).grow();
            return column.child(ui.text("No texts yet."));
        }
        var lines: [message_lines]*kit.ui.Element = undefined;
        var row: usize = @min(message_lines, self.totalLines() -| self.scroll);
        const shown = row;
        var skip = self.scroll;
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
                lines[row] = self.messageLine(ui, index, line_start, ends[line]);
            }
        }
        for (lines[0..shown]) |line| _ = column.child(line);
        return column;
    }

    fn chat(self: *const Messages, ui: *kit.Ui) void {
        const label = if (self.notice) |notice| notice.bytes[0..notice.len] else if (self.scroll > 0) "Older texts" else "Text entry";
        ui.add(.{
            self.conversation(ui),
            ui.row().paddingX(.small).children(.{
                ui.text(label).ellipsis().grow().color(.highlight),
                // Bytes, not characters: a Chinese character takes three of the 120.
                ui.textf("{d}/{d} B", .{ self.draftText().len, frame.max_text }),
            }),
            ui.input(&self.draft, ">"),
        });
    }

    /// Who has the channel, the time left to talk and a bar of it, in a box.
    fn statusBox(self: *const Messages, ui: *kit.Ui) *kit.ui.Element {
        const link = if (self.link) |*link| link else null;
        // The share of the bar that is lit, in thirtieths.
        var lit: usize = 0;
        var line: *kit.ui.Element = undefined;
        if (self.talk) |talk| {
            const left = talk_limit_ms -| talk.elapsed_ms;
            line = ui.textf("Talking / {d}.{d} s left", .{ left / 1000, left / 100 % 10 }).color(.highlight);
            lit = (left * 30 + talk_limit_ms - 1) / talk_limit_ms;
        } else if (self.notice) |notice| {
            line = ui.text(notice.bytes[0..notice.len]).color(.highlight);
        } else if (link == null) {
            line = ui.text("No radio").color(.name);
        } else if (self.now_ms < self.peer_talking_until_ms) {
            line = ui.text("Listening / Peer").color(.highlight);
        } else if (!voiceFits(link.?)) {
            line = ui.text("Text only: too slow for voice").color(.name);
        } else if (link.?.radio.channelBusy(self.now_ms)) {
            line = ui.text("Channel busy").color(.name);
        } else line = ui.text("Ready").color(.name);
        return ui.column().padding(.medium).gap(.medium).background(.tile).corners(.main).children(.{
            ui.row().alignment(.center).children(.{
                line.ellipsis().grow(),
                if (self.talk != null) ui.text("audio planned").font(.small) else null,
            }),
            ui.paint(TalkBar{ .lit = lit }, drawTalkBar).height(12).fillWidth(),
        });
    }

    /// The incoming text over the readings: who sent it, the start of it and the time left.
    fn bannerBox(self: *const Messages, ui: *kit.Ui, banner: Banner) ?*kit.ui.Element {
        if (banner.message < self.oldest()) return null;
        const shown = self.message(banner.message);
        return ui.column().grow().gap(.medium).padding(.medium).background(.tile).borderTop(.highlight).children(.{
            ui.row().children(.{ ui.text("New text / Peer").color(.highlight), ui.spacer(), ui.text("Tab: Chat") }),
            ui.text(shown.text()).ellipsis().color(.name),
            ui.spacer(),
            ui.paint(TimeLeft{ .left_ms = banner.left_ms }, drawTimeLeft).height(2).fillWidth(),
        });
    }

    fn radio(self: *const Messages, ui: *kit.Ui) void {
        var buffers: [2][32]u8 = undefined;
        const settings: airtime.Settings = if (self.link) |link| link.settings else .{};
        const voice_us = settings.timeOnAirUs(frame.voice_size);
        const budget: []const u8 = if (self.link) |*link| text: {
            const left = link.budget.remaining(self.now_ms);
            if (left < voice_us) break :text "spent";
            break :text formatTenths(&buffers[1], left / 100_000, "s left");
        } else "--";
        const has_draft = self.draftText().len > 0;
        const rows = [_][2][]const u8{
            .{ "Voice", ui.print("{d}.{d} ms / {d} ms", .{ voice_us / 1000, voice_us / 100 % 10, voice_frame_ms }) },
            .{ "Airtime", ui.keepBytes(budget) },
            .{ "Talk limit", ui.print("{d} s per turn", .{talk_limit_ms / 1000}) },
            .{ "Messages", if (has_draft) "draft saved" else "no draft" },
        };
        const readings = ui.column().grow().gap(.tiny).paddingX(.small).justify(.between);
        for (rows, 0..) |row, index| {
            const value = ui.text(row[1]).color(if (index == 3 and has_draft) .highlight else .name);
            _ = readings.child(ui.row().children(.{ ui.text(row[0]), ui.spacer(), value }));
        }
        // The banner takes the place of the readings, below the status, which stays in view.
        const banner = if (self.banner) |shown| self.bannerBox(ui, shown) else null;
        ui.add(.{ self.statusBox(ui), banner orelse readings });
    }

    pub fn view(self: *const Messages, ui: *kit.Ui) void {
        switch (self.current) {
            .chat => {
                ui.title(ui.print("messages / chat {s}", .{self.draft.language().label()}));
                ui.hints(&.{ .{ .key = "ent", .action = "send" }, .{ .key = "tab", .action = "radio" }, .{ .key = "esc", .action = "back" } });
                if (self.totalLines() > message_lines) ui.help(&.{.{ .key = "fn+f/x", .action = "scroll" }});
                ui.help(&.{.{ .key = "ctrl+spc", .action = "input language" }});
                self.chat(ui);
            },
            .radio => {
                ui.title("messages / radio");
                ui.hints(&.{ .{ .key = "tab", .action = "chat" }, .{ .key = "spc", .action = if (self.talk != null) "release" else "hold to talk" } });
                self.radio(ui);
            },
        }
    }

    /// The whole frame, for the snapshots, which draw Messages outside the runtime.
    pub fn render(self: *const Messages, canvas: *kit.Canvas, context: kit.Context) void {
        kit.ui.draw(self, canvas, context);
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
        self.draft.setText("Got it");
        switch (example) {
            .chat => {},
            .talking => {
                self.current = .radio;
                self.talk = .{ .session = 1, .elapsed_ms = 2000, .next_frame_ms = 2080 };
            },
            .incoming => {
                self.current = .radio;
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
    test_apps[0].current = .radio;
    renderBoth(&test_apps[0]);
}

test "Tab keeps the draft, and Esc leads out" {
    test_apps[0] = .{};
    const app = &test_apps[0];
    typeText(app, "Got it");
    try std.testing.expectEqual(kit.Action.none, press(app, .{ .named = .tab }));
    try std.testing.expectEqual(View.radio, app.current);
    // Letters and Enter don't touch the draft in Radio.
    typeText(app, "xyz");
    _ = press(app, .{ .named = .enter });
    _ = press(app, .{ .named = .tab });
    try std.testing.expectEqualStrings("Got it", app.draftText());
    _ = press(app, .{ .named = .backspace });
    try std.testing.expectEqualStrings("Got i", app.draftText());
    _ = press(app, .{ .named = .tab });
    try std.testing.expectEqual(kit.Action.none, press(app, .{ .named = .esc }));
    try std.testing.expectEqual(View.chat, app.current);
    try std.testing.expectEqual(kit.Action.quit, press(app, .{ .named = .esc }));
    // Without a radio the draft stays and a notice says why.
    _ = press(app, .{ .named = .enter });
    try std.testing.expectEqualStrings("Got i", app.draftText());
    try std.testing.expect(app.notice != null);
}

test "every notice fits beside the byte count of a full draft" {
    // The width inside the margins, which the notice and the count share.
    const width = 303 - kit.mono.measure("120/120 B");
    for ([_][]const u8{ no_radio, not_verified, outbox_full, airtime_failed, "Airtime spent: wait 61 min", "A text holds 120 bytes", "Too long at SF12 125 kHz" }) |notice| {
        try std.testing.expect(kit.mono.measure(notice) <= width);
    }
    try std.testing.expect(std.mem.indexOf(u8, outbox_full, std.fmt.comptimePrint(" {d} ", .{links.max_outgoing})) != null);
}

test "a draft holds 120 bytes" {
    test_apps[0] = .{};
    const app = &test_apps[0];
    for (0..130) |_| _ = press(app, .{ .character = 'x' });
    try std.testing.expectEqual(frame.max_text, app.draftText().len);
    try std.testing.expect(app.notice != null);
}

fn tap(app: *Messages, key: @FieldType(kit.KeyEvent, "key"), ctrl: bool) void {
    _ = app.handleKey(.{ .key = key, .down = true, .ctrl = ctrl });
    _ = app.handleKey(.{ .key = key, .down = false, .ctrl = ctrl });
}

/// Taps each letter, so that the input method sees a release between them.
fn tapText(app: *Messages, text: []const u8) void {
    for (text) |character| tap(app, if (character == ' ') .{ .named = .space } else .{ .character = character }, false);
}

test "Pinyin types A你好B, which reaches the peer byte for byte" {
    setUpPair(.{}, 0x9e11);
    const app = &test_apps[0];
    tapText(app, "A");
    tap(app, .{ .named = .space }, true);
    tapText(app, "nihao");
    try std.testing.expect(app.draft.isComposing());
    renderBoth(app);
    tapText(app, "1");
    tap(app, .{ .named = .space }, true);
    tapText(app, "B");
    try std.testing.expectEqualStrings("A\u{4f60}\u{597d}B", app.draftText());
    // Switching languages leaves the draft as it is.
    tap(app, .{ .named = .space }, true);
    tap(app, .{ .named = .space }, true);
    try std.testing.expectEqualStrings("A\u{4f60}\u{597d}B", app.draftText());
    tap(app, .{ .named = .enter }, false);
    runPair(2000);
    const other = &test_apps[1];
    try std.testing.expectEqual(1, other.received_total);
    try std.testing.expectEqualStrings("A\u{4f60}\u{597d}B", other.message(other.total - 1).text());
    try std.testing.expectEqual(Status.delivered, app.message(app.total - 1).status);
}

test "a spelled word owns Enter, Esc and Tab, which neither send, quit nor switch" {
    test_apps[0] = .{};
    const app = &test_apps[0];
    tapText(app, "Hi ");
    tap(app, .{ .named = .space }, true);
    tapText(app, "ni");
    tap(app, .{ .named = .tab }, false);
    try std.testing.expectEqual(View.chat, app.current);
    try std.testing.expect(app.draft.isComposing());
    // Esc drops the letters, and only then leads out.
    try std.testing.expectEqual(kit.Action.none, app.handleKey(.{ .key = .{ .named = .esc }, .down = true }));
    _ = app.handleKey(.{ .key = .{ .named = .esc }, .down = false });
    try std.testing.expectEqualStrings("Hi ", app.draftText());
    // Enter keeps the letters as they are, and doesn't send.
    tapText(app, "ni");
    tap(app, .{ .named = .enter }, false);
    try std.testing.expectEqualStrings("Hi ni", app.draftText());
    try std.testing.expectEqual(0, app.total);
    try std.testing.expectEqual(null, app.notice);
    try std.testing.expectEqual(kit.Action.quit, app.handleKey(.{ .key = .{ .named = .esc }, .down = true }));
}

test "the byte limit is that of a text: a character that doesn't fit says so" {
    test_apps[0] = .{};
    const app = &test_apps[0];
    for (0..frame.max_text - 2) |_| tap(app, .{ .character = 'x' }, false);
    // Two bytes are left: a Chinese character takes three, so it stays out.
    tap(app, .{ .named = .space }, true);
    tapText(app, "ni");
    tapText(app, "1");
    try std.testing.expectEqual(frame.max_text - 2, app.draftText().len);
    try std.testing.expectEqualStrings("A text holds 120 bytes", app.notice.?.bytes[0..app.notice.?.len]);
    tap(app, .{ .named = .esc }, false);
    tap(app, .{ .named = .space }, true);
    tapText(app, "ab");
    try std.testing.expectEqual(frame.max_text, app.draftText().len);
    app.notice = null;
    tapText(app, "c");
    try std.testing.expect(app.notice != null);
    renderBoth(app);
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
    // Space is still held: its repeats don't start another turn, a new press does.
    _ = app.handleKey(.{ .key = .{ .named = .space }, .down = true, .repeat = true });
    try std.testing.expect(app.talk == null);
    release(app, .{ .named = .space });
    _ = press(app, .{ .named = .space });
    try std.testing.expect(app.talk != null);
}

test "the tour's example is done when Tab goes back to Chat after a talk, and only then" {
    defer setExample("") catch {};
    for ([_][]const u8{ example_name, "store-code", "" }) |example| {
        try setExample(example);
        setUpPair(.{}, 0x70a2);
        const app = &test_apps[0];
        // To Radio and back without a talk.
        for (0..2) |_| _ = press(app, .{ .named = .tab });
        try std.testing.expect(!app.example_reached);
        _ = press(app, .{ .named = .tab });
        _ = press(app, .{ .named = .space });
        runPair(500);
        release(app, .{ .named = .space });
        try std.testing.expect(app.has_talked and !app.example_reached);
        _ = press(app, .{ .named = .tab });
        try std.testing.expectEqual(View.chat, app.current);
        try std.testing.expectEqual(std.mem.eql(u8, example, example_name), app.example_reached);
    }
    // Without a radio nothing is sent, so there is no result.
    try setExample(example_name);
    test_apps[0] = .{};
    const app = &test_apps[0];
    _ = press(app, .{ .named = .tab });
    _ = press(app, .{ .named = .space });
    app.tick(500);
    release(app, .{ .named = .space });
    _ = press(app, .{ .named = .tab });
    try std.testing.expect(!app.example_reached);
}

test "the help on Fn+H has the keys that the hints leave out" {
    const app = &test_apps[0];
    app.showExample(.chat);
    try expectHelp(app, "ctrl+spc");
    for (0..message_lines) |_| {
        typeText(app, "More");
        _ = press(app, .{ .named = .enter });
    }
    try expectHelp(app, "fn+f/x");
}

test "a turn ends when the app leaves the front" {
    setUpPair(.{}, 0xf0c5);
    const app = &test_apps[0];
    _ = press(app, .{ .named = .tab });
    _ = press(app, .{ .named = .space });
    runPair(500);
    try std.testing.expect(app.talk != null);
    app.focused(false);
    try std.testing.expect(app.talk == null);
    // No more speech goes out, and the peer has the channel free again.
    runPair(100);
    const used = app.link.?.budget.used(app.now_ms);
    runPair(1000);
    try std.testing.expectEqual(used, app.link.?.budget.used(app.now_ms));
    try std.testing.expect(test_apps[1].now_ms >= test_apps[1].peer_talking_until_ms);
    app.focused(true);
    try std.testing.expect(app.talk == null);
}

test "settings too slow for live speech refuse to talk, and text still goes" {
    // SF9 at 125 kHz: a voice frame is 246.8 ms on air for 160 ms of speech.
    const slow = try airtime.Settings.parse("sf9-125");
    test_air = .{};
    test_radios = sim.pair(&test_air, slow, .{}, 0x51e9);
    test_apps = .{
        .{ .link = .init(.{ .simulated = &test_radios[0] }, 0xA11C, slow, .eu868, 1) },
        .{ .link = .init(.{ .simulated = &test_radios[1] }, 0x5A44, slow, .eu868, 2) },
    };
    const app = &test_apps[0];
    _ = press(app, .{ .named = .tab });
    _ = press(app, .{ .named = .space });
    try std.testing.expect(app.talk == null);
    try std.testing.expectEqualStrings("SF9 125 kHz is too slow for voice", app.notice.?.bytes[0..app.notice.?.len]);
    try std.testing.expectEqual(0, app.link.?.budget.used(app.now_ms));
    renderBoth(app);
    _ = press(app, .{ .named = .tab });
    typeText(app, "Text works");
    _ = press(app, .{ .named = .enter });
    runPair(3000);
    try std.testing.expectEqual(Status.delivered, app.message(app.total - 1).status);
    try std.testing.expectEqual(1, test_apps[1].received_total);
}

test "a text that takes longer than the region allows for a packet is refused, and stays a draft" {
    const slow = try airtime.Settings.parse("sf9-125");
    test_air = .{};
    test_radios = sim.pair(&test_air, slow, .{}, 0x915);
    test_apps = .{
        .{ .link = .init(.{ .simulated = &test_radios[0] }, 0xA11C, slow, .us915, 1) },
        .{ .link = .init(.{ .simulated = &test_radios[1] }, 0x5A44, slow, .us915, 2) },
    };
    const app = &test_apps[0];
    // 400 ms is the limit of each packet in North America.
    typeText(app, "Got it");
    _ = press(app, .{ .named = .enter });
    try std.testing.expectEqual(1, app.total);
    const long = "Meet at the north gate after the rain stops, by the old bridge";
    try std.testing.expect(app.link.?.textAirtimeUs(long.len) > 400_000);
    typeText(app, long);
    _ = press(app, .{ .named = .enter });
    try std.testing.expectEqualStrings(long, app.draftText());
    try std.testing.expectEqualStrings("Too long at SF9 125 kHz", app.notice.?.bytes[0..app.notice.?.len]);
    try std.testing.expectEqual(1, app.total);
    renderBoth(app);
}

test "the default settings still talk" {
    setUpPair(.{}, 0xdef7);
    const app = &test_apps[0];
    _ = press(app, .{ .named = .tab });
    _ = press(app, .{ .named = .space });
    try std.testing.expect(app.talk != null);
    runPair(500);
    try std.testing.expect(app.link.?.budget.used(app.now_ms) > 0);
}

test "older texts stay in view while new ones arrive" {
    setUpPair(.{}, 0x5c07);
    const app = &test_apps[0];
    for (0..8) |index| {
        typeText(&test_apps[1], &.{'a' + @as(u8, @intCast(index))});
        _ = press(&test_apps[1], .{ .named = .enter });
        runPair(500);
    }
    try std.testing.expectEqual(8, app.total);
    _ = press(app, .{ .named = .up });
    typeText(&test_apps[1], "Meet at the north gate after the rain stops");
    _ = press(&test_apps[1], .{ .named = .enter });
    runPair(500);
    // Two lines more, so the same five lines are two further up.
    try std.testing.expectEqual(3, app.scroll);
    for (0..3) |_| _ = press(app, .{ .named = .down });
    try std.testing.expectEqual(0, app.scroll);
}

test "a spent budget refuses a text and keeps the draft" {
    setUpPair(.{}, 0xb0d6);
    const app = &test_apps[0];
    const link = &app.link.?;
    link.budget.spend(app.now_ms, link.budget.limit_us - 1000);
    typeText(app, "Got it");
    _ = press(app, .{ .named = .enter });
    try std.testing.expectEqualStrings("Got it", app.draftText());
    try std.testing.expectEqualStrings("Airtime spent: wait 61 min", app.notice.?.bytes[0..app.notice.?.len]);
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
        const view = app.current;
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
        if (down and view == .radio and key == .named and key.named == .esc) try rule(app.current == .chat, "Esc in Radio opens Chat", step);
        // Radio never changes the draft.
        if (view == .radio) try rule(std.mem.eql(u8, saved[0..before], app.draftText()), "Radio leaves the draft alone", step);
        try rule(app.draftText().len <= frame.max_text, "the draft fits a text", step);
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
    // Esc leads out from anywhere in at most two taps: a word being spelled goes first, or
    // Radio leads to Chat.
    if (press(app, .{ .named = .esc }) != .quit) {
        release(app, .{ .named = .esc });
        try std.testing.expectEqual(kit.Action.quit, press(app, .{ .named = .esc }));
    }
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
