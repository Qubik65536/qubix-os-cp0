//! The home screen: pages of six tiles, one page for each group of apps.

const std = @import("std");
const kit = @import("kit");
const apps = @import("apps.zig");

const App = apps.App;

const columns = 3;
const rows = 2;
const Favourite = kit.settings.Favourite;
const favourite_keys = kit.settings.favourite_keys;

/// The title without a device to ask, as in the emulator and the browser.
const sample_prompt = "qubix@cp0:~$";
/// Linux's longest user name and host name, and the rest of the prompt.
pub const max_prompt = 32 + 64 + 4;

const badge_width = 16;
const badge_height = 15;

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

/// The tile that a key from 1 to 6 opens: left to right across the top row, then the bottom row.
fn positionOf(character: u8) ?usize {
    return if (character >= '1' and character <= '0' + apps.per_page) character - '1' else null;
}

/// The favourite slot of a key from 7 to 0.
fn favouriteOf(character: u8) ?usize {
    return std.mem.indexOfScalar(u8, favourite_keys, character);
}

const hints = [_]kit.widgets.Hint{
    .{ .key = "ent", .action = "open" },
    .{ .key = "fxzc", .action = "move" },
    .{ .key = "spc", .action = "find" },
};

/// The keys of Home that only the help lists.
const others = [_]kit.widgets.Hint{
    .{ .key = "1-6", .action = "open a tile" },
    .{ .key = "7-0", .action = "open a favourite" },
    .{ .key = "d", .action = "quick controls" },
};

/// The keys that work on every screen of the system but the lock screen, for the help of each.
pub const everywhere = [_]kit.widgets.Hint{
    .{ .key = "fn+tab", .action = "open apps" },
    .{ .key = "hold esc", .action = "home" },
    .{ .key = "hold tab", .action = "lock" },
};

/// The user and the name of the device as a shell's prompt shows them, the title of Home. With
/// long names the folder goes first, so that more of the names shows.
pub fn promptOf(user: []const u8, host: []const u8, buffer: *[max_prompt]u8) []const u8 {
    const full = std.fmt.bufPrint(buffer, "{s}@{s}:~$", .{ user, host }) catch return sample_prompt;
    return if (full.len <= kit.widgets.title_room) full else full[0 .. full.len - ":~$".len];
}

/// The user with an id, from the text of /etc/passwd: "name:password:id:...".
pub fn userOf(passwd: []const u8, id: u32) ?[]const u8 {
    var lines = std.mem.tokenizeScalar(u8, passwd, '\n');
    while (lines.next()) |line| {
        var fields = std.mem.splitScalar(u8, line, ':');
        const name = fields.first();
        _ = fields.next();
        if ((std.fmt.parseInt(u32, fields.next() orelse continue, 10) catch continue) == id) return name;
    }
    return null;
}

/// Finds an app by name on any page.
fn find(pages: apps.Pages, name: []const u8) ?App {
    for (pages) |page| for (page) |app| if (std.mem.eql(u8, app.name, name)) return app;
    return null;
}

/// The key of a favourite that opens this app, if any.
fn favouriteKey(favourites: []const Favourite, name: []const u8) ?u8 {
    for (favourites, 0..) |*favourite, slot| {
        const wanted = favourite.name() orelse continue;
        if (std.mem.eql(u8, wanted, name)) return favourite_keys[slot];
    }
    return null;
}

/// The tile's position in its top right corner, and the favourite's key in a filled badge
/// beside it.
fn drawKeys(canvas: *kit.Canvas, theme: *const kit.Theme, rect: kit.Rect, position: usize, favourite: ?u8, is_selected: bool) void {
    const top = rect.y + 7;
    const right = rect.x + rect.w - 9;
    const color = if (!is_selected) theme.text else if (theme.selected == .fill) theme.text_on_main else theme.name;
    kit.mono.drawRightAligned(canvas, right, top, &.{'1' + @as(u8, @intCast(position))}, color);
    const key = favourite orelse return;
    const badge: kit.Rect = .{ .x = right - kit.mono.advance - 6 - badge_width, .y = top - @divTrunc(badge_height - kit.mono.cap_height, 2), .w = badge_width, .h = badge_height };
    canvas.fill(badge, theme.highlight);
    kit.mono.draw(canvas, badge.x + @divTrunc(badge_width - kit.mono.advance, 2), top, &.{key}, theme.background);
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
    /// The title: the user and the name of the device.
    prompt: []const u8 = sample_prompt,
    pages: apps.Pages = &apps.built_in,
    group: usize = 0,
    selected: usize = 0,

    fn move(self: *Home, direction: Direction) void {
        const count = self.pages[self.group].len;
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
            } else if (self.group + 1 < self.pages.len) {
                self.turnTo(self.group + 1, 0);
            },
        }
    }

    /// Switches to another page and keeps the row, if that page has it.
    fn turnTo(self: *Home, group: usize, column: usize) void {
        const last = self.pages[group].len - 1;
        const row = self.selected / columns;
        self.group = group;
        self.selected = if (row * columns > last) @min(column, last) else @min(row * columns + column, last);
    }

    /// Shows other pages, keeping the selected app selected if it is still there.
    pub fn show(self: *Home, pages: apps.Pages) void {
        var name_buffer: [64]u8 = undefined;
        const old = self.pages[self.group][self.selected].name;
        const name = name_buffer[0..@min(old.len, name_buffer.len)];
        @memcpy(name, old[0..name.len]);
        self.pages = pages;
        if (self.select(name)) return;
        self.group = @min(self.group, pages.len - 1);
        self.selected = @min(self.selected, pages[self.group].len - 1);
    }

    /// Selects the tile of an app. Returns false when no page has it.
    pub fn select(self: *Home, name: []const u8) bool {
        for (self.pages, 0..) |page, group| for (page, 0..) |app, index| {
            if (!std.mem.eql(u8, app.name, name)) continue;
            self.group = group;
            self.selected = index;
            return true;
        };
        return false;
    }

    /// The app that a number key opens: a visible tile from 1 to 6, or a favourite from 7 to 0.
    /// An empty position or slot opens nothing.
    fn numbered(self: *const Home, character: u8, favourites: []const Favourite) ?App {
        if (positionOf(character)) |position| {
            const tiles = self.pages[self.group];
            return if (position < tiles.len) tiles[position] else null;
        }
        const slot = favouriteOf(character) orelse return null;
        return find(self.pages, favourites[slot].name() orelse return null);
    }

    /// Returns the app to open, if the key opens one.
    pub fn handleKey(self: *Home, event: kit.KeyEvent, favourites: []const Favourite) ?App {
        if (!event.down) return null;
        if (directionOf(event)) |direction| self.move(direction);
        if (event.key == .character and !event.ctrl and !event.alt) return self.numbered(event.key.character, favourites);
        return if (event.is(.enter)) self.pages[self.group][self.selected] else null;
    }

    pub fn render(self: *const Home, canvas: *kit.Canvas, context: kit.Context, favourites: []const Favourite) void {
        const tiles = self.pages[self.group];
        drawWallpaper(canvas, context, tiles.len);
        for (tiles, 0..) |*app, index| {
            const is_selected = index == self.selected;
            app.drawTile(canvas, context.theme, tileRect(index), is_selected);
            drawKeys(canvas, context.theme, tileRect(index), index, favouriteKey(favourites, app.name), is_selected);
        }
        kit.widgets.drawTitleBar(canvas, context.theme, self.prompt, context.status);
        kit.help.offer(context, &hints, &(others ++ everywhere));
        kit.widgets.drawHintBar(canvas, context.theme, &hints, .{ .count = self.pages.len, .current = self.group });
    }
};

const default_favourites = (kit.settings.Values{}).favourites;

fn pressKeys(home: *Home, keys: []const u8) void {
    for (keys) |letter| _ = home.handleKey(.{ .key = .{ .character = letter }, .down = true }, &default_favourites);
}

fn pressDigit(home: *Home, digit: u8, favourites: []const Favourite) ?App {
    return home.handleKey(.{ .key = .{ .character = digit }, .down = true }, favourites);
}

test "the title is the user and the device, and long names keep the most room" {
    var buffer: [max_prompt]u8 = undefined;
    try std.testing.expectEqualStrings("ada@cardputer:~$", promptOf("ada", "cardputer", &buffer));
    try std.testing.expectEqualStrings("ada@cardputer-zero-lab", promptOf("ada", "cardputer-zero-lab", &buffer));
    try std.testing.expectEqualStrings(sample_prompt, promptOf("ada", &@as([200]u8, @splat('x')), &buffer));
    const passwd = "root:x:0:0:root:/root:/bin/bash\nbroken\nada:x:1000:1000:,,,:/home/ada:/bin/bash\n";
    try std.testing.expectEqualStrings("ada", userOf(passwd, 1000).?);
    try std.testing.expectEqualStrings("root", userOf(passwd, 0).?);
    try std.testing.expect(userOf(passwd, 7) == null);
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
    pressKeys(&home, "cc"); // on to the last tile, then stay: it is the last page
    try std.testing.expectEqual(1, home.group);
    try std.testing.expectEqual(5, home.selected);
    pressKeys(&home, "zzz");
    try std.testing.expectEqual(0, home.group);
    try std.testing.expectEqual(5, home.selected);
}

test "enter opens the selected app" {
    var home: Home = .{};
    pressKeys(&home, "c");
    const app = home.handleKey(.{ .key = .{ .named = .enter }, .down = true }, &default_favourites);
    try std.testing.expectEqualStrings("files", app.?.name);
}

test "an installed app gets its own page and can be selected by name" {
    const installed = [_]App{.{ .name = "christmas-tree", .program = "/apps/christmas-tree/app" }};
    const pages = apps.built_in ++ [_][]const App{&installed};
    var home: Home = .{ .pages = &pages };
    try std.testing.expect(home.select("christmas-tree"));
    try std.testing.expectEqual(apps.built_in.len, home.group);
    try std.testing.expect(!home.select("nothing"));
    const app = home.handleKey(.{ .key = .{ .named = .enter }, .down = true }, &default_favourites);
    try std.testing.expectEqualStrings("/apps/christmas-tree/app", app.?.program.?);
}

test "key releases are ignored" {
    var home: Home = .{};
    _ = home.handleKey(.{ .key = .{ .character = 'c' }, .down = false }, &default_favourites);
    try std.testing.expect(home.handleKey(.{ .key = .{ .character = '1' }, .down = false }, &default_favourites) == null);
    try std.testing.expectEqual(0, home.selected);
}

test "1 to 6 open the visible tiles of the page" {
    var home: Home = .{};
    try std.testing.expectEqualStrings("settings", pressDigit(&home, '1', &default_favourites).?.name);
    try std.testing.expectEqualStrings("keyboard", pressDigit(&home, '6', &default_favourites).?.name);
    pressKeys(&home, "xccc");
    try std.testing.expectEqualStrings("messages", pressDigit(&home, '2', &default_favourites).?.name);
    try std.testing.expectEqual(1, home.group); // a number doesn't move the selection
    try std.testing.expectEqual(3, home.selected);
}

test "empty positions on a partial page open nothing" {
    const installed = [_]App{ .{ .name = "alpha", .program = "a" }, .{ .name = "beta", .program = "b" } };
    const pages = apps.built_in ++ [_][]const App{&installed};
    var home: Home = .{ .pages = &pages };
    _ = home.select("alpha");
    try std.testing.expectEqualStrings("beta", pressDigit(&home, '2', &default_favourites).?.name);
    for ("3456") |digit| try std.testing.expect(pressDigit(&home, digit, &default_favourites) == null);
}

test "7 to 0 open the favourites from any page" {
    var favourites = default_favourites;
    favourites[1] = .{};
    favourites[2] = Favourite.of("missing").?;
    var home: Home = .{};
    for (0..2) |_| {
        try std.testing.expectEqualStrings("messages", pressDigit(&home, '7', &favourites).?.name);
        try std.testing.expect(pressDigit(&home, '8', &favourites) == null); // empty
        try std.testing.expect(pressDigit(&home, '9', &favourites) == null); // not installed
        try std.testing.expectEqualStrings("files", pressDigit(&home, '0', &favourites).?.name);
        pressKeys(&home, "ccc");
    }
    try std.testing.expectEqual('0', favouriteKey(&favourites, "files").?);
    try std.testing.expectEqual(null, favouriteKey(&favourites, "gps"));
    // With Ctrl, a digit is no shortcut.
    try std.testing.expect(home.handleKey(.{ .key = .{ .character = '7' }, .down = true, .ctrl = true }, &favourites) == null);
}
