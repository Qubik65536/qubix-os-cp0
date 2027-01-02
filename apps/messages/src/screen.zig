//! The Messages screen: Chat, the conversation and a draft, and Talk, push-to-talk with a brief
//! banner for each incoming text. Tab switches between them and keeps the draft. Both belong to the
//! channel in use, and so does the draft: what was written for one channel never shows in another. Esc
//! leads from there to the list of channels, which is in pages.zig.
//!
//! Speech goes through voice.zig. This file decides who may talk, for how long, and what the
//! screen says when there is no voice.

const builtin = @import("builtin");
const std = @import("std");
const kit = @import("kit");
const airtime = @import("airtime.zig");
const channels = @import("channel.zig");
const codec = @import("codec.zig");
const frame = @import("frame.zig");
const links = @import("link.zig");
const pages = @import("pages.zig");
const Peer = @import("peer.zig").Peer;
const public = @import("public.zig");
const Start = @import("ledger.zig").Start;
const saved_file = @import("saved.zig");
const sim = @import("sim.zig");
const sx1262 = @import("sx1262.zig");
const voices = @import("voice.zig");

pub const View = enum { chat, radio, pages };

pub const Status = enum {
    /// Queued until the channel is clear.
    waiting,
    /// On the air for the first time.
    sending,
    /// The radio says that it is gone. Where someone acknowledges texts, that is still to come.
    sent,
    delivered,
    /// It has gone out, and nobody acknowledged it. Someone may have it all the same.
    no_reply,
    /// The user changed the region while it went out. Someone may have all of it.
    cut_off,
    /// It never went out.
    failed,
    /// From the peer.
    received,
};

pub const Message = struct {
    channel: channels.Id = channels.open_id,
    mine: bool,
    /// Its time is far from the clock here; see link.zig.
    is_old: bool = false,
    is_read: bool = true,
    sender: u16,
    /// What the sender is called, if they have said.
    name: kit.Text(public.max_name) = .{},
    sequence: u16,
    status: Status,
    /// How strong a text of someone else came in, in dBm.
    signal_dbm: ?i16 = null,
    bytes: [public.max_text]u8,
    len: usize,

    pub fn text(self: *const Message) []const u8 {
        return self.bytes[0..self.len];
    }
};

pub const max_messages = 64;
/// How long an incoming text shows in Talk. The design's example.
pub const banner_ms = 5000;
/// Talk time per turn. It is long enough for a few sentences, and it ends the turn of a key that is stuck.
pub const talk_limit_ms = 30_000;
const notice_ms = 4000;

pub const no_radio_title = "There is no radio.";

/// The notices. Each must fit beside the byte count of a full draft.
const no_radio = "This needs a radio cap.";
const radio_failed = "The radio doesn't answer.";
const radio_works = "The radio works again.";
const radio_still_fails = "The radio still fails.";
const confirm_region = "Confirm Your Region to Send";
const needs_call_sign = "Your name needs a call sign.";
const region_changed = "Region Changed: Not Sent";
const choose_region = "Choose Your Region to Send";
const only_listens = "Messages only listens now.";
/// The settings can't be written, but the permission to send is gone from them.
const listens_unsaved = "Only Listens: Region Unsaved";
/// Not even that worked, so the permission of last time counts again when the app opens.
const listens_once = "Not Saved: Press L Next Time";
/// Over LoRa the private channels, and in Europe Public too, send with all the power of the cap.
const keep_away = "Stay away from the antenna.";
const keep_away_unsaved = "Not Saved: Avoid the Antenna";
/// The choice can't be written, but the one before is gone from the settings.
const region_unsaved = "Region Unsaved: Asks Again";
/// Not even that worked, so the app sends in the region of before when it opens again. This matters more than the antenna.
const old_region_stays = "Unsaved: Old Region Returns";
const record_failed = "Airtime can't be saved.";
const old_text = "Old Text: Is It a Copy?";
const outbox_full = "Wait, 8 texts are going out.";
const airtime_failed = "Airtime Spent: Not Sent";
const airtime_unanswered = "Airtime Spent: No Repeat";
const codec_stopped = "The voice codec stopped.";
/// The user has gone to other people before the end of a turn was on the air.
const turn_dropped = "Your last word wasn't sent.";
const too_long = "This text is too long here.";
/// Over LoRa the radio hears either the public channel or the private ones.
const private_paused = "Private channels are paused.";
const public_paused = "Public texts are paused.";
/// Over Sub-GHz speech has settings of its own, and no text comes in with those.
const texts_paused = "Texts are paused in Talk.";
/// The user has opened the other kind while a text is still going out, which the radio finishes first.
const public_waits = "Public waits for your text.";
const private_waits = "Private waits for your text.";
const talk_waits = "Talk waits for your text.";

/// The example of the system's tour that this app reports done; see kit/example.zig.
const example_name = "messages-radio";

/// The settings are there but can't be read, so the app has none, and saves nothing over them.
const settings_unread = "Your settings can't be read.";
const settings_kept = "Can't Read Settings: Unsaved";

/// Whom a turn is for: those who could hear it when Space went down.
const Audience = struct { channel: channels.Id, region: airtime.Region };
const Banner = struct { message: usize, left_ms: u32 };
const Notice = struct { bytes: [48]u8, len: usize, left_ms: u32 };

/// The width of a character of the font.
const cell_width = 8;
/// Chat shows five lines of messages above the label and the field.
const message_lines = 5;
/// The sender's column is as wide as the longest name, and at least this many cells.
const min_sender_columns = "Peer".len;
/// Cells of a message line that the sender and the text share, beside the delivery mark. The longest mark is "No Reply".
const line_columns = min_sender_columns + 24;

/// What belongs to a channel that the user has left. No channel has this number.
const gone: channels.Id = std.math.maxInt(channels.Id);

/// What was written in a channel and isn't sent, while another one is open.
const Draft = struct { channel: channels.Id, bytes: [frame.max_text]u8, len: usize };

/// Texts that arrived in a channel while another one was open.
const Unread = struct {
    app: *const Messages,

    pub fn count(self: Unread, id: channels.Id) usize {
        var total: usize = 0;
        for (self.app.oldest()..self.app.total) |index| {
            const shown = self.app.message(index);
            total += @intFromBool(shown.channel == id and !shown.mine and !shown.is_read);
        }
        return total;
    }
};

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

fn lineCount(text: []const u8, columns: usize) usize {
    var count: usize = 0;
    var start: usize = 0;
    while (true) {
        const end = lineEnd(text, start, columns);
        count += 1;
        start = nextLine(text, end);
        if (start >= text.len) return count;
    }
}

fn formatTenths(buffer: []u8, value: u64, unit: []const u8) []const u8 {
    return std.fmt.bufPrint(buffer, "{d}.{d} {s}", .{ value / 10, value % 10, unit }) catch "";
}

/// The lowest bar, which is also what silence and the time to come look like.
const low_bar = 3;

/// How loud a turn is: a bar for each 200 ms, so that the row holds its last six seconds.
fn drawLoudness(loudness: voices.Loudness, canvas: *kit.Canvas, rect: kit.Rect, theme: *const kit.Theme) void {
    // Bars 3 pixels apart, the row of them in the middle of the rect.
    const bars = voices.Loudness.bar_count;
    const pitch = @divTrunc(rect.w + 3, bars);
    const left = rect.x + @divTrunc(rect.w + 3 - bars * pitch, 2);
    for (0..bars) |bar| {
        const is_done = bar < loudness.count();
        const above: f32 = @floatFromInt(rect.h - low_bar);
        const height = low_bar + if (is_done) @as(i32, @intFromFloat(@round(loudness.height(bar) * above))) else 0;
        canvas.fill(.{
            .x = left + @as(i32, @intCast(bar)) * pitch,
            .y = rect.y + rect.h - height,
            .w = pitch - 3,
            .h = height,
        }, if (is_done) theme.highlight else theme.main);
    }
}

/// How long the banner of an incoming text still shows.
const TimeLeft = struct { left_ms: u32 };

fn drawTimeLeft(time: TimeLeft, canvas: *kit.Canvas, rect: kit.Rect, theme: *const kit.Theme) void {
    canvas.fill(.{ .x = rect.x, .y = rect.y, .w = @divTrunc(@as(i32, @intCast(time.left_ms)) * rect.w, banner_ms), .h = rect.h }, theme.highlight);
}

/// The states of the design sketches, for showExample.
pub const Example = enum { chat, public, public_empty, sub_ghz, name, talking, incoming, listening, no_codec, channels, add_channel, region, audio };

var example_air: sim.Air = .{};
var example_radio: sim.Sim = undefined;
// Too large for the stack.
var example_sound: voices.Sound = undefined;

pub const Messages = struct {
    link: ?links.Link = null,
    /// Why there is no radio, for the screen, when more is known than that.
    problem: ?[]const u8 = null,
    problem_title: []const u8 = no_radio_title,
    /// The simulated peer, which needs the time as much as the app.
    peer: ?*Peer = null,
    /// The microphone, the codec and the speaker. Null in tests of the rest.
    sound: ?*voices.Sound = null,
    current: View = .chat,
    /// The region and the channels, and where they are kept.
    saved: saved_file.Saved = .{},
    file: saved_file.File = .{},
    pages: pages.Pages = .{},
    /// Seconds since 1970, from the system. Null in tests.
    clock: ?*const fn (std.Io) i64 = null,
    /// Milliseconds since the system started, which the record of the airtime counts in. Without it time is what `tick` says.
    steady: ?*const fn (std.Io) u64 = null,
    is_old_voice: bool = false,
    history: [max_messages]Message = undefined,
    /// Messages ever added. The last max_messages are kept.
    total: usize = 0,
    /// Texts received, for the tests: each must appear once.
    received_total: usize = 0,
    /// The draft, in English or Pinyin. Its limit is the bytes a text frame holds.
    draft: kit.TextField = .init(frame.max_text),
    /// The channel that the draft was written for. It follows the one in use only in showDraft.
    draft_channel: channels.Id = channels.open_id,
    /// Those of the other channels. They are never written to a file.
    drafts: [links.max_channels + 1]?Draft = @splat(null),
    /// Lines scrolled up from the newest.
    scroll: usize = 0,
    now_ms: u64 = 0,
    banner: ?Banner = null,
    notice: ?Notice = null,
    /// How long Space has been down for my turn. Null when nobody talks here.
    talk_ms: ?u32 = null,
    /// Those of the last turn. What is left of it goes to them, or to nobody.
    audience: ?Audience = null,
    /// The end of a turn was thrown away, and no notice says so yet.
    has_dropped_turn: bool = false,
    session: u8 = 0,
    /// Which start of the system this is, for the region. Null when nobody knows.
    start: ?Start = null,
    /// The region that the environment asks for. The user still has to confirm it.
    asked_region: ?airtime.Region = null,
    /// The user has pressed L since the app opened, so the region where it listens is their choice.
    chose_to_listen: bool = false,
    /// The kind of channel that the radio heard at the last look.
    hears: ?airtime.Use = null,
    /// Where Region was asked for.
    before_region: View = .chat,
    is_front: bool = true,
    peer_talking_until_ms: u64 = 0,
    /// Who that is, and the channel of that speech. Null once nothing of it may sound any more.
    peer_talking: u16 = 0,
    heard_channel: ?channels.Id = null,
    /// How strong their last packet came in, in dBm.
    peer_signal_dbm: ?i16 = null,
    /// Speech went out since the app opened, or would have with a codec and a microphone.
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
        notice.left_ms = kit.readingMs(notice.bytes[0..notice.len], notice_ms);
        self.notice = notice;
    }

    fn isSaying(self: *const Messages, text: []const u8) bool {
        return if (self.notice) |*notice| std.mem.eql(u8, notice.bytes[0..notice.len], text) else false;
    }

    fn sayAirtimeSpent(self: *Messages, link: *const links.Link, cost_us: u64) void {
        const minutes = (link.budget.waitMs(self.now_ms, cost_us) + 59_999) / 60_000;
        self.say("Wait {d} min for airtime.", .{minutes});
    }

    /// The channel in use.
    pub fn channel(self: *const Messages) channels.Id {
        return self.saved.current;
    }

    /// Whether everyone can read a channel, for the title. A private one can have any name.
    fn opennessOf(id: channels.Id) []const u8 {
        return if (id == channels.open_id) "Open" else "Private";
    }

    /// The region that the radio is set to. Without a radio it is the saved one.
    fn region(self: *const Messages) ?airtime.Region {
        return if (self.link) |*link| link.region else self.saved.region;
    }

    /// The region of the environment or of last time, while the user hasn't confirmed it. Until then the radio only listens.
    fn unconfirmed(self: *const Messages) ?airtime.Region {
        const link = if (self.link) |*link| link else return null;
        return if (link.region == null) self.asked_region orelse self.saved.region else null;
    }

    /// Nothing goes out before the user has chosen or confirmed the region.
    fn needsRegion(self: *const Messages) bool {
        return if (self.link) |*link| link.region == null else false;
    }

    fn openRegion(self: *Messages, is_asked: bool) void {
        const last = self.unconfirmed();
        self.pages.askRegion(self.region() orelse last, last != null, is_asked);
    }

    fn isStopped(self: *const Messages) bool {
        return if (self.link) |*link| link.is_stopped else false;
    }

    /// The radio, if there is one.
    fn kind(self: *const Messages) ?airtime.Kind {
        return if (self.link) |*link| link.kind else null;
    }

    fn textLimit(self: *const Messages) usize {
        return if (self.link) |*link| link.textLimit(self.channel()) else frame.max_text;
    }

    /// What to call the sender of a message, or of speech, whose packets have no name.
    fn nameOf(self: *const Messages, sender: u16) []const u8 {
        var index = self.total;
        while (index > self.oldest()) {
            index -= 1;
            const found = self.message(index);
            if (!found.mine and found.sender == sender and sender != 0 and found.name.get().len > 0) return found.name.get();
        }
        return "Peer";
    }

    fn senderOf(shown: *const Message) []const u8 {
        if (shown.mine) return "You";
        return if (shown.name.get().len > 0) shown.name.get() else "Peer";
    }

    /// Cells of the sender's column.
    fn senderColumns(self: *const Messages) usize {
        var columns: usize = min_sender_columns;
        for (self.oldest()..self.total) |index| if (self.isShown(index)) {
            columns = @max(columns, senderOf(self.message(index)).len);
        };
        return columns;
    }

    fn textColumns(self: *const Messages) usize {
        return line_columns - self.senderColumns();
    }

    /// Whether a message of the history belongs to the conversation on the screen.
    fn isShown(self: *const Messages, index: usize) bool {
        return self.message(index).channel == self.channel();
    }

    /// Keeps the draft for the channel it was written for, and shows that of the channel in use. Those of channels that the
    /// user has left are forgotten.
    fn showDraft(self: *Messages) void {
        for (&self.drafts) |*slot| if (slot.*) |*draft| if (draft.channel != channels.open_id and self.saved.find(draft.channel) == null) {
            std.crypto.secureZero(u8, &draft.bytes);
            slot.* = null;
        };
        if (self.draft_channel == self.channel()) return;
        const has_left = self.draft_channel != channels.open_id and self.saved.find(self.draft_channel) == null;
        const text = self.draft.text();
        // There is a slot for each channel, and none is there twice.
        if (!has_left and text.len > 0) for (&self.drafts) |*slot| if (slot.* == null) {
            slot.* = .{ .channel = self.draft_channel, .bytes = undefined, .len = text.len };
            @memcpy(slot.*.?.bytes[0..text.len], text);
            break;
        };
        std.crypto.secureZero(u8, self.draft.bytes[0..self.draft.length]);
        self.draft.leave();
        self.draft.setText("");
        self.draft_channel = self.channel();
        for (&self.drafts) |*slot| if (slot.*) |*draft| if (draft.channel == self.draft_channel) {
            self.draft.limit = frame.max_text;
            self.draft.setText(draft.bytes[0..draft.len]);
            slot.* = null;
        };
    }

    /// Ends the turn with a reason, and sends nothing more of it.
    fn abortTurn(self: *Messages) void {
        self.talk_ms = null;
        self.sound.?.endTurn();
    }

    /// Whether the channel, the region and the radio are still those that the turn was for.
    fn reachesAudience(self: *const Messages) bool {
        const audience = self.audience orelse return false;
        const link = if (self.link) |*link| link else return false;
        const is_member = audience.channel == channels.open_id or self.saved.find(audience.channel) != null;
        return is_member and self.channel() == audience.channel and link.region == audience.region and link.takesSpeech();
    }

    /// Throws away what is left of a turn once it would reach others. That is done as soon as something changes, so that it
    /// doesn't go out after all when the user comes back.
    fn checkTurn(self: *Messages) void {
        const sound = self.sound orelse return;
        const talker = &(sound.talker orelse return);
        if (self.reachesAudience()) return;
        // A radio that has failed has its own notice, and the last packet may be out already.
        if (!talker.isDone() and !self.isStopped()) self.has_dropped_turn = true;
        self.abortTurn();
    }

    /// Ends the speech of a channel that isn't in use any more, and what says that someone talks there.
    fn checkListening(self: *Messages) void {
        const heard = self.heard_channel orelse return;
        if (heard == self.channel()) return;
        self.heard_channel = null;
        self.is_old_voice = false;
        self.peer_talking_until_ms = 0;
        if (self.sound) |sound| sound.listener.stop();
    }

    /// Tells the link which channels there are, and which one is in use. The simulated peer and the draft follow.
    pub fn joinAll(self: *Messages) void {
        self.showDraft();
        const peer_link = if (self.peer) |peer| &peer.link else null;
        for ([_]?*links.Link{ if (self.link) |*link| link else null, peer_link }) |found| if (found) |link| {
            link.join(self.saved.list());
            link.current = self.channel();
        };
        if (self.link) |*link| link.name = self.saved.name;
        self.checkListening();
        self.checkTurn();
    }

    /// Reads the settings. Those that can't be read stay as they are, and the user is told.
    pub fn openSettings(self: *Messages, file: saved_file.File) void {
        self.file = file;
        self.saved = self.file.load();
        if (self.file.is_unreadable) self.say(settings_unread, .{});
    }

    /// Writes the settings down. Returns false when that fails, which the screen then says.
    fn keep(self: *Messages) bool {
        self.file.save(&self.saved) catch |err| {
            std.log.info("channels not kept: {t}", .{err});
            self.say("{s}", .{if (err == error.Unreadable) settings_kept else "This couldn't be saved."});
            return false;
        };
        return true;
    }

    /// The channels have changed. Texts of one that the user has left are forgotten.
    fn channelsChanged(self: *Messages) void {
        for (self.oldest()..self.total) |index| {
            const old = &self.history[index % max_messages];
            if (old.channel == channels.open_id or self.saved.find(old.channel) != null) continue;
            std.crypto.secureZero(u8, &old.bytes);
            old.* = .{ .channel = gone, .mine = false, .sender = 0, .sequence = 0, .status = .received, .bytes = old.bytes, .len = 0 };
        }
        self.joinAll();
        _ = self.keep();
    }

    fn openChannel(self: *Messages, id: channels.Id) void {
        self.saved.current = id;
        self.joinAll();
        for (self.oldest()..self.total) |index| if (self.isShown(index)) {
            self.history[index % max_messages].is_read = true;
        };
        self.scroll = 0;
        self.switchView(.chat);
        _ = self.keep();
    }

    /// Says what is paused once the radio has changed, and until then what it waits for.
    fn watchRadio(self: *Messages, link: *const links.Link) void {
        const before = self.hears;
        self.hears = link.tuned;
        const now = link.tuned orelse return;
        if (before != null and before.? != now) switch (now) {
            .public => if (!link.hearsAll()) return self.say(private_paused, .{}),
            .private => return self.say(public_paused, .{}),
            .talk => return self.say(texts_paused, .{}),
        };
        if (self.notice == null and link.finishesFirst()) self.say("{s}", .{if (link.talk_is_open) talk_waits else if (self.channel() == channels.open_id) public_waits else private_waits});
    }

    /// Nothing may be sent before the user has said where the device is.
    fn askRegion(self: *Messages) void {
        self.stopTalking();
        self.before_region = self.current;
        self.switchView(.pages);
        self.openRegion(true);
    }

    /// Goes back to where Region was asked for, and keeps what was chosen. Returns false when that fails.
    fn leaveRegion(self: *Messages) bool {
        if (self.pages.is_asked) {
            self.switchView(self.before_region);
        } else self.pages.page = .list;
        return self.keep();
    }

    /// Whether the settings file already lets a radio send in this region, and only there.
    fn isPermitted(self: *const Messages, chosen: airtime.Region) bool {
        const kept = self.file.read() catch return false;
        return self.link != null and kept.regionSince(self.start) == chosen;
    }

    /// Whether a permission to send may still be in the file, also when nobody can tell.
    fn mayBePermitted(self: *const Messages) bool {
        const kept = self.file.read() catch return true;
        return kept.regionSince(self.start) != null;
    }

    fn chooseRegion(self: *Messages, chosen: airtime.Region) void {
        if (self.link) |*link| link.setRegion(chosen) catch return self.say(radio_failed, .{});
        if (self.peer) |peer| peer.link.setRegion(chosen) catch {};
        self.checkTurn();
        // Without a radio it is a preference. One that is there later asks, before it answers anyone.
        self.saved.choose(chosen, if (self.link != null) self.start else null);
        const is_kept = self.leaveRegion() or self.isPermitted(chosen);
        // The region of before would count again when the app opens, if it was confirmed since the device started. An older
        // confirmation doesn't count any more, so the app asks then as it does without one.
        if (!is_kept) self.file.withdraw() catch |err| {
            std.log.info("permission not withdrawn: {t}", .{err});
            if (self.mayBePermitted()) return self.say(old_region_stays, .{});
        };
        const is_lora = if (self.link) |*link| link.kind == .lora else false;
        if (is_lora) self.say("{s}", .{if (is_kept) keep_away else keep_away_unsaved}) else if (!is_kept) self.say(region_unsaved, .{});
    }

    /// The user wants to read and send nothing, as after a start of the device. That holds even if the radio or the disk fails.
    fn listenIn(self: *Messages, chosen: airtime.Region) void {
        self.stopTalking();
        var is_tuned = true;
        if (self.link) |*link| link.listenIn(chosen) catch {
            is_tuned = false;
        };
        // The simulated peer is where the user is, and goes on sending there.
        if (self.peer) |peer| peer.link.setRegion(chosen) catch {};
        self.checkTurn();
        self.saved.choose(chosen, null);
        // The user has just said something else.
        self.asked_region = null;
        self.chose_to_listen = true;
        const is_kept = self.leaveRegion();
        // A permission in the file from this start of the device would count again when the app opens.
        if (!is_kept) self.file.withdraw() catch |err| {
            std.log.info("permission not withdrawn: {t}", .{err});
            if (self.mayBePermitted()) return self.say(listens_once, .{});
        };
        if (self.link == null) return;
        self.say("{s}", .{if (!is_tuned) radio_failed else if (is_kept) only_listens else listens_unsaved});
    }

    fn follow(self: *Messages, outcome: pages.Outcome) kit.Action {
        switch (outcome) {
            .none => {},
            .leave => {
                if (self.pages.page == .list) return .quit;
                self.switchView(self.before_region);
            },
            .open => |id| self.openChannel(id),
            .changed => self.channelsChanged(),
            .ask_region => self.openRegion(false),
            .ask_audio => self.pages.openAudio(if (self.sound) |sound| .of(sound.choices, sound.may_look) else .{ .app = .messages }),
            .region => |chosen| self.chooseRegion(chosen),
            .listen => |chosen| self.listenIn(chosen),
            .say => |text| self.say("{s}", .{text}),
        }
        return .none;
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
        // Another channel may take less. What is there already stays, to be made shorter.
        self.draft.limit = @max(self.textLimit(), self.draft.text().len);
        const before = self.draft.text().len;
        const was_composing = self.draft.isComposing();
        const spelling = self.draft.input.spelling().len;
        const outcome = self.draft.handleKey(event);
        if (outcome != .used or !event.down or event.ctrl or event.alt or self.draft.text().len != before) return outcome;
        const inserts = event.key == .character or event.is(.space);
        const chose = event.is(.space) or (event.key == .character and event.key.character >= '1' and event.key.character <= '6');
        const refused = if (was_composing) chose and self.draft.input.spelling().len == spelling else inserts and !self.draft.isComposing();
        if (refused) self.say("A text holds {d} bytes.", .{self.textLimit()});
        return outcome;
    }

    /// Sets up a radio that has stopped. What was typed stays, and is sent with the next key.
    fn restart(self: *Messages, link: *links.Link) void {
        self.say("{s}", .{if (link.restart()) radio_works else radio_still_fails});
    }

    fn sendDraft(self: *Messages) void {
        if (self.link) |*link| if (link.is_stopped) return self.restart(link);
        const draft = self.draftText();
        if (draft.len == 0) return if (self.needsRegion()) self.askRegion();
        const link = if (self.link) |*link| link else return self.say(no_radio, .{});
        const sequence = link.sendText(self.channel(), draft, self.now_ms) catch |err| return switch (err) {
            error.AirtimeSpent => self.sayAirtimeSpent(link, link.textAirtimeUs(self.channel(), draft.len)),
            error.NoRegion => self.askRegion(),
            error.NoCallSign => self.say(needs_call_sign, .{}),
            error.RadioFailed => self.say(radio_failed, .{}),
            error.Full => self.say(outbox_full, .{}),
            error.TooLong => self.say(too_long, .{}),
            error.Empty, error.NotUtf8, error.NoChannel => self.say("This text can't be sent.", .{}),
        };
        var sent: Message = .{ .channel = self.channel(), .mine = true, .sender = link.id, .sequence = sequence, .status = .waiting, .bytes = undefined, .len = draft.len };
        @memcpy(sent.bytes[0..draft.len], draft);
        _ = self.add(sent);
        self.draft.setText("");
        self.scroll = 0;
    }

    /// The microphone runs while Talk is in front and a turn could start.
    fn updateMicrophone(self: *Messages) void {
        const sound = self.sound orelse return;
        const is_ready = if (self.link) |*link| self.is_front and self.current == .radio and link.hasVoice() and link.region != null and !link.is_stopped else false;
        if (is_ready) sound.openMicrophone() else sound.closeMicrophone();
    }

    fn isPeerTalking(self: *const Messages) bool {
        return self.now_ms < self.peer_talking_until_ms;
    }

    /// Only settings that are tried in the simulation can be that.
    const too_slow = "Too Slow for Voice";

    fn startTalking(self: *Messages) void {
        if (self.talk_ms != null) return;
        const link = if (self.link) |*link| link else return self.say(no_radio, .{});
        if (link.is_stopped) return self.restart(link);
        const here = link.region orelse return self.askRegion();
        if (!link.hasVoice()) return self.say(too_slow, .{});
        if (link.finishesFirst()) return self.say(talk_waits, .{});
        const sound = self.sound orelse return;
        // The codec or the microphone may be there by now.
        self.updateMicrophone();
        if (sound.problem()) |problem| {
            // The tour teaches the keys. What is missing here is on the screen.
            self.has_talked = true;
            return self.say("{s}", .{problem.title});
        }
        if (self.isPeerTalking()) return self.say("{s} has the channel.", .{self.nameOf(self.peer_talking)});
        const cost = link.voiceAirtimeUs();
        if (!link.budget.allows(self.now_ms, cost)) return self.sayAirtimeSpent(link, cost);
        self.session +%= 1;
        sound.startTurn(self.session) catch return self.say(codec_stopped, .{});
        self.audience = .{ .channel = self.channel(), .region = here };
        self.talk_ms = 0;
        self.notice = null;
    }

    /// Ends the turn on release, at the time limit, or when Talk or the app loses focus. The
    /// microphone's sound is no longer used from here on. What was said before still goes out.
    fn stopTalking(self: *Messages) void {
        if (self.talk_ms == null) return;
        self.talk_ms = null;
        const sound = self.sound orelse return;
        sound.finishTurn() catch sound.endTurn();
    }

    /// Sends the packet of my turn that is ready, if the channel is clear and it reaches those whom it is for.
    fn sendSpeech(self: *Messages, sound: *voices.Sound, elapsed_ms: u32) void {
        self.checkTurn();
        const talker = &(sound.talker orelse return);
        const link = &(self.link orelse return);
        const ready = talker.next(elapsed_ms) catch {
            self.abortTurn();
            return self.say(codec_stopped, .{});
        };
        if (ready) |packet| {
            if (link.sendVoice(self.audience.?.channel, packet, self.now_ms)) {
                self.has_talked = true;
                talker.sent();
            } else |err| switch (err) {
                // Voice is offered only on settings where a packet takes less than 160 ms.
                error.Busy => {},
                error.AirtimeSpent => {
                    self.abortTurn();
                    return self.sayAirtimeSpent(link, link.voiceAirtimeUs());
                },
                error.NoRecord => {
                    self.abortTurn();
                    return self.say(record_failed, .{});
                },
                error.RadioFailed, error.NoRegion, error.NoChannel, error.NoVoice => {
                    self.abortTurn();
                    return self.say(radio_failed, .{});
                },
            }
        }
        if (talker.isDone()) sound.endTurn();
    }

    fn talkFor(self: *Messages, elapsed_ms: u32) void {
        const sound = self.sound orelse return;
        sound.record(elapsed_ms, self.talk_ms != null) catch {
            self.abortTurn();
            self.say(codec_stopped, .{});
        };
        if (self.talk_ms) |*talk_ms| {
            talk_ms.* += elapsed_ms;
            // A microphone that stops ends the turn, and the screen says why.
            if (sound.problem() != null) self.stopTalking() else if (talk_ms.* >= talk_limit_ms) {
                self.stopTalking();
                self.say("A turn ends after {d} s.", .{talk_limit_ms / 1000});
            }
        }
        self.sendSpeech(sound, elapsed_ms);
    }

    fn apply(self: *Messages, event: links.Event) void {
        switch (event) {
            .received => |received| {
                const is_here = received.channel == self.channel();
                const index = self.add(.{ .channel = received.channel, .is_old = received.is_old, .is_read = is_here, .mine = false, .sender = received.sender, .name = received.name, .sequence = received.sequence, .status = .received, .signal_dbm = received.signal_dbm, .bytes = received.bytes, .len = received.len });
                self.received_total += 1;
                if (!is_here) return self.say("New Text in {s}", .{self.saved.nameOf(received.channel)});
                if (received.is_old) self.say(old_text, .{});
                // Someone reading older texts keeps them in view.
                if (self.scroll > 0) self.scroll = @min(self.scroll + lineCount(received.text(), self.textColumns()), self.totalLines() -| message_lines);
                // A newer text replaces the banner and restarts its timer.
                if (self.current == .radio) self.banner = .{ .message = index, .left_ms = banner_ms };
            },
            .sending => |sequence| if (self.mine(sequence)) |found| {
                if (found.status == .waiting) found.status = .sending;
            },
            .sent => |sequence| if (self.mine(sequence)) |found| {
                if (found.status == .waiting or found.status == .sending) found.status = .sent;
            },
            .delivered => |sequence| if (self.mine(sequence)) |found| {
                found.status = .delivered;
            },
            .failed => |failed| if (self.mine(failed.sequence)) |found| {
                if (found.status != .delivered) found.status = if (failed.was_sent) .no_reply else if (failed.was_cut) .cut_off else .failed;
                switch (failed.failure) {
                    .no_ack => {},
                    .airtime => self.say("{s}", .{if (failed.was_sent or failed.was_cut) airtime_unanswered else airtime_failed}),
                    .radio => self.say(radio_failed, .{}),
                    .record => self.say(record_failed, .{}),
                    // What the user has just done has its own notice, and that may be a warning.
                    .changed => if (!failed.was_sent and !failed.was_cut and self.notice == null) self.say(region_changed, .{}),
                }
            },
            .voice => |voice| {
                // Speech of another channel stays silent, as on a radio that is set to this one.
                if (voice.channel != self.channel()) return;
                self.is_old_voice = voice.is_old;
                self.heard_channel = voice.channel;
                self.peer_talking = voice.heard.sender;
                self.peer_signal_dbm = voice.signal_dbm;
                self.peer_talking_until_ms = if (voice.heard.packet.last) 0 else self.now_ms + links.voice_timeout_ms;
                // While I talk, the speaker would reach my microphone.
                if (self.sound) |sound| if (self.talk_ms == null) sound.heard(&voice.heard);
            },
        }
    }

    /// Tells the link whether Talk is open, which decides what the radio hears. The simulated peer follows.
    fn tuneForView(self: *Messages) void {
        if (self.link) |*link| link.talk_is_open = self.current == .radio;
        if (self.peer) |peer| peer.link.talk_is_open = self.current == .radio;
    }

    fn switchView(self: *Messages, next: View) void {
        self.stopTalking();
        self.current = next;
        self.tuneForView();
        self.updateMicrophone();
        self.banner = null;
        // The user goes on to other people when this shows, and has to see it there.
        if (!self.isSaying(turn_dropped)) self.notice = null;
    }

    /// A talk was sent, and Tab went back to Chat. Only when the system's tour opened
    /// the app for this example.
    fn reachExample(self: *Messages) void {
        if (!std.mem.eql(u8, kit.example.name() orelse return, example_name)) return;
        self.example_reached = true;
        kit.example.done();
    }

    fn totalLines(self: *const Messages) usize {
        const columns = self.textColumns();
        var count: usize = 0;
        for (self.oldest()..self.total) |index| if (self.isShown(index)) {
            count += lineCount(self.message(index).text(), columns);
        };
        return count;
    }

    pub fn handleKey(self: *Messages, event: kit.KeyEvent) kit.Action {
        if (self.current == .pages) return self.follow(self.pages.handleKey(event, &self.saved, self.file.io));
        // In Chat the draft has the keys first: while a word is spelled, every key is its own.
        if (self.current == .chat and self.edit(event) != .ignored) return .none;
        if (!event.down) {
            if (event.is(.space)) self.stopTalking();
            return .none;
        }
        if (event.is(.tab)) {
            self.switchView(if (self.current == .chat) .radio else .chat);
            if (self.current == .radio) self.is_old_voice = false;
            if (self.current == .chat and self.has_talked) self.reachExample();
            return .none;
        }
        // Ctrl and Alt are for shortcuts, such as Ctrl+Space for the input language.
        if (event.ctrl or event.alt) return .none;
        switch (self.current) {
            .chat => switch (event.key) {
                .character => {},
                .named => |named| switch (named) {
                    .esc => {
                        self.switchView(.pages);
                        self.pages.show(&self.saved);
                    },
                    // A held Enter has just opened the channel, confirmed the region or chosen a word.
                    .enter => if (!event.repeat) self.sendDraft(),
                    .up => self.scroll = @min(self.scroll + 1, self.totalLines() -| message_lines),
                    .down => self.scroll -|= 1,
                    else => {},
                },
            },
            .pages => {},
            .radio => if (event.is(.esc)) self.switchView(.chat) else if (event.is(.space) and !event.repeat) self.startTalking(),
        }
        return .none;
    }

    /// The system says the app left the front or came back. A turn ends when it leaves: the
    /// release of Space would go to another app.
    pub fn focused(self: *Messages, on: bool) void {
        if (!on) {
            self.stopTalking();
            self.pages.leave();
        }
        self.is_front = on;
        self.updateMicrophone();
    }

    /// Before the app ends: stops the programs of the sound.
    pub fn close(self: *Messages) void {
        self.pages.maker.close();
        self.pages.audio.close();
        if (self.sound) |sound| sound.close();
    }

    fn showsAudio(self: *const Messages) bool {
        return self.current == .pages and self.pages.page == .audio;
    }

    pub fn tickInterval(self: *const Messages) ?u32 {
        const has_speech = if (self.sound) |sound| sound.talker != null or sound.listener.isPlaying() else false;
        if (self.link) |*link| return @min(link.radio.lookAgainMs(self.now_ms), @as(u32, if (has_speech) 20 else 50));
        if (has_speech) return 20;
        if (self.pages.maker.isRunning()) return 50;
        if (self.showsAudio()) if (self.pages.audio.tickInterval()) |interval| return interval;
        if (self.banner != null or self.notice != null) return 100;
        return null;
    }

    pub fn tick(self: *Messages, elapsed_ms: u32) void {
        self.now_ms += elapsed_ms;
        if (self.steady) |steady| self.now_ms = @max(self.now_ms - elapsed_ms, steady(self.file.io));
        self.tuneForView();
        if (self.peer) |peer| peer.tick(self.now_ms);
        _ = self.follow(self.pages.tick(&self.saved));
        if (self.showsAudio() and self.is_front) self.pages.audio.tick(elapsed_ms);
        if (self.link) |*link| {
            if (self.clock) |clock| link.clock_s = std.math.cast(u32, clock(self.file.io)) orelse 0;
            link.update(self.now_ms);
            while (link.nextEvent()) |event| self.apply(event);
            self.watchRadio(link);
        }
        self.talkFor(elapsed_ms);
        // After what is said already, which may be a warning.
        if (self.has_dropped_turn and self.notice == null) {
            self.has_dropped_turn = false;
            self.say(turn_dropped, .{});
        }
        if (self.sound) |sound| sound.listener.tick(elapsed_ms);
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
    fn messageLine(self: *const Messages, ui: *kit.Ui, columns: usize, index: usize, start: usize, end: usize) *kit.ui.Element {
        const shown = self.message(index);
        const mark: []const u8 = if (end < shown.len) "" else switch (shown.status) {
            .waiting => "Wait",
            .sending => "Sending",
            .sent => "Sent",
            .delivered => "OK",
            .no_reply => "No Reply",
            .cut_off => "Cut Off",
            .failed => "Fail",
            .received => if (shown.is_old) "Old" else if (shown.signal_dbm) |dbm| ui.print("{d} dBm", .{dbm}) else "",
        };
        return ui.row().gap(.large).alignment(.center).children(.{
            ui.text(if (start > 0) "" else senderOf(shown)).width(@intCast(columns * cell_width)),
            ui.text(shown.text()[start..end]).grow().color(.name),
            ui.text(mark).font(.small).color(if (shown.status == .failed or shown.status == .no_reply or shown.status == .cut_off or shown.is_old) .highlight else .text),
        });
    }

    /// What an empty Public says about the official app: its name and version, and what to do there.
    ///
    /// The radio always listens somewhere, also before the user has said where the device is. That place is a guess, and SubG Chat
    /// would answer by itself with the setting for it. So a setting is only named for a region that the user has chosen or confirmed.
    fn describeOfficial(self: *const Messages, buffer: *[160]u8) [2][]const u8 {
        const link = &self.link.?;
        const app: airtime.Official = .of(link.kind);
        const chosen: ?airtime.Region = link.region orelse if (self.chose_to_listen) link.listens_in else null;
        const place = chosen orelse return .{
            std.fmt.bufPrint(buffer, "Anyone nearby can read this, also with the official app {s} {s} or newer.", .{ app.name, app.first_version }) catch unreachable,
            "What to set there depends on where you are. Press Enter for your region.",
        };
        const setting = place.officialSetting(link.kind);
        // The name of the region and the conditions for amateurs need more room than the others.
        if (place == .north_america_amateur) return if (link.region != null) .{
            std.fmt.bufPrint(buffer, "Anyone can read this, also in the app {s} {s} or newer, set to {s}.", .{ app.name, app.first_version, setting }) catch unreachable,
            place.officialAdvice(link.kind),
        } else .{
            std.fmt.bufPrint(buffer, "You only listen, also to the app {s} {s} or newer, set to {s}.", .{ app.name, app.first_version, setting }) catch unreachable,
            place.officialAdviceToListener(link.kind),
        };
        if (link.region != null) return .{
            std.fmt.bufPrint(buffer, "Anyone nearby can read this, also with the official app {s} {s} or newer, set to {s}.", .{ app.name, app.first_version, setting }) catch unreachable,
            place.officialAdvice(link.kind),
        };
        return .{
            std.fmt.bufPrint(buffer, "You only listen in {s}, also to the official app {s} {s} or newer, set to {s}.", .{ place.label(), app.name, app.first_version, setting }) catch unreachable,
            place.officialAdviceToListener(link.kind),
        };
    }

    /// The lines of the conversation in view: the newest at the bottom, less those scrolled
    /// past. A short conversation starts at the top.
    fn conversation(self: *const Messages, ui: *kit.Ui) *kit.ui.Element {
        const column = ui.column().grow().gap(.small).paddingX(.small);
        if (self.totalLines() == 0) {
            if (self.link == null) return column.children(.{
                ui.text(self.problem_title).color(.text),
                // Closer than usual, as a missing permission takes four lines.
                ui.text(self.problem orelse "Put on the LoRa Cap or the CC1101 Cap.").wrap().color(.name),
            });
            _ = column.child(ui.text("There are no texts yet."));
            if (self.channel() != channels.open_id) return column.child(ui.text("Only members can read this channel."));
            // An older one is on another frequency, and nothing else would tell why it stays silent.
            var buffer: [160]u8 = undefined;
            const about, const advice = self.describeOfficial(&buffer);
            _ = column.child(ui.text(ui.keepBytes(about)).wrap());
            return column.child(ui.text(advice).wrap().color(.highlight));
        }
        var lines: [message_lines]*kit.ui.Element = undefined;
        var row: usize = @min(message_lines, self.totalLines() -| self.scroll);
        const shown = row;
        var skip = self.scroll;
        const sender_columns = self.senderColumns();
        const text_columns = self.textColumns();
        var index = self.total;
        while (index > self.oldest() and row > 0) {
            index -= 1;
            if (!self.isShown(index)) continue;
            const text = self.message(index).text();
            var ends: [public.max_text + 1]usize = undefined;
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
                lines[row] = self.messageLine(ui, sender_columns, index, line_start, ends[line]);
            }
        }
        for (lines[0..shown]) |line| _ = column.child(line);
        return column;
    }

    /// What the line above the draft says when there is no notice.
    fn chatLabel(self: *const Messages, ui: *kit.Ui) []const u8 {
        if (self.isStopped()) return "Radio Stopped: Press Enter";
        if (self.isPeerTalking()) return ui.print("{s} is talking.", .{self.nameOf(self.peer_talking)});
        if (self.scroll > 0) return "Older Texts";
        if (self.needsRegion()) return if (self.unconfirmed() != null) confirm_region else choose_region;
        // The name goes out with the text, so it is on the screen before the first one.
        const name = self.saved.name.get();
        return if (self.channel() == channels.open_id and name.len > 0) ui.print("You Write as {s}", .{name}) else "Text Entry";
    }

    fn chat(self: *const Messages, ui: *kit.Ui) void {
        const label = if (self.notice) |*notice| notice.bytes[0..notice.len] else self.chatLabel(ui);
        ui.add(.{
            self.conversation(ui),
            ui.row().paddingX(.small).children(.{
                ui.text(label).ellipsis().grow().color(.highlight),
                // Bytes, not characters: a Chinese character takes three.
                ui.textf("{d}/{d} B", .{ self.draftText().len, self.textLimit() }),
            }),
            ui.input(&self.draft, ui.print("{s} >", .{self.saved.nameOf(self.channel())})),
        });
    }

    /// Why there is no voice, if there is a radio to use it with.
    fn voiceProblem(self: *const Messages) ?voices.Problem {
        const sound = self.sound orelse return null;
        const link = if (self.link) |*link| link else return null;
        return if (link.hasVoice()) sound.problem() else null;
    }

    /// Who has the channel, the time left to talk, and how loud the turn is, in a box.
    fn statusBox(self: *const Messages, ui: *kit.Ui) *kit.ui.Element {
        const link = if (self.link) |*link| link else null;
        var loudness: voices.Loudness = .{};
        // What went wrong with the sound of this turn.
        var trouble: ?[]const u8 = null;
        if (self.sound) |sound| {
            if (sound.talker) |*talker| {
                loudness = talker.loudness;
                if (talker.lost > 0) trouble = ui.print("{d} Lost", .{talker.lost});
            } else if (sound.listener.isPlaying()) {
                loudness = sound.listener.loudness;
                trouble = if (sound.listener.output.kind() == .none) "No Speaker" else if (sound.listener.lost > 0) ui.print("{d} Lost", .{sound.listener.lost}) else if (self.peer_signal_dbm) |dbm| ui.print("{d} dBm", .{dbm}) else null;
            } else if (self.isPeerTalking() and !sound.has_codec) trouble = "Needs codec2";
        }
        var line: *kit.ui.Element = undefined;
        if (self.talk_ms) |talk_ms| {
            const left = talk_limit_ms -| talk_ms;
            line = ui.textf("Talking / {d}.{d} s Left", .{ left / 1000, left / 100 % 10 }).color(.highlight);
        } else if (self.notice) |*notice| {
            line = ui.text(notice.bytes[0..notice.len]).color(.highlight);
        } else if (link == null) {
            line = ui.text("No Radio").color(.name);
        } else if (link.?.is_stopped) {
            line = ui.text("Radio Stopped: Press Space").color(.highlight);
        } else if (self.isPeerTalking() or (self.sound != null and self.sound.?.listener.isPlaying())) {
            line = ui.text(if (self.is_old_voice) "Old Speech: Is It a Copy?" else ui.print("Listening / {s}", .{self.nameOf(self.peer_talking)})).color(.highlight);
        } else if (!link.?.hasVoice()) {
            line = ui.text(too_slow).color(.name);
        } else if (self.voiceProblem()) |problem| {
            line = ui.text(problem.title).color(.name);
        } else if (link.?.radio.channelBusy(self.now_ms) catch true) {
            line = ui.text("Channel Busy").color(.name);
        } else line = ui.text(if (link.?.bothOpenTalk(self.channel())) "Ready / Both Open Talk" else "Ready").color(.name);
        return ui.column().paddingX(.medium).paddingY(.small).gap(.small).background(.tile).corners(.main).children(.{
            ui.row().alignment(.center).children(.{
                line.ellipsis().grow(),
                if (trouble) |text| ui.text(text).font(.small) else null,
            }),
            ui.paint(loudness, drawLoudness).height(18).fillWidth(),
        });
    }

    /// The incoming text over the readings: who sent it, the start of it and the time left.
    fn bannerBox(self: *const Messages, ui: *kit.Ui, banner: Banner) ?*kit.ui.Element {
        if (banner.message < self.oldest()) return null;
        const shown = self.message(banner.message);
        return ui.column().grow().gap(.medium).padding(.medium).background(.tile).borderTop(.highlight).children(.{
            ui.row().children(.{ ui.textf("New Text / {s}", .{senderOf(shown)}).color(.highlight), ui.spacer(), ui.text("Tab: Chat") }),
            ui.text(shown.text()).ellipsis().color(.name),
            ui.spacer(),
            ui.paint(TimeLeft{ .left_ms = banner.left_ms }, drawTimeLeft).height(2).fillWidth(),
        });
    }

    fn radio(self: *const Messages, ui: *kit.Ui) void {
        var buffers: [2][32]u8 = undefined;
        const has_voice = if (self.link) |*link| link.hasVoice() else true;
        // What the next thing to send takes.
        const next_us = if (self.link) |*link| (if (has_voice) link.voiceAirtimeUs() else link.textAirtimeUs(self.channel(), 1)) else 0;
        const budget: []const u8 = if (self.link) |*link| text: {
            const place = link.region orelse break :text if (self.unconfirmed() == null) "Region Not Chosen" else "Region Not Confirmed";
            if (!place.hasLimit()) break :text "No App Limit";
            const left = link.budget.remaining(self.now_ms);
            if (left < next_us) break :text "Spent";
            break :text formatTenths(&buffers[1], left / 100_000, "s Left");
        } else "--";
        const has_draft = self.draftText().len > 0;
        const rows = [_][2][]const u8{
            .{ "Channel", self.saved.nameOf(self.channel()) },
            .{ "Voice", if (self.link == null) "--" else if (has_voice) ui.print("{d}.{d} ms / {d} ms", .{ next_us / 1000, next_us / 100 % 10, codec.packet_ms }) else "Texts Only" },
            .{ "Airtime", ui.keepBytes(budget) },
            .{ "Talk Limit", if (has_voice) ui.print("{d} s a Turn", .{talk_limit_ms / 1000}) else "--" },
            .{ "Messages", if (has_draft) "Draft Saved" else "No Draft" },
        };
        const readings = ui.column().grow().gap(.tiny).paddingX(.small).justify(.between);
        for (rows, 0..) |row, index| {
            // Without voice its airtime says little: what to do about it takes that place.
            if (index == 1) if (self.voiceProblem()) |problem| {
                _ = readings.child(ui.row().children(.{ ui.text(row[0]), ui.spacer(), ui.text(problem.detail).font(.small).color(.highlight) }));
                continue;
            };
            const value = ui.text(row[1]).color(if (index == 4 and has_draft) .highlight else .name);
            _ = readings.child(ui.row().children(.{ ui.text(row[0]), ui.spacer(), value }));
        }
        // The banner takes the place of the readings, below the status, which stays in view.
        const banner = if (self.banner) |shown| self.bannerBox(ui, shown) else null;
        ui.add(.{ self.statusBox(ui), banner orelse readings });
    }

    pub fn view(self: *const Messages, ui: *kit.Ui) void {
        switch (self.current) {
            .chat => {
                // The radio, who can read the channel and the input language fit with every radio. The name wouldn't, so it is
                // in front of the draft, where no notice hides it.
                ui.title(ui.print("{s} / {s} {s}", .{ airtime.titleOf(self.kind()), opennessOf(self.channel()), self.draft.language().label() }));
                ui.hints(&.{ .{ .key = "Ent", .action = if (self.isStopped()) "Try Again" else if (self.needsRegion()) "Region" else "Send" }, .{ .key = "Tab", .action = "Talk" }, .{ .key = "Esc", .action = "Channels" } });
                if (self.totalLines() > message_lines) ui.help(&.{.{ .key = "Fn+F/X", .action = "Scroll" }});
                ui.help(&.{.{ .key = "Ctrl+Spc", .action = "Input Language" }});
                self.chat(ui);
            },
            .radio => {
                const openness = opennessOf(self.channel());
                ui.title(if (self.kind()) |found| ui.print("{s} Talk / {s}", .{ airtime.titleOf(found), openness }) else ui.print("Talk / {s}", .{openness}));
                ui.hints(&.{ .{ .key = "Tab", .action = "Chat" }, .{ .key = "Spc", .action = if (self.isStopped()) "Try Again" else if (self.talk_ms != null) "Release" else "Hold to Talk" } });
                self.radio(ui);
            },
            .pages => ui.submit(self.pages.view(ui.builder(), self.kind(), &self.saved, self.region(), self.unconfirmed(), Unread{ .app = self }, if (self.notice) |*notice| notice.bytes[0..notice.len] else null)),
        }
    }

    /// The whole frame, for the snapshots, which draw Messages outside the runtime.
    pub fn render(self: *const Messages, canvas: *kit.Canvas, context: kit.Context) void {
        kit.ui.draw(self, canvas, context);
    }

    /// Whether every part has its room on the screen now, for the tests.
    pub fn fits(self: *const Messages) bool {
        const Screen = struct {
            var canvas: kit.Canvas = .{};
        };
        const theme = kit.BuiltInTheme.default.load();
        var ui: kit.Ui = .begin(&Screen.canvas, .{ .theme = &theme, .status = .{} });
        self.view(&ui);
        ui.end();
        return ui.problem == null and !ui.overflowed;
    }

    /// Puts the app in the state of a design sketch, for the pictures of the documents. The
    /// radio is simulated and hears nothing.
    pub fn showExample(self: *Messages, example: Example) void {
        example_air = .{};
        example_radio = .init(.{ .memory = .{ .air = &example_air, .side = 0 } }, .{}, 1);
        // Europe has a limit for the airtime, so it shows more.
        const place: airtime.Region = if (example == .sub_ghz or example == .public_empty) .north_america else .europe;
        const options: links.Options = .{ .kind = if (example == .sub_ghz) .sub_ghz else .lora, .region = place, .seed = 1 };
        self.* = .{ .link = .init(.{ .simulated = &example_radio }, 0xA11C, options, 60_000), .now_ms = 60_000, .saved = .{ .region = place, .name = .init("Grace") } };
        for ([_][]const u8{ "Friends", "Family" }, 1..) |name, byte| _ = self.saved.add(saved_file.example(name, @intCast(byte)));
        if (example != .public and example != .public_empty and example != .sub_ghz) self.saved.current = self.saved.joined[0].id();
        self.joinAll();
        for ([_][]const u8{ "Are you there?", "Waiting at the gate.", "Bring the spare battery." }, 1..) |text, sequence| {
            var received: Message = .{ .channel = self.channel(), .mine = false, .sender = 0x5A44, .name = .init("Ada"), .sequence = @intCast(sequence), .status = .received, .signal_dbm = -100 + 4 * @as(i16, @intCast(sequence)), .bytes = undefined, .len = text.len };
            @memcpy(received.bytes[0..text.len], text);
            _ = self.add(received);
        }
        self.draft.setText("Got it");
        switch (example) {
            .chat => {},
            .public_empty => {
                self.total = 0;
                self.draft.setText("");
            },
            .public, .sub_ghz => {
                // One without a name, and an answer.
                self.history[1].name = .{};
                self.history[2] = .{ .mine = true, .sender = 0xA11C, .sequence = 3, .status = if (example == .public) .sent else .delivered, .bytes = self.history[2].bytes, .len = self.history[2].len };
            },
            .channels, .add_channel, .name, .region, .audio => {
                self.switchView(.pages);
                self.pages.show(&self.saved);
                self.history[2].channel = self.saved.joined[1].id();
                self.history[2].is_read = false;
                if (example == .name) self.pages.askName(&self.saved);
                if (example == .region) self.pages.askRegion(null, false, false);
                if (example == .audio) self.pages.openAudio(.{ .app = .messages });
                if (example == .add_channel) {
                    self.pages.page = .form;
                    self.pages.form.control(.name).setText("Hiking");
                    self.pages.form.control(.password).setText("four random words");
                    self.pages.form.focus = .password;
                }
            },
            .talking => {
                self.current = .radio;
                self.sound = &example_sound;
                self.talk_ms = 2000;
                example_sound.showTurn(.talking, self.talk_ms.?);
            },
            .listening => {
                self.current = .radio;
                self.sound = &example_sound;
                self.peer_talking = 0x5A44;
                self.peer_talking_until_ms = self.now_ms + links.voice_timeout_ms;
                example_sound.showTurn(.listening, 3400);
            },
            .no_codec => {
                self.current = .radio;
                self.sound = &example_sound;
                example_sound.showTurn(.no_codec, 0);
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
var test_sounds: [2]voices.Sound = undefined;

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

/// A microphone that hears a tone, a stand-in for the codec, and a speaker that is off.
fn setUpSound(app: *Messages, sound: *voices.Sound) void {
    sound.init(std.testing.io, .{ .kind = .imitation, .input = "tone:220" }, .{ .io = std.testing.io, .rate = codec.rate, .choice = .off });
    app.sound = sound;
}

/// Two copies of the app that hear each other. Both are in Friends, and use it.
fn setUpPairWith(kind: airtime.Kind, settings: ?airtime.Settings, faults: sim.Faults, seed: u64) void {
    test_air = .{};
    test_radios = sim.pair(&test_air, faults, seed);
    for (&test_apps, &test_radios, &test_sounds, [_]u16{ 0xA11C, 0x5A44 }, 0..) |*app, *radio, *sound, id, side| {
        app.* = .{ .link = .init(.{ .simulated = radio }, id, .{ .kind = kind, .region = .europe, .settings = settings, .seed = seed + side }, 0) };
        _ = app.saved.add(saved_file.example("Friends", 1));
        app.saved.current = app.saved.joined[0].id();
        app.joinAll();
        app.tick(20);
        setUpSound(app, sound);
    }
}

fn setUpPair(faults: sim.Faults, seed: u64) void {
    setUpPairWith(.lora, null, faults, seed);
}

fn runPair(ms: u32) void {
    var elapsed: u32 = 0;
    while (elapsed < ms) : (elapsed += 20) for (&test_apps) |*app| app.tick(20);
}

fn expectEachOnce(app: *const Messages) !void {
    for (app.oldest()..app.total) |first| {
        const a = app.message(first);
        if (a.mine or a.sender == 0) continue;
        for (first + 1..app.total) |second| {
            const b = app.message(second);
            try std.testing.expect(b.mine or a.sender != b.sender or a.sequence != b.sequence);
        }
    }
}

test "Audio is the last row of Channels, and Messages alone follows its choices" {
    const io = std.testing.io;
    var directory = std.testing.tmpDir(.{});
    defer directory.cleanup();
    var path_buffer: [128]u8 = undefined;
    const path = try std.fmt.bufPrint(&path_buffer, ".zig-cache/tmp/{s}/settings.conf", .{directory.sub_path});
    try directory.dir.writeFile(io, .{ .sub_path = "settings.conf", .data = "audio-output headphones\nrecorder-input headset\n" });
    setUpPair(.{}, 7);
    const app = &test_apps[0];
    for ([_]*kit.audio.Choices{ &test_sounds[0].choices, &test_sounds[0].listener.choices }) |choices| choices.path = path;
    for ([_]kit.BuiltInTheme{ .default, .orange }, [_]Choice{ .headphones, .{ .device = kit.audio_choice.Device.init("alsa_output.platform-3f902000.hdmi.hdmi-stereo", "Desk Screen").? } }) |built_in, expected| {
        const theme = built_in.load();
        app.switchView(.pages);
        app.pages.show(&app.saved);
        // Up from the first row goes to the last.
        app.pages.rows.selected = app.saved.count + 4;
        _ = press(app, .{ .named = .enter });
        try std.testing.expectEqual(pages.Page.audio, app.pages.page);
        try std.testing.expect(app.fits());
        _ = press(app, .{ .character = 'x' });
        _ = press(app, .{ .named = .enter });
        app.tick(100);
        app.render(&test_canvas, .{ .theme = &theme, .status = .{} });
        try std.testing.expectEqual(expected, test_sounds[0].choices.picked(.output).app);
        // The input is a list of its own, which still follows the system.
        _ = press(app, .{ .character = 'c' });
        app.render(&test_canvas, .{ .theme = &theme, .status = .{} });
        try std.testing.expectEqual(kit.audio_choice.Side.input, app.pages.audio.side);
        try std.testing.expectEqual(Choice.system, test_sounds[0].choices.picked(.input).app);
        try std.testing.expectEqual(.none, press(app, .{ .named = .esc }));
        try std.testing.expectEqual(pages.Page.list, app.pages.page);
    }
    const saved = kit.settings.load(io, path);
    try std.testing.expect(saved.audio_output == .headphones and saved.recorder_input == .headset);
    // A turn that comes in now plays there, and the leveler looks there too.
    const listener = &test_sounds[0].listener;
    try listener.begin(.{ .sender = 2, .session = 1 }, 0);
    defer listener.stop();
    try std.testing.expectEqualStrings("alsa_output.platform-3f902000.hdmi.hdmi-stereo", listener.output.picked.target(.output).?);
    try std.testing.expectEqualStrings("alsa_output.platform-3f902000.hdmi.hdmi-stereo", listener.route.picked.target(.output).?);
}

const Choice = kit.audio_choice.Choice;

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
    // Letters and Enter don't touch the draft in Talk.
    typeText(app, "xyz");
    _ = press(app, .{ .named = .enter });
    _ = press(app, .{ .named = .tab });
    try std.testing.expectEqualStrings("Got it", app.draftText());
    _ = press(app, .{ .named = .backspace });
    try std.testing.expectEqualStrings("Got i", app.draftText());
    _ = press(app, .{ .named = .tab });
    try std.testing.expectEqual(kit.Action.none, press(app, .{ .named = .esc }));
    try std.testing.expectEqual(View.chat, app.current);
    try std.testing.expectEqual(kit.Action.none, press(app, .{ .named = .esc }));
    try std.testing.expectEqual(View.pages, app.current);
    try std.testing.expectEqual(kit.Action.quit, press(app, .{ .named = .esc }));
    _ = press(app, .{ .named = .enter });
    try std.testing.expectEqual(View.chat, app.current);
    // Without a radio the draft stays and a notice says why.
    _ = press(app, .{ .named = .enter });
    try std.testing.expectEqualStrings("Got i", app.draftText());
    try std.testing.expect(app.notice != null);
}

test "every notice fits beside the byte count of a full draft" {
    // The width inside the margins, which the notice and the count share.
    const width = 303 - kit.mono.measure("120/120 B");
    for ([_][]const u8{ no_radio, radio_failed, old_text, too_long, private_paused, public_paused, texts_paused, public_waits, private_waits, talk_waits, needs_call_sign, "New Text in Public (Private)", outbox_full, airtime_failed, airtime_unanswered, codec_stopped, radio_works, radio_still_fails, confirm_region, choose_region, region_changed, only_listens, listens_unsaved, listens_once, keep_away, keep_away_unsaved, region_unsaved, old_region_stays, record_failed, turn_dropped, settings_unread, settings_kept, "This couldn't be saved.", "Radio Stopped: Press Enter", "You Write as Name of 10", "Voice needs codec2.", "Wait 61 min for airtime.", "A text holds 120 bytes." }) |notice| {
        try std.testing.expect(kit.mono.measure(notice) <= width);
    }
    try std.testing.expect(std.mem.indexOf(u8, outbox_full, std.fmt.comptimePrint(" {d} ", .{links.max_outgoing})) != null);
}

test "the longest mark fits beside a full line" {
    const gaps = 2 * kit.ui.Space.large.pixels();
    try std.testing.expect(@as(i32, line_columns * cell_width) + gaps + kit.small.measure("No Reply") <= 304);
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
    _ = app.handleKey(.{ .key = .{ .named = .esc }, .down = true });
    try std.testing.expectEqual(View.pages, app.current);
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
    try std.testing.expectEqualStrings("A text holds 120 bytes.", app.notice.?.bytes[0..app.notice.?.len]);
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
    setUpPair(.{ .loss_percent = 20, .late_ms = 300, .busy_percent = 5 }, 0x7e58);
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
            try std.testing.expect(sent.status == .delivered or sent.status == .no_reply);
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

test "two texts in Talk: the newer banner expires without stopping talk, and both stay in Chat" {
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
    try std.testing.expect(app.talk_ms != null);
    runPair(banner_ms);
    try std.testing.expect(app.banner == null);
    try std.testing.expect(app.talk_ms != null);
    try std.testing.expect(other.now_ms < other.peer_talking_until_ms);
    release(app, .{ .named = .space });
    try std.testing.expect(app.talk_ms == null);
    // The rest of the last packet, its time on air, and one that waited before it.
    runPair(200);
    try std.testing.expect(other.now_ms >= other.peer_talking_until_ms);
    try std.testing.expectEqual(2, app.received_total);
    // The other side can't talk over a peer.
    _ = press(other, .{ .named = .tab });
    _ = press(app, .{ .named = .space });
    // It knows once the first packet is spoken and sent.
    runPair(250);
    _ = press(other, .{ .named = .space });
    try std.testing.expect(other.talk_ms == null);
    try std.testing.expect(other.notice != null);
}

test "a turn ends at the talk limit" {
    setUpPair(.{}, 0x7a1c);
    const app = &test_apps[0];
    _ = press(app, .{ .named = .tab });
    _ = press(app, .{ .named = .space });
    runPair(talk_limit_ms + 100);
    try std.testing.expect(app.talk_ms == null);
    // About one frame every 160 ms.
    const used = app.link.?.budget.used(app.now_ms);
    const frame_us = app.link.?.voiceAirtimeUs();
    const frames = talk_limit_ms / codec.packet_ms;
    try std.testing.expect(used > (frames - 3) * frame_us and used < (frames + 3) * frame_us);
    // Space is still held: its repeats don't start another turn, a new press does.
    _ = app.handleKey(.{ .key = .{ .named = .space }, .down = true, .repeat = true });
    try std.testing.expect(app.talk_ms == null);
    release(app, .{ .named = .space });
    _ = press(app, .{ .named = .space });
    try std.testing.expect(app.talk_ms != null);
}

test "the tour's example is done when Tab goes back to Chat after a talk, and only then" {
    defer setExample("") catch {};
    for ([_][]const u8{ example_name, "store-code", "" }) |example| {
        try setExample(example);
        setUpPair(.{}, 0x70a2);
        const app = &test_apps[0];
        // To Talk and back without a talk.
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
    try expectHelp(app, "Ctrl+Spc");
    for (0..message_lines) |_| {
        typeText(app, "More");
        _ = press(app, .{ .named = .enter });
    }
    try expectHelp(app, "Fn+F/X");
}

test "a turn ends when the app leaves the front" {
    setUpPair(.{}, 0xf0c5);
    const app = &test_apps[0];
    _ = press(app, .{ .named = .tab });
    _ = press(app, .{ .named = .space });
    runPair(500);
    try std.testing.expect(app.talk_ms != null);
    app.focused(false);
    try std.testing.expect(app.talk_ms == null);
    // No more speech goes out, and the peer has the channel free again.
    runPair(100);
    const used = app.link.?.budget.used(app.now_ms);
    runPair(1000);
    try std.testing.expectEqual(used, app.link.?.budget.used(app.now_ms));
    try std.testing.expect(test_apps[1].now_ms >= test_apps[1].peer_talking_until_ms);
    app.focused(true);
    try std.testing.expect(app.talk_ms == null);
}

/// The loudest sample of the turn that an app has heard.
fn heardPeak(app: *const Messages) u16 {
    return std.mem.max(u16, &app.sound.?.listener.loudness.peaks);
}

test "speech goes from one copy to the other, also through a bad link, and is never kept" {
    for ([_]sim.Faults{ .{}, .{ .loss_percent = 15, .late_ms = 60, .busy_percent = 5 } }, 0..) |faults, index| {
        setUpPair(faults, 0x5eec);
        const app = &test_apps[0];
        const other = &test_apps[1];
        _ = press(app, .{ .named = .tab });
        // Before Space nothing goes out, though the microphone hears.
        runPair(500);
        try std.testing.expectEqual(0, app.link.?.budget.used(app.now_ms));
        _ = press(app, .{ .named = .space });
        runPair(1500);
        // The other copy still shows Chat, and sounds: it is a two-way radio.
        try std.testing.expectEqual(View.chat, other.current);
        try std.testing.expect(other.isPeerTalking() and other.sound.?.listener.isPlaying());
        renderBoth(other);
        _ = press(other, .{ .named = .tab });
        renderBoth(other);
        runPair(1500);
        release(app, .{ .named = .space });
        runPair(2000);
        const listener = &other.sound.?.listener;
        try std.testing.expect(!listener.isPlaying() and !other.isPeerTalking());
        try std.testing.expect(heardPeak(other) > 11_000);
        if (index == 0) try std.testing.expectEqual(0, listener.lost + listener.late) else try std.testing.expect(listener.lost > 0);
        try std.testing.expectEqual(0, app.total + other.total);
        try std.testing.expectEqual(null, app.sound.?.talker);
    }
}

test "speech stays in its channel, and goes on when the listener is back in the same turn" {
    for ([_]airtime.Kind{ .lora, .sub_ghz }) |radio_kind| for ([_]bool{ false, true }) |leaves| {
        errdefer std.debug.print("{t}, leaves {}\n", .{ radio_kind, leaves });
        setUpPairWith(radio_kind, null, .{}, 0x5a7e);
        const app = &test_apps[0];
        const other = &test_apps[1];
        const friends = other.channel();
        for (&test_apps) |*each| each.switchView(.radio);
        runPair(500);
        _ = press(app, .{ .named = .space });
        runPair(1500);
        const listener = &other.sound.?.listener;
        try std.testing.expect(other.isPeerTalking() and listener.isPlaying() and heardPeak(other) > 11_000);
        if (leaves) {
            const kept = other.saved.joined[0];
            other.saved.remove(0);
            other.channelsChanged();
            _ = other.saved.add(kept);
        } else other.openChannel(channels.open_id);
        other.switchView(.radio);
        // Not one sample more, also not from the codec or the player.
        try std.testing.expect(!other.isPeerTalking() and !listener.isPlaying());
        const decoded = listener.decoded;
        runPair(700);
        try std.testing.expect(!other.isPeerTalking() and !listener.isPlaying());
        try std.testing.expectEqual(decoded, listener.decoded);
        other.openChannel(friends);
        other.switchView(.radio);
        runPair(1500);
        try std.testing.expect(other.isPeerTalking() and listener.isPlaying() and heardPeak(other) > 11_000);
        try std.testing.expectEqual(0, listener.late);
        release(app, .{ .named = .space });
        runPair(2000);
        try std.testing.expect(!other.isPeerTalking() and !listener.isPlaying());
    };
}

test "nothing that the microphone heard before Space went down is sent, and the rest is" {
    if (@import("builtin").os.tag == .windows) return error.SkipZigTest;
    const Way = enum { nothing_new, half_a_sample, recorder_hung, recorder_late, speech };
    const before = 30_000;
    for (std.enums.values(airtime.Kind)) |radio_kind| for ([_]bool{ true, false }) |is_open| for (std.enums.values(Way)) |way| {
        errdefer std.debug.print("{t}, open: {}, {t}\n", .{ radio_kind, is_open, way });
        setUpPairWith(radio_kind, null, .{}, 0x9b31);
        const app = &test_apps[0];
        const other = &test_apps[1];
        defer app.sound.?.close();
        if (is_open) for (&test_apps) |*each| each.openChannel(channels.open_id);
        for (&test_apps) |*each| _ = press(each, .{ .named = .tab });
        runPair(100);
        const microphone = try voices.pipeMicrophone(app.sound.?);
        const used = app.link.?.budget.used(app.now_ms);
        // It waits in the pipe, and the recorder brings the rest after Space is down.
        try voices.speak(microphone, 1280, before);
        const half = std.mem.toBytes(std.mem.nativeToLittle(i16, before));
        if (way == .half_a_sample) try microphone.write(half[0..1]);
        _ = press(app, .{ .named = .space });
        if (way == .half_a_sample) try microphone.write(half[1..]);
        if (way == .recorder_late) runPair(200);
        try voices.speak(microphone, if (way == .recorder_hung) 5000 else 800, before);
        runPair(140);
        if (way == .speech) {
            for (0..40) |_| {
                try voices.speak(microphone, 160, 5000);
                runPair(20);
            }
            // The end of the last word comes just before the release.
            try voices.speak(microphone, 160, 9000);
        }
        release(app, .{ .named = .space });
        // What is said after it is nobody's business either.
        try voices.speak(microphone, 1280, before);
        runPair(3000);
        try std.testing.expectEqual(null, app.sound.?.talker);
        try std.testing.expectEqual(way == .speech, app.has_talked);
        try std.testing.expectEqual(way == .speech, app.link.?.budget.used(app.now_ms) > used);
        try std.testing.expectEqual(@as(u16, if (way == .speech) 9000 else 0), heardPeak(other));
        try std.testing.expect(!other.isPeerTalking());
    };
}

/// The second app hears one channel and is in no other, with Talk open.
fn listenAlone(name: []const u8, byte: u8) void {
    const other = &test_apps[1];
    other.saved = .{};
    if (byte > 0) {
        _ = other.saved.add(saved_file.example(name, byte));
        other.saved.current = other.saved.joined[0].id();
    }
    other.joinAll();
    other.switchView(.radio);
}

test "the end of a turn reaches the people it was for, or nobody" {
    const Way = enum { stays, opens_chat, opens_public, opens_project, leaves_channel, changes_region, only_listens };
    const Listener = struct { name: []const u8, byte: u8 };
    for (std.enums.values(airtime.Kind)) |radio_kind| for (std.enums.values(Way)) |way| for ([_]Listener{ .{ .name = "Friends", .byte = 1 }, .{ .name = "Project", .byte = 2 }, .{ .name = "", .byte = 0 } }) |who| {
        errdefer std.debug.print("{t}, {t}, a listener in '{s}'\n", .{ radio_kind, way, who.name });
        setUpPairWith(radio_kind, null, .{}, 0x9b30);
        const app = &test_apps[0];
        _ = app.saved.add(saved_file.example("Project", 2));
        app.joinAll();
        listenAlone(who.name, who.byte);
        _ = press(app, .{ .named = .tab });
        runPair(100);
        // Nothing can go out while Space is down.
        test_radios[0].faults.busy_percent = 100;
        _ = press(app, .{ .named = .space });
        runPair(160);
        release(app, .{ .named = .space });
        runPair(20);
        var is_said = false;
        const keys: []const @FieldType(kit.KeyEvent, "key") = switch (way) {
            .stays, .changes_region, .only_listens => &.{},
            .opens_chat => &.{.{ .named = .tab }},
            .opens_public => &.{ .{ .named = .esc }, .{ .named = .esc }, .{ .named = .up }, .{ .named = .enter }, .{ .named = .tab } },
            .opens_project => &.{ .{ .named = .esc }, .{ .named = .esc }, .{ .named = .down }, .{ .named = .enter }, .{ .named = .tab } },
            .leaves_channel => &.{ .{ .named = .esc }, .{ .named = .esc }, .{ .named = .backspace }, .{ .character = 'c' }, .{ .named = .enter }, .{ .named = .enter }, .{ .named = .tab } },
        };
        for (keys) |key| {
            tap(app, key, false);
            runPair(40);
            is_said = is_said or std.mem.eql(u8, noticeOf(app), turn_dropped);
        }
        if (way == .changes_region) for (&test_apps) |*each| each.chooseRegion(.north_america);
        if (way == .only_listens) app.listenIn(.europe);
        runPair(20);
        test_radios[0].faults.busy_percent = 0;
        for (0..300) |_| {
            runPair(20);
            is_said = is_said or std.mem.eql(u8, noticeOf(app), turn_dropped);
        }
        // Only in a private channel over LoRa the radio stays as it is when Talk is closed.
        const goes_out = way == .stays or (way == .opens_chat and radio_kind == .lora);
        const is_heard = goes_out and who.byte == 1;
        try std.testing.expectEqual(is_heard, heardPeak(&test_apps[1]) > 0);
        try std.testing.expectEqual(goes_out, app.link.?.budget.used(app.now_ms) > 0);
        // Whatever isn't sent is said, also after the warnings of a new region.
        try std.testing.expectEqual(!goes_out, is_said);
        try std.testing.expectEqual(null, app.sound.?.talker);
    };
}

test "the peer says back what it heard" {
    setUpPair(.{}, 0xec40);
    const app = &test_apps[0];
    test_peer.init(&test_air, 0x5A44, .{ .region = .europe, .seed = 3 }, .{});
    test_peer.next_ms = std.math.maxInt(u64);
    app.peer = &test_peer;
    app.joinAll();
    _ = press(app, .{ .named = .tab });
    _ = press(app, .{ .named = .space });
    for (0..50) |_| app.tick(20);
    release(app, .{ .named = .space });
    for (0..100) |_| app.tick(20);
    try std.testing.expect(app.sound.?.listener.isPlaying());
    try std.testing.expect(heardPeak(app) > 11_000);
    renderBoth(app);
}

test "the microphone runs only while Talk is in front, and its sound is dropped until Space" {
    setUpPair(.{}, 0x311c);
    const app = &test_apps[0];
    const sound = app.sound.?;
    try std.testing.expectEqual(null, sound.microphone);
    _ = press(app, .{ .named = .tab });
    try std.testing.expect(sound.microphone != null);
    app.focused(false);
    try std.testing.expectEqual(null, sound.microphone);
    app.focused(true);
    try std.testing.expect(sound.microphone != null);
    _ = press(app, .{ .named = .tab });
    try std.testing.expectEqual(null, sound.microphone);
    // Without a region nothing may be sent, so it needs no microphone either.
    app.link.?.region = null;
    _ = press(app, .{ .named = .tab });
    try std.testing.expectEqual(null, sound.microphone);
}

/// As after a start of the device: the region is that of last time, and nobody has confirmed it.
fn unconfirm(app: *Messages, last: airtime.Region) void {
    app.saved.region = last;
    app.link.?.region = null;
    app.link.?.listens_in = last;
    app.link.?.tuned = null;
}

fn noticeOf(app: *const Messages) []const u8 {
    return if (app.notice) |*notice| notice.bytes[0..notice.len] else "";
}

test "after a start of the device it only listens until the user confirms the region" {
    setUpPair(.{}, 0x4e61);
    const app = &test_apps[0];
    const other = &test_apps[1];
    app.start = @splat('b');
    app.saved.choose(.europe, @splat('a'));
    unconfirm(app, .europe);
    // A text comes before the first key: it shows, and no answer goes out.
    typeText(other, "Hello");
    _ = press(other, .{ .named = .enter });
    runPair(8000);
    try std.testing.expectEqual(1, app.received_total);
    try std.testing.expectEqual(Status.no_reply, other.message(other.total - 1).status);
    try std.testing.expectEqual(0, app.link.?.budget.used(app.now_ms));
    renderBoth(app);
    // Its own text asks. The region of last time is selected, and Enter confirms it without sending.
    typeText(app, "Hi");
    _ = press(app, .{ .named = .enter });
    try std.testing.expectEqual(pages.Page.region, app.pages.page);
    try std.testing.expectEqual(.europe, app.pages.region.?);
    renderBoth(app);
    _ = press(app, .{ .named = .enter });
    try std.testing.expectEqual(View.chat, app.current);
    try std.testing.expectEqual(.europe, app.link.?.region.?);
    try std.testing.expectEqual(.europe, app.saved.regionSince(@splat('b')).?);
    try std.testing.expectEqualStrings("Hi", app.draftText());
    try std.testing.expectEqual(0, app.link.?.budget.used(app.now_ms));
    _ = press(app, .{ .named = .enter });
    runPair(3000);
    try std.testing.expectEqual(1, other.received_total);
    // From now on it answers.
    typeText(other, "Good");
    _ = press(other, .{ .named = .enter });
    runPair(3000);
    try std.testing.expectEqual(Status.delivered, other.message(other.total - 1).status);
}

test "L in Region only listens, for one who never chose a region and for one who has" {
    setUpPair(.{}, 0x4e65);
    const app = &test_apps[0];
    const other = &test_apps[1];
    app.start = @splat('b');
    app.link.?.region = null;
    app.saved.region = null;
    app.asked_region = .australia;
    typeText(app, "Hi");
    _ = press(app, .{ .named = .enter });
    try std.testing.expectEqual(pages.Page.region, app.pages.page);
    app.pages.region = null;
    app.pages.regions.selected = 0;
    // The first row is no place, for L as for Enter.
    _ = press(app, .{ .character = 'l' });
    try std.testing.expectEqual(View.pages, app.current);
    _ = press(app, .{ .character = 'x' });
    _ = press(app, .{ .character = 'x' });
    renderBoth(app);
    // A held L does it once, and never reaches the draft.
    _ = app.handleKey(.{ .key = .{ .character = 'l' }, .down = true });
    for (0..5) |_| _ = app.handleKey(.{ .key = .{ .character = 'l' }, .down = true, .repeat = true });
    release(app, .{ .character = 'l' });
    try std.testing.expectEqual(View.chat, app.current);
    try std.testing.expectEqualStrings(only_listens, noticeOf(app));
    try std.testing.expectEqual(.europe, app.unconfirmed().?);
    try std.testing.expectEqual(null, app.saved.regionSince(app.start));
    typeText(other, "Hello");
    _ = press(other, .{ .named = .enter });
    runPair(8000);
    try std.testing.expectEqual(1, app.received_total);
    try std.testing.expectEqual(Status.no_reply, other.message(other.total - 1).status);
    try std.testing.expectEqual(0, app.link.?.budget.used(app.now_ms));
    // Sending asks again, and says to stay away from the antenna.
    _ = press(app, .{ .named = .enter });
    try std.testing.expectEqual(pages.Page.region, app.pages.page);
    _ = press(app, .{ .named = .enter });
    try std.testing.expectEqual(.europe, app.link.?.region.?);
    try std.testing.expectEqualStrings(keep_away, noticeOf(app));
    try std.testing.expectEqual(.europe, app.saved.regionSince(app.start).?);
    // Who has allowed it can take that back, in Channels.
    _ = press(app, .{ .named = .enter });
    _ = press(app, .{ .named = .esc });
    app.pages.rows.selected = app.saved.count + 3;
    _ = press(app, .{ .named = .enter });
    _ = press(app, .{ .character = 'l' });
    try std.testing.expectEqual(pages.Page.list, app.pages.page);
    try std.testing.expectEqual(null, app.link.?.region);
    try std.testing.expectEqual(null, app.saved.regionSince(app.start));
    const used = app.link.?.budget.used(app.now_ms);
    runPair(8000);
    try std.testing.expectEqual(used, app.link.?.budget.used(app.now_ms));
    try std.testing.expectEqual(Status.failed, app.message(app.total - 1).status);
}

/// From Chat to the page Region, and L there.
fn chooseToListen(app: *Messages) void {
    _ = press(app, .{ .named = .esc });
    app.pages.rows.selected = app.saved.count + 3;
    _ = press(app, .{ .named = .enter });
    _ = press(app, .{ .character = 'l' });
}

test "L withdraws the permission also when the radio fails, and the text that waited stays unsent" {
    setUpPair(.{ .busy_percent = 100 }, 0x4e66);
    const app = &test_apps[0];
    app.start = @splat('b');
    app.saved.choose(.europe, app.start);
    typeText(app, "Late");
    _ = press(app, .{ .named = .enter });
    runPair(1500);
    test_radios[0].broken.tune = true;
    chooseToListen(app);
    runPair(20);
    try std.testing.expectEqualStrings(radio_failed, noticeOf(app));
    try std.testing.expectEqual(null, app.saved.regionSince(app.start));
    try std.testing.expectEqual(Status.failed, app.message(0).status);
    // Enter in Chat sets the radio up again, and nothing else.
    test_radios[0].broken = .{};
    for (&test_radios) |*radio| radio.faults.busy_percent = 0;
    app.openChannel(app.saved.joined[0].id());
    _ = press(app, .{ .named = .enter });
    try std.testing.expectEqualStrings(radio_works, noticeOf(app));
    runPair(8000);
    try std.testing.expectEqual(0, test_apps[1].received_total);
    try std.testing.expectEqual(0, app.link.?.budget.used(app.now_ms));
    typeText(app, "Hi");
    _ = press(app, .{ .named = .enter });
    try std.testing.expectEqual(pages.Page.region, app.pages.page);
}

test "a permission that can't be taken out of the settings says so, and that notice stays" {
    if (builtin.os.tag == .windows) return error.SkipZigTest;
    const io = std.testing.io;
    // Without this Linux only has a handle that can't change the permissions.
    var directory = std.testing.tmpDir(.{ .iterate = true });
    defer directory.cleanup();
    var buffer: [std.fs.max_path_bytes]u8 = undefined;
    const folder = buffer[0..try directory.dir.realPath(io, &buffer)];
    const path = try std.fs.path.join(std.testing.allocator, &.{ folder, "messages.conf" });
    defer std.testing.allocator.free(path);
    for ([_]bool{ true, false }) |may_write| {
        setUpPair(.{ .busy_percent = 100 }, 0x4e67);
        const app = &test_apps[0];
        app.start = @splat('b');
        app.file = .{ .io = io, .path = path };
        app.chooseRegion(.europe);
        try std.testing.expectEqualStrings(keep_away, noticeOf(app));
        try std.testing.expectEqual(.europe, app.file.load().regionSince(app.start).?);
        try directory.dir.setFilePermissions(io, "messages.conf", .fromMode(if (may_write) 0o600 else 0o400), .{});
        try directory.dir.setPermissions(io, .fromMode(0o555));
        defer directory.dir.setPermissions(io, .fromMode(0o755)) catch {};
        // Nothing stops root.
        if (app.file.save(&app.saved)) |_| return error.SkipZigTest else |_| {}
        // The file has this permission already.
        app.chooseRegion(.europe);
        try std.testing.expectEqualStrings(keep_away, noticeOf(app));
        app.switchView(.chat);
        typeText(app, "Late");
        _ = press(app, .{ .named = .enter });
        chooseToListen(app);
        // Also after the text that waited has failed.
        runPair(100);
        try std.testing.expectEqualStrings(if (may_write) listens_unsaved else listens_once, noticeOf(app));
        try std.testing.expectEqual(null, app.link.?.region);
        const kept = app.file.load();
        try std.testing.expectEqual(may_write, kept.regionSince(app.start) == null);
        // The channels are still there.
        try std.testing.expectEqual(1, kept.count);
        try directory.dir.setPermissions(io, .fromMode(0o755));
        try directory.dir.deleteFile(io, "messages.conf");
    }
}

test "settings that can't be read are said so, and no key replaces them" {
    if (builtin.os.tag == .windows) return error.SkipZigTest;
    const io = std.testing.io;
    var directory = std.testing.tmpDir(.{});
    defer directory.cleanup();
    var buffer: [std.fs.max_path_bytes]u8 = undefined;
    const path = try std.fmt.bufPrint(&buffer, ".zig-cache/tmp/{s}/messages.conf", .{directory.sub_path});
    var settings: saved_file.Saved = .{ .region = .europe };
    settings.chooseName("Grace");
    _ = settings.add(saved_file.example("Friends", 1));
    try (saved_file.File{ .io = io, .path = path }).save(&settings);
    var before_buffer: [4096]u8 = undefined;
    const before = try directory.dir.readFile(io, "messages.conf", &before_buffer);
    try directory.dir.setFilePermissions(io, "messages.conf", .fromMode(0), .{});
    // Nothing stops root.
    if ((saved_file.File{ .io = io, .path = path }).read()) |_| return error.SkipZigTest else |_| {}
    setUpPair(.{}, 0x4e70);
    const app = &test_apps[0];
    app.start = @splat('b');
    app.link.?.region = null;
    app.openSettings(.{ .io = io, .path = path });
    app.joinAll();
    try std.testing.expectEqualStrings(settings_unread, noticeOf(app));
    // Nobody has confirmed a region, so nothing goes out.
    try std.testing.expect(app.needsRegion() and app.saved.regionSince(app.start) == null);
    renderBoth(app);
    // Your Name.
    for ([_]@FieldType(kit.KeyEvent, "key"){ .{ .named = .esc }, .{ .named = .down }, .{ .named = .down }, .{ .named = .enter } }) |key| tap(app, key, false);
    tapText(app, "ada");
    tap(app, .{ .named = .enter }, false);
    try std.testing.expectEqualStrings("ada", app.saved.name.get());
    try std.testing.expectEqualStrings(settings_kept, noticeOf(app));
    // Another channel, a region and only listening.
    _ = app.saved.add(saved_file.example("Project", 2));
    app.channelsChanged();
    try std.testing.expectEqualStrings(settings_kept, noticeOf(app));
    app.openChannel(channels.open_id);
    app.chooseRegion(.new_zealand);
    try std.testing.expectEqual(.new_zealand, app.link.?.region.?);
    try std.testing.expectEqualStrings(old_region_stays, noticeOf(app));
    app.listenIn(.europe);
    try std.testing.expectEqualStrings(listens_once, noticeOf(app));
    try directory.dir.setFilePermissions(io, "messages.conf", .fromMode(0o600), .{});
    app.channelsChanged();
    var after_buffer: [4096]u8 = undefined;
    try std.testing.expectEqualStrings(before, try directory.dir.readFile(io, "messages.conf", &after_buffer));
    // The next start has them.
    setUpPair(.{}, 0x4e71);
    app.openSettings(.{ .io = io, .path = path });
    app.joinAll();
    try std.testing.expectEqualStrings("Grace", app.saved.name.get());
    try std.testing.expectEqual(1, app.saved.count);
    app.channelsChanged();
    try std.testing.expectEqual(null, app.notice);
}

test "a region that can't be saved doesn't leave the permission for the one before" {
    if (builtin.os.tag == .windows) return error.SkipZigTest;
    const io = std.testing.io;
    var directory = std.testing.tmpDir(.{ .iterate = true });
    defer directory.cleanup();
    var buffer: [std.fs.max_path_bytes]u8 = undefined;
    const folder = buffer[0..try directory.dir.realPath(io, &buffer)];
    const path = try std.fs.path.join(std.testing.allocator, &.{ folder, "messages.conf" });
    defer std.testing.allocator.free(path);
    for ([_]airtime.Kind{ .lora, .sub_ghz }) |kind| for ([_]bool{ true, false }) |may_write| {
        setUpPairWith(kind, null, .{}, 0x4e69);
        const app = &test_apps[0];
        app.start = @splat('b');
        app.file = .{ .io = io, .path = path };
        app.chooseRegion(.europe);
        try std.testing.expectEqual(.europe, app.file.load().regionSince(app.start).?);
        try directory.dir.setFilePermissions(io, "messages.conf", .fromMode(if (may_write) 0o600 else 0o400), .{});
        try directory.dir.setPermissions(io, .fromMode(0o555));
        defer directory.dir.setPermissions(io, .fromMode(0o755)) catch {};
        // Nothing stops root.
        if (app.file.save(&app.saved)) |_| return error.SkipZigTest else |_| {}
        app.chooseRegion(.north_america);
        try std.testing.expectEqual(.north_america, app.link.?.region.?);
        // Who opens the app again is asked, or has read that the region of before counts.
        const kept = app.file.load().regionSince(app.start);
        if (may_write) {
            try std.testing.expectEqualStrings(if (kind == .lora) keep_away_unsaved else region_unsaved, noticeOf(app));
            try std.testing.expectEqual(null, kept);
        } else {
            try std.testing.expectEqualStrings(old_region_stays, noticeOf(app));
            try std.testing.expectEqual(.europe, kept.?);
            // The device has started again since. The file still has the region, but its permission is over: the app asks.
            app.start = @splat('c');
            app.chooseRegion(.north_america);
            try std.testing.expectEqualStrings(if (kind == .lora) keep_away_unsaved else region_unsaved, noticeOf(app));
            app.listenIn(.north_america);
            try std.testing.expectEqualStrings(listens_unsaved, noticeOf(app));
            app.start = @splat('b');
        }
        try directory.dir.setPermissions(io, .fromMode(0o755));
        // With room again the choice is kept.
        app.chooseRegion(.north_america);
        try std.testing.expectEqual(.north_america, app.file.load().regionSince(app.start).?);
        try std.testing.expectEqual(null, app.file.load().regionSince(@splat('c')));
        try directory.dir.deleteFile(io, "messages.conf");
    };
}

test "the simulated peer goes along to the region where the app listens" {
    setUpPair(.{}, 0x4e68);
    const app = &test_apps[0];
    test_peer.init(&test_air, 0x5A44, .{ .region = .europe, .seed = 3 }, .{});
    app.peer = &test_peer;
    app.joinAll();
    chooseToListen(app);
    app.pages.page = .list;
    app.listenIn(.australia);
    for (0..500) |_| app.tick(20);
    try std.testing.expect(app.received_total > 0);
    try std.testing.expectEqual(0, app.link.?.budget.used(app.now_ms));
}

test "a region chosen without a radio, or by the environment, doesn't let a radio answer" {
    setUpPair(.{}, 0x4e64);
    const app = &test_apps[0];
    app.start = @splat('b');
    // The cap isn't there. The choice stays, but it is no confirmation.
    const link = app.link.?;
    app.link = null;
    app.chooseRegion(.north_america);
    try std.testing.expectEqual(.north_america, app.saved.region.?);
    try std.testing.expectEqual(null, app.saved.regionSince(app.start));
    // The environment asks for another one. It is selected, and Enter confirms it.
    app.link = link;
    unconfirm(app, .north_america);
    app.asked_region = .australia;
    _ = press(app, .{ .named = .enter });
    try std.testing.expectEqual(.australia, app.pages.region.?);
    renderBoth(app);
    try std.testing.expectEqual(0, app.link.?.budget.used(app.now_ms));
    _ = press(app, .{ .named = .enter });
    try std.testing.expectEqual(.australia, app.link.?.region.?);
    try std.testing.expectEqual(.australia, app.saved.regionSince(app.start).?);
}

test "a traveller changes the region of last time before anything is sent" {
    setUpPair(.{}, 0x4e62);
    const app = &test_apps[0];
    unconfirm(app, .europe);
    // Without a text Enter asks too, and a turn does.
    _ = press(app, .{ .named = .enter });
    try std.testing.expectEqual(pages.Page.region, app.pages.page);
    _ = press(app, .{ .named = .esc });
    _ = press(app, .{ .named = .tab });
    renderBoth(app);
    _ = press(app, .{ .named = .space });
    try std.testing.expectEqual(View.pages, app.current);
    try std.testing.expectEqual(null, app.talk_ms);
    release(app, .{ .named = .space });
    _ = press(app, .{ .character = 'f' });
    _ = press(app, .{ .named = .enter });
    try std.testing.expectEqual(.north_america, app.link.?.region.?);
    try std.testing.expectEqual(airtime.Region.north_america.plan(.lora, .private), test_radios[0].plan);
    try std.testing.expectEqual(0, app.link.?.budget.used(app.now_ms));
}

test "without a region a text and a turn ask for it, and then go on" {
    setUpPair(.{}, 0x4e60);
    const app = &test_apps[0];
    app.link.?.region = null;
    typeText(app, "Got it");
    _ = press(app, .{ .named = .enter });
    try std.testing.expectEqual(pages.Page.region, app.pages.page);
    try std.testing.expectEqual(0, app.total);
    renderBoth(app);
    // Esc goes back without an answer, and nothing was sent.
    _ = press(app, .{ .named = .esc });
    try std.testing.expectEqual(View.chat, app.current);
    _ = press(app, .{ .named = .tab });
    _ = press(app, .{ .named = .space });
    try std.testing.expectEqual(View.pages, app.current);
    try std.testing.expectEqual(null, app.talk_ms);
    release(app, .{ .named = .space });
    // Enter alone chooses nothing.
    _ = press(app, .{ .named = .enter });
    try std.testing.expectEqual(null, app.saved.region);
    try std.testing.expectEqualStrings("Choose where you are first.", noticeOf(app));
    renderBoth(app);
    // The second region is Europe.
    for (0..2) |_| _ = press(app, .{ .character = 'x' });
    renderBoth(app);
    _ = press(app, .{ .named = .enter });
    try std.testing.expectEqual(View.radio, app.current);
    try std.testing.expectEqual(.europe, app.saved.region.?);
    try std.testing.expectEqual(360_000_000, app.link.?.budget.limit_us);
    try std.testing.expectEqual(airtime.Region.europe.plan(.lora, .private), test_radios[0].plan);
    _ = press(app, .{ .named = .tab });
    try std.testing.expectEqualStrings("Got it", app.draftText());
    _ = press(app, .{ .named = .enter });
    runPair(1000);
    try std.testing.expectEqual(1, test_apps[1].received_total);
}

test "a private channel is joined with a name and a password, and only its members read it" {
    for (0..2) |round| {
        setUpPair(.{}, 0x5ec2);
        for (&test_apps, 0..) |*app, side| {
            app.file.io = std.testing.io;
            app.saved = .{};
            app.joinAll();
            _ = press(app, .{ .named = .esc });
            _ = press(app, .{ .character = 'x' });
            _ = press(app, .{ .named = .enter });
            try std.testing.expectEqual(pages.Page.form, app.pages.page);
            tapText(app, "Friends");
            _ = press(app, .{ .named = .enter });
            tapText(app, "short");
            _ = press(app, .{ .named = .enter });
            try std.testing.expectEqualStrings("Type 8 characters or more.", noticeOf(app));
            // The second round has a typing mistake on one side.
            tapText(app, if (round == 1 and side == 1) "er password" else "est password");
            renderBoth(app);
            _ = press(app, .{ .named = .enter });
            try std.testing.expect(app.pages.maker.isRunning());
            renderBoth(app);
            while (app.pages.maker.isRunning()) {
                std.testing.io.sleep(.fromMilliseconds(5), .awake) catch {};
                app.tick(20);
            }
            try std.testing.expectEqual(1, app.saved.count);
            renderBoth(app);
            _ = press(app, .{ .named = .enter });
            try std.testing.expectEqual(View.chat, app.current);
            try std.testing.expectEqual(app.saved.joined[0].id(), app.channel());
        }
        const app = &test_apps[0];
        const other = &test_apps[1];
        typeText(app, "Meet me at the gate.");
        _ = press(app, .{ .named = .enter });
        runPair(10_000);
        const are_members = round == 0;
        try std.testing.expectEqual(are_members, app.saved.joined[0].code() == other.saved.joined[0].code());
        try std.testing.expectEqual(@as(usize, @intFromBool(are_members)), other.received_total);
        try std.testing.expectEqual(if (are_members) Status.delivered else Status.no_reply, app.message(app.total - 1).status);
    }
}

test "a text of another channel is counted there, and a channel that is left forgets its texts" {
    setUpPair(.{}, 0x5ec3);
    const app = &test_apps[0];
    const other = &test_apps[1];
    for (&test_apps) |*each| {
        for ([_][]const u8{ "Friends", "Family" }, 1..) |name, byte| _ = each.saved.add(saved_file.example(name, @intCast(byte)));
        each.joinAll();
    }
    const family = app.saved.joined[1].id();
    other.openChannel(family);
    typeText(other, "Dinner is ready.");
    _ = press(other, .{ .named = .enter });
    runPair(1000);
    try std.testing.expectEqualStrings("New Text in Family", noticeOf(app));
    try std.testing.expectEqual(0, app.totalLines());
    try std.testing.expectEqual(1, (Unread{ .app = app }).count(family));
    // Speech of another channel is silent.
    _ = press(other, .{ .named = .tab });
    _ = press(other, .{ .named = .space });
    runPair(600);
    release(other, .{ .named = .space });
    runPair(300);
    try std.testing.expect(!app.sound.?.listener.isPlaying() and !app.isPeerTalking());
    // The channels are Public, Friends and Family.
    _ = press(app, .{ .named = .esc });
    renderBoth(app);
    _ = press(app, .{ .character = 'x' });
    _ = press(app, .{ .named = .enter });
    try std.testing.expectEqual(family, app.channel());
    try std.testing.expectEqual(1, app.totalLines());
    try std.testing.expectEqual(0, (Unread{ .app = app }).count(family));
    renderBoth(app);
    // Leaving asks first, and Enter alone stays.
    _ = press(app, .{ .named = .esc });
    for ([_]bool{ false, true }) |leaves| {
        tap(app, .{ .named = .backspace }, false);
        renderBoth(app);
        if (leaves) tap(app, .{ .character = 'c' }, false);
        tap(app, .{ .named = .enter }, false);
        try std.testing.expectEqual(@as(usize, if (leaves) 1 else 2), app.saved.count);
    }
    try std.testing.expectEqual(channels.open_id, app.channel());
    for (app.oldest()..app.total) |index| try std.testing.expectEqual(null, std.mem.indexOf(u8, &app.message(index).bytes, "Dinner"));
    // A text of it can't be read any more.
    _ = press(other, .{ .named = .tab });
    typeText(other, "Are you there?");
    _ = press(other, .{ .named = .enter });
    runPair(1000);
    try std.testing.expectEqual(1, app.received_total);
}

test "without codec2 Talk says what to install, and texts still go" {
    setUpPair(.{}, 0xc0de);
    const app = &test_apps[0];
    app.sound.?.init(std.testing.io, .{ .path = "/no/such/folder" }, .{ .io = std.testing.io, .rate = codec.rate, .choice = .off });
    _ = press(app, .{ .named = .tab });
    try std.testing.expectEqualStrings("sudo apt install codec2", app.voiceProblem().?.detail);
    renderBoth(app);
    _ = press(app, .{ .named = .space });
    try std.testing.expectEqual(null, app.talk_ms);
    try std.testing.expectEqualStrings("Voice needs codec2.", app.notice.?.bytes[0..app.notice.?.len]);
    release(app, .{ .named = .space });
    // The peer talks: it shows, without a sound.
    _ = press(&test_apps[1], .{ .named = .tab });
    _ = press(&test_apps[1], .{ .named = .space });
    runPair(500);
    try std.testing.expect(app.isPeerTalking() and !app.sound.?.listener.isPlaying());
    renderBoth(app);
    release(&test_apps[1], .{ .named = .space });
    runPair(1000);
    _ = press(app, .{ .named = .tab });
    typeText(app, "Got it");
    _ = press(app, .{ .named = .enter });
    runPair(1000);
    try std.testing.expectEqual(1, test_apps[1].received_total);
}

test "airtime that runs out in a turn ends it, with the reason" {
    setUpPair(.{}, 0xa147);
    const app = &test_apps[0];
    const link = &app.link.?;
    // Room for three packets.
    link.budget.put(0, link.budget.limit_us - 3 * link.voiceAirtimeUs() - 1000);
    _ = press(app, .{ .named = .tab });
    _ = press(app, .{ .named = .space });
    runPair(1000);
    try std.testing.expectEqual(null, app.talk_ms);
    try std.testing.expectEqual(null, app.sound.?.talker);
    try std.testing.expect(std.mem.endsWith(u8, app.notice.?.bytes[0..app.notice.?.len], " min for airtime."));
    try std.testing.expectEqual(1000, link.budget.remaining(app.now_ms));
}

test "settings too slow for live speech refuse to talk, and text still goes" {
    // SF9 at 125 kHz: a voice frame is 246.8 ms on air for 160 ms of speech.
    const slow = try airtime.Settings.parse("sf9-125");
    setUpPairWith(.lora, slow, .{}, 0x51e9);
    const app = &test_apps[0];
    _ = press(app, .{ .named = .tab });
    _ = press(app, .{ .named = .space });
    try std.testing.expect(app.talk_ms == null);
    try std.testing.expectEqualStrings("Too Slow for Voice", app.notice.?.bytes[0..app.notice.?.len]);
    try std.testing.expectEqual(0, app.link.?.budget.used(app.now_ms));
    renderBoth(app);
    _ = press(app, .{ .named = .tab });
    typeText(app, "Text works");
    _ = press(app, .{ .named = .enter });
    runPair(3000);
    try std.testing.expectEqual(Status.delivered, app.message(app.total - 1).status);
    try std.testing.expectEqual(1, test_apps[1].received_total);
}

test "the default settings still talk" {
    setUpPair(.{}, 0xdef7);
    const app = &test_apps[0];
    _ = press(app, .{ .named = .tab });
    _ = press(app, .{ .named = .space });
    try std.testing.expect(app.talk_ms != null);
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
    link.budget.put(0, link.budget.limit_us - 1000);
    typeText(app, "Got it");
    _ = press(app, .{ .named = .enter });
    try std.testing.expectEqualStrings("Got it", app.draftText());
    try std.testing.expectEqualStrings("Wait 61 min for airtime.", app.notice.?.bytes[0..app.notice.?.len]);
    _ = press(app, .{ .named = .tab });
    _ = press(app, .{ .named = .space });
    try std.testing.expect(app.talk_ms == null);
    renderBoth(app);
}

fn rule(kept: bool, comptime name: []const u8, step: usize) !void {
    if (kept) return;
    std.debug.print("broken after key {d}: {s}\n", .{ step, name });
    return error.RuleBroken;
}

test "random keys keep every rule while the peer texts and talks" {
    test_air = .{};
    test_radios[0] = .init(.{ .memory = .{ .air = &test_air, .side = 0 } }, .{ .loss_percent = 15, .late_ms = 400, .busy_percent = 10 }, 0xfee1);
    test_peer.init(&test_air, 0x5A44, .{ .region = .europe, .seed = 0xfee2 }, .{ .loss_percent = 15, .late_ms = 400, .busy_percent = 10 });
    test_apps[0] = .{ .link = .init(.{ .simulated = &test_radios[0] }, 0xA11C, .{ .region = .europe, .seed = 0xfee3 }, 0), .peer = &test_peer, .file = .{ .io = std.testing.io } };
    defer test_apps[0].close();
    const app = &test_apps[0];
    setUpSound(app, &test_sounds[0]);
    var prng: std.Random.DefaultPrng = .init(0x4e55);
    const random = prng.random();
    const named = [_]kit.NamedKey{ .enter, .tab, .space, .backspace, .up, .down, .esc, .left, .right, .delete };
    for (0..4000) |step| {
        // Random keys stay in the pages for long, and there nobody writes.
        if (step % 400 == 0) app.openChannel(channels.open_id);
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

        // Tab keeps the draft. Esc quits from Chat, and goes from Talk to Chat.
        if (down and key == .named and key.named == .tab) try rule(std.mem.eql(u8, saved[0..before], app.draftText()), "Tab keeps the draft", step);
        if (action == .quit) try rule(view == .pages and key == .named and key.named == .esc, "only Esc in the list of channels quits", step);
        if (down and view == .radio and key == .named and key.named == .esc) try rule(app.current == .chat, "Esc in Talk opens Chat", step);
        // Talk never changes the draft.
        if (view == .radio) try rule(std.mem.eql(u8, saved[0..before], app.draftText()), "Talk leaves the draft alone", step);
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
    // Esc leads out from anywhere in a few taps: a word being spelled goes first, then
    // Talk leads to Chat, and Chat to the channels.
    while (app.pages.maker.isRunning()) app.tick(20);
    for (0..6) |_| {
        const action = press(app, .{ .named = .esc });
        release(app, .{ .named = .esc });
        if (action == .quit) break;
    } else return error.TestUnexpectedResult;
}

test "lines break at spaces, and long words where they must" {
    try std.testing.expectEqual(24, lineEnd("Bring the spare battery.", 0, 28));
    const text = "Meet at the north gate after the rain stops";
    const end = lineEnd(text, 0, 28);
    try std.testing.expectEqualStrings("Meet at the north gate after", text[0..end]);
    try std.testing.expectEqualStrings("the rain stops", text[nextLine(text, end)..]);
    try std.testing.expectEqual(2, lineCount(text, 28));
    const word: [40]u8 = @splat('x');
    try std.testing.expectEqual(28, lineEnd(&word, 0, 28));
    try std.testing.expectEqual(2, lineCount(&word, 28));
    // Characters, not bytes: each of these is three bytes.
    try std.testing.expectEqual(6, lineEnd("\u{4f60}\u{597d}", 0, 28));
    try std.testing.expectEqual(3, lineEnd("\u{4f60}\u{597d}", 0, 1));
}

test "an empty Public names a setting of the official app only for a region that the user has chosen" {
    const app = &test_apps[0];
    const State = enum { never_chosen, last_time, of_environment, listening, confirmed };
    for (std.enums.values(airtime.Kind)) |kind| for (std.enums.values(airtime.Region)) |region| for (std.enums.values(State)) |state| {
        app.showExample(.public_empty);
        const link = &app.link.?;
        link.kind = kind;
        link.region = if (state == .confirmed) region else null;
        // Without any choice it listens in a region that nobody has named.
        link.listens_in = region;
        app.saved.region = if (state == .last_time or state == .confirmed) region else null;
        app.asked_region = if (state == .of_environment) region else null;
        if (state == .listening) app.listenIn(region);
        app.notice = null;
        errdefer std.debug.print("{t}, {t}, {t}\n", .{ kind, region, state });
        var buffer: [160]u8 = undefined;
        const about, const advice = app.describeOfficial(&buffer);
        const is_chosen = state == .listening or state == .confirmed;
        try std.testing.expectEqual(is_chosen, std.mem.indexOf(u8, about, "set to") != null);
        if (is_chosen) {
            try std.testing.expect(std.mem.indexOf(u8, about, region.officialSetting(kind)) != null);
            // Who only listens doesn't read that both can write, and nobody does where only amateurs can.
            const needs_licence = region.needsCallSign(kind);
            try std.testing.expectEqual(state == .confirmed and kind == .lora and region.mayOfficialWrite(.lora) and !needs_licence, std.mem.startsWith(u8, advice, "Both of you can write"));
            if (needs_licence) for ([_][]const u8{ "nly", "licensed amateurs", "with a call sign as the name" }) |condition| {
                try std.testing.expect(std.mem.indexOf(u8, advice, condition) != null);
            };
        } else try std.testing.expect(std.mem.endsWith(u8, advice, "Press Enter for your region."));
        try std.testing.expect(app.fits());
        // And Enter opens Region then, without a text.
        _ = press(app, .{ .named = .enter });
        try std.testing.expectEqual(if (state == .confirmed) View.chat else View.pages, app.current);
        try std.testing.expectEqual(0, link.budget.used(app.now_ms));
    };
}

test "in Public over LoRa a text is marked sent, and private channels pause, also until Talk is closed" {
    setUpPair(.{}, 0x9b1c);
    const app = &test_apps[0];
    const other = &test_apps[1];
    app.saved.name.set("Ada_Lovela");
    for (&test_apps) |*each| each.openChannel(channels.open_id);
    runPair(20);
    try std.testing.expectEqualStrings(private_paused, noticeOf(app));
    typeText(app, "Meet at the north gate after the rain stops");
    _ = press(app, .{ .named = .enter });
    runPair(10_000);
    try std.testing.expectEqual(Status.sent, app.message(app.total - 1).status);
    try std.testing.expectEqualStrings("Ada_Lovela", Messages.senderOf(other.message(0)));
    // The name takes its room from the text, on every line.
    try std.testing.expectEqual(18, other.textColumns());
    try std.testing.expectEqual(3, other.totalLines());
    for (&test_apps) |*each| renderBoth(each);
    _ = press(app, .{ .named = .tab });
    runPair(20);
    try std.testing.expectEqualStrings(public_paused, noticeOf(app));
    renderBoth(app);
    _ = press(app, .{ .named = .tab });
    runPair(20);
    try std.testing.expectEqualStrings(private_paused, noticeOf(app));
    app.openChannel(app.saved.joined[0].id());
    runPair(20);
    try std.testing.expectEqualStrings(public_paused, noticeOf(app));
}

test "everyone with Talk open hears a turn in Public, and members one in a private channel, over both radios" {
    for (std.enums.values(airtime.Kind)) |kind| for ([_]bool{ true, false }) |is_open| {
        setUpPairWith(kind, null, .{}, 0x9b1e);
        const app = &test_apps[0];
        const other = &test_apps[1];
        errdefer std.debug.print("{t}, open: {}\n", .{ kind, is_open });
        if (is_open) for (&test_apps) |*each| each.openChannel(channels.open_id);
        for (&test_apps) |*each| _ = press(each, .{ .named = .tab });
        runPair(100);
        if (kind == .sub_ghz) try std.testing.expectEqualStrings(texts_paused, noticeOf(app));
        renderBoth(app);
        _ = press(app, .{ .named = .space });
        runPair(1500);
        try std.testing.expect(app.talk_ms != null and other.isPeerTalking() and other.peer_signal_dbm != null);
        renderBoth(other);
        release(app, .{ .named = .space });
        runPair(3000);
        try std.testing.expect(app.has_talked and !other.isPeerTalking());
        // Back in Chat, texts go again.
        for (&test_apps) |*each| _ = press(each, .{ .named = .tab });
        runPair(100);
        typeText(app, "I heard you");
        _ = press(app, .{ .named = .enter });
        runPair(10_000);
        try std.testing.expectEqual(if (is_open and kind == .lora) Status.sent else Status.delivered, app.message(app.total - 1).status);
        const received = other.message(other.total - 1);
        try std.testing.expectEqualStrings("I heard you", received.text());
        try std.testing.expect(received.signal_dbm != null);
        renderBoth(other);
    };
}

test "a turn waits while a text is still going out before the radio changes to speech" {
    setUpPairWith(.sub_ghz, null, .{ .busy_percent = 100 }, 0x9b1f);
    const app = &test_apps[0];
    runPair(100);
    typeText(app, "Open Talk, please");
    _ = press(app, .{ .named = .enter });
    _ = press(app, .{ .named = .tab });
    _ = press(app, .{ .named = .space });
    try std.testing.expect(app.talk_ms == null);
    try std.testing.expectEqualStrings(talk_waits, noticeOf(app));
    renderBoth(app);
}

test "in the amateur region Public asks for a call sign, keeps the draft and sends it with one" {
    setUpPair(.{}, 0x9b20);
    const app = &test_apps[0];
    for (&test_apps) |*each| each.chooseRegion(.north_america_amateur);
    app.openChannel(channels.open_id);
    typeText(app, "Good evening");
    _ = press(app, .{ .named = .enter });
    try std.testing.expectEqualStrings(needs_call_sign, noticeOf(app));
    try std.testing.expectEqualStrings("Good evening", app.draftText());
    renderBoth(app);
    app.saved.chooseName("W1ABC");
    app.channelsChanged();
    _ = press(app, .{ .named = .enter });
    runPair(10_000);
    try std.testing.expectEqual(Status.sent, app.message(app.total - 1).status);
}

test "a text that waits keeps the name that was checked, whatever the name is by then" {
    for ([_][]const u8{ "W1ABC", "Ada", "", "K2XYZ" }) |later| {
        setUpPair(.{}, 0x9b22);
        const app = &test_apps[0];
        const other = &test_apps[1];
        for (&test_apps) |*each| {
            each.chooseRegion(.north_america_amateur);
            each.openChannel(channels.open_id);
        }
        app.saved.chooseName("W1ABC");
        app.channelsChanged();
        runPair(100);
        test_radios[0].faults.busy_percent = 100;
        typeText(app, "Test");
        _ = press(app, .{ .named = .enter });
        runPair(500);
        app.saved.chooseName(later);
        app.channelsChanged();
        runPair(1200);
        try std.testing.expectEqual(1, app.link.?.pending());
        test_radios[0].faults.busy_percent = 0;
        runPair(10_000);
        try std.testing.expectEqual(Status.sent, app.message(app.total - 1).status);
        try std.testing.expectEqual(1, other.received_total);
        try std.testing.expectEqualStrings("W1ABC", Messages.senderOf(other.message(0)));
        // It costs what went out, with that name.
        try std.testing.expectEqual(app.link.?.modemOf(channels.open_id).timeOnAirUs(public.textSize(.lora, "W1ABC", 4)), app.link.?.budget.used(app.now_ms));
    }
}

test "every region can be chosen in the list, and what is said about it fits" {
    setUpPair(.{}, 0x9b21);
    const app = &test_apps[0];
    for (std.enums.values(airtime.Region), 0..) |region, index| {
        app.switchView(.pages);
        app.openRegion(false);
        while (app.pages.regions.selected != index) _ = press(app, .{ .named = if (app.pages.regions.selected < index) .down else .up });
        renderBoth(app);
        _ = press(app, .{ .named = .enter });
        try std.testing.expectEqual(region, app.link.?.region.?);
    }
}

test "a channel is called paused only when the radio has left it" {
    // Over Sub-GHz it hears all of them at once.
    setUpPairWith(.lora, null, .{ .busy_percent = 100 }, 0x9b1d);
    const app = &test_apps[0];
    const private = app.channel();
    runPair(100);
    typeText(app, "Hi");
    _ = press(app, .{ .named = .enter });
    app.openChannel(channels.open_id);
    // The text can't go out. The notice comes back for as long as the radio waits with it.
    for (0..5) |_| {
        runPair(notice_ms + 100);
        try std.testing.expectEqual(airtime.Use.private, app.link.?.tuned.?);
        try std.testing.expectEqualStrings(public_waits, noticeOf(app));
    }
    renderBoth(app);
    test_radios[0].faults.busy_percent = 0;
    while (app.link.?.pending() > 0) runPair(20);
    runPair(40);
    try std.testing.expectEqual(airtime.Use.public, app.link.?.tuned.?);
    try std.testing.expectEqualStrings(private_paused, noticeOf(app));
    // Going there and back before the radio has changed pauses nothing.
    runPair(notice_ms);
    app.openChannel(private);
    app.openChannel(channels.open_id);
    runPair(100);
    try std.testing.expectEqual(null, app.notice);
}

test "a held Enter confirms the region or opens a channel, and only a new press sends the draft" {
    const held: kit.KeyEvent = .{ .key = .{ .named = .enter }, .down = true, .repeat = true };
    for ([_]airtime.Kind{ .lora, .sub_ghz }) |radio_kind| {
        setUpPairWith(radio_kind, null, .{}, 0x4e63);
        const app = &test_apps[0];
        const id = app.channel();
        unconfirm(app, .europe);
        typeText(app, "Hi");
        _ = press(app, .{ .named = .enter });
        _ = app.handleKey(held);
        try std.testing.expectEqual(pages.Page.region, app.pages.page);
        _ = app.handleKey(.{ .key = .{ .named = .enter }, .down = true });
        for (0..5) |_| _ = app.handleKey(held);
        try std.testing.expectEqual(View.chat, app.current);
        try std.testing.expectEqual(.europe, app.link.?.region.?);
        release(app, .{ .named = .enter });
        // The same for the list of channels.
        _ = press(app, .{ .named = .esc });
        _ = app.handleKey(.{ .key = .{ .named = .enter }, .down = true });
        for (0..5) |_| _ = app.handleKey(held);
        try std.testing.expectEqual(View.chat, app.current);
        try std.testing.expectEqual(id, app.channel());
        release(app, .{ .named = .enter });
        try std.testing.expectEqualStrings("Hi", app.draftText());
        try std.testing.expectEqual(0, app.total);
        _ = press(app, .{ .named = .enter });
        try std.testing.expectEqual(1, app.total);
    }
}

test "over Sub-GHz nothing pauses, and a draft that is too long for Public stays" {
    setUpPairWith(.sub_ghz, null, .{}, 0x5b61);
    const app = &test_apps[0];
    for (&test_apps) |*each| each.chooseRegion(.north_america);
    app.openChannel(channels.open_id);
    // It was typed before the name, which takes some of the room.
    for (0..56) |_| tap(app, .{ .character = 'x' }, false);
    app.draft.limit = frame.max_text;
    app.draft.setText(&@as([100]u8, @splat('x')));
    try std.testing.expectEqual(null, app.notice);
    _ = press(app, .{ .named = .enter });
    try std.testing.expectEqualStrings(too_long, noticeOf(app));
    renderBoth(app);
    for (0..44) |_| tap(app, .{ .named = .backspace }, false);
    try std.testing.expectEqual(56, app.draftText().len);
    tap(app, .{ .character = 'x' }, false);
    try std.testing.expectEqualStrings("A text holds 56 bytes.", noticeOf(app));
    _ = press(app, .{ .named = .enter });
    runPair(5000);
    try std.testing.expectEqual(Status.delivered, app.message(app.total - 1).status);
    // The other one uses Friends, and hears it all the same.
    try std.testing.expectEqual(1, (Unread{ .app = &test_apps[1] }).count(channels.open_id));
}

test "a name is typed in Channels, and an empty one takes it away" {
    setUpPair(.{}, 0x4a3e);
    const app = &test_apps[0];
    app.file.io = std.testing.io;
    for ([_][]const u8{ "Ada", "" }) |name| {
        _ = press(app, .{ .named = .esc });
        // From Friends past Add a Channel.
        for (0..2) |_| _ = press(app, .{ .character = 'x' });
        _ = press(app, .{ .named = .enter });
        try std.testing.expectEqual(.name, app.pages.page);
        for (0..public.max_name) |_| tap(app, .{ .named = .backspace }, false);
        tapText(app, name);
        renderBoth(app);
        tap(app, .{ .named = .enter }, false);
        try std.testing.expectEqualStrings(name, app.link.?.name.get());
        _ = press(app, .{ .character = 'w' });
        for (0..5) |_| _ = press(app, .{ .named = .up });
        _ = press(app, .{ .character = 'x' });
        _ = press(app, .{ .named = .enter });
        try std.testing.expectEqual(View.chat, app.current);
    }
}

/// The title as the title bar shows it.
fn titleOf(app: *const Messages, buffer: *[4 * kit.widgets.title_room]u8) []const u8 {
    const theme = kit.BuiltInTheme.default.load();
    var ui: kit.Ui = .begin(&test_canvas, .{ .theme = &theme, .status = .{} });
    kit.ui.build(&ui, app);
    return kit.widgets.fittedTitle(ui.title_text.?, ui.title_fit, buffer);
}

test "each channel has its own draft, and no draft moves to another channel" {
    setUpPair(.{}, 0xd4af);
    const app = &test_apps[0];
    const friends = app.channel();
    _ = app.saved.add(saved_file.example("Family", 2));
    app.joinAll();
    const family = app.saved.joined[1].id();
    typeText(app, "The key is under the mat.");
    app.openChannel(channels.open_id);
    try std.testing.expectEqualStrings("", app.draftText());
    // Enter there sends nothing.
    _ = press(app, .{ .named = .enter });
    try std.testing.expectEqual(0, app.total);
    _ = press(app, .{ .named = .tab });
    renderBoth(app);
    _ = press(app, .{ .named = .tab });
    typeText(app, "Hello");
    app.openChannel(family);
    try std.testing.expectEqualStrings("", app.draftText());
    typeText(app, "Dinner");
    app.openChannel(friends);
    try std.testing.expectEqualStrings("The key is under the mat.", app.draftText());
    app.openChannel(channels.open_id);
    try std.testing.expectEqualStrings("Hello", app.draftText());
    // A channel that is left takes its draft with it, whether it was in use or not.
    app.saved.remove(app.saved.find(family).?);
    app.channelsChanged();
    try std.testing.expectEqualStrings("Hello", app.draftText());
    app.openChannel(friends);
    app.saved.remove(0);
    app.channelsChanged();
    try std.testing.expectEqual(channels.open_id, app.channel());
    try std.testing.expectEqualStrings("Hello", app.draftText());
    for (app.drafts) |slot| try std.testing.expect(slot == null);
}

test "the title says whether a channel is open or private, also when the names are equal and after a text" {
    var buffer: [4 * kit.widgets.title_room]u8 = undefined;
    for ([_]airtime.Kind{ .lora, .sub_ghz }, [_][4][]const u8{
        .{ "LoRa / Open EN", "LoRa Talk / Open", "LoRa / Private EN", "LoRa Talk / Private" },
        .{ "Sub-GHz / Open EN", "Sub-GHz Talk / Open", "Sub-GHz / Private EN", "Sub-GHz Talk / Private" },
    }) |kind, wanted| {
        setUpPairWith(kind, null, .{}, 0x717e);
        const app = &test_apps[0];
        // From the time when this name was allowed.
        _ = app.saved.add(saved_file.example("Public", 9));
        for ([_]channels.Id{ channels.open_id, app.saved.joined[0].id(), app.saved.joined[1].id() }, 0..) |id, index| {
            app.openChannel(id);
            const titles = if (index == 0) wanted[0..2] else wanted[2..4];
            for (0..2) |_| {
                try std.testing.expectEqualStrings(titles[0], titleOf(app, &buffer));
                typeText(app, "Hello");
                _ = press(app, .{ .named = .enter });
                runPair(100);
                _ = press(app, .{ .named = .tab });
                try std.testing.expectEqualStrings(titles[1], titleOf(app, &buffer));
                _ = press(app, .{ .named = .tab });
            }
        }
    }
    const app = &test_apps[0];
    app.file.io = std.testing.io;
    renderBoth(app);
    // A new one can't have the name.
    _ = press(app, .{ .named = .esc });
    app.pages.page = .form;
    app.pages.form.control(.name).setText("public");
    app.pages.form.control(.password).setText("long enough");
    app.pages.form.focus = .password;
    _ = press(app, .{ .named = .enter });
    try std.testing.expect(!app.pages.maker.isRunning());
    try std.testing.expectEqualStrings("Public is taken. Type another name.", noticeOf(app));
    renderBoth(app);
}

test "the marks say what the device knows" {
    setUpPair(.{}, 0x3a4c);
    const app = &test_apps[0];
    // Nobody is there to answer.
    test_apps[1].openChannel(channels.open_id);
    typeText(app, "Are you there?");
    _ = press(app, .{ .named = .enter });
    var seen: [4]Status = undefined;
    var count: usize = 0;
    for (0..20_000 / 20) |_| {
        const now = app.message(0).status;
        if (count == 0 or seen[count - 1] != now) {
            seen[count] = now;
            count += 1;
            renderBoth(app);
        }
        runPair(20);
    }
    try std.testing.expectEqualSlices(Status, &.{ .waiting, .sending, .sent, .no_reply }, seen[0..count]);
}

test "a radio that stopped says so, and Enter or Space sets it up again without sending" {
    setUpPair(.{}, 0x5709);
    const app = &test_apps[0];
    test_radios[0].broken = .{ .signal = true, .restart = true };
    typeText(app, "Got it");
    _ = press(app, .{ .named = .enter });
    runPair(1000);
    try std.testing.expect(app.isStopped());
    typeText(app, "And this");
    renderBoth(app);
    _ = press(app, .{ .named = .enter });
    try std.testing.expectEqualStrings(radio_still_fails, noticeOf(app));
    test_radios[0].broken = .{};
    _ = press(app, .{ .named = .tab });
    renderBoth(app);
    _ = press(app, .{ .named = .space });
    try std.testing.expectEqualStrings(radio_works, noticeOf(app));
    try std.testing.expectEqual(null, app.talk_ms);
    _ = press(app, .{ .named = .tab });
    try std.testing.expectEqualStrings("And this", app.draftText());
    runPair(1000);
    try std.testing.expectEqual(1, test_apps[1].received_total);
    // It fails while it only listens.
    test_radios[0].broken.receive = true;
    runPair(100);
    try std.testing.expect(app.isStopped());
    renderBoth(app);
    test_radios[0].broken = .{};
    _ = press(app, .{ .named = .enter });
    try std.testing.expectEqualStrings(radio_works, noticeOf(app));
    try std.testing.expectEqualStrings("And this", app.draftText());
    // The region page says it too.
    test_radios[0].broken.tune = true;
    app.chooseRegion(.australia);
    try std.testing.expectEqualStrings(radio_failed, noticeOf(app));
    try std.testing.expectEqual(null, app.saved.region);
    try std.testing.expect(app.isStopped());
}
