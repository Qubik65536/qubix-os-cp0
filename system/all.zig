//! All Apps: every app in two columns, by title, also those that aren't on Home. `a` opens it on
//! Home and goes back.
//!
//! The menu of an app is Home's, opened for the selected app: see home.zig.

const std = @import("std");
const kit = @import("kit");
const apps = @import("apps.zig");
const home = @import("home.zig");
const layouts = @import("layout.zig");

const App = apps.App;
const Direction = layouts.Direction;
const Layout = layouts.Layout;

const columns = 2;
/// The rows in view.
const rows = 5;

const row_width = 153;
const row_height = 25;
/// From one row to the next, and from one column to the next.
const row_step = 26;
const column_step = 155;
const top = 21;

const icon_left = 3;
const name_left = 32;
/// The room for a name, in whole letters.
const name_room = 14 * kit.mono.advance;
/// An official app may have the name of a built-in one, so it says what it is.
const mark = "Official";
const mark_right = row_width - 3;
/// The room for a name before the mark.
const marked_room = @divTrunc(mark_right - name_left - mark.len * kit.mono.advance, kit.mono.advance) * kit.mono.advance;

const hints = [_]kit.widgets.Hint{
    .{ .key = "Ent", .action = "Open" },
    .{ .key = "Tab", .action = "Menu" },
    .{ .key = "Spc", .action = "Find" },
    .{ .key = "A", .action = "Home" },
};

/// On a removed app Enter opens the menu too.
const removed_hints = [_]kit.widgets.Hint{.{ .key = "Ent", .action = "Menu" }} ++ hints[2..].*;

/// The keys that only the help lists.
const others = [_]kit.widgets.Hint{
    .{ .key = "FXZC", .action = "Move" },
    .{ .key = "L/M", .action = "Ten Apps Up or Down" },
    .{ .key = "Esc", .action = "Home" },
    .{ .key = "D", .action = "Quick Controls" },
    .{ .key = "P", .action = "Turn Off or Restart" },
};

/// By title, and capital letters make no difference. Of two with the same title, the one that comes
/// first in the list is first here too: the built-in one before the official one.
fn isBefore(list: []const App, a: u8, b: u8) bool {
    var buffers: [2][apps.max_name]u8 = undefined;
    return switch (std.ascii.orderIgnoreCase(list[a].title(&buffers[0]), list[b].title(&buffers[1]))) {
        .lt => true,
        .gt => false,
        .eq => a < b,
    };
}

/// The apps in the order of the screen, by their index in the list.
fn sorted(list: []const App, buffer: *[apps.max_apps]u8) []const u8 {
    const order = buffer[0..list.len];
    for (order, 0..) |*index, position| index.* = @intCast(position);
    std.mem.sort(u8, order, list, isBefore);
    return order;
}

/// How many pixels of a name don't fit its row, for a Marquee.
fn hiddenPixels(app: *const App) i32 {
    var buffer: [apps.max_name]u8 = undefined;
    return kit.Marquee.overflow(app.title(&buffer), if (app.isOfficial()) marked_room else name_room);
}

fn rowRect(offset: usize) kit.Rect {
    const column: i32 = @intCast(offset % columns);
    const row: i32 = @intCast(offset / columns);
    return .{ .x = 4 + column * column_step, .y = top + row * row_step, .w = row_width, .h = row_height };
}

fn drawRow(canvas: *kit.Canvas, theme: *const kit.Theme, rect: kit.Rect, app: *const App, is_removed: bool, is_selected: bool, moved: i32) void {
    const is_filled = is_selected and theme.selected == .fill;
    canvas.fill(rect, if (is_selected) theme.selected_tile else theme.tile);
    // The picture of an official app is a little higher than the row.
    const before = canvas.setClip(rect);
    app.drawIcon(canvas, theme, rect.x + icon_left, rect.y, if (is_filled) .selected else if (is_removed) .disabled else .normal);
    canvas.clip = before;
    if (is_selected and !is_filled) canvas.stroke(rect, 1, theme.main);
    const text_top = rect.y + @divTrunc(rect.h - kit.mono.cap_height, 2);
    const name_color = if (is_filled) theme.text_on_main else if (is_removed) theme.disabled else theme.name;
    const room: i32 = if (app.isOfficial()) marked_room else name_room;
    var buffer: [apps.max_name]u8 = undefined;
    kit.drawMarqueeLine(canvas, rect.x + name_left, text_top, room, app.title(&buffer), moved, name_color);
    if (!app.isOfficial()) return;
    kit.mono.drawRightAligned(canvas, rect.x + mark_right, text_top, if (is_removed) "Removed" else mark, if (is_filled) theme.text_on_main else if (is_removed) theme.disabled else theme.text);
}

pub const All = struct {
    /// The selected app, by its position on the screen's list.
    selected: usize = 0,
    /// The first row in view.
    first: usize = 0,
    /// Scrolls the name of the selected app when it is too long for its row.
    marquee: kit.Marquee = .{},
    /// Removed apps of which a copy is kept (see removing.zig). They come at the end, in the colour for
    /// disabled things.
    removed: []const App = &.{},

    /// What a key did that concerns the system.
    pub const Outcome = union(enum) {
        none,
        /// Back to Home.
        back,
        open: App,
        /// Enter on a removed app, by its index in removed: its menu.
        menu: usize,
    };

    /// The first app, for each time the screen opens.
    pub fn goToStart(self: *All) void {
        self.selected = 0;
        self.first = 0;
        self.marquee.restart();
    }

    fn count(self: *const All, layout: *const Layout) usize {
        return layout.apps.len + self.removed.len;
    }

    fn appAt(self: *const All, layout: *const Layout, order: []const u8, position: usize) *const App {
        return if (position < order.len) &layout.apps[order[position]] else &self.removed[position - order.len];
    }

    /// The selected app.
    pub fn app(self: *const All, layout: *const Layout) *const App {
        var buffer: [apps.max_apps]u8 = undefined;
        return self.appAt(layout, sorted(layout.apps, &buffer), self.selected);
    }

    /// The index of the selected app in the list of apps. Null for a removed one.
    pub fn listed(self: *const All, layout: *const Layout) ?usize {
        var buffer: [apps.max_apps]u8 = undefined;
        const order = sorted(layout.apps, &buffer);
        return if (self.selected < order.len) order[self.selected] else null;
    }

    /// The index of the selected app among the removed ones. Null for one that is there.
    pub fn removedIndex(self: *const All, layout: *const Layout) ?usize {
        return if (self.selected < layout.apps.len) null else self.selected - layout.apps.len;
    }

    /// Moves the view as little as shows the selected app.
    fn follow(self: *All) void {
        const row = self.selected / columns;
        self.first = @min(row, @max(self.first, (row + 1) -| rows));
    }

    /// Selects an app by its key, such as after the apps were read again. One that is gone leaves
    /// the selection where it is, or on the last app.
    pub fn select(self: *All, layout: *const Layout, key: []const u8) void {
        var buffer: [apps.max_apps]u8 = undefined;
        const order = sorted(layout.apps, &buffer);
        const last = self.count(layout) - 1;
        self.selected = for (0..last + 1) |position| {
            if (std.mem.eql(u8, self.appAt(layout, order, position).key(), key)) break position;
        } else @min(self.selected, last);
        // A shorter list may end above the view.
        self.first = @min(self.first, (last / columns + 1) -| rows);
        self.follow();
        self.marquee.restart();
    }

    /// Moves the selection. Left and right go on over the end of a row.
    fn move(self: *All, direction: Direction, total: usize) void {
        switch (direction) {
            .up => if (self.selected >= columns) {
                self.selected -= columns;
            },
            .down => if (self.selected + columns < total) {
                self.selected += columns;
            },
            .left => self.selected -|= 1,
            .right => self.selected = @min(self.selected + 1, total - 1),
        }
        self.follow();
    }

    /// Takes a key. A held one only moves: `a` would go back and forth between the screens.
    pub fn handleKey(self: *All, event: kit.KeyEvent, layout: *const Layout) Outcome {
        if (!event.down) return .none;
        self.marquee.restart();
        if (home.directionOf(event)) |direction| {
            self.move(direction, self.count(layout));
            return .none;
        }
        if (home.isPageForward(event)) |is_forward| {
            const last = self.count(layout) - 1;
            self.selected = if (is_forward) @min(self.selected + rows * columns, last) else self.selected -| rows * columns;
            self.follow();
            return .none;
        }
        if (event.phase() != .press or event.ctrl or event.alt) return .none;
        if (event.is(.esc) or (event.key == .character and event.key.character == 'a')) return .back;
        if (event.is(.enter)) return if (self.removedIndex(layout)) |index| .{ .menu = index } else .{ .open = self.app(layout).* };
        return .none;
    }

    /// Only a name that scrolls needs time.
    pub fn tickInterval(self: *const All, layout: *const Layout) ?u32 {
        return self.marquee.tickInterval(hiddenPixels(self.app(layout)));
    }

    pub fn tick(self: *All, elapsed_ms: u32, layout: *const Layout) void {
        if (hiddenPixels(self.app(layout)) > 0) self.marquee.tick(elapsed_ms);
    }

    pub fn render(self: *const All, canvas: *kit.Canvas, context: kit.Context, layout: *const Layout) void {
        var buffer: [apps.max_apps]u8 = undefined;
        const order = sorted(layout.apps, &buffer);
        const total = self.count(layout);
        const from = self.first * columns;
        for (from..@min(from + rows * columns, total)) |position| {
            const shown = self.appAt(layout, order, position);
            const is_selected = position == self.selected;
            const moved = if (is_selected) self.marquee.offset(hiddenPixels(shown)) else 0;
            drawRow(canvas, context.theme, rowRect(position - from), shown, position >= order.len, is_selected, moved);
        }
        const all_rows = std.math.divCeil(usize, total, columns) catch unreachable;
        kit.ui.drawScrollBar(.{ .first = self.first, .visible = rows, .total = all_rows }, canvas, .{ .x = kit.width - 3, .y = top, .w = 2, .h = rows * row_step }, context.theme);
        var title: [32]u8 = undefined;
        kit.widgets.drawTitleBar(canvas, context.theme, std.fmt.bufPrint(&title, "All Apps {d}/{d}", .{ self.selected + 1, total }) catch unreachable, context.status);
        const shown_hints: []const kit.widgets.Hint = if (self.removedIndex(layout) == null) &hints else &removed_hints;
        kit.help.offer(context, shown_hints, &(others ++ home.everywhere));
        kit.widgets.drawHintBarWith(canvas, context.theme, shown_hints, null, .tight);
    }
};

const Key = @FieldType(kit.KeyEvent, "key");

fn press(all: *All, layout: *const Layout, key: Key) All.Outcome {
    const outcome = all.handleKey(.{ .key = key, .down = true }, layout);
    _ = all.handleKey(.{ .key = key, .down = false }, layout);
    return outcome;
}

fn pressKeys(all: *All, layout: *const Layout, keys: []const u8) void {
    for (keys) |letter| _ = press(all, layout, .{ .character = letter });
}

/// Official apps after the built-in ones, one with the name of a built-in one.
const with_official = apps.bundled ++ [_]App{
    .{ .name = "Atlas", .program = "/apps/atlas/app" },
    .{ .id = "official:lens", .name = "Camera", .program = "/opt/lens", .foreign = true },
    .{ .id = "official:log", .name = "a very long log", .program = "/opt/log", .foreign = true },
};

/// Layouts are too large to be made at compile time for every test.
fn sampleLayout() Layout {
    return Layout.arrange(&with_official, "").layout;
}

test "every app is there by name, also those off Home, and the built-in one of two comes first" {
    const layout = sampleLayout();
    var all: All = .{};
    const names = [_][]const u8{ "a very long log", "aircraft", "Atlas", "bank-shot", "calculator", "camera", "Camera", "editor" };
    for (names, 0..) |name, position| {
        try std.testing.expectEqual(position, all.selected);
        try std.testing.expectEqualStrings(name, all.app(&layout).name);
        try std.testing.expectEqual(position == 0 or position == 6, all.app(&layout).isOfficial());
        pressKeys(&all, &layout, "c");
    }
    var buffer: [apps.max_apps]u8 = undefined;
    var seen: std.StaticBitSet(apps.max_apps) = .empty;
    for (sorted(layout.apps, &buffer)) |index| seen.set(index);
    try std.testing.expectEqual(with_official.len, seen.count());
}

test "apps come by the title that shows, not by the name of their folder" {
    const list = [_]App{ .{ .name = "beta" }, .{ .name = "alpha", .own_title = "Zebra" }, .{ .name = "tide-table" }, .{ .name = "tide-pool" } };
    const layout = Layout.arrange(&list, "").layout;
    var all: All = .{};
    for ([_][]const u8{ "beta", "tide-pool", "tide-table", "alpha" }) |name| {
        try std.testing.expectEqualStrings(name, all.app(&layout).key());
        pressKeys(&all, &layout, "c");
    }
}

test "a and esc go back, enter opens, and a held key only moves" {
    const layout = sampleLayout();
    var all: All = .{};
    for ([_]Key{ .{ .character = 'a' }, .{ .named = .esc } }) |key| {
        try std.testing.expect(press(&all, &layout, key) == .back);
        // The `a` that opened the screen is still down.
        try std.testing.expect(all.handleKey(.{ .key = key, .down = true, .repeat = true }, &layout) == .none);
    }
    try std.testing.expect(all.handleKey(.{ .key = .{ .character = 'a' }, .down = true, .ctrl = true }, &layout) == .none);
    pressKeys(&all, &layout, "xxx");
    try std.testing.expectEqualStrings("official:lens", press(&all, &layout, .{ .named = .enter }).open.key());
    const held: kit.KeyEvent = .{ .key = .{ .named = .enter }, .down = true, .repeat = true };
    try std.testing.expect(all.handleKey(held, &layout) == .none);
    _ = all.handleKey(.{ .key = .{ .character = 'x' }, .down = true, .repeat = true }, &layout);
    try std.testing.expectEqual(8, all.selected);
}

/// Apps with numbers for names.
fn numbered(comptime total: usize) [total]App {
    @setEvalBranchQuota(200_000);
    var list: [total]App = undefined;
    for (&list, 0..) |*app, index| app.* = .{ .name = std.fmt.comptimePrint("app-{d:0>2}", .{index}) };
    return list;
}

/// The selected app is in view, and no row of the view is empty that could hold an app.
fn expectInView(all: *const All, total: usize) !void {
    try std.testing.expect(all.selected < total);
    const row = all.selected / columns;
    try std.testing.expect(row >= all.first and row < all.first + rows);
    try std.testing.expect(all.first <= (total + columns - 1) / columns -| rows);
}

// Too large for the stack.
var drawn: kit.Canvas = .{};

test "1, 10, 11 and 96 apps scroll no more than they need to, and nothing leaves its place" {
    inline for ([_]usize{ 1, 10, 11, 96 }) |total| {
        const list = comptime numbered(total);
        const layout = Layout.arrange(&list, "").layout;
        var all: All = .{};
        for (0..total + 3) |_| {
            pressKeys(&all, &layout, "c");
            try expectInView(&all, total);
        }
        try std.testing.expectEqual(total - 1, all.selected);
        try std.testing.expectEqual((total + 1) / columns -| rows, all.first);
        for (0..total) |_| pressKeys(&all, &layout, "f");
        try std.testing.expectEqual((total - 1) % columns, all.selected);
        try std.testing.expectEqual(0, all.first);
        for (0..total) |_| {
            pressKeys(&all, &layout, "x");
            try expectInView(&all, total);
        }
        // Down stops in its column; left of it are the others.
        for (0..total) |_| pressKeys(&all, &layout, "z");
        try std.testing.expectEqual(0, all.selected);

        for ([_]kit.BuiltInTheme{ .default, .orange }) |name| {
            const theme = name.load();
            drawn.clear(theme.background);
            all.render(&drawn, .{ .theme = &theme, .status = .{} }, &layout);
            // The bar shows only when there is more, beside the rows and not over them.
            const bar = drawn.pixels[top * kit.width + kit.width - 3];
            try std.testing.expectEqual(total > columns * rows, std.meta.eql(bar, theme.main));
            const gap = drawn.pixels[top * kit.width + 4 + column_step + row_width];
            try std.testing.expect(std.meta.eql(gap, theme.background));
        }
    }
}

test "a name too long for its row scrolls while it is selected, sooner beside the mark" {
    const list = [_]App{
        .{ .id = "official:six", .name = "Camera" },
        .{ .id = "official:seven", .name = "Compass" },
        .{ .name = "christmas-tree" },
        .{ .name = "christmas-trees" },
    };
    const overflows = [_]i32{ 0, kit.mono.advance, 0, kit.mono.advance };
    for (list, overflows) |app, overflow| try std.testing.expectEqual(overflow, hiddenPixels(&app));
    const layout = Layout.arrange(&list, "").layout;
    var all: All = .{};
    try std.testing.expectEqual(null, all.tickInterval(&layout));
    all.select(&layout, "official:seven");
    try std.testing.expect(all.tickInterval(&layout) != null);
    all.tick(1500, &layout);
    try std.testing.expect(all.marquee.elapsed_ms > 0);
    pressKeys(&all, &layout, "z");
    try std.testing.expectEqual(0, all.marquee.elapsed_ms); // another name starts at its start
}

test "the selection stays on its app when the apps are read again" {
    const list = comptime numbered(40);
    var layout = Layout.arrange(&list, "").layout;
    var all: All = .{};
    all.select(&layout, "app-39");
    try std.testing.expectEqual(39, all.selected);
    try expectInView(&all, list.len);
    layout = Layout.arrange(list[20..], "").layout;
    all.select(&layout, "app-39");
    try std.testing.expectEqual(19, all.selected);
    try expectInView(&all, 20);
    // Its app is gone: the last one that is there.
    layout = Layout.arrange(list[0..3], "").layout;
    all.select(&layout, "app-39");
    try std.testing.expectEqual(2, all.selected);
    try expectInView(&all, 3);
}

test "a removed app comes at the end in the colour for disabled things, and Enter opens its menu" {
    const layout = Layout.arrange(&.{ .{ .name = "settings" }, .{ .name = "zebra" } }, "").layout;
    const removed = [_]App{.{ .id = "official:lens", .name = "Camera" }};
    var all: All = .{ .removed = &removed };
    const theme = kit.BuiltInTheme.default.load();
    drawn.clear(theme.background);
    all.render(&drawn, .{ .theme = &theme, .status = .{} }, &layout);
    var has_disabled = false;
    const rect = rowRect(2);
    for (0..row_height) |y| for (0..row_width) |x| {
        const pixel = drawn.pixels[(@as(usize, @intCast(rect.y)) + y) * kit.width + @as(usize, @intCast(rect.x)) + x];
        try std.testing.expect(!std.meta.eql(pixel, theme.name) and !std.meta.eql(pixel, theme.icon));
        if (std.meta.eql(pixel, theme.disabled)) has_disabled = true;
    };
    try std.testing.expect(has_disabled);
    pressKeys(&all, &layout, "cc");
    try std.testing.expectEqualStrings("Camera", all.app(&layout).name);
    try std.testing.expectEqual(null, all.listed(&layout));
    try std.testing.expectEqual(0, press(&all, &layout, .{ .named = .enter }).menu);
}
