//! The system: which screen is shown, and the keys that work on every screen.
//!
//! Esc and Tab do what the stickers on the device say. A tap on Esc goes back, holding it goes
//! home. Holding Tab locks. Fn+Tab opens the app switcher.
//!
//! An app runs in front of the system. Its Esc at the top quits it, and Home comes back with
//! the app's tile selected. Holding Esc or Tab, or Fn+Tab, pauses it instead: it stays open
//! behind Home, the lock screen or the switcher, and comes back from there. An app that works in
//! the background, such as GPS while it records, keeps running there. Backspace in the switcher
//! closes an app. See kit/child.zig.

const builtin = @import("builtin");
const std = @import("std");
const kit = @import("kit");
const App = @import("apps.zig").App;
const Pages = @import("apps.zig").Pages;
const Home = @import("home.zig").Home;
const Lock = @import("lock.zig").Lock;
const Quick = @import("quick.zig").Quick;
const Search = @import("search.zig").Search;
const switcher = @import("switcher.zig");
const tours = @import("tour.zig");
const walkthroughs = @import("walkthrough.zig");
const Walkthrough = walkthroughs.Walkthrough;

const Switcher = switcher.Switcher;

/// How long a key must be down to count as held.
const hold_ms = kit.hold_ms;

/// Shown instead of an app that isn't built yet.
fn drawPlaceholder(canvas: *kit.Canvas, context: kit.Context, app: App) void {
    kit.wallpaper.draw(canvas, context.theme, kit.widgets.content);
    app.icon.draw(canvas, 14, 34, context.theme.icon);
    kit.mono.draw(canvas, 14, 72, app.name, context.theme.name);
    kit.mono.draw(canvas, 14, 92, "not built yet", context.theme.text);
    kit.widgets.drawTitleBar(canvas, context.theme, app.name, context.status);
    kit.widgets.drawHintBar(canvas, context.theme, &.{.{ .key = "esc", .action = "back" }}, null);
}

/// The app of an open program, found by its path. One that no page has is named after its file.
fn appOf(pages: Pages, path: []const u8) App {
    for (pages) |page| for (page) |app| {
        if (app.program) |program| if (std.mem.eql(u8, program, path)) return app;
    };
    return .{ .name = std.fs.path.basename(path) };
}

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
    /// Reads the installed apps again when an app quits, as the Store may have changed them.
    reload_apps: ?*const fn () @import("apps.zig").Pages = null,
    /// The settings as the file had them when it was read last. The emulator can choose another
    /// theme since.
    values: kit.settings.Values = .{},
    /// An app to open at once, by name, such as the one `./qubix run` installed.
    open_at_start: ?[]const u8 = null,
    /// What is in front of the home screen.
    screen: union(enum) { home, search: Search, app: App } = .home,
    /// Quick Controls cover Home, which stays as it was behind them.
    quick: ?Quick = null,
    /// The app switcher covers the screen, which stays as it was behind it.
    switcher: ?Switcher = null,
    /// The lock screen covers everything, and what is behind it stays as it was.
    lock: ?Lock = null,
    /// The paused program that unlocking brings back.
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

    /// Follows how long Esc and Tab are down. Returns whether the event is only a repeat. With
    /// a modifier they are other keys, such as Ctrl+Tab in Editor.
    fn trackHold(self: *System, event: kit.KeyEvent) bool {
        if (event.ctrl or event.alt or event.function) return false;
        const key: kit.NamedKey = if (event.is(.esc)) .esc else if (event.is(.tab)) .tab else return false;
        const is_held = if (self.held) |held| held.key == key else false;
        if (event.down) {
            if (is_held) return true;
            self.held = .{ .key = key };
        } else if (is_held) self.held = null;
        return false;
    }

    fn goHome(self: *System) void {
        self.screen = .home;
        self.quick = null;
        self.switcher = null;
        self.home = .{ .pages = self.home.pages };
    }

    /// Opens Settings on one setting. Search stays behind it, with its query and selection.
    fn openSetting(self: *System, setting: kit.settings.Setting) kit.Action {
        for (self.home.pages) |page| for (page) |app| {
            if (!std.mem.eql(u8, app.name, "settings")) continue;
            var program = app.launch() orelse {
                self.screen = .{ .app = app };
                return .none;
            };
            program.argument = setting.name();
            return .{ .open = program };
        };
        return .none;
    }

    /// Runs an installed app, or shows the placeholder of a built-in one. An app that is
    /// open already comes back as it was.
    fn openApp(self: *System, app: App) kit.Action {
        const program = app.launch() orelse {
            self.screen = .{ .app = app };
            return .none;
        };
        // Home is behind the app, with its tile selected, when the app quits.
        self.screen = .home;
        _ = self.home.select(app.name);
        return .{ .open = program };
    }

    /// Keeps a change from Quick Controls. A failed save leaves the change on screen.
    fn saveValues(self: *System) void {
        // The browser catalogue runs the system without files.
        if (builtin.os.tag == .freestanding) return;
        const saved = self.saved orelse return;
        kit.settings.save(saved.io, saved.path, &self.values) catch |err| std.log.info("can't save {s}: {t}", .{ saved.path, err });
    }

    /// Reads the settings that an app may have changed. Applies a theme that was changed in
    /// Settings, and leaves the theme alone otherwise.
    pub fn resumed(self: *System, environment: *kit.Environment) void {
        if (self.reload_apps) |reload| self.home.show(reload());
        const saved = self.saved orelse return;
        const values = kit.settings.load(saved.io, saved.path);
        defer self.values = values;
        if (values.theme != self.values.theme) environment.apply(.{ .theme = values.theme });
    }

    /// A program has left the front: it quit, it was closed in the switcher, or a held key or
    /// Fn+Tab took it out of the front.
    pub fn left(self: *System, leave: kit.Leave, id: u32, programs: []const kit.OpenProgram) void {
        self.open_count = programs.len;
        for (programs, self.open[0..programs.len]) |program, *entry| {
            const app = appOf(self.home.pages, program.path);
            entry.* = .{
                .id = program.id,
                .app = app,
                .program = .{ .path = program.path, .argument = program.argument, .background = app.background },
                .task = if (program.argument) |argument| std.fs.path.basename(argument) else "",
                .preview = program.preview,
                .memory_kib = program.memory_kib,
                .running = program.background,
            };
        }
        // The strip follows a program closed in it. Closing the last one leaves it for Home.
        if (self.switcher) |*shown| if (programs.len == 0) {
            self.switcher = null;
            self.screen = .home;
        } else shown.update(self.open[0..self.open_count]);
        switch (leave) {
            .quit => {},
            // The key is still down: its repeats and its release must not act again.
            .home => {
                self.screen = .home;
                self.quick = null;
                self.held = .{ .key = .esc, .time_ms = hold_ms, .is_done = true };
            },
            .lock => {
                self.lock = .{};
                self.locked_over = id;
                self.held = .{ .key = .tab, .time_ms = hold_ms, .is_done = true };
            },
            .switcher => self.switcher = .init(self.open[0..self.open_count], id),
        }
    }

    pub fn start(self: *System) kit.Action {
        const name = self.open_at_start orelse return .none;
        if (!self.home.select(name)) {
            std.log.info("no installed app is called {s}", .{name});
            return .none;
        }
        return self.openApp(self.home.pages[self.home.group][self.home.selected]);
    }

    /// What the examples of the tour need to know about the screens.
    fn facts(self: *const System) tours.Facts {
        const is_clear = self.quick == null and self.switcher == null and self.lock == null;
        var found: tours.Facts = .{
            .on_home = self.screen == .home and is_clear,
            .page = self.home.group,
            .page_count = self.home.pages.len,
            .locked = self.lock != null,
            .in_search = self.screen == .search and is_clear,
        };
        if (found.in_search) {
            var buffer: [@import("search.zig").max_results]@import("search.zig").Result = undefined;
            const results = self.screen.search.matches(self.home.pages, &buffer);
            if (self.screen.search.selected < results.len) found.search_pick = results[self.screen.search.selected].name();
        }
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

    fn follow(self: *System, command: walkthroughs.Command) void {
        self.saveWalkthrough();
        switch (command) {
            .none => {},
            .begin => self.goHome(),
            .close => self.walkthrough = null,
            .home => {
                self.walkthrough = null;
                self.goHome();
            },
        }
    }

    /// Opens the guide when an example is done.
    fn watch(self: *System) void {
        const walkthrough = if (self.walkthrough) |*shown| shown else return;
        if (walkthrough.takesKeys()) return;
        // Esc or Tab may still be down: their release must not act on the guide.
        if (walkthrough.watch(self.facts())) if (self.held) |*held| {
            held.is_done = true;
        };
    }

    /// Keys while the walkthrough is in front. Esc and Tab act when they are released, so that
    /// a hold can be practised.
    fn walkthroughKey(self: *System, walkthrough: *Walkthrough, event: kit.KeyEvent, was_held: bool) kit.Action {
        const is_plain = !event.ctrl and !event.alt and !event.function;
        if (is_plain and (event.is(.esc) or event.is(.tab))) {
            if (event.down or was_held) return .none;
            self.follow(walkthrough.tapped(event.key.named));
            return .none;
        }
        self.follow(walkthrough.handleKey(event));
        return .none;
    }

    pub fn handleKey(self: *System, event: kit.KeyEvent) kit.Action {
        const was_held = if (self.held) |held| held.is_done else false;
        if (self.trackHold(event)) return .none;
        if (self.lock == null) if (self.walkthrough) |*walkthrough| {
            if (walkthrough.takesKeys()) return self.walkthroughKey(walkthrough, event, was_held);
            // An example: Esc on Home opens the guide, and Fn+H its How to.
            const facts_now = self.facts();
            if (event.down and facts_now.on_home and event.is(.esc) and !event.ctrl and !event.alt) {
                walkthrough.pause();
                if (self.held) |*held| held.is_done = true;
                return .none;
            }
            if (event.down and event.is(.help)) {
                walkthrough.help();
                return .none;
            }
        };
        const action = self.handleSystemKey(event);
        self.watch();
        return action;
    }

    fn handleSystemKey(self: *System, event: kit.KeyEvent) kit.Action {
        if (self.lock) |*lock| {
            if (!lock.handleKey(event)) return .none;
            self.lock = null;
            const id = self.locked_over orelse return .none;
            self.locked_over = null;
            for (self.open[0..self.open_count]) |entry| if (entry.id == id) return .{ .open = entry.program };
            return .none;
        }
        if (event.down and event.is(.home)) {
            self.goHome();
            return .none;
        }
        if (event.down and event.function and event.is(.tab)) {
            self.switcher = .init(self.open[0..self.open_count], null);
            return .none;
        }
        if (self.switcher) |*shown| {
            const choice = shown.handleKey(event) orelse return .none;
            switch (choice) {
                // The kit ends it, and `left` gives the strip without it.
                .end => |id| return .{ .end = id },
                .open => |program| {
                    self.switcher = null;
                    return .{ .open = program };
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
            } else if (quick.handleKey(event, &self.values)) self.saveValues();
            return .none;
        }
        switch (self.screen) {
            .home => if (event.down and event.is(.space)) {
                self.screen = .{ .search = .init(self.input_language) };
                // A held Space opens search once and types nothing into it.
                self.screen.search.field.input.holdKey(event.key);
            } else if (event.down and !event.ctrl and !event.alt and event.key == .character and event.key.character == 'd') {
                self.quick = .{};
            } else if (self.home.handleKey(event, &self.values.favourites)) |app| {
                return self.openApp(app);
            },
            // Esc cancels a word being spelled before it leaves search.
            .search => |*search| if (is_back and !search.field.isComposing()) {
                self.screen = .home;
            } else {
                const result = search.handleKey(event, self.home.pages);
                self.input_language = search.field.language();
                if (result) |found| switch (found) {
                    .app => |app| return self.openApp(app),
                    .setting => |setting| return self.openSetting(setting),
                    // Search stays behind the guide, with its query.
                    .guide => |guide| self.walkthrough = if (guide == .tour) .launcherTour() else .keyboardGuide(),
                };
            },
            .app => if (is_back) {
                self.screen = .home;
            },
        }
        return .none;
    }

    pub fn tickInterval(self: *const System) ?u32 {
        var interval: ?u32 = if (self.lock) |lock| lock.cube.tickInterval() else null;
        if (self.held) |held| if (!held.is_done) {
            interval = @min(interval orelse hold_ms, hold_ms -| held.time_ms);
        };
        if (self.walkthrough) |*walkthrough| if (walkthrough.tickInterval()) |wanted| {
            interval = @min(interval orelse wanted, wanted);
        };
        return interval;
    }

    pub fn tick(self: *System, elapsed_ms: u32) void {
        if (self.lock) |*lock| lock.cube.tick(elapsed_ms);
        if (self.walkthrough) |*walkthrough| walkthrough.tick(elapsed_ms);
        const held = if (self.held) |*held| held else return;
        held.time_ms +|= elapsed_ms;
        if (held.is_done or held.time_ms < hold_ms) return;
        held.is_done = true;
        if (self.lock != null) return;
        // In front, the walkthrough decides what a hold does: practice keeps it.
        if (self.walkthrough) |*walkthrough| if (walkthrough.takesKeys() and !(held.key == .tab and walkthrough.allowsLock())) {
            walkthrough.held(held.key);
            return;
        };
        if (held.key == .tab) self.lock = .{} else self.goHome();
        self.watch();
    }

    /// The screens of the system, without the walkthrough.
    fn renderScreens(self: *const System, canvas: *kit.Canvas, context: kit.Context) void {
        canvas.clear(context.theme.background);
        kit.wallpaper.drawDots(canvas, context.theme);
        if (self.switcher) |*shown| return shown.render(canvas, context);
        if (self.quick) |*quick| return quick.render(canvas, context, &self.values);
        switch (self.screen) {
            .home => self.home.render(canvas, context, &self.values.favourites),
            .search => |*search| search.render(canvas, context, self.home.pages, &self.values),
            .app => |app| drawPlaceholder(canvas, context, app),
        }
    }

    pub fn render(self: *const System, canvas: *kit.Canvas, context: kit.Context) void {
        if (self.lock) |*lock| {
            canvas.clear(context.theme.background);
            kit.wallpaper.drawDots(canvas, context.theme);
            return lock.render(canvas, context);
        }
        const walkthrough = if (self.walkthrough) |*shown| shown else return self.renderScreens(canvas, context);
        if (walkthrough.showsSystem()) {
            self.renderScreens(canvas, context);
            var ui: kit.Ui = .begin(canvas, context);
            walkthrough.viewOver(&ui, self.facts());
            ui.end();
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

test "space opens search, and esc goes back" {
    var system: System = .{};
    tap(&system, .space);
    _ = system.handleKey(.{ .key = .{ .character = 'g' }, .down = true });
    tap(&system, .enter);
    try std.testing.expectEqualStrings("gps", system.screen.app.name);
    tap(&system, .esc);
    try std.testing.expect(system.screen == .home);
}

test "a tap on tab does nothing, holding it locks" {
    var system: System = .{};
    try std.testing.expect(system.tickInterval() == null); // nothing to wait for
    send(&system, .tab, true);
    system.tick(hold_ms - 1);
    send(&system, .tab, false);
    system.tick(hold_ms);
    try std.testing.expect(system.lock == null);

    send(&system, .tab, true);
    try std.testing.expectEqual(hold_ms, system.tickInterval().?);
    send(&system, .tab, true); // the repeats of a held key don't start over
    system.tick(hold_ms);
    try std.testing.expect(system.lock != null);
}

test "the tab that locks doesn't unlock" {
    var system: System = .{};
    send(&system, .tab, true);
    system.tick(hold_ms);
    send(&system, .tab, true); // still held
    tap(&system, .enter);
    try std.testing.expect(system.lock != null);
    send(&system, .tab, false);
    tap(&system, .tab);
    tap(&system, .enter);
    try std.testing.expect(system.lock == null);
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
    const pages = @import("apps.zig").built_in ++ [_][]const App{&installed};
    var system: System = .{ .home = .{ .pages = &pages } };
    tap(&system, .space);
    for ("pet") |character| _ = system.handleKey(.{ .key = .{ .character = character }, .down = true });
    const action = system.handleKey(.{ .key = .{ .named = .enter }, .down = true });
    try std.testing.expectEqualStrings("/apps/pet/app", action.open.path);
    try std.testing.expect(system.screen == .home);
    try std.testing.expectEqual(@import("apps.zig").built_in.len, system.home.group);
}

test "an app can be opened at start" {
    const installed = [_]App{.{ .name = "pet", .program = "/apps/pet/app" }};
    const pages = @import("apps.zig").built_in ++ [_][]const App{&installed};
    var system: System = .{ .home = .{ .pages = &pages }, .open_at_start = "pet" };
    try std.testing.expectEqualStrings("/apps/pet/app", system.start().open.path);
    system.open_at_start = "missing";
    try std.testing.expect(system.start() == .none);
}

test "holding esc goes to the first page" {
    var system: System = .{};
    for (0..3) |_| tap(&system, .right);
    try std.testing.expectEqual(1, system.home.group);
    send(&system, .esc, true);
    system.tick(hold_ms);
    try std.testing.expectEqual(0, system.home.group);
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
    const first = [_]App{.{ .icon = .settings, .name = "settings", .program = "/bin/qubix-settings" }};
    const pages = [_][]const App{&first};
    var system: System = .{ .home = .{ .pages = &pages } };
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
    send(&system, .tab, true); // the repeat of the held Tab doesn't count
    tap(&system, .enter);
    try std.testing.expect(system.lock != null);
    send(&system, .tab, false);
    tap(&system, .tab);
    const action = system.handleKey(.{ .key = .{ .named = .enter }, .down = true });
    try std.testing.expectEqualStrings("/bin/qubix-settings", action.open.path);
    try std.testing.expectEqualStrings("screen-timeout", action.open.argument.?);
    try std.testing.expect(system.lock == null);
}

test "holding esc over an app goes home and keeps it open" {
    var system: System = .{};
    tap(&system, .space);
    system.left(.home, 1, &open_programs);
    try std.testing.expect(system.screen == .home);
    send(&system, .esc, true); // still held
    send(&system, .esc, false);
    try std.testing.expectEqual(2, system.open_count);
}

test "fn+tab over an app opens the switcher on it, and esc returns to it" {
    const installed = [_]App{.{ .name = "pet", .program = "/apps/pet/app" }};
    const pages = @import("apps.zig").built_in ++ [_][]const App{&installed};
    var system: System = .{ .home = .{ .pages = &pages } };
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
    try std.testing.expectEqual(4, system.handleKey(backspace).end);
    // The kit ends it, and says which programs are still open.
    system.left(.quit, 4, open_programs[0..1]);
    try std.testing.expectEqual(1, system.switcher.?.count);
    try std.testing.expectEqual(1, system.switcher.?.entries[0].id);
    try std.testing.expectEqual(1, system.handleKey(backspace).end);
    system.left(.quit, 1, &.{});
    try std.testing.expect(system.switcher == null and system.screen == .home);
}

test "an app that works in the background opens as one, and the switcher marks it running" {
    const first = [_]App{.{ .icon = .gps, .name = "gps", .program = "/bin/qubix-gps", .background = true }};
    const pages = [_][]const App{&first};
    var system: System = .{ .home = .{ .pages = &pages } };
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
    try std.testing.expect(system.home.group < system.home.pages.len);
    try std.testing.expect(system.home.selected < system.home.pages[system.home.group].len);
    // Values stay in range, and the panel shows six different controls.
    const values = system.values;
    try std.testing.expect(values.brightness >= kit.settings.min_brightness and values.brightness <= 100 and values.brightness % 10 == 0);
    try std.testing.expect(values.volume <= 100 and values.volume % 10 == 0);
    for (values.quick_controls[0..kit.settings.panel_rows], 0..) |control, index| {
        for (values.quick_controls[0..index]) |other| try std.testing.expect(control != other);
    }
    if (system.quick) |quick| try std.testing.expect(quick.selected < kit.settings.panel_rows);
    if (system.switcher) |shown| {
        try std.testing.expect(shown.count == 0 or shown.selected < shown.count);
        // The strip shows the programs that are open, also after one was closed in it.
        try std.testing.expectEqual(system.open_count, shown.count);
    }
    if (system.screen == .search) {
        var buffer: [@import("search.zig").max_results]@import("search.zig").Result = undefined;
        const count = system.screen.search.matches(system.home.pages, &buffer).len;
        try std.testing.expect(system.screen.search.selected < @max(count, 1));
    }
}

/// Esc leads Home from anywhere but the lock screen: a few taps at most.
fn expectEscLeadsHome(system: *const System) !void {
    if (system.lock != null) return;
    var copy = system.*;
    copy.held = null;
    for (0..3) |_| tap(&copy, .esc);
    try std.testing.expect(copy.screen == .home and copy.quick == null and copy.switcher == null);
}

test "random keys, holds, programs and time never break the system" {
    const theme = kit.BuiltInTheme.default.load();
    const context: kit.Context = .{ .theme = &theme, .status = .{} };
    const installed = [_]App{.{ .name = "pet", .program = "/apps/pet/app" }};
    const pages = @import("apps.zig").built_in ++ [_][]const App{&installed};
    var prng: std.Random.DefaultPrng = .init(0x51ab);
    const random = prng.random();
    const named = std.enums.values(kit.NamedKey);
    const leaves = std.enums.values(kit.Leave);
    for (0..20) |_| {
        var system: System = .{ .home = .{ .pages = &pages } };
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
                    else
                        .{ .character = random.intRangeAtMost(u8, 32, 126) };
                    event = .{ .key = key, .down = random.uintLessThan(u8, 4) != 0, .ctrl = random.uintLessThan(u8, 8) == 0, .function = random.uintLessThan(u8, 10) == 0 };
                    const action = system.handleKey(event.?);
                    // As the kit does: end the program, then say which are open.
                    if (action == .end) for (programs[0..program_count], 0..) |program, index| {
                        if (program.id != action.end) continue;
                        std.mem.copyForwards(kit.OpenProgram, programs[index .. program_count - 1], programs[index + 1 .. program_count]);
                        program_count -= 1;
                        system.left(.quit, action.end, programs[0..program_count]);
                        for (system.open[0..system.open_count]) |entry| try std.testing.expect(entry.id != action.end);
                        break;
                    };
                },
                6...8 => system.tick(random.uintLessThan(u32, 700)),
                9 => {
                    program_count = random.uintAtMost(usize, fuzz_programs.len);
                    @memcpy(programs[0..program_count], fuzz_programs[0..program_count]);
                    system.left(leaves[random.uintLessThan(usize, leaves.len)], random.intRangeAtMost(u32, 1, 6), programs[0..program_count]);
                },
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

/// A tap of Esc or Tab, short enough not to count as held.
fn tapShort(system: *System, named: kit.NamedKey) void {
    send(system, named, true);
    system.tick(hold_ms / 2);
    send(system, named, false);
}

fn holdKey(system: *System, named: kit.NamedKey) void {
    send(system, named, true);
    system.tick(hold_ms);
    send(system, named, true); // a repeat
    send(system, named, false);
}

fn typeAll(system: *System, text: []const u8) void {
    for (text) |character| _ = press(system, character);
}

test "first launch: the greeting, the five lessons with held keys kept inside, then the offer" {
    var system: System = .{ .walkthrough = Walkthrough.atLaunch(.{}, false, null) };
    typeAll(&system, "hi");
    tap(&system, .enter);
    typeAll(&system, "abc");
    tap(&system, .enter);
    typeAll(&system, "A");
    tap(&system, .enter);
    typeAll(&system, "!@#");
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
    try std.testing.expectEqual(0, system.home.selected);
    tapShort(&system, .esc);
    try std.testing.expect(system.walkthrough == null and system.screen == .home);
    _ = press(&system, 'c');
    try std.testing.expectEqual(1, system.home.selected);
}

test "the tour's examples run on the real Home, lock screen and Search" {
    var system: System = .{ .walkthrough = Walkthrough.atLaunch(.{ .greeted = true }, false, null) };
    tap(&system, .enter);
    _ = press(&system, '0');
    // Turn the page: three times C on Home opens the guide, which ignores a quick Enter.
    for (0..2) |_| _ = press(&system, 'c');
    try std.testing.expect(!system.walkthrough.?.takesKeys());
    _ = press(&system, 'c');
    try std.testing.expect(system.walkthrough.?.takesKeys());
    tap(&system, .enter);
    try std.testing.expect(system.walkthrough.?.tour.screen == .card);
    // Esc resumes on page two, and the example doesn't interrupt again.
    tapShort(&system, .esc);
    try std.testing.expectEqual(1, system.home.group);
    _ = press(&system, 'z');
    _ = press(&system, 'c');
    try std.testing.expect(!system.walkthrough.?.takesKeys());
    // Esc on Home: the guide again, then Enter for the next example, which starts on page one.
    send(&system, .esc, true);
    send(&system, .esc, false);
    system.tick(tours.settle_ms);
    tap(&system, .enter);
    try std.testing.expectEqual(0, system.home.group);
    // Lock and unlock.
    send(&system, .tab, true);
    system.tick(hold_ms);
    send(&system, .tab, false);
    try std.testing.expect(system.lock != null);
    tap(&system, .tab);
    tap(&system, .enter);
    try std.testing.expect(system.walkthrough.?.tour.screen == .card);
    system.tick(tours.settle_ms);
    tap(&system, .enter);
    // Find SSH.
    tap(&system, .space);
    typeAll(&system, "ssh");
    try std.testing.expect(system.walkthrough.?.tour.screen == .card);
    system.tick(tours.settle_ms);
    tap(&system, .enter);
    // The halfway break, then the finale and the summary, which leaves for Home.
    try std.testing.expect(system.walkthrough.?.stage.typing.beat == .halfway);
    _ = press(&system, 'Q');
    tap(&system, .enter);
    typeAll(&system, "Hi Qubix!");
    tap(&system, .enter);
    try std.testing.expect(system.walkthrough.?.tour.screen == .summary);
    tap(&system, .enter);
    try std.testing.expect(system.walkthrough == null and system.screen == .home);
}

test "search replays the keyboard guide, and search is still there after it" {
    var system: System = .{};
    tap(&system, .space);
    typeAll(&system, "guide");
    tap(&system, .enter);
    try std.testing.expect(system.walkthrough.?.stage == .lessons);
    _ = press(&system, '0');
    try std.testing.expect(system.walkthrough == null);
    try std.testing.expectEqualStrings("guide", system.screen.search.query());
}

test "random keys and time never break the walkthrough" {
    const theme = kit.BuiltInTheme.default.load();
    const context: kit.Context = .{ .theme = &theme, .status = .{} };
    var prng: std.Random.DefaultPrng = .init(0x7a1c);
    const random = prng.random();
    const named = std.enums.values(kit.NamedKey);
    for (0..20) |_| {
        var system: System = .{ .walkthrough = Walkthrough.atLaunch(.{ .greeted = random.boolean() }, random.boolean(), null) };
        for (0..2000) |step| {
            switch (random.uintLessThan(u8, 10)) {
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
