//! The system: which screen is shown, and the keys that work on every screen.
//!
//! Esc and Tab do what the stickers on the device say. A tap on Esc goes back, holding it goes
//! home. Holding Tab locks.

const std = @import("std");
const kit = @import("kit");
const App = @import("apps.zig").App;
const Home = @import("home.zig").Home;
const Lock = @import("lock.zig").Lock;
const Search = @import("search.zig").Search;

/// How long a key must be down to count as held.
const hold_ms = 600;

/// Shown instead of an app that isn't built yet.
fn drawPlaceholder(canvas: *kit.Canvas, context: kit.Context, app: App) void {
    kit.wallpaper.draw(canvas, context.theme, kit.widgets.content);
    app.icon.draw(canvas, 14, 34, context.theme.icon);
    kit.mono.draw(canvas, 14, 72, app.name, context.theme.name);
    kit.mono.draw(canvas, 14, 92, "not built yet", context.theme.text);
    kit.widgets.drawTitleBar(canvas, context.theme, app.name, context.status);
    kit.widgets.drawHintBar(canvas, context.theme, &.{.{ .key = "esc", .action = "back" }}, null);
}

pub const System = struct {
    home: Home = .{},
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
        self.home = .{};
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
                self.screen = .{ .app = app };
            },
            .search => |*search| if (is_back) {
                self.screen = .home;
            } else if (search.handleKey(event)) |app| {
                self.screen = .{ .app = app };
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
            .search => |*search| search.render(canvas, context),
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

test "holding esc goes to the first page" {
    var system: System = .{};
    for (0..3) |_| tap(&system, .right);
    try std.testing.expectEqual(1, system.home.group);
    send(&system, .esc, true);
    system.tick(hold_ms);
    try std.testing.expectEqual(0, system.home.group);
}
