//! The home screen: pages of six tiles, one page for each group of apps.

const std = @import("std");
const kit = @import("kit");

const App = struct { icon: kit.Icon, name: []const u8 };

/// These stand in for the real apps until each one is built.
const groups = [_][]const App{
    &.{
        .{ .icon = .settings, .name = "settings" },
        .{ .icon = .files, .name = "files" },
        .{ .icon = .terminal, .name = "terminal" },
        .{ .icon = .network, .name = "network" },
        .{ .icon = .ssh, .name = "ssh" },
        .{ .icon = .keyboard, .name = "keyboard" },
    },
    &.{
        .{ .icon = .gps, .name = "gps" },
        .{ .icon = .messages, .name = "messages" },
        .{ .icon = .listener, .name = "listener" },
        .{ .icon = .nfc, .name = "nfc" },
    },
};

const columns = 3;
const rows = 2;

const Direction = enum { up, down, left, right };

/// The device has no arrow keys of its own: F, X, Z and C carry the arrows.
fn directionOf(press: kit.KeyPress) ?Direction {
    return switch (press.key) {
        .named => |named| switch (named) {
            .up => .up,
            .down => .down,
            .left => .left,
            .right => .right,
            else => null,
        },
        .letter => |letter| switch (letter) {
            'f' => .up,
            'x' => .down,
            'z' => .left,
            'c' => .right,
            else => null,
        },
    };
}

fn tileArea(index: usize) kit.Rect {
    const column: i32 = @intCast(index % columns);
    const row: i32 = @intCast(index / columns);
    return .{ .x = 4 + column * 105, .y = 22 + row * 66, .w = 102, .h = 62 };
}

/// Draws the wallpaper where there are no tiles.
fn drawFreeSpace(screen: *kit.Screen, look: kit.Look, count: usize) void {
    const row_height = kit.parts.middle.h / rows;
    for (0..rows) |row| {
        const used = @min(count -| row * columns, columns);
        if (used == columns) continue;
        const left: i32 = if (used == 0) 0 else 2 + @as(i32, @intCast(used)) * 105;
        const top = kit.parts.middle.y + @as(i32, @intCast(row)) * row_height;
        kit.wallpaper.draw(screen, look.theme, .{ .x = left, .y = top, .w = kit.width - left, .h = row_height });
    }
}

pub const Home = struct {
    group: usize = 0,
    selected: usize = 0,
    /// The app that is open, if any.
    open: ?App = null,

    fn move(self: *Home, direction: Direction) void {
        const count = groups[self.group].len;
        const column = self.selected % columns;
        switch (direction) {
            .up => if (self.selected >= columns) {
                self.selected -= columns;
            },
            .down => if (self.selected + columns < count) {
                self.selected += columns;
            },
            .left => if (column > 0) {
                self.selected -= 1;
            } else if (self.group > 0) {
                self.turnTo(self.group - 1, columns - 1);
            },
            .right => if (column < columns - 1 and self.selected + 1 < count) {
                self.selected += 1;
            } else if (self.group + 1 < groups.len) {
                self.turnTo(self.group + 1, 0);
            },
        }
    }

    /// Goes to another page and stays in the same row, if that page has it.
    fn turnTo(self: *Home, group: usize, column: usize) void {
        const last = groups[group].len - 1;
        const row = self.selected / columns;
        self.group = group;
        self.selected = if (row * columns > last) @min(column, last) else @min(row * columns + column, last);
    }

    pub fn key(self: *Home, press: kit.KeyPress) kit.Next {
        if (!press.down) return .go_on;
        if (self.open != null) {
            if (press.is(.esc) or press.is(.home)) self.open = null;
            return .go_on;
        }
        if (directionOf(press)) |direction| self.move(direction);
        if (press.is(.enter)) self.open = groups[self.group][self.selected];
        return .go_on;
    }

    pub fn draw(self: *const Home, screen: *kit.Screen, look: kit.Look) void {
        screen.clear(look.theme.background);
        kit.wallpaper.dots(screen, look.theme);
        if (self.open) |app| drawPlaceholder(screen, look, app) else self.drawTiles(screen, look);
    }

    fn drawTiles(self: *const Home, screen: *kit.Screen, look: kit.Look) void {
        const apps = groups[self.group];
        drawFreeSpace(screen, look, apps.len);
        for (apps, 0..) |app, index| {
            kit.parts.tile(screen, look.theme, tileArea(index), app.icon, app.name, index == self.selected);
        }
        kit.parts.titleBar(screen, look.theme, "qubix@cp0:~$", look.status);
        kit.parts.hintBar(screen, look.theme, &.{
            .{ .key = "ent", .does = "open" },
            .{ .key = "fxzc", .does = "move" },
        }, .{ .count = groups.len, .current = self.group });
    }
};

/// Shown instead of an app that isn't built yet.
fn drawPlaceholder(screen: *kit.Screen, look: kit.Look, app: App) void {
    kit.wallpaper.draw(screen, look.theme, kit.parts.middle);
    app.icon.draw(screen, 14, 34, look.theme.icon);
    kit.text.write(screen, 14, 72, app.name, look.theme.name);
    kit.text.write(screen, 14, 92, "not built yet", look.theme.text);
    kit.parts.titleBar(screen, look.theme, app.name, look.status);
    kit.parts.hintBar(screen, look.theme, &.{.{ .key = "esc", .does = "back" }}, null);
}

fn typeKeys(home: *Home, keys: []const u8) void {
    for (keys) |letter| _ = home.key(.{ .key = .{ .letter = letter }, .down = true });
}

test "the arrows move between tiles and stop at the edges" {
    var home: Home = .{};
    typeKeys(&home, "zf"); // already at the top left
    try std.testing.expectEqual(0, home.selected);
    typeKeys(&home, "cx");
    try std.testing.expectEqual(4, home.selected);
    typeKeys(&home, "xf");
    try std.testing.expectEqual(1, home.selected);
}

test "the edge leads to the next page and back" {
    var home: Home = .{};
    typeKeys(&home, "xccc"); // down, then right past the last tile
    try std.testing.expectEqual(1, home.group);
    try std.testing.expectEqual(3, home.selected); // the second row again
    typeKeys(&home, "c"); // the last page: stay
    try std.testing.expectEqual(1, home.group);
    typeKeys(&home, "z");
    try std.testing.expectEqual(0, home.group);
    try std.testing.expectEqual(5, home.selected);
}

test "an app opens with enter and closes with esc" {
    var home: Home = .{};
    _ = home.key(.{ .key = .{ .named = .enter }, .down = true });
    try std.testing.expectEqualStrings("settings", home.open.?.name);
    typeKeys(&home, "c"); // the home screen behind it must not move
    try std.testing.expectEqual(0, home.selected);
    _ = home.key(.{ .key = .{ .named = .esc }, .down = true });
    try std.testing.expect(home.open == null);
}

test "letting a key go does nothing" {
    var home: Home = .{};
    _ = home.key(.{ .key = .{ .letter = 'c' }, .down = false });
    try std.testing.expectEqual(0, home.selected);
}
