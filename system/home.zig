//! The home screen: pages of six tiles, one page for each group of apps.

const std = @import("std");
const kit = @import("kit");

const App = struct { icon: kit.Icon, name: []const u8 };

/// Placeholders until the real apps exist.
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

/// The device has no separate arrow keys: they are printed on F, X, Z and C.
fn directionOf(event: kit.KeyEvent) ?Direction {
    return switch (event.key) {
        .named => |named| switch (named) {
            .up => .up,
            .down => .down,
            .left => .left,
            .right => .right,
            else => null,
        },
        .character => |character| switch (character) {
            'f' => .up,
            'x' => .down,
            'z' => .left,
            'c' => .right,
            else => null,
        },
    };
}

fn tileRect(index: usize) kit.Rect {
    const column: i32 = @intCast(index % columns);
    const row: i32 = @intCast(index / columns);
    return .{ .x = 4 + column * 105, .y = 22 + row * 66, .w = 102, .h = 62 };
}

/// Draws the wallpaper where there are no tiles.
fn drawWallpaper(canvas: *kit.Canvas, context: kit.Context, count: usize) void {
    const row_height = kit.widgets.content.h / rows;
    for (0..rows) |row| {
        const used = @min(count -| row * columns, columns);
        if (used == columns) continue;
        const left: i32 = if (used == 0) 0 else 2 + @as(i32, @intCast(used)) * 105;
        const top = kit.widgets.content.y + @as(i32, @intCast(row)) * row_height;
        kit.wallpaper.draw(canvas, context.theme, .{ .x = left, .y = top, .w = kit.width - left, .h = row_height });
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

    /// Switches to another page and keeps the row, if that page has it.
    fn turnTo(self: *Home, group: usize, column: usize) void {
        const last = groups[group].len - 1;
        const row = self.selected / columns;
        self.group = group;
        self.selected = if (row * columns > last) @min(column, last) else @min(row * columns + column, last);
    }

    pub fn handleKey(self: *Home, event: kit.KeyEvent) kit.Action {
        if (!event.down) return .none;
        if (self.open != null) {
            if (event.is(.esc) or event.is(.home)) self.open = null;
            return .none;
        }
        if (directionOf(event)) |direction| self.move(direction);
        if (event.is(.enter)) self.open = groups[self.group][self.selected];
        return .none;
    }

    pub fn render(self: *const Home, canvas: *kit.Canvas, context: kit.Context) void {
        canvas.clear(context.theme.background);
        kit.wallpaper.drawDots(canvas, context.theme);
        if (self.open) |app| drawPlaceholder(canvas, context, app) else self.drawTiles(canvas, context);
    }

    fn drawTiles(self: *const Home, canvas: *kit.Canvas, context: kit.Context) void {
        const apps = groups[self.group];
        drawWallpaper(canvas, context, apps.len);
        for (apps, 0..) |app, index| {
            kit.widgets.drawTile(canvas, context.theme, tileRect(index), app.icon, app.name, index == self.selected);
        }
        kit.widgets.drawTitleBar(canvas, context.theme, "qubix@cp0:~$", context.status);
        kit.widgets.drawHintBar(canvas, context.theme, &.{
            .{ .key = "ent", .action = "open" },
            .{ .key = "fxzc", .action = "move" },
        }, .{ .count = groups.len, .current = self.group });
    }
};

/// Shown instead of an app that isn't built yet.
fn drawPlaceholder(canvas: *kit.Canvas, context: kit.Context, app: App) void {
    kit.wallpaper.draw(canvas, context.theme, kit.widgets.content);
    app.icon.draw(canvas, 14, 34, context.theme.icon);
    kit.mono.draw(canvas, 14, 72, app.name, context.theme.name);
    kit.mono.draw(canvas, 14, 92, "not built yet", context.theme.text);
    kit.widgets.drawTitleBar(canvas, context.theme, app.name, context.status);
    kit.widgets.drawHintBar(canvas, context.theme, &.{.{ .key = "esc", .action = "back" }}, null);
}

fn pressKeys(home: *Home, keys: []const u8) void {
    for (keys) |letter| _ = home.handleKey(.{ .key = .{ .character = letter }, .down = true });
}

test "the arrows move between tiles and stop at the edges" {
    var home: Home = .{};
    pressKeys(&home, "zf"); // already at the top left
    try std.testing.expectEqual(0, home.selected);
    pressKeys(&home, "cx");
    try std.testing.expectEqual(4, home.selected);
    pressKeys(&home, "xf");
    try std.testing.expectEqual(1, home.selected);
}

test "the edge leads to the next page and back" {
    var home: Home = .{};
    pressKeys(&home, "xccc"); // down, then right past the last tile
    try std.testing.expectEqual(1, home.group);
    try std.testing.expectEqual(3, home.selected); // the second row again
    pressKeys(&home, "c"); // the last page: stay
    try std.testing.expectEqual(1, home.group);
    pressKeys(&home, "z");
    try std.testing.expectEqual(0, home.group);
    try std.testing.expectEqual(5, home.selected);
}

test "an app opens with enter and closes with esc" {
    var home: Home = .{};
    _ = home.handleKey(.{ .key = .{ .named = .enter }, .down = true });
    try std.testing.expectEqualStrings("settings", home.open.?.name);
    pressKeys(&home, "c"); // the home screen behind it must not move
    try std.testing.expectEqual(0, home.selected);
    _ = home.handleKey(.{ .key = .{ .named = .esc }, .down = true });
    try std.testing.expect(home.open == null);
}

test "key releases are ignored" {
    var home: Home = .{};
    _ = home.handleKey(.{ .key = .{ .character = 'c' }, .down = false });
    try std.testing.expectEqual(0, home.selected);
}
