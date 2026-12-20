//! The system: which screen is shown, and the keys that work on every screen.
//!
//! Esc and Tab do what the stickers on the device say. A tap on Esc goes back, holding it goes
//! home. Holding Tab locks.
//!
//! An installed app runs in front of the system until it quits: its Esc at the top, or holding
//! Esc, brings Home back with the app's tile selected.

const std = @import("std");
const kit = @import("kit");
const App = @import("apps.zig").App;
const Home = @import("home.zig").Home;
const Lock = @import("lock.zig").Lock;
const Search = @import("search.zig").Search;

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

/// The settings file, read again when an app quits, since Settings may have changed the theme.
pub const Saved = struct {
    io: std.Io,
    path: []const u8,
    /// The theme in the file when it was read last. The emulator can choose another one since.
    theme: kit.BuiltInTheme,
};

pub const System = struct {
    home: Home = .{},
    saved: ?Saved = null,
    /// An app to open at once, by name, such as the one `./qubix run` installed.
    open_at_start: ?[]const u8 = null,
    /// What is in front of the home screen.
    screen: union(enum) { home, search: Search, app: App } = .home,
    /// The lock screen covers everything, and what is behind it stays as it was.
    lock: ?Lock = null,
    /// Esc or Tab, as long as it is down.
    held: ?struct { key: kit.NamedKey, time_ms: u32 = 0, is_done: bool = false } = null,

    /// Follows how long Esc and Tab are down. Returns whether the event is only a repeat.
    fn trackHold(self: *System, event: kit.KeyEvent) bool {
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
        self.home = .{ .pages = self.home.pages };
    }

    /// Runs an installed app, or shows the placeholder of a built-in one.
    fn openApp(self: *System, app: App) kit.Action {
        const program = app.program orelse {
            self.screen = .{ .app = app };
            return .none;
        };
        // Home is behind the app, with its tile selected, when the app quits.
        self.screen = .home;
        _ = self.home.select(app.name);
        return .{ .open = .{ .path = program } };
    }

    /// Applies a theme that was changed in Settings, and leaves the theme alone otherwise.
    pub fn resumed(self: *System, environment: *kit.Environment) void {
        const saved = if (self.saved) |*saved| saved else return;
        const theme = kit.settings.load(saved.io, saved.path).theme;
        if (theme == saved.theme) return;
        saved.theme = theme;
        environment.apply(.{ .theme = theme });
    }

    pub fn start(self: *System) kit.Action {
        const name = self.open_at_start orelse return .none;
        if (!self.home.select(name)) {
            std.log.info("no installed app is called {s}", .{name});
            return .none;
        }
        return self.openApp(self.home.pages[self.home.group][self.home.selected]);
    }

    pub fn handleKey(self: *System, event: kit.KeyEvent) kit.Action {
        if (self.trackHold(event)) return .none;
        if (self.lock) |*lock| {
            if (lock.handleKey(event)) self.lock = null;
            return .none;
        }
        if (event.down and event.is(.home)) {
            self.goHome();
            return .none;
        }
        const is_back = event.down and event.is(.esc);
        switch (self.screen) {
            .home => if (event.down and event.is(.space)) {
                self.screen = .{ .search = .{} };
            } else if (self.home.handleKey(event)) |app| {
                return self.openApp(app);
            },
            .search => |*search| if (is_back) {
                self.screen = .home;
            } else if (search.handleKey(event, self.home.pages)) |app| {
                return self.openApp(app);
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
        return interval;
    }

    pub fn tick(self: *System, elapsed_ms: u32) void {
        if (self.lock) |*lock| lock.cube.tick(elapsed_ms);
        const held = if (self.held) |*held| held else return;
        held.time_ms +|= elapsed_ms;
        if (held.is_done or held.time_ms < hold_ms) return;
        held.is_done = true;
        if (self.lock != null) return;
        if (held.key == .tab) self.lock = .{} else self.goHome();
    }

    pub fn render(self: *const System, canvas: *kit.Canvas, context: kit.Context) void {
        canvas.clear(context.theme.background);
        kit.wallpaper.drawDots(canvas, context.theme);
        if (self.lock) |*lock| return lock.render(canvas, context);
        switch (self.screen) {
            .home => self.home.render(canvas, context),
            .search => |*search| search.render(canvas, context, self.home.pages),
            .app => |app| drawPlaceholder(canvas, context, app),
        }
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
    _ = system.handleKey(.{ .key = .{ .character = 'p' }, .down = true });
    const action = system.handleKey(.{ .key = .{ .named = .enter }, .down = true });
    try std.testing.expectEqualStrings("/apps/pet/app", action.open.path);
    try std.testing.expect(system.screen == .home);
    try std.testing.expectEqual(2, system.home.group);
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

var fuzz_canvas: kit.Canvas = .{};

test "random keys, holds and time never break the system" {
    const theme = kit.BuiltInTheme.default.load();
    const context: kit.Context = .{ .theme = &theme, .status = .{} };
    const installed = [_]App{.{ .name = "pet", .program = "/apps/pet/app" }};
    const pages = @import("apps.zig").built_in ++ [_][]const App{&installed};
    var prng: std.Random.DefaultPrng = .init(0x51ab);
    const random = prng.random();
    const named = std.enums.values(kit.NamedKey);
    for (0..20) |_| {
        var system: System = .{ .home = .{ .pages = &pages } };
        for (0..2000) |step| {
            switch (random.uintLessThan(u8, 10)) {
                0...5 => {
                    const key: @FieldType(kit.KeyEvent, "key") = if (random.boolean())
                        .{ .named = named[random.uintLessThan(usize, named.len)] }
                    else
                        .{ .character = random.intRangeAtMost(u8, 32, 126) };
                    _ = system.handleKey(.{ .key = key, .down = random.uintLessThan(u8, 4) != 0, .ctrl = random.uintLessThan(u8, 8) == 0 });
                },
                6...8 => system.tick(random.uintLessThan(u32, 700)),
                else => _ = system.start(),
            }
            // What must hold after anything: the selection is on a tile of a page that exists.
            try std.testing.expect(system.home.group < system.home.pages.len);
            try std.testing.expect(system.home.selected < system.home.pages[system.home.group].len);
            if (step % 50 == 0) system.render(&fuzz_canvas, context);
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

    var system: System = .{ .saved = .{ .io = io, .path = path, .theme = .default } };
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
