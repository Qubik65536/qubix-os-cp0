//! The home screen: pages of six tiles, one page for each group of apps.

const std = @import("std");
const kit = @import("kit");
const apps = @import("apps.zig");

const App = apps.App;
const groups = apps.groups;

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

    /// Returns the app to open, if the key opens one.
    pub fn handleKey(self: *Home, event: kit.KeyEvent) ?App {
        if (!event.down) return null;
        if (directionOf(event)) |direction| self.move(direction);
        return if (event.is(.enter)) groups[self.group][self.selected] else null;
    }

    pub fn render(self: *const Home, canvas: *kit.Canvas, context: kit.Context) void {
        const tiles = groups[self.group];
        drawWallpaper(canvas, context, tiles.len);
        for (tiles, 0..) |app, index| {
            kit.widgets.drawTile(canvas, context.theme, tileRect(index), app.icon, app.name, index == self.selected);
        }
        kit.widgets.drawTitleBar(canvas, context.theme, "qubix@cp0:~$", context.status);
        kit.widgets.drawHintBar(canvas, context.theme, &.{
            .{ .key = "ent", .action = "open" },
            .{ .key = "fxzc", .action = "move" },
            .{ .key = "spc", .action = "find" },
        }, .{ .count = groups.len, .current = self.group });
    }
};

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

test "enter opens the selected app" {
    var home: Home = .{};
    pressKeys(&home, "c");
    const app = home.handleKey(.{ .key = .{ .named = .enter }, .down = true });
    try std.testing.expectEqualStrings("files", app.?.name);
}

test "key releases are ignored" {
    var home: Home = .{};
    _ = home.handleKey(.{ .key = .{ .character = 'c' }, .down = false });
    try std.testing.expectEqual(0, home.selected);
}
