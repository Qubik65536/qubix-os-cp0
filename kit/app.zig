//! The app runtime: reads events, passes key events to the app, and presents its frames.
//!
//! An app is any struct with two functions:
//!
//!     pub fn handleKey(self: *App, event: kit.KeyEvent) kit.Action
//!     pub fn view(self: *const App, b: kit.Builder) kit.Screen
//!
//! view builds the elements of a frame and returns the screen they make (see ui/builder.zig);
//! the runtime clears the canvas with the theme's plain background before it, and lays out
//! and paints after it. The older view(self, ui: *kit.Ui) void still works. A screen that
//! another app opens, such as a counter inside a menu, has the same two functions, and its
//! parent calls them. An app that draws every pixel itself has render instead:
//!
//!     pub fn render(self: *const App, canvas: *kit.Canvas, context: kit.Context) void
//!
//! The runtime is event-driven. It renders a frame only after an event, so an idle app
//! doesn't use the CPU. An app that needs time, such as for an animation, has two more:
//!
//!     pub fn tickInterval(self: *const App) ?u32      milliseconds until the next tick, or none
//!     pub fn tick(self: *App, elapsed_ms: u32) void   the time since the last tick
//!
//! `tick` may also return a kit.Action, such as .quit when the shell in Terminal has ended.
//!
//! After a tick the runtime builds a frame, and shows it if it differs from the last one. An app
//! whose ticks often change nothing, such as Music while it is paused, can say so and save that
//! work: `pub fn changed(self: *App) bool` is asked after each tick, and false skips the frame.
//!
//! An app that wants to act before the first event, such as Qubix OS opening an app at once,
//! has `pub fn start(self: *App) kit.Action`.
//!
//! An app that opens other programs can have `pub fn resumed(self: *App, environment:
//! *kit.Environment) void`. It runs each time a program it opened has quit or was paused, so
//! that the app can pick up what the program changed: Files reads the folder again, and the
//! system applies the theme chosen in Settings.
//!
//! An app that keeps programs open, as Qubix OS does, has `pub fn left(self: *App, leave:
//! kit.Leave, id: u32, open: []const kit.OpenProgram) void`. Holding Esc or Tab, or Fn+Tab,
//! then pauses the program in front instead of ending it, and `left` says why and which
//! programs are open. Opening the same program with the same argument brings it back, and
//! `.{ .end = .{ .program = id } }` closes one. See child.zig.
//!
//! The list changes without a program leaving the front too: one out of the front ends by itself, also while another
//! one fails to start. `pub fn openChanged(self: *App, open: []const kit.OpenProgram) void` hears of
//! that. While the list is on the screen, `pub fn showsOpen(self: *const App) bool` says so. Then the runtime looks
//! more often, and the press of a key that was meant for the old list does nothing.
//!
//! A program opened for an example of the tour (`Program.example`) may report the example
//! done (see example.zig). An app that wants to know has `pub fn exampleDone(self: *App, id:
//! u32) void`, which runs before `left` each time that program leaves the front.
//!
//! An app that wants to say why a program didn't work has `pub fn failed(self: *App, failure:
//! kit.Failure) void`. It runs, before `left` and `resumed`, when a program couldn't start, and
//! when one that isn't a kit app ended with an error right after its start.
//!
//! The system says when the app leaves the front and comes back: "focus off" and "focus on".
//! Out of the front the runtime draws nothing and passes no keys, but ticks go on, so an app
//! that works in the background, such as GPS while it records, keeps working. An app that
//! wants to know has `pub fn focused(self: *App, on: bool) void`. It ends there what a held
//! key started: that key's release goes elsewhere. An app in front also leaves it when its input ends.
//! That comes after a frame that shows everything before.
//!
//! A frame gets the state of the device with the context. An app that needs it before that, such as for rows that come and go with the
//! charger, has `pub fn statusChanged(self: *App, status: kit.widgets.DeviceStatus) void`. It runs once at the start and then after each
//! change, before the next key and the next frame.
//!
//! The app gets a key's repeats and its release only after its press (see held_keys.zig). So
//! the Enter that opened the app, or a key held while a program it opened was in front, gives
//! it nothing until it is pressed again.
//!
//! The orange keys for the volume and the brightness are the system's, and no app gets them. When
//! the system has changed a level, the runtime shows a notice over the app for a moment. An app
//! that wants to know, such as Settings, has `pub fn levelChanged(self: *App, level: kit.Level)
//! void`. The system owns the keys through `pub fn deviceControls(self: *App)
//! ?*kit.DeviceControls` (see device_controls.zig): it still gets them after they have acted, as
//! its keyboard lessons practise them. A program opened with `takes_volume`, such as Keyboard,
//! which has a computer to control, gets the volume keys, and then they change nothing here.
//!
//! The orange keys for the music are ordinary keys for the app in front. An app that plays in the
//! background, such as Music, has `pub fn mediaKey(self: *App, key: kit.Media) void`, and gets them
//! there too, unless the app in front was opened with `takes_volume`.
//!
//! Fn+J is the system's too: it saves a screenshot, and the runtime says so over the app. After the
//! screen timeout the system turns the backlight off, and the key that turns it on again goes to
//! no app. A system with a screen that goes dark by itself has `pub fn screenWoke(self: *App) void`.
//! One that shows something while its programs quit, because Linux asked it to end, has
//! `pub fn stopping(self: *App) void`.
//!
//! While the device turns off or restarts, the count has the screen, and no app gets the press of a key: nobody
//! would see what it does. An app with a key that has to act then all the same, such as the Lock Screen's, has
//! `pub fn coveredKey(self: *App, event: kit.KeyEvent) ?kit.Action`, which gets these presses instead. It
//! returns null for a key that it doesn't want. The repeats and the release of a press that it took come there too, also after
//! the count. A key that was down before the count stays with handleKey: behind the count its repeats are dropped, and its
//! release still comes. An Esc or Tab that is down when the system shows the reminder of a low battery goes on with coveredKey.
//!
//! The runtime also shows what the system says about a low battery, and Enter closes its reminder. The system itself has `pub fn
//! batteryEmpty(self: *App) bool`, which runs when the device has to turn off. It returns false while another request to turn off or to
//! restart is on its way, and then the count starts over. `pub fn isEnding(self: *const App) bool` says that the app itself draws the count
//! of Turn Off now: the keys from then do nothing, but for `coveredKey`, until what came of it is on the display. `pub fn
//! hidesBattery(self: *const App, warning: kit.LowBattery) bool` is for a screen that no warning may cover.
//!
//! Fn+H opens the help of the screen in front, which the kit draws over the app: see ui/help.zig.
//! While it is open the app gets time, but no keys.
//!
//! With QUBIX_CLOCK=manual, time passes only with "tick" events, so a test sees the same
//! frames every time.
//!
//! The candidates of Chinese input come from another program. The loop looks for its answers
//! and draws when one has come; see pinyin_client.zig.

const builtin = @import("builtin");
const std = @import("std");
const canvases = @import("canvas.zig");
const child = @import("child.zig");
const cover = @import("cover.zig");
const device_controls = @import("device_controls.zig");
const DeviceControls = device_controls.DeviceControls;
const events = @import("event.zig");
const example = @import("example.zig");
const HeldKeys = @import("held_keys.zig").HeldKeys;
const Host = @import("host.zig").Host;
const pinyin = &@import("pinyin_client.zig").shared;
const PinyinNotice = @import("pinyin_notice.zig").Notice;
const settings = @import("settings.zig");
const stopping = @import("stopping.zig");
const themes = @import("theme.zig");
const help_module = @import("ui/help.zig");
const Help = help_module.Layer;
const Ui = @import("ui/ui.zig").Ui;
const widgets = @import("widgets.zig");

/// How long the notice of a new volume or brightness stays.
const notice_ms = 1500;
/// How often the loop looks at the count of an empty battery.
const battery_step_ms = 250;

/// What a key event asks for. Screens and apps return the same actions: a parent handles
/// what concerns it, such as back, and returns the rest to the runtime.
pub const Action = union(enum) {
    none,
    /// Leaves this screen. A parent returns to its previous screen; at the root the app ends.
    back,
    /// Ends the whole app, from any screen.
    quit,
    /// Runs another program in front of this app until it quits, such as an installed app. In
    /// an app that keeps programs open, one that is open already comes back.
    open: Program,
    /// Ends open programs, in an app that keeps programs open. A kit app quits as at the end of
    /// its input. One that takes longer than a second is killed.
    end: union(enum) {
        /// The id that `left` gave.
        program: u32,
        /// All that practise, as a lesson is over: see Program.practice.
        practice,
    },
};

/// A variable of a program's environment.
pub const Variable = struct { name: []const u8, value: []const u8 };

/// A program to run, and the one argument it may take, such as the file for Editor to open.
pub const Program = struct {
    path: []const u8,
    argument: ?[]const u8 = null,
    /// More arguments, at most `child.max_arguments`, for a program that isn't a kit app. Bringing
    /// back an open program doesn't look at them: give it a `name`.
    arguments: []const []const u8 = &.{},
    /// The folder it starts in. Null is the folder of this app.
    folder: ?[]const u8 = null,
    /// Tells it apart from others with the same path, such as a command in Terminal from the
    /// shell in Terminal. Opening one leaves those with another name open.
    name: ?[]const u8 = null,
    /// It isn't a kit app, such as an official app: it draws and reads the keyboard by itself, and
    /// knows none of the kit's lines. See child.zig for the keys while it is in front.
    foreign: bool = false,
    /// It keeps running when it leaves the front, rather than being paused, as GPS does to
    /// record. Only an app that keeps programs open lets it.
    background: bool = false,
    /// The keys for the volume and mute, and Alt+F4, go to it while it is in front, rather than to the
    /// system, as Keyboard sends them to the computer it is connected to.
    takes_volume: bool = false,
    /// The backlight stays on while it is in front, also without a key, as for the picture of Camera.
    keeps_screen_on: bool = false,
    /// The example of the tour it is opened for, such as camera-zoom: it gets QUBIX_EXAMPLE,
    /// and its standard output is read for "example done".
    example: ?[]const u8 = null,
    /// It practises, as in a lesson. It gets QUBIX_HARDWARE=none and these variables, such as a home
    /// folder of its own and samples. The same app without practice may be open beside it.
    practice: ?[]const Variable = null,
    /// The lesson that goes on while it opens, if any. Open programs that practise for another one
    /// end first.
    lesson: ?u32 = null,
};

/// What an app needs to render, besides its own state.
pub const Context = struct {
    theme: *const themes.Theme,
    status: widgets.DeviceStatus,
};

/// The state that the host controls: theme, device status and render scale.
pub const Environment = struct {
    theme: themes.Theme,
    theme_name: themes.BuiltIn = .default,
    status: widgets.DeviceStatus = .{},
    scale: u8 = 1,
    /// This app gets the volume keys: see Program.takes_volume.
    takes_volume: bool = false,
    /// What the system says about a low battery, for the app in front.
    low_battery: events.LowBattery = .none,
    /// The time that "tick" events have brought, in milliseconds, where they are the clock. Null with a real one.
    manual_ms: ?i64 = null,

    /// The time in milliseconds for the notices, the screen timeout and the battery. How long Esc or Tab is held over a program, and how
    /// long that one may take to quit, is real time all the same.
    pub fn now(self: *const Environment, io: std.Io) i64 {
        return self.manual_ms orelse std.Io.Clock.awake.now(io).toMilliseconds();
    }

    pub fn init() Environment {
        return .{ .theme = themes.BuiltIn.default.load() };
    }

    pub fn context(self: *const Environment) Context {
        return .{ .theme = &self.theme, .status = self.status };
    }

    /// Applies any event that isn't a key event.
    pub fn apply(self: *Environment, event: events.Event) void {
        switch (event) {
            .key => {},
            .battery => |charge| {
                self.status.battery = charge orelse self.status.battery;
                self.status.battery_unknown = charge == null;
            },
            .charging => |on| self.status.charging = on,
            .plugged => |on| self.status.plugged = on,
            .wifi => |bars| self.status.wifi = bars,
            .clock => |time| self.status.clock = time,
            .date => |date| self.status.date = date,
            .uptime => |minutes| self.status.uptime = minutes,
            .cap => |cap| self.status.cap = cap,
            .theme => |name| {
                self.theme = name.load();
                self.theme_name = name;
            },
            .scale => |scale| self.scale = scale,
            .low_battery => |warning| self.low_battery = warning,
            // The system says it again to the app that comes to the front.
            .focus => |on| if (!on) {
                self.low_battery = .none;
            },
            .tick => |elapsed_ms| if (self.manual_ms) |*time| {
                time.* += elapsed_ms;
            },
            .sync, .hold, .level, .screenshot, .modifiers, .media => {},
        }
    }

    /// The whole state as lines of the protocol, for a program that starts in front of this app.
    pub fn stateLines(self: *const Environment, buffer: *[256]u8) []const u8 {
        const status = self.status;
        const state = [_]events.Event{
            .{ .wifi = status.wifi },     .{ .cap = status.cap },   .{ .clock = status.clock }, .{ .date = status.date },
            .{ .uptime = status.uptime }, .{ .scale = self.scale },
        };
        var length: usize = (events.Event{ .theme = self.theme_name }).print(buffer).len;
        for (events.Event.ofBattery(if (status.battery_unknown) null else status.battery, status.charging, status.plugged)) |event| length += event.print(buffer[length..]).len;
        for (state) |event| length += event.print(buffer[length..]).len;
        return buffer[0..length];
    }
};

// Too large for the stack.
var canvas: canvases.Canvas = .{};
var frame: [canvases.max_frame_size]u8 = undefined;
/// The frame on the display, to leave the display alone while nothing changes: it takes the
/// device's screen a while to show a frame, and one sent meanwhile can show a seam. Its length
/// is 0 when something else may have drawn.
var shown_frame: [canvases.max_frame_size]u8 = undefined;
var shown_length: usize = 0;

/// How often the loop looks for an answer of the Pinyin program while it waits for one.
const answer_step_ms = 10;

/// How often it looks whether the count of Turn Off or Restart has gone, while a frame waits for that.
const covered_step_ms = 100;

/// How often it looks whether an open program has ended by itself while the list of them is on the screen.
const open_step_ms = 250;

/// How often it looks whether a program that reads nothing has room for its lines again.
const waiting_step_ms = 50;

/// How long it takes events that go on coming before the app gets its time and a frame again.
const drain_ms = 50;

/// Where the answers to "sync" go, if not to standard output. Tests give a file, since the test runner's standard output carries its own
/// protocol.
var answers_to: ?std.Io.File = null;

/// The volume and brightness of the device, in the app that owns their keys: the system.
fn controlsOf(app: anytype) ?*DeviceControls {
    if (!@hasDecl(std.meta.Child(@TypeOf(app)), "deviceControls")) return null;
    return app.deviceControls();
}

/// Tells the app that keeps programs open which ones are.
fn tellOpen(app: anytype) void {
    if (@hasDecl(std.meta.Child(@TypeOf(app)), "openChanged")) app.openChanged(child.list());
}

/// Does what the app asked for, and tells it when a program it opened has left the front.
/// Returns true when the app quits.
fn act(io: std.Io, host: *Host, environment: *Environment, held: *HeldKeys, app: anytype, action: Action) !bool {
    const App = std.meta.Child(@TypeOf(app));
    const keeps_open = @hasDecl(App, "left");
    // The keys that are down now went to the program, and so do their releases.
    if (action == .open) _ = held.handOver();
    // A program that was in front has drawn over the last frame.
    defer if (action == .open) {
        shown_length = 0;
    };
    const outcome: ?child.Outcome = switch (action) {
        .none => return false,
        // Back that reaches the runtime leaves the root: the app ends.
        .back, .quit => return true,
        .end => |which| ended: {
            if (!keeps_open) return false;
            const id = switch (which) {
                // It has ended by itself meanwhile.
                .program => |id| if (child.endProgram(io, id)) id else {
                    tellOpen(app);
                    return false;
                },
                .practice => child.endPractice(io, null) orelse return false,
            };
            break :ended .{ .leave = .quit, .id = id };
        },
        .open => |program| child.open(io, host, environment, program, keeps_open, controlsOf(app)) catch |err| switch (err) {
            error.EndOfStream => return true,
            else => failed: {
                // The app says it on its screen.
                std.log.warn("can't run {s}: {t}", .{ program.path, err });
                if (@hasDecl(App, "failed")) app.failed(.start);
                // None ends for it, but one may have ended by itself meanwhile.
                if (keeps_open) {
                    _ = child.reap(io);
                    tellOpen(app);
                }
                break :failed null;
            },
        },
    };
    if (keeps_open) if (outcome) |done| {
        _ = child.reap(io);
        if (@hasDecl(App, "exampleDone") and done.example_done) app.exampleDone(done.id);
        if (@hasDecl(App, "failed")) if (done.failure) |failure| app.failed(failure);
        app.left(done.leave, done.id, child.list());
    };
    if (@hasDecl(App, "resumed")) app.resumed(environment);
    // Settings may have changed whether held keys repeat.
    if (host.* == .linux) host.linux.readSettings(io);
    return false;
}

/// Passes the time to the app. Returns true when the app quits.
fn tickApp(io: std.Io, host: *Host, environment: *Environment, held: *HeldKeys, app: anytype, elapsed_ms: u32) !bool {
    const App = std.meta.Child(@TypeOf(app));
    if (@typeInfo(@TypeOf(App.tick)).@"fn".return_type.? == Action)
        return act(io, host, environment, held, app, app.tick(elapsed_ms));
    app.tick(elapsed_ms);
    return false;
}

/// When the ticks of an app come. A steady interval keeps a fixed schedule, so that neither the work of a frame nor a late wake-up
/// adds to it.
const Pace = struct {
    /// When the app got its last tick. The next one brings the time since then.
    ticked_at: i64,
    /// When the last tick was due, and the interval that it was due after, if there was one.
    due_at: i64,
    interval: ?u32 = null,

    fn start(now: i64) Pace {
        return .{ .ticked_at = now, .due_at = now };
    }

    /// Milliseconds until the next tick, or 0 when it is due. An app that asks for another interval than before, such as the time
    /// that is left of something, means the time from its last tick.
    fn dueIn(self: *const Pace, interval: u32, now: i64) i64 {
        const from = if (self.interval == interval) self.due_at else self.ticked_at;
        return @max(from + interval - now, 0);
    }

    /// Takes the tick that is due, and returns the time since the last one. After more than a whole interval the schedule starts
    /// over: the app gets all the time at once, and no burst of ticks.
    fn take(self: *Pace, interval: u32, now: i64) u32 {
        const elapsed: u32 = @intCast(now - self.ticked_at);
        const due_at = (if (self.interval == interval) self.due_at else self.ticked_at) + interval;
        self.* = .{ .ticked_at = now, .due_at = if (now - due_at < interval) due_at else now, .interval = interval };
        return elapsed;
    }
};

/// Whether the last tick changed what the app shows.
fn needsFrameAfterTick(app: anytype) bool {
    return if (@hasDecl(std.meta.Child(@TypeOf(app)), "changed")) app.changed() else true;
}

/// Follows the battery in the app that owns it: the system. Returns whether the device has to turn off, and the app was told.
fn followBattery(app: anytype, environment: *Environment, now: i64) bool {
    const App = std.meta.Child(@TypeOf(app));
    const controls = controlsOf(app) orelse return false;
    const was_dark = controls.is_dark;
    _ = controls.followBattery(environment.status, now);
    if (@hasDecl(App, "screenWoke")) if (was_dark and !controls.is_dark) app.screenWoke();
    const is_empty = controls.isBatteryEmpty(now);
    if (is_empty) {
        // A request of the user that is on its way can still be refused.
        const is_asked = if (@hasDecl(App, "batteryEmpty")) app.batteryEmpty() else true;
        if (is_asked) controls.battery.told() else controls.battery.startOver(now);
    }
    const warning = controls.battery.warning;
    const is_hidden = @hasDecl(App, "hidesBattery") and app.hidesBattery(warning);
    environment.low_battery = if (is_hidden) .none else warning;
    return is_empty;
}

/// Whether the app itself draws the count of Turn Off or Restart now. Only the system does.
fn isEnding(app: anytype) bool {
    return if (@hasDecl(std.meta.Child(@TypeOf(app)), "isEnding")) app.isEnding() else false;
}

/// A notice of a new volume or brightness, or of a screenshot, which the runtime shows over the app for a
/// moment.
const Notice = struct {
    of: union(enum) { level: events.Level, screenshot: bool },
    /// When it goes away, in milliseconds of the loop's clock.
    until: i64,

    /// Shows what a key of the system did, and tells the app of a level.
    fn show(notice: *?Notice, app: anytype, event: events.Event, now: i64) void {
        notice.* = .{ .until = now + notice_ms, .of = switch (event) {
            .level => |level| .{ .level = level },
            .screenshot => |saved| .{ .screenshot = saved },
            else => return,
        } };
        if (@hasDecl(std.meta.Child(@TypeOf(app)), "levelChanged")) if (event == .level) app.levelChanged(event.level);
    }

    fn draw(self: *const Notice, target: *canvases.Canvas, theme: *const themes.Theme) void {
        switch (self.of) {
            .level => |level| widgets.drawLevelNotice(target, theme, level),
            .screenshot => |saved| widgets.drawMessage(target, theme, if (saved) "Saved in screenshots." else "The screenshot wasn't saved."),
        }
    }
};

/// Whether a key is one for the volume, the brightness or a screenshot that isn't the app's.
fn isSystemsKey(environment: *const Environment, key: events.KeyEvent) bool {
    if (environment.takes_volume and device_controls.isVolumeKey(key)) return false;
    return device_controls.isSystemKey(key);
}

/// Passes events to the app and presents its frames, until it quits or the host has gone.
fn loop(io: std.Io, host: *Host, environment: *Environment, app: anytype, manual_clock: bool) !void {
    environment.manual_ms = if (manual_clock) 0 else null;
    const App = std.meta.Child(@TypeOf(app));
    const has_ticks = comptime @hasDecl(App, "tick");
    const keeps_open = comptime @hasDecl(App, "left");
    var held: HeldKeys = .{};
    var help: Help = .{};
    // What to install for Chinese input, over the app, and whether it shows now.
    var advice: PinyinNotice = .{};
    var is_advising = false;
    shown_length = 0;
    if (@hasDecl(App, "start") and try act(io, host, environment, &held, app, app.start())) return;
    var needs_frame = true;
    // Out of the front the app draws nothing and gets no keys. See event.zig.
    var hidden = false;
    // The state of the device that the app was told.
    var told_status: ?widgets.DeviceStatus = null;
    // Esc or Tab while it is held, for the notice over the app.
    var hold: ?events.Hold = null;
    var notice: ?Notice = null;
    // What the last frame says about the battery.
    var warning: events.LowBattery = .none;
    // The reminder has gone, and what was behind it isn't on the display yet. In the emulator the keys and the lines come in one order,
    // and a key that was sent after an Enter is meant for what that Enter uncovers.
    var is_uncovering = false;
    // The app draws the count of Turn Off itself, or did, and what came of it isn't on the display yet. Its keys are those of a count
    // until then, also when it was busy and Linux has answered meanwhile. Here too the emulator has them in order.
    var was_ending = false;
    // The schedule of the ticks, while the app wants any.
    var pace: ?Pace = null;
    // Whether the app may get its next tick: each one gets its frame first.
    var can_tick = false;
    // The list of open programs has changed since the last frame.
    var is_list_old = false;
    // When the first of the events came that are taken before the next frame.
    var drained_from: ?i64 = null;
    // "sync" events still to answer.
    var syncs: usize = 0;
    // No more input comes, and what the last of it changed gets its frame before the loop ends.
    var has_ended = false;
    while (true) {
        const now = environment.now(io);
        if (@hasDecl(App, "statusChanged")) if (told_status == null or !std.meta.eql(told_status.?, environment.status)) {
            told_status = environment.status;
            app.statusChanged(environment.status);
            needs_frame = true;
        };
        if (notice) |shown| if (now >= shown.until) {
            notice = null;
            needs_frame = true;
        };
        // The system's own screens go dark too.
        if (controlsOf(app)) |controls| {
            const was_dark = controls.is_dark;
            _ = controls.followIdle(now, false);
            // An earlier try to turn it on had failed.
            if (was_dark and !controls.is_dark) {
                if (@hasDecl(App, "screenWoke")) app.screenWoke();
                needs_frame = true;
            }
        }
        if (followBattery(app, environment, now)) {
            // The system says now what becomes of the device, or why nothing does. A help from before would hide that.
            help.close(&held);
            needs_frame = true;
        }
        if (!std.meta.eql(environment.low_battery, warning)) {
            // The reminder gets the keys from here, and the app the releases of those it saw. The system still times an Esc or Tab
            // that is down, which goes Home or locks. A release now would make a tap of it.
            if (environment.low_battery == .reminder and warning != .reminder) {
                if (@hasDecl(App, "coveredKey") and controlsOf(app) != null) held.coverHolds();
                for (held.handOver().all()) |release| if (try act(io, host, environment, &held, app, app.handleKey(release))) return;
            }
            // It went without an Enter that came through here. On Linux that Enter can still wait: an app hears of it from the system
            // too, and that may come first. It must not choose what was behind the reminder.
            if (warning == .reminder and environment.low_battery != .reminder) {
                is_uncovering = host.* == .linux;
                // Nor must a key that went down on the reminder and is still down, by its repeats.
                _ = held.handOver();
            }
            warning = environment.low_battery;
            needs_frame = true;
        }
        var is_passing = false;
        if (keeps_open) {
            is_passing = child.flush(io);
            if (child.reap(io)) {
                tellOpen(app);
                is_list_old = true;
                needs_frame = true;
            }
        }
        if (pinyin.poll()) needs_frame = true;
        if (pinyin.takeNews()) advice.is_open = true;
        // It is told only once, so it waits for what the system has to say first.
        const advises = advice.is_open and !(@hasDecl(App, "coversAdvice") and app.coversAdvice());
        if (advises != is_advising) {
            is_advising = advises;
            needs_frame = true;
            // The notice gets the keys from here, and the app the releases of those it saw. The other way round the rest of a key does
            // nothing.
            const releases = held.handOver();
            if (advises) for (releases.all()) |release| if (try act(io, host, environment, &held, app, app.handleKey(release))) return;
        }
        // All that has arrived goes before a step of the app and its frame, which then show it. With a manual clock only what has been
        // read counts: what is there depends on how fast a test sends it.
        const has_events = if (has_ended) false else if (manual_clock) host.hasPending() else now - (drained_from orelse now) < drain_ms and (host.hasPending() or host.isReady());
        if (has_ticks and can_tick and !has_events and !has_ended) if (pace) |*schedule| if (app.tickInterval()) |interval| if (schedule.dueIn(interval, now) == 0) {
            can_tick = false;
            if (try tickApp(io, host, environment, &held, app, schedule.take(interval, now))) return;
            if (needsFrameAfterTick(app)) needs_frame = true;
            // It may have taken long, and a key that came meanwhile still goes into this frame.
            continue;
        };
        if (isEnding(app)) was_ending = true;
        const settling = pinyin.settling();
        // Events that arrived together need only one frame.
        const is_due = needs_frame and !hidden and settling != .frame_and_keys and !has_events;
        // Behind the count a frame waits, or the two would take turns on the display. It comes when the count has gone.
        var is_behind = is_due and host.isCovered(io);
        if (is_due and !is_behind) {
            canvas.setScale(environment.scale);
            help.draw(app, &canvas, environment.context());
            if (is_advising) advice.draw(&canvas, &environment.theme);
            if (hold) |shown|
                widgets.drawHoldNotice(&canvas, &environment.theme, shown)
            else if (notice) |shown|
                shown.draw(&canvas, &environment.theme);
            widgets.drawBatteryWarning(&canvas, &environment.theme, warning, environment.status);
            const size = canvas.frameSize();
            canvas.encodeRgb565(frame[0..size]);
            if (!std.mem.eql(u8, frame[0..size], shown_frame[0..shown_length])) {
                // The count can have come meanwhile.
                is_behind = !try host.present(io, frame[0..size]);
                @memcpy(shown_frame[0..size], frame[0..size]);
                shown_length = size;
            }
            needs_frame = is_behind;
            is_list_old = false;
            if (was_ending and !is_behind and !isEnding(app)) {
                was_ending = false;
                is_uncovering = host.* == .linux;
            }
            // Now the user sees what a key does. Whatever went down before was meant for the reminder, or for the count.
            if (is_uncovering and !is_behind) {
                is_uncovering = false;
                host.ignorePresses(io);
            }
        }
        if (is_behind) shown_length = 0;
        // Out of the front and behind the count no frame comes, and whoever asks shouldn't wait for one.
        const is_shown = !needs_frame or hidden or is_behind;
        while (syncs > 0 and is_shown and !host.hasPending()) : (syncs -= 1) {
            // With the tick interval, so that a test sees whether a resting app asks for time.
            var answer: [32]u8 = undefined;
            const interval: ?u32 = if (has_ticks) app.tickInterval() else null;
            const line = if (interval) |ms| std.fmt.bufPrint(&answer, "sync {d}\n", .{ms}) catch unreachable else "sync none\n";
            (answers_to orelse std.Io.File.stdout()).writeStreamingAll(io, line) catch {};
        }
        if (!has_events) {
            can_tick = true;
            drained_from = null;
        }
        // What the frame took has passed already.
        const drawn_at = environment.now(io);
        var timeout_ms: ?i64 = null;
        if (has_ticks and !manual_clock) {
            if (app.tickInterval()) |interval| {
                if (pace == null) pace = .start(now);
                timeout_ms = pace.?.dueIn(interval, drawn_at);
            } else pace = null;
        }
        if (notice) |shown| if (!manual_clock) {
            timeout_ms = @min(timeout_ms orelse std.math.maxInt(i64), @max(shown.until - drawn_at, 0));
        };
        if (controlsOf(app)) |controls| if (!manual_clock) {
            if (warning == .count) timeout_ms = @min(timeout_ms orelse battery_step_ms, battery_step_ms);
            if (controls.idleWait(drawn_at)) |wait_ms| timeout_ms = @min(timeout_ms orelse wait_ms, wait_ms);
        };
        if (is_behind) timeout_ms = @min(timeout_ms orelse covered_step_ms, covered_step_ms);
        if (is_passing) timeout_ms = @min(timeout_ms orelse waiting_step_ms, waiting_step_ms);
        const shows_open = keeps_open and @hasDecl(App, "showsOpen") and app.showsOpen();
        if (shows_open) timeout_ms = @min(timeout_ms orelse open_step_ms, open_step_ms);
        // The next key may choose one of the words that are on their way. See pinyin_client.zig.
        if (settling != .nothing) {
            pinyin.wait(@intCast(@min(timeout_ms orelse answer_step_ms, answer_step_ms)));
            continue;
        }
        if (has_ended) {
            // It saves as when it leaves the front.
            if (!hidden and @hasDecl(App, "focused")) app.focused(false);
            return;
        }
        if (pinyin.isBusy()) timeout_ms = @min(timeout_ms orelse answer_step_ms, answer_step_ms);
        // What has arrived may be only a part of a line, and a frame that let it go first doesn't wait for the rest.
        if (has_events and !is_shown) timeout_ms = 0;
        const event = host.next(io, timeout_ms) catch |err| switch (err) {
            error.EndOfStream => {
                // One that Linux asked to end has its own last frame, and the display may be another app's already. See farewell.
                if (stopping.isAsked()) return;
                has_ended = true;
                continue;
            },
            else => return err,
        } orelse continue;
        if (drained_from == null) drained_from = environment.now(io);
        if (keeps_open) if (child.reap(io)) {
            tellOpen(app);
            is_list_old = true;
            needs_frame = true;
        };
        // The press was meant for what the list showed.
        if (is_list_old and shows_open and !is_behind and event == .key and event.key.phase() == .press) continue;
        if (event == .key) if (controlsOf(app)) |controls| if (controls.wakes(event.key, now)) {
            if (@hasDecl(App, "screenWoke")) if (!controls.is_dark) app.screenWoke();
            needs_frame = true;
            continue;
        };
        environment.apply(event);
        if (event == .low_battery) continue;
        // Programs that run in the background get the time and the state from here.
        if (keeps_open) child.share(io, host, event, false);
        if (event == .sync) syncs += 1;
        if (event == .focus) {
            hidden = !event.focus;
            hold = null;
            notice = null;
            shown_length = 0;
            // What comes up after this went down somewhere else.
            held.forget();
            if (@hasDecl(App, "focused")) app.focused(event.focus);
            needs_frame = true;
            continue;
        }
        if (event == .hold) {
            hold = event.hold;
            needs_frame = true;
            continue;
        }
        if (event == .level or event == .screenshot) {
            Notice.show(&notice, app, event, now);
            needs_frame = true;
            continue;
        }
        if (has_ticks and event == .tick and app.tickInterval() != null and try tickApp(io, host, environment, &held, app, event.tick)) return;
        if (event == .media) {
            if (@hasDecl(App, "mediaKey")) app.mediaKey(event.media);
            needs_frame = true;
            continue;
        }
        // On Linux an app out of the front still reads the keys of the one in front.
        if (hidden and event == .key) continue;
        if (event == .modifiers) {
            // Few apps show them, and the others need no frame.
            if (@hasDecl(App, "modifiersChanged") and !hidden) {
                app.modifiersChanged(event.modifiers);
                needs_frame = true;
            }
            continue;
        }
        // Fn+Tab belongs to the system. On Linux an app reads it from the keyboard too.
        const is_switch_key = event == .key and event.key.function and event.key.is(.tab);
        if (is_switch_key and !keeps_open) continue;
        // So does Alt+F4, but for an app that sends its keys to a computer.
        if (event == .key and child.isEndKey(event.key) and !environment.takes_volume) continue;
        // On Linux an app reads the keys for the volume and the brightness too.
        if (event == .key and isSystemsKey(environment, event.key)) {
            const controls = controlsOf(app) orelse continue;
            if (child.useSystemKey(io, host, controls, event.key)) |shown| {
                Notice.show(&notice, app, shown, now);
                needs_frame = true;
            }
            if (event.key.is(.screenshot)) continue;
        }
        // The system measures how long Esc and Tab are down. The time that passed before a key must not
        // count for it, as it would when the next tick brought both.
        if (keeps_open and has_ticks and !manual_clock and event == .key) if (pace) |before| {
            const at = std.Io.Clock.awake.now(io).toMilliseconds();
            pace = .start(at);
            if (at > before.ticked_at and try tickApp(io, host, environment, &held, app, @intCast(at - before.ticked_at))) return;
        };
        const is_press = event == .key and event.key.phase() == .press;
        // An app that was busy may see a key only after the count, which had covered the app when it went down.
        const is_own_count = was_ending and (host.* == .linux or isEnding(app));
        const is_covered = event == .key and event.key.down and (is_own_count or host.isCovered(io) or host.wasCovered(io));
        // Whoever took the press gets the rest of the key, or a tap would look like a hold: its release can come after the count,
        // or while the help is open.
        if (@hasDecl(App, "coveredKey")) if (event == .key and if (is_press) is_covered else held.isCovered(event.key.key)) {
            const action = app.coveredKey(event.key);
            if (!is_press or action != null) held.cover(event.key);
            if (action) |wanted| {
                if (try act(io, host, environment, &held, app, wanted)) return;
                needs_frame = true;
            }
            continue;
        };
        // The app hasn't seen this press, so its release is dropped later. One that it saw before is still down for it.
        if (is_covered or (is_press and is_uncovering)) continue;
        // The reminder takes the keys of the app, but not those of the system. A child in front has no part in that: its parent reads them.
        if (@hasDecl(App, "reminderKey")) if (warning == .reminder and is_press) if (app.reminderKey(event.key)) |wanted| {
            held.cover(event.key);
            if (try act(io, host, environment, &held, app, wanted)) return;
            needs_frame = true;
            continue;
        };
        if (event == .key) {
            const key = held.filter(event.key) orelse continue;
            if (warning == .reminder) {
                if (!key.is(.enter) or key.phase() != .press) continue;
                if (controlsOf(app)) |controls| controls.battery.dismiss();
                environment.low_battery = .none;
                warning = .none;
                // A second Enter can wait already.
                is_uncovering = host.* == .linux;
                needs_frame = true;
                _ = held.handOver();
                continue;
            }
            if (is_advising) {
                advice.handleKey(key);
                needs_frame = true;
                continue;
            }
            if (try act(io, host, environment, &held, app, help.handleKey(app, &held, key, &canvas, environment.context()))) return;
        }
        needs_frame = true;
    }
}

/// Linux asked the app to end. It saves as when it leaves the front, and an app that keeps programs open
/// shows one last frame while they quit, unless the count is there.
fn farewell(io: std.Io, host: *Host, environment: *Environment, app: anytype) void {
    const App = std.meta.Child(@TypeOf(app));
    if (@hasDecl(App, "focused")) app.focused(false);
    if (!@hasDecl(App, "stopping")) return;
    child.askAll(io);
    app.stopping();
    var help: Help = .{};
    canvas.setScale(environment.scale);
    help.draw(app, &canvas, environment.context());
    const size = canvas.frameSize();
    canvas.encodeRgb565(frame[0..size]);
    _ = host.present(io, frame[0..size]) catch false;
}

/// Runs the app until it quits or the host has gone.
pub fn run(init: std.process.Init, app: anytype) !void {
    const io = init.io;
    example.load(io, init.environ_map);
    const manual_clock = if (init.environ_map.get("QUBIX_CLOCK")) |clock| std.mem.eql(u8, clock, "manual") else false;
    // A test that sets the time sees the same candidates everywhere: those of the kit.
    if (!manual_clock) pinyin.open(io, init.environ_map);
    defer pinyin.close();
    var host: Host = try .open(init);
    defer host.close(io);
    // Programs kept open end with this app, rather than wait paused for ever.
    defer child.endAll(io);
    if (host == .linux) stopping.listen();

    var environment: Environment = .init();
    environment.takes_volume = init.environ_map.get("QUBIX_VOLUME_KEYS") != null;
    // On the device nothing else sends a theme, so the one chosen in Settings applies. In the
    // emulator its panel chooses the theme.
    var settings_path: [512]u8 = undefined;
    if (host == .linux) if (settings.path(init.environ_map, &settings_path)) |saved|
        environment.apply(.{ .theme = settings.load(io, saved).theme });
    try loop(io, &host, &environment, app, manual_clock);
    if (stopping.isAsked()) farewell(io, &host, &environment, app);
}

test "an app can say that a tick changed nothing" {
    const Plain = struct {};
    const Quiet = struct {
        is_dirty: bool = false,

        pub fn changed(self: *@This()) bool {
            return self.is_dirty;
        }
    };
    var plain: Plain = .{};
    var quiet: Quiet = .{};
    try std.testing.expect(needsFrameAfterTick(&plain) and !needsFrameAfterTick(&quiet));
    quiet.is_dirty = true;
    try std.testing.expect(needsFrameAfterTick(&quiet));
}

test "the environment follows the events" {
    var environment: Environment = .init();
    environment.apply(.{ .battery = 12 });
    environment.apply(.{ .theme = .orange });
    environment.apply(.{ .scale = 2 });
    try std.testing.expectEqual(12, environment.context().status.battery);
    try std.testing.expectEqual(themes.BuiltIn.orange.load().main, environment.context().theme.main);
    try std.testing.expectEqual(2, environment.scale);
}

test "the state is written for a program that starts in front" {
    var environment: Environment = .init();
    environment.apply(.{ .theme = .orange });
    environment.apply(.{ .battery = 12 });
    var buffer: [256]u8 = undefined;
    const lines = environment.stateLines(&buffer);
    try std.testing.expect(std.mem.startsWith(u8, lines, "theme orange\nbattery 12\ncharging off\nplugged off\n"));
    try std.testing.expect(std.mem.endsWith(u8, lines, "scale 1\n"));
}

test "an app that hears each line of the state never sees a battery that charges without a charger" {
    const Watcher = struct {
        calls: usize = 0,
        wrong: usize = 0,
        last: widgets.DeviceStatus = .{},

        pub fn statusChanged(self: *@This(), status: widgets.DeviceStatus) void {
            self.calls += 1;
            if (status.charging and !status.plugged) self.wrong += 1;
            self.last = status;
        }

        pub fn handleKey(_: *@This(), _: events.KeyEvent) Action {
            return .none;
        }

        pub fn render(_: *const @This(), _: *canvases.Canvas, _: Context) void {}
    };
    // A program that starts, one that comes back with an old state, and each way between the three states of the charger.
    const chargers = [_][2]bool{ .{ false, false }, .{ false, true }, .{ true, true } };
    for (chargers) |was| for (chargers) |is| for ([_]bool{ false, true }) |is_unknown| {
        var system: Environment = .init();
        system.status = .{ .battery = 30, .charging = is[0], .plugged = is[1], .battery_unknown = is_unknown };
        var started: Environment = .init();
        started.status = .{ .battery = 82, .charging = was[0], .plugged = was[1] };
        var buffer: [256]u8 = undefined;
        var watcher: Watcher = .{};
        try listenTo(started, system.stateLines(&buffer), &watcher);
        try std.testing.expectEqual(0, watcher.wrong);
        try std.testing.expect(watcher.calls > 1);
        try std.testing.expectEqual(system.status.charging, watcher.last.charging);
        try std.testing.expectEqual(system.status.plugged, watcher.last.plugged);
        try std.testing.expectEqual(is_unknown, watcher.last.battery_unknown);
    };
}

/// An app for the tests of the runtime, which counts what it gets.
const Counter = struct {
    keys: usize = 0,
    ticked_ms: u32 = 0,
    focus: [4]bool = undefined,
    focus_count: usize = 0,

    /// Frames rendered, which the runtime presents each time.
    var frames: usize = 0;

    pub fn handleKey(self: *Counter, _: events.KeyEvent) Action {
        self.keys += 1;
        return .none;
    }

    pub fn render(_: *const Counter, _: *canvases.Canvas, _: Context) void {
        frames += 1;
    }

    pub fn tickInterval(_: *const Counter) ?u32 {
        return 1000;
    }

    pub fn tick(self: *Counter, elapsed_ms: u32) void {
        self.ticked_ms += elapsed_ms;
    }

    pub fn focused(self: *Counter, on: bool) void {
        self.focus[self.focus_count] = on;
        self.focus_count += 1;
    }
};

test "out of the front the app runs on, draws nothing and gets no keys" {
    const io = std.testing.io;
    var directory = std.testing.tmpDir(.{});
    defer directory.cleanup();
    try directory.dir.writeFile(io, .{ .sub_path = "events", .data = "focus off\nkey down a\ntick 1000\nbattery 40\nfocus on\nkey down b\n" });
    const input = try directory.dir.openFile(io, "events", .{});
    defer input.close(io);
    const framebuffer = try directory.dir.createFile(io, "frame", .{ .read = true });
    defer framebuffer.close(io);
    var host: Host = .{ .emulator = .{ .framebuffer = framebuffer, .input = .{ .file = input } } };
    var environment: Environment = .init();
    var counter: Counter = .{};
    Counter.frames = 0;
    try loop(io, &host, &environment, &counter, true);
    // The first frame, then one when it is in front again with the key that came after.
    try std.testing.expectEqual(2, Counter.frames);
    try std.testing.expectEqual(1, counter.keys);
    try std.testing.expectEqual(1000, counter.ticked_ms);
    try std.testing.expectEqual(40, environment.status.battery);
    // It leaves the front once more when its input ends.
    try std.testing.expectEqualSlices(bool, &.{ false, true, false }, counter.focus[0..counter.focus_count]);
}

/// An app that draws the same until B, and writes over the display's first pixel on A.
const Marker = struct {
    is_lit: bool = false,

    var display: std.Io.File = undefined;

    pub fn handleKey(self: *Marker, event: events.KeyEvent) Action {
        if (event.key.character == 'a') display.writePositionalAll(std.testing.io, "??", 0) catch unreachable else self.is_lit = true;
        return .none;
    }

    pub fn render(self: *const Marker, target: *canvases.Canvas, context: Context) void {
        target.clear(if (self.is_lit) context.theme.highlight else context.theme.background);
    }
};

test "a frame that shows what is on the display already isn't sent again" {
    const io = std.testing.io;
    for ([_]struct { []const u8, bool }{ .{ "key down a\nbattery 40\n", true }, .{ "key down a\nkey down b\n", false }, .{ "key down a\nfocus off\nfocus on\n", false } }) |case| {
        var directory = std.testing.tmpDir(.{});
        defer directory.cleanup();
        try directory.dir.writeFile(io, .{ .sub_path = "events", .data = case[0] });
        const input = try directory.dir.openFile(io, "events", .{});
        defer input.close(io);
        Marker.display = try directory.dir.createFile(io, "frame", .{ .read = true });
        defer Marker.display.close(io);
        var host: Host = .{ .emulator = .{ .framebuffer = Marker.display, .input = .{ .file = input } } };
        var environment: Environment = .init();
        var marker: Marker = .{};
        try loop(io, &host, &environment, &marker, true);
        var first: [2]u8 = undefined;
        _ = try Marker.display.readPositionalAll(io, &first, 0);
        try std.testing.expectEqual(case[1], std.mem.eql(u8, "??", &first));
    }
}

/// Runs an app on event lines and returns the last frame it presented.
fn lastFrame(lines: []const u8, shown: *[child.preview_size]u8) !void {
    const io = std.testing.io;
    var directory = std.testing.tmpDir(.{});
    defer directory.cleanup();
    try directory.dir.writeFile(io, .{ .sub_path = "events", .data = lines });
    const input = try directory.dir.openFile(io, "events", .{});
    defer input.close(io);
    const framebuffer = try directory.dir.createFile(io, "frame", .{ .read = true });
    defer framebuffer.close(io);
    var host: Host = .{ .emulator = .{ .framebuffer = framebuffer, .input = .{ .file = input } } };
    var environment: Environment = .init();
    var blank: Blank = .{};
    try loop(io, &host, &environment, &blank, true);
    if (try framebuffer.readPositionalAll(io, shown, 0) != shown.len) return error.ShortFrame;
}

/// An app that draws nothing but the background.
const Blank = struct {
    pub fn handleKey(_: *Blank, _: events.KeyEvent) Action {
        return .none;
    }

    pub fn render(_: *const Blank, target: *canvases.Canvas, context: Context) void {
        target.clear(context.theme.background);
    }
};

test "a new volume or brightness shows a notice over the app for a moment, and a held key's goes first" {
    var plain: [child.preview_size]u8 = undefined;
    var shown: [child.preview_size]u8 = undefined;
    var other: [child.preview_size]u8 = undefined;
    try lastFrame("battery 50\n", &plain);
    try lastFrame("level volume 60\ntick 1499\n", &shown);
    try std.testing.expect(!std.mem.eql(u8, &plain, &shown));
    for ([_][]const u8{ "level volume 70\n", "level muted 60\n", "level brightness 60\n" }) |line| {
        try lastFrame(line, &other);
        try std.testing.expect(!std.mem.eql(u8, &shown, &other));
    }
    // A newer level starts the time over.
    try lastFrame("level volume 50\ntick 1000\nlevel volume 60\ntick 1499\n", &other);
    try std.testing.expectEqualSlices(u8, &shown, &other);
    for ([_][]const u8{ "level volume 60\ntick 1500\n", "level volume 60\nfocus off\nfocus on\n" }) |lines| {
        try lastFrame(lines, &other);
        try std.testing.expectEqualSlices(u8, &plain, &other);
    }
    try lastFrame("hold esc 900\n", &shown);
    try lastFrame("hold esc 900\nlevel volume 60\n", &other);
    try std.testing.expectEqualSlices(u8, &shown, &other);
}

test "an app shows what the system says about the battery, until it says otherwise or the app leaves the front" {
    var plain: [child.preview_size]u8 = undefined;
    var shown: [child.preview_size]u8 = undefined;
    var other: [child.preview_size]u8 = undefined;
    try lastFrame("battery 50\n", &plain);
    try lastFrame("low_battery low\ntick 60000\n", &shown);
    for ([_][]const u8{ "low_battery reminder 15\n", "low_battery count 15\n", "low_battery count 14\n" }) |lines| {
        try lastFrame(lines, &other);
        try std.testing.expect(!std.mem.eql(u8, &plain, &other));
        try std.testing.expect(!std.mem.eql(u8, &shown, &other));
        shown = other;
    }
    // The app doesn't warn by itself: the system knows what was said already.
    for ([_][]const u8{ "battery 3\n", "low_battery low\nlow_battery none\n", "low_battery low\nfocus off\nfocus on\n", "low_battery reminder 15\nkey down enter\n" }) |lines| {
        try lastFrame(lines, &other);
        try std.testing.expectEqualSlices(u8, &plain, &other);
    }
}

test "a held Esc or Tab shows a notice over the app, until it comes up or the app leaves the front" {
    var plain: [child.preview_size]u8 = undefined;
    var early: [child.preview_size]u8 = undefined;
    var late: [child.preview_size]u8 = undefined;
    var after: [child.preview_size]u8 = undefined;
    try lastFrame("battery 50\n", &plain);
    try lastFrame("hold esc 700\n", &early);
    try lastFrame("hold esc 2900\n", &late);
    try std.testing.expect(!std.mem.eql(u8, &plain, &early));
    try std.testing.expect(!std.mem.eql(u8, &early, &late));
    try lastFrame("hold tab 900\nhold off\n", &after);
    try std.testing.expectEqualSlices(u8, &plain, &after);
    try lastFrame("hold esc 2900\nfocus off\nfocus on\n", &after);
    try std.testing.expectEqualSlices(u8, &plain, &after);
}

/// An app whose screen goes back on Esc, as a screen at the root does.
const Leaver = struct {
    keys: usize = 0,

    pub fn handleKey(self: *Leaver, event: events.KeyEvent) Action {
        self.keys += 1;
        return if (event.is(.esc)) .back else .none;
    }

    pub fn render(_: *const Leaver, _: *canvases.Canvas, _: Context) void {}
};

/// An app whose next tick is always due, as when its work takes longer than its interval. It gives up
/// after a number of ticks.
const Busy = struct {
    ticks: usize = 0,
    ticked_ms: u32 = 0,
    /// The ticks before each key.
    seen: [2]usize = undefined,
    keys: usize = 0,

    const most_ticks = 1000;
    var frames: usize = 0;

    pub fn handleKey(self: *Busy, event: events.KeyEvent) Action {
        self.seen[self.keys] = self.ticks;
        self.keys += 1;
        return if (event.is(.esc)) .quit else .none;
    }

    pub fn render(_: *const Busy, _: *canvases.Canvas, _: Context) void {
        frames += 1;
    }

    pub fn tickInterval(_: *const Busy) ?u32 {
        return 0;
    }

    pub fn tick(self: *Busy, elapsed_ms: u32) Action {
        self.ticks += 1;
        self.ticked_ms += elapsed_ms;
        std.testing.io.sleep(.fromMilliseconds(1), .awake) catch {};
        return if (self.ticks == most_ticks) .quit else .none;
    }
};

/// Runs a Busy on event lines that come through a pipe, which stays open.
fn runBusy(busy: *Busy, lines: []const u8) !void {
    const io = std.testing.io;
    var directory = std.testing.tmpDir(.{});
    defer directory.cleanup();
    const framebuffer = try directory.dir.createFile(io, "frame", .{ .read = true });
    defer framebuffer.close(io);
    const ends = try std.Io.Threaded.pipe2(.{});
    const input: std.Io.File = .{ .handle = ends[0], .flags = .{ .nonblocking = false } };
    const writer: std.Io.File = .{ .handle = ends[1], .flags = .{ .nonblocking = false } };
    defer input.close(io);
    defer writer.close(io);
    try writer.writeStreamingAll(io, lines);
    var host: Host = .{ .emulator = .{ .framebuffer = framebuffer, .input = .{ .file = input } } };
    var environment: Environment = .init();
    Busy.frames = 0;
    try loop(io, &host, &environment, busy, false);
}

test "an app whose ticks are always due still gets its keys, its frames and all of its time" {
    if (builtin.os.tag == .windows) return error.SkipZigTest;
    // The keys that wait go before the next tick.
    var busy: Busy = .{};
    try runBusy(&busy, "key down a\nkey down esc\n");
    try std.testing.expectEqual(2, busy.keys);
    try std.testing.expectEqualSlices(usize, &.{ 0, 0 }, &busy.seen);
    // Without a key the ticks go on, each with its frame, and what the work took is in the next one.
    busy = .{ .ticks = Busy.most_ticks - 20 };
    try runBusy(&busy, "");
    try std.testing.expectEqual(20, Busy.frames);
    try std.testing.expect(busy.ticked_ms >= 19);
}

test "a steady interval keeps its schedule while the work fits, and gives no burst after work that doesn't" {
    // How long each tick and its frame take, and when the ticks come.
    const Case = struct { work: []const u16, at: []const i64 };
    for ([_]Case{
        .{ .work = &.{ 12, 12, 30, 12, 12 }, .at = &.{ 33, 66, 99, 132, 165 } },
        // One frame is late, and the next one is on time again.
        .{ .work = &.{ 12, 50, 12, 12 }, .at = &.{ 33, 66, 116, 132 } },
        // Two seconds of work bring one tick, and then the schedule starts over.
        .{ .work = &.{ 12, 2000, 12, 12 }, .at = &.{ 33, 66, 2066, 2099 } },
        // Work that never fits: the ticks follow each other, each with its frame.
        .{ .work = &.{ 40, 40, 40, 40, 40, 40 }, .at = &.{ 33, 73, 113, 153, 193, 233 } },
    }) |case| {
        var pace: Pace = .start(0);
        var now: i64 = 0;
        var total: i64 = 0;
        for (case.work, case.at) |work, at| {
            now += pace.dueIn(33, now);
            try std.testing.expectEqual(at, now);
            total += pace.take(33, now);
            // Nothing of the time is lost.
            try std.testing.expectEqual(now, total);
            now += work;
        }
    }
    // The time that is left of something counts from the last tick, also after a late one.
    var pace: Pace = .start(0);
    _ = pace.take(33, 33);
    _ = pace.take(33, 80);
    try std.testing.expectEqual(500, pace.dueIn(500, 80));
    try std.testing.expectEqual(490, pace.dueIn(500, 90));
}

/// An Io whose clock moves only while somebody sleeps or waits, and then by exactly that time. So a test of times doesn't depend on
/// how busy the computer is. Nothing arrives while it waits.
const StillClock = struct {
    var now_ns: i96 = 0;
    var table: std.Io.VTable = undefined;

    fn pass(timeout: std.Io.Timeout) void {
        switch (timeout) {
            .none => {},
            .duration => |duration| now_ns += duration.raw.nanoseconds,
            .deadline => |deadline| now_ns = @max(now_ns, deadline.raw.nanoseconds),
        }
    }

    fn now(_: ?*anyopaque, _: std.Io.Clock) std.Io.Timestamp {
        return .{ .nanoseconds = now_ns };
    }

    fn sleep(_: ?*anyopaque, timeout: std.Io.Timeout) std.Io.Cancelable!void {
        pass(timeout);
    }

    fn wait(_: ?*anyopaque, _: *std.Io.Batch, timeout: std.Io.Timeout) std.Io.Batch.AwaitConcurrentError!void {
        pass(timeout);
        return error.Timeout;
    }

    /// Starts at 0. All but the time is as in other tests.
    fn start() std.Io {
        now_ns = 0;
        table = std.testing.io.vtable.*;
        table.now = now;
        table.sleep = sleep;
        table.batchAwaitConcurrent = wait;
        return .{ .userdata = std.testing.io.userdata, .vtable = &table };
    }
};

/// An app with a steady interval whose frames take long, for the tests of its pace and its keys.
const Slow = struct {
    /// Its clock, which runSlow gives.
    io: std.Io = undefined,
    draw_ms: i64 = 0,
    key_ms: i64 = 0,
    ends_after: usize,
    ticks: usize = 0,
    keys: usize = 0,
    /// Whether every key came as it was sent: down, then up.
    in_order: bool = true,
    keys_before_tick: usize = 0,
    /// The time from the first tick to the last one, as the loop told it.
    passed_ms: u32 = 0,
    /// When each tick came.
    at: [most_ticks]i64 = @splat(0),

    const most_ticks = 11;
    var frames: usize = 0;

    pub fn handleKey(self: *Slow, event: events.KeyEvent) Action {
        if (event.down != (self.keys % 2 == 0)) self.in_order = false;
        self.keys += 1;
        if (self.key_ms > 0) self.io.sleep(.fromMilliseconds(self.key_ms), .awake) catch {};
        return .none;
    }

    pub fn render(self: *const Slow, target: *canvases.Canvas, _: Context) void {
        // Another frame each time, so that each one is sent.
        frames += 1;
        target.clear(.{ .r = @truncate(frames *% 64), .g = 0, .b = 0 });
        if (self.draw_ms > 0) self.io.sleep(.fromMilliseconds(self.draw_ms), .awake) catch {};
    }

    pub fn tickInterval(_: *const Slow) ?u32 {
        return 40;
    }

    pub fn tick(self: *Slow, elapsed_ms: u32) Action {
        if (self.ticks == 0) self.keys_before_tick = self.keys else self.passed_ms += elapsed_ms;
        self.at[self.ticks] = std.Io.Clock.awake.now(self.io).toMilliseconds();
        self.ticks += 1;
        return if (self.ticks == self.ends_after) .quit else .none;
    }
};

/// Runs a Slow on event lines that all wait when it looks.
fn runSlow(io: std.Io, slow: *Slow, lines: []const u8) !void {
    slow.io = io;
    var directory = std.testing.tmpDir(.{});
    defer directory.cleanup();
    const framebuffer = try directory.dir.createFile(io, "frame", .{ .read = true });
    defer framebuffer.close(io);
    const ends = try std.Io.Threaded.pipe2(.{});
    const input: std.Io.File = .{ .handle = ends[0], .flags = .{ .nonblocking = false } };
    const writer: std.Io.File = .{ .handle = ends[1], .flags = .{ .nonblocking = false } };
    defer input.close(io);
    defer writer.close(io);
    try writer.writeStreamingAll(io, lines);
    var host: Host = .{ .emulator = .{ .framebuffer = framebuffer, .input = .{ .file = input } } };
    var environment: Environment = .init();
    Slow.frames = 0;
    try loop(io, &host, &environment, slow, false);
}

test "the time that a frame takes isn't added to the interval" {
    if (builtin.os.tag == .windows) return error.SkipZigTest;
    for ([_]struct { draw_ms: i64, at: [5]i64 }{
        .{ .draw_ms = 0, .at = .{ 40, 80, 120, 160, 200 } },
        // 40 ms each, and neither 70 nor 80.
        .{ .draw_ms = 30, .at = .{ 40, 80, 120, 160, 200 } },
        // A frame that doesn't fit costs its own time, and nothing on top.
        .{ .draw_ms = 50, .at = .{ 50, 100, 150, 200, 250 } },
    }) |case| {
        var slow: Slow = .{ .draw_ms = case.draw_ms, .ends_after = case.at.len };
        try runSlow(StillClock.start(), &slow, "");
        try std.testing.expectEqualSlices(i64, &case.at, slow.at[0..slow.ticks]);
    }
}

test "a steady interval keeps its time by the clock of the computer too" {
    if (builtin.os.tag == .windows) return error.SkipZigTest;
    var slow: Slow = .{ .draw_ms = 30, .ends_after = Slow.most_ticks };
    try runSlow(std.testing.io, &slow, "");
    // A busy computer is late, which is no mistake of the loop. So only a tick that comes early is a mistake.
    var after: [Slow.most_ticks]i64 = undefined;
    for (&after, slow.at) |*ms, at| ms.* = at - slow.at[0];
    errdefer std.debug.print("Ten intervals of 40 ms took {d} ms. The ticks came after {any} ms.\n", .{ slow.passed_ms, after });
    // The first tick may be late by less than an interval, and the others keep their time all the same.
    try std.testing.expect(slow.passed_ms > 360);
}

test "all keys that wait come in order before the next tick, and take one frame" {
    if (builtin.os.tag == .windows) return error.SkipZigTest;
    // More than one read can take.
    const tap = "key down a\nkey up a\n";
    var taps: [100 * tap.len]u8 = undefined;
    for (&taps, 0..) |*byte, index| byte.* = tap[index % tap.len];
    var slow: Slow = .{ .ends_after = 2 };
    try runSlow(std.testing.io, &slow, &taps);
    try std.testing.expect(slow.in_order);
    try std.testing.expectEqual(200, slow.keys_before_tick);
    try std.testing.expectEqual(2, Slow.frames);
    // Keys that take long don't keep the app from its time and its frames.
    slow = .{ .key_ms = 5, .ends_after = 3 };
    try runSlow(std.testing.io, &slow, &taps);
    try std.testing.expect(slow.in_order);
    try std.testing.expect(slow.keys < 200);
}

/// An app for the tests of the last frame: it shows how many keys came, and ends by itself when its input doesn't.
const Finisher = struct {
    answers: std.Io.File,
    /// What comes with the first frame that shows a key, for an app whose input goes on.
    rest: ?struct { to: std.Io.File, text: []const u8 } = null,
    keys: u8 = 0,
    waited: bool = false,
    /// How often it left the front.
    leaves: usize = 0,

    const tick_ms = 5000;
    var frames: usize = 0;
    var shown_keys: u8 = 0;
    /// An answer to "sync" was there before the frame that it stands for.
    var answered_early = false;

    pub fn focused(self: *Finisher, on: bool) void {
        if (!on) self.leaves += 1;
    }

    pub fn handleKey(self: *Finisher, event: events.KeyEvent) Action {
        self.keys += 1;
        return if (event.is(.esc)) .quit else .none;
    }

    pub fn render(self: *const Finisher, target: *canvases.Canvas, _: Context) void {
        const io = std.testing.io;
        frames += 1;
        if (self.keys > shown_keys and self.answers.length(io) catch unreachable > 0) answered_early = true;
        if (shown_keys == 0 and self.keys > 0) if (self.rest) |rest| rest.to.writeStreamingAll(io, rest.text) catch unreachable;
        shown_keys = self.keys;
        target.clear(.{ .r = 32 * self.keys, .g = 0, .b = 0 });
    }

    pub fn tickInterval(_: *const Finisher) ?u32 {
        return tick_ms;
    }

    pub fn tick(self: *Finisher, _: u32) Action {
        self.waited = true;
        return .quit;
    }
};

/// Runs a Finisher on event lines, and closes its input after them unless something else comes later.
fn finish(finisher: *Finisher, directory: std.Io.Dir, framebuffer: std.Io.File, lines: []const u8, rest: ?[]const u8, manual_clock: bool) !void {
    const io = std.testing.io;
    const ends = try std.Io.Threaded.pipe2(.{});
    const input: std.Io.File = .{ .handle = ends[0], .flags = .{ .nonblocking = false } };
    const writer: std.Io.File = .{ .handle = ends[1], .flags = .{ .nonblocking = false } };
    defer input.close(io);
    try writer.writeStreamingAll(io, lines);
    if (rest == null) writer.close(io);
    defer if (rest != null) writer.close(io);
    const answers = try directory.createFile(io, "answers", .{ .read = true });
    defer answers.close(io);
    answers_to = answers;
    defer answers_to = null;
    var host: Host = .{ .emulator = .{ .framebuffer = framebuffer, .input = .{ .file = input } } };
    var environment: Environment = .init();
    finisher.* = .{ .answers = answers, .rest = if (rest) |text| .{ .to = writer, .text = text } else null };
    Finisher.frames = 0;
    Finisher.shown_keys = 0;
    Finisher.answered_early = false;
    try loop(io, &host, &environment, finisher, manual_clock);
}

test "what the last events changed is on the display when the input ends, and before sync is answered" {
    if (builtin.os.tag == .windows) return error.SkipZigTest;
    const io = std.testing.io;
    const Case = struct { lines: []const u8, keys: u8, answer: []const u8 = "", is_front: bool = true };
    for ([_]Case{
        .{ .lines = "", .keys = 0 },
        .{ .lines = "battery 82\nkey down enter\n", .keys = 1 },
        .{ .lines = "key down 2\nkey up 2\nsync\n", .keys = 2, .answer = "sync 5000\n" },
        // A line that is cut at the end counts for nothing, and takes nothing with it.
        .{ .lines = "key down 2\nkey up 2\nkey do", .keys = 2 },
        // Out of the front the display is another app's.
        .{ .lines = "key down 2\nfocus off\nsync\n", .keys = 1, .answer = "sync 5000\n", .is_front = false },
    }) |case| for ([_]bool{ false, true }) |manual_clock| for ([_]bool{ false, true }) |is_prefilled| {
        var directory = std.testing.tmpDir(.{});
        defer directory.cleanup();
        const size: usize = canvases.width * canvases.height * 2;
        var shown: [size + 1]u8 = undefined;
        const framebuffer = try directory.dir.createFile(io, "frame", .{ .read = true });
        defer framebuffer.close(io);
        if (is_prefilled) try framebuffer.writePositionalAll(io, &@as([size]u8, @splat('Z')), 0);
        var finisher: Finisher = undefined;
        try finish(&finisher, directory.dir, framebuffer, case.lines, null, manual_clock);
        try std.testing.expectEqual(case.keys, finisher.keys);
        try std.testing.expect(!finisher.waited and !Finisher.answered_early);
        // It saves once, whoever says that it leaves.
        try std.testing.expectEqual(1, finisher.leaves);
        var answer: [32]u8 = undefined;
        try std.testing.expectEqualStrings(case.answer, try directory.dir.readFile(io, "answers", &answer));
        const length = try framebuffer.readPositionalAll(io, &shown, 0);
        if (!case.is_front) {
            // A manual clock may show the first frame before the lines are read.
            if (!manual_clock) try std.testing.expectEqual(if (is_prefilled) size else 0, length);
            continue;
        }
        // All that came together takes one frame.
        if (!manual_clock) try std.testing.expectEqual(1, Finisher.frames);
        try std.testing.expectEqual(size, length);
        const wanted = (@as(u16, 32 * case.keys) >> 3) << 11;
        for (0..size / 2) |pixel| try std.testing.expectEqual(wanted, std.mem.readInt(u16, shown[2 * pixel ..][0..2], .little));
    };
}

test "a frame doesn't wait for the rest of a line" {
    if (builtin.os.tag == .windows) return error.SkipZigTest;
    const io = std.testing.io;
    var directory = std.testing.tmpDir(.{});
    defer directory.cleanup();
    const framebuffer = try directory.dir.createFile(io, "frame", .{ .read = true });
    defer framebuffer.close(io);
    var finisher: Finisher = undefined;
    // One read ends with the last whole line, and leaves the part in the pipe. The rest comes only when the key is on the display.
    const read_size = @typeInfo(@FieldType(@import("input.zig").Input, "buffer")).array.len;
    const whole = "key down 2\nbattery 82";
    const padding: [read_size - whole.len - 1]u8 = @splat(' ');
    const started = std.Io.Clock.awake.now(io).toMilliseconds();
    try finish(&finisher, directory.dir, framebuffer, whole ++ padding ++ "\nkey do", "wn esc\n", false);
    try std.testing.expect(std.Io.Clock.awake.now(io).toMilliseconds() - started < Finisher.tick_ms / 2);
    try std.testing.expectEqual(2, finisher.keys);
}

test "back that reaches the runtime ends the app" {
    const io = std.testing.io;
    var directory = std.testing.tmpDir(.{});
    defer directory.cleanup();
    try directory.dir.writeFile(io, .{ .sub_path = "events", .data = "key down a\nkey down esc\nkey down b\n" });
    const input = try directory.dir.openFile(io, "events", .{});
    defer input.close(io);
    const framebuffer = try directory.dir.createFile(io, "frame", .{ .read = true });
    defer framebuffer.close(io);
    var host: Host = .{ .emulator = .{ .framebuffer = framebuffer, .input = .{ .file = input } } };
    var environment: Environment = .init();
    var leaver: Leaver = .{};
    try loop(io, &host, &environment, &leaver, true);
    try std.testing.expectEqual(2, leaver.keys);
}

/// An app for the tests of key ownership, which writes down each key it gets.
const Listener = struct {
    heard: [16]u8 = undefined,
    count: usize = 0,

    /// A key as a letter and its phase: "e+" for a press of Enter, "e=" for a repeat, "e-" for
    /// a release.
    pub fn handleKey(self: *Listener, event: events.KeyEvent) Action {
        self.heard[self.count] = if (event.key == .character) event.key.character else @tagName(event.key.named)[0];
        self.heard[self.count + 1] = switch (event.phase()) {
            .press => '+',
            .repeat => '=',
            .release => '-',
        };
        self.count += 2;
        return .none;
    }

    pub fn render(_: *const Listener, _: *canvases.Canvas, _: Context) void {}
};

/// Runs a Listener on event lines, as the emulator sends them, and returns what it heard.
fn listen(lines: []const u8, listener: anytype) ![]const u8 {
    return listenIn(.init(), lines, listener);
}

fn listenTo(started: Environment, lines: []const u8, listener: anytype) !void {
    const io = std.testing.io;
    var directory = std.testing.tmpDir(.{});
    defer directory.cleanup();
    try directory.dir.writeFile(io, .{ .sub_path = "events", .data = lines });
    const input = try directory.dir.openFile(io, "events", .{});
    defer input.close(io);
    const framebuffer = try directory.dir.createFile(io, "frame", .{ .read = true });
    defer framebuffer.close(io);
    var host: Host = .{ .emulator = .{ .framebuffer = framebuffer, .input = .{ .file = input } } };
    var environment = started;
    try loop(io, &host, &environment, listener, true);
}

fn listenIn(started: Environment, lines: []const u8, listener: anytype) ![]const u8 {
    try listenTo(started, lines, listener);
    return listener.heard[0..listener.count];
}

const orange_keys = "key down a\nkey down mute\nkey up mute\nkey down louder\nkey repeat louder\nkey up louder\nkey down darker\nkey up darker\n";

test "an app hears of the state of the device at the start, and of each change before the next key" {
    const Follower = struct {
        const Follower = @This();

        said: [16]u8 = undefined,
        count: usize = 0,

        fn say(self: *Follower, what: u8) void {
            self.said[self.count] = what;
            self.count += 1;
        }

        pub fn statusChanged(self: *Follower, status: widgets.DeviceStatus) void {
            self.say(if (status.battery_unknown) '?' else if (status.charging) 'c' else '0' + status.battery / 10);
        }

        pub fn handleKey(self: *Follower, event: events.KeyEvent) Action {
            if (event.down) self.say('k');
            return .none;
        }

        pub fn render(_: *const Follower, _: *canvases.Canvas, _: Context) void {}
    };
    var follower: Follower = .{};
    var started: Environment = .init();
    started.status.battery = 80;
    try listenTo(started, "key down a\nkey up a\nbattery 40\nkey down a\nkey up a\nbattery 40\nlow_battery low\ncharging on\nbattery unknown\nkey down a\n", &follower);
    try std.testing.expectEqualStrings("8k4kc?k", follower.said[0..follower.count]);
}

test "an app doesn't get the keys for the volume and the brightness" {
    var listener: Listener = .{};
    try std.testing.expectEqualStrings("a+", try listen(orange_keys, &listener));
}

test "an app that takes the volume keys gets them, but not those for the brightness" {
    var listener: Listener = .{};
    var environment: Environment = .init();
    environment.takes_volume = true;
    try std.testing.expectEqualStrings("a+m+m-l+l=l-", try listenIn(environment, orange_keys, &listener));
}

test "the reminder of the battery takes the keys until Enter, and the other warnings take none" {
    var listener: Listener = .{};
    // The app gets the release of the A, and nothing of the B and of the Enter that closes it.
    try std.testing.expectEqualStrings("a+a-c+", try listen(
        \\key down a
        \\low_battery reminder 15
        \\key up a
        \\key down b
        \\low_battery reminder 14
        \\key up b
        \\key down enter
        \\key repeat enter
        \\key up enter
        \\key down c
        \\
    , &listener));
    listener = .{};
    try std.testing.expectEqualStrings("a+b+", try listen("low_battery low\nkey down a\nlow_battery count 9\nkey down b\n", &listener));
    // The charger or a lower charge ends it while a key is down. Its repeats belong to nobody then.
    for ([_][]const u8{ "low_battery none\n", "low_battery low\n", "low_battery count 15\n" }) |next| {
        var lines: [160]u8 = undefined;
        listener = .{};
        try std.testing.expectEqualStrings("a+a-", try listen(try std.fmt.bufPrint(&lines, "low_battery reminder 6\nkey down x\n{s}key repeat x\nkey repeat x\nkey up x\nkey down a\nkey up a\n", .{next}), &listener));
    }
    // The system says it too, after the app has closed it.
    listener = .{};
    try std.testing.expectEqualStrings("e+e-", try listen("low_battery reminder 15\nkey down enter\nkey up enter\nlow_battery none\nkey down enter\nkey up enter\n", &listener));
}

/// A screen with a question, and a system for the tests of an empty battery: it asks nothing of Linux.
const Asking = struct {
    question: @import("ui/confirmation.zig").Confirmation = .init(.{ .message = "Restart now?", .confirm_label = "Restart", .cancel_label = "Cancel", .default_choice = .cancel }),
    controls: DeviceControls = .{ .io = std.testing.io, .processes = "/nowhere" },
    has_failed: bool = false,
    heard: usize = 0,

    /// Whether the news about Chinese input comes at the same moment as the reason.
    var brings_news = false;

    pub fn deviceControls(self: *Asking) *DeviceControls {
        return &self.controls;
    }

    pub fn batteryEmpty(self: *Asking) bool {
        self.has_failed = true;
        if (brings_news) pinyin.has_news = true;
        return true;
    }

    pub fn coversAdvice(self: *const Asking) bool {
        return self.has_failed;
    }

    pub fn handleKey(self: *Asking, event: events.KeyEvent) Action {
        self.heard += 1;
        if (!self.has_failed) _ = self.question.handleKey(event) else if (event.is(.enter)) self.has_failed = false;
        return .none;
    }

    pub fn view(self: *const Asking, b: @import("ui/ui.zig").screens.Builder) @import("ui/ui.zig").screens.Screen {
        return .{
            .title = "Power",
            .hints = .of(&.{.{ .key = "Esc", .action = "Back" }}),
            .body = b.text(if (self.has_failed) "The emulator doesn't do that." else ""),
            .modal = if (self.has_failed) null else b.dialog(&self.question),
        };
    }
};

/// The last frame of an `Asking` after some lines.
fn lastAsked(lines: []const u8, shown: *[child.preview_size]u8) !Asking {
    const io = std.testing.io;
    var directory = std.testing.tmpDir(.{});
    defer directory.cleanup();
    try directory.dir.writeFile(io, .{ .sub_path = "events", .data = lines });
    const input = try directory.dir.openFile(io, "events", .{});
    defer input.close(io);
    const framebuffer = try directory.dir.createFile(io, "frame", .{ .read = true });
    defer framebuffer.close(io);
    var host: Host = .{ .emulator = .{ .framebuffer = framebuffer, .input = .{ .file = input } } };
    var environment: Environment = .init();
    var asking: Asking = .{};
    try loop(io, &host, &environment, &asking, true);
    if (try framebuffer.readPositionalAll(io, shown, 0) != shown.len) return error.ShortFrame;
    return asking;
}

test "during the count of an empty battery a question can be seen, with the answer that Enter gives" {
    var cancel: [child.preview_size]u8 = undefined;
    var confirm: [child.preview_size]u8 = undefined;
    var back: [child.preview_size]u8 = undefined;
    var without: [child.preview_size]u8 = undefined;
    _ = try lastAsked("battery 3\n", &cancel);
    _ = try lastAsked("battery 3\nkey down right\nkey up right\n", &confirm);
    _ = try lastAsked("battery 3\nkey down right\nkey up right\nkey down left\nkey up left\n", &back);
    try std.testing.expect(!std.mem.eql(u8, &cancel, &confirm));
    try std.testing.expectEqualSlices(u8, &cancel, &back);
    // All but the title bar is as without the count.
    _ = try lastAsked("battery 3\nplugged on\nkey down right\nkey up right\n", &without);
    const bar = canvases.width * widgets.title_bar_height * 2;
    try std.testing.expectEqualSlices(u8, without[bar..], confirm[bar..]);
}

test "a help that is open goes away for the reason why an empty battery turned nothing off, and stays when the charger comes" {
    const open_help = "key down help\nkey up help\n";
    var reason: [child.preview_size]u8 = undefined;
    var shown: [child.preview_size]u8 = undefined;
    var asking = try lastAsked("battery 3\ntick 15000\n", &reason);
    try std.testing.expect(asking.has_failed);
    asking = try lastAsked(open_help ++ "battery 3\ntick 15000\n", &shown);
    try std.testing.expect(asking.has_failed);
    try std.testing.expectEqualSlices(u8, &reason, &shown);
    // The next key is for the reason, but not the rest of one that went down on the help.
    const heard = asking.heard;
    asking = try lastAsked(open_help ++ "key down x\nbattery 3\ntick 15000\nkey repeat x\nkey up x\n", &shown);
    try std.testing.expectEqual(heard, asking.heard);
    asking = try lastAsked(open_help ++ "battery 3\ntick 15000\nkey down enter\n", &shown);
    try std.testing.expectEqual(heard + 1, asking.heard);
    _ = try lastAsked(open_help ++ "battery 82\n", &reason);
    _ = try lastAsked(open_help ++ "battery 3\ntick 14000\nplugged on\nplugged off\nbattery 82\n", &shown);
    try std.testing.expectEqualSlices(u8, &reason, &shown);
}

test "what to install for Chinese input waits for the reason why an empty battery turned nothing off, and comes after it" {
    const expire = "battery 3\ntick 15000\n";
    const close = "key down enter\nkey up enter\n";
    var reason: [child.preview_size]u8 = undefined;
    var notice: [child.preview_size]u8 = undefined;
    var shown: [child.preview_size]u8 = undefined;
    _ = try lastAsked(expire, &reason);
    pinyin.has_news = true;
    try std.testing.expectEqual(0, (try lastAsked("battery 82\n", &notice)).heard);
    defer Asking.brings_news = false;
    for ([_]bool{ false, true }) |at_the_end| {
        Asking.brings_news = at_the_end;
        pinyin.has_news = !at_the_end;
        var asking = try lastAsked(expire, &shown);
        try std.testing.expect(asking.has_failed);
        try std.testing.expectEqualSlices(u8, &reason, &shown);
        // The first Enter closes the reason, and the second one the notice. The app hears nothing of that one.
        pinyin.has_news = !at_the_end;
        asking = try lastAsked(expire ++ close ++ "battery 82\n", &shown);
        try std.testing.expect(!asking.has_failed);
        try std.testing.expectEqualSlices(u8, &notice, &shown);
        const heard = asking.heard;
        try std.testing.expect(heard > 0);
        pinyin.has_news = !at_the_end;
        asking = try lastAsked(expire ++ close ++ close ++ "battery 82\n", &shown);
        try std.testing.expectEqual(heard, asking.heard);
        try std.testing.expect(!std.mem.eql(u8, &notice, &shown));
    }
    Asking.brings_news = false;
    // A key that went down on the notice isn't one for the reason.
    pinyin.has_news = true;
    const asking = try lastAsked("key down x\nbattery 3\ntick 15000\nkey repeat x\nkey up x\n", &shown);
    try std.testing.expectEqual(0, asking.heard);
    try std.testing.expectEqualSlices(u8, &reason, &shown);
    // The charger ends the count, and the notice stays.
    pinyin.has_news = true;
    _ = try lastAsked("battery 3\ntick 14000\nplugged on\nplugged off\nbattery 82\n", &shown);
    try std.testing.expectEqualSlices(u8, &notice, &shown);
}

/// A system for the tests of the orange keys: it owns them, and keeps the levels in memory.
const Owner = struct {
    heard: [32]u8 = undefined,
    count: usize = 0,
    controls: DeviceControls = .{ .io = std.testing.io, .processes = "/nowhere" },
    told: ?events.Level = null,
    leaves: usize = 0,
    empties: usize = 0,
    /// How often it can't ask yet, as while another request is on its way.
    refusals: usize = 0,
    hides: bool = false,

    pub fn handleKey(self: *Owner, event: events.KeyEvent) Action {
        self.heard[self.count] = if (event.key == .character) event.key.character else @tagName(event.key.named)[0];
        self.count += 1;
        return .none;
    }

    pub fn render(_: *const Owner, _: *canvases.Canvas, _: Context) void {}

    pub fn left(self: *Owner, _: child.Leave, _: u32, _: []const child.OpenProgram) void {
        self.leaves += 1;
    }

    pub fn deviceControls(self: *Owner) ?*DeviceControls {
        return &self.controls;
    }

    pub fn levelChanged(self: *Owner, level: events.Level) void {
        self.told = level;
    }

    pub fn batteryEmpty(self: *Owner) bool {
        self.empties += 1;
        return self.empties > self.refusals;
    }

    pub fn hidesBattery(self: *const Owner, _: events.LowBattery) bool {
        return self.hides;
    }
};

test "the system turns the device off once when the count is over, and never on the charger" {
    const Case = struct { lines: []const u8, empties: usize, heard: []const u8 = "" };
    for ([_]Case{
        .{ .lines = "battery 3\ntick 14999\n", .empties = 0 },
        .{ .lines = "battery 3\ntick 15000\ntick 60000\nbattery 2\ntick 60000\n", .empties = 1 },
        .{ .lines = "battery 3\ntick 14000\nplugged on\ntick 60000\n", .empties = 0 },
        .{ .lines = "battery 3\ntick 14000\nbattery 4\ntick 60000\n", .empties = 0 },
        // Enter closes the reminder, and the next key is the app's.
        .{ .lines = "battery 15\nkey down a\nkey up a\nkey down enter\nkey up enter\nkey down b\n", .empties = 0, .heard = "b" },
    }) |case| {
        var owner: Owner = .{};
        try std.testing.expectEqualStrings(case.heard, try listen(case.lines, &owner));
        try std.testing.expectEqual(case.empties, owner.empties);
    }
    // While another request is on its way the count starts over, and the system is told again.
    var busy: Owner = .{ .refusals = 2 };
    _ = try listen("battery 3\ntick 15000\ntick 14999\n", &busy);
    try std.testing.expectEqual(1, busy.empties);
    _ = try listen("battery 3\ntick 15000\ntick 15000\ntick 60000\n", &busy);
    try std.testing.expectEqual(3, busy.empties);
    // A screen that hides the reminder keeps its keys, and the reminder waits.
    var owner: Owner = .{ .hides = true };
    try std.testing.expectEqualStrings("a", try listen("battery 15\nkey down a\n", &owner));
    try std.testing.expectEqual(events.LowBattery{ .reminder = 15 }, owner.controls.battery.warning);
}

/// A system that times Esc and Tab, as Qubix OS does.
const Holder = struct {
    owner: Owner = .{},
    seen: Listener = .{},
    behind: Listener = .{},

    pub fn handleKey(self: *Holder, event: events.KeyEvent) Action {
        return self.seen.handleKey(event);
    }

    pub fn coveredKey(self: *Holder, event: events.KeyEvent) ?Action {
        return self.behind.handleKey(event);
    }

    pub fn render(_: *const Holder, _: *canvases.Canvas, _: Context) void {}

    pub fn deviceControls(self: *Holder) ?*DeviceControls {
        return self.owner.deviceControls();
    }
};

test "a reminder that comes while the system times a held key ends no hold and makes no tap" {
    // The release comes under the reminder, or after it. The A is over at once.
    for ([_][3][]const u8{
        .{ "key down tab\nkey down a\nbattery 15\nkey up tab\nkey up a\n", "t+a+a-", "t-" },
        .{ "key down esc\nbattery 15\nkey down enter\nkey up enter\nkey up esc\nkey down b\n", "e+b+", "e-" },
    }) |case| {
        var holder: Holder = .{};
        try listenTo(.init(), case[0], &holder);
        try std.testing.expectEqualStrings(case[1], holder.seen.heard[0..holder.seen.count]);
        try std.testing.expectEqualStrings(case[2], holder.behind.heard[0..holder.behind.count]);
    }
}

test "the system changes the levels with the orange keys, and still hears them" {
    var owner: Owner = .{};
    try std.testing.expectEqualStrings("ammllldd", try listen(orange_keys, &owner));
    try std.testing.expectEqual(device_controls.Levels{ .volume = 70, .mute = false, .brightness = 60 }, owner.controls.levels);
    try std.testing.expectEqual(events.Level{ .kind = .brightness, .percent = 60 }, owner.told.?);
}

test "with an app in front the system changes the levels, and the app gets them for its notice" {
    if (builtin.os.tag == .windows) return error.SkipZigTest;
    const io = std.testing.io;
    var directory = std.testing.tmpDir(.{});
    defer directory.cleanup();
    var folder_buffer: [std.fs.max_path_bytes]u8 = undefined;
    const folder = folder_buffer[0..try directory.dir.realPathFile(io, ".", &folder_buffer)];
    // A stand-in for an app: it writes down its lines until B comes up, and quits.
    try directory.dir.writeFile(io, .{ .sub_path = "app.sh", .data =
        \\cd "$(dirname "$0")"
        \\echo "keys $QUBIX_VOLUME_KEYS" > "$QUBIX_VOLUME_KEYS.heard"
        \\while read -r line; do
        \\  case "$line" in key*|level*) echo "$line" >> "$QUBIX_VOLUME_KEYS.heard";; esac
        \\  [ "$line" = "key up b" ] && exit 0
        \\done
        \\
    });
    var script_buffer: [std.fs.max_path_bytes]u8 = undefined;
    const script = try std.fmt.bufPrint(&script_buffer, "{s}/app.sh", .{folder});
    const Case = struct { takes_volume: bool, file: []const u8, heard: []const u8, levels: device_controls.Levels };
    for ([_]Case{
        .{
            .takes_volume = false,
            .file = ".heard",
            .heard = "keys \nkey down a\nlevel muted 50\nlevel volume 60\nlevel volume 70\nlevel brightness 60\nkey up b\n",
            .levels = .{ .volume = 70, .mute = false, .brightness = 60 },
        },
        .{
            .takes_volume = true,
            .file = "app.heard",
            .heard = "keys app\nkey down a\nkey down mute\nkey up mute\nkey down louder\nkey repeat louder\nkey up louder\nlevel brightness 60\nkey up b\n",
            .levels = .{ .volume = 50, .mute = false, .brightness = 60 },
        },
    }) |case| {
        const ends = try std.Io.Threaded.pipe2(.{});
        const input: std.Io.File = .{ .handle = ends[0], .flags = .{ .nonblocking = false } };
        const writer: std.Io.File = .{ .handle = ends[1], .flags = .{ .nonblocking = false } };
        defer input.close(io);
        defer writer.close(io);
        try writer.writeStreamingAll(io, orange_keys ++ "key up b\n");
        const framebuffer = try directory.dir.createFile(io, "frame", .{ .read = true });
        defer framebuffer.close(io);
        var map: std.process.Environ.Map = .init(std.testing.allocator);
        defer map.deinit();
        var host: Host = .{ .emulator = .{ .framebuffer = framebuffer, .input = .{ .file = input }, .environment = &map } };
        var environment: Environment = .init();
        var held: HeldKeys = .{};
        var owner: Owner = .{};
        _ = try act(io, &host, &environment, &held, &owner, .{ .open = .{ .path = "/bin/sh", .argument = script, .takes_volume = case.takes_volume } });
        try std.testing.expectEqual(1, owner.leaves);
        try std.testing.expectEqual(case.levels, owner.controls.levels);
        try std.testing.expectEqual(null, map.get("QUBIX_VOLUME_KEYS"));
        var heard: [512]u8 = undefined;
        try std.testing.expectEqualStrings(case.heard, try directory.dir.readFile(io, case.file, &heard));
    }
}

test "the keys for the music reach a program in the background, unless the one in front keeps them" {
    if (builtin.os.tag == .windows) return error.SkipZigTest;
    const io = std.testing.io;
    var directory = std.testing.tmpDir(.{});
    defer directory.cleanup();
    var folder_buffer: [std.fs.max_path_bytes]u8 = undefined;
    const folder = folder_buffer[0..try directory.dir.realPathFile(io, ".", &folder_buffer)];
    // It writes down what it hears about the music, until B comes up or its input ends.
    for ([_][]const u8{ "player", "front" }) |name| {
        var text_buffer: [2 * std.fs.max_path_bytes]u8 = undefined;
        try directory.dir.writeFile(io, .{ .sub_path = name, .data = try std.fmt.bufPrint(&text_buffer,
            \\: > "{s}/{s}.heard"
            \\while read -r line; do
            \\  case "$line" in media*|"key down "*) echo "$line" >> "{s}/{s}.heard";; esac
            \\  [ "$line" = "key up b" ] && exit 0
            \\done
            \\
        , .{ folder, name, folder, name }) });
    }
    const ends = try std.Io.Threaded.pipe2(.{});
    const input: std.Io.File = .{ .handle = ends[0], .flags = .{ .nonblocking = false } };
    const writer: std.Io.File = .{ .handle = ends[1], .flags = .{ .nonblocking = false } };
    defer input.close(io);
    defer writer.close(io);
    const framebuffer = try directory.dir.createFile(io, "frame", .{ .read = true });
    defer framebuffer.close(io);
    var map: std.process.Environ.Map = .init(std.testing.allocator);
    defer map.deinit();
    var host: Host = .{ .emulator = .{ .framebuffer = framebuffer, .input = .{ .file = input }, .environment = &map } };
    var environment: Environment = .init();
    var held: HeldKeys = .{};
    var owner: Owner = .{};
    var buffers: [2][std.fs.max_path_bytes]u8 = undefined;
    const player = try std.fmt.bufPrint(&buffers[0], "{s}/player", .{folder});
    const front = try std.fmt.bufPrint(&buffers[1], "{s}/front", .{folder});
    defer child.endAll(io);
    // In front it gets the key, as every app does.
    try writer.writeStreamingAll(io, "key down play\nkey down fn+tab\n");
    _ = try act(io, &host, &environment, &held, &owner, .{ .open = .{ .path = "/bin/sh", .argument = player, .name = "player", .background = true } });
    for ([_]bool{ false, true }) |keeps| {
        try writer.writeStreamingAll(io, if (keeps) "key down play\nkey up b\n" else "key down next\nkey repeat next\nkey up next\nkey up b\n");
        _ = try act(io, &host, &environment, &held, &owner, .{ .open = .{ .path = "/bin/sh", .argument = front, .name = "front", .takes_volume = keeps } });
        var heard: [128]u8 = undefined;
        try std.testing.expectEqualStrings(if (keeps) "key down play\n" else "key down next\n", try directory.dir.readFile(io, "front.heard", &heard));
    }
    // From Home.
    child.share(io, &host, .{ .key = .{ .key = .{ .named = .previous }, .down = true } }, false);
    child.endAll(io);
    var heard: [128]u8 = undefined;
    try std.testing.expectEqualStrings("key down play\nmedia next\nmedia previous\n", try directory.dir.readFile(io, "player.heard", &heard));
}

test "Fn+J saves the screen of the app in front, and the first key in the dark only wakes the screen" {
    if (builtin.os.tag == .windows) return error.SkipZigTest;
    const io = std.testing.io;
    var directory = std.testing.tmpDir(.{});
    defer directory.cleanup();
    var folder_buffer: [std.fs.max_path_bytes]u8 = undefined;
    const folder = folder_buffer[0..try directory.dir.realPathFile(io, ".", &folder_buffer)];
    try directory.dir.writeFile(io, .{ .sub_path = "app.sh", .data =
        \\cd "$(dirname "$0")"
        \\while read -r line; do
        \\  case "$line" in key*|screenshot*) echo "$line" >> heard;; esac
        \\  [ "$line" = "key up b" ] && exit 0
        \\done
        \\
    });
    try directory.dir.writeFile(io, .{ .sub_path = "max_brightness", .data = "100\n" });
    try directory.dir.writeFile(io, .{ .sub_path = "brightness", .data = "0\n" });
    var script_buffer: [std.fs.max_path_bytes]u8 = undefined;
    const script = try std.fmt.bufPrint(&script_buffer, "{s}/app.sh", .{folder});
    const ends = try std.Io.Threaded.pipe2(.{});
    const input: std.Io.File = .{ .handle = ends[0], .flags = .{ .nonblocking = false } };
    const writer: std.Io.File = .{ .handle = ends[1], .flags = .{ .nonblocking = false } };
    defer input.close(io);
    defer writer.close(io);
    try writer.writeStreamingAll(io, "key down a\nkey up a\nkey down screenshot\nkey up screenshot\nkey down b\nkey up b\n");
    const framebuffer = try directory.dir.createFile(io, "frame", .{ .read = true });
    defer framebuffer.close(io);
    const picture: [child.preview_size]u8 = @splat(0x5A);
    try framebuffer.writePositionalAll(io, &picture, 0);
    var map: std.process.Environ.Map = .init(std.testing.allocator);
    defer map.deinit();
    try map.put("QUBIX_HOME", folder);
    var host: Host = .{ .emulator = .{ .framebuffer = framebuffer, .input = .{ .file = input }, .environment = &map } };
    var environment: Environment = .init();
    var held: HeldKeys = .{};
    var owner: Owner = .{ .controls = .{ .io = io, .backlight = folder, .is_dark = true, .environment = &map, .processes = "/nowhere" } };
    _ = try act(io, &host, &environment, &held, &owner, .{ .open = .{ .path = "/bin/sh", .argument = script } });
    var text: [256]u8 = undefined;
    // The A only turned the backlight on.
    try std.testing.expectEqualStrings("screenshot saved\nkey down b\nkey up b\n", try directory.dir.readFile(io, "heard", &text));
    try std.testing.expect(!std.mem.eql(u8, "0\n", try directory.dir.readFile(io, "brightness", &text)));
    var shots = try directory.dir.openDir(io, "screenshots", .{ .iterate = true });
    defer shots.close(io);
    var entries = shots.iterate();
    try std.testing.expect(std.mem.endsWith(u8, (try entries.next(io)).?.name, ".png"));
    try std.testing.expectEqual(null, try entries.next(io));
}

/// Listeners for the tests of the count, which a tick starts and the next one ends. It takes Esc and Tab behind the count.
const Counted = struct {
    /// The display, as the count has it open.
    display: std.Io.File,
    is_counting: bool = false,
    seen: Listener = .{},
    behind: Listener = .{},

    pub fn handleKey(self: *Counted, event: events.KeyEvent) Action {
        return self.seen.handleKey(event);
    }

    pub fn coveredKey(self: *Counted, event: events.KeyEvent) ?Action {
        if (!event.is(.esc) and !event.is(.tab)) return null;
        return self.behind.handleKey(event);
    }

    pub fn view(_: *const Counted, ui: *Ui) void {
        ui.title("Counted");
        ui.hint("Esc", "Back");
    }

    pub fn tickInterval(_: *const Counted) ?u32 {
        return 1000;
    }

    pub fn tick(self: *Counted, _: u32) void {
        const io = std.testing.io;
        if (self.is_counting) self.display.unlock(io) else std.debug.assert(self.display.tryLock(io, .exclusive) catch false);
        self.is_counting = !self.is_counting;
    }
};

/// A key event as Linux writes it into the keyboard's file, at a time in milliseconds.
fn keyRecord(ms: i64, code: u16, value: i32) [24]u8 {
    var bytes: [24]u8 = undefined;
    std.mem.writeInt(i64, bytes[0..8], @divTrunc(ms, 1000), .little);
    std.mem.writeInt(i64, bytes[8..16], @mod(ms, 1000) * 1000, .little);
    std.mem.writeInt(u16, bytes[16..18], 1, .little);
    std.mem.writeInt(u16, bytes[18..20], code, .little);
    std.mem.writeInt(i32, bytes[20..24], value, .little);
    return bytes;
}

/// The system while it draws the count itself, for the test below. The first tick finds that Linux has refused, after the system was busy.
/// The second one comes when the reason is on the display.
const Refused = struct {
    keys: std.Io.File,
    ticks: usize = 0,
    seen: Listener = .{},
    behind: Listener = .{},

    const enter = 28;
    const letter = 30;
    const esc = 1;

    /// The reason was drawn. A key that comes in that moment was still pressed on the count.
    var is_drawn = false;

    fn send(self: *const Refused, ago_ms: i64, keys: []const struct { u16, i32 }) void {
        const io = std.testing.io;
        const at_ms = std.Io.Clock.real.now(io).toMilliseconds() - ago_ms;
        for (keys) |key| self.keys.writeStreamingAll(io, &keyRecord(at_ms, key[0], key[1])) catch unreachable;
    }

    pub fn isEnding(self: *const Refused) bool {
        return self.ticks == 0;
    }

    pub fn handleKey(self: *Refused, event: events.KeyEvent) Action {
        return self.seen.handleKey(event);
    }

    pub fn coveredKey(self: *Refused, event: events.KeyEvent) ?Action {
        if (!event.is(.esc)) return null;
        return self.behind.handleKey(event);
    }

    pub fn view(self: *const Refused, ui: *Ui) void {
        ui.title(if (self.isEnding()) "Turning Off" else "Refused");
        if (self.isEnding() or is_drawn) return;
        is_drawn = true;
        self.send(0, &.{ .{ enter, 1 }, .{ enter, 0 } });
    }

    pub fn tickInterval(_: *const Refused) ?u32 {
        return 50;
    }

    pub fn tick(self: *Refused, _: u32) void {
        self.ticks += 1;
        switch (self.ticks) {
            1 => self.send(30, &.{ .{ enter, 1 }, .{ enter, 0 }, .{ letter, 1 }, .{ letter, 0 }, .{ esc, 1 }, .{ enter, 1 }, .{ enter, 0 }, .{ letter, 1 } }),
            // The Esc and the A are still down. Then a new Enter comes.
            2 => self.send(0, &.{ .{ esc, 0 }, .{ letter, 2 }, .{ letter, 0 }, .{ enter, 1 }, .{ enter, 0 } }),
            3 => self.keys.close(std.testing.io),
            else => {},
        }
    }
};

/// The same without a key of its own behind the count, as most apps are.
const Deaf = struct {
    counted: Counted,

    pub fn handleKey(self: *Deaf, event: events.KeyEvent) Action {
        return self.counted.handleKey(event);
    }

    pub fn view(self: *const Deaf, ui: *Ui) void {
        self.counted.view(ui);
    }

    pub fn tickInterval(self: *const Deaf) ?u32 {
        return self.counted.tickInterval();
    }

    pub fn tick(self: *Deaf, elapsed_ms: u32) void {
        self.counted.tick(elapsed_ms);
    }
};

test "behind the count a key does nothing but what the app wants of it, and whoever took the press gets the release" {
    if (@import("builtin").os.tag == .windows) return error.SkipZigTest;
    const io = std.testing.io;
    var directory = std.testing.tmpDir(.{});
    defer directory.cleanup();
    try directory.dir.writeFile(io, .{ .sub_path = "frame", .data = "" });
    // The keys, what handleKey gets, and what coveredKey gets. A tick starts and ends the count.
    for ([_][3][]const u8{
        .{ "key down c\nkey repeat c\nkey up c\nkey down esc\nkey up esc\n", "c+c=c-e+e-", "" },
        .{ "tick 1\nkey down c\nkey repeat c\nkey up c\nkey down esc\nkey repeat esc\nkey up esc\ntick 1\nkey down c\n", "c+", "e+e=e-" },
        // It went down before the count: the repeats wait, and the release comes.
        .{ "key down f\ntick 1\nkey repeat f\nkey up f\ntick 1\n", "f+f-", "" },
        .{ "key down f\ntick 1\nkey repeat f\ntick 1\nkey repeat f\nkey up f\n", "f+f=f-", "" },
        .{ "key down esc\ntick 1\nkey repeat esc\nkey up esc\ntick 1\n", "e+e-", "" },
        // It went down behind the count and comes up after it.
        .{ "tick 1\nkey down c\nkey down tab\ntick 1\nkey repeat c\nkey up c\nkey repeat tab\nkey up tab\n", "", "t+t=t-" },
        // The help lies over the app, or opens and closes while the key is down.
        .{ "key down help\nkey up help\ntick 1\nkey down tab\nkey up tab\ntick 1\nkey down x\n", "", "t+t-" },
        .{ "tick 1\nkey down tab\ntick 1\nkey down help\nkey up help\nkey down esc\nkey up esc\nkey up tab\n", "", "t+t-" },
    }) |case| {
        errdefer std.debug.print("{s}\n", .{case[0]});
        try directory.dir.writeFile(io, .{ .sub_path = "keys", .data = case[0] });
        inline for (.{ true, false }) |takes_keys| {
            // Each program opens the display for itself.
            const count = try directory.dir.openFile(io, "frame", .{ .mode = .read_write });
            defer count.close(io);
            const display = try directory.dir.openFile(io, "frame", .{ .mode = .read_write });
            defer display.close(io);
            const keys = try directory.dir.openFile(io, "keys", .{});
            defer keys.close(io);
            var host: Host = .{ .emulator = .{ .framebuffer = display, .input = .{ .file = keys } } };
            var environment: Environment = .init();
            var counted: Counted = .{ .display = count };
            var deaf: Deaf = .{ .counted = .{ .display = count } };
            if (takes_keys) try loop(io, &host, &environment, &counted, true) else try loop(io, &host, &environment, &deaf, true);
            const heard = if (takes_keys) &counted else &deaf.counted;
            try std.testing.expectEqualStrings(case[1], heard.seen.heard[0..heard.seen.count]);
            try std.testing.expectEqualStrings(if (takes_keys) case[2] else "", heard.behind.heard[0..heard.behind.count]);
            // The look at the display doesn't keep it from the next count.
            if (!heard.is_counting) try std.testing.expect(try count.tryLock(io, .exclusive));
        }
    }
}

/// An app that draws, and one last frame when Linux ends it.
const Drawing = struct {
    pub fn handleKey(_: *Drawing, _: events.KeyEvent) Action {
        return .none;
    }

    pub fn view(_: *const Drawing, ui: *Ui) void {
        ui.title("Drawing");
    }

    pub fn stopping(_: *Drawing) void {}
};

test "behind the count no app draws, and its frame comes without a key when the count has gone" {
    if (builtin.os.tag == .windows) return error.SkipZigTest;
    const io = std.testing.io;
    var directory = std.testing.tmpDir(.{});
    defer directory.cleanup();
    const counted = "The count.";
    try directory.dir.writeFile(io, .{ .sub_path = "frame", .data = counted });
    const Counting = struct {
        /// The display, as the count has it open.
        display: std.Io.File,
        /// Closing it ends the app.
        keys: std.Io.File,
        was_alone: bool = false,
        app_came: bool = false,

        fn run(self: *@This()) void {
            defer self.keys.close(io);
            // Some looks of the app at the display.
            io.sleep(.fromMilliseconds(3 * covered_step_ms), .awake) catch {};
            self.was_alone = (self.display.length(io) catch 0) == counted.len;
            self.display.unlock(io);
            for (0..500) |_| {
                self.app_came = (self.display.length(io) catch 0) > counted.len;
                if (self.app_came) return;
                io.sleep(.fromMilliseconds(10), .awake) catch {};
            }
        }
    };
    // Each program opens the display for itself.
    const count = try directory.dir.openFile(io, "frame", .{ .mode = .read_write });
    defer count.close(io);
    const display = try directory.dir.openFile(io, "frame", .{ .mode = .read_write });
    defer display.close(io);
    try std.testing.expect(try count.tryLock(io, .exclusive));
    const ends = try std.Io.Threaded.pipe2(.{});
    const input: std.Io.File = .{ .handle = ends[0], .flags = .{ .nonblocking = false } };
    defer input.close(io);
    var host: Host = .{ .emulator = .{ .framebuffer = display, .input = .{ .file = input } } };
    var environment: Environment = .init();
    var app: Drawing = .{};
    farewell(io, &host, &environment, &app);
    try std.testing.expectEqual(counted.len, try count.length(io));

    var counting: Counting = .{ .display = count, .keys = .{ .handle = ends[1], .flags = .{ .nonblocking = false } } };
    const thread = try std.Thread.spawn(.{}, Counting.run, .{&counting});
    try loop(io, &host, &environment, &app, false);
    thread.join();
    try std.testing.expect(counting.was_alone);
    try std.testing.expect(counting.app_came);
    // The app gives the display back after each frame, also after the last one.
    try std.testing.expect(try count.tryLock(io, .exclusive));
    count.unlock(io);
    try count.setLength(io, 0);
    farewell(io, &host, &environment, &app);
    try std.testing.expect(try count.length(io) > 0);
    try std.testing.expect(try count.tryLock(io, .exclusive));
}

/// A Listener with a screen of the Ui, for the tests of the help. O shows a screen with a help of its own.
const Reader = struct {
    heard: [32]u8 = undefined,
    count: usize = 0,
    ticked_ms: u32 = 0,
    own: bool = false,

    pub fn handleKey(self: *Reader, event: events.KeyEvent) Action {
        self.heard[self.count] = if (event.key == .character) event.key.character else @tagName(event.key.named)[0];
        self.heard[self.count + 1] = switch (event.phase()) {
            .press => '+',
            .repeat => '=',
            .release => '-',
        };
        self.count += 2;
        if (event.down and event.key == .character and event.key.character == 'o') self.own = true;
        if (event.phase() == .press and event.is(.tab)) help_module.open();
        // Space ends the app when it comes up.
        return if (!event.down and event.is(.space)) .quit else .none;
    }

    pub fn view(self: *const Reader, ui: *Ui) void {
        ui.title("Reader");
        ui.hint("Esc", "Back");
        if (self.own) ui.ownHelp();
    }

    pub fn tickInterval(_: *const Reader) ?u32 {
        return 1000;
    }

    pub fn tick(self: *Reader, elapsed_ms: u32) void {
        self.ticked_ms += elapsed_ms;
    }
};

test "Fn+H opens the help once, which takes every key while time goes on, and Esc closes it" {
    var reader: Reader = .{};
    const heard = try listen(
        \\key down a
        \\key down help
        \\key repeat help
        \\key repeat a
        \\key up a
        \\key up help
        \\key down b
        \\tick 1000
        \\key down x
        \\key down esc
        \\key repeat b
        \\key up b
        \\key repeat esc
        \\key up esc
        \\key up x
        \\key down c
        \\key up c
        \\
    , &reader);
    // The release of A comes when the help opens; B, X, Esc and Fn+H belong to the help.
    try std.testing.expectEqualStrings("a+a-c+c-", heard);
    try std.testing.expectEqual(1000, reader.ticked_ms);
}

test "Fn+H closes the help too, and an app can open it with a key of its own" {
    var reader: Reader = .{};
    try std.testing.expectEqualStrings("b+", try listen("key down help\nkey up help\nkey down a\nkey down help\nkey up help\nkey down b\n", &reader));
    reader = .{};
    // Tab opens it, and its release goes to the app, which saw it go down.
    try std.testing.expectEqualStrings("t+t-b+", try listen("key down tab\nkey up tab\nkey down a\nkey down esc\nkey down b\n", &reader));
}

test "a screen with a help of its own gets Fn+H, also when it came just before" {
    var reader: Reader = .{};
    const heard = try listen("key down o\nkey down help\nkey repeat help\nkey up help\nkey down b\n", &reader);
    try std.testing.expectEqualStrings("o+h+h=h-b+", heard);
    // An app that draws every pixel itself gets it too.
    var listener: Listener = .{};
    try std.testing.expectEqualStrings("h+h-a+", try listen("key down help\nkey up help\nkey down a\n", &listener));
}

test "a release that ends the app comes before the help" {
    var reader: Reader = .{};
    try std.testing.expectEqualStrings("s+s-", try listen("key down space\nkey down help\nkey down b\n", &reader));
}

test "a key that went down before the app started gives it no repeat and no release" {
    var listener: Listener = .{};
    // The Enter that opened the app, then a fresh press of its own.
    const heard = try listen("key repeat enter\nkey up enter\nkey down enter\nkey repeat enter\nkey up enter\n", &listener);
    try std.testing.expectEqualStrings("e+e=e-", heard);
}

test "a key held while the app leaves the front is not its own when it comes back" {
    var listener: Listener = .{};
    const heard = try listen("key down a\nfocus off\nkey down b\nfocus on\nkey repeat a\nkey up a\nkey up b\nkey down a\nkey up a\n", &listener);
    try std.testing.expectEqualStrings("a+a+a-", heard);
}

test "a key that comes up on another layer reaches the app as the key that went down" {
    var listener: Listener = .{};
    // Fn goes down while F, L and A are held, and comes up while Z is.
    const heard = try listen("key down f\nkey up up\nkey down l\nkey up pgup\nkey down a\nkey up sym+;\nkey down left\nkey up z\nkey up x\n", &listener);
    try std.testing.expectEqualStrings("f+f-l+l-a+a-l+l-", heard);
}

test "a key that comes up as one of the system's still ends its press, and one of the system's that comes up as a letter reaches no app" {
    var listener: Listener = .{};
    const heard = try listen("key down a\nkey up mute\nkey down d\nkey up louder\nkey down j\nkey up screenshot\nkey down quieter\nkey up s\n", &listener);
    try std.testing.expectEqualStrings("a+a-d+d-j+j-", heard);
}

test "an arrow held since before the app came to the front ends no letter when it comes up" {
    // It went down in the app, or behind it.
    for ([_][]const u8{ "key down up\nfocus off\nfocus on\n", "focus off\nkey down up\nfocus on\n" }, [_][]const u8{ "u+f+f=f-", "f+f=f-" }) |before, wanted| {
        var listener: Listener = .{};
        var lines: [128]u8 = undefined;
        const text = try std.fmt.bufPrint(&lines, "{s}key down f\nkey up up\nkey repeat f\nkey up f\n", .{before});
        try std.testing.expectEqualStrings(wanted, try listen(text, &listener));
    }
}

test "on the device a tapped Esc or Tab reaches an app that the system opened once" {
    if (!@import("linux.zig").has_control) return error.SkipZigTest;
    const io = std.testing.io;
    var directory = std.testing.tmpDir(.{});
    defer directory.cleanup();
    // Taps of Esc and Tab, 30 ms each, as ./qubix key sends them.
    const start_ms = 1_700_000_000_000;
    const records = keyRecord(start_ms, 1, 1) ++ keyRecord(start_ms + 30, 1, 0) ++
        keyRecord(start_ms + 1000, 15, 1) ++ keyRecord(start_ms + 1030, 15, 0);
    try directory.dir.writeFile(io, .{ .sub_path = "keys", .data = &records });
    const keys = try directory.dir.openFile(io, "keys", .{});
    defer keys.close(io);
    const framebuffer = try directory.dir.createFile(io, "frame", .{ .read = true });
    defer framebuffer.close(io);
    // The system's pipe, after it saw the same taps on the keyboard. Its end ends the app.
    const ends = try std.Io.Threaded.pipe2(.{});
    const control: std.Io.File = .{ .handle = ends[0], .flags = .{ .nonblocking = false } };
    defer control.close(io);
    const writer: std.Io.File = .{ .handle = ends[1], .flags = .{ .nonblocking = false } };
    try writer.writeStreamingAll(io, "key down esc\nkey up esc\nkey down tab\nkey up tab\n");
    writer.close(io);
    var host: Host = .{ .linux = .{
        .framebuffer = .{ .file = framebuffer, .stride = canvases.width * 2 },
        .input = .{ .file = keys },
        .decoder = .{ .layout = .device },
        .zone = .utc,
        .control = .{ .file = control },
        .hold_back = .{},
    } };
    // The keys are read before the system's lines, as when they come first.
    _ = try host.linux.input.fill(io, .none);
    var environment: Environment = .init();
    var listener: Listener = .{};
    try loop(io, &host, &environment, &listener, true);
    try std.testing.expectEqualStrings("e+e-t+t-", listener.heard[0..listener.count]);
}

test "on Linux the Enter that closes the reminder reaches nothing behind it, also when the system's line comes first" {
    if (!@import("linux.zig").has_control) return error.SkipZigTest;
    const io = std.testing.io;
    const enter = 28;
    const letter = 30;
    const Record = struct { u16, i32 };
    // The A 60 times, and then Enter.
    var many: [122]Record = undefined;
    for (&many, 0..) |*record, index| record.* = .{ if (index < 120) letter else enter, @intCast((index + 1) % 2) };
    const Case = struct { lines: []const u8, keys: []const Record, heard: []const u8 = "" };
    for ([_]Case{
        // Without a reminder they are the app's.
        .{ .lines = "low_battery low\nlow_battery none\n", .keys = &.{ .{ enter, 1 }, .{ enter, 0 } }, .heard = "e+e-" },
        .{ .lines = "low_battery reminder 15\nlow_battery none\n", .keys = &.{ .{ enter, 1 }, .{ enter, 0 } } },
        // The charge fell on, or another key waits. A held one gives neither repeats nor a release.
        .{ .lines = "low_battery reminder 6\nlow_battery low\n", .keys = &.{ .{ letter, 1 }, .{ letter, 0 }, .{ enter, 1 }, .{ enter, 2 }, .{ enter, 0 } } },
        .{ .lines = "low_battery reminder 15\nlow_battery count 15\n", .keys = &.{ .{ enter, 1 }, .{ enter, 2 } } },
        // More than one read of the keyboard can take.
        .{ .lines = "low_battery reminder 15\nlow_battery none\n", .keys = &many },
        // The Enter comes first, and closes it here. A second one was meant for it too, also when it waits behind many others.
        .{ .lines = "low_battery reminder 15\n", .keys = &.{ .{ enter, 1 }, .{ enter, 0 }, .{ enter, 1 }, .{ enter, 0 } } },
        .{ .lines = "low_battery reminder 15\n", .keys = &.{ .{ enter, 1 }, .{ enter, 0 }, .{ letter, 1 }, .{ letter, 0 }, .{ enter, 1 }, .{ enter, 2 }, .{ enter, 0 } } },
        .{ .lines = "low_battery reminder 15\n", .keys = many[118..122] ++ many[0..118] },
    }) |case| {
        errdefer std.debug.print("{s}\n", .{case.lines});
        var directory = std.testing.tmpDir(.{});
        defer directory.cleanup();
        // Both wait when the app looks: an app that was busy finds them so.
        try directory.dir.writeFile(io, .{ .sub_path = "control", .data = case.lines });
        var records: [128][24]u8 = undefined;
        for (case.keys, records[0..case.keys.len]) |key, *record| record.* = keyRecord(1_700_000_000_000, key[0], key[1]);
        try directory.dir.writeFile(io, .{ .sub_path = "keys", .data = @ptrCast(records[0..case.keys.len]) });
        const control = try directory.dir.openFile(io, "control", .{});
        defer control.close(io);
        const keys = try directory.dir.openFile(io, "keys", .{});
        defer keys.close(io);
        const display = try directory.dir.createFile(io, "frame", .{ .read = true });
        defer display.close(io);
        var host: Host = .{ .linux = .{
            .framebuffer = .{ .file = display, .stride = canvases.width * 2 },
            .input = .{ .file = keys },
            .decoder = .{ .layout = .us },
            .zone = .utc,
            .control = .{ .file = control },
        } };
        // Without this the end of the lines, which ends the app, would come before the keys.
        _ = try host.linux.control.?.fill(io, .none);
        _ = try host.linux.input.fill(io, .none);
        var environment: Environment = .init();
        var listener: Listener = .{};
        try loop(io, &host, &environment, &listener, false);
        try std.testing.expectEqualStrings(case.heard, listener.heard[0..listener.count]);
    }
}

test "a key that went down behind the count does nothing, also when the app was busy until the count had gone" {
    if (!@import("linux.zig").has_control) return error.SkipZigTest;
    const io = std.testing.io;
    const esc = 1;
    const enter = 28;
    const letter = 30;
    var directory = std.testing.tmpDir(.{});
    defer directory.cleanup();
    var folder_buffer: [std.fs.max_path_bytes]u8 = undefined;
    var path_buffer: [std.fs.max_path_bytes]u8 = undefined;
    const path = try std.fmt.bufPrint(&path_buffer, "{s}/frame", .{folder_buffer[0..try directory.dir.realPath(io, &folder_buffer)]});
    var map: std.process.Environ.Map = .init(std.testing.allocator);
    defer map.deinit();
    try map.put("CARDPUTER_FB", path);
    const awake_ms = std.Io.Clock.awake.now(io).toMilliseconds();
    const real_ms = std.Io.Clock.real.now(io).toMilliseconds();
    // A count had the display from 9 until 5 seconds ago, and another one after that, before the app looked again.
    cover.write(io, &map, .{ .from_ms = awake_ms - 9000, .until_ms = awake_ms - 5000 });
    cover.write(io, &map, .{ .from_ms = awake_ms - 1000, .until_ms = awake_ms - 500 });
    var records: [10][24]u8 = undefined;
    // The letter goes down before, and comes up behind it. The Esc is a tap that an app of the system gets at its release.
    for ([_]struct { i64, u16, i32 }{
        .{ -10_000, letter, 1 }, .{ -8000, letter, 0 }, .{ -7000, enter, 1 }, .{ -6900, enter, 0 }, .{ -5100, esc, 1 },
        .{ -4900, esc, 0 },      .{ -3000, esc, 1 },    .{ -2900, esc, 0 },   .{ -2000, enter, 1 }, .{ -1900, enter, 0 },
    }, &records) |key, *record| record.* = keyRecord(real_ms + key[0], key[1], key[2]);
    try directory.dir.writeFile(io, .{ .sub_path = "keys", .data = @ptrCast(&records) });
    const keys = try directory.dir.openFile(io, "keys", .{});
    defer keys.close(io);
    const display = try directory.dir.createFile(io, "frame", .{ .read = true });
    defer display.close(io);
    var host: Host = .{ .linux = .{
        .framebuffer = .{ .file = display, .stride = canvases.width * 2 },
        .input = .{ .file = keys },
        .decoder = .{ .layout = .us },
        .zone = .utc,
        .environment = &map,
        .hold_back = .{},
    } };
    var environment: Environment = .init();
    var listener: Listener = .{};
    try loop(io, &host, &environment, &listener, false);
    try std.testing.expectEqualStrings("a+a-e+e-e+e-", listener.heard[0..listener.count]);
}

test "a key that went down on the system's own count doesn't answer what comes after it" {
    if (!@import("linux.zig").has_control) return error.SkipZigTest;
    const io = std.testing.io;
    var directory = std.testing.tmpDir(.{});
    defer directory.cleanup();
    const ends = try std.Io.Threaded.pipe2(.{});
    const input: std.Io.File = .{ .handle = ends[0], .flags = .{ .nonblocking = false } };
    defer input.close(io);
    const display = try directory.dir.createFile(io, "frame", .{ .read = true });
    defer display.close(io);
    var host: Host = .{ .linux = .{
        .framebuffer = .{ .file = display, .stride = canvases.width * 2 },
        .input = .{ .file = input },
        .decoder = .{ .layout = .us },
        .zone = .utc,
    } };
    var environment: Environment = .init();
    Refused.is_drawn = false;
    var refused: Refused = .{ .keys = .{ .handle = ends[1], .flags = .{ .nonblocking = false } } };
    try loop(io, &host, &environment, &refused, false);
    try std.testing.expectEqualStrings("e+e-", refused.seen.heard[0..refused.seen.count]);
    // Holding Esc works on, so the app hears of it, and of its end.
    try std.testing.expectEqualStrings("e+e-", refused.behind.heard[0..refused.behind.count]);
}

/// An app for the test of view: a title, a line of text and a hint.
const Viewer = struct {
    pub fn handleKey(_: *Viewer, _: events.KeyEvent) Action {
        return .none;
    }

    pub fn view(_: *const Viewer, ui: *Ui) void {
        ui.title("Viewer");
        ui.hint("Esc", "Back");
        ui.add(ui.text("hello").color(.highlight));
    }
};

test "an app with view gets a cleared canvas and the kit's bars" {
    const theme = themes.BuiltIn.default.load();
    var viewer: Viewer = .{};
    canvas.setScale(1);
    canvas.clear(.{ .r = 1, .g = 2, .b = 3 });
    var help: Help = .{};
    help.draw(&viewer, &canvas, .{ .theme = &theme, .status = .{} });
    // The background, the title bar's line, and the text in the content box.
    try std.testing.expectEqual(theme.background, canvas.pixels[2 * canvases.width + 160]);
    try std.testing.expectEqual(theme.main, canvas.pixels[18 * canvases.width + 160]);
    var lit: usize = 0;
    for (24..37) |y| for (4..44) |x| {
        if (std.meta.eql(canvas.pixels[y * canvases.width + x], theme.highlight)) lit += 1;
    };
    try std.testing.expect(lit > 10);
}

test "ending a program that isn't open does nothing" {
    var counter: Counter = .{};
    var host: Host = undefined;
    var environment: Environment = .init();
    var held: HeldKeys = .{};
    try std.testing.expect(!try act(std.testing.io, &host, &environment, &held, &counter, .{ .end = .{ .program = 7 } }));
    try std.testing.expect(!child.endProgram(std.testing.io, 7));
}

/// An app that keeps programs open, for the test of a program opened for an example.
const Keeper = struct {
    reported: ?u32 = null,
    leaves: usize = 0,
    failure: ?child.Failure = null,

    pub fn handleKey(_: *Keeper, _: events.KeyEvent) Action {
        return .none;
    }

    pub fn render(_: *const Keeper, _: *canvases.Canvas, _: Context) void {}

    pub fn left(self: *Keeper, _: child.Leave, _: u32, _: []const child.OpenProgram) void {
        self.leaves += 1;
    }

    pub fn exampleDone(self: *Keeper, id: u32) void {
        self.reported = id;
    }

    pub fn failed(self: *Keeper, failure: child.Failure) void {
        self.failure = failure;
    }
};

test "the app hears of a foreign program that ends with an error at once" {
    if (builtin.os.tag == .windows) return error.SkipZigTest;
    const io = std.testing.io;
    const ends = try std.Io.Threaded.pipe2(.{});
    const input: std.Io.File = .{ .handle = ends[0], .flags = .{ .nonblocking = false } };
    const writer: std.Io.File = .{ .handle = ends[1], .flags = .{ .nonblocking = false } };
    defer input.close(io);
    defer writer.close(io);
    var host: Host = .{ .emulator = .{ .framebuffer = undefined, .input = .{ .file = input } } };
    var environment: Environment = .init();
    var held: HeldKeys = .{};
    var keeper: Keeper = .{};
    _ = try act(io, &host, &environment, &held, &keeper, .{ .open = .{ .path = "/bin/sh", .arguments = &.{ "-c", "exit 1" }, .foreign = true } });
    try std.testing.expectEqual(child.Failure{ .exit = 1 }, keeper.failure.?);
    try std.testing.expectEqual(1, keeper.leaves);
}

test "a program opened for an example gets its name, and its report reaches the app" {
    if (builtin.os.tag == .windows) return error.SkipZigTest;
    const io = std.testing.io;
    var directory = std.testing.tmpDir(.{});
    defer directory.cleanup();
    var folder_buffer: [std.fs.max_path_bytes]u8 = undefined;
    const folder = folder_buffer[0..try directory.dir.realPathFile(io, ".", &folder_buffer)];
    // A stand-in for an app: it answers a sync, and reports only the example of Camera.
    try directory.dir.writeFile(io, .{ .sub_path = "app.sh", .data = "echo sync none\n[ \"$QUBIX_EXAMPLE\" = camera-zoom ] && echo example done\nexit 0\n" });
    var script_buffer: [std.fs.max_path_bytes]u8 = undefined;
    const script = try std.fmt.bufPrint(&script_buffer, "{s}/app.sh", .{folder});
    const forwarded = try directory.dir.createFile(io, "forwarded", .{ .read = true });
    defer forwarded.close(io);
    child.forward_to = forwarded;
    defer child.forward_to = null;

    // No events come while the program runs: the host's input is a pipe that stays open.
    const ends = try std.Io.Threaded.pipe2(.{});
    const input: std.Io.File = .{ .handle = ends[0], .flags = .{ .nonblocking = false } };
    const writer: std.Io.File = .{ .handle = ends[1], .flags = .{ .nonblocking = false } };
    defer input.close(io);
    defer writer.close(io);
    const framebuffer = try directory.dir.createFile(io, "frame", .{ .read = true });
    defer framebuffer.close(io);
    var map: std.process.Environ.Map = .init(std.testing.allocator);
    defer map.deinit();
    var host: Host = .{ .emulator = .{ .framebuffer = framebuffer, .input = .{ .file = input }, .environment = &map } };
    var environment: Environment = .init();

    var keeper: Keeper = .{};
    var held: HeldKeys = .{};
    try std.testing.expect(!try act(io, &host, &environment, &held, &keeper, .{ .open = .{ .path = "/bin/sh", .argument = script, .example = "camera-zoom" } }));
    try std.testing.expectEqual(1, keeper.leaves);
    try std.testing.expect(keeper.reported != null);
    // The example belongs to that program alone.
    try std.testing.expectEqual(null, map.get("QUBIX_EXAMPLE"));

    keeper = .{};
    _ = try act(io, &host, &environment, &held, &keeper, .{ .open = .{ .path = "/bin/sh", .argument = script, .example = "files-rename" } });
    try std.testing.expectEqual(1, keeper.leaves);
    try std.testing.expectEqual(null, keeper.reported);

    // Both answers to sync went on; the report did not.
    var shown: [64]u8 = undefined;
    try std.testing.expectEqualStrings("sync none\nsync none\n", shown[0..try forwarded.readPositionalAll(io, &shown, 0)]);
}

/// An app that shows the list of its programs, for the test below.
const Shown = struct {
    writer: std.Io.File,
    folder: std.Io.Dir,
    program: Program,
    counts: [8]usize = undefined,
    count: usize = 0,
    keys: usize = 0,

    /// The screen was drawn since the program left the front.
    var is_drawn = false;

    pub fn start(self: *Shown) Action {
        return .{ .open = self.program };
    }

    fn note(self: *Shown, open: []const child.OpenProgram) void {
        self.counts[self.count] = open.len;
        self.count += 1;
    }

    pub fn left(self: *Shown, _: child.Leave, _: u32, open: []const child.OpenProgram) void {
        self.note(open);
    }

    pub fn openChanged(self: *Shown, open: []const child.OpenProgram) void {
        self.note(open);
        // The end of its input ends this app, after the key that waits.
        self.writer.close(std.testing.io);
    }

    pub fn showsOpen(_: *const Shown) bool {
        return true;
    }

    pub fn handleKey(self: *Shown, _: events.KeyEvent) Action {
        self.keys += 1;
        return .none;
    }

    pub fn render(self: *const Shown, _: *canvases.Canvas, _: Context) void {
        if (is_drawn) return;
        is_drawn = true;
        const io = std.testing.io;
        // The program ends while the old list shows, and an Enter comes for it.
        self.folder.writeFile(io, .{ .sub_path = "go", .data = "" }) catch unreachable;
        for (0..1000) |_| {
            io.sleep(.fromMilliseconds(10), .awake) catch {};
            self.folder.access(io, "gone", .{}) catch continue;
            break;
        }
        io.sleep(.fromMilliseconds(300), .awake) catch {};
        self.writer.writeStreamingAll(io, "key down enter\n") catch unreachable;
    }
};

test "a program that ends by itself leaves the list at once, and a key that was meant for the old list does nothing" {
    if (!child.can_pause) return error.SkipZigTest;
    const io = std.testing.io;
    var directory = std.testing.tmpDir(.{});
    defer directory.cleanup();
    defer child.endAll(io);
    try directory.dir.writeFile(io, .{ .sub_path = "app.sh", .data = "while [ ! -e go ]; do sleep 0.02; done; echo > gone\n" });
    var folder_buffer: [std.fs.max_path_bytes]u8 = undefined;
    const folder = folder_buffer[0..try directory.dir.realPathFile(io, ".", &folder_buffer)];
    const framebuffer = try directory.dir.createFile(io, "frame", .{ .read = true });
    defer framebuffer.close(io);
    const ends = try std.Io.Threaded.pipe2(.{ .CLOEXEC = true });
    const input: std.Io.File = .{ .handle = ends[0], .flags = .{ .nonblocking = false } };
    defer input.close(io);
    const writer: std.Io.File = .{ .handle = ends[1], .flags = .{ .nonblocking = false } };
    try writer.writeStreamingAll(io, "key down fn+tab\n");
    var host: Host = .{ .emulator = .{ .framebuffer = framebuffer, .input = .{ .file = input } } };
    var environment: Environment = .init();
    Shown.is_drawn = false;
    var shown: Shown = .{ .writer = writer, .folder = directory.dir, .program = .{ .path = "/bin/sh", .argument = "app.sh", .folder = folder, .background = true } };
    try loop(io, &host, &environment, &shown, false);
    try std.testing.expectEqualSlices(usize, &.{ 1, 0 }, shown.counts[0..shown.count]);
    try std.testing.expectEqual(0, shown.keys);
}

test "no other program ends for one that can't start, and the list stays true" {
    if (!child.can_pause) return error.SkipZigTest;
    const io = std.testing.io;
    const Lister = struct {
        open: usize = 0,
        failures: usize = 0,

        pub fn handleKey(_: *@This(), _: events.KeyEvent) Action {
            return .none;
        }

        pub fn left(self: *@This(), _: child.Leave, _: u32, open: []const child.OpenProgram) void {
            self.open = open.len;
        }

        pub fn openChanged(self: *@This(), open: []const child.OpenProgram) void {
            self.open = open.len;
        }

        pub fn failed(self: *@This(), _: child.Failure) void {
            self.failures += 1;
        }
    };
    var directory = std.testing.tmpDir(.{});
    defer directory.cleanup();
    defer child.endAll(io);
    try directory.dir.writeFile(io, .{ .sub_path = "app.sh", .data = "while read -r line; do :; done\n" });
    // It has the permission, and what runs it isn't there.
    try directory.dir.writeFile(io, .{ .sub_path = "broken", .data = "#!/no/such/program\n", .flags = .{ .permissions = .fromMode(0o755) } });
    var folder_buffer: [std.fs.max_path_bytes]u8 = undefined;
    const folder = folder_buffer[0..try directory.dir.realPathFile(io, ".", &folder_buffer)];
    var path_buffer: [std.fs.max_path_bytes]u8 = undefined;
    const broken = try std.fmt.bufPrint(&path_buffer, "{s}/broken", .{folder});
    const framebuffer = try directory.dir.createFile(io, "frame", .{ .read = true });
    defer framebuffer.close(io);
    const ends = try std.Io.Threaded.pipe2(.{ .CLOEXEC = true });
    const input: std.Io.File = .{ .handle = ends[0], .flags = .{ .nonblocking = false } };
    defer input.close(io);
    const writer: std.Io.File = .{ .handle = ends[1], .flags = .{ .nonblocking = false } };
    defer writer.close(io);
    var host: Host = .{ .emulator = .{ .framebuffer = framebuffer, .input = .{ .file = input } } };
    var environment: Environment = .init();
    var held: HeldKeys = .{};
    var lister: Lister = .{};
    for ("12345678", 1..) |*name, count| {
        try writer.writeStreamingAll(io, "key down fn+tab\n");
        _ = try act(io, &host, &environment, &held, &lister, .{ .open = .{ .path = "/bin/sh", .argument = "app.sh", .name = name[0..1], .folder = folder } });
        try std.testing.expectEqual(count, lister.open);
    }
    _ = try act(io, &host, &environment, &held, &lister, .{ .open = .{ .path = broken } });
    try std.testing.expectEqual(1, lister.failures);
    try std.testing.expectEqual(child.max_open, lister.open);
    try std.testing.expectEqual(lister.open, child.list().len);
}
