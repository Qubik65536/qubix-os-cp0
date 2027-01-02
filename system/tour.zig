//! The launcher tour: 24 examples in six topics, each tried on the real screens of the system.
//!
//! Before an example the guide says what to do, and what that changes on the device: Enter starts
//! it and C skips it. An example starts on its screen with the selection in place: Home, or a built-in app that
//! the system opens as Home does. The system tells the tour what happens: what it shows, and
//! which app came to the front, left it or was closed. When the task is done, the guide opens
//! once: what you did, what you learned and the next example. Enter goes on, Esc resumes the
//! same attempt and Tab opens all topics. For 0.3 s after the guide opens, Enter does nothing,
//! so a double press can't skip an example. Esc on Home opens the guide early, as paused.
//!
//! The system can't see inside an app: on the device the app reads the keys itself. So an
//! example is done when the system sees its result: a page of Home, the lock screen, a search,
//! the settings file after Settings, the number keys, or apps opened, closed and resumed.
//! Where the result stays inside the app, such as a zoomed photo in Camera, only the app can
//! see it. The system opens the app with QUBIX_EXAMPLE set to the example's name, and an app
//! that sees the result reports "example done" (kit/example.zig). Esc at the top of the app
//! then brings the guide back as done, and without the report as tried. Examples that compare
//! apps list them when one quits: F/X and Enter open another, and Esc opens the guide.

const std = @import("std");
const kit = @import("kit");
const apps = @import("apps.zig");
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

/// Where an example starts.
pub const Start = union(enum) {
    /// Home, on its first page and first tile.
    home,
    /// A built-in app, by its name on Home.
    app: []const u8,
    /// Apps to compare: the first opens, and Esc at its top lists them all.
    list: []const []const u8,
};

/// How the system tells that an example is done.
pub const Check = enum {
    page_two,
    lock_and_unlock,
    find_ssh,
    /// EXT Power in row 3 of Quick Controls, after Settings was opened.
    quick_swap,
    /// A screen timeout of 5 min, after Settings has left the front.
    timeout,
    /// A position key on two pages of Home, and a favourite key.
    number_keys,
    /// Settings closed in the switcher, then GPS resumed from it.
    close_and_resume,
    /// GPS out of the front, another app in front, then GPS back.
    keep_recording,
    /// Every app of the list opened.
    visit_all,
    /// The result stays in the app: coming back from it is tried, not done.
    tried,
};

/// A setting of the device that an example changes.
pub const PutBack = enum { nothing, order, timeout };

pub const Stop = struct {
    title: []const u8,
    /// What to do, in one line.
    task: []const u8,
    /// What it changes on the device, or that it only uses samples. The guide says it before the
    /// example begins. See practice.zig for the samples.
    effect: []const u8,
    /// What the guide says once it is done.
    takeaway: []const u8,
    /// The three steps of How to.
    how: [3][]const u8,
    start: Start = .home,
    /// The name that the app it starts in gets as QUBIX_EXAMPLE, such as camera-zoom. It stays
    /// the same, as apps compare it.
    name: []const u8 = "",
    check: Check = .tried,
    /// The setting that it really changes, which the guide offers to put back.
    put_back: PutBack = .nothing,
    /// The key that starts it on Home, and what it does, for the hint bar. Examples that start
    /// in an app have the app's tile selected on Home: Enter opens it again.
    first: kit.widgets.Hint = .{ .key = "Ent", .action = "Open" },
};

const network_tools = [_][]const u8{ "network", "ssh", "tailscale" };
const sound_tools = [_][]const u8{ "recorder", "tracker" };
const games = [_][]const u8{ "trace", "bank-shot", "key-lab" };

pub const stops = [_]Stop{
    .{ .title = "Turn the Page", .task = "Move to the second page of Home.", .effect = "It changes nothing.", .takeaway = "You reached page 2. Z goes back across the edge.", .check = .page_two, .first = .{ .key = "C", .action = "Move Right" }, .how = .{
        "Start on Home. Press C three times to reach page two.",
        "Watch the page dots. Z moves left and F/X changes rows.",
        "Enter opens a tile. Hold Esc to return Home.",
    } },
    .{ .title = "Lock and Unlock", .task = "Lock, then return to the same place.", .effect = "It changes nothing.", .takeaway = "Hold Tab anywhere. Unlocking keeps your place.", .check = .lock_and_unlock, .first = .{ .key = "Hold Tab", .action = "Lock" }, .how = .{
        "Hold Tab until the screen locks. This works on any screen.",
        "Release Tab. Tap Tab once, then press Enter to unlock.",
        "You return to the same place, even in the middle of a search.",
    } },
    .{ .title = "Quick Controls", .task = "Replace Airplane with EXT Power.", .effect = "It changes the order of your Quick Controls. You can put it back.", .takeaway = "EXT Power is now in row 3. Airplane is a spare.", .check = .quick_swap, .put_back = .order, .first = .{ .key = "D", .action = "Controls" }, .how = .{
        "On Home, press D to see six rows. Press Esc to go back to Home.",
        "Press Space, type quick, then press Enter for all 8 rows in Settings.",
        "Press 3 to pick Airplane. Press 7 to swap in EXT Power. Esc returns.",
    } },
    .{ .title = "Settings", .task = "Set Screen Timeout to 5 min.", .effect = "It changes your Screen Timeout. You can put it back.", .takeaway = "Display shows when the screen sleeps.", .start = .{ .app = "settings" }, .name = "settings-timeout", .check = .timeout, .put_back = .timeout, .how = .{
        "Display is highlighted. Press Enter to open it.",
        "Select Screen Timeout and tap C until it says 5 min.",
        "Press Esc until Settings closes. The guide checks the timeout.",
    } },
    .{ .title = "The Qubix Prompt", .task = "Find SSH from Home.", .effect = "It changes nothing.", .takeaway = "In Search, letters type. On Home, C moves right.", .check = .find_ssh, .first = .{ .key = "Spc", .action = "Search" }, .how = .{
        "Press Space on Home. Fn+M jumps down three results.",
        "Fn+L moves back three. Fn+F and Fn+X move one row.",
        "Type ssh to narrow the list. Enter opens a match.",
    } },
    .{ .title = "One Field, Two Inputs", .task = "Rename Hello with a Chinese word.", .effect = "It uses sample folders. Yours stay as they are.", .takeaway = "Tab shows the file keys. Ctrl+Space keeps the text.", .start = .{ .app = "files" }, .name = "files-rename", .how = .{
        "In Files press Tab for N, M, R and D. R renames a folder, such as Hello.",
        "Add a space. Ctrl+Space switches to Pinyin. Type shijie, press 1.",
        "Press Ctrl+Space again and type ! to finish. Esc returns.",
    } },
    .{ .title = "Editor", .task = "Copy a line, check notes, find square.", .effect = "It uses sample files. Yours stay as they are.", .takeaway = "Ctrl+M selects, and Ctrl+F finds text while editing.", .start = .{ .app = "editor" }, .name = "editor-find", .how = .{
        "Press Enter to edit. Tab indents in Edit.",
        "Ctrl+M sets a mark. Fn+X selects down. Ctrl+C copies.",
        "Ctrl+Tab switches files. Ctrl+F finds square. Esc returns.",
    } },
    .{ .title = "Calculator", .task = "Plot the function x^2.", .effect = "It starts with an empty history. Yours stays as it is.", .takeaway = "The curve shows y = 4 at x = 2.", .start = .{ .app = "calculator" }, .name = "calculator-plot", .how = .{
        "Press Tab for tools. Plot Graph is highlighted.",
        "Press Enter. It inserts plot(x^2) at the prompt.",
        "Press Enter again to draw the curve. Esc returns.",
    } },
    .{ .title = "Find Apps in Store", .task = "Find Field Notes by code N42.", .effect = "It shows a sample list. Nothing is installed.", .takeaway = "A share code can find an app by itself.", .start = .{ .app = "store" }, .name = "store-code", .how = .{
        "Press C twice in Store to move from Browse to Updates.",
        "Press Space and type N42 to find Field Notes by share code.",
        "Esc closes the search. Esc again returns.",
    } },
    .{ .title = "Shortcuts and Favourites", .task = "Open apps with 2 on two pages, then 7.", .effect = "The apps open with samples. No radio is used.", .takeaway = "Key 2 follows the page. Key 7 opens its favourite anywhere.", .check = .number_keys, .first = .{ .key = "2", .action = "Open" }, .how = .{
        "Press 2 on Home, then Esc. 1 to 6 follow the visible tiles.",
        "Press C three times for page two. Press 2 again, then Esc.",
        "Press 7: it opens its favourite, Messages, from any page.",
    } },
    .{ .title = "App Switcher", .task = "Close Settings, then resume GPS.", .effect = "GPS plays a sample walk. Its cap isn't used.", .takeaway = "Backspace closed Settings. GPS kept recording.", .check = .close_and_resume, .first = .{ .key = "Fn+Tab", .action = "Switch" }, .how = .{
        "Open GPS and hold Esc. Open Settings and hold Esc.",
        "Fn+Tab opens the switcher. Select Settings. Backspace closes it.",
        "Select GPS and press Enter. It kept running.",
    } },
    .{ .title = "Network Tools", .task = "Explore Network, SSH and Tailscale.", .effect = "It shows your networks. Looking changes nothing.", .takeaway = "T in Tailscale shows your saved networks.", .start = .{ .list = &network_tools }, .check = .visit_all, .how = .{
        "Start in Network. Esc lists the three tools. X then Enter opens SSH.",
        "From SSH, press Esc, X and Enter to open Tailscale.",
        "Press T for saved networks. Esc in the list opens the guide.",
    } },
    .{ .title = "Messages by Radio", .task = "Talk while your draft stays in Chat.", .effect = "A made-up contact answers. Nothing is sent.", .takeaway = "Talk shows new texts. Tab returns to Chat.", .start = .{ .app = "messages" }, .name = "messages-radio", .how = .{
        "In Messages, press Tab to switch from Chat to Talk.",
        "Hold Space to talk. Release it to listen.",
        "Tab returns to Chat. Esc returns.",
    } },
    .{ .title = "NFC Cards", .task = "Share the note from this tag.", .effect = "It reads a sample tag. The cap isn't used.", .takeaway = "You can read a tag or share a note.", .start = .{ .app = "nfc" }, .name = "nfc-share", .how = .{
        "A sample tag lies on the reader. A real one needs the CC1101 cap.",
        "Press S to open Share for the note.",
        "Compare Write a Tag and Share by Tap. Esc returns.",
    } },
    .{ .title = "Camera", .task = "Take and review a zoomed photo.", .effect = "It shows a drawn scene. Your photos stay as they are.", .takeaway = "Z/C zoom. Press 4 for Gallery.", .start = .{ .app = "camera" }, .name = "camera-zoom", .how = .{
        "Press C to zoom in. Watch the marker on the left.",
        "Press 6 or Enter to take a photo. Press 4 to open Gallery.",
        "Esc returns to the same framing. Esc again returns.",
    } },
    .{ .title = "Keyboard and Mouse", .task = "Switch from typing to mouse control.", .effect = "A made-up computer answers. USB and Bluetooth stay as they are.", .takeaway = "Switch modes to control a pointer or type.", .start = .{ .app = "keyboard" }, .name = "keyboard-mouse", .how = .{
        "Press Enter on USB Cable.",
        "Fn+Esc sends Esc to the computer. Esc returns to Devices.",
        "Press Fn+Space for Modes, then 2 for Mouse.",
    } },
    .{ .title = "GPS Track", .task = "Keep recording while you use Editor.", .effect = "GPS plays a sample walk. The track isn't kept.", .takeaway = "GPS kept recording while Editor was in front.", .start = .{ .app = "gps" }, .name = "gps-record", .check = .keep_recording, .how = .{
        "GPS opens. Enter records. C turns to Position and Trip.",
        "Hold Esc for Home. GPS keeps recording. Find Editor with Space.",
        "Press Fn+Tab, Z for GPS and Enter. The time has moved on.",
    } },
    .{ .title = "Audio Scope", .task = "Look for clipping in the waveform.", .effect = "It shows a sample tone. The microphone isn't used.", .takeaway = "Spectrum shows the frequency peaks.", .start = .{ .app = "scope" }, .name = "scope-clipping", .how = .{
        "A sample tone stands in for the microphone in all three views.",
        "Tap C to see Waveform. Look for the flat peaks.",
        "Tap C again for Spectrum. Esc returns.",
    } },
    .{ .title = "Sub-GHz Listener", .task = "Find recent radio bursts.", .effect = "It plays a sample recording. The cap isn't used.", .takeaway = "Compare bursts with signal levels.", .start = .{ .app = "listener" }, .name = "listener-bursts", .how = .{
        "A sample recording plays. Real signals need the CC1101 cap.",
        "Use Z/C to compare Levels, Scope and Bursts.",
        "Esc returns.",
    } },
    .{ .title = "Infrared Remote", .task = "Try Sound, then find Back on TV.", .effect = "It uses sample remotes. Nothing is sent.", .takeaway = "Tab changes remotes. N turns a page.", .start = .{ .app = "infrared" }, .name = "infrared-back", .how = .{
        "Tap Tab on the TV remote to switch to Sound.",
        "Tap Tab again to return to TV. Holding Tab locks.",
        "Press N to find Back on page two. Esc returns.",
    } },
    .{ .title = "Linux Terminal", .task = "Compare 40 and 80 column views.", .effect = "It opens your own shell. This task changes nothing.", .takeaway = "F6 switches the terminal width.", .start = .{ .app = "terminal" }, .name = "terminal-columns", .how = .{
        "Terminal opens the local Linux shell.",
        "Press Fn+6 (F6) to change from 40 to 80 columns.",
        "Press F6 again. Type exit to end the shell and return.",
    } },
    .{ .title = "Run a Script", .task = "Check the output of a script.", .effect = "It runs a sample script. Yours stay as they are.", .takeaway = "Check the output and exit status after each run.", .start = .{ .app = "python" }, .name = "python-output", .how = .{
        "Open Python. Select a script.",
        "Enter runs it and shows the output.",
        "Check the exit status: zero means it worked. Esc returns.",
    } },
    .{ .title = "Recorder and Tracker", .task = "Record a note, then open Tracker.", .effect = "It records a sample tone, which isn't kept.", .takeaway = "Timed notes link text to a moment in a recording.", .start = .{ .list = &sound_tools }, .check = .visit_all, .how = .{
        "Tap R or Space to start. Tap either key again to save.",
        "Read the timed notes. Esc lists Recorder and Tracker.",
        "Press X to select Tracker and Enter to view its pattern.",
    } },
    .{ .title = "Games and Demos", .task = "Explore all three games.", .effect = "It changes nothing.", .takeaway = "Key Lab shows the keys you press.", .start = .{ .list = &games }, .check = .visit_all, .how = .{
        "Start in Trace: Esc skips its guide. Esc, F and Enter quit it.",
        "The list has Bank Shot next. Look for its rover and its mirrors.",
        "Quit it too, and open Key Lab. Compare the highlighted keys.",
    } },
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

/// Something that happened on the system during an example.
pub const Happened = union(enum) {
    none,
    /// An app came to the front: opened, or resumed.
    opened: struct { app: []const u8, by: By, page: usize = 0 },
    /// The app in front left it: it quit, or a held key or Fn+Tab took it out of the front. An
    /// app opened for the example may have reported it done.
    left: struct { app: []const u8, leave: kit.Leave, example_done: bool = false },
    /// An open app was closed in the switcher.
    closed: []const u8,
};

/// How an app came to the front.
pub const By = enum { tile, position_key, favourite_key, all_apps, search, switcher, unlock, tour };

/// What the system shows while an example runs, as far as the examples need to know.
pub const Facts = struct {
    on_home: bool = true,
    page: usize = 0,
    page_count: usize = 1,
    locked: bool = false,
    in_search: bool = false,
    /// The name of the selected search result.
    search_pick: []const u8 = "",
    /// The settings as the file has them.
    values: ?*const kit.settings.Values = null,
    happened: Happened = .none,
};

/// What the tour asks of the system after a key.
pub const Command = enum {
    none,
    /// Put the screens as the current example starts: Home, first page, first tile, and the
    /// example's app in front when it has one.
    begin,
    /// Show the system's screens again, as they were.
    resume_example,
    /// Open the app chosen in the list of the example.
    open_app,
    /// The halfway typing break, then the tour goes on.
    halfway,
    /// The last typing break, then the summary.
    finale,
    /// Leave the tour for Home.
    leave,
    /// An example is over, and the guide shows. Its apps with samples end.
    end_example,
    /// Put the setting of the example back as it was.
    put_back,
    /// Replay the keyboard guide, then come back to the summary.
    keyboard_guide,
};

/// How an attempt ended.
pub const Result = enum {
    /// The system saw the result.
    done,
    /// The result stays in the app: you came back from it.
    tried,
};

fn bit(index: usize) u8 {
    return @as(u8, 1) << @intCast(index);
}

pub const Tour = struct {
    stop: u8 = 0,
    /// The examples done or tried, one bit each.
    seen: u32 = 0,
    /// Of those, the ones only tried.
    tried: u32 = 0,
    /// All topics was used to open this example: the next one stays in its topic.
    browsing: bool = false,
    halfway_done: bool = false,
    /// This attempt is over. Resuming it doesn't open the guide again.
    complete: bool = false,
    result: Result = .done,
    /// The lock screen showed during this attempt.
    saw_lock: bool = false,
    /// What this attempt has seen so far, one bit each, as its check counts them.
    progress: u8 = 0,
    /// The app that the list of the example opens next.
    to_open: []const u8 = "",
    screen: Screen = .intro,
    /// The settings as this attempt began, and whether the one of the example differs since.
    before: ?kit.settings.Values = null,
    change: enum { none, made, put_back } = .none,
    /// Where How to returns to.
    how_from: Screen = .card,
    /// Time since the guide opened.
    card_ms: u32 = settle_ms,
    topic: kit.TabsState = .{},
    topic_rows: kit.ListState = .{},
    list_rows: kit.ListState = .{},
    summary_rows: kit.ListState = .{},

    pub const Screen = enum { intro, example, list, card, how, library, topics, summary };

    /// The examples that the tour goes through: all of them, or those of the topic.
    fn isOnRoute(self: *const Tour, stop: usize) bool {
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
        return .{};
    }

    /// Shows what an example is about, before it starts.
    fn introduce(self: *Tour, stop: usize) Command {
        self.stop = @intCast(stop);
        self.complete = false;
        self.change = .none;
        self.screen = .intro;
        self.card_ms = 0;
        return .end_example;
    }

    /// Starts an example, as Enter does after the guide said what it is about.
    pub fn open(self: *Tour, stop: usize) Command {
        self.stop = @intCast(stop);
        self.complete = false;
        self.saw_lock = false;
        self.progress = 0;
        self.change = .none;
        self.list_rows = .{};
        self.screen = .example;
        return .begin;
    }

    /// The app that the system opens as the example begins, if it starts in one.
    pub fn startApp(self: *const Tour) ?[]const u8 {
        return switch (stops[self.stop].start) {
            .home => null,
            .app => |name| name,
            .list => |names| names[0],
        };
    }

    /// The name of the example for the app, while the example runs and starts in that app: the
    /// system opens the app with it.
    pub fn exampleFor(self: *const Tour, app: []const u8) ?[]const u8 {
        if (self.screen != .example or self.complete) return null;
        const stop = stops[self.stop];
        if (stop.start != .app or !std.mem.eql(u8, stop.start.app, app)) return null;
        return stop.name;
    }

    /// The app that the list chose.
    pub fn appToOpen(self: *const Tour) []const u8 {
        return self.to_open;
    }

    /// Whether the app belongs to the example: the one it starts in, or one of its list.
    fn isExampleApp(self: *const Tour, name: []const u8) bool {
        return switch (stops[self.stop].start) {
            .home => false,
            .app => |app| std.mem.eql(u8, app, name),
            .list => |names| listIndex(names, name) != null,
        };
    }

    fn openCard(self: *Tour) void {
        self.screen = .card;
        self.card_ms = 0;
    }

    fn finish(self: *Tour, result: Result) void {
        self.complete = true;
        self.result = result;
        const mask = @as(u32, 1) << @intCast(self.stop);
        // Done once stays done.
        const was_done = self.seen & mask != 0 and self.tried & mask == 0;
        self.seen |= mask;
        switch (result) {
            .done => self.tried &= ~mask,
            .tried => if (!was_done) {
                self.tried |= mask;
            },
        }
        self.openCard();
    }

    /// After the guide: the next example, a typing break, or the end.
    fn advance(self: *Tour) Command {
        const next = self.nextStop();
        if (!self.browsing and !self.halfway_done and self.stop < halfway and (next == null or next.? >= halfway)) {
            self.halfway_done = true;
            return .halfway;
        }
        if (next) |stop| return self.introduce(stop);
        if (self.browsing) {
            self.screen = .library;
            return .end_example;
        }
        return .finale;
    }

    /// Goes on after the halfway break.
    pub fn afterHalfway(self: *Tour) Command {
        if (self.nextStop()) |stop| return self.introduce(stop);
        return .finale;
    }

    pub fn showSummary(self: *Tour) void {
        self.screen = .summary;
    }

    /// Whether the system's own screens show, with the example on them.
    pub fn showsSystem(self: *const Tour) bool {
        return self.screen == .example;
    }

    /// Counts what happened towards the check of the example.
    fn note(self: *Tour, happened: Happened) void {
        const stop = stops[self.stop];
        switch (happened) {
            .none => {},
            .opened => |app| switch (stop.check) {
                .quick_swap => if (std.mem.eql(u8, app.app, "settings")) {
                    self.progress |= bit(0);
                },
                .number_keys => switch (app.by) {
                    .position_key => self.progress |= if (app.page == 0) bit(0) else bit(1),
                    .favourite_key => self.progress |= bit(2),
                    else => {},
                },
                .keep_recording => if (!std.mem.eql(u8, app.app, "gps") and self.progress & bit(0) != 0) {
                    self.progress |= bit(1);
                },
                .visit_all => if (listIndex(stop.start.list, app.app)) |index| {
                    self.progress |= bit(index);
                },
                else => {},
            },
            .left => |app| switch (stop.check) {
                .timeout => if (std.mem.eql(u8, app.app, "settings")) {
                    self.progress |= bit(0);
                },
                .keep_recording => if (std.mem.eql(u8, app.app, "gps") and app.leave != .quit) {
                    self.progress |= bit(0);
                },
                else => {},
            },
            .closed => |name| if (stop.check == .close_and_resume and std.mem.eql(u8, name, "settings")) {
                self.progress |= bit(0);
            },
        }
    }

    fn isDone(self: *const Tour, facts: Facts) bool {
        const stop = stops[self.stop];
        const values = facts.values;
        const resumed: ?[]const u8 = if (facts.happened == .opened) facts.happened.opened.app else null;
        return switch (stop.check) {
            .page_two => facts.on_home and facts.page == 1,
            .lock_and_unlock => self.saw_lock and !facts.locked,
            .find_ssh => facts.in_search and std.mem.eql(u8, facts.search_pick, "ssh"),
            .quick_swap => self.progress & bit(0) != 0 and values != null and values.?.quick_controls[2] == .ext_power,
            .timeout => self.progress & bit(0) != 0 and values != null and values.?.screen_timeout == .@"5min",
            .number_keys => self.progress == bit(0) | bit(1) | bit(2),
            .close_and_resume => self.progress & bit(0) != 0 and resumed != null and std.mem.eql(u8, resumed.?, "gps") and facts.happened.opened.by == .switcher,
            .keep_recording => self.progress == bit(0) | bit(1) and resumed != null and std.mem.eql(u8, resumed.?, "gps"),
            .visit_all => self.progress == (bit(stop.start.list.len) - 1),
            .tried => false,
        };
    }

    /// Follows whether the setting of the example differs from before.
    fn followChange(self: *Tour, values: *const kit.settings.Values) void {
        const before = if (self.before) |*kept| kept else return;
        const is_changed = switch (stops[self.stop].put_back) {
            .nothing => false,
            .order => !std.meta.eql(before.quick_controls, values.quick_controls),
            .timeout => before.screen_timeout != values.screen_timeout,
        };
        if (is_changed) self.change = .made else if (self.change == .made) self.change = .none;
    }

    /// Puts the setting of the example back as it was before.
    pub fn putBack(self: *Tour, values: *kit.settings.Values) void {
        const before = if (self.before) |*kept| kept else return;
        switch (stops[self.stop].put_back) {
            .nothing => {},
            .order => values.quick_controls = before.quick_controls,
            .timeout => values.screen_timeout = before.screen_timeout,
        }
        self.change = .put_back;
    }

    /// Looks at the system after a key, a tick or an app, and opens the guide when the task is
    /// done, or when the example's app quits. Returns whether it took over the screen.
    pub fn watch(self: *Tour, facts: Facts) bool {
        if (self.screen != .example) return false;
        if (facts.values) |values| self.followChange(values);
        if (self.complete) return false;
        if (facts.locked) self.saw_lock = true;
        self.note(facts.happened);
        if (self.isDone(facts)) {
            self.finish(.done);
            return true;
        }
        // Esc at the top of the example's app: the list to compare, or the guide.
        if (facts.happened != .left or facts.happened.left.leave != .quit or !self.isExampleApp(facts.happened.left.app)) return false;
        switch (stops[self.stop].start) {
            .list => |names| {
                // The next app not seen yet is selected.
                self.list_rows = .{ .selected = for (names, 0..) |_, index| {
                    if (self.progress & bit(index) == 0) break index;
                } else 0 };
                self.screen = .list;
            },
            else => if (facts.happened.left.example_done)
                self.finish(.done)
            else if (stops[self.stop].check == .tried)
                self.finish(.tried)
            else
                self.openCard(),
        }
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
        return if ((self.screen == .card or self.screen == .intro) and self.card_ms < settle_ms) settle_ms - self.card_ms else null;
    }

    pub fn handleKey(self: *Tour, event: kit.KeyEvent) Command {
        if (!event.down) return .none;
        if (event.is(.help) and (self.screen == .intro or self.screen == .card or self.screen == .example or self.screen == .list)) {
            self.how_from = self.screen;
            self.screen = .how;
            return .none;
        }
        switch (self.screen) {
            .example => {},
            .intro => {
                if (event.is(.esc) or event.is(.tab)) {
                    self.screen = .library;
                } else if (event.is(.enter)) {
                    if (self.card_ms >= settle_ms) return self.open(self.stop);
                } else if (!event.repeat and kit.nav(event) == .right) return self.advance();
            },
            .how => if (event.is(.esc)) {
                self.screen = self.how_from;
                return if (self.screen == .example) .resume_example else .none;
            },
            .list => if (event.is(.esc)) {
                self.openCard();
            } else {
                const names = stops[self.stop].start.list;
                if (self.list_rows.handleKey(event, names.len)) |happened| if (happened == .confirm) {
                    self.to_open = names[happened.confirm];
                    self.screen = .example;
                    return .open_app;
                };
            },
            .card => {
                if (event.is(.esc)) {
                    self.screen = .example;
                    return .resume_example;
                }
                if (event.is(.tab)) self.screen = .library;
                if (event.is(.enter) and self.card_ms >= settle_ms) return self.advance();
                if (self.change == .made and kit.nav(event) == .left) return .put_back;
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
                self.browsing = true;
                return self.introduce(self.topic.selected * per_topic + happened.confirm);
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
    /// the guide. Once it is over, the system draws a mark after them: see drawDoneMark.
    pub fn exerciseHints(self: *const Tour, facts: Facts, buffer: *[2]kit.widgets.Hint) []const kit.widgets.Hint {
        const stop = stops[self.stop];
        var count: usize = 0;
        if (!self.complete) {
            buffer[count] = if (stop.check == .find_ssh and facts.in_search) .{ .key = "Type", .action = "SSH" } else stop.first;
            count += 1;
        }
        buffer[count] = if (facts.in_search) .{ .key = "Esc", .action = "Home" } else .{ .key = "Esc", .action = "Guide" };
        count += 1;
        return buffer[0..count];
    }

    const summary_labels = [_][]const u8{ "Continue to Home", "Explore All Topics", "Keyboard Guide" };

    fn nextTitle(self: *const Tour) []const u8 {
        const next = self.nextStop();
        if (!self.browsing and !self.halfway_done and self.stop < halfway and (next == null or next.? >= halfway)) return "A Capital Q";
        if (next) |stop| return stops[stop].title;
        return if (self.browsing) "All Topics" else "One Last Hello";
    }

    fn seenCount(self: *const Tour) usize {
        return @popCount(self.seen);
    }

    fn status(self: *const Tour) []const u8 {
        if (!self.complete) return "Paused";
        return if (self.result == .tried) "Tried" else "Done";
    }

    /// What the example is about and what it changes, before it starts.
    fn viewIntro(self: *const Tour, ui: *kit.Ui) void {
        const stop = stops[self.stop];
        const step = self.routeIndex() + 1;
        const total = self.routeLength();
        ui.title(ui.print("Guide {d}/{d}", .{ step, total }));
        ui.hints(&.{ .{ .key = "Ent", .action = "Start" }, .{ .key = "C", .action = "Skip" }, .{ .key = "Tab", .action = "All" } });
        ui.add(.{
            lessons.meter(ui, step, total),
            ui.text(stop.title).color(.highlight).paddingX(.small),
            ui.text(stop.task).wrap().color(.name).paddingX(.small),
            ui.text(stop.effect).wrap().grow().paddingX(.small),
            ui.row().gap(.medium).paddingX(.small).children(.{
                ui.box().grow(),
                ui.keyBadge("Fn+H"),
                ui.text("How"),
            }),
        });
    }

    fn viewCard(self: *const Tour, ui: *kit.Ui, thumbnail: ?*const Thumbnail) void {
        const stop = stops[self.stop];
        const step = self.routeIndex() + 1;
        const total = self.routeLength();
        ui.title(ui.print("Guide {d}/{d} / {s}", .{ step, total, self.status() }));
        // Fn+H has no room in the bar, so the card names it under the next example.
        ui.hints(&.{
            .{ .key = "Ent", .action = if (self.complete) "Next" else "Skip" },
            .{ .key = "Esc", .action = "Resume" },
            .{ .key = "Tab", .action = "All" },
        });
        const picture = if (thumbnail) |shown| ui.paint(shown, drawThumbnail).size(Thumbnail.width + 2, Thumbnail.height + 2) else ui.box().size(Thumbnail.width + 2, Thumbnail.height + 2).border(.main);
        ui.add(.{
            lessons.meter(ui, step, total),
            ui.text(stop.title).color(.highlight).paddingX(.small),
            ui.row().gap(.medium).paddingX(.small).children(.{
                picture,
                ui.column().gap(.small).children(.{
                    ui.text(if (self.complete) stop.takeaway else stop.task).wrap().width(beside_picture).color(.name),
                    switch (self.change) {
                        .none => ui.box(),
                        .made => ui.row().gap(.small).children(.{ ui.keyBadge("Z"), ui.text("Put It Back") }),
                        .put_back => ui.text("It is back."),
                    },
                }),
            }),
            ui.row().gap(.medium).paddingX(.small).children(.{
                ui.textf("Next  {s}", .{self.nextTitle()}).grow().ellipsis(),
                ui.keyBadge("Fn+H"),
                ui.text("How"),
            }),
        });
    }

    fn viewHow(self: *const Tour, ui: *kit.Ui) void {
        const stop = stops[self.stop];
        ui.title(stop.title);
        ui.hint("Esc", "Back");
        const column = ui.column().gap(.medium).paddingX(.small);
        for (stop.how, 0..) |line, index| {
            _ = column.child(ui.row().gap(.medium).children(.{
                ui.textf("{d}", .{index + 1}).color(.highlight),
                ui.text(line).wrap().grow().color(.name),
            }));
        }
        ui.add(column);
    }

    /// The apps of an example that compares them, each marked once it was opened.
    fn viewList(self: *const Tour, ui: *kit.Ui) void {
        const stop = stops[self.stop];
        ui.title(ui.print("Tour / {s}", .{stop.title}));
        ui.hints(&.{ .{ .key = "F/X", .action = "Move" }, .{ .key = "Ent", .action = "Open" }, .{ .key = "Esc", .action = "Guide" } });
        const names = stop.start.list;
        var items: [games.len]kit.ui.ListItem = undefined;
        for (names, items[0..names.len], 0..) |name, *item, index| {
            const is_seen = self.progress & bit(index) != 0;
            var buffer: [apps.max_name]u8 = undefined;
            item.* = .{ .label = ui.keepBytes(kit.appTitle(name, &buffer)), .value = if (is_seen) "Seen" else "Try", .value_color = if (is_seen) .highlight else null };
        }
        ui.add(.{
            ui.text(stop.task).color(.name).paddingX(.small),
            ui.list(&self.list_rows, items[0..names.len], .{ .compact = true }),
        });
    }

    fn viewLibrary(self: *const Tour, ui: *kit.Ui) void {
        ui.title("Explore Qubix");
        ui.hints(&.{ .{ .key = "FXZC", .action = "Move" }, .{ .key = "Ent", .action = "Open" }, .{ .key = "Esc", .action = "Done" } });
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
        ui.title(ui.print("Tour / {s}", .{topic.label()}));
        ui.hints(&.{ .{ .key = "F/X", .action = "Move" }, .{ .key = "Ent", .action = "Try" }, .{ .key = "Esc", .action = "Back" } });
        var items: [per_topic]kit.ui.ListItem = undefined;
        for (&items, 0..) |*item, offset| {
            const stop = self.topic.selected * per_topic + offset;
            const mask = @as(u32, 1) << @intCast(stop);
            const tried = self.tried & mask != 0;
            const done = self.seen & mask != 0 and !tried;
            item.* = .{ .label = stops[stop].title, .value = if (done) "Done" else if (tried) "Tried" else "Try", .value_color = if (done) .highlight else null };
        }
        ui.add(ui.list(&self.topic_rows, &items, .{ .compact = true }));
    }

    fn viewSummary(self: *const Tour, ui: *kit.Ui) void {
        ui.title("Your Qubix");
        ui.hints(&.{ .{ .key = "F/X", .action = "Move" }, .{ .key = "Ent", .action = "Select" }, .{ .key = "Esc", .action = "More" } });
        const items = [_]kit.ui.ListItem{
            .{ .label = summary_labels[0] },
            .{ .label = summary_labels[1], .value = ui.print("{d}", .{stops.len}) },
            .{ .label = summary_labels[2], .value = ui.print("{d}", .{lessons.lessons.len}) },
        };
        ui.add(.{
            ui.textf("{d} of {d} Examples Tried", .{ self.seenCount(), stops.len }).color(.highlight).paddingX(.small),
            ui.list(&self.summary_rows, &items, .{}),
        });
    }

    pub fn view(self: *const Tour, ui: *kit.Ui, thumbnail: ?*const Thumbnail) void {
        switch (self.screen) {
            // Fn+H opens the How to of the example.
            .intro, .card, .example, .list, .how => ui.ownHelp(),
            .library, .topics, .summary => {},
        }
        switch (self.screen) {
            .example => {},
            .intro => self.viewIntro(ui),
            .list => self.viewList(ui),
            .card => self.viewCard(ui, thumbnail),
            .how => self.viewHow(ui),
            .library => self.viewLibrary(ui),
            .topics => self.viewTopics(ui),
            .summary => self.viewSummary(ui),
        }
    }
};

fn listIndex(names: []const []const u8, name: []const u8) ?usize {
    for (names, 0..) |each, index| if (std.mem.eql(u8, each, name)) return index;
    return null;
}

/// The mark of an example that is over, after the hints over the system's screens, with room
/// before it. "Done" follows when it fits before the page dots.
pub fn drawDoneMark(canvas: *kit.Canvas, theme: *const kit.Theme, hints: []const kit.widgets.Hint, page_count: usize) void {
    // As the hint bar lays out its hints. See kit/widgets.zig.
    var x: i32 = 4;
    for (hints) |hint| x += kit.mono.measure(hint.key) + 8 + 5 + kit.mono.measure(hint.action) + 10;
    x += kit.ui.Space.small.pixels();
    const top: f32 = @floatFromInt(kit.widgets.content.y + kit.widgets.content.h + 4);
    const from: f32 = @floatFromInt(x);
    // A tick: a short stroke down to the right, then a long one up.
    canvas.fillPolygon(&.{ .{ from, top + 4 }, .{ from + 2, top + 2 }, .{ from + 4, top + 5 }, .{ from + 4, top + 8 } }, theme.highlight);
    canvas.fillPolygon(&.{ .{ from + 4, top + 5 }, .{ from + 9, top }, .{ from + 11, top + 2 }, .{ from + 4, top + 8 } }, theme.highlight);
    const word = "Done";
    const word_left = x + 11 + kit.ui.Space.small.pixels();
    const pages: kit.widgets.PageIndicator = .{ .count = page_count, .current = 0 };
    const dots_left = kit.width - if (page_count > 0) pages.width(kit.widgets.roomForPages(hints)) else 0;
    if (word_left + kit.mono.measure(word) + kit.ui.Space.small.pixels() <= dots_left)
        kit.mono.draw(canvas, word_left, kit.widgets.content.y + kit.widgets.content.h + 4, word, theme.text);
}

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

/// The tour in its first example.
fn started() Tour {
    var tour: Tour = .start();
    _ = tour.open(0);
    return tour;
}

fn openedFacts(app: []const u8, by: By, page: usize) Facts {
    return .{ .happened = .{ .opened = .{ .app = app, .by = by, .page = page } } };
}

fn leftFacts(app: []const u8, leave: kit.Leave) Facts {
    return .{ .on_home = leave != .quit, .happened = .{ .left = .{ .app = app, .leave = leave } } };
}

fn reportedFacts(app: []const u8) Facts {
    return .{ .on_home = false, .happened = .{ .left = .{ .app = app, .leave = .quit, .example_done = true } } };
}

/// Opens an example from all topics, as Tab and Enter on the guide do.
fn openExample(tour: *Tour, stop: usize) Command {
    tour.browsing = true;
    return tour.open(stop);
}

test "a done example opens the guide once, and Enter waits before it goes on" {
    var tour = started();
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
    try std.testing.expectEqual(.end_example, tour.handleKey(pressed(.enter)));
    try std.testing.expectEqual(1, tour.stop);
}

test "the guide says what an example changes before it starts, and C skips it" {
    var tour: Tour = .start();
    try std.testing.expect(!tour.showsSystem());
    try std.testing.expectEqual(null, tour.exampleFor("settings"));
    // Fn+H shows How to, and comes back.
    _ = tour.handleKey(pressed(.help));
    _ = tour.handleKey(pressed(.esc));
    for (1..4) |stop| {
        try std.testing.expectEqual(.end_example, tour.handleKey(.{ .key = .{ .character = 'c' }, .down = true }));
        try std.testing.expectEqual(stop, tour.stop);
        try std.testing.expectEqual(.intro, tour.screen);
    }
    // Skipped ones don't count, and Enter waits here too.
    try std.testing.expectEqual(0, tour.seen);
    try std.testing.expectEqual(.none, tour.handleKey(pressed(.enter)));
    tour.tick(settle_ms);
    try std.testing.expectEqual(.begin, tour.handleKey(pressed(.enter)));
    try std.testing.expect(tour.showsSystem());
    // Only an example that changes a setting offers to put it back, and says before that it does.
    for (stops) |stop| try std.testing.expectEqual(stop.put_back != .nothing, std.mem.endsWith(u8, stop.effect, "You can put it back."));
}

test "a setting that an example changed can be put back" {
    var tour = started();
    var values: kit.settings.Values = .{ .screen_timeout = .@"1min" };
    _ = openExample(&tour, 3);
    tour.before = values;
    try std.testing.expect(!tour.watch(.{ .values = &values }));
    try std.testing.expectEqual(.none, tour.change);
    values.screen_timeout = .@"5min";
    var facts = leftFacts("settings", .quit);
    facts.values = &values;
    try std.testing.expect(tour.watch(facts));
    const back: kit.KeyEvent = .{ .key = .{ .character = 'z' }, .down = true };
    try std.testing.expectEqual(.put_back, tour.handleKey(back));
    tour.putBack(&values);
    try std.testing.expectEqual(.@"1min", values.screen_timeout);
    // Once is enough, and the example stays done.
    try std.testing.expectEqual(.none, tour.handleKey(back));
    try std.testing.expect(tour.complete);

    _ = openExample(&tour, 2);
    tour.before = values;
    std.mem.swap(kit.settings.Control, &values.quick_controls[2], &values.quick_controls[6]);
    try std.testing.expect(!tour.watch(.{ .values = &values }));
    tour.pause();
    try std.testing.expectEqual(.put_back, tour.handleKey(back));
    tour.putBack(&values);
    try std.testing.expectEqual((kit.settings.Values{}).quick_controls, values.quick_controls);
}

test "every example is on the route, and the halfway break follows the network tools" {
    var tour = started();
    try std.testing.expectEqual(stops.len, tour.routeLength());
    tour.stop = halfway - 1;
    tour.finish(.done);
    tour.tick(settle_ms);
    try std.testing.expectEqual(.halfway, tour.handleKey(pressed(.enter)));
    try std.testing.expectEqual(.end_example, tour.afterHalfway());
    try std.testing.expectEqualStrings("messages", tour.startApp().?);
    tour.stop = stops.len - 1;
    tour.finish(.done);
    tour.tick(settle_ms);
    try std.testing.expectEqual(.finale, tour.handleKey(pressed(.enter)));
}

test "lock and unlock, then search for ssh" {
    var tour = started();
    tour.stop = 1;
    try std.testing.expect(!tour.watch(.{ .locked = true }));
    try std.testing.expect(tour.watch(.{}));
    _ = openExample(&tour, 4);
    try std.testing.expect(!tour.watch(.{ .in_search = true, .on_home = false, .search_pick = "settings" }));
    try std.testing.expect(tour.watch(.{ .in_search = true, .on_home = false, .search_pick = "ssh" }));
    try std.testing.expectEqual(2, @popCount(tour.seen));
}

test "settings examples are done by the settings file after Settings" {
    var tour = started();
    _ = openExample(&tour, 2);
    var values: kit.settings.Values = .{};
    values.quick_controls[2] = .ext_power;
    // Already in row 3: only Settings opened in this attempt counts.
    try std.testing.expect(!tour.watch(.{ .values = &values }));
    try std.testing.expect(!tour.watch(openedFacts("settings", .search, 0)));
    try std.testing.expect(tour.watch(.{ .values = &values, .on_home = false, .in_search = true }));
    try std.testing.expectEqual(Result.done, tour.result);

    _ = openExample(&tour, 3);
    try std.testing.expectEqualStrings("settings", tour.startApp().?);
    var facts = leftFacts("settings", .quit);
    facts.values = &values;
    // Esc at the top of Settings without 5 min: the guide, paused.
    try std.testing.expect(tour.watch(facts));
    try std.testing.expect(!tour.complete and tour.screen == .card);
    _ = openExample(&tour, 3);
    values.screen_timeout = .@"5min";
    try std.testing.expect(tour.watch(facts));
    try std.testing.expect(tour.complete);
}

test "number keys on two pages and a favourite" {
    var tour = started();
    _ = openExample(&tour, 9);
    try std.testing.expect(!tour.watch(openedFacts("files", .position_key, 0)));
    try std.testing.expect(!tour.watch(openedFacts("messages", .position_key, 1)));
    try std.testing.expect(!tour.watch(openedFacts("gps", .tile, 1)));
    try std.testing.expect(tour.watch(openedFacts("messages", .favourite_key, 0)));
}

test "the switcher closes Settings and resumes GPS, which kept recording" {
    var tour = started();
    _ = openExample(&tour, 10);
    try std.testing.expect(!tour.watch(openedFacts("gps", .switcher, 0)));
    try std.testing.expect(!tour.watch(.{ .happened = .{ .closed = "settings" } }));
    try std.testing.expect(tour.watch(openedFacts("gps", .switcher, 0)));

    _ = openExample(&tour, 16);
    try std.testing.expectEqualStrings("gps", tour.startApp().?);
    try std.testing.expect(!tour.watch(openedFacts("gps", .tour, 0)));
    try std.testing.expect(!tour.watch(leftFacts("gps", .home)));
    try std.testing.expect(!tour.watch(openedFacts("editor", .position_key, 1)));
    try std.testing.expect(!tour.watch(leftFacts("editor", .switcher)));
    try std.testing.expect(tour.watch(openedFacts("gps", .switcher, 0)));
}

test "an app whose result the system can't see is tried, never done" {
    var tour = started();
    _ = openExample(&tour, 14);
    try std.testing.expectEqualStrings("camera", tour.startApp().?);
    try std.testing.expect(!tour.watch(openedFacts("camera", .tour, 0)));
    // Held out of the front, it stays open: no guide.
    try std.testing.expect(!tour.watch(leftFacts("camera", .home)));
    try std.testing.expect(!tour.watch(leftFacts("files", .quit)));
    try std.testing.expect(tour.watch(leftFacts("camera", .quit)));
    try std.testing.expectEqual(Result.tried, tour.result);
    try std.testing.expectEqualStrings("Tried", tour.status());
    try std.testing.expect(tour.tried & (1 << 14) != 0);
}

test "an app that reports its example brings the guide back as done" {
    var tour = started();
    _ = openExample(&tour, 14);
    try std.testing.expectEqualStrings("camera-zoom", tour.exampleFor("camera").?);
    try std.testing.expectEqual(null, tour.exampleFor("files"));
    try std.testing.expect(!tour.watch(openedFacts("camera", .tour, 0)));
    // Held out of the front after the report: still no guide.
    var held = leftFacts("camera", .home);
    held.happened.left.example_done = true;
    try std.testing.expect(!tour.watch(held));
    try std.testing.expect(tour.watch(reportedFacts("camera")));
    try std.testing.expectEqual(Result.done, tour.result);
    try std.testing.expect(tour.tried == 0);
    // Over: the app is opened as usual again.
    try std.testing.expectEqual(null, tour.exampleFor("camera"));
    // Another app's report doesn't count.
    _ = openExample(&tour, 5);
    try std.testing.expect(!tour.watch(reportedFacts("camera")));
    try std.testing.expect(tour.watch(leftFacts("files", .quit)));
    try std.testing.expectEqual(Result.tried, tour.result);
}

test "each example that only its app can see is done when the app reports it" {
    var count: usize = 0;
    for (stops, 0..) |stop, index| {
        if (stop.start != .app or stop.check != .tried) continue;
        count += 1;
        var tour = started();
        _ = openExample(&tour, index);
        const app = tour.startApp().?;
        try std.testing.expectEqualStrings(stop.name, tour.exampleFor(app).?);
        try std.testing.expect(!tour.watch(openedFacts(app, .tour, 0)));
        try std.testing.expect(tour.watch(reportedFacts(app)));
        try std.testing.expectEqual(Result.done, tour.result);
        try std.testing.expectEqual(0, tour.tried);
    }
    try std.testing.expectEqual(13, count);
}

test "every example that starts in an app has a name of its own, as QUBIX_EXAMPLE gives it" {
    for (stops, 0..) |stop, index| {
        try std.testing.expectEqual(stop.start == .app, stop.name.len > 0);
        if (stop.start != .app) continue;
        // Lower case words joined by hyphens, starting with the app's name.
        try std.testing.expect(std.mem.startsWith(u8, stop.name, stop.start.app) and stop.name[stop.start.app.len] == '-');
        for (stop.name) |character| try std.testing.expect(std.ascii.isLower(character) or character == '-');
        for (stops[index + 1 ..]) |other| try std.testing.expect(!std.mem.eql(u8, stop.name, other.name));
    }
}

test "a list compares apps, and the guide opens once each was opened" {
    var tour = started();
    _ = openExample(&tour, 23);
    try std.testing.expectEqualStrings("trace", tour.startApp().?);
    try std.testing.expect(!tour.watch(openedFacts("trace", .tour, 0)));
    try std.testing.expect(tour.watch(leftFacts("trace", .quit)));
    try std.testing.expectEqual(.list, tour.screen);
    try std.testing.expectEqual(1, tour.list_rows.selected);
    try std.testing.expectEqual(.open_app, tour.handleKey(pressed(.enter)));
    try std.testing.expectEqualStrings("bank-shot", tour.appToOpen());
    try std.testing.expect(!tour.watch(openedFacts("bank-shot", .tour, 0)));
    try std.testing.expect(tour.watch(leftFacts("bank-shot", .quit)));
    try std.testing.expectEqual(2, tour.list_rows.selected);
    // Esc in the list: the guide, paused.
    try std.testing.expectEqual(.none, tour.handleKey(pressed(.esc)));
    try std.testing.expect(tour.screen == .card and !tour.complete);
    try std.testing.expectEqual(.resume_example, tour.handleKey(pressed(.esc)));
    try std.testing.expect(tour.watch(openedFacts("key-lab", .tile, 0)));
    try std.testing.expectEqual(Result.done, tour.result);
}

test "tab opens all topics, where any example opens" {
    var tour = started();
    tour.pause();
    try std.testing.expectEqual(.none, tour.tapped(.tab));
    try std.testing.expectEqual(.library, tour.screen);
    _ = tour.handleKey(pressed(.enter));
    for (0..2) |_| _ = tour.handleKey(.{ .key = .{ .character = 'x' }, .down = true });
    try std.testing.expectEqual(.end_example, tour.handleKey(pressed(.enter)));
    try std.testing.expect(tour.browsing);
    try std.testing.expectEqual(2, tour.stop);
    tour.finish(.done);
    tour.tick(settle_ms);
    // The next example of the topic.
    try std.testing.expectEqual(.end_example, tour.handleKey(pressed(.enter)));
    try std.testing.expectEqual(3, tour.stop);
}

test "the summary leaves for Home, or replays the keyboard guide" {
    var tour = started();
    tour.showSummary();
    try std.testing.expectEqual(.leave, tour.handleKey(pressed(.enter)));
    _ = tour.handleKey(.{ .key = .{ .character = 'x' }, .down = true });
    _ = tour.handleKey(.{ .key = .{ .character = 'x' }, .down = true });
    try std.testing.expectEqual(.keyboard_guide, tour.handleKey(pressed(.enter)));
}

test "how to opens from the guide and returns to it" {
    var tour = started();
    tour.pause();
    _ = tour.handleKey(pressed(.help));
    try std.testing.expectEqual(.how, tour.screen);
    try std.testing.expectEqual(.none, tour.handleKey(pressed(.esc)));
    try std.testing.expectEqual(.card, tour.screen);
}

test "done once stays done when tried again, and every example has its how to" {
    var tour = started();
    tour.stop = 14;
    tour.finish(.done);
    tour.finish(.tried);
    try std.testing.expect(tour.tried == 0);
    for (stops) |stop| for (stop.how) |line| try std.testing.expect(line.len > 0);
}
