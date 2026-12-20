//! The launcher tour: 24 examples in six topics, each tried on the real screens of the system.
//!
//! An example starts on its screen with the selection in place, and the system watches what
//! happens. When the task is done, the guide opens once: what you did, what you learned and
//! the next example. Enter goes on, Esc resumes the same attempt and Tab opens all topics.
//! For 0.3 s after the guide opens, Enter does nothing, so a double press can't skip an
//! example. Esc on Home opens the guide early, as paused.
//!
//! Only the examples on Home, the lock screen and Search are built on the device so far. The
//! others are listed as planned.

const std = @import("std");
const kit = @import("kit");
const lessons = @import("lessons.zig");

pub const Topic = enum {
    home,
    typing,
    apps,
    sharing,
    sensors,
    tools,

    fn label(self: Topic) []const u8 {
        return switch (self) {
            .home => "Home",
            .typing => "Typing",
            .apps => "Apps",
            .sharing => "Sharing",
            .sensors => "Sensors",
            .tools => "Tools",
        };
    }

    fn icon(self: Topic) kit.Icon {
        return switch (self) {
            .home => .home,
            .typing => .fields,
            .apps => .apps,
            .sharing => .share,
            .sensors => .sensors,
            .tools => .tools,
        };
    }
};

/// How the system tells that an example is done. Examples without one are still planned on
/// the device.
pub const Check = enum { planned, page_two, lock_and_unlock, find_ssh };

pub const Stop = struct {
    title: []const u8,
    /// What to do, in one line.
    task: []const u8,
    /// What the guide says once it is done.
    takeaway: []const u8,
    /// The three steps of How to.
    how: [3][]const u8 = .{ "", "", "" },
    check: Check = .planned,
    /// The key that starts it, and what it does, for the hint bar.
    first: kit.widgets.Hint = .{ .key = "", .action = "" },
};

pub const stops = [_]Stop{
    .{ .title = "Turn the page", .task = "Move to the second page of Home.", .takeaway = "You reached page 2. Z goes back across the edge.", .check = .page_two, .first = .{ .key = "c", .action = "move right" }, .how = .{
        "Start on Home. Press C three times to reach page two.",
        "Watch the page dots. Z moves left and F/X changes rows.",
        "Enter opens a tile. Hold Esc to return Home.",
    } },
    .{ .title = "Lock and unlock", .task = "Lock, then return to the same place.", .takeaway = "Hold Tab anywhere. Unlocking keeps your place.", .check = .lock_and_unlock, .first = .{ .key = "hold tab", .action = "lock" }, .how = .{
        "Hold Tab until the screen locks. This works on any screen.",
        "Release Tab. Tap Tab once, then press Enter to unlock.",
        "You return to the same place, even in the middle of a search.",
    } },
    .{ .title = "Quick Controls", .task = "Replace Airplane with EXT power.", .takeaway = "EXT power is now in row 3. Airplane is a spare in row 7." },
    .{ .title = "Settings", .task = "Set Screen timeout to 5 min.", .takeaway = "Display shows when the screen sleeps." },
    .{ .title = "The Qubix prompt", .task = "Find SSH from Home.", .takeaway = "In Search, letters type. On Home, C moves right.", .check = .find_ssh, .first = .{ .key = "spc", .action = "search" }, .how = .{
        "Press Space on Home. Fn+M jumps down three results.",
        "Fn+L moves back three. Fn+F and Fn+X move one row.",
        "Type ssh to narrow the list. Enter opens a match.",
    } },
    .{ .title = "One field, two inputs", .task = "Rename Hello with a Chinese word.", .takeaway = "Tab shows the file keys. Ctrl+Space keeps the text." },
    .{ .title = "Editor", .task = "Copy a line, check notes, find square.", .takeaway = "Ctrl+M selects, and Ctrl+F finds text while editing." },
    .{ .title = "Calculator", .task = "Plot the function square(x).", .takeaway = "The curve shows y = 4 at x = 2." },
    .{ .title = "Find apps in Store", .task = "Find Field Notes by code N42.", .takeaway = "A share code can find an app by itself." },
    .{ .title = "Shortcuts and favourites", .task = "Pin Messages to 7 on both pages.", .takeaway = "Key 2 follows the page. Key 7 stays with Messages." },
    .{ .title = "App switcher", .task = "Close Settings, then resume GPS.", .takeaway = "Backspace closed Settings. GPS kept recording." },
    .{ .title = "Network tools", .task = "Explore Network, SSH and Tailscale.", .takeaway = "T shows your saved networks." },
    .{ .title = "Messages and Radio", .task = "Talk on Radio while Chat stays open.", .takeaway = "Radio shows new texts. Tab returns to Chat." },
    .{ .title = "NFC cards", .task = "Share the note from this tag.", .takeaway = "You can read a tag or share a note." },
    .{ .title = "Camera", .task = "Take and review a zoomed photo.", .takeaway = "Z/C zoom. Press 4 for Gallery." },
    .{ .title = "Keyboard and mouse", .task = "Switch from typing to mouse control.", .takeaway = "Switch modes to control a pointer or type." },
    .{ .title = "GPS track", .task = "Keep recording while you use Editor.", .takeaway = "GPS kept recording while Editor was in front." },
    .{ .title = "Audio scope", .task = "Look for clipping in the waveform.", .takeaway = "Spectrum shows the frequency peaks." },
    .{ .title = "Sub-GHz listener", .task = "Find recent radio bursts.", .takeaway = "Compare bursts with signal levels." },
    .{ .title = "Infrared remote", .task = "Try Sound, then find Back on TV.", .takeaway = "Tab changes remotes. N turns a page." },
    .{ .title = "Linux terminal", .task = "Compare 40 and 80 column views.", .takeaway = "F6 switches the terminal width." },
    .{ .title = "Run a script", .task = "Check the output of convert.py.", .takeaway = "Check the output and exit status after each run." },
    .{ .title = "Recorder and Tracker", .task = "Record a note, then open Tracker.", .takeaway = "Timed notes link text to a moment in a recording." },
    .{ .title = "Games and demos", .task = "Explore all three games and demos.", .takeaway = "Key Lab shows the keys you press." },
};

const per_topic = stops.len / std.meta.fieldNames(Topic).len;
/// The halfway typing break comes after the network tools, the last example of this half.
const halfway = stops.len / 2;
/// Enter does nothing this long after the guide opens.
pub const settle_ms = 300;
/// The room for the takeaway beside the picture of the example.
const beside_picture = kit.width - 2 * kit.ui.screen_padding.left - 2 * kit.ui.Space.small.pixels() - (Thumbnail.width + 2) - kit.ui.Space.medium.pixels();

fn topicOf(stop: usize) Topic {
    return @fromBackingInt(@intCast(stop / per_topic));
}

fn isBuilt(stop: usize) bool {
    return stops[stop].check != .planned;
}

/// What the system shows while an example runs, as far as the examples need to know.
pub const Facts = struct {
    on_home: bool = true,
    page: usize = 0,
    page_count: usize = 1,
    locked: bool = false,
    in_search: bool = false,
    /// The name of the selected search result.
    search_pick: []const u8 = "",
};

/// What the tour asks of the system after a key.
pub const Command = enum {
    none,
    /// Put the screens as the current example starts: Home, first page, first tile.
    begin,
    /// Show the system's screens again, as they were.
    resume_example,
    /// The halfway typing break, then the tour goes on.
    halfway,
    /// The last typing break, then the summary.
    finale,
    /// Leave the tour for Home.
    leave,
    /// Replay the keyboard guide, then come back to the summary.
    keyboard_guide,
};

pub const Tour = struct {
    stop: u8 = 0,
    /// The examples done, one bit each.
    seen: u32 = 0,
    /// All topics was used to open this example: the next one stays in its topic.
    browsing: bool = false,
    halfway_done: bool = false,
    /// This attempt is done. Resuming it doesn't open the guide again.
    complete: bool = false,
    /// The lock screen showed during this attempt.
    saw_lock: bool = false,
    screen: Screen = .example,
    /// Where How to returns to.
    how_from: Screen = .card,
    /// Time since the guide opened.
    card_ms: u32 = settle_ms,
    topic: kit.TabsState = .{},
    topic_rows: kit.ListState = .{},
    summary_rows: kit.ListState = .{},

    pub const Screen = enum { example, card, how, library, topics, summary };

    /// The examples that the tour goes through: all that are built, or those of the topic.
    fn isOnRoute(self: *const Tour, stop: usize) bool {
        if (!isBuilt(stop)) return false;
        return !self.browsing or topicOf(stop) == topicOf(self.stop);
    }

    fn routeLength(self: *const Tour) usize {
        var count: usize = 0;
        for (0..stops.len) |stop| count += @intFromBool(self.isOnRoute(stop));
        return count;
    }

    fn routeIndex(self: *const Tour) usize {
        var count: usize = 0;
        for (0..self.stop) |stop| count += @intFromBool(self.isOnRoute(stop));
        return count;
    }

    fn nextStop(self: *const Tour) ?usize {
        for (self.stop + 1..stops.len) |stop| if (self.isOnRoute(stop)) return stop;
        return null;
    }

    /// The first example of the tour.
    pub fn start() Tour {
        var tour: Tour = .{};
        tour.stop = @intCast(for (0..stops.len) |stop| {
            if (isBuilt(stop)) break stop;
        } else 0);
        return tour;
    }

    fn open(self: *Tour, stop: usize) Command {
        self.stop = @intCast(stop);
        self.complete = false;
        self.saw_lock = false;
        self.screen = .example;
        return .begin;
    }

    fn openCard(self: *Tour) void {
        self.screen = .card;
        self.card_ms = 0;
    }

    /// After the guide: the next example, a typing break, or the end.
    fn advance(self: *Tour) Command {
        const next = self.nextStop();
        if (!self.browsing and !self.halfway_done and self.stop < halfway and (next == null or next.? >= halfway)) {
            self.halfway_done = true;
            return .halfway;
        }
        if (next) |stop| return self.open(stop);
        if (self.browsing) {
            self.screen = .library;
            return .none;
        }
        return .finale;
    }

    /// Goes on after the halfway break.
    pub fn afterHalfway(self: *Tour) Command {
        if (self.nextStop()) |stop| return self.open(stop);
        return .finale;
    }

    pub fn showSummary(self: *Tour) void {
        self.screen = .summary;
    }

    /// Whether the system's own screens show, with the example on them.
    pub fn showsSystem(self: *const Tour) bool {
        return self.screen == .example;
    }

    /// Looks at the system after a key or a tick, and opens the guide when the task is done.
    /// Returns whether it opened.
    pub fn watch(self: *Tour, facts: Facts) bool {
        if (self.screen != .example or self.complete) return false;
        if (facts.locked) self.saw_lock = true;
        const done = switch (stops[self.stop].check) {
            .planned => false,
            .page_two => facts.on_home and facts.page == 1,
            .lock_and_unlock => self.saw_lock and !facts.locked,
            .find_ssh => facts.in_search and std.mem.eql(u8, facts.search_pick, "ssh"),
        };
        if (!done) return false;
        self.complete = true;
        self.seen |= @as(u32, 1) << @intCast(self.stop);
        self.openCard();
        return true;
    }

    /// Esc on Home during an example: the guide opens early.
    pub fn pause(self: *Tour) void {
        self.openCard();
    }

    pub fn tick(self: *Tour, elapsed_ms: u32) void {
        self.card_ms +|= elapsed_ms;
    }

    pub fn tickInterval(self: *const Tour) ?u32 {
        return if (self.screen == .card and self.card_ms < settle_ms) settle_ms - self.card_ms else null;
    }

    pub fn handleKey(self: *Tour, event: kit.KeyEvent) Command {
        if (!event.down) return .none;
        if (event.is(.help) and (self.screen == .card or self.screen == .example)) {
            self.how_from = self.screen;
            self.screen = .how;
            return .none;
        }
        switch (self.screen) {
            .example => {},
            .how => if (event.is(.esc)) {
                self.screen = self.how_from;
                return if (self.screen == .example) .resume_example else .none;
            },
            .card => {
                if (event.is(.esc)) {
                    self.screen = .example;
                    return .resume_example;
                }
                if (event.is(.tab)) self.screen = .library;
                if (event.is(.enter) and self.card_ms >= settle_ms) return self.advance();
            },
            .library => if (event.is(.esc)) {
                self.screen = .summary;
            } else if (event.is(.enter)) {
                self.topic_rows = .{};
                self.screen = .topics;
            } else if (kit.nav(event)) |direction| {
                const count: isize = @intCast(std.meta.fieldNames(Topic).len);
                const row = 3;
                const step: isize = switch (direction) {
                    .up => -row,
                    .down => row,
                    .left => -1,
                    .right => 1,
                    else => 0,
                };
                self.topic.selected = @intCast(@mod(@as(isize, @intCast(self.topic.selected)) + step, count));
            },
            .topics => if (event.is(.esc)) {
                self.screen = .library;
            } else if (self.topic_rows.handleKey(event, per_topic)) |happened| if (happened == .confirm) {
                const stop = self.topic.selected * per_topic + happened.confirm;
                if (isBuilt(stop)) {
                    self.browsing = true;
                    return self.open(stop);
                }
            },
            .summary => if (event.is(.esc)) {
                self.screen = .library;
            } else if (self.summary_rows.handleKey(event, summary_labels.len)) |happened| if (happened == .confirm) {
                return switch (happened.confirm) {
                    0 => .leave,
                    1 => none: {
                        self.screen = .library;
                        break :none .none;
                    },
                    else => .keyboard_guide,
                };
            },
        }
        return .none;
    }

    /// Tab on the guide opens all topics: the system passes the tap of Tab as a key.
    pub fn tapped(self: *Tour, key: kit.NamedKey) Command {
        return self.handleKey(.{ .key = .{ .named = key }, .down = true });
    }

    /// The hints while an example shows on the system's screens: its first key, and Esc for
    /// the guide.
    pub fn exerciseHints(self: *const Tour, facts: Facts, buffer: *[3]kit.widgets.Hint) []const kit.widgets.Hint {
        const stop = stops[self.stop];
        var count: usize = 0;
        if (!self.complete) {
            buffer[count] = if (stop.check == .find_ssh and facts.in_search) .{ .key = "type", .action = "ssh" } else stop.first;
            count += 1;
        }
        buffer[count] = if (facts.in_search) .{ .key = "esc", .action = "home" } else .{ .key = "esc", .action = "guide" };
        count += 1;
        if (self.complete) {
            buffer[count] = .{ .key = "ok", .action = "done" };
            count += 1;
        }
        return buffer[0..count];
    }

    const summary_labels = [_][]const u8{ "Continue to Home", "Explore all topics", "Keyboard guide" };

    fn nextTitle(self: *const Tour) []const u8 {
        const next = self.nextStop();
        if (!self.browsing and !self.halfway_done and self.stop < halfway and (next == null or next.? >= halfway)) return "A capital Q";
        if (next) |stop| return stops[stop].title;
        return if (self.browsing) "All topics" else "One last hello";
    }

    fn seenCount(self: *const Tour) usize {
        return @popCount(self.seen);
    }

    fn viewCard(self: *const Tour, ui: *kit.Ui, thumbnail: ?*const Thumbnail) void {
        const stop = stops[self.stop];
        const step = self.routeIndex() + 1;
        const total = self.routeLength();
        ui.title(ui.print("guide {d}/{d} / {s}", .{ step, total, if (self.complete) "done" else "paused" }));
        // Fn+H has no room in the bar, so the card names it under the next example.
        ui.hints(&.{
            .{ .key = "ent", .action = if (self.complete) "next" else "skip" },
            .{ .key = "esc", .action = "resume" },
            .{ .key = "tab", .action = "all" },
        });
        const picture = if (thumbnail) |shown| ui.paint(shown, drawThumbnail).size(Thumbnail.width + 2, Thumbnail.height + 2) else ui.box().size(Thumbnail.width + 2, Thumbnail.height + 2).border(.main);
        ui.add(.{
            lessons.meter(ui, step, total),
            ui.text(stop.title).color(.highlight).paddingX(.small),
            ui.row().gap(.medium).paddingX(.small).children(.{
                picture,
                ui.text(if (self.complete) stop.takeaway else stop.task).wrap().width(beside_picture).color(.name),
            }),
            ui.row().gap(.medium).paddingX(.small).children(.{
                ui.textf("Next  {s}", .{self.nextTitle()}).grow().ellipsis(),
                ui.keyBadge("fn+h"),
                ui.text("how"),
            }),
        });
    }

    fn viewHow(self: *const Tour, ui: *kit.Ui) void {
        const stop = stops[self.stop];
        var lower: [32]u8 = undefined;
        ui.title(ui.keepBytes(std.ascii.lowerString(lower[0..@min(stop.title.len, lower.len)], stop.title[0..@min(stop.title.len, lower.len)])));
        ui.hint("esc", "back");
        const column = ui.column().gap(.medium).paddingX(.small);
        for (stop.how, 0..) |line, index| {
            _ = column.child(ui.row().gap(.medium).children(.{
                ui.textf("{d}", .{index + 1}).color(.highlight),
                ui.text(line).wrap().grow().color(.name),
            }));
        }
        ui.add(column);
    }

    fn viewLibrary(self: *const Tour, ui: *kit.Ui) void {
        ui.title("explore qubix");
        ui.hints(&.{ .{ .key = "fxzc", .action = "move" }, .{ .key = "ent", .action = "open" }, .{ .key = "esc", .action = "done" } });
        const grid = ui.column().gap(.px(kit.ui.screen_gap));
        for (0..2) |row| {
            const line = ui.row().gap(.px(kit.ui.screen_gap));
            for (0..3) |column| {
                const index = row * 3 + column;
                const topic: Topic = @fromBackingInt(@intCast(index));
                _ = line.child(ui.tile(topic.icon(), topic.label(), index == self.topic.selected));
            }
            _ = grid.child(line);
        }
        ui.add(grid);
    }

    fn viewTopics(self: *const Tour, ui: *kit.Ui) void {
        const topic: Topic = @fromBackingInt(@intCast(self.topic.selected));
        var lower: [16]u8 = undefined;
        ui.title(ui.print("tour / {s}", .{std.ascii.lowerString(&lower, topic.label())}));
        ui.hints(&.{ .{ .key = "f/x", .action = "move" }, .{ .key = "ent", .action = "try" }, .{ .key = "esc", .action = "back" } });
        var items: [per_topic]kit.ui.ListItem = undefined;
        for (&items, 0..) |*item, offset| {
            const stop = self.topic.selected * per_topic + offset;
            const done = self.seen & (@as(u32, 1) << @intCast(stop)) != 0;
            item.* = .{ .label = stops[stop].title, .value = if (!isBuilt(stop)) "Planned" else if (done) "Done" else "Try", .value_color = if (done) .highlight else null };
        }
        ui.add(ui.list(&self.topic_rows, &items, .{ .compact = true }));
    }

    fn viewSummary(self: *const Tour, ui: *kit.Ui) void {
        ui.title("your qubix");
        ui.hints(&.{ .{ .key = "f/x", .action = "move" }, .{ .key = "ent", .action = "select" }, .{ .key = "esc", .action = "more" } });
        const items = [_]kit.ui.ListItem{
            .{ .label = summary_labels[0] },
            .{ .label = summary_labels[1], .value = ui.print("{d}", .{stops.len}) },
            .{ .label = summary_labels[2], .value = ui.print("{d}", .{lessons.lessons.len}) },
        };
        ui.add(.{
            ui.textf("{d} of {d} examples tried", .{ self.seenCount(), stops.len }).color(.highlight).paddingX(.small),
            ui.list(&self.summary_rows, &items, .{}),
        });
    }

    pub fn view(self: *const Tour, ui: *kit.Ui, thumbnail: ?*const Thumbnail) void {
        switch (self.screen) {
            .example => {},
            .card => self.viewCard(ui, thumbnail),
            .how => self.viewHow(ui),
            .library => self.viewLibrary(ui),
            .topics => self.viewTopics(ui),
            .summary => self.viewSummary(ui),
        }
    }
};

/// The screen of the example, small, as the guide shows it beside the takeaway.
pub const Thumbnail = struct {
    pub const width = 132;
    pub const height = 70;
    rgb: [width * height * 3]u8 = undefined,

    /// Takes every few pixels of the canvas, which holds the screen of the example.
    pub fn capture(self: *Thumbnail, canvas: *const kit.Canvas) void {
        const scale = canvas.scale;
        for (0..height) |y| for (0..width) |x| {
            const from_x = x * kit.width / width * scale;
            const from_y = y * kit.height / height * scale;
            const color = canvas.pixels[from_y * kit.width * scale + from_x];
            self.rgb[(y * width + x) * 3 ..][0..3].* = .{ color.r, color.g, color.b };
        };
    }
};

fn drawThumbnail(thumbnail: *const Thumbnail, canvas: *kit.Canvas, rect: kit.Rect, theme: *const kit.Theme) void {
    canvas.stroke(rect, 1, theme.main);
    canvas.image(.{ .x = rect.x + 1, .y = rect.y + 1, .w = Thumbnail.width, .h = Thumbnail.height }, &thumbnail.rgb);
}

fn pressed(named: kit.NamedKey) kit.KeyEvent {
    return .{ .key = .{ .named = named }, .down = true };
}

test "a done example opens the guide once, and Enter waits before it goes on" {
    var tour: Tour = .start();
    try std.testing.expectEqual(0, tour.stop);
    try std.testing.expect(!tour.watch(.{ .page = 0 }));
    try std.testing.expect(tour.watch(.{ .page = 1 }));
    try std.testing.expectEqual(.card, tour.screen);
    try std.testing.expectEqual(.none, tour.handleKey(pressed(.enter)));
    try std.testing.expectEqual(.resume_example, tour.handleKey(pressed(.esc)));
    // Resumed: no second interruption.
    try std.testing.expect(!tour.watch(.{ .page = 1 }));
    tour.pause();
    tour.tick(settle_ms);
    try std.testing.expectEqual(.begin, tour.handleKey(pressed(.enter)));
    try std.testing.expectEqual(1, tour.stop);
}

test "lock and unlock, then search for ssh, then the halfway break and the finale" {
    var tour: Tour = .start();
    tour.stop = 1;
    try std.testing.expect(!tour.watch(.{ .locked = true }));
    try std.testing.expect(tour.watch(.{}));
    tour.tick(settle_ms);
    try std.testing.expectEqual(.begin, tour.handleKey(pressed(.enter)));
    try std.testing.expectEqual(4, tour.stop);
    try std.testing.expect(!tour.watch(.{ .in_search = true, .on_home = false, .search_pick = "settings" }));
    try std.testing.expect(tour.watch(.{ .in_search = true, .on_home = false, .search_pick = "ssh" }));
    tour.tick(settle_ms);
    try std.testing.expectEqual(.halfway, tour.handleKey(pressed(.enter)));
    try std.testing.expectEqual(.finale, tour.afterHalfway());
    try std.testing.expectEqual(2, @popCount(tour.seen));
}

test "tab opens all topics, where a planned example stays shut" {
    var tour: Tour = .start();
    tour.pause();
    try std.testing.expectEqual(.none, tour.tapped(.tab));
    try std.testing.expectEqual(.library, tour.screen);
    _ = tour.handleKey(pressed(.enter));
    for (0..2) |_| _ = tour.handleKey(.{ .key = .{ .character = 'x' }, .down = true });
    try std.testing.expectEqual(.none, tour.handleKey(pressed(.enter))); // Quick Controls is planned
    for (0..2) |_| _ = tour.handleKey(.{ .key = .{ .character = 'f' }, .down = true });
    try std.testing.expectEqual(.begin, tour.handleKey(pressed(.enter)));
    try std.testing.expect(tour.browsing);
    try std.testing.expect(tour.watch(.{ .page = 1 }));
    tour.tick(settle_ms);
    // The next example of the topic.
    try std.testing.expectEqual(.begin, tour.handleKey(pressed(.enter)));
    try std.testing.expectEqual(1, tour.stop);
}

test "the summary leaves for Home, or replays the keyboard guide" {
    var tour: Tour = .start();
    tour.showSummary();
    try std.testing.expectEqual(.leave, tour.handleKey(pressed(.enter)));
    _ = tour.handleKey(.{ .key = .{ .character = 'x' }, .down = true });
    _ = tour.handleKey(.{ .key = .{ .character = 'x' }, .down = true });
    try std.testing.expectEqual(.keyboard_guide, tour.handleKey(pressed(.enter)));
}

test "how to opens from the guide and returns to it" {
    var tour: Tour = .start();
    tour.pause();
    _ = tour.handleKey(pressed(.help));
    try std.testing.expectEqual(.how, tour.screen);
    try std.testing.expectEqual(.none, tour.handleKey(pressed(.esc)));
    try std.testing.expectEqual(.card, tour.screen);
}
