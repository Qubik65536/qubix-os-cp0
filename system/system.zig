//! The system: which screen is shown, and the keys that work on every screen.
//!
//! Esc and Tab do what the stickers on the device say. A tap on Esc goes back, holding it goes
//! home. A tap on Tab opens the menu of a tile on Home, or of an app in All Apps, and holding it
//! locks. Fn+Tab opens the app switcher.
//!
//! An app runs in front of the system. Its Esc at the top quits it, and Home comes back with
//! the app's tile selected. Holding Esc or Tab, or Fn+Tab, pauses it instead: it stays open
//! behind Home, the lock screen or the switcher, and comes back from there. An app that works in
//! the background, such as GPS while it records, keeps running there. Backspace in the switcher
//! closes an app. An official app isn't made with the kit, and holding Esc ends it. See
//! kit/child.zig.

const builtin = @import("builtin");
const std = @import("std");
const kit = @import("kit");
const All = @import("all.zig").All;
const apps = @import("apps.zig");
const layouts = @import("layout.zig");
const Home = @import("home.zig").Home;
const Lock = @import("lock.zig").Lock;
const Power = @import("power.zig").Power;
const Quick = @import("quick.zig").Quick;
const Removing = @import("removing.zig").Removing;
const seasons = @import("season.zig");
const Search = search_module.Search;
const switcher = @import("switcher.zig");
const tours = @import("tour.zig");
const walkthroughs = @import("walkthrough.zig");
const Walkthrough = walkthroughs.Walkthrough;
const Practice = @import("practice.zig").Practice;
const practises = @import("practice.zig").practises;

const App = apps.App;
const Levels = @FieldType(kit.DeviceControls, "levels");
const official_prefix = apps.official_prefix;
const Switcher = switcher.Switcher;

/// How long a key must be down to count as held.
const hold_ms = kit.hold_ms;
const tap_ms = kit.tap_ms;
/// How often the notice of a held key moves on.
const notice_ms = 50;
/// How long the message about an app that failed stays, unless a key comes first.
const message_ms = 6000;
/// How often to try again what had no room at the start of the system.
const start_later_ms = 5000;

/// The browser catalogue has no packages, and what removes them doesn't build there. Its field is always
/// null.
const Remover = if (builtin.os.tag == .freestanding) noreturn else *Removing;
/// Nor does what turns the device off.
const PowerMenu = if (builtin.os.tag == .freestanding) noreturn else *Power;

/// Whether a letter was pressed that opens a screen. A held one opens it once.
fn isLetter(event: kit.KeyEvent, letter: u8) bool {
    return event.phase() == .press and !event.ctrl and !event.alt and event.key == .character and event.key.character == letter;
}

/// Shown instead of an app that isn't built yet.
fn drawPlaceholder(canvas: *kit.Canvas, context: kit.Context, app: App) void {
    kit.wallpaper.draw(canvas, context.theme, kit.widgets.content);
    app.icon.draw(canvas, 14, 34, context.theme.icon);
    var buffer: [apps.max_name]u8 = undefined;
    const title = app.title(&buffer);
    kit.mono.draw(canvas, 14, 72, title, context.theme.name);
    kit.mono.draw(canvas, 14, 92, "This app isn't built yet.", context.theme.text);
    kit.widgets.drawTitleBar(canvas, context.theme, title, context.status);
    kit.widgets.drawHintBar(canvas, context.theme, &.{.{ .key = "Esc", .action = "Back" }}, null);
}

/// The app of an open program: an official one is found by its id, which is the program's name, and
/// any other by its path. One that isn't in the list is named after its id or its file.
fn appOf(list: []const App, path: []const u8, name: ?[]const u8) App {
    for (list) |app| {
        if (name) |id| {
            if (std.mem.eql(u8, app.id, id)) return app;
        } else if (!app.isOfficial()) {
            if (app.program) |program| if (std.mem.eql(u8, program, path)) return app;
        }
    }
    const id = name orelse return .{ .name = std.fs.path.basename(path) };
    return .{ .id = id, .name = std.mem.cutPrefix(u8, id, official_prefix) orelse id };
}

/// What brings an open program back. The arguments and the folder count when it has ended
/// meanwhile, and starts again.
fn programOf(app: *const App, open: kit.OpenProgram) kit.Program {
    return .{
        .path = open.path,
        .argument = open.argument,
        .arguments = app.arguments,
        .folder = app.folder,
        .name = open.name,
        .foreign = open.foreign,
        .background = app.background,
        .takes_volume = app.takes_volume,
        .keeps_screen_on = app.keeps_screen_on,
    };
}

/// A line over the bottom of the screen for a moment.
const Message = struct {
    buffer: [4 * kit.widgets.message_room]u8 = undefined,
    length: usize = 0,
    left_ms: u32 = message_ms,

    /// Says why an app failed. A long name is cut, so that the reason shows.
    fn of(name: []const u8, failure: kit.Failure) Message {
        var reason_buffer: [32]u8 = undefined;
        const reason = switch (failure) {
            .start => " can't start.",
            .exit => |code| std.fmt.bufPrint(&reason_buffer, " ended with exit {d}.", .{code}) catch unreachable,
            .signal => |number| std.fmt.bufPrint(&reason_buffer, " ended with signal {d}.", .{number}) catch unreachable,
        };
        var message: Message = .{};
        message.length = kit.fit(name, kit.widgets.message_room, .{ .suffix = reason }, &message.buffer).len;
        return message;
    }

    /// A name and what happened to it, whole.
    pub fn say(name: []const u8, happened: []const u8) Message {
        var message: Message = .{};
        const line = kit.fit(name, kit.widgets.message_room, .{ .suffix = happened }, &message.buffer);
        // A name alone that fits isn't written into the buffer.
        std.mem.copyForwards(u8, &message.buffer, line);
        message.length = line.len;
        return message;
    }

    fn text(self: *const Message) []const u8 {
        return self.buffer[0..self.length];
    }
};

/// Where the settings file is. It is read again when an app quits, since Settings may have
/// changed it.
pub const Saved = struct {
    io: std.Io,
    path: []const u8,
};

/// The screen of an example, for the guide that opens when it is done. Too large for the stack.
var thumbnail: tours.Thumbnail = .{};

/// A frame of the walkthrough, with the screen of the example it talks about.
const WalkthroughFrame = struct {
    walkthrough: *const Walkthrough,
    thumbnail: ?*const tours.Thumbnail,

    pub fn view(self: *const WalkthroughFrame, ui: *kit.Ui) void {
        self.walkthrough.view(ui, self.thumbnail);
    }
};

pub const System = struct {
    home: Home = .{},
    saved: ?Saved = null,
    /// Where the order of Home is: home.conf.
    order_saved: ?Saved = null,
    /// The file is there and couldn't be read. Nothing replaces it then, as nobody knows what it has.
    order_unread: bool = false,
    /// Reads the installed apps again when an app quits, as the Store may have changed them.
    /// The list before must last until Home shows the new one.
    reload_apps: ?*const fn () []const App = null,
    /// Stands in for the date of the device in choosing the season. See season.zig.
    season_date: ?kit.Date = null,
    /// The settings as the file had them when it was read last. The emulator can choose another
    /// theme since.
    values: kit.settings.Values = .{},
    /// The same when they were last read or written, with the levels of the device. What differs is a change that isn't saved yet.
    kept: kit.settings.Values = .{},
    /// An app to open at once, by name, such as the one `./qubix run` installed.
    open_at_start: ?[]const u8 = null,
    /// The volume and the brightness of the device. Null in tests and in the browser.
    controls: ?*kit.DeviceControls = null,
    /// Removes apps and brings them back, over Home and All Apps. Without it no menu offers that.
    removing: ?Remover = null,
    /// Turns the device off and restarts it. Without it P does nothing.
    power: ?PowerMenu = null,
    /// What is in front of the home screen.
    screen: union(enum) { home, all, search: Search, app: App } = .home,
    /// All Apps, which stays as it was behind Search and what covers the screen.
    all: All = .{},
    /// The screen that Search was opened on, and goes back to.
    search_from: enum { home, all } = .home,
    /// Quick Controls cover Home, which stays as it was behind them.
    quick: ?Quick = null,
    /// The app switcher covers the screen, which stays as it was behind it.
    switcher: ?Switcher = null,
    /// The lock screen covers everything, and what is behind it stays as it was.
    lock: ?Lock = null,
    /// The paused program that unlocking brings back, once a reason why the device didn't turn off has been seen.
    locked_over: ?u32 = null,
    /// The programs that are open behind the system, in the order they were opened.
    open: [kit.max_open]switcher.Entry = undefined,
    open_count: usize = 0,
    /// The input language of the last search, which the next one starts in.
    input_language: kit.InputLanguage = .english,
    /// Esc or Tab, as long as it is down.
    held: ?struct { key: kit.NamedKey, time_ms: u32 = 0, is_done: bool = false } = null,
    /// The first launch, the tour that Home offers, or a guide opened from search.
    walkthrough: ?Walkthrough = null,
    /// Where the walkthrough's state file is.
    walkthrough_saved: ?Saved = null,
    /// The samples for the apps of the tour. Without them these apps still use no hardware.
    practice: ?*Practice = null,
    /// Counts the examples of the tour as they begin, so that each has apps of its own.
    example_count: u32 = 0,
    /// Reads the name of the Wi-Fi network, for the lock screen.
    network_name: ?*const fn (buffer: *[32]u8) []const u8 = null,
    /// Reads which cap an app has found last, for the lock screen. Null where nobody looks, as in the emulator.
    cap_seen: ?*const fn () ?kit.cap_record.Seen = null,
    /// Starts work beside the system that had no room at its start, and returns whether that has worked. Null when nothing waits.
    start_later: ?*const fn () bool = null,
    start_later_left_ms: u32 = start_later_ms,
    /// The app in front of the system, by its key (see apps.zig), while it runs.
    front: ?[]const u8 = null,
    /// Why an app failed, or a change in Quick Controls, shown over the screen.
    message: ?Message = null,
    /// The change of the sound that Quick Controls asked for last, until the device has done it or not.
    asked: ?struct { control: kit.settings.Control, wanted: Levels } = null,
    /// What happened to an app that left the front, for the tour to see once the settings
    /// are read again.
    pending: tours.Happened = .none,
    /// The program that reported its example of the tour done, as it left the front.
    example_done_by: ?u32 = null,

    /// Follows how long Esc and Tab are down. Returns whether the event is only a repeat. With
    /// a modifier they are other keys, such as Ctrl+Tab in Editor. A fresh press starts over,
    /// also when the release of the last one went to a program.
    fn trackHold(self: *System, event: kit.KeyEvent) bool {
        // The release ends a hold also when a modifier, such as a tapped Shift, went down since.
        if (!event.down) {
            if (self.held) |held| if (event.is(held.key)) {
                self.held = null;
            };
            return false;
        }
        const key = kit.holdKey(event) orelse return false;
        const is_held = if (self.held) |held| held.key == key else false;
        if (is_held and event.repeat) return true;
        self.held = .{ .key = key };
        return false;
    }

    /// Whether the backlight is off after the screen timeout. Null without a backlight, as in the emulator.
    fn isBacklightOff(self: *const System) ?bool {
        if (builtin.os.tag == .freestanding) return null;
        const controls = self.controls orelse return null;
        return if (controls.hasBacklight()) controls.is_dark else null;
    }

    /// The lock screen, with the screen timeout of the settings, the name of the network and what is known about the cap.
    fn lockScreen(self: *const System) Lock {
        var buffer: [32]u8 = undefined;
        const name = if (self.network_name) |read| read(&buffer) else "";
        var lock: Lock = .init(self.values.screen_timeout, name);
        if (self.isBacklightOff() != null) lock.timeout_ms = null;
        if (self.cap_seen) |read| lock.cap = .{ .record = read() };
        return lock;
    }

    fn goHome(self: *System) void {
        self.screen = .home;
        self.quick = null;
        self.switcher = null;
        self.locked_over = null;
        if (self.removing) |removing| removing.dismiss();
        if (self.power) |power| power.dismiss();
        self.home.goToStart();
    }

    /// The example of the tour that goes on, by its number, or null outside the tour.
    fn currentLesson(self: *const System) ?u32 {
        const walkthrough = if (self.walkthrough) |*shown| shown else return null;
        return if (walkthrough.stage == .tour) self.example_count else null;
    }

    /// What an app gets that opens during the tour: samples, and no hardware. Null for one that opens
    /// as usual.
    fn practiceFor(self: *System, app: *const App) ?[]const kit.Variable {
        if (self.currentLesson() == null or !practises(app)) return null;
        if (builtin.os.tag == .freestanding) return &.{};
        return if (self.practice) |practice| practice.variablesFor(app.name) else &.{};
    }

    /// Ends the apps of an example that is over.
    fn endPractice(self: *const System) kit.Action {
        for (self.open[0..self.open_count]) |*entry| if (entry.program.practice != null) return .{ .end = .practice };
        return .none;
    }

    /// Runs a program in front, and tells the tour. The tour knows apps by their key, so an official
    /// one with the name of a built-in app does no example.
    fn bringToFront(self: *System, key: []const u8, by: tours.By, page: usize, program: kit.Program) kit.Action {
        self.front = key;
        var opened = program;
        opened.lesson = self.currentLesson();
        self.watchWith(.{ .opened = .{ .app = key, .by = by, .page = page } });
        return .{ .open = opened };
    }

    /// Shows the placeholder of an app that isn't built, as if it had opened.
    fn showPlaceholder(self: *System, app: App, by: tours.By, page: usize) kit.Action {
        self.screen = .{ .app = app };
        self.watchWith(.{ .opened = .{ .app = app.key(), .by = by, .page = page } });
        return .none;
    }

    /// Opens Settings on one setting. Search stays behind it, with its query and selection.
    fn openSetting(self: *System, setting: kit.settings.Setting) kit.Action {
        const app = self.home.find("settings") orelse return .none;
        const page = self.home.place.page;
        var program = app.launch() orelse return self.showPlaceholder(app, .search, page);
        program.argument = setting.name();
        return self.bringToFront(app.name, .search, page, program);
    }

    /// The example of the tour that an app is opened for: the one that runs now, when it
    /// starts in that app.
    fn exampleFor(self: *const System, name: []const u8) ?[]const u8 {
        const walkthrough = if (self.walkthrough) |*shown| shown else return null;
        if (walkthrough.stage != .tour) return null;
        return walkthrough.tour.exampleFor(name);
    }

    /// Runs an installed app, or shows the placeholder of a built-in one. An app that is
    /// open already comes back as it was, unless it opens for an example of the tour.
    fn openApp(self: *System, app: App, by: tours.By) kit.Action {
        const page = self.home.place.page;
        var program = app.launch() orelse return self.showPlaceholder(app, by, page);
        program.example = self.exampleFor(app.key());
        program.practice = self.practiceFor(&app);
        // Home is behind the app, with its tile selected if it has one, when the app quits.
        self.screen = .home;
        self.home.cancel();
        _ = self.home.select(app.key());
        return self.bringToFront(app.key(), by, page, program);
    }

    /// Opens an app by its name on Home, as its tile does, for the tour.
    fn openByName(self: *System, name: []const u8) kit.Action {
        _ = self.home.select(name);
        return self.openApp(self.home.find(name) orelse return .none, .tour);
    }

    /// The keys for the volume and the brightness belong to the system: see kit/app.zig.
    pub fn deviceControls(self: *System) ?*kit.DeviceControls {
        return self.controls;
    }

    /// The day may be another one, and with it the season.
    pub fn statusChanged(self: *System, status: kit.widgets.DeviceStatus) void {
        self.home.setDate(seasons.today(self.season_date, status.date));
    }

    /// An orange key has changed a level.
    pub fn levelChanged(self: *System, _: kit.Level) void {
        self.asked = null;
        self.showLevels();
    }

    /// A key has turned the backlight on again after the screen timeout. The lock screen, which went
    /// dark with it, didn't get that key.
    pub fn screenWoke(self: *System) void {
        if (self.lock) |*lock| lock.wake();
    }

    /// The count of an empty battery is over: the device turns off.
    /// Returns whether Linux was asked now, or can't be. Otherwise a request of the user is on its way.
    pub fn batteryEmpty(self: *System) bool {
        const power = self.power orelse return true;
        if (!power.batteryEmpty(self.values.theme)) return false;
        if (self.removing) |removing| removing.cover();
        return true;
    }

    /// Whether the system draws the count of Turn Off or Restart. The keys that go down meanwhile are meant for nothing behind it.
    pub fn isEnding(self: *const System) bool {
        return if (self.power) |power| power.isEnding() else false;
    }

    /// Whether what to install for Chinese input has to wait: it is a note for Search, and must not hide why the device didn't turn off.
    pub fn coversAdvice(self: *const System) bool {
        return self.lock != null or if (self.power) |power| power.isOpen() else false;
    }

    /// Whether a warning of the battery has to wait. The count of Turn Off says it all, and the Lock Screen has two keys of its own and
    /// shows the charge.
    pub fn hidesBattery(self: *const System, warning: kit.LowBattery) bool {
        if (self.power) |power| if (power.isEnding()) return true;
        return self.lock != null and warning != .count;
    }

    /// Shows the volume and the brightness that the device has.
    fn showLevels(self: *System) void {
        const controls = self.controls orelse return;
        controls.levels.put(&self.values);
        // Read from the device they are no change of the user, so they don't go into the file.
        controls.levels.put(&self.kept);
    }

    /// Reads the settings. When their file is there and can't be read, the values stay as they are.
    pub fn loadValues(self: *System) void {
        const saved = self.saved orelse return;
        self.kept = kit.settings.read(saved.io, saved.path) catch |err| return std.log.info("can't read {s}: {t}", .{ saved.path, err });
        self.values = self.kept;
    }

    /// Keeps a change of the settings, and takes over what another program has saved since. A failed save leaves the change on screen,
    /// and says so.
    fn saveValues(self: *System) void {
        // The browser catalogue runs the system without files.
        if (builtin.os.tag == .freestanding) return;
        const saved = self.saved orelse return;
        const theme = self.values.theme;
        kit.settings.saveChanges(saved.io, saved.path, &self.kept, &self.values) catch |err| {
            std.log.info("can't save {s}: {t}", .{ saved.path, err });
            // Why the change itself failed says more.
            if (self.message == null) self.message = .say("The change isn't saved.", "");
            return;
        };
        if (self.controls) |controls| controls.takeSaved(&self.values);
        self.showLevels();
        // `resumed` applies another theme once it sees that it is another one.
        self.values.theme = theme;
        self.kept.theme = theme;
    }

    /// Shows what the device has after a change that it refused, and keeps that.
    fn refuse(self: *System, message: Message) void {
        self.showLevels();
        self.message = message;
        if (self.controls) |controls| if (controls.recallRefused(&self.kept)) self.saveValues();
    }

    /// Gives the device a change of Quick Controls. The light and the 5 V answer at once, the sound and
    /// the radios with a later tick.
    fn applyChange(self: *System, controls: *kit.DeviceControls, control: kit.settings.Control, before: *const kit.settings.Values) void {
        const wanted: Levels = .of(&self.values);
        controls.retries = 0;
        controls.apply(before, &self.values);
        self.asked = switch (control) {
            .volume, .mute => .{ .control = control, .wanted = wanted },
            else => null,
        };
        if (!std.meta.eql(wanted, controls.levels)) return self.refuse(.say(control.label(), " couldn't be changed."));
        self.saveValues();
    }

    /// Says so when the sound or a radio didn't change.
    fn followChange(self: *System, controls: *kit.DeviceControls) void {
        // What the radios are is only read once the last one has ended.
        if (!controls.switches.isBusy()) if (controls.switches.problem) |problem| {
            self.refuse(.say(problem, ""));
            controls.switches.problem = null;
            return;
        };
        const asked = self.asked orelse return;
        // It looks what the volume is after a change that failed. Without an answer to that either, the levels are those from before.
        const has_no_answer = controls.retries > 0;
        if (!has_no_answer and controls.pollInterval() != null) return;
        self.asked = null;
        if (has_no_answer or controls.levels.volume != asked.wanted.volume or controls.levels.mute != asked.wanted.mute)
            self.refuse(.say(asked.control.label(), " couldn't be changed."));
    }

    /// A key in Quick Controls. A change acts on the device at once, where it is one: see
    /// kit/device_controls.zig.
    fn handleQuickKey(self: *System, quick: *Quick, event: kit.KeyEvent) void {
        const before = self.values;
        if (!quick.handleKey(event, &self.values)) return;
        if (builtin.os.tag != .freestanding) if (self.controls) |controls| return self.applyChange(controls, before.quick_controls[quick.selected], &before);
        self.saveValues();
    }

    /// Keeps the order of Home. A failed save leaves it as it is on screen, and says so.
    fn saveOrder(self: *System) void {
        if (builtin.os.tag == .freestanding) return;
        const saved = self.order_saved orelse return;
        const result = if (self.order_unread) error.NeverRead else layouts.save(saved.io, saved.path, &self.home.layout);
        result catch |err| {
            std.log.info("can't save {s}: {t}", .{ saved.path, err });
            self.message = .say("The order of Home isn't saved.", "");
        };
    }

    /// Shows the apps in the order that home.conf has, and adds those that are new to it. When the file can't be read, the order
    /// that Home starts with shows, and lasts until Qubix OS ends.
    pub fn loadOrder(self: *System, list: []const App, saved: Saved) void {
        self.order_saved = saved;
        const arranged = layouts.load(saved.io, saved.path, list) catch |err| {
            std.log.info("can't read {s}: {t}", .{ saved.path, err });
            self.order_unread = true;
            self.message = .say("The order of Home can't be read.", "");
            return self.home.arrange(layouts.Layout.arrange(list, "").layout);
        };
        self.home.arrange(arranged.layout);
        if (arranged.is_new) self.saveOrder();
    }

    /// Shows the apps that are there now. An app stays selected in All Apps, by its key.
    fn reloadApps(self: *System, selected: []const u8) void {
        const reload = self.reload_apps orelse return;
        if (self.home.show(reload())) self.saveOrder();
        self.all.select(&self.home.layout, selected);
    }

    /// Reads the settings that an app may have changed. Applies a theme that was changed in
    /// Settings, and leaves the theme alone otherwise.
    pub fn resumed(self: *System, environment: *kit.Environment) void {
        // The tour sees what the app left behind, with the settings it may have changed.
        defer {
            self.front = null;
            self.watch();
        }
        self.reloadApps(self.all.app(&self.home.layout).key());
        if (self.saved == null) return;
        const theme = self.values.theme;
        self.loadValues();
        const values = self.values;
        if (values.theme != theme) environment.apply(.{ .theme = values.theme });
        // An app may have changed the volume itself, as a command in Terminal can.
        const controls = self.controls orelse return;
        self.asked = null;
        controls.takeSaved(&values);
        controls.refresh();
        self.showLevels();
    }

    /// A program couldn't start, or an official app ended with an error at once. It showed nothing
    /// that says so, thus Home does.
    pub fn failed(self: *System, failure: kit.Failure) void {
        const key = self.front orelse return;
        const app = self.home.find(key) orelse return;
        var buffer: [apps.max_name]u8 = undefined;
        self.message = .of(app.title(&buffer), failure);
    }

    /// The program that is leaving the front reported its example of the tour done. `left`
    /// follows.
    pub fn exampleDone(self: *System, id: u32) void {
        self.example_done_by = id;
    }

    /// Takes the programs that are open now. The app switcher shows them, and a removal waits for the end of one.
    fn takeOpen(self: *System, programs: []const kit.OpenProgram) void {
        self.open_count = programs.len;
        for (programs, self.open[0..programs.len]) |program, *entry| {
            const app = appOf(self.home.layout.apps, program.path, program.name);
            entry.* = .{
                .id = program.id,
                .app = app,
                .program = programOf(&app, program),
                // An official app's argument is its whole command line.
                .task = if (program.practises) "Practice" else if (app.isOfficial()) "" else if (program.argument) |argument| std.fs.path.basename(argument) else "",
                .preview = program.preview,
                .memory_kib = program.memory_kib,
                .running = program.background,
            };
            if (program.practises) entry.program.practice = self.practiceFor(&entry.app) orelse &.{};
        }
        // The app that is to be removed has ended.
        if (self.removing) |removing| if (removing.stage == .ending and self.openId(removing.key.get()) == null) removing.go();
        // The strip follows a program closed in it. Closing the last one leaves it for Home.
        if (self.switcher) |*shown| if (programs.len == 0) {
            self.switcher = null;
            self.screen = .home;
        } else shown.update(self.open[0..self.open_count]);
    }

    /// A program ended by itself out of the front.
    pub fn openChanged(self: *System, programs: []const kit.OpenProgram) void {
        self.takeOpen(programs);
    }

    /// Whether the open programs are on the screen.
    pub fn showsOpen(self: *const System) bool {
        return self.switcher != null and self.lock == null;
    }

    /// A program has left the front: it quit, it was closed in the switcher, or a held key or
    /// Fn+Tab took it out of the front.
    pub fn left(self: *System, leave: kit.Leave, id: u32, programs: []const kit.OpenProgram) void {
        // Without an app in front, the switcher closed one.
        var closed: ?[]const u8 = null;
        if (self.front == null and leave == .quit) for (self.open[0..self.open_count]) |entry| {
            if (entry.id == id) closed = entry.app.key();
        };
        const example_done = self.example_done_by == id;
        self.example_done_by = null;
        self.pending = if (self.front) |name| .{ .left = .{ .app = name, .leave = leave, .example_done = example_done } } else if (closed) |name| .{ .closed = name } else .none;
        self.front = null;
        self.takeOpen(programs);
        switch (leave) {
            .quit => {},
            // The key is still down: its repeats and its release must not act again.
            .home => {
                self.screen = .home;
                self.quick = null;
                self.held = .{ .key = .esc, .time_ms = hold_ms, .is_done = true };
            },
            .lock => {
                self.lock = self.lockScreen();
                self.locked_over = id;
                self.held = .{ .key = .tab, .time_ms = hold_ms, .is_done = true };
            },
            .switcher => self.switcher = .init(self.open[0..self.open_count], id),
            // The count goes on over Home, or the device turns off.
            .battery => {
                self.screen = .home;
                self.quick = null;
            },
        }
    }

    pub fn start(self: *System) kit.Action {
        const name = self.open_at_start orelse return .none;
        const app = self.home.find(name) orelse {
            std.log.info("no installed app is called {s}", .{name});
            return .none;
        };
        _ = self.home.select(name);
        return self.openApp(app, .tile);
    }

    /// Whether nothing covers Home or the screen in front of it.
    fn isClear(self: *const System) bool {
        if (self.removing) |removing| if (removing.isOpen()) return false;
        if (self.power) |power| if (power.isOpen()) return false;
        return self.quick == null and self.switcher == null and self.lock == null;
    }

    /// Whether Home or All Apps is what shows, so that a long name on it scrolls. The menu of an app
    /// is Home's on both.
    fn inFront(self: *const System) enum { home, all, other } {
        if (self.front != null or !self.isClear()) return .other;
        if (self.walkthrough) |*walkthrough| if (walkthrough.takesKeys()) return .other;
        return switch (self.screen) {
            .home => .home,
            .all => if (self.home.mode == .tiles) .all else .home,
            .search, .app => .other,
        };
    }

    /// What the examples of the tour need to know about the screens.
    fn facts(self: *const System) tours.Facts {
        var found: tours.Facts = .{
            // Its menu has keys of its own.
            .on_home = self.screen == .home and self.isClear() and self.home.mode == .tiles,
            .page = self.home.place.page,
            .page_count = self.home.layout.pageCount(),
            .locked = self.lock != null,
            .in_search = self.screen == .search and self.isClear(),
            .values = &self.values,
        };
        if (found.in_search) if (self.screen.search.pick(&self.home.layout)) |result| {
            found.search_pick = result.key();
        };
        return found;
    }

    /// Writes the walkthrough's state when it changed. A failed save only means that the
    /// greeting or the offer shows again next time.
    fn saveWalkthrough(self: *System) void {
        const walkthrough = if (self.walkthrough) |*shown| shown else return;
        if (!walkthrough.changed) return;
        walkthrough.changed = false;
        if (builtin.os.tag == .freestanding) return;
        const saved = self.walkthrough_saved orelse return;
        walkthrough.state.save(saved.io, saved.path) catch |err| std.log.info("can't save {s}: {t}", .{ saved.path, err });
    }

    /// Does what the walkthrough asks. An example of the tour may start in an app, which
    /// opens as its tile does.
    fn follow(self: *System, command: walkthroughs.Command) kit.Action {
        self.saveWalkthrough();
        switch (command) {
            .none => {},
            .begin => {
                self.goHome();
                const walkthrough = if (self.walkthrough) |*shown| shown else return .none;
                if (walkthrough.stage != .tour) return .none;
                self.example_count += 1;
                if (builtin.os.tag != .freestanding) if (self.practice) |practice| practice.begin();
                walkthrough.tour.before = self.values;
                // The kit ends the apps of the example before when this one's opens.
                if (walkthrough.tour.startApp()) |name| return self.openByName(name);
                return self.endPractice();
            },
            .end_example => return self.endPractice(),
            .put_back => {
                const walkthrough = if (self.walkthrough) |*shown| shown else return .none;
                walkthrough.tour.putBack(&self.values);
                self.saveValues();
            },
            .open_app => {
                const walkthrough = if (self.walkthrough) |*shown| shown else return .none;
                return self.openByName(walkthrough.tour.appToOpen());
            },
            .close => {
                self.walkthrough = null;
                return self.endPractice();
            },
            .home => {
                self.walkthrough = null;
                self.goHome();
                return self.endPractice();
            },
        }
        return .none;
    }

    /// Starts an example of the tour, as Enter on its guide does: for tests and pictures.
    pub fn beginExample(self: *System, stop: usize) kit.Action {
        if (self.walkthrough == null) self.walkthrough = .{ .stage = .tour };
        self.walkthrough.?.stage = .tour;
        _ = self.walkthrough.?.tour.open(stop);
        return self.follow(.begin);
    }

    /// Tells the tour what the screens show and what happened, and opens the guide when an
    /// example is done.
    fn watchWith(self: *System, happened: tours.Happened) void {
        const walkthrough = if (self.walkthrough) |*shown| shown else return;
        if (walkthrough.takesKeys()) return;
        var found = self.facts();
        found.happened = happened;
        // Esc or Tab may still be down: their release must not act on the guide.
        if (walkthrough.watch(found)) if (self.held) |*held| {
            held.is_done = true;
        };
    }

    /// Looks at the screens, with what happened to an app that left the front.
    fn watch(self: *System) void {
        const happened = self.pending;
        self.pending = .none;
        self.watchWith(happened);
    }

    /// Whether Power is over everything but the lock screen, also over the walkthrough and Remove: while the device ends, and to say why
    /// an empty battery didn't turn it off.
    fn isCovered(self: *const System) bool {
        return if (self.power) |power| power.isEnding() or power.isNews() else false;
    }

    /// Keys while the walkthrough is in front. Esc and Tab act when they are released, so that
    /// a hold can be practised.
    fn walkthroughKey(self: *System, walkthrough: *Walkthrough, event: kit.KeyEvent, was_held: bool) kit.Action {
        if (kit.holdKey(event) != null) {
            walkthrough.touched(event.key.named, event.down);
            if (event.down or was_held) return .none;
            return self.follow(walkthrough.tapped(event.key.named));
        }
        return self.follow(walkthrough.handleKey(event));
    }

    /// A modifier went down or came up. Only the keyboard lessons show them.
    pub fn modifiersChanged(self: *System, modifiers: kit.Modifiers) void {
        if (self.lock == null) if (self.walkthrough) |*walkthrough| walkthrough.modifiersChanged(modifiers);
    }

    pub fn handleKey(self: *System, event: kit.KeyEvent) kit.Action {
        // The service that counts on may not have started, or not yet. Then the kit doesn't know that the screen is covered.
        if (self.lock == null) if (self.power) |power| if (power.isEnding()) return self.coveredKey(event) orelse .none;
        const was_held = if (self.held) |held| held.is_done or held.time_ms >= tap_ms else false;
        const is_tap = if (self.held) |held| !event.down and event.is(held.key) and !was_held else false;
        if (self.trackHold(event)) return .none;
        // The key still does what it does.
        if (event.phase() == .press and !self.isCovered()) self.message = null;
        if (self.lock == null and !self.isCovered()) if (self.walkthrough) |*walkthrough| {
            if (walkthrough.takesKeys()) return self.walkthroughKey(walkthrough, event, was_held);
            // An example: Esc on Home opens the guide, and Fn+H its How to.
            const facts_now = self.facts();
            if (event.down and facts_now.on_home and event.is(.esc) and !event.ctrl and !event.alt) {
                walkthrough.pause();
                if (self.held) |*held| held.is_done = true;
                return .none;
            }
            if (event.phase() == .press and event.is(.help)) {
                walkthrough.help();
                return .none;
            }
        };
        const was_covered = self.lock == null and self.isCovered();
        const action = self.handleSystemKey(event, is_tap);
        // The rest of the Esc that closed Power would skip a part of the walkthrough.
        if (was_covered and !self.isCovered()) if (self.held) |*held| {
            held.is_done = true;
        };
        self.watch();
        return action;
    }

    /// A key while the count of Turn Off or Restart covers the screen. Holding Tab still locks, holding Esc goes Home, and the lock
    /// screen opens. Nobody would see what the others do. The release comes here too, and a tap does nothing.
    pub fn coveredKey(self: *System, event: kit.KeyEvent) ?kit.Action {
        if (self.lock != null) return self.handleKey(event);
        // A modifier may have gone down before the release.
        if (event.down and kit.holdKey(event) == null) return null;
        _ = self.trackHold(event);
        return .none;
    }

    /// A key that goes down while the reminder of a low battery takes the keys of the app. Holding Esc or Tab and Fn+Tab still work, as
    /// they do over an app. A tap does nothing: the release comes to `coveredKey`.
    pub fn reminderKey(self: *System, event: kit.KeyEvent) ?kit.Action {
        // The Lock Screen shows no reminder. One that comes now waits until it is open.
        if (self.lock != null) return null;
        if (kit.holdKey(event) != null) {
            _ = self.trackHold(event);
            return .none;
        }
        if (!event.function or !event.is(.tab)) return null;
        // These have the keys before the switcher, and would take it for a Tab.
        if (self.power) |power| if (power.isOpen()) return null;
        if (self.removing) |removing| if (removing.isOpen()) return null;
        return self.handleKey(event);
    }

    fn openSearch(self: *System, space: kit.KeyEvent) void {
        self.search_from = if (self.screen == .all) .all else .home;
        self.screen = .{ .search = .init(self.input_language) };
        // A held Space opens search once and types nothing into it.
        self.screen.search.field.input.holdKey(space.key);
    }

    /// Asks whether the app of the menu that has just opened can be removed.
    fn considerRemoval(self: *System) void {
        const removing = self.removing orelse return;
        if (self.home.mode != .menu) return;
        removing.consider(self.home.app());
        self.home.setRemovable(removing.canRemove());
    }

    /// Whether the program of an app is open behind the system.
    fn openId(self: *const System, key: []const u8) ?u32 {
        for (self.open[0..self.open_count]) |*entry| if (std.mem.eql(u8, entry.app.key(), key)) return entry.id;
        return null;
    }

    /// Shows what the removal of an app has changed.
    fn followRemoval(self: *System, removing: *Removing, outcome: Removing.Outcome) kit.Action {
        const copies = removing.removed();
        const has_changed = copies.len != self.all.removed.len;
        self.all.removed = copies;
        if (has_changed) self.all.select(&self.home.layout, removing.key.get());
        switch (outcome) {
            .none => {},
            // `left` goes on once it has ended.
            .end => |key| if (self.openId(key)) |id| return .{ .end = .{ .program = id } } else removing.go(),
            .removed => |name| {
                self.reloadApps(removing.key.get());
                self.message = .say(name, " is removed.");
            },
            .returned => |key| {
                self.reloadApps(key);
                self.home.takeBefore(key);
                self.message = .say(removing.name.get(), " is back.");
                self.saveOrder();
            },
            .deleted => |name| self.message = .say(name, "'s copy is deleted."),
            .outdated => |key| self.reloadApps(key),
        }
        return .none;
    }

    /// A key for the tiles of Home, or for the menu of an app.
    fn handleHomeKey(self: *System, event: kit.KeyEvent) kit.Action {
        defer if (self.home.mode == .tiles) if (self.removing) |removing| removing.forget();
        switch (self.home.handleKey(event, &self.values.favourites)) {
            .none => {},
            .ordered => self.saveOrder(),
            .hidden => {
                self.message = .say("It is hidden.", " Press A for All Apps.");
                self.saveOrder();
            },
            .remove => {
                if (self.removing) |removing| removing.ask(self.home.app(), self.home.wasBefore());
                self.home.cancel();
            },
            .favourites => self.saveValues(),
            .open => |app| {
                const by: tours.By = if (event.key != .character)
                    .tile
                else if (std.mem.indexOfScalar(u8, kit.settings.favourite_keys, event.key.character) != null)
                    .favourite_key
                else
                    .position_key;
                return self.openApp(app, by);
            },
        }
        return .none;
    }

    /// A key in All Apps, or in the menu of an app there.
    fn handleAllKey(self: *System, event: kit.KeyEvent, is_tap: bool) kit.Action {
        if (self.home.mode != .tiles) return self.handleHomeKey(event);
        if (is_tap and event.is(.tab)) {
            if (self.all.listed(&self.home.layout)) |app| {
                self.home.openMenuOf(app);
                self.considerRemoval();
            } else if (self.removing) |removing| removing.openMenu(self.all.removedIndex(&self.home.layout).?);
        } else if (event.down and event.is(.space)) {
            self.openSearch(event);
        } else if (isLetter(event, 'd')) {
            self.quick = .{};
        } else if (isLetter(event, 'p')) {
            if (self.power) |power| power.open(self.values.theme);
        } else switch (self.all.handleKey(event, &self.home.layout)) {
            .none => {},
            .back => self.screen = .home,
            .menu => |index| if (self.removing) |removing| removing.openMenu(index),
            .open => |app| return self.openApp(app, .all_apps),
        }
        return .none;
    }

    /// Brings the program back that the lock screen covered, if there is one.
    fn returnToApp(self: *System) kit.Action {
        const id = self.locked_over orelse return .none;
        self.locked_over = null;
        for (self.open[0..self.open_count]) |entry| if (entry.id == id) return self.bringToFront(entry.app.key(), .unlock, self.home.place.page, entry.program);
        return .none;
    }

    /// Esc or Tab also acts when it comes up after a tap, as a key that may be held.
    fn handleSystemKey(self: *System, event: kit.KeyEvent, is_tap: bool) kit.Action {
        if (self.lock) |*lock| {
            if (!lock.handleKey(event)) return .none;
            self.lock = null;
            // The Tab before the Enter may still be down: its release is no tap on Home.
            if (self.held) |*held| held.is_done = true;
            // Why the device didn't turn off comes first, and nobody could see it here. The program follows when that is closed.
            if (self.power) |power| if (power.isOpen()) return .none;
            return self.returnToApp();
        }
        if (event.down and event.is(.home)) {
            self.goHome();
            return .none;
        }
        const removing = if (self.removing) |removing| (if (removing.isOpen()) removing else null) else null;
        // The menu of Power never opens over Remove, but why an empty battery turned nothing off comes over everything.
        if (self.power) |power| if (power.isOpen() and (removing == null or power.isNews())) {
            power.handleKey(event);
            return if (power.isOpen()) .none else self.returnToApp();
        };
        if (removing) |open| return self.followRemoval(open, open.handleKey(event));
        if (event.down and event.function and event.is(.tab)) {
            // Held, it opens the switcher once, rather than start it over.
            if (event.repeat) return .none;
            self.home.cancel();
            self.switcher = .init(self.open[0..self.open_count], null);
            return .none;
        }
        if (self.switcher) |*shown| {
            const choice = shown.handleKey(event) orelse return .none;
            switch (choice) {
                // The kit ends it, and `left` gives the strip without it.
                .end => |id| return .{ .end = .{ .program = id } },
                .open => |program| {
                    self.switcher = null;
                    return self.bringToFront(appOf(self.home.layout.apps, program.path, program.name).key(), .switcher, self.home.place.page, program);
                },
                .close => {
                    self.switcher = null;
                    return .none;
                },
            }
        }
        const is_back = event.down and event.is(.esc);
        if (self.quick) |*quick| {
            if (is_back) {
                self.quick = null;
            } else self.handleQuickKey(quick, event);
            return .none;
        }
        switch (self.screen) {
            .home => if (self.home.mode != .tiles) {
                return self.handleHomeKey(event);
            } else if (is_tap and event.is(.tab)) {
                self.home.openMenu();
                self.considerRemoval();
            } else if (event.down and event.is(.space)) {
                self.openSearch(event);
            } else if (isLetter(event, 'd')) {
                self.quick = .{};
            } else if (isLetter(event, 'p')) {
                if (self.power) |power| power.open(self.values.theme);
            } else if (isLetter(event, 'a')) {
                self.all.goToStart();
                self.screen = .all;
            } else return self.handleHomeKey(event),
            .all => return self.handleAllKey(event, is_tap),
            // Esc cancels a word being spelled before it leaves search.
            .search => |*search| {
                if (is_tap and event.is(.tab)) if (search.pick(&self.home.layout)) |found| if (found == .hidden) {
                    self.home.unhide(found.hidden.key());
                    self.saveOrder();
                };
                const outcome = search.handleKey(event, &self.home.layout);
                self.input_language = search.field.language();
                switch (outcome) {
                    .none => {},
                    .back => self.screen = if (self.search_from == .all) .all else .home,
                    .open => |found| switch (found) {
                        .app, .hidden => |app| return self.openApp(app, .search),
                        .setting => |setting| return self.openSetting(setting),
                        // Search stays behind the guide, with its query.
                        .guide => |guide| self.walkthrough = if (guide == .tour) .launcherTour() else .keyboardGuide(),
                    },
                }
            },
            .app => |app| if (is_back) {
                self.screen = .home;
                self.watchWith(.{ .left = .{ .app = app.key(), .leave = .quit } });
            },
        }
        return .none;
    }

    pub fn tickInterval(self: *const System) ?u32 {
        var interval: ?u32 = if (self.lock) |*lock| lock.tickInterval() else null;
        if (self.held) |held| if (!held.is_done) {
            const wanted = if (held.time_ms < tap_ms) tap_ms - held.time_ms else notice_ms;
            interval = @min(interval orelse wanted, wanted);
        };
        if (self.walkthrough) |*walkthrough| if (walkthrough.tickInterval()) |wanted| {
            interval = @min(interval orelse wanted, wanted);
        };
        const scrolling = switch (self.inFront()) {
            .home => self.home.tickInterval(),
            .all => self.all.tickInterval(&self.home.layout),
            .other => null,
        };
        if (scrolling) |wanted| interval = @min(interval orelse wanted, wanted);
        if (self.controls) |controls| if (controls.pollInterval()) |wanted| {
            interval = @min(interval orelse wanted, wanted);
        };
        if (!self.isCovered()) if (self.message) |*message| {
            interval = @min(interval orelse message.left_ms, message.left_ms);
        };
        if (self.removing) |removing| if (removing.tickInterval()) |wanted| {
            interval = @min(interval orelse wanted, wanted);
        };
        if (self.power) |power| if (power.tickInterval()) |wanted| {
            interval = @min(interval orelse wanted, wanted);
        };
        if (self.start_later != null) interval = @min(interval orelse start_later_ms, self.start_later_left_ms);
        return interval;
    }

    pub fn tick(self: *System, elapsed_ms: u32) void {
        if (self.start_later) |begin| {
            self.start_later_left_ms -|= elapsed_ms;
            if (self.start_later_left_ms == 0) {
                self.start_later_left_ms = start_later_ms;
                if (begin()) self.start_later = null;
            }
        }
        if (builtin.os.tag != .freestanding) if (self.controls) |controls| if (controls.pollInterval() != null) {
            controls.poll();
            self.followChange(controls);
            self.showLevels();
        };
        if (!self.isCovered()) if (self.message) |*message| {
            message.left_ms -|= elapsed_ms;
            if (message.left_ms == 0) self.message = null;
        };
        if (self.removing) |removing| {
            const could = removing.canRemove();
            _ = self.followRemoval(removing, removing.tick(elapsed_ms));
            if (!could and removing.canRemove()) self.home.setRemovable(true);
        }
        if (self.power) |power| {
            power.tick(elapsed_ms);
            // A dark screen means that the power may go, so the screen timeout has to wait.
            if (builtin.os.tag != .freestanding) if (power.isEnding()) if (self.controls) |controls| {
                controls.used_at = null;
            };
        }
        if (self.lock) |*lock| {
            lock.tick(elapsed_ms);
            if (self.isBacklightOff()) |is_off| lock.dark = is_off;
            if (self.cap_seen) |read| if (lock.wantsCap(elapsed_ms)) {
                lock.cap = .{ .record = read() };
            };
        }
        if (self.walkthrough) |*walkthrough| walkthrough.tick(elapsed_ms);
        switch (self.inFront()) {
            .home => self.home.tick(elapsed_ms),
            .all => self.all.tick(elapsed_ms, &self.home.layout),
            .other => {},
        }
        const held = if (self.held) |*held| held else return;
        held.time_ms +|= elapsed_ms;
        if (held.is_done or held.time_ms < hold_ms) return;
        held.is_done = true;
        if (self.lock != null) return;
        // In front, the walkthrough decides what a hold does: practice keeps it.
        if (self.walkthrough) |*walkthrough| if (walkthrough.takesKeys() and !(held.key == .tab and walkthrough.allowsLock())) {
            if (!self.isCovered()) walkthrough.held(held.key);
            return;
        };
        if (held.key == .tab) {
            self.lock = self.lockScreen();
            if (self.removing) |removing| removing.leave();
            if (self.power) |power| power.dismiss();
        } else self.goHome();
        self.watch();
    }

    /// The screens of the system, without the walkthrough.
    fn renderScreens(self: *const System, canvas: *kit.Canvas, context: kit.Context) void {
        canvas.clear(context.theme.background);
        // In the order in which they take the keys.
        if (self.removing) |removing| if (removing.isOpen()) return kit.ui.draw(removing, canvas, context);
        if (self.power) |power| if (power.isOpen()) return kit.ui.draw(power, canvas, context);
        if (self.switcher) |*shown| return shown.render(canvas, context);
        if (self.quick) |*quick| return quick.render(canvas, context, &self.values);
        switch (self.screen) {
            .home => self.home.render(canvas, context, &self.values.favourites),
            .all => if (self.home.mode == .tiles) self.all.render(canvas, context, &self.home.layout) else self.home.render(canvas, context, &self.values.favourites),
            .search => |*search| kit.ui.draw(&search_module.Frame{ .search = search, .layout = &self.home.layout, .values = &self.values }, canvas, context),
            .app => |app| drawPlaceholder(canvas, context, app),
        }
    }

    /// Linux ends Qubix OS, and the open apps quit now.
    pub fn stopping(self: *System) void {
        if (self.power) |power| power.stopping();
    }

    pub fn render(self: *const System, canvas: *kit.Canvas, context: kit.Context) void {
        if (self.power) |power| if (power.isEnding()) return kit.ui.draw(power, canvas, context);
        if (self.lock) |*lock| {
            canvas.clear(context.theme.background);
            return lock.render(canvas, context);
        }
        self.renderUnlocked(canvas, context);
        // What happens behind Power, such as the end of a removal, is told when that is closed.
        if (!self.isCovered()) if (self.message) |*message| kit.widgets.drawMessage(canvas, context.theme, message.text());
        const held = self.held orelse return;
        if (held.is_done or held.time_ms < tap_ms) return;
        kit.widgets.drawHoldNotice(canvas, context.theme, .{ .key = if (held.key == .tab) .tab else .esc, .ms = held.time_ms });
    }

    /// The screens, or the walkthrough over them.
    fn renderUnlocked(self: *const System, canvas: *kit.Canvas, context: kit.Context) void {
        // Nobody asked for it, so it comes over whatever was open when the battery was empty.
        if (self.power) |power| if (power.isNews()) return kit.ui.draw(power, canvas, context);
        const walkthrough = if (self.walkthrough) |*shown| shown else return self.renderScreens(canvas, context);
        if (walkthrough.showsSystem()) {
            self.renderScreens(canvas, context);
            var ui: kit.Ui = .begin(canvas, context);
            const found = self.facts();
            walkthrough.viewOver(&ui, found);
            ui.end();
            // An example that is over: a mark after its hints.
            if (walkthrough.stage == .tour and walkthrough.tour.complete and (found.on_home or found.in_search)) {
                var buffer: [2]kit.widgets.Hint = undefined;
                tours.drawDoneMark(canvas, context.theme, walkthrough.tour.exerciseHints(found, &buffer), if (found.on_home) found.page_count else 0);
            }
            return;
        }
        // The guide of an example shows its screen, small.
        const with_thumbnail = walkthrough.stage == .tour and walkthrough.tour.screen == .card;
        if (with_thumbnail) {
            self.renderScreens(canvas, context);
            thumbnail.capture(canvas);
        }
        const frame: WalkthroughFrame = .{ .walkthrough = walkthrough, .thumbnail = if (with_thumbnail) &thumbnail else null };
        kit.ui.draw(&frame, canvas, context);
    }
};

fn send(system: *System, named: kit.NamedKey, down: bool) void {
    _ = system.handleKey(.{ .key = .{ .named = named }, .down = down });
}

fn tap(system: *System, named: kit.NamedKey) void {
    send(system, named, true);
    send(system, named, false);
}

/// The keyboard sending a held key again.
fn sendRepeat(system: *System, named: kit.NamedKey) void {
    _ = system.handleKey(.{ .key = .{ .named = named }, .down = true, .repeat = true });
}

test "space opens search, and esc goes back" {
    var system: System = .{};
    tap(&system, .space);
    _ = system.handleKey(.{ .key = .{ .character = 'g' }, .down = true });
    tap(&system, .enter);
    try std.testing.expectEqualStrings("gps", system.screen.app.name);
    tap(&system, .esc);
    try std.testing.expect(system.screen == .home);
}

test "a tap on tab opens the menu of the tile, holding it locks" {
    var system: System = .{};
    try std.testing.expect(system.tickInterval() == null); // nothing to wait for
    send(&system, .tab, true);
    system.tick(hold_ms - 1);
    send(&system, .tab, false);
    system.tick(hold_ms);
    try std.testing.expect(system.lock == null and system.home.mode == .tiles); // too long for a tap

    send(&system, .tab, true);
    try std.testing.expect(system.home.mode == .tiles); // not before it comes up
    send(&system, .tab, false);
    try std.testing.expect(system.home.mode == .menu);
    tap(&system, .esc);

    send(&system, .tab, true);
    try std.testing.expectEqual(tap_ms, system.tickInterval().?);
    sendRepeat(&system, .tab); // the repeats of a held key don't start over
    system.tick(hold_ms);
    try std.testing.expect(system.lock != null);
}

test "what had no room at the start is tried again until it runs, and then nothing waits" {
    const Tries = struct {
        var count: usize = 0;

        fn begin() bool {
            count += 1;
            return count == 2;
        }
    };
    Tries.count = 0;
    var system: System = .{ .start_later = Tries.begin };
    for (0..2) |tries| {
        try std.testing.expectEqual(start_later_ms, system.tickInterval().?);
        system.tick(start_later_ms - 1);
        try std.testing.expectEqual(tries, Tries.count);
        try std.testing.expectEqual(1, system.tickInterval().?);
        system.tick(1);
    }
    try std.testing.expectEqual(2, Tries.count);
    try std.testing.expectEqual(null, system.tickInterval());
}

/// Whether the hold notice is on the screen: its border is in the theme's main colour.
fn showsNotice(system: *const System) bool {
    var canvas: kit.Canvas = .{};
    const theme = kit.BuiltInTheme.default.load();
    system.render(&canvas, .{ .theme = &theme, .status = .{} });
    // The left and the top edge, where the tiles of Home have a gap and a corner.
    return std.meta.eql(canvas.pixels[130 * kit.width + 8], theme.main) and std.meta.eql(canvas.pixels[115 * kit.width + 160], theme.main);
}

test "a held key says what it will do, and does nothing when it comes up early" {
    for ([_]kit.NamedKey{ .esc, .tab }) |key| {
        var system: System = .{};
        for (0..3) |_| tap(&system, .right);
        send(&system, key, true);
        system.tick(tap_ms - 1);
        try std.testing.expect(!showsNotice(&system));
        system.tick(1);
        try std.testing.expect(showsNotice(&system));
        try std.testing.expectEqual(notice_ms, system.tickInterval().?);
        system.tick(hold_ms - tap_ms - 1);
        send(&system, key, false);
        try std.testing.expect(!showsNotice(&system));
        try std.testing.expect(system.lock == null and system.tickInterval() == null);
        try std.testing.expectEqual(1, system.home.place.page);
    }
}

test "a modified Tab never locks, and a plain one comes up also with a modifier" {
    var system: System = .{};
    _ = system.handleKey(.{ .key = .{ .named = .tab }, .down = true, .shift = true });
    system.tick(hold_ms);
    try std.testing.expect(system.lock == null);
    _ = system.handleKey(.{ .key = .{ .named = .tab }, .down = false, .shift = true });
    // Shift was tapped while Tab was down, and the driver keeps it down until the next key.
    send(&system, .tab, true);
    _ = system.handleKey(.{ .key = .{ .named = .tab }, .down = false, .shift = true });
    system.tick(hold_ms);
    try std.testing.expect(system.lock == null);
}

test "a press after a release that went to a program is a press" {
    var system: System = .{};
    tap(&system, .space);
    // Esc went Home over an app, and its release went to the app.
    system.left(.home, 1, &open_programs);
    tap(&system, .space);
    send(&system, .esc, true);
    try std.testing.expect(system.screen == .home);
}

test "a held Fn+Tab opens the switcher once, and a held Backspace closes one app" {
    var system: System = .{};
    system.left(.quit, 7, &open_programs);
    const switch_key: kit.KeyEvent = .{ .key = .{ .named = .tab }, .down = true, .function = true };
    _ = system.handleKey(switch_key);
    _ = press(&system, 'c');
    var held = switch_key;
    held.repeat = true;
    _ = system.handleKey(held);
    try std.testing.expectEqual(1, system.switcher.?.selected);
    try std.testing.expectEqual(4, system.handleKey(.{ .key = .{ .named = .backspace }, .down = true }).end.program);
    try std.testing.expect(system.handleKey(.{ .key = .{ .named = .backspace }, .down = true, .repeat = true }) == .none);
}

test "behind the count of Turn Off only a held Esc or Tab and the lock screen act" {
    var system: System = .{};
    for ("apd3") |character| try std.testing.expectEqual(null, system.coveredKey(.{ .key = .{ .character = character }, .down = true }));
    for ([_]kit.NamedKey{ .enter, .space, .home }) |named| try std.testing.expectEqual(null, system.coveredKey(.{ .key = .{ .named = named }, .down = true }));
    // A tap of Tab opens no menu, and isn't taken for a hold later.
    const tab: kit.KeyEvent = .{ .key = .{ .named = .tab }, .down = true };
    var release = tab;
    release.down = false;
    try std.testing.expectEqual(kit.Action.none, system.coveredKey(tab).?);
    release.shift = true;
    _ = system.coveredKey(release);
    release.shift = false;
    system.tick(hold_ms);
    try std.testing.expect(system.home.mode == .tiles and system.screen == .home and system.lock == null);
    // The reminder of a low battery can come in the middle of a hold, whose rest comes here.
    for ([_]u32{ 340, 900 }) |before_ms| {
        _ = system.handleKey(tab);
        system.tick(before_ms);
        _ = system.coveredKey(release);
        try std.testing.expect(system.home.mode == .tiles and system.lock == null);
        _ = system.handleKey(tab);
        system.tick(before_ms);
        system.tick(hold_ms - before_ms);
        _ = system.coveredKey(release);
        try std.testing.expect(system.lock != null);
        system.lock = null;
    }
    // Held, it locks, and the lock screen opens with its two keys.
    _ = system.coveredKey(tab);
    system.tick(hold_ms);
    _ = system.coveredKey(release);
    try std.testing.expect(system.lock != null);
    _ = system.coveredKey(tab);
    _ = system.coveredKey(release);
    _ = system.coveredKey(.{ .key = .{ .named = .enter }, .down = true });
    try std.testing.expect(system.lock == null);
}

test "the tab that locks doesn't unlock" {
    var system: System = .{};
    send(&system, .tab, true);
    system.tick(hold_ms);
    sendRepeat(&system, .tab); // still held
    tap(&system, .enter);
    try std.testing.expect(system.lock != null);
    send(&system, .tab, false);
    tap(&system, .tab);
    tap(&system, .enter);
    try std.testing.expect(system.lock == null);
}

/// Stands in for what the apps have written down.
var test_seen: ?kit.cap_record.Seen = null;

fn readTestSeen() ?kit.cap_record.Seen {
    return test_seen;
}

test "the lock screen follows the cap that an app finds while it is locked" {
    test_seen = .{ .cap = .lora, .is_now = false };
    var system: System = .{ .cap_seen = readTestSeen };
    send(&system, .tab, true);
    system.tick(hold_ms);
    send(&system, .tab, false);
    try std.testing.expectEqual(test_seen, system.lock.?.cap.record);
    // Another one is found, nobody has looked, and none is there. The label never has a part of the one before.
    for ([_]?kit.cap_record.Seen{ .{ .cap = .cc1101, .is_now = true }, null, .{ .cap = .none, .is_now = true }, .{ .cap = .lora, .is_now = true } }) |seen| {
        const before = system.lock.?.cap.record;
        test_seen = seen;
        system.tick(500);
        try std.testing.expectEqual(before, system.lock.?.cap.record);
        system.tick(500);
        try std.testing.expectEqual(seen, system.lock.?.cap.record);
    }
    // Dark, it doesn't look. It does as soon as a key lights it.
    system.lock.?.dark = true;
    test_seen = null;
    system.tick(5000);
    try std.testing.expect(system.lock.?.cap.record != null);
    system.lock.?.wake();
    system.tick(20);
    try std.testing.expectEqual(null, system.lock.?.cap.record);
}

test "the lock screen is dark exactly while the backlight is off, also around the count of Turn Off" {
    if (builtin.os.tag == .windows) return error.SkipZigTest;
    const io = std.testing.io;
    var directory = std.testing.tmpDir(.{});
    defer directory.cleanup();
    const folder = &directory.dir;
    try folder.createDirPath(io, "proc/7");
    try folder.writeFile(io, .{ .sub_path = "max_brightness", .data = "100\n" });
    var home_buffer: [std.fs.max_path_bytes]u8 = undefined;
    const home = home_buffer[0..try folder.realPath(io, &home_buffer)];
    var path_buffers: [2][std.fs.max_path_bytes]u8 = undefined;
    const settings_path = try std.fmt.bufPrint(&path_buffers[0], "{s}/settings.conf", .{home});
    const processes = try std.fmt.bufPrint(&path_buffers[1], "{s}/proc", .{home});
    var environment: std.process.Environ.Map = .init(std.testing.allocator);
    defer environment.deinit();
    const count = "/usr/lib/qubix/qubix-system\x00--leaving\x00off-default-7\x00";
    // When the count ends, from the last key on. Null for no count.
    for ([_]kit.settings.ScreenTimeout{ .@"30s", .@"2min" }) |timeout| for ([_]?i64{ null, 5_000, 29_500, 32_000, 40_000, 110_000, 122_000 }) |ends_ms| {
        errdefer std.debug.print("{t}, the count ended at {?d} ms\n", .{ timeout, ends_ms });
        const values: kit.settings.Values = .{ .screen_timeout = timeout };
        try kit.settings.save(io, settings_path, &values);
        try folder.writeFile(io, .{ .sub_path = "brightness", .data = "45\n" });
        if (ends_ms != null) try folder.writeFile(io, .{ .sub_path = "proc/7/cmdline", .data = count });
        var controls: kit.DeviceControls = .{ .io = io, .backlight = home, .settings_path = settings_path, .processes = processes, .environment = &environment };
        var system: System = .{ .values = values, .controls = &controls };
        send(&system, .tab, true);
        system.tick(hold_ms);
        send(&system, .tab, false);
        // As in the main loop: first the backlight, and then the tick.
        var now_ms: i64 = 0;
        while (!controls.followIdle(now_ms, false)) : (now_ms += 100) {
            if (ends_ms == now_ms) try folder.deleteFile(io, "proc/7/cmdline");
            system.tick(100);
            // Past its own timeout, the lock screen would ask for frames without a pause.
            try std.testing.expect(!system.lock.?.dark and system.tickInterval().? > 0);
            try std.testing.expect(now_ms < 300_000);
        }
        system.tick(100);
        try std.testing.expect(system.lock.?.dark and system.tickInterval() == null);
        const seconds: i64 = timeout.seconds().?;
        try std.testing.expect(now_ms >= @max(seconds * 1000, if (ends_ms) |at| at + 14_000 else 0));
        // The first key only lights it, and then two keys unlock as always.
        try std.testing.expect(controls.wakes(.{ .key = .{ .named = .tab }, .down = true }, now_ms));
        system.screenWoke();
        system.tick(100);
        try std.testing.expect(!system.lock.?.dark);
        tap(&system, .tab);
        tap(&system, .enter);
        try std.testing.expect(system.lock == null);
    };
}

test "under the reminder of a low battery Esc, Tab and Fn+Tab work as over an app, and nothing else does" {
    const release: kit.KeyEvent = .{ .key = .{ .named = .tab }, .down = false };
    const fn_tab: kit.KeyEvent = .{ .key = .{ .named = .tab }, .down = true, .function = true };
    var power: Power = .{ .io = std.testing.io, .program = null };
    var system: System = .{ .power = &power };
    for ("apd3") |character| try std.testing.expectEqual(null, system.reminderKey(.{ .key = .{ .character = character }, .down = true }));
    for ([_]kit.NamedKey{ .enter, .space, .home, .up }) |named| try std.testing.expectEqual(null, system.reminderKey(.{ .key = .{ .named = named }, .down = true }));
    // A tap opens no menu.
    try std.testing.expect(system.reminderKey(.{ .key = .{ .named = .tab }, .down = true }) != null);
    _ = system.coveredKey(release);
    try std.testing.expect(system.home.mode == .tiles and system.held == null);
    // Held, Tab locks, and Esc goes Home.
    _ = press(&system, ' ');
    tap(&system, .space);
    try std.testing.expect(system.screen == .search);
    _ = system.reminderKey(.{ .key = .{ .named = .esc }, .down = true });
    system.tick(kit.hold_ms);
    try std.testing.expect(system.screen == .home);
    _ = system.coveredKey(.{ .key = .{ .named = .esc }, .down = false });
    _ = system.reminderKey(.{ .key = .{ .named = .tab }, .down = true });
    system.tick(kit.hold_ms);
    try std.testing.expect(system.lock != null);
    // The Lock Screen has the keys, which nobody sees under a reminder.
    try std.testing.expectEqual(null, system.reminderKey(fn_tab));
    _ = system.coveredKey(release);
    system.lock = null;
    try std.testing.expect(system.reminderKey(fn_tab) != null and system.switcher != null);
    system.switcher = null;
    // Power has the keys first, and its selection must not move.
    power.open(.default);
    try std.testing.expectEqual(null, system.reminderKey(fn_tab));
    try std.testing.expect(system.switcher == null);
}

test "a count to the end of the power keeps the screen lit" {
    var environment: std.process.Environ.Map = .init(std.testing.allocator);
    defer environment.deinit();
    try environment.put("QUBIX_HARDWARE", "none");
    const values: kit.settings.Values = .{};
    var controls: kit.DeviceControls = .init(std.testing.io, &environment, null, &values);
    controls.used_at = 1;
    var power: Power = .{ .io = std.testing.io, .stage = .leaving, .choice = .turn_off };
    var system: System = .{ .power = &power, .controls = &controls };
    system.tick(20);
    try std.testing.expectEqual(null, controls.used_at);
    controls.used_at = 1;
    power.stage = .menu;
    system.tick(20);
    try std.testing.expectEqual(1, controls.used_at);
}

test "an empty battery turns the device off without a question, over whatever shows" {
    if (@import("builtin").os.tag == .windows) return error.SkipZigTest;
    var power: Power = .{ .io = std.testing.io, .program = "true", .processes = "/nowhere" };
    var system: System = .{ .power = &power };
    // An app has left the front for it.
    system.left(.battery, 1, &.{});
    try std.testing.expect(system.screen == .home);
    send(&system, .tab, true);
    system.tick(3000);
    try std.testing.expect(system.lock != null);
    // The Lock Screen keeps its keys, and the count shows over it.
    try std.testing.expect(system.hidesBattery(.{ .reminder = 15 }) and system.hidesBattery(.low));
    try std.testing.expect(!system.hidesBattery(.{ .count = 9 }));
    try std.testing.expect(system.batteryEmpty());
    try std.testing.expect(power.isEnding() and power.choice == .turn_off);
    try std.testing.expect(system.hidesBattery(.{ .count = 0 }));
    // A second call doesn't ask again, and says so.
    power.waited_ms = 5000;
    try std.testing.expect(!system.batteryEmpty());
    try std.testing.expectEqual(5000, power.waited_ms);
}

test "when an empty battery turns nothing off, the reason shows over what was open, and takes the keys until it is closed" {
    const Frame = struct {
        var canvas: kit.Canvas = .{};
        var frames: [2][kit.max_frame_size]u8 = undefined;

        /// Whether the system shows exactly what Power does by itself.
        fn showsPower(system: *const System, power: *const Power) bool {
            const theme = kit.BuiltInTheme.default.load();
            const context: kit.Context = .{ .theme = &theme, .status = .{} };
            const size = canvas.frameSize();
            system.render(&canvas, context);
            canvas.encodeRgb565(frames[0][0..size]);
            canvas.clear(theme.background);
            kit.ui.draw(power, &canvas, context);
            canvas.encodeRgb565(frames[1][0..size]);
            return std.mem.eql(u8, frames[0][0..size], frames[1][0..size]);
        }
    };
    for ([_]enum { quick, switcher, locked }{ .quick, .switcher, .locked }) |open| {
        // As in the emulator: there is no program that turns the device off.
        var power: Power = .{ .io = std.testing.io, .program = null };
        var system: System = .{ .power = &power };
        switch (open) {
            .quick => system.quick = .{},
            .switcher => system.switcher = .init(&.{}, null),
            .locked => system.lock = system.lockScreen(),
        }
        try std.testing.expect(system.batteryEmpty());
        try std.testing.expect(power.isOpen() and !power.isEnding());
        try std.testing.expectEqual(open != .locked, Frame.showsPower(&system, &power));
        // It doesn't unlock the device, and waits behind the lock.
        if (open == .locked) {
            tap(&system, .tab);
            tap(&system, .enter);
            try std.testing.expect(system.lock == null and power.isOpen());
            try std.testing.expect(Frame.showsPower(&system, &power));
        }
        tap(&system, .esc);
        try std.testing.expect(!power.isOpen() and !Frame.showsPower(&system, &power));
        // What was open is still there.
        try std.testing.expectEqual(open == .quick, system.quick != null);
        try std.testing.expectEqual(open == .switcher, system.switcher != null);
    }
}

test "what was open is still there after unlocking" {
    var system: System = .{};
    tap(&system, .enter);
    send(&system, .tab, true);
    system.tick(hold_ms);
    send(&system, .tab, false);
    tap(&system, .esc); // the lock screen takes every key
    tap(&system, .tab);
    tap(&system, .enter);
    try std.testing.expectEqualStrings("settings", system.screen.app.name);
}

test "an installed app runs, and Home has its tile selected" {
    const installed = [_]App{.{ .name = "pet", .program = "/apps/pet/app" }};
    const list = apps.bundled ++ installed;
    var system: System = .{ .home = .init(&list) };
    tap(&system, .space);
    for ("pet") |character| _ = system.handleKey(.{ .key = .{ .character = character }, .down = true });
    const action = system.handleKey(.{ .key = .{ .named = .enter }, .down = true });
    try std.testing.expectEqualStrings("/apps/pet/app", action.open.path);
    try std.testing.expect(system.screen == .home);
    try std.testing.expectEqual(6, system.home.place.page);
}

test "an app can be opened at start" {
    const installed = [_]App{.{ .name = "pet", .program = "/apps/pet/app" }};
    const list = apps.bundled ++ installed;
    var system: System = .{ .home = .init(&list), .open_at_start = "pet" };
    try std.testing.expectEqualStrings("/apps/pet/app", system.start().open.path);
    system.open_at_start = "missing";
    try std.testing.expect(system.start() == .none);
}

test "holding esc goes to the first page" {
    var system: System = .{};
    for (0..3) |_| tap(&system, .right);
    try std.testing.expectEqual(1, system.home.place.page);
    send(&system, .esc, true);
    system.tick(hold_ms);
    try std.testing.expectEqual(0, system.home.place.page);
}

fn press(system: *System, character: u8) kit.Action {
    return system.handleKey(.{ .key = .{ .character = character }, .down = true });
}

/// Two programs open behind the system, as the kit lists them.
const open_programs = [_]kit.OpenProgram{
    .{ .id = 1, .path = "/apps/pet/app", .argument = null, .preview = null, .memory_kib = 2048 },
    .{ .id = 4, .path = "/bin/qubix-settings", .argument = "screen-timeout", .preview = null, .memory_kib = null },
};

test "d opens Quick Controls, which change values in place, and esc goes back" {
    var system: System = .{};
    _ = press(&system, 'd');
    try std.testing.expect(system.quick != null);
    _ = press(&system, 'c'); // Wi-Fi is on already
    _ = press(&system, 'x');
    _ = press(&system, 'c');
    try std.testing.expect(system.values.bluetooth);
    tap(&system, .esc);
    try std.testing.expect(system.quick == null and system.screen == .home);
}

test "a setting found in search opens Settings on it, and search stays behind" {
    const list = [_]App{.{ .icon = .settings, .name = "settings", .program = "/bin/qubix-settings" }};
    var system: System = .{ .home = .init(&list) };
    tap(&system, .space);
    for ("scr") |character| _ = press(&system, character);
    const action = system.handleKey(.{ .key = .{ .named = .enter }, .down = true });
    try std.testing.expectEqualStrings("/bin/qubix-settings", action.open.path);
    try std.testing.expectEqualStrings("screen-timeout", action.open.argument.?);
    system.left(.quit, 3, &.{});
    try std.testing.expectEqualStrings("scr", system.screen.search.query());
}

test "esc cancels a word in search before it leaves, and search keeps its language" {
    var system: System = .{};
    tap(&system, .space);
    _ = system.handleKey(.{ .key = .{ .named = .space }, .down = true, .ctrl = true });
    send(&system, .space, false);
    for ("ni") |character| _ = press(&system, character);
    tap(&system, .esc);
    try std.testing.expect(system.screen == .search);
    try std.testing.expectEqualStrings("", system.screen.search.query());
    tap(&system, .esc);
    try std.testing.expect(system.screen == .home);
    tap(&system, .space);
    try std.testing.expectEqual(kit.InputLanguage.chinese, system.screen.search.field.language());
}

test "a held space opens search once and types nothing" {
    var system: System = .{};
    for (0..5) |_| send(&system, .space, true);
    try std.testing.expectEqualStrings("", system.screen.search.query());
    send(&system, .space, false);
    tap(&system, .space);
    try std.testing.expectEqualStrings(" ", system.screen.search.query());
}

test "number keys open tiles on Home and type in search" {
    var system: System = .{};
    _ = press(&system, '2');
    try std.testing.expectEqualStrings("files", system.screen.app.name);
    tap(&system, .esc);
    _ = press(&system, '7');
    try std.testing.expectEqualStrings("messages", system.screen.app.name);
    tap(&system, .esc);
    tap(&system, .space);
    _ = press(&system, '7');
    try std.testing.expectEqualStrings("7", system.screen.search.query());
}

test "holding tab over an app locks, and unlocking brings the app back" {
    var system: System = .{};
    system.left(.lock, 4, &open_programs);
    try std.testing.expect(system.lock != null);
    sendRepeat(&system, .tab); // the repeat of the held Tab doesn't count
    tap(&system, .enter);
    try std.testing.expect(system.lock != null);
    send(&system, .tab, false);
    tap(&system, .tab);
    const action = system.handleKey(.{ .key = .{ .named = .enter }, .down = true });
    try std.testing.expectEqualStrings("/bin/qubix-settings", action.open.path);
    try std.testing.expectEqualStrings("screen-timeout", action.open.argument.?);
    try std.testing.expect(system.lock == null);
}

test "unlocking over an app first shows why an empty battery turned nothing off, and then brings the app back" {
    for ([_]kit.NamedKey{ .esc, .enter, .home }) |last| {
        var power: Power = .{ .io = std.testing.io, .program = null };
        var system: System = .{ .power = &power };
        system.left(.lock, 4, &open_programs);
        send(&system, .tab, false);
        try std.testing.expect(system.batteryEmpty());
        tap(&system, .tab);
        const unlocked = system.handleKey(.{ .key = .{ .named = .enter }, .down = true });
        send(&system, .enter, false);
        try std.testing.expect(unlocked == .none and system.lock == null and power.isOpen());
        // A key for the app isn't one for the reason, and none reaches the app.
        try std.testing.expect(press(&system, 'x') == .none);
        const action = system.handleKey(.{ .key = .{ .named = last }, .down = true });
        try std.testing.expect(!power.isOpen());
        if (last == .home) {
            try std.testing.expect(action == .none and system.locked_over == null);
        } else try std.testing.expectEqualStrings("/bin/qubix-settings", action.open.path);
        // It comes back once.
        system.left(.home, 4, &open_programs);
        power.open(.default);
        try std.testing.expect(system.handleKey(.{ .key = .{ .named = .esc }, .down = true }) == .none);
    }
}

test "what to install for Chinese input waits while Power or the Lock Screen is there" {
    var power: Power = .{ .io = std.testing.io, .program = null };
    var system: System = .{ .power = &power };
    try std.testing.expect(!system.coversAdvice());
    // Linux was asked, and can still refuse.
    power.stage = .leaving;
    try std.testing.expect(system.coversAdvice());
    power.stage = .closed;
    try std.testing.expect(system.batteryEmpty() and system.coversAdvice());
    tap(&system, .enter);
    try std.testing.expect(!system.coversAdvice());
    system.lock = system.lockScreen();
    try std.testing.expect(system.coversAdvice());
}

test "during the walkthrough the reason why an empty battery turned nothing off comes first, and closing it skips nothing" {
    for ([_]kit.NamedKey{ .esc, .enter }) |key| for ([_]bool{ false, true }) |is_locked| {
        var power: Power = .{ .io = std.testing.io, .program = null };
        var system: System = .{ .power = &power, .walkthrough = Walkthrough.atLaunch(.{}, false, .{}) };
        // The opening has no Lock Screen, and the offer has one.
        if (is_locked) {
            system.walkthrough.?.stage = .{ .offer = .{} };
            system.lock = system.lockScreen();
        }
        const stage = system.walkthrough.?.stage;
        try std.testing.expect(system.batteryEmpty() and power.isNews());
        if (is_locked) {
            tap(&system, .tab);
            tap(&system, .enter);
            try std.testing.expect(system.lock == null);
        }
        _ = press(&system, 'h');
        try std.testing.expect(power.isNews());
        try std.testing.expectEqual(stage, system.walkthrough.?.stage);
        tap(&system, key);
        try std.testing.expect(!power.isOpen());
        try std.testing.expectEqual(stage, system.walkthrough.?.stage);
        // The next key is the walkthrough's again.
        tap(&system, .esc);
        try std.testing.expect(system.walkthrough == null or !std.meta.eql(stage, system.walkthrough.?.stage));
    };
}

test "holding esc over an app goes home and keeps it open" {
    var system: System = .{};
    tap(&system, .space);
    system.left(.home, 1, &open_programs);
    try std.testing.expect(system.screen == .home);
    sendRepeat(&system, .esc); // still held
    send(&system, .esc, false);
    try std.testing.expectEqual(2, system.open_count);
}

test "fn+tab over an app opens the switcher on it, and esc returns to it" {
    const installed = [_]App{.{ .name = "pet", .program = "/apps/pet/app" }};
    const list = apps.bundled ++ installed;
    var system: System = .{ .home = .init(&list) };
    system.left(.switcher, 4, &open_programs);
    try std.testing.expectEqual(1, system.switcher.?.selected);
    try std.testing.expectEqualStrings("pet", system.switcher.?.entries[0].app.name);
    _ = press(&system, 'c');
    const action = system.handleKey(.{ .key = .{ .named = .esc }, .down = true });
    try std.testing.expectEqualStrings("/bin/qubix-settings", action.open.path);
    try std.testing.expect(system.switcher == null);
}

test "fn+tab on Home opens the switcher, enter resumes the selection" {
    var system: System = .{};
    system.left(.quit, 7, &open_programs);
    _ = system.handleKey(.{ .key = .{ .named = .tab }, .down = true, .function = true });
    try std.testing.expectEqual(0, system.switcher.?.selected);
    try std.testing.expect(system.held == null); // Fn+Tab is no Tab
    _ = press(&system, 'z');
    const action = system.handleKey(.{ .key = .{ .named = .enter }, .down = true });
    try std.testing.expectEqualStrings("/bin/qubix-settings", action.open.path);
    // Without open apps, Esc closes it.
    system.left(.quit, 4, &.{});
    _ = system.handleKey(.{ .key = .{ .named = .tab }, .down = true, .function = true });
    try std.testing.expect(system.handleKey(.{ .key = .{ .named = .esc }, .down = true }) == .none);
    try std.testing.expect(system.switcher == null and system.screen == .home);
}

/// The programs of the random test: two paused, one that runs in the background.
const fuzz_programs = open_programs ++ [_]kit.OpenProgram{
    .{ .id = 6, .path = "/bin/qubix-gps", .argument = null, .preview = null, .memory_kib = 16 * 1024, .background = true },
};

test "backspace in the switcher closes an app, and closing the last leaves for Home" {
    var system: System = .{};
    system.left(.switcher, 4, &open_programs);
    const backspace: kit.KeyEvent = .{ .key = .{ .named = .backspace }, .down = true };
    try std.testing.expectEqual(4, system.handleKey(backspace).end.program);
    // The kit ends it, and says which programs are still open.
    system.left(.quit, 4, open_programs[0..1]);
    try std.testing.expectEqual(1, system.switcher.?.count);
    try std.testing.expectEqual(1, system.switcher.?.entries[0].id);
    try std.testing.expectEqual(1, system.handleKey(backspace).end.program);
    system.left(.quit, 1, &.{});
    try std.testing.expect(system.switcher == null and system.screen == .home);
}

test "the switcher follows programs that end by themselves, and closes with the last one" {
    var system: System = .{};
    try std.testing.expect(!system.showsOpen());
    system.left(.switcher, 6, &fuzz_programs);
    try std.testing.expect(system.showsOpen());
    system.openChanged(fuzz_programs[1..]);
    try std.testing.expectEqual(2, system.switcher.?.count);
    // The selection is still on GPS.
    try std.testing.expectEqual(6, system.switcher.?.entries[system.switcher.?.selected].id);
    try std.testing.expectEqual(null, system.openId("settings"));
    system.openChanged(&.{});
    try std.testing.expect(!system.showsOpen() and system.switcher == null and system.screen == .home);
}

test "an app that works in the background opens as one, and the switcher marks it running" {
    const list = [_]App{.{ .icon = .gps, .name = "gps", .program = "/bin/qubix-gps", .background = true }};
    var system: System = .{ .home = .init(&list) };
    const action = system.handleKey(.{ .key = .{ .named = .enter }, .down = true });
    try std.testing.expect(action.open.background);
    system.left(.home, 6, fuzz_programs[2..]);
    _ = system.handleKey(.{ .key = .{ .named = .tab }, .down = true, .function = true });
    try std.testing.expect(system.switcher.?.entries[0].running);
    try std.testing.expect(system.switcher.?.entries[0].program.background);
}

var fuzz_canvas: kit.Canvas = .{};

const search_module = @import("search.zig");

fn typesAtEnd(field: *const kit.TextField) bool {
    return field.language() == .english and field.input.held == null and field.cursor == field.length;
}

/// What must hold after anything.
fn expectRules(system: *const System) !void {
    // The selection is on a tile of a page that exists.
    const layout = &system.home.layout;
    try std.testing.expect(system.home.place.page < layout.pageCount());
    try std.testing.expect(system.home.place.slot < layout.page(system.home.place.page).len);
    try layouts.expectWhole(layout);
    // Settings keeps its tile, where it is.
    if (layout.find("settings")) |settings| if (layout.apps[settings].kind != null) try std.testing.expect(layout.placeOf(settings) != null);
    // Values stay in range, and the panel shows six different controls.
    const values = system.values;
    try std.testing.expect(values.brightness >= kit.settings.min_brightness and values.brightness <= 100 and values.brightness % 10 == 0);
    try std.testing.expect(values.volume <= 100 and values.volume % 10 == 0);
    for (values.quick_controls[0..kit.settings.panel_rows], 0..) |control, index| {
        for (values.quick_controls[0..index]) |other| try std.testing.expect(control != other);
    }
    if (system.quick) |quick| try std.testing.expect(quick.selected < kit.settings.panel_rows);
    // The selected app of All Apps is there, and the menu is open for an app only over All Apps.
    if (system.screen == .all) _ = system.all.app(layout);
    if (system.home.listed != null) try std.testing.expect(system.screen == .all and system.home.mode != .tiles);
    if (system.switcher) |shown| {
        try std.testing.expect(shown.count == 0 or shown.selected < shown.count);
        // The strip shows the programs that are open, also after one was closed in it.
        try std.testing.expectEqual(system.open_count, shown.count);
    }
    if (system.screen == .search) {
        var buffer: [search_module.max_results]search_module.Result = undefined;
        const count = system.screen.search.matches(layout, &buffer).len;
        try std.testing.expect(system.screen.search.selected < @max(count, 1));
    }
}

/// Esc leads Home from anywhere but the lock screen: a few taps at most, as over a word in a search
/// that was opened in All Apps.
fn expectEscLeadsHome(system: *const System) !void {
    if (system.lock != null) return;
    var copy = system.*;
    copy.held = null;
    for (0..4) |_| tap(&copy, .esc);
    try std.testing.expect(copy.screen == .home and copy.quick == null and copy.switcher == null and copy.home.mode == .tiles);
}

test "random keys, holds, programs and time never break the system" {
    const theme = kit.BuiltInTheme.default.load();
    const context: kit.Context = .{ .theme = &theme, .status = .{} };
    const installed = [_]App{.{ .name = "pet", .program = "/apps/pet/app" }};
    const list = apps.bundled ++ apps.optional ++ installed;
    var prng: std.Random.DefaultPrng = .init(0x51ab);
    const random = prng.random();
    const named = std.enums.values(kit.NamedKey);
    const leaves = std.enums.values(kit.Leave);
    for (0..20) |_| {
        var system: System = .{ .home = .init(&list) };
        // The programs the kit would list, as the system was last told.
        var programs: [fuzz_programs.len]kit.OpenProgram = undefined;
        var program_count: usize = 0;
        for (0..2000) |step| {
            const query_before = if (system.screen == .search) system.screen.search.query() else "";
            var query: [search_module.max_query]u8 = undefined;
            @memcpy(query[0..query_before.len], query_before);
            const was_search = system.screen == .search and system.switcher == null and system.lock == null and system.quick == null;
            // A plain English field types each character at the end of its text.
            const types_at_end = was_search and typesAtEnd(&system.screen.search.field);
            var event: ?kit.KeyEvent = null;
            switch (random.uintLessThan(u8, 12)) {
                0...5 => {
                    // Backspace often, to close apps in the switcher.
                    const key: @FieldType(kit.KeyEvent, "key") = if (random.uintLessThan(u8, 8) == 0)
                        .{ .named = .backspace }
                    else if (random.boolean())
                        .{ .named = named[random.uintLessThan(usize, named.len)] }
                    else if (random.boolean())
                        .{ .character = "acdfxz"[random.uintLessThan(usize, 6)] }
                    else
                        .{ .character = random.intRangeAtMost(u8, 32, 126) };
                    event = .{ .key = key, .down = random.uintLessThan(u8, 4) != 0, .ctrl = random.uintLessThan(u8, 8) == 0, .function = random.uintLessThan(u8, 10) == 0 };
                    const action = system.handleKey(event.?);
                    // As the kit does: end the program, then say which are open.
                    if (action == .end) for (programs[0..program_count], 0..) |program, index| {
                        if (program.id != action.end.program) continue;
                        std.mem.copyForwards(kit.OpenProgram, programs[index .. program_count - 1], programs[index + 1 .. program_count]);
                        program_count -= 1;
                        system.left(.quit, action.end.program, programs[0..program_count]);
                        for (system.open[0..system.open_count]) |entry| try std.testing.expect(entry.id != action.end.program);
                        break;
                    };
                },
                6...8 => system.tick(random.uintLessThan(u32, 700)),
                9 => {
                    program_count = random.uintAtMost(usize, fuzz_programs.len);
                    @memcpy(programs[0..program_count], fuzz_programs[0..program_count]);
                    system.left(leaves[random.uintLessThan(usize, leaves.len)], random.intRangeAtMost(u32, 1, 6), programs[0..program_count]);
                },
                10 => system.statusChanged(.{ .date = .fromDays(random.uintLessThan(u16, 30_000)) }),
                else => _ = system.start(),
            }
            try expectRules(&system);
            // Moving in search keeps the query, and digits type into it.
            if (event) |key| if (was_search and system.screen == .search and key.down and !key.ctrl and !key.alt) {
                const now = system.screen.search.query();
                switch (key.key) {
                    .named => |name| if (name == .up or name == .down or name == .pgup or name == .pgdn) try std.testing.expectEqualStrings(query[0..query_before.len], now),
                    .character => |character| if (types_at_end and query_before.len < search_module.max_query) try std.testing.expectEqual(character, now[now.len - 1]),
                }
            };
            if (step % 50 == 0) {
                system.render(&fuzz_canvas, context);
                try expectEscLeadsHome(&system);
            }
        }
    }
}

/// The status of the device on a day.
fn onDay(text: []const u8) !kit.widgets.DeviceStatus {
    return .{ .date = try .parse(text) };
}

test "the seasonal apps come and go on the last page with the date, also while the system runs" {
    const list = apps.bundled ++ apps.optional;
    var system: System = .{ .home = .init(&list) };
    const pages = system.home.layout.count;
    // Before the device knows the date there is no season.
    system.statusChanged(.{});
    try std.testing.expectEqual(pages + 1, system.home.layout.pageCount());
    try std.testing.expect(system.home.select("catalogue") and !system.home.select("firework"));
    system.statusChanged(try onDay("2026-12-31"));
    try std.testing.expect(system.home.select("firework"));
    try std.testing.expectEqual(pages, system.home.place.page);
    // At midnight between two seasons the firework stays selected, though its tile moves.
    system.statusChanged(try onDay("2027-01-06"));
    try std.testing.expectEqualStrings("firework", system.home.app().name);
    try std.testing.expectEqual(1, system.home.place.slot);
    // With the last day its tile goes, and the catalogue beside it is selected.
    system.statusChanged(try onDay("2027-01-21"));
    try expectRules(&system);
    try std.testing.expectEqualStrings("catalogue", system.home.app().name);
    try std.testing.expectEqual(pages, system.home.place.page);
    // All Apps and Search have it all year.
    try std.testing.expectEqualStrings("firework", system.home.find("firework").?.name);
    system.season_date = try .parse("2026-12-12");
    system.statusChanged(try onDay("2027-07-01"));
    try std.testing.expect(system.home.select("christmas-tree") and !system.home.select("firework"));
}

test "a menu that is open when the season ends keeps its tile until it closes" {
    const list = apps.bundled ++ apps.optional;
    var system: System = .{ .home = .init(&list) };
    system.statusChanged(try onDay("2027-01-05"));
    try std.testing.expect(system.home.select("christmas-tree"));
    tap(&system, .tab);
    system.statusChanged(try onDay("2027-01-06"));
    try std.testing.expectEqualStrings("christmas-tree", system.home.app().name);
    // The kit told the new day once.
    tap(&system, .esc);
    try std.testing.expect(!system.home.select("christmas-tree"));
    try expectRules(&system);
    // The same when a tile is dropped or put back, and when the device forgets the day.
    for ([_]kit.NamedKey{ .enter, .esc }) |key| {
        system.statusChanged(try onDay("2027-01-05"));
        system.home.goToStart();
        tap(&system, .tab);
        tap(&system, .enter);
        try std.testing.expect(system.home.mode == .moving);
        system.statusChanged(.{});
        try std.testing.expectEqual(try kit.Date.parse("2027-01-05"), system.home.layout.today.?);
        tap(&system, key);
        try std.testing.expect(system.home.mode == .tiles);
        try std.testing.expect(!system.home.select("christmas-tree") and !system.home.select("firework"));
        try expectRules(&system);
    }
}

/// Opens the menu of the selected tile and gives it keys.
fn inMenu(system: *System, letters: []const u8) void {
    tap(system, .tab);
    typeAll(system, letters);
    tap(system, .enter);
}

test "the keys of Home's menu are its own, and a held Tab or Esc works there too" {
    var system: System = .{};
    inMenu(&system, ""); // Move
    // Space, D and the numbers open nothing while a tile moves.
    tap(&system, .space);
    typeAll(&system, "d17");
    try std.testing.expect(system.screen == .home and system.quick == null and system.home.mode == .moving);
    _ = press(&system, 'c');
    holdKey(&system, .tab);
    try std.testing.expect(system.lock != null);
    // The Tab of unlocking is still down when Enter unlocks: it opens no menu.
    send(&system, .tab, true);
    tap(&system, .enter);
    send(&system, .tab, false);
    try std.testing.expect(system.lock == null and system.home.mode == .moving);
    // Going Home puts the tile back.
    holdKey(&system, .esc);
    try std.testing.expect(system.home.mode == .tiles);
    try std.testing.expect(system.home.layout.isSame(&layouts.initial));
    // Unlocking Home itself opens no menu either.
    holdKey(&system, .tab);
    send(&system, .tab, true);
    tap(&system, .enter);
    send(&system, .tab, false);
    try std.testing.expect(system.lock == null and system.home.mode == .tiles);
}

/// Home with every app on it, as when the official ones were installed after Qubix.
fn homeWithAll(list: []const App) Home {
    return .{ .layout = layouts.Layout.arrange(list, "before\n").layout };
}

/// Two official apps, the second for Terminal, after the built-in ones. The first has the name of
/// an app of the tour.
const with_official = tour_apps ++ [_]App{
    .{ .name = "terminal", .program = "/bin/qubix-terminal", .background = true },
    .{ .id = "official:camera", .name = "camera", .program = "/opt/camera", .arguments = &.{"--night"}, .folder = "/opt", .foreign = true },
    .{ .id = "official:log", .name = "Log", .program = "/bin/qubix-terminal", .argument = "cd '/opt' && exec 'log'", .background = true },
};

test "an official app opens with its arguments, and comes back from the lock screen and the switcher" {
    var system: System = .{ .home = homeWithAll(&with_official) };
    try std.testing.expect(system.home.select("official:camera"));
    const opened = system.handleKey(.{ .key = .{ .named = .enter }, .down = true }).open;
    try std.testing.expectEqualStrings("/opt/camera", opened.path);
    try std.testing.expectEqualStrings("official:camera", opened.name.?);
    const paused = [_]kit.OpenProgram{
        .{ .id = 1, .path = "/bin/qubix-terminal", .argument = null, .preview = null, .memory_kib = null, .background = true },
        .{ .id = 2, .path = "/opt/camera", .argument = null, .preview = null, .memory_kib = null, .name = "official:camera", .foreign = true },
        .{ .id = 3, .path = "/bin/qubix-terminal", .argument = "cd '/opt' && exec 'log'", .preview = null, .memory_kib = null, .background = true, .name = "official:log" },
    };
    leavesFront(&system, .lock, 2, &paused);
    send(&system, .tab, false);
    tap(&system, .tab);
    const unlocked = system.handleKey(.{ .key = .{ .named = .enter }, .down = true }).open;
    try std.testing.expect(unlocked.foreign);
    try std.testing.expectEqualStrings("official:camera", unlocked.name.?);
    try std.testing.expectEqualStrings("--night", unlocked.arguments[0]);
    try std.testing.expectEqualStrings("official:camera", system.front.?);

    leavesFront(&system, .switcher, 2, &paused);
    const shown = &system.switcher.?;
    try std.testing.expectEqualStrings("terminal", shown.entries[0].app.name);
    try std.testing.expectEqualStrings("Log", shown.entries[2].app.name);
    try std.testing.expectEqualStrings("", shown.entries[2].task);
    _ = press(&system, 'c');
    const log = system.handleKey(.{ .key = .{ .named = .enter }, .down = true }).open;
    try std.testing.expectEqualStrings("official:log", log.name.?);
    try std.testing.expectEqualStrings("cd '/opt' && exec 'log'", log.argument.?);
    try std.testing.expect(log.background and !log.foreign);

    // Held Esc has ended it, and one that was removed meanwhile still has a name.
    leavesFront(&system, .home, 2, paused[0..1]);
    try std.testing.expectEqual(1, system.open_count);
    try std.testing.expect(system.screen == .home);
    try std.testing.expectEqualStrings("gone", appOf(system.home.layout.apps, "/opt/gone", "official:gone").name);
}

test "an official app with the name of an example's app doesn't do the example" {
    var system: System = undefined;
    _ = inExample(&system, 14);
    system.home = homeWithAll(&with_official);
    try std.testing.expectEqual(null, system.openByName("official:camera").open.example);
    leavesFront(&system, .quit, 1, &.{});
    try std.testing.expect(!system.walkthrough.?.takesKeys());
    try std.testing.expectEqualStrings("camera-zoom", system.openByName("camera").open.example.?);
}

test "Home says for a moment why an app failed, and any key takes the message away" {
    var system: System = .{ .home = homeWithAll(&with_official) };
    _ = system.openByName("official:camera");
    system.failed(.{ .exit = 1 });
    leavesFront(&system, .quit, 1, &.{});
    try std.testing.expectEqualStrings("camera ended with exit 1.", system.message.?.text());
    try std.testing.expect(showsNotice(&system));
    system.tick(message_ms - 1);
    try std.testing.expectEqual(1, system.tickInterval().?);
    system.tick(1);
    try std.testing.expect(system.message == null and !showsNotice(&system) and system.tickInterval() == null);

    _ = system.openByName("official:camera");
    system.failed(.start);
    leavesFront(&system, .quit, 1, &.{});
    try std.testing.expectEqualStrings("camera can't start.", system.message.?.text());
    const before = system.home.place;
    tap(&system, .left);
    try std.testing.expect(system.message == null and !std.meta.eql(before, system.home.place));
    try std.testing.expectEqualStrings("nnnnnnnnnnnnn~ ended with signal 11.", Message.of(&@as([64]u8, @splat('n')), .{ .signal = 11 }).text());
}

test "a hidden app opens from search and by its favourite key, and tab in search shows it again" {
    var system: System = .{};
    tap(&system, .space);
    typeAll(&system, "files");
    tap(&system, .tab); // it is on Home: nothing
    try std.testing.expect(system.home.layout.isSame(&layouts.initial));
    holdKey(&system, .esc);
    _ = press(&system, 'c');
    inMenu(&system, "xx");
    try std.testing.expect(system.home.find("files") != null and !system.home.select("files"));
    _ = press(&system, '0');
    try std.testing.expectEqualStrings("files", system.screen.app.name);
    tap(&system, .esc);
    tap(&system, .space);
    typeAll(&system, "files");
    try std.testing.expect(system.screen.search.pick(&system.home.layout).? == .hidden);
    holdKey(&system, .tab); // locks, as everywhere
    tap(&system, .tab);
    tap(&system, .enter);
    tap(&system, .tab);
    try std.testing.expect(system.screen.search.pick(&system.home.layout).? == .app);
    try std.testing.expectEqualStrings("files", system.screen.search.query());
    try std.testing.expect(system.home.select("files"));
}

test "a long name scrolls only while Home is in front" {
    const list = [_]App{ .{ .name = "christmas-tree" }, .{ .name = "short", .program = "/bin/short" } };
    var system: System = .{ .home = .init(&list) };
    try std.testing.expect(system.tickInterval() != null);
    system.tick(1500);
    try std.testing.expectEqual(1500, system.home.marquee.elapsed_ms);
    // Quick Controls, Search and the switcher cover it.
    _ = press(&system, 'd');
    try std.testing.expectEqual(null, system.tickInterval());
    tap(&system, .esc);
    tap(&system, .space);
    try std.testing.expectEqual(null, system.tickInterval());
    tap(&system, .esc);
    _ = system.handleKey(.{ .key = .{ .named = .tab }, .down = true, .function = true });
    try std.testing.expectEqual(null, system.tickInterval());
    tap(&system, .esc);
    try std.testing.expect(system.tickInterval() != null);
    // So does an app, and the lock screen, which goes dark.
    system.front = "short";
    try std.testing.expectEqual(null, system.tickInterval());
    system.front = null;
    holdKey(&system, .tab);
    system.tick(10 * 60 * 1000);
    try std.testing.expectEqual(null, system.tickInterval());
    tap(&system, .tab);
    tap(&system, .tab);
    tap(&system, .enter);
    _ = press(&system, 'c');
    try std.testing.expectEqual(null, system.tickInterval());
}

/// Lets the time pass until the device has what was asked for.
fn waitForLevels(system: *System) !void {
    for (0..2000) |_| {
        system.tick(system.tickInterval() orelse return);
        std.testing.io.sleep(.fromMilliseconds(2), .awake) catch {};
    }
    return error.StillBusy;
}

var reloaded: []const App = &.{};

fn reloadSample() []const App {
    return reloaded;
}

test "the order and the hidden apps are kept in home.conf, and a new app comes last" {
    const io = std.testing.io;
    var directory = std.testing.tmpDir(.{});
    defer directory.cleanup();
    var buffer: [1024]u8 = undefined;
    const length = try directory.dir.realPathFile(io, ".", &buffer);
    var path_buffer: [1100]u8 = undefined;
    const path = layouts.pathBeside(try std.fmt.bufPrint(buffer[length..], "{s}/settings.conf", .{buffer[0..length]}), &path_buffer).?;
    const saved: Saved = .{ .io = io, .path = path };

    var system: System = .{ .reload_apps = reloadSample };
    system.loadOrder(&apps.bundled, saved);
    // The first start says at once that no official app was there.
    var text: [layouts.max_text]u8 = undefined;
    try std.testing.expect(std.mem.endsWith(u8, try directory.dir.readFile(io, "home.conf", &text), "\nbefore\n"));
    // Move settings one to the right, then hide gps.
    inMenu(&system, "");
    _ = press(&system, 'c');
    tap(&system, .enter);
    _ = system.home.select("gps");
    inMenu(&system, "xx");
    try std.testing.expect(std.mem.indexOf(u8, try directory.dir.readFile(io, "home.conf", &text), "page files, settings, terminal, network, ssh, tailscale\npage keyboard, messages,") != null);
    try std.testing.expect(std.mem.endsWith(u8, try directory.dir.readFile(io, "home.conf", &text), "\nhidden gps\nbefore\n"));

    // An app quits, and the Store has installed two apps, one after the other.
    var environment: kit.Environment = .init();
    const first = apps.bundled ++ [_]App{.{ .name = "zebra" }};
    const second = apps.bundled ++ [_]App{ .{ .name = "alpha" }, .{ .name = "zebra" } };
    for ([_][]const App{ &first, &second }) |list| {
        reloaded = list;
        system.resumed(&environment);
    }
    var again: System = .{};
    again.loadOrder(&second, saved);
    try std.testing.expect(again.home.layout.isSame(&system.home.layout));
    try std.testing.expectEqualStrings("files", again.home.app().name);
    try std.testing.expectEqualStrings("zebra", again.home.layout.at(.{ .page = 6 }).name);
    try std.testing.expectEqualStrings("alpha", again.home.layout.at(.{ .page = 6, .slot = 1 }).name);
}

test "an order that can't be read stays in its file, and Home says that it saves none" {
    if (builtin.os.tag == .windows) return error.SkipZigTest;
    const io = std.testing.io;
    var directory = std.testing.tmpDir(.{});
    defer directory.cleanup();
    var buffer: [1024]u8 = undefined;
    const length = try directory.dir.realPathFile(io, ".", &buffer);
    var path_buffer: [1100]u8 = undefined;
    const saved: Saved = .{ .io = io, .path = try std.fmt.bufPrint(&path_buffer, "{s}/home.conf", .{buffer[0..length]}) };
    const order = "page files, settings\nhidden gps\nbefore\n";
    var text: [2 * layouts.max_text]u8 = undefined;
    // One that nobody may read, and one of which Home would only get the start.
    const long = order ++ "#" ++ @as([layouts.max_text]u8, @splat('x')) ++ "\n";
    for ([_][]const u8{ order, long }, [_]bool{ true, false }) |kept, is_forbidden| {
        try directory.dir.writeFile(io, .{ .sub_path = "home.conf", .data = kept });
        if (is_forbidden) {
            try directory.dir.setFilePermissions(io, "home.conf", .fromMode(0), .{});
            // Nothing stops root.
            if (directory.dir.readFile(io, "home.conf", &text)) |_| {
                try directory.dir.setFilePermissions(io, "home.conf", .fromMode(0o600), .{});
                continue;
            } else |_| {}
        }
        reloaded = &apps.bundled;
        var system: System = .{ .reload_apps = reloadSample };
        system.loadOrder(&apps.bundled, saved);
        try std.testing.expectEqualStrings("The order of Home can't be read.", system.message.?.text());
        // It can be changed all the same, until Qubix OS ends.
        try std.testing.expect(system.home.select("gps"));
        inMenu(&system, "xx");
        try std.testing.expect(!system.home.select("gps"));
        try std.testing.expectEqualStrings("The order of Home isn't saved.", system.message.?.text());
        // Nor does a new app write the file, also when it can be read again.
        if (is_forbidden) try directory.dir.setFilePermissions(io, "home.conf", .fromMode(0o600), .{});
        const more = apps.bundled ++ [_]App{.{ .name = "zebra" }};
        reloaded = &more;
        var environment: kit.Environment = .init();
        system.resumed(&environment);
        try std.testing.expect(system.home.select("zebra") and !system.home.select("gps"));
        try std.testing.expectEqualStrings(kept, try directory.dir.readFile(io, "home.conf", &text));
        // The next start has the order of the file.
        if (!is_forbidden) continue;
        var again: System = .{};
        again.loadOrder(&apps.bundled, saved);
        try std.testing.expect(again.message == null);
        try std.testing.expectEqualStrings("files", again.home.app().name);
    }
}

test "an order that couldn't be saved is saved with the next change" {
    if (builtin.os.tag == .windows) return error.SkipZigTest;
    const io = std.testing.io;
    var directory = std.testing.tmpDir(.{});
    defer directory.cleanup();
    var buffer: [1024]u8 = undefined;
    const length = try directory.dir.realPathFile(io, ".", &buffer);
    var path_buffer: [1100]u8 = undefined;
    const saved: Saved = .{ .io = io, .path = try std.fmt.bufPrint(&path_buffer, "{s}/qubix/home.conf", .{buffer[0..length]}) };
    var system: System = .{};
    system.loadOrder(&apps.bundled, saved);
    try std.testing.expect(system.message == null);
    // A folder that takes no file, and one whose file can't be read any more.
    for ([_][]const u8{ "qubix", "qubix/home.conf" }, [_]std.posix.mode_t{ 0o500, 0 }, [_]std.posix.mode_t{ 0o700, 0o600 }, [_][]const u8{ "gps", "nfc" }) |path, closed, open, key| {
        try directory.dir.setFilePermissions(io, path, .fromMode(closed), .{});
        try std.testing.expect(system.home.select(key));
        inMenu(&system, "xx");
        // Nothing stops root.
        const has_failed = system.message != null and std.mem.eql(u8, system.message.?.text(), "The order of Home isn't saved.");
        try directory.dir.setFilePermissions(io, path, .fromMode(open), .{});
        if (!has_failed) return error.SkipZigTest;
    }
    try std.testing.expect(system.home.select("music"));
    inMenu(&system, "xx");
    var again: System = .{};
    again.loadOrder(&apps.bundled, saved);
    for ([_][]const u8{ "gps", "nfc", "music" }) |key| try std.testing.expect(!again.home.select(key));
}

test "Quick Controls and the orange keys act on the device, whose own levels show" {
    if (builtin.os.tag == .windows) return error.SkipZigTest;
    const io = std.testing.io;
    var directory = std.testing.tmpDir(.{});
    defer directory.cleanup();
    var buffer: [1024]u8 = undefined;
    const folder = buffer[0..try directory.dir.realPathFile(io, ".", &buffer)];
    var paths: [2][1100]u8 = undefined;
    const path = try std.fmt.bufPrint(&paths[0], "{s}/settings.conf", .{folder});
    // A folder in place of the backlight and a script in place of wpctl.
    try directory.dir.writeFile(io, .{ .sub_path = "max_brightness", .data = "100\n" });
    try directory.dir.writeFile(io, .{ .sub_path = "brightness", .data = "42\n" });
    try directory.dir.writeFile(io, .{ .sub_path = "wpctl", .data = "#!/bin/sh\necho \"$1 $3\" >> \"$(dirname \"$0\")/asked\"\necho 'Volume: 0.20'\n", .flags = .{ .permissions = .executable_file } });
    var controls: kit.DeviceControls = .{ .io = io, .backlight = folder, .wpctl = try std.fmt.bufPrint(&paths[1], "{s}/wpctl", .{folder}), .settings_path = path };
    var system: System = .{ .saved = .{ .io = io, .path = path }, .controls = &controls };

    // What the device has shows, also after an app, and nothing is written.
    var environment: kit.Environment = .init();
    system.resumed(&environment);
    try std.testing.expectEqual(40, system.values.brightness);
    try waitForLevels(&system);
    try std.testing.expectEqual(20, system.values.volume);
    try std.testing.expectError(error.FileNotFound, directory.dir.access(io, "settings.conf", .{}));

    // Brightness is the fifth row, volume the sixth, and Wi-Fi the first.
    _ = press(&system, 'd');
    for ("xxxxcxc") |key| _ = press(&system, key);
    try waitForLevels(&system);
    var text: [256]u8 = undefined;
    try std.testing.expectEqualStrings("50\n", try directory.dir.readFile(io, "brightness", &text));
    try std.testing.expectEqualStrings("get-volume \nset-volume 30%\n", try directory.dir.readFile(io, "asked", &text));
    for ("fffffz") |key| _ = press(&system, key);
    try std.testing.expectEqual(null, system.tickInterval());
    // An orange key shows in the open panel.
    system.levelChanged(controls.handleKey(.{ .key = .{ .named = .louder }, .down = true }).?);
    try std.testing.expectEqual(40, system.values.volume);
    try waitForLevels(&system);
    const saved = kit.settings.load(io, path);
    try std.testing.expect(saved.volume == 40 and saved.brightness == 50 and !saved.wifi);
}

/// Waits for what the screen says about a change that is on its way.
fn expectAnswer(system: *System, text: []const u8) !void {
    for (0..2000) |_| {
        if (system.message) |*message| return std.testing.expectEqualStrings(text, message.text());
        system.tick(0);
        std.testing.io.sleep(.fromMilliseconds(2), .awake) catch {};
    }
    return error.NoMessage;
}

test "Quick Controls say when a change failed or isn't saved, and show what the device has" {
    if (builtin.os.tag == .windows) return error.SkipZigTest;
    const io = std.testing.io;
    var directory = std.testing.tmpDir(.{});
    defer directory.cleanup();
    var buffer: [1024]u8 = undefined;
    const folder = buffer[0..try directory.dir.realPathFile(io, ".", &buffer)];
    var paths: [3][1100]u8 = undefined;
    const path = try std.fmt.bufPrint(&paths[0], "{s}/settings.conf", .{folder});
    // Programs that refuse every change, and a wpctl that still says what the volume is.
    try directory.dir.createDirPath(io, "radio");
    for ([_][]const u8{ "radio/type", "radio/soft" }, [_][]const u8{ "wlan\n", "0\n" }) |name, data| try directory.dir.writeFile(io, .{ .sub_path = name, .data = data });
    const executable: std.Io.Dir.CreateFileOptions = .{ .permissions = .executable_file };
    try directory.dir.writeFile(io, .{ .sub_path = "nmcli", .data = "#!/bin/sh\nexit 4\n", .flags = executable });
    try directory.dir.writeFile(io, .{ .sub_path = "wpctl", .data = "#!/bin/sh\n[ -e \"$(dirname \"$0\")/gone\" ] && exit 1\n[ $1 = get-volume ] && echo 'Volume: 0.20'\n", .flags = executable });
    var controls: kit.DeviceControls = .{
        .io = io,
        .wpctl = try std.fmt.bufPrint(&paths[1], "{s}/wpctl", .{folder}),
        .settings_path = path,
        .switches = .{ .io = io, .radios = folder, .ports = folder, .nmcli = try std.fmt.bufPrint(&paths[2], "{s}/nmcli", .{folder}) },
    };
    var system: System = .{ .saved = .{ .io = io, .path = path }, .controls = &controls };
    system.values.quick_controls = .{ .wifi, .volume, .ext_power, .brightness, .mute, .bluetooth, .airplane, .grove_power };
    controls.levels = .of(&system.values);
    _ = press(&system, 'd');

    // Wi-Fi is on, and stays on.
    _ = press(&system, 'z');
    try expectAnswer(&system, "Wi-Fi couldn't be switched.");
    try std.testing.expect(system.values.wifi and kit.settings.load(io, path).wifi);
    // Any key takes the message away.
    _ = press(&system, 'x');
    try std.testing.expectEqual(null, system.message);
    // The device still has a volume of 20%, whatever was asked for.
    _ = press(&system, 'c');
    try expectAnswer(&system, "Volume couldn't be changed.");
    try std.testing.expectEqual(20, system.values.volume);
    try std.testing.expectEqual(20, kit.settings.load(io, path).volume);
    // Without any answer the volume is what it was.
    try directory.dir.writeFile(io, .{ .sub_path = "gone", .data = "" });
    _ = press(&system, 'c');
    try expectAnswer(&system, "Volume couldn't be changed.");
    try std.testing.expectEqual(20, system.values.volume);
    // There is no such port.
    _ = press(&system, 'x');
    _ = press(&system, 'c');
    try std.testing.expectEqualStrings("EXT Power couldn't be changed.", system.message.?.text());
    try std.testing.expect(!system.values.ext_power);

    // A folder in place of the file: the change works, and isn't kept.
    controls = .{ .io = io };
    system = .{ .saved = .{ .io = io, .path = folder }, .controls = &controls };
    _ = press(&system, 'd');
    _ = press(&system, 'z');
    try std.testing.expectEqualStrings("The change isn't saved.", system.message.?.text());
    try std.testing.expect(!system.values.wifi);
}

test "a theme changed in Settings applies when the app quits" {
    const io = std.testing.io;
    var directory = std.testing.tmpDir(.{});
    defer directory.cleanup();
    var buffer: [1024]u8 = undefined;
    const length = try directory.dir.realPathFile(io, ".", &buffer);
    var path_buffer: [1100]u8 = undefined;
    const path = try std.fmt.bufPrint(&path_buffer, "{s}/settings.conf", .{buffer[0..length]});

    var system: System = .{ .saved = .{ .io = io, .path = path } };
    var environment: kit.Environment = .init();
    system.resumed(&environment);
    try std.testing.expectEqual(kit.BuiltInTheme.default, environment.theme_name);
    try kit.settings.save(io, path, &.{ .theme = .orange });
    system.resumed(&environment);
    try std.testing.expectEqual(kit.BuiltInTheme.orange, environment.theme_name);
    // The emulator chooses another theme; an app that changed nothing leaves it.
    environment.apply(.{ .theme = .default });
    system.resumed(&environment);
    try std.testing.expectEqual(kit.BuiltInTheme.default, environment.theme_name);
}

test "settings that can't be read stay as they are on the screen, and in their file" {
    if (builtin.os.tag == .windows) return error.SkipZigTest;
    const io = std.testing.io;
    var directory = std.testing.tmpDir(.{});
    defer directory.cleanup();
    var buffer: [1024]u8 = undefined;
    const length = try directory.dir.realPathFile(io, ".", &buffer);
    var path_buffer: [1100]u8 = undefined;
    const path = try std.fmt.bufPrint(&path_buffer, "{s}/settings.conf", .{buffer[0..length]});
    try kit.settings.save(io, path, &.{ .theme = .orange, .brightness = 40 });
    var system: System = .{ .saved = .{ .io = io, .path = path } };
    var environment: kit.Environment = .init();
    system.resumed(&environment);
    try directory.dir.setFilePermissions(io, "settings.conf", .fromMode(0), .{});
    // Nothing stops root.
    if (directory.dir.access(io, "settings.conf", .{ .read = true })) |_| return error.SkipZigTest else |_| {}
    system.resumed(&environment);
    try std.testing.expect(system.values.theme == .orange and environment.theme_name == .orange);
    // A start finds nothing but the values that a new device has. They never take the place of the file.
    system = .{ .saved = .{ .io = io, .path = path } };
    system.loadValues();
    system.values.volume = 30;
    system.saveValues();
    try std.testing.expectEqualStrings("The change isn't saved.", system.message.?.text());
    // Once it can be read again, the changes go into it, and nothing else.
    try directory.dir.setFilePermissions(io, "settings.conf", .fromMode(0o600), .{});
    system.saveValues();
    try std.testing.expectEqual(kit.settings.Values{ .theme = .orange, .brightness = 40, .volume = 30 }, kit.settings.load(io, path));
    try std.testing.expectEqual(40, system.values.brightness);
    // The other theme shows with the next app that ends.
    environment.apply(.{ .theme = .default });
    system.resumed(&environment);
    try std.testing.expectEqual(kit.BuiltInTheme.orange, environment.theme_name);
}

/// A tap of Esc or Tab, short enough not to count as held.
fn tapShort(system: *System, named: kit.NamedKey) void {
    send(system, named, true);
    system.tick(tap_ms / 2);
    send(system, named, false);
}

fn holdKey(system: *System, named: kit.NamedKey) void {
    send(system, named, true);
    system.tick(hold_ms);
    sendRepeat(system, named);
    send(system, named, false);
}

test "Home keeps the user and the device in its title after a held Esc and after the lock" {
    var system: System = .{ .home = tour_home };
    system.home.prompt = "ada@cardputer:~$";
    _ = press(&system, 'c');
    holdKey(&system, .esc);
    try std.testing.expectEqualStrings("ada@cardputer:~$", system.home.prompt);
    holdKey(&system, .tab);
    tapShort(&system, .tab);
    tapShort(&system, .enter);
    try std.testing.expectEqualStrings("ada@cardputer:~$", system.home.prompt);
}

fn typeAll(system: *System, text: []const u8) void {
    for (text) |character| _ = press(system, character);
}

test "first launch: the greeting, the five lessons with held keys kept inside, then the offer" {
    var system: System = .{ .walkthrough = Walkthrough.atLaunch(.{}, false, .{}) };
    typeAll(&system, "hi");
    tap(&system, .enter);
    typeAll(&system, "abc");
    tap(&system, .enter);
    typeAll(&system, "A");
    tap(&system, .enter);
    // Each symbol carries Sym, which does the Sym step before it.
    for ("!@#") |character| _ = system.handleKey(.{ .key = .{ .character = character }, .down = true, .sym = true });
    tap(&system, .enter);
    for ([_]kit.NamedKey{ .up, .down, .quieter, .louder }) |key| tap(&system, key);
    tap(&system, .enter);
    // Esc and Tab, tapped and held: practice keeps them, so nothing goes Home or locks.
    tapShort(&system, .esc);
    holdKey(&system, .esc);
    tapShort(&system, .tab);
    holdKey(&system, .tab);
    try std.testing.expect(system.lock == null);
    try std.testing.expect(system.walkthrough.?.stage.lessons.practice.isReady());
    tap(&system, .enter);
    try std.testing.expect(system.walkthrough.?.stage == .offer);
    try std.testing.expect(system.walkthrough.?.state.greeted);
    // The offer sits over Home and takes the keys: c moves nothing.
    _ = press(&system, 'c');
    try std.testing.expectEqual(0, system.home.place.slot);
    tapShort(&system, .esc);
    try std.testing.expect(system.walkthrough == null and system.screen == .home);
    _ = press(&system, 'c');
    try std.testing.expectEqual(1, system.home.place.slot);
}

/// Enter on the guide after an example, then Enter on what the next one is about.
fn goOn(system: *System) void {
    tap(system, .enter);
    system.tick(tours.settle_ms);
    tap(system, .enter);
}

test "the tour's examples run on the real Home, lock screen and Search" {
    var system: System = .{ .walkthrough = Walkthrough.atLaunch(.{ .greeted = true }, false, .{}) };
    tap(&system, .enter);
    _ = press(&system, '0');
    // What the first example is about, then Enter.
    try std.testing.expect(system.walkthrough.?.tour.screen == .intro);
    tap(&system, .enter);
    // Turn the page: three times C on Home opens the guide, which ignores a quick Enter.
    for (0..2) |_| _ = press(&system, 'c');
    try std.testing.expect(!system.walkthrough.?.takesKeys());
    _ = press(&system, 'c');
    try std.testing.expect(system.walkthrough.?.takesKeys());
    tap(&system, .enter);
    try std.testing.expect(system.walkthrough.?.tour.screen == .card);
    // Esc resumes on page two, and the example doesn't interrupt again.
    tapShort(&system, .esc);
    try std.testing.expectEqual(1, system.home.place.page);
    _ = press(&system, 'z');
    _ = press(&system, 'c');
    try std.testing.expect(!system.walkthrough.?.takesKeys());
    // Esc on Home: the guide again, then Enter for the next example, which starts on page one.
    send(&system, .esc, true);
    send(&system, .esc, false);
    system.tick(tours.settle_ms);
    goOn(&system);
    try std.testing.expectEqual(0, system.home.place.page);
    // Lock and unlock.
    send(&system, .tab, true);
    system.tick(hold_ms);
    send(&system, .tab, false);
    try std.testing.expect(system.lock != null);
    tap(&system, .tab);
    tap(&system, .enter);
    try std.testing.expect(system.walkthrough.?.tour.screen == .card);
    system.tick(tours.settle_ms);
    goOn(&system);
    // Quick Controls: D, then Settings from Search. It shows a placeholder here, and the
    // settings file says that EXT power took row 3 when it quits.
    _ = press(&system, 'd');
    tap(&system, .esc);
    tap(&system, .space);
    typeAll(&system, "quick");
    tap(&system, .enter);
    try std.testing.expectEqualStrings("settings", system.screen.app.name);
    system.values.quick_controls[2] = .ext_power;
    system.values.quick_controls[6] = .airplane;
    tap(&system, .esc);
    try std.testing.expect(system.walkthrough.?.tour.screen == .card);
    try std.testing.expect(system.walkthrough.?.tour.complete);
    system.tick(tours.settle_ms);
    // Z puts the order back as it was.
    try std.testing.expectEqual(.ext_power, system.values.quick_controls[2]);
    _ = press(&system, 'z');
    try std.testing.expectEqual(.airplane, system.values.quick_controls[2]);
    // Settings starts in its app. Esc at its top without 5 min: the guide, paused.
    goOn(&system);
    try std.testing.expectEqualStrings("settings", system.screen.app.name);
    tap(&system, .esc);
    try std.testing.expect(system.walkthrough.?.tour.screen == .card);
    try std.testing.expect(!system.walkthrough.?.tour.complete);
    system.tick(tours.settle_ms);
    goOn(&system);
    // Find SSH.
    tap(&system, .space);
    typeAll(&system, "ssh");
    try std.testing.expect(system.walkthrough.?.tour.screen == .card);
    try std.testing.expectEqual(4, @popCount(system.walkthrough.?.tour.seen));
}

/// The apps of the tour's tests, as programs, so that they open as on the device.
const tour_apps = [_]App{
    .{ .icon = .settings, .name = "settings", .program = "/bin/qubix-settings" },
    .{ .icon = .gps, .name = "gps", .program = "/bin/qubix-gps", .background = true },
    .{ .icon = .editor, .name = "editor", .program = "/bin/qubix-editor" },
    .{ .icon = .camera, .name = "camera", .program = "/bin/qubix-camera" },
    .{ .icon = .trace, .name = "trace", .program = "/bin/qubix-trace" },
    .{ .icon = .bank_shot, .name = "bank-shot", .program = "/bin/qubix-bank-shot" },
    .{ .icon = .key_lab, .name = "key-lab", .program = "/bin/qubix-key-lab" },
};
const tour_home: Home = .init(&tour_apps);

/// The system in the middle of the tour, with an example begun: what the kit runs first.
fn inExample(system: *System, stop: usize) kit.Action {
    system.* = .{ .home = tour_home };
    return system.beginExample(stop);
}

/// A program leaves the front, as the kit says, and the system is in front again.
fn leavesFront(system: *System, leave: kit.Leave, id: u32, programs: []const kit.OpenProgram) void {
    var environment: kit.Environment = .init();
    system.left(leave, id, programs);
    system.resumed(&environment);
}

test "an example that starts in an app opens it, and Esc at its top brings the guide back as tried" {
    var system: System = undefined;
    try std.testing.expectEqualStrings("/bin/qubix-camera", inExample(&system, 14).open.path);
    const camera = [_]kit.OpenProgram{.{ .id = 1, .path = "/bin/qubix-camera", .argument = null, .preview = null, .memory_kib = null }};
    // Held Esc keeps it open behind Home: no guide yet, and Enter opens it again.
    leavesFront(&system, .home, 1, &camera);
    try std.testing.expect(!system.walkthrough.?.takesKeys());
    try std.testing.expectEqualStrings("/bin/qubix-camera", system.handleKey(.{ .key = .{ .named = .enter }, .down = true }).open.path);
    leavesFront(&system, .quit, 1, &.{});
    try std.testing.expectEqual(.card, system.walkthrough.?.tour.screen);
    try std.testing.expectEqual(tours.Result.tried, system.walkthrough.?.tour.result);
}

test "an app opened for an example gets its name, and its report makes the example done" {
    var system: System = undefined;
    const opened = inExample(&system, 14).open;
    try std.testing.expectEqualStrings("camera-zoom", opened.example.?);
    // Held out of the front, then opened from its tile: the same example.
    leavesFront(&system, .home, 1, &.{.{ .id = 1, .path = "/bin/qubix-camera", .argument = null, .preview = null, .memory_kib = null }});
    try std.testing.expectEqualStrings("camera-zoom", system.handleKey(.{ .key = .{ .named = .enter }, .down = true }).open.example.?);
    // Other apps open without it.
    try std.testing.expectEqual(null, system.openByName("editor").open.example);
    leavesFront(&system, .quit, 2, &.{});
    try std.testing.expect(!system.walkthrough.?.tour.complete);
    _ = system.openByName("camera");
    system.exampleDone(1);
    leavesFront(&system, .quit, 1, &.{});
    try std.testing.expectEqual(.card, system.walkthrough.?.tour.screen);
    try std.testing.expectEqual(tours.Result.done, system.walkthrough.?.tour.result);
    // Once over, the app opens as usual.
    tap(&system, .esc);
    try std.testing.expectEqual(null, system.openByName("camera").open.example);
}

test "the apps of an example practise, and end when it is over" {
    var system: System = undefined;
    const opened = inExample(&system, 16).open;
    try std.testing.expect(opened.practice != null);
    try std.testing.expectEqual(1, opened.lesson.?);
    const gps: kit.OpenProgram = .{ .id = 1, .path = "/bin/qubix-gps", .argument = null, .preview = null, .memory_kib = null, .background = true, .practises = true };
    leavesFront(&system, .home, 1, &.{gps});
    // From its tile and from the switcher the same one comes back, and another app belongs to the
    // example too.
    const again = system.openByName("gps").open;
    try std.testing.expect(again.practice != null and again.lesson.? == 1);
    leavesFront(&system, .switcher, 1, &.{gps});
    try std.testing.expectEqualStrings("Practice", system.open[0].task);
    const resumed_gps = system.handleKey(.{ .key = .{ .named = .enter }, .down = true }).open;
    try std.testing.expect(resumed_gps.practice != null and resumed_gps.lesson.? == 1);
    leavesFront(&system, .home, 1, &.{gps});
    try std.testing.expect(system.openByName("settings").open.practice == null);
    try std.testing.expectEqual(1, system.openByName("settings").open.lesson.?);
    leavesFront(&system, .home, 2, &.{gps});
    // The guide, then what the next one is about: GPS ends.
    tapShort(&system, .esc);
    system.tick(tours.settle_ms);
    try std.testing.expect(system.handleKey(.{ .key = .{ .named = .enter }, .down = true }).end == .practice);
    leavesFront(&system, .quit, 1, &.{});
    system.tick(tours.settle_ms);
    _ = system.handleKey(.{ .key = .{ .named = .enter }, .down = true });
    try std.testing.expectEqual(2, system.currentLesson().?);
    // After the tour everything opens as usual.
    system.walkthrough = null;
    const plain = system.openByName("gps").open;
    try std.testing.expect(plain.practice == null and plain.lesson == null);
}

test "an example app that doesn't report brings the guide back as tried, as do other reports" {
    var system: System = undefined;
    _ = inExample(&system, 14);
    // A report from another program than the one that leaves counts for nothing.
    system.exampleDone(7);
    leavesFront(&system, .quit, 1, &.{});
    try std.testing.expectEqual(tours.Result.tried, system.walkthrough.?.tour.result);
    try std.testing.expectEqual(null, system.example_done_by);
}

test "the Settings example is done by the timeout that Settings saved" {
    var system: System = undefined;
    try std.testing.expectEqualStrings("/bin/qubix-settings", inExample(&system, 3).open.path);
    system.values.screen_timeout = .@"5min";
    leavesFront(&system, .quit, 1, &.{});
    try std.testing.expect(system.walkthrough.?.tour.complete);
    try std.testing.expectEqual(tours.Result.done, system.walkthrough.?.tour.result);
}

test "GPS keeps recording behind Editor, and comes back from the switcher" {
    var system: System = undefined;
    try std.testing.expectEqualStrings("/bin/qubix-gps", inExample(&system, 16).open.path);
    const gps: kit.OpenProgram = .{ .id = 1, .path = "/bin/qubix-gps", .argument = null, .preview = null, .memory_kib = null, .background = true };
    const editor: kit.OpenProgram = .{ .id = 2, .path = "/bin/qubix-editor", .argument = null, .preview = null, .memory_kib = null };
    leavesFront(&system, .home, 1, &.{gps});
    // Editor is on another page: Search finds it from here.
    tap(&system, .space);
    typeAll(&system, "editor");
    try std.testing.expectEqualStrings("/bin/qubix-editor", system.handleKey(.{ .key = .{ .named = .enter }, .down = true }).open.path);
    leavesFront(&system, .switcher, 2, &.{ gps, editor });
    _ = press(&system, 'z');
    try std.testing.expectEqualStrings("/bin/qubix-gps", system.handleKey(.{ .key = .{ .named = .enter }, .down = true }).open.path);
    try std.testing.expect(system.walkthrough.?.tour.complete);
    // The guide waits until GPS leaves the front.
    leavesFront(&system, .quit, 1, &.{editor});
    try std.testing.expectEqual(.card, system.walkthrough.?.tour.screen);
}

test "the switcher closes Settings, then resumes GPS" {
    var system: System = undefined;
    try std.testing.expect(inExample(&system, 10) == .none);
    const settings: kit.OpenProgram = .{ .id = 4, .path = "/bin/qubix-settings", .argument = null, .preview = null, .memory_kib = null };
    const gps: kit.OpenProgram = .{ .id = 6, .path = "/bin/qubix-gps", .argument = null, .preview = null, .memory_kib = null, .background = true };
    leavesFront(&system, .home, 4, &.{ settings, gps });
    _ = system.handleKey(.{ .key = .{ .named = .tab }, .down = true, .function = true });
    try std.testing.expectEqual(4, system.handleKey(.{ .key = .{ .named = .backspace }, .down = true }).end.program);
    leavesFront(&system, .quit, 4, &.{gps});
    try std.testing.expect(!system.walkthrough.?.tour.complete);
    try std.testing.expectEqualStrings("/bin/qubix-gps", system.handleKey(.{ .key = .{ .named = .enter }, .down = true }).open.path);
    try std.testing.expect(system.walkthrough.?.tour.complete);
}

test "a list example lists its apps when one quits, and opens the one chosen" {
    var system: System = undefined;
    try std.testing.expectEqualStrings("/bin/qubix-trace", inExample(&system, 23).open.path);
    leavesFront(&system, .quit, 1, &.{});
    try std.testing.expectEqual(.list, system.walkthrough.?.tour.screen);
    try std.testing.expectEqualStrings("/bin/qubix-bank-shot", system.handleKey(.{ .key = .{ .named = .enter }, .down = true }).open.path);
    leavesFront(&system, .quit, 2, &.{});
    tap(&system, .enter);
    leavesFront(&system, .quit, 3, &.{});
    try std.testing.expectEqual(.card, system.walkthrough.?.tour.screen);
    try std.testing.expectEqual(tours.Result.done, system.walkthrough.?.tour.result);
}

test "number keys on two pages and a favourite finish the shortcuts example" {
    var system: System = undefined;
    _ = inExample(&system, 9);
    system.home = .{};
    _ = press(&system, '2');
    tap(&system, .esc);
    for ("ccc") |key| _ = press(&system, key);
    _ = press(&system, '2');
    tap(&system, .esc);
    try std.testing.expect(!system.walkthrough.?.takesKeys());
    _ = press(&system, '7');
    try std.testing.expectEqualStrings("messages", system.screen.app.name);
    try std.testing.expect(system.walkthrough.?.tour.complete);
}

test "search replays the keyboard guide and the launcher tour, and search is still there after the guide" {
    var system: System = .{};
    tap(&system, .space);
    typeAll(&system, "gui");
    tap(&system, .enter);
    try std.testing.expectEqual(0, system.walkthrough.?.stage.lessons.practice.lesson);
    _ = press(&system, '0');
    try std.testing.expect(system.walkthrough == null);
    try std.testing.expectEqualStrings("gui", system.screen.search.query());
    tap(&system, .esc);
    tap(&system, .space);
    typeAll(&system, "tour");
    tap(&system, .enter);
    try std.testing.expectEqual(@import("lessons.zig").essentials, system.walkthrough.?.stage.lessons.practice.lesson);
}

/// Presses Fn+H as the kit's loop does, and returns whether the help opened.
fn opensHelp(system: *System) bool {
    const theme = kit.BuiltInTheme.default.load();
    const context: kit.Context = .{ .theme = &theme, .status = .{} };
    var held: kit.HeldKeys = .{};
    var help: kit.help.Layer = .{};
    _ = help.handleKey(system, &held, held.filter(.{ .key = .{ .named = .help }, .down = true }).?, &fuzz_canvas, context);
    return help.is_open;
}

test "Fn+H opens the help on Home, in search and in Quick Controls, but not on the lock screen" {
    var system: System = .{};
    try std.testing.expect(opensHelp(&system));
    _ = press(&system, 'd');
    try std.testing.expect(opensHelp(&system));
    tap(&system, .esc);
    tap(&system, .space);
    try std.testing.expect(opensHelp(&system));
    send(&system, .tab, true);
    system.tick(hold_ms);
    send(&system, .tab, false);
    try std.testing.expect(system.lock != null);
    try std.testing.expect(!opensHelp(&system));
}

test "Fn+H stays with the lessons and the examples of the tour" {
    var system: System = .{ .walkthrough = .keyboardGuide() };
    try std.testing.expect(!opensHelp(&system));
    try std.testing.expect(system.walkthrough.?.stage.lessons.practice.reference != null);
    // An example on Home: the key opens its How to, where the help stays away too.
    _ = inExample(&system, 9);
    try std.testing.expect(!opensHelp(&system));
    try std.testing.expectEqual(.how, system.walkthrough.?.tour.screen);
    try std.testing.expect(!opensHelp(&system));
    // The offer of the tour is a question like any other.
    system = .{ .walkthrough = Walkthrough.atLaunch(.{ .greeted = true }, false, .{}) };
    try std.testing.expect(opensHelp(&system));
}

test "random keys and time never break the walkthrough" {
    const theme = kit.BuiltInTheme.default.load();
    const context: kit.Context = .{ .theme = &theme, .status = .{} };
    var prng: std.Random.DefaultPrng = .init(0x7a1c);
    const random = prng.random();
    const named = std.enums.values(kit.NamedKey);
    for (0..20) |_| {
        var system: System = .{ .walkthrough = Walkthrough.atLaunch(.{ .greeted = random.boolean() }, random.boolean(), .{}) };
        // Apps that run as programs, so that examples open them and they leave the front.
        if (random.boolean()) system.home = tour_home;
        const leave_kinds = std.enums.values(kit.Leave);
        var environment: kit.Environment = .init();
        for (0..2000) |step| {
            switch (random.uintLessThan(u8, 11)) {
                10 => {
                    const count = random.uintAtMost(usize, fuzz_programs.len);
                    system.left(leave_kinds[random.uintLessThan(usize, leave_kinds.len)], random.intRangeAtMost(u32, 1, 6), fuzz_programs[0..count]);
                    system.resumed(&environment);
                },
                0...6 => {
                    const key: @FieldType(kit.KeyEvent, "key") = if (random.boolean())
                        .{ .named = named[random.uintLessThan(usize, named.len)] }
                    else
                        .{ .character = random.intRangeAtMost(u8, 32, 126) };
                    _ = system.handleKey(.{ .key = key, .down = random.uintLessThan(u8, 4) != 0, .ctrl = random.uintLessThan(u8, 8) == 0, .function = random.uintLessThan(u8, 10) == 0 });
                },
                else => system.tick(random.uintLessThan(u32, 700)),
            }
            try expectRules(&system);
            if (step % 50 == 0) system.render(&fuzz_canvas, context);
        }
    }
}

test "a opens All Apps and goes back to the same tile, and a held a or down opens nothing more" {
    var system: System = .{};
    for ("ccc") |key| _ = press(&system, key);
    const place = system.home.place;
    // Down on the bottom row stays what it was: it opens nothing.
    for ("xxx") |key| _ = press(&system, key);
    try std.testing.expect(system.screen == .home);
    _ = press(&system, 'f');
    try std.testing.expectEqual(place, system.home.place);
    const held: kit.KeyEvent = .{ .key = .{ .character = 'a' }, .down = true, .repeat = true };
    for ([_]bool{ true, false }) |by_letter| {
        _ = press(&system, 'a');
        for (0..5) |_| {
            _ = system.handleKey(held);
            try std.testing.expect(system.screen == .all);
        }
        _ = press(&system, 'x');
        if (by_letter) _ = press(&system, 'a') else tap(&system, .esc);
        _ = system.handleKey(held);
        try std.testing.expect(system.screen == .home);
        try std.testing.expectEqual(place, system.home.place);
    }
    // Each time it opens at its start.
    _ = press(&system, 'a');
    try std.testing.expectEqual(0, system.all.selected);
}

test "an app opened from All Apps comes back to Home, also one without a tile" {
    var system: System = .{ .home = .init(&with_official) };
    _ = press(&system, 'c');
    _ = press(&system, 'a');
    // By name: bank-shot, camera, then the official one.
    for ("cc") |key| _ = press(&system, key);
    const opened = system.handleKey(.{ .key = .{ .named = .enter }, .down = true }).open;
    try std.testing.expectEqualStrings("official:camera", opened.name.?);
    leavesFront(&system, .quit, 1, &.{});
    try std.testing.expect(system.screen == .home);
    try std.testing.expectEqual(1, system.home.place.slot);
    // One with a tile has it selected.
    _ = press(&system, 'a');
    _ = press(&system, 'c');
    try std.testing.expectEqualStrings("/bin/qubix-camera", system.handleKey(.{ .key = .{ .named = .enter }, .down = true }).open.path);
    leavesFront(&system, .quit, 1, &.{});
    try std.testing.expectEqualStrings("camera", system.home.app().key());
}

test "Search, Quick Controls, the switcher and the lock leave All Apps as it was" {
    var system: System = .{};
    _ = press(&system, 'a');
    for ("xxxxxxx") |key| _ = press(&system, key);
    const before = system.all;
    tap(&system, .space);
    typeAll(&system, "a");
    try std.testing.expectEqualStrings("a", system.screen.search.query());
    tap(&system, .esc);
    try std.testing.expect(system.screen == .all);
    _ = press(&system, 'd');
    try std.testing.expect(system.quick != null);
    tap(&system, .esc);
    _ = system.handleKey(.{ .key = .{ .named = .tab }, .down = true, .function = true });
    try std.testing.expect(system.switcher != null);
    tap(&system, .esc);
    holdKey(&system, .tab);
    try std.testing.expect(system.lock != null);
    tap(&system, .tab);
    tap(&system, .enter);
    try std.testing.expect(system.lock == null and system.screen == .all);
    try std.testing.expectEqual(before.selected, system.all.selected);
    try std.testing.expectEqual(before.first, system.all.first);
    try std.testing.expect(opensHelp(&system));
    // Search from Home goes back to Home, and a held Esc goes to its first page.
    tap(&system, .esc);
    tap(&system, .space);
    tap(&system, .esc);
    try std.testing.expect(system.screen == .home);
    for ("ccca") |key| _ = press(&system, key);
    holdKey(&system, .esc);
    try std.testing.expect(system.screen == .home);
    try std.testing.expectEqual(0, system.home.place.page);
}

test "the menu in All Apps puts an app on Home and takes it off, and Home keeps its tile" {
    var system: System = .{ .home = .init(&with_official) };
    _ = press(&system, 'c');
    _ = press(&system, 'a');
    for ("cc") |key| _ = press(&system, key);
    tap(&system, .tab);
    try std.testing.expect(system.home.mode == .menu);
    // The keys of the list wait behind the menu.
    for ("ad") |key| _ = press(&system, key);
    try std.testing.expect(system.screen == .all and system.quick == null);
    tap(&system, .enter);
    try std.testing.expect(system.home.layout.placeOf(system.home.layout.find("official:camera").?) != null);
    try std.testing.expect(system.screen == .all and system.home.mode == .tiles);
    try std.testing.expectEqualStrings("official:camera", system.all.app(&system.home.layout).key());
    inMenu(&system, "");
    try std.testing.expect(!system.home.select("official:camera"));
    // The favourite key opens it from Home, though it has no tile.
    inMenu(&system, "x");
    _ = press(&system, '7');
    tap(&system, .esc);
    try std.testing.expect(system.screen == .home);
    try std.testing.expectEqual(1, system.home.place.slot);
    try std.testing.expectEqualStrings("official:camera", press(&system, '7').open.name.?);
    // A held Tab locks over the menu, and a held Esc closes it.
    leavesFront(&system, .quit, 1, &.{});
    _ = press(&system, 'a');
    tap(&system, .tab);
    holdKey(&system, .esc);
    try std.testing.expect(system.screen == .home and system.home.mode == .tiles and system.home.listed == null);
}

test "a long name scrolls in All Apps, and in the title of its menu there" {
    const list = [_]App{ .{ .name = "a-very-long-name-for-an-app" }, .{ .name = "short" } };
    var system: System = .{ .home = .init(&list) };
    _ = press(&system, 'c');
    try std.testing.expectEqual(null, system.tickInterval());
    _ = press(&system, 'a');
    try std.testing.expect(system.tickInterval() != null);
    system.tick(1500);
    try std.testing.expectEqual(1500, system.all.marquee.elapsed_ms);
    tap(&system, .tab);
    system.tick(1500);
    try std.testing.expectEqual(1500, system.home.marquee.elapsed_ms);
    tap(&system, .esc);
    _ = press(&system, 'c');
    try std.testing.expectEqual(null, system.tickInterval());
}

test "official apps go off Home at the first start, a later one comes on it, and Reset Home does the same" {
    const io = std.testing.io;
    var directory = std.testing.tmpDir(.{});
    defer directory.cleanup();
    var buffer: [1024]u8 = undefined;
    const length = try directory.dir.realPathFile(io, ".", &buffer);
    var path_buffer: [1100]u8 = undefined;
    const saved: Saved = .{ .io = io, .path = try std.fmt.bufPrint(&path_buffer, "{s}/home.conf", .{buffer[0..length]}) };
    var text: [layouts.max_text]u8 = undefined;
    // A file of an older version, which had both on Home.
    try directory.dir.writeFile(io, .{ .sub_path = "home.conf", .data = "page settings, official:camera, gps\npage official:log\n" });
    var environment: kit.Environment = .init();
    var system: System = .{ .reload_apps = reloadSample };
    system.loadOrder(&with_official, saved);
    const layout = &system.home.layout;
    for ([_][]const u8{ "official:camera", "official:log" }) |key| try std.testing.expectEqual(null, layout.placeOf(layout.find(key).?));
    try std.testing.expect(std.mem.endsWith(u8, try directory.dir.readFile(io, "home.conf", &text), "\nbefore official:camera, official:log\n"));

    const later = with_official ++ [_]App{.{ .id = "official:dice", .name = "Dice Cup" }};
    reloaded = &later;
    _ = press(&system, 'a');
    system.all.select(layout, "terminal");
    system.resumed(&environment);
    try std.testing.expectEqualStrings("terminal", system.all.app(layout).key());
    try std.testing.expect(layout.placeOf(layout.find("official:dice").?) != null);
    // The next start finds the same, and both from before are still in All Apps and in Search.
    var again: System = .{};
    again.loadOrder(&later, saved);
    try std.testing.expect(again.home.layout.isSame(layout));
    again.all.select(&again.home.layout, "official:log");
    try std.testing.expectEqualStrings("Log", again.all.app(&again.home.layout).name);
    tap(&again, .space);
    typeAll(&again, "log");
    try std.testing.expectEqualStrings("official:log", again.screen.search.pick(&again.home.layout).?.hidden.key());
    // Tab there puts it on Home, and Reset Home takes it off again.
    tap(&again, .tab);
    try std.testing.expect(again.home.layout.placeOf(again.home.layout.find("official:log").?) != null);
    holdKey(&again, .esc);
    // Reset Home is the last entry. The question starts on Keep.
    inMenu(&again, "f");
    _ = press(&again, 'c');
    tap(&again, .enter);
    try std.testing.expect(again.home.layout.isSame(&layouts.Layout.arrange(&later, "before official:camera, official:log").layout));
    try std.testing.expect(std.mem.endsWith(u8, try directory.dir.readFile(io, "home.conf", &text), "\nhidden official:camera, official:log\nbefore official:camera, official:log\n"));
}

test "P opens Turn Off and Restart on Home and in All Apps, and the end shows over everything" {
    if (builtin.os.tag == .windows) return error.SkipZigTest;
    var menu: Power = .{ .io = std.testing.io, .program = null };
    var system: System = .{ .home = .init(&apps.bundled), .power = &menu };
    for ([_][]const u8{ "p", "ap" }) |keys| {
        for (keys) |key| _ = press(&system, key);
        try std.testing.expect(menu.isOpen());
        tap(&system, .esc);
        try std.testing.expect(!menu.isOpen());
    }
    // Holding Esc goes Home from it too.
    _ = press(&system, 'p');
    system.goHome();
    try std.testing.expect(!menu.isOpen() and system.screen == .home);
    system.stopping();
    try std.testing.expect(menu.isEnding());
}
