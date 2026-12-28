//! The home screen: pages of six tiles, and the menu that Tab opens on one. There the user moves
//! a tile, gives it a favourite key, hides it, or puts Home back as it came. See layout.zig for
//! the order. All Apps (all.zig) opens the same menu for an app of its list.

const std = @import("std");
const kit = @import("kit");
const apps = @import("apps.zig");
const layouts = @import("layout.zig");

const App = apps.App;
const Direction = layouts.Direction;
const Layout = layouts.Layout;
const Place = layouts.Place;

const columns = layouts.columns;
const rows = layouts.rows;
const Favourite = kit.settings.Favourite;
const favourite_keys = kit.settings.favourite_keys;

/// The title without a device to ask, as in the emulator and the browser.
const sample_prompt = "qubix@cp0:~$";
/// Linux's longest user name and host name, and the rest of the prompt.
pub const max_prompt = 32 + 64 + 4;

const badge_width = 16;
const badge_height = 15;

/// The device has no separate arrow keys: they are printed on F, X, Z and C.
pub fn directionOf(event: kit.KeyEvent) ?Direction {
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

/// Whether a key turns to the next page or to the one before, as in any app with pages. With Ctrl or
/// Alt it turns nothing.
pub fn isPageForward(event: kit.KeyEvent) ?bool {
    return if (event.ctrl or event.alt) null else kit.pageForward(event);
}

const tile_width = 102;

fn tileRect(index: usize) kit.Rect {
    const column: i32 = @intCast(index % columns);
    const row: i32 = @intCast(index / columns);
    return .{ .x = 4 + column * 105, .y = 22 + row * 66, .w = tile_width, .h = 62 };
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
    .{ .key = "Ent", .action = "Open" },
    .{ .key = "Tab", .action = "Menu" },
    .{ .key = "Spc", .action = "Find" },
    .{ .key = "A", .action = "All" },
};

/// The keys of Home that only the help lists.
const others = [_]kit.widgets.Hint{
    .{ .key = "FXZC", .action = "Move" },
    .{ .key = "L/M", .action = "Turn the Page" },
    .{ .key = "1-6", .action = "Open a Tile" },
    .{ .key = "7-0", .action = "Open a Favourite" },
    .{ .key = "D", .action = "Quick Controls" },
    .{ .key = "P", .action = "Turn Off or Restart" },
};

const moving_hints = [_]kit.widgets.Hint{
    .{ .key = "FXZC", .action = "Move" },
    .{ .key = "Ent", .action = "Drop" },
    .{ .key = "Esc", .action = "Undo" },
};

const menu_hints = [_]kit.widgets.Hint{
    .{ .key = "F/X", .action = "Move" },
    .{ .key = "Ent", .action = "Choose" },
    .{ .key = "Esc", .action = "Back" },
};

/// The keys that work on every screen of the system but the lock screen, for the help of each.
pub const everywhere = [_]kit.widgets.Hint{
    .{ .key = "Fn+Tab", .action = "Open Apps" },
    .{ .key = "Hold Esc", .action = "Home" },
    .{ .key = "Hold Tab", .action = "Lock" },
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

/// The slot of the favourite that opens this app, if any.
fn favouriteSlot(favourites: []const Favourite, name: []const u8) ?usize {
    for (favourites, 0..) |*favourite, slot| {
        const wanted = favourite.name() orelse continue;
        if (std.mem.eql(u8, wanted, name)) return slot;
    }
    return null;
}

/// The key of a favourite that opens this app, if any.
fn favouriteKey(favourites: []const Favourite, name: []const u8) ?u8 {
    return favourite_keys[favouriteSlot(favourites, name) orelse return null];
}

/// An entry of the menu of a tile, or of an app of All Apps, in the order they show.
const Entry = enum {
    add,
    hide_from,
    move,
    favourite,
    hide,
    remove,
    reset,

    fn label(self: Entry) []const u8 {
        return switch (self) {
            .add => "Add to Home",
            .hide_from => "Hide from Home",
            .move => "Move",
            .favourite => "Favourite Key",
            .hide => "Hide",
            .remove => "Remove",
            .reset => "Reset Home",
        };
    }
};
const max_entries = std.meta.fieldNames(Entry).len;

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

/// The favourites, one for each of their keys.
const Favourites = [favourite_keys.len]Favourite;

pub const Home = struct {
    /// The title: the user and the name of the device.
    prompt: []const u8 = sample_prompt,
    layout: Layout = layouts.initial,
    /// The selected tile.
    place: Place = .{},
    /// The app of All Apps that the menu is open for, by its index in the list. Null for the
    /// selected tile.
    listed: ?usize = null,
    /// What the keys do, and what shows.
    mode: Mode = .tiles,
    menu: kit.TabsState = .{ .vertical = true },
    /// Whether the app of the menu can be removed. See setRemovable.
    removable: bool = false,
    /// Scrolls the name of the selected app when it is too long for its room.
    marquee: kit.Marquee = .{},
    /// The last day that the system told, or null while the device doesn't know it. The layout has it once nothing is open over Home.
    date: ?kit.Date = null,

    const Mode = union(enum) {
        tiles,
        /// The menu of the selected tile, or of an app of All Apps.
        menu,
        /// The next of 7, 8, 9 and 0 opens the app from then on.
        favourite,
        /// The selected tile moves. Esc puts back what was before.
        moving: struct { layout: Layout, place: Place },
        /// Whether to put Home back as it came.
        reset: kit.Confirmation,
    };

    /// What a key did that concerns the system.
    pub const Outcome = union(enum) {
        none,
        open: App,
        /// Tiles moved, went or came back: the order is to be saved.
        ordered,
        /// The same, and the tile that went is only in All Apps now.
        hidden,
        /// Remove was chosen for the app of the menu, which stays open.
        remove,
        /// The favourites changed: the settings are to be saved.
        favourites,
    };

    /// Home with these apps in the order it starts with: without the official ones, which are taken as
    /// there before Qubix.
    pub fn init(list: []const App) Home {
        return .{ .layout = Layout.arrange(list, "").layout };
    }

    /// The app that the menu is open for, or else the selected one.
    pub fn app(self: *const Home) *const App {
        return if (self.listed) |index| &self.layout.apps[index] else self.layout.at(self.place);
    }

    /// Where the tile of that app is. Null when it is off Home.
    fn tile(self: *const Home) ?Place {
        return if (self.listed) |index| self.layout.placeOf(index) else self.place;
    }

    /// Follows the tile of an app after the layout has changed, or selects the nearest one when it has gone. A place from before
    /// may be on a page that is another one now, or on none.
    fn follow(self: *Home, key: []const u8) void {
        if (self.select(key)) return;
        self.place = self.layout.nearest(self.place);
        self.marquee.restart();
    }

    /// Shows the apps for the season of the day, unless something is open over the tiles.
    fn followDate(self: *Home) void {
        if (self.mode != .tiles or std.meta.eql(self.date, self.layout.today)) return;
        const key = self.app().key();
        self.layout.setDate(self.date);
        // Its name scrolls on.
        self.place = self.layout.placeOf(self.layout.find(key).?) orelse return self.follow(key);
    }

    /// Goes back to the tiles. The day may have changed meanwhile, and nobody tells it again.
    fn closeMenu(self: *Home) void {
        self.mode = .tiles;
        self.listed = null;
        self.removable = false;
        self.followDate();
    }

    /// Puts back a tile that is being moved, and closes the menu.
    pub fn cancel(self: *Home) void {
        switch (self.mode) {
            .moving => |before| {
                self.layout = before.layout;
                self.place = before.place;
            },
            .tiles, .menu, .favourite, .reset => {},
        }
        self.closeMenu();
        self.marquee.restart();
    }

    /// The first page, with nothing open over it.
    pub fn goToStart(self: *Home) void {
        self.cancel();
        self.place = .{};
    }

    /// Shows the apps of another list in the order they have, keeping the selected one selected
    /// if it is still there. The list before must last until then. Returns whether an app came
    /// that had no place yet.
    pub fn show(self: *Home, list: []const App) bool {
        self.cancel();
        const key = self.app().key();
        var buffer: [layouts.max_text]u8 = undefined;
        var writer: std.Io.Writer = .fixed(&buffer);
        self.layout.write(&writer) catch {};
        const arranged = Layout.arrange(list, writer.buffered());
        self.arrange(arranged.layout);
        self.follow(key);
        return arranged.is_new;
    }

    /// Shows the apps for the season of a date on the last page. The selected tile stays selected, or the nearest one
    /// is when it goes. While a menu is open or a tile moves nothing changes until that ends.
    pub fn setDate(self: *Home, date: ?kit.Date) void {
        self.date = date;
        self.followDate();
    }

    /// Finds an app by its key (see apps.zig), also a hidden one.
    pub fn find(self: *const Home, key: []const u8) ?App {
        return self.layout.apps[self.layout.find(key) orelse return null];
    }

    /// Selects the tile of an app. Returns false when it has none.
    pub fn select(self: *Home, key: []const u8) bool {
        self.place = self.layout.placeOf(self.layout.find(key) orelse return false) orelse return false;
        self.marquee.restart();
        return true;
    }

    /// Puts a hidden app on Home again. The selected tile stays selected, though it may move for the new one.
    pub fn unhide(self: *Home, key: []const u8) void {
        const app_index = self.layout.find(key) orelse return;
        const selected = self.layout.at(self.place).key();
        self.layout.show(app_index);
        self.follow(selected);
    }

    /// Shows another order of the apps, with the season of the same day.
    pub fn arrange(self: *Home, layout: Layout) void {
        const today = self.layout.today;
        self.layout = layout;
        self.layout.setDate(today);
        self.place = self.layout.nearest(self.place);
    }

    /// The app that a number key opens: a visible tile from 1 to 6, or a favourite from 7 to 0.
    /// An empty position or slot opens nothing.
    fn numbered(self: *const Home, character: u8, favourites: []const Favourite) ?App {
        if (positionOf(character)) |position| {
            if (position >= self.layout.page(self.place.page).len) return null;
            return self.layout.at(.{ .page = self.place.page, .slot = position }).*;
        }
        const slot = favouriteOf(character) orelse return null;
        return self.find(favourites[slot].name() orelse return null);
    }

    /// Opens the menu of the selected tile, for a tap of Tab.
    pub fn openMenu(self: *Home) void {
        if (self.mode != .tiles) return;
        self.mode = .menu;
        self.menu.selected = 0;
        self.marquee.restart();
    }

    /// Opens the menu of an app of All Apps, by its index in the list.
    pub fn openMenuOf(self: *Home, index: usize) void {
        if (self.mode != .tiles) return;
        self.openMenu();
        self.listed = index;
        var buffer: [max_entries]Entry = undefined;
        if (self.entries(&buffer).len == 0) self.closeMenu();
    }

    /// The entries that make sense for the app.
    fn entries(self: *const Home, buffer: *[max_entries]Entry) []const Entry {
        var count: usize = 0;
        for (std.enums.values(Entry)) |entry| {
            const is_listed = self.listed != null;
            const is_offered = switch (entry) {
                // Outside of its season an app wouldn't show.
                .add => self.tile() == null and (self.listed == null or self.layout.isInSeason(self.listed.?)),
                .hide_from => is_listed and if (self.tile()) |place| self.layout.canHide(place) else false,
                .move => !is_listed and self.layout.canMove(self.place),
                // The settings keep a favourite as one word.
                .favourite => Favourite.of(self.app().key()) != null,
                .hide => !is_listed and self.layout.canHide(self.place),
                .remove => self.removable,
                .reset => !is_listed,
            };
            if (!is_offered) continue;
            buffer[count] = entry;
            count += 1;
        }
        return buffer[0..count];
    }

    /// Offers Remove in the open menu, or takes it away. The answer may come after the menu has opened,
    /// so the selection stays on its entry.
    pub fn setRemovable(self: *Home, on: bool) void {
        if (self.mode != .menu or self.removable == on) return;
        var buffer: [max_entries]Entry = undefined;
        const selected = self.entries(&buffer)[self.menu.selected];
        self.removable = on;
        const shown = self.entries(&buffer);
        self.menu.selected = std.mem.indexOfScalar(Entry, shown, selected) orelse @min(self.menu.selected, shown.len - 1);
    }

    /// Whether the app of the menu, or the selected one, was there before Qubix.
    pub fn wasBefore(self: *const Home) bool {
        return self.layout.before.isSet(self.listed orelse self.layout.page(self.place.page)[self.place.slot]);
    }

    /// Takes an app that came back as one from before Qubix, by its key.
    pub fn takeBefore(self: *Home, key: []const u8) void {
        const selected = self.app().key();
        self.layout.takeBefore(self.layout.find(key) orelse return);
        self.follow(selected);
    }

    fn choose(self: *Home, entry: Entry) Outcome {
        switch (entry) {
            .move => self.mode = .{ .moving = .{ .layout = self.layout, .place = self.place } },
            .favourite => self.mode = .favourite,
            .add => {
                self.unhide(self.app().key());
                self.closeMenu();
                return .ordered;
            },
            .hide, .hide_from => {
                const selected = self.layout.at(self.place).key();
                self.layout.hide(self.tile() orelse return .none);
                // The selected tile stays so, unless it is the one that went.
                self.follow(selected);
                self.closeMenu();
                return if (entry == .hide) .hidden else .ordered;
            },
            .remove => return .remove,
            .reset => self.mode = .{ .reset = .init(.{
                .message = "Put the tiles back in their first order and show the hidden ones?",
                .confirm_label = "Reset",
                .cancel_label = "Keep",
                .default_choice = .cancel,
            }) },
        }
        return .none;
    }

    /// Puts the tiles back in the order Home starts with. The favourites stay.
    fn reset(self: *Home) Outcome {
        const key = self.app().key();
        self.layout.reset();
        self.closeMenu();
        self.follow(key);
        return .ordered;
    }

    /// Gives the app this favourite key, or takes it away when the app has it. An app
    /// has one key, and a key one app.
    fn setFavourite(self: *Home, slot: usize, favourites: *Favourites) Outcome {
        const key = self.app().key();
        const wanted = Favourite.of(key) orelse return .none;
        const before = favouriteSlot(favourites, key);
        if (before) |other| favourites[other] = .{};
        if (before != slot) favourites[slot] = wanted;
        self.closeMenu();
        return .favourites;
    }

    /// Takes a key. One that is still down from the screen before, such as the Enter that chose
    /// Move, does nothing but move.
    pub fn handleKey(self: *Home, event: kit.KeyEvent, favourites: *Favourites) Outcome {
        const is_press = event.phase() == .press;
        const is_plain = !event.ctrl and !event.alt;
        if (event.down) self.marquee.restart();
        switch (self.mode) {
            .tiles => {
                if (!event.down) return .none;
                // A held key stops at the last page, so that nobody runs past it. A new press goes on.
                if (directionOf(event)) |direction| {
                    self.place = if (is_press) self.layout.stepAround(self.place, direction) else self.layout.step(self.place, direction);
                } else if (isPageForward(event)) |is_forward| self.place = self.layout.turn(self.place, is_forward, is_press);
                if (!is_press) return .none;
                if (event.key == .character and is_plain) if (self.numbered(event.key.character, favourites)) |found| return .{ .open = found };
                if (event.is(.enter)) return .{ .open = self.app().* };
            },
            .menu => {
                var buffer: [max_entries]Entry = undefined;
                const shown = self.entries(&buffer);
                if (is_press and event.is(.esc)) self.closeMenu() else if (is_press and event.is(.enter)) return self.choose(shown[self.menu.selected]);
                _ = self.menu.handleKey(event, shown.len);
            },
            .favourite => if (is_press and event.is(.esc)) {
                self.mode = .menu;
            } else if (is_press and is_plain and event.key == .character) {
                return self.setFavourite(favouriteOf(event.key.character) orelse return .none, favourites);
            },
            .moving => |*before| if (is_press and event.is(.esc)) {
                self.cancel();
            } else if (is_press and event.is(.enter)) {
                const is_same = self.layout.isSame(&before.layout);
                self.closeMenu();
                return if (is_same) .none else .ordered;
            } else if (event.down) if (directionOf(event)) |direction| {
                self.place = self.layout.carry(self.place, direction);
            },
            .reset => |*question| switch (question.handleKey(event)) {
                .pending => {},
                .cancelled => self.mode = .menu,
                .confirmed => return self.reset(),
            },
        }
        return .none;
    }

    /// The title of the menu and of what it leads to, with the whole name of the app.
    fn title(self: *const Home, buffer: *[max_title]u8) []const u8 {
        const before = switch (self.mode) {
            .tiles => return self.prompt,
            .menu, .reset => if (self.listed == null) "Home / " else "All Apps / ",
            .favourite => "Key for ",
            .moving => "Move ",
        };
        var name_buffer: [apps.max_name]u8 = undefined;
        return std.fmt.bufPrint(buffer, "{s}{s}", .{ before, self.app().title(&name_buffer) }) catch before;
    }

    /// How many pixels of the name that scrolls don't fit: on its tile, or else in the title.
    fn hiddenPixels(self: *const Home) i32 {
        switch (self.mode) {
            .tiles, .moving => {
                var buffer: [apps.max_name]u8 = undefined;
                return kit.widgets.tileOverflow(tile_width, self.app().title(&buffer));
            },
            .menu, .favourite, .reset => {
                var buffer: [max_title]u8 = undefined;
                return kit.widgets.titleOverflow(self.title(&buffer));
            },
        }
    }

    /// Only a name that scrolls needs time.
    pub fn tickInterval(self: *const Home) ?u32 {
        return self.marquee.tickInterval(self.hiddenPixels());
    }

    pub fn tick(self: *Home, elapsed_ms: u32) void {
        if (self.hiddenPixels() > 0) self.marquee.tick(elapsed_ms);
    }

    fn drawTiles(self: *const Home, canvas: *kit.Canvas, context: kit.Context, favourites: []const Favourite) void {
        const tiles = self.layout.page(self.place.page);
        drawWallpaper(canvas, context, tiles.len);
        for (tiles, 0..) |index, slot| {
            const is_selected = slot == self.place.slot;
            const shown = &self.layout.apps[index];
            const rect = tileRect(slot);
            shown.drawTile(canvas, context.theme, rect, is_selected, if (is_selected) self.marquee.offset(self.hiddenPixels()) else 0);
            drawKeys(canvas, context.theme, rect, slot, favouriteKey(favourites, shown.key()), is_selected);
            if (is_selected and self.mode == .moving) canvas.stroke(rect, 2, context.theme.highlight);
        }
        var buffer: [max_title]u8 = undefined;
        kit.widgets.drawTitleBar(canvas, context.theme, self.title(&buffer), context.status);
        const keys: []const kit.widgets.Hint = if (self.mode == .moving) &moving_hints else &hints;
        kit.help.offer(context, keys, if (self.mode == .moving) &everywhere else &(others ++ everywhere));
        kit.widgets.drawHintBarWith(canvas, context.theme, keys, .{ .count = self.layout.pageCount(), .current = self.place.page }, .tight);
    }

    pub fn render(self: *const Home, canvas: *kit.Canvas, context: kit.Context, favourites: []const Favourite) void {
        switch (self.mode) {
            .tiles, .moving => self.drawTiles(canvas, context, favourites),
            .menu, .favourite, .reset => kit.ui.draw(&MenuFrame{ .home = self, .favourites = favourites }, canvas, context),
        }
    }
};

const max_title = 16 + apps.max_name;

/// The menu of an app and what it leads to, for the kit to draw.
const MenuFrame = struct {
    home: *const Home,
    favourites: []const Favourite,

    /// The app that the menu is for.
    fn header(self: *const MenuFrame, b: kit.Builder) kit.Element {
        const app = self.home.app();
        var buffer: [apps.max_name]u8 = undefined;
        // The room below keeps the list from covering the letters that reach under their line.
        return b.row(.{
            app.iconOn(b, .background).color(.icon),
            b.column(.{
                b.text(app.title(&buffer)).ellipsis().color(.name),
                b.text(if (app.isOfficial()) "Official App" else if (app.kind == null) "Installed" else "Built In"),
            }).grow(),
        }).gap(.medium).alignment(.center).paddingX(.small).paddingBottom(.small);
    }

    fn menuList(self: *const MenuFrame, b: kit.Builder) kit.Element {
        var buffer: [max_entries]Entry = undefined;
        var labels: [max_entries][]const u8 = undefined;
        const shown = self.home.entries(&buffer);
        for (shown, labels[0..shown.len]) |entry, *label| label.* = entry.label();
        return b.menu(&self.home.menu, labels[0..shown.len]).fillWidth();
    }

    /// The favourite keys, and what each opens now.
    fn keyList(self: *const MenuFrame, b: kit.Builder) kit.Element {
        var list: [favourite_keys.len]kit.Element = undefined;
        const own = favouriteSlot(self.favourites, self.home.app().key());
        for (&list, self.favourites, 0..) |*row, *favourite, slot| {
            var buffer: [apps.max_name]u8 = undefined;
            // An app that is gone has only its key.
            const name = if (favourite.name()) |kept| b.text(if (self.home.layout.find(kept)) |index| self.home.layout.apps[index].title(&buffer) else kept).color(.name) else b.text("Free").color(.muted);
            row.* = b.selectable(b.row(.{ b.keyBadge(favourite_keys[slot..][0..1]), name }).height(22).alignment(.center).gap(.medium).paddingX(.small), slot == own);
        }
        return b.column(&list);
    }

    pub fn view(self: *const MenuFrame, b: kit.Builder) kit.Screen {
        const home = self.home;
        b.help(&everywhere);
        var buffer: [max_title]u8 = undefined;
        const own = favouriteKey(self.favourites, home.app().key());
        const keys: kit.Hints = switch (home.mode) {
            .favourite => if (own) |key|
                kit.Hints.of(&.{.{ .key = "7-0", .action = "Choose" }}).with(b.format("{c}", .{key}), "Clear").with("Esc", "Back")
            else
                .of(&.{ .{ .key = "7-0", .action = "Choose" }, .{ .key = "Esc", .action = "Back" } }),
            else => .of(&menu_hints),
        };
        return .{
            .title = b.format("{s}", .{home.title(&buffer)}),
            .title_fit = .{ .moved = home.marquee.offset(home.hiddenPixels()) },
            .body = b.column(.{ self.header(b), if (home.mode == .favourite) self.keyList(b) else self.menuList(b) }),
            .hints = keys,
            .modal = switch (home.mode) {
                .reset => |*question| b.dialog(question),
                else => null,
            },
        };
    }
};

const default_favourites = (kit.settings.Values{}).favourites;

fn pressWith(home: *Home, key: @FieldType(kit.KeyEvent, "key"), favourites: *Favourites) Home.Outcome {
    const outcome = home.handleKey(.{ .key = key, .down = true }, favourites);
    // The runtime repeats a held key, and then it comes up.
    if (key == .named) _ = home.handleKey(.{ .key = key, .down = true, .repeat = true }, favourites);
    _ = home.handleKey(.{ .key = key, .down = false }, favourites);
    return outcome;
}

fn press(home: *Home, named: kit.NamedKey) Home.Outcome {
    var favourites = default_favourites;
    return pressWith(home, .{ .named = named }, &favourites);
}

fn pressKeys(home: *Home, keys: []const u8) void {
    var favourites = default_favourites;
    for (keys) |letter| _ = pressWith(home, .{ .character = letter }, &favourites);
}

/// The app that a digit opens.
fn pressDigit(home: *Home, digit: u8, favourites: []const Favourite) ?App {
    var copy: Favourites = favourites[0..favourite_keys.len].*;
    return switch (pressWith(home, .{ .character = digit }, &copy)) {
        .open => |app| app,
        else => null,
    };
}

fn expectSelected(home: *const Home, page: usize, name: []const u8) !void {
    try std.testing.expectEqual(page, home.place.page);
    try std.testing.expectEqualStrings(name, home.app().name);
}

/// Opens the menu of the selected tile and chooses an entry.
fn chooseEntry(home: *Home, entry: Entry) !Home.Outcome {
    home.openMenu();
    var buffer: [max_entries]Entry = undefined;
    const index = std.mem.indexOfScalar(Entry, home.entries(&buffer), entry) orelse return error.NotOffered;
    for (0..index) |_| pressKeys(home, "x");
    return press(home, .enter);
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

test "the arrows move between tiles and stop at the top and bottom" {
    var home: Home = .{};
    pressKeys(&home, "ff"); // already at the top
    try expectSelected(&home, 0, "settings");
    pressKeys(&home, "cx");
    try expectSelected(&home, 0, "ssh");
    pressKeys(&home, "xf");
    try expectSelected(&home, 0, "files");
}

test "the edge leads to the next page and back, in the same row" {
    var home: Home = .{};
    pressKeys(&home, "xccc"); // down, then right past the last tile
    try expectSelected(&home, 1, "listener");
    pressKeys(&home, "cc");
    try expectSelected(&home, 1, "infrared");
    pressKeys(&home, "zzz");
    try expectSelected(&home, 0, "tailscale");
    try std.testing.expect(home.select("key-lab"));
    // A held key stops at the last tile of the last page. A new press goes on to the first page.
    const held: kit.KeyEvent = .{ .key = .{ .character = 'c' }, .down = true, .repeat = true };
    var favourites = default_favourites;
    for (0..9) |_| _ = home.handleKey(held, &favourites);
    const last = home.place;
    try std.testing.expectEqual(home.layout.count - 1, last.page);
    pressKeys(&home, "c");
    try std.testing.expectEqual(0, home.place.page);
    pressKeys(&home, "z");
    try std.testing.expectEqual(last.page, home.place.page);
}

test "L and M turn whole pages, go round, and stop at the ends while held" {
    var home: Home = .{};
    const count = home.layout.count;
    pressKeys(&home, "c");
    for (1..count + 1) |turned| {
        pressKeys(&home, "m");
        try std.testing.expectEqual(turned % count, home.place.page);
        try std.testing.expect(home.place.slot < home.layout.page(home.place.page).len);
    }
    var favourites = default_favourites;
    _ = home.handleKey(.{ .key = .{ .named = .pgup }, .down = true }, &favourites);
    try std.testing.expectEqual(count - 1, home.place.page);
    _ = home.handleKey(.{ .key = .{ .named = .pgdn }, .down = true }, &favourites);
    try std.testing.expectEqual(0, home.place.page);
    for (0..count + 3) |_| _ = home.handleKey(.{ .key = .{ .character = 'm' }, .down = true, .repeat = true }, &favourites);
    try std.testing.expectEqual(count - 1, home.place.page);
}

test "enter opens the selected app, once for a press" {
    var home: Home = .{};
    pressKeys(&home, "c");
    try std.testing.expectEqualStrings("files", press(&home, .enter).open.name);
    var favourites = default_favourites;
    try std.testing.expect(home.handleKey(.{ .key = .{ .named = .enter }, .down = true, .repeat = true }, &favourites) == .none);
}

test "the menu of a seasonal tile hides it, and All Apps adds it only in its season" {
    const list = apps.bundled ++ apps.optional;
    var home: Home = .init(&list);
    home.setDate(try .parse("2026-12-24"));
    try std.testing.expect(home.select("christmas-tree"));
    var buffer: [max_entries]Entry = undefined;
    home.openMenu();
    try std.testing.expectEqualSlices(Entry, &.{ .favourite, .hide, .reset }, home.entries(&buffer));
    try std.testing.expect(home.choose(.hide) == .hidden);
    try std.testing.expectEqualStrings("firework", home.app().name);
    const tree = home.layout.find("christmas-tree").?;
    home.openMenuOf(tree);
    try std.testing.expectEqualSlices(Entry, &.{ .add, .favourite }, home.entries(&buffer));
    try std.testing.expect(home.choose(.add) == .ordered);
    try std.testing.expect(home.select("christmas-tree"));
    home.setDate(try .parse("2027-03-01"));
    home.openMenuOf(tree);
    try std.testing.expectEqualSlices(Entry, &.{.favourite}, home.entries(&buffer));
}

test "an installed app gets its own page and can be selected by name" {
    const list = apps.bundled ++ [_]App{.{ .name = "christmas-tree", .program = "/apps/christmas-tree/app" }};
    var home: Home = .init(&list);
    try std.testing.expect(home.select("christmas-tree"));
    try std.testing.expectEqual(6, home.place.page);
    try std.testing.expect(!home.select("nothing"));
    try std.testing.expectEqualStrings("/apps/christmas-tree/app", press(&home, .enter).open.program.?);
}

test "key releases are ignored" {
    var home: Home = .{};
    var favourites = default_favourites;
    for ("c1") |letter| try std.testing.expect(home.handleKey(.{ .key = .{ .character = letter }, .down = false }, &favourites) == .none);
    try expectSelected(&home, 0, "settings");
}

test "1 to 6 open the visible tiles of the page" {
    var home: Home = .{};
    try std.testing.expectEqualStrings("settings", pressDigit(&home, '1', &default_favourites).?.name);
    try std.testing.expectEqualStrings("tailscale", pressDigit(&home, '6', &default_favourites).?.name);
    pressKeys(&home, "xccc");
    try std.testing.expectEqualStrings("gps", pressDigit(&home, '2', &default_favourites).?.name);
    try expectSelected(&home, 1, "listener"); // a number doesn't move the selection
    // Empty positions of a partial page open nothing.
    try std.testing.expect(home.select("trace"));
    try std.testing.expectEqualStrings("key-lab", pressDigit(&home, '3', &default_favourites).?.name);
    for ("456") |digit| try std.testing.expect(pressDigit(&home, digit, &default_favourites) == null);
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
    try std.testing.expect(home.handleKey(.{ .key = .{ .character = '7' }, .down = true, .ctrl = true }, &favourites) == .none);
}

test "tab opens the menu of a tile, and esc leaves it" {
    var home: Home = .{};
    home.openMenu();
    var buffer: [max_entries]Entry = undefined;
    // Settings can't be hidden.
    try std.testing.expectEqualSlices(Entry, &.{ .move, .favourite, .reset }, home.entries(&buffer));
    pressKeys(&home, "c1"); // no tile moves or opens behind the menu
    _ = press(&home, .esc);
    try std.testing.expect(home.mode == .tiles);
    pressKeys(&home, "c");
    home.openMenu();
    try std.testing.expectEqualSlices(Entry, &.{ .move, .favourite, .hide, .reset }, home.entries(&buffer));
    // The settings file keeps a favourite as one word.
    const list = [_]App{.{ .name = "hello world" }};
    home = .init(&list);
    try std.testing.expectEqualSlices(Entry, &.{.reset}, home.entries(&buffer));
}

test "a moved tile stays where enter drops it, and esc puts it back" {
    var home: Home = .{};
    try std.testing.expect(try chooseEntry(&home, .move) == .none);
    pressKeys(&home, "xccc"); // to the second row, then over the edge
    try expectSelected(&home, 1, "settings");
    try std.testing.expectEqualStrings("listener", home.layout.at(.{ .page = 0, .slot = 5 }).name);
    _ = press(&home, .esc);
    try std.testing.expect(home.mode == .tiles);
    try expectSelected(&home, 0, "settings");
    try std.testing.expect(home.layout.isSame(&layouts.initial));
    // Dropped where it was, nothing changed that would need saving.
    _ = try chooseEntry(&home, .move);
    try std.testing.expect(press(&home, .enter) == .none);
    _ = try chooseEntry(&home, .move);
    pressKeys(&home, "c");
    try std.testing.expect(press(&home, .enter) == .ordered);
    try std.testing.expect(home.mode == .tiles);
    try std.testing.expectEqualStrings("files", home.layout.at(.{}).name);
}

test "a favourite key goes to the app, and the same key again clears it" {
    var home: Home = .{};
    var favourites = default_favourites; // messages, ssh, terminal, files
    try std.testing.expect(home.select("gps"));
    _ = try chooseEntry(&home, .favourite);
    try std.testing.expect(pressWith(&home, .{ .character = '5' }, &favourites) == .none);
    try std.testing.expect(pressWith(&home, .{ .character = '8' }, &favourites) == .favourites);
    try std.testing.expect(home.mode == .tiles);
    try std.testing.expectEqual('8', favouriteKey(&favourites, "gps").?);
    try std.testing.expectEqual(null, favouriteKey(&favourites, "ssh"));
    // Another key: an app has one.
    _ = try chooseEntry(&home, .favourite);
    _ = pressWith(&home, .{ .character = '9' }, &favourites);
    try std.testing.expectEqual('9', favouriteKey(&favourites, "gps").?);
    try std.testing.expectEqual(null, favourites[1].name());
    _ = try chooseEntry(&home, .favourite);
    try std.testing.expect(pressWith(&home, .{ .character = '9' }, &favourites) == .favourites);
    try std.testing.expectEqual(null, favouriteKey(&favourites, "gps"));
    // Esc goes back to the menu and changes nothing.
    _ = try chooseEntry(&home, .favourite);
    try std.testing.expect(pressWith(&home, .{ .named = .esc }, &favourites) == .none);
    try std.testing.expect(home.mode == .menu);
}

test "an official app with the name of another has its own tile and its own favourite key" {
    const list = apps.bundled ++ [_]App{.{ .id = "official:pet", .name = "files", .program = "/opt/files", .foreign = true }};
    // It came after Qubix, so it is on Home.
    var home: Home = .{ .layout = Layout.arrange(&list, "before\n").layout };
    var favourites = default_favourites;
    try std.testing.expect(home.select("files"));
    try expectSelected(&home, 0, "files");
    try std.testing.expect(home.select("official:pet"));
    try expectSelected(&home, 6, "files");
    _ = try chooseEntry(&home, .favourite);
    try std.testing.expect(pressWith(&home, .{ .character = '9' }, &favourites) == .favourites);
    try std.testing.expectEqualStrings("/opt/files", pressDigit(&home, '9', &favourites).?.program.?);
    try std.testing.expectEqual(null, pressDigit(&home, '0', &favourites).?.program); // still the built-in one
    // The same list again keeps the selection.
    try std.testing.expect(!home.show(&list));
    try std.testing.expectEqualStrings("official:pet", home.app().key());
}

/// Opens the menu of an app of All Apps and chooses an entry.
fn chooseListed(home: *Home, key: []const u8, entry: Entry, favourites: *Favourites) !Home.Outcome {
    home.openMenuOf(home.layout.find(key).?);
    var buffer: [max_entries]Entry = undefined;
    const index = std.mem.indexOfScalar(Entry, home.entries(&buffer), entry) orelse return error.NotOffered;
    for (0..index) |_| _ = pressWith(home, .{ .character = 'x' }, favourites);
    return pressWith(home, .{ .named = .enter }, favourites);
}

/// Fails unless the place is a tile of a page that is there.
fn expectValid(home: *const Home) !void {
    try std.testing.expect(home.place.page < home.layout.pageCount());
    try std.testing.expect(home.place.slot < home.layout.page(home.place.page).len);
}

test "the selected tile stays selected when a page or a tile comes back before it" {
    const list = apps.bundled ++ apps.optional ++ [_]App{.{ .name = "pet", .program = "/apps/pet/app" }};
    var home: Home = .init(&list);
    home.setDate(try .parse("2026-12-26"));
    // The installed app has a page of its own, before the last one.
    try std.testing.expect(home.select("pet"));
    try std.testing.expect(try chooseEntry(&home, .hide) == .hidden);
    try expectValid(&home);
    try std.testing.expect(home.select("firework"));
    const page = home.place.page;
    home.unhide("pet");
    try std.testing.expectEqual(page + 1, home.place.page);
    try std.testing.expectEqualStrings("firework", home.app().key());
    // The same from the menu of All Apps.
    home.layout.hide(home.layout.placeOf(home.layout.find("pet").?).?);
    try std.testing.expect(home.select("firework"));
    var favourites = default_favourites;
    try std.testing.expect(try chooseListed(&home, "pet", .add, &favourites) == .ordered);
    try std.testing.expectEqualStrings("firework", home.app().key());
    // The catalogue and the tree come back before it on the same page.
    for ([_][]const u8{ "catalogue", "christmas-tree" }) |key| {
        try std.testing.expect(home.select(key));
        try std.testing.expect(try chooseEntry(&home, .hide) == .hidden);
        try std.testing.expect(home.select("firework"));
        try std.testing.expectEqual(1, home.place.slot);
        home.unhide(key);
        try std.testing.expectEqual(2, home.place.slot);
        try std.testing.expectEqualStrings("firework", home.app().key());
        try std.testing.expectEqual(page + 1, home.place.page);
    }
}

test "whatever changes the layout, the selection is on a tile, and on the same one as long as it is there" {
    const list = apps.bundled ++ apps.optional ++ [_]App{ .{ .name = "pet" }, .{ .id = "official:dice", .name = "Dice Cup" } };
    const shorter = apps.bundled ++ apps.optional;
    var prng: std.Random.DefaultPrng = .init(0x0e14);
    const random = prng.random();
    var home: Home = .init(&list);
    for (0..20_000) |_| {
        _ = home.select(home.layout.apps[random.uintLessThan(usize, home.layout.apps.len)].key());
        const selected = home.app().key();
        const key = home.layout.apps[random.uintLessThan(usize, home.layout.apps.len)].key();
        switch (random.uintLessThan(u8, 8)) {
            0, 1, 2 => home.unhide(key),
            3, 4 => {
                home.openMenuOf(home.layout.find(key).?);
                if (home.tile()) |place| if (home.mode == .menu and home.layout.canHide(place)) {
                    _ = home.choose(.hide_from);
                };
                home.cancel();
            },
            5 => home.setDate(.fromDays(random.uintLessThan(u16, 30_000))),
            6 => home.takeBefore("official:dice"),
            else => _ = home.show(if (random.boolean()) &list else &shorter),
        }
        try expectValid(&home);
        const index = home.layout.find(selected) orelse continue;
        if (home.layout.placeOf(index) != null) try std.testing.expectEqualStrings(selected, home.app().key());
    }
}

test "a hidden tile goes, and Reset Home brings everything back after asking" {
    var home: Home = .{};
    try std.testing.expect(home.select("key-lab"));
    try std.testing.expect(try chooseEntry(&home, .hide) == .hidden);
    try expectSelected(&home, 5, "bank-shot");
    // Its favourite and the tour still find it.
    try std.testing.expectEqualStrings("key-lab", home.find("key-lab").?.name);
    try std.testing.expect(!home.select("key-lab"));
    // The question starts on Keep.
    _ = try chooseEntry(&home, .reset);
    try std.testing.expect(home.mode == .reset);
    try std.testing.expect(press(&home, .enter) == .none);
    try std.testing.expect(home.mode == .menu);
    _ = press(&home, .esc);
    _ = try chooseEntry(&home, .reset);
    pressKeys(&home, "c");
    try std.testing.expect(press(&home, .enter) == .ordered);
    try std.testing.expect(home.layout.isSame(&layouts.initial));
    try expectSelected(&home, 5, "bank-shot");
}

test "Remove comes into the open menu without moving the selection, and goes with the menu" {
    var home: Home = .{};
    home.setRemovable(true); // the menu has closed meanwhile
    try std.testing.expect(!home.removable);
    pressKeys(&home, "c");
    home.openMenu();
    pressKeys(&home, "xxx");
    var buffer: [max_entries]Entry = undefined;
    try std.testing.expectEqual(Entry.reset, home.entries(&buffer)[home.menu.selected]);
    home.setRemovable(true);
    try std.testing.expectEqual(Entry.reset, home.entries(&buffer)[home.menu.selected]);
    try std.testing.expectEqualSlices(Entry, &.{ .move, .favourite, .hide, .remove, .reset }, home.entries(&buffer));
    pressKeys(&home, "f");
    try std.testing.expect(press(&home, .enter) == .remove);
    home.cancel();
    try std.testing.expect(!home.removable);
}

test "a new list keeps the order and the selection, and undoes a move in progress" {
    var home: Home = .{};
    _ = try chooseEntry(&home, .move);
    pressKeys(&home, "c");
    _ = press(&home, .enter);
    try std.testing.expect(home.select("rust"));
    _ = try chooseEntry(&home, .move);
    pressKeys(&home, "z");
    const list = [_]App{.{ .name = "alpha" }} ++ apps.bundled;
    try std.testing.expect(home.show(&list));
    try expectSelected(&home, 4, "rust");
    try std.testing.expectEqual(3, home.place.slot);
    try std.testing.expectEqualStrings("files", home.layout.at(.{}).name);
    try std.testing.expectEqualStrings("alpha", home.layout.at(.{ .page = 6 }).name);
    // Its app went: the selection stays on the nearest tile.
    try std.testing.expect(home.select("alpha"));
    try std.testing.expect(!home.show(&apps.bundled));
    try expectSelected(&home, 5, "trace");
}

test "only a selected name that doesn't fit needs time, on its tile and in the title of the menu" {
    const list = [_]App{ .{ .name = "short" }, .{ .name = "christmas-tree" }, .{ .name = "a-very-long-name-for-an-app" } };
    var home: Home = .init(&list);
    try std.testing.expectEqual(null, home.tickInterval());
    pressKeys(&home, "c");
    try std.testing.expect(home.tickInterval() != null);
    home.tick(1500);
    try std.testing.expect(home.marquee.offset(home.hiddenPixels()) > 0);
    // Its name fits the title of the menu, but the longer one doesn't.
    home.openMenu();
    try std.testing.expectEqual(null, home.tickInterval());
    _ = press(&home, .esc);
    pressKeys(&home, "c");
    try std.testing.expectEqual(0, home.marquee.elapsed_ms); // another name starts at its start
    home.openMenu();
    try std.testing.expect(home.tickInterval() != null);
}

test "Reset Home takes the official apps from before off Home again, and keeps a tile selected" {
    const list = apps.bundled ++ [_]App{ .{ .name = "pet" }, .{ .id = "official:dice", .name = "Dice Cup" } };
    var home: Home = .init(&list);
    try std.testing.expect(!home.select("official:dice"));
    home.unhide("official:dice");
    try std.testing.expect(home.select("pet"));
    try std.testing.expect(try chooseEntry(&home, .hide) == .hidden);
    try expectSelected(&home, 6, "Dice Cup");
    _ = try chooseEntry(&home, .reset);
    pressKeys(&home, "c");
    try std.testing.expect(press(&home, .enter) == .ordered);
    try std.testing.expect(home.layout.isSame(&Layout.arrange(&list, "").layout));
    try expectSelected(&home, 6, "pet");
}

test "the menu for All Apps adds and hides an app, and the selected tile stays selected" {
    const list = apps.bundled ++ [_]App{.{ .id = "official:dice", .name = "Dice Cup" }};
    var home: Home = .init(&list);
    var favourites = default_favourites;
    try std.testing.expect(home.select("gps"));
    home.openMenuOf(home.layout.find("official:dice").?);
    var buffer: [max_entries]Entry = undefined;
    try std.testing.expectEqualSlices(Entry, &.{ .add, .favourite }, home.entries(&buffer));
    var title: [max_title]u8 = undefined;
    try std.testing.expectEqualStrings("All Apps / Dice Cup", home.title(&title));
    _ = press(&home, .esc);
    try expectSelected(&home, 1, "gps");
    try std.testing.expect(try chooseListed(&home, "official:dice", .add, &favourites) == .ordered);
    try std.testing.expect(home.layout.placeOf(home.layout.find("official:dice").?) != null);
    try expectSelected(&home, 1, "gps");
    // The tile before it goes, and it moves up.
    try std.testing.expect(try chooseListed(&home, "keyboard", .hide_from, &favourites) == .ordered);
    try expectSelected(&home, 1, "gps");
    try std.testing.expectEqual(0, home.place.slot);
    // The selected one goes: the nearest takes its place.
    _ = try chooseListed(&home, "gps", .hide_from, &favourites);
    try expectSelected(&home, 1, "messages");
    // A favourite key goes to the app of the list, not to the selected tile.
    _ = try chooseListed(&home, "official:dice", .favourite, &favourites);
    try std.testing.expect(pressWith(&home, .{ .character = '7' }, &favourites) == .favourites);
    try std.testing.expectEqualStrings("official:dice", favourites[0].name().?);
    try std.testing.expect(home.mode == .tiles and home.listed == null);
    // Settings stays on Home.
    home.openMenuOf(home.layout.find("settings").?);
    try std.testing.expectEqualSlices(Entry, &.{.favourite}, home.entries(&buffer));
}

test "the last tile can't be hidden from All Apps either, and a menu without entries stays closed" {
    const list = [_]App{ .{ .name = "hello world" }, .{ .name = "pet" } };
    var home: Home = .init(&list);
    var favourites = default_favourites;
    _ = try chooseListed(&home, "pet", .hide_from, &favourites);
    try expectSelected(&home, 0, "hello world");
    home.openMenuOf(0);
    try std.testing.expect(home.mode == .tiles and home.listed == null);
}
