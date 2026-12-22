//! The order of Home: which app is on which page, and which apps are hidden. It is kept in
//! home.conf beside the settings file, a line for each page and one for the hidden apps:
//!
//!     page settings, files, terminal
//!     page messages, gps
//!     hidden scope
//!
//! An official app is there by its id, such as official:tide-table (see apps.zig).
//!
//! The file orders apps, and never decides which there are. An app that it doesn't name is
//! added at the end, so a broken file loses only the order.

const std = @import("std");
const apps = @import("apps.zig");

const App = apps.App;

pub const columns = 3;
pub const rows = 2;
const per_page = apps.per_page;
/// Enough for every app on full pages, and for some that the user leaves partly empty.
pub const max_pages = 32;
/// The longest home.conf: every name or id with its comma, a word for each line, and the comment.
pub const max_text = apps.max_apps * (@max(apps.max_name, apps.max_id) + 2) + max_pages * 8 + 512;

const comment = "# The order of Home: a line for each page, and one for the hidden apps.\n";

pub const Direction = enum { up, down, left, right };

/// A tile: its page, and its place on the page.
pub const Place = struct { page: usize = 0, slot: usize = 0 };

const Page = struct {
    /// Apps by their index in the list.
    slots: [per_page]u8 = undefined,
    count: usize = 0,

    fn insert(self: *Page, slot: usize, app: u8) void {
        std.mem.copyBackwards(u8, self.slots[slot + 1 .. self.count + 1], self.slots[slot..self.count]);
        self.slots[slot] = app;
        self.count += 1;
    }

    fn remove(self: *Page, slot: usize) void {
        std.mem.copyForwards(u8, self.slots[slot .. self.count - 1], self.slots[slot + 1 .. self.count]);
        self.count -= 1;
    }
};

const AppSet = std.StaticBitSet(apps.max_apps);

/// Whether home.conf means this app. There a comma ends a name, so one in the name is a space.
fn isNamed(app: *const App, written: []const u8) bool {
    if (app.key().len != written.len) return false;
    for (app.key(), written) |own, other| if ((if (own == ',') ' ' else own) != other) return false;
    return true;
}

pub const Layout = struct {
    /// Every app, those that come with the system first.
    apps: []const App,
    pages: [max_pages]Page = @splat(.{}),
    count: usize = 0,
    hidden: AppSet = .empty,

    pub const Arranged = struct {
        layout: Layout,
        /// The text didn't name every app, so the order is new.
        is_new: bool,
    };

    pub fn page(self: *const Layout, index: usize) []const u8 {
        const shown = &self.pages[index];
        return shown.slots[0..shown.count];
    }

    pub fn at(self: *const Layout, place: Place) *const App {
        return &self.apps[self.page(place.page)[place.slot]];
    }

    /// The app with this name, or this id for an official one, hidden or not.
    pub fn find(self: *const Layout, key: []const u8) ?usize {
        for (self.apps, 0..) |*app, index| if (std.mem.eql(u8, app.key(), key)) return index;
        return null;
    }

    /// Where Home shows an app. Null when it is hidden.
    pub fn placeOf(self: *const Layout, app: usize) ?Place {
        for (0..self.count) |index| {
            if (std.mem.indexOfScalar(u8, self.page(index), @intCast(app))) |slot| return .{ .page = index, .slot = slot };
        }
        return null;
    }

    fn addPage(self: *Layout, app: u8) void {
        self.pages[self.count] = .{};
        self.pages[self.count].insert(0, app);
        self.count += 1;
    }

    /// The page where an app starts: one that comes with the system goes to its kind, where most
    /// of them are, and an installed one after those before it. Null when no such page has room.
    fn ownPage(self: *const Layout, kind: ?apps.Kind) ?usize {
        var best: ?usize = null;
        var most: usize = 0;
        for (0..self.count) |index| {
            if (kind == null and index + 1 < self.count) continue;
            var same: usize = 0;
            for (self.page(index)) |app| {
                if (self.apps[app].kind == kind) same += 1;
            }
            if (same <= most or self.pages[index].count == per_page) continue;
            best = index;
            most = same;
        }
        return best;
    }

    /// Puts an app that isn't on Home on its page, or else on a new last one.
    fn add(self: *Layout, app: usize) void {
        const own = self.ownPage(self.apps[app].kind) orelse if (self.count < max_pages)
            return self.addPage(@intCast(app))
        else for (self.pages, 0..) |any, index| {
            // All pages hold more than all apps, so one has room.
            if (any.count < per_page) break index;
        } else unreachable;
        const target = &self.pages[own];
        target.insert(target.count, @intCast(app));
    }

    /// The order that a text says, without the apps that aren't there. Those it doesn't name
    /// come after, each on a page of its kind when there is room.
    pub fn arrange(list: []const App, text: []const u8) Arranged {
        var layout: Layout = .{ .apps = list };
        var known: AppSet = .empty;
        var lines = std.mem.tokenizeAny(u8, text, "\r\n");
        while (lines.next()) |line| {
            var parts = std.mem.splitScalar(u8, line, ' ');
            const word = parts.first();
            const is_page = std.mem.eql(u8, word, "page");
            if (!is_page and !std.mem.eql(u8, word, "hidden")) continue;
            var starts_page = true;
            var names = std.mem.tokenizeScalar(u8, parts.rest(), ',');
            while (names.next()) |name| {
                const written = std.mem.trim(u8, name, " \t");
                const app = for (list, 0..) |*app, index| {
                    if (!known.isSet(index) and isNamed(app, written)) break index;
                } else continue;
                if (!is_page) {
                    if (isPinned(&list[app])) continue;
                    layout.hidden.set(app);
                } else if (starts_page) {
                    if (layout.count == max_pages) continue;
                    layout.addPage(@intCast(app));
                    starts_page = false;
                } else {
                    const last = &layout.pages[layout.count - 1];
                    if (last.count == per_page) continue;
                    last.insert(last.count, @intCast(app));
                }
                known.set(app);
            }
        }
        var is_new = false;
        for (list, 0..) |app, index| if (!known.isSet(index)) {
            layout.add(index);
            // An order that nobody changed needs no file, but installed apps keep theirs.
            if (text.len > 0 or app.kind == null) is_new = true;
        };
        // A text may hide every app where Settings is missing.
        if (layout.count == 0 and list.len > 0) layout.show(0);
        return .{ .layout = layout, .is_new = is_new };
    }

    fn writeNames(self: *const Layout, writer: *std.Io.Writer, word: []const u8, app: usize, is_first: bool) !void {
        if (is_first) try writer.print("{s} ", .{word}) else try writer.writeAll(", ");
        for (self.apps[app].key()) |character| try writer.writeByte(if (character == ',') ' ' else character);
    }

    /// The text of home.conf.
    pub fn write(self: *const Layout, writer: *std.Io.Writer) !void {
        try writer.writeAll(comment);
        for (0..self.count) |index| {
            for (self.page(index), 0..) |app, slot| try self.writeNames(writer, "page", app, slot == 0);
            try writer.writeByte('\n');
        }
        var hidden = self.hidden.iterator(.{});
        var is_first = true;
        while (hidden.next()) |app| : (is_first = false) try self.writeNames(writer, "hidden", app, is_first);
        if (!is_first) try writer.writeByte('\n');
    }

    pub fn isSame(self: *const Layout, other: *const Layout) bool {
        if (self.count != other.count or !self.hidden.eql(other.hidden)) return false;
        for (0..self.count) |index| if (!std.mem.eql(u8, self.page(index), other.page(index))) return false;
        return true;
    }

    fn removeFrom(self: *Layout, place: Place) void {
        self.pages[place.page].remove(place.slot);
        if (self.pages[place.page].count > 0) return;
        std.mem.copyForwards(Page, self.pages[place.page .. self.count - 1], self.pages[place.page + 1 .. self.count]);
        self.count -= 1;
    }

    fn isAlone(self: *const Layout) bool {
        return self.count == 1 and self.pages[0].count == 1;
    }

    /// Whether a tile can go to another place.
    pub fn canMove(self: *const Layout) bool {
        return !self.isAlone();
    }

    /// Whether a tile can go off Home. Settings stays, and so does the last tile.
    pub fn canHide(self: *const Layout, place: Place) bool {
        return !isPinned(self.at(place)) and !self.isAlone();
    }

    /// Takes a tile off Home. Its page closes up, and goes when it was the last one there.
    pub fn hide(self: *Layout, place: Place) void {
        self.hidden.set(self.page(place.page)[place.slot]);
        self.removeFrom(place);
    }

    /// Puts a hidden app on Home again, where a new one would go.
    pub fn show(self: *Layout, app: usize) void {
        if (!self.hidden.isSet(app)) return;
        self.hidden.unset(app);
        self.add(app);
    }

    /// The nearest tile, such as after one went away.
    pub fn nearest(self: *const Layout, place: Place) Place {
        const index = @min(place.page, self.count - 1);
        return .{ .page = index, .slot = @min(place.slot, self.pages[index].count - 1) };
    }

    /// The tile beside another one. The edge leads to the next page, in the same row if it has
    /// one. At the end it is the tile itself.
    pub fn step(self: *const Layout, place: Place, direction: Direction) Place {
        const last = self.pages[place.page].count - 1;
        const column = place.slot % columns;
        switch (direction) {
            .up => return .{ .page = place.page, .slot = if (place.slot >= columns) place.slot - columns else place.slot },
            .down => return .{ .page = place.page, .slot = if (place.slot + columns <= last) place.slot + columns else place.slot },
            .left => if (column > 0) return .{ .page = place.page, .slot = place.slot - 1 } else if (place.page > 0) return self.enter(place, place.page - 1, columns - 1),
            .right => if (column < columns - 1 and place.slot < last) return .{ .page = place.page, .slot = place.slot + 1 } else if (place.page + 1 < self.count) return self.enter(place, place.page + 1, 0),
        }
        return place;
    }

    fn enter(self: *const Layout, from: Place, index: usize, column: usize) Place {
        const last = self.pages[index].count - 1;
        const row = from.slot / columns * columns;
        return .{ .page = index, .slot = @min(if (row > last) column else row + column, last) };
    }

    /// Moves a tile one place and says where it went. It changes places with the tile there, but
    /// on another page with room it goes in between the others. Right of the last page is a new
    /// one.
    pub fn carry(self: *Layout, from: Place, direction: Direction) Place {
        const app = self.page(from.page)[from.slot];
        const to = self.step(from, direction);
        if (to.page != from.page and self.pages[to.page].count < per_page) {
            const target = &self.pages[to.page];
            // From the right it goes after the tile it meets, when the row has room there.
            const is_after = direction == .left and to.slot % columns < columns - 1;
            const slot = if (is_after) to.slot + 1 else to.slot;
            target.insert(slot, app);
            const pages_before = self.count;
            self.removeFrom(from);
            const has_moved_up = self.count < pages_before and to.page > from.page;
            return .{ .page = if (has_moved_up) to.page - 1 else to.page, .slot = slot };
        }
        const is_at_end = direction == .right and to.page == from.page and to.slot == from.slot;
        if (is_at_end and self.pages[from.page].count > 1 and self.count < max_pages) {
            self.pages[from.page].remove(from.slot);
            self.addPage(app);
            return .{ .page = self.count - 1, .slot = 0 };
        }
        self.pages[from.page].slots[from.slot] = self.pages[to.page].slots[to.slot];
        self.pages[to.page].slots[to.slot] = app;
        return to;
    }
};

/// Where the file with the order is: home.conf beside the settings file.
pub fn pathBeside(settings_path: []const u8, buffer: []u8) ?[]const u8 {
    const folder = std.fs.path.dirname(settings_path) orelse ".";
    return std.fmt.bufPrint(buffer, "{s}/home.conf", .{folder}) catch null;
}

/// Orders the apps as the file says. Without one they come in the order Home starts with.
pub fn load(io: std.Io, path: []const u8, list: []const App) Layout.Arranged {
    var buffer: [max_text]u8 = undefined;
    return Layout.arrange(list, std.Io.Dir.cwd().readFile(io, path, &buffer) catch "");
}

/// Writes a new file beside the old one and renames it over, so a failed save never leaves half
/// a file.
pub fn save(io: std.Io, path: []const u8, layout: *const Layout) !void {
    const cwd = std.Io.Dir.cwd();
    if (std.fs.path.dirname(path)) |folder| try cwd.createDirPath(io, folder);
    var temporary_buffer: [1024]u8 = undefined;
    const temporary = try std.fmt.bufPrint(&temporary_buffer, "{s}.new", .{path});
    var buffer: [max_text]u8 = undefined;
    var writer: std.Io.Writer = .fixed(&buffer);
    try layout.write(&writer);
    cwd.writeFile(io, .{ .sub_path = temporary, .data = writer.buffered() }) catch |err| {
        cwd.deleteFile(io, temporary) catch {};
        return err;
    };
    try cwd.rename(temporary, cwd, path, io);
}

/// Settings always has a tile: it leads to everything else.
fn isPinned(app: *const App) bool {
    return app.kind == .system and std.mem.eql(u8, app.name, "settings");
}

/// The order of the apps that come with the system, as Home starts with it.
pub const initial: Layout = initial: {
    @setEvalBranchQuota(200_000);
    break :initial Layout.arrange(&apps.bundled, "").layout;
};

fn expectPage(layout: *const Layout, index: usize, names: []const []const u8) !void {
    try std.testing.expectEqual(names.len, layout.pages[index].count);
    for (names, 0..) |name, slot| try std.testing.expectEqualStrings(name, layout.at(.{ .page = index, .slot = slot }).name);
}

/// Every app is in one place: on one page or hidden. No page is empty.
pub fn expectWhole(layout: *const Layout) !void {
    var found = layout.hidden;
    var total = layout.hidden.count();
    try std.testing.expect(layout.count > 0);
    for (0..layout.count) |index| {
        try std.testing.expect(layout.pages[index].count > 0);
        for (layout.page(index)) |app| {
            try std.testing.expect(!found.isSet(app));
            found.set(app);
            total += 1;
        }
    }
    try std.testing.expectEqual(layout.apps.len, total);
}

fn textOf(layout: *const Layout, buffer: []u8) ![]const u8 {
    var writer: std.Io.Writer = .fixed(buffer);
    try layout.write(&writer);
    return writer.buffered();
}

/// Apps called a, b, c and so on, installed.
fn sample(comptime count: usize) [count]App {
    var list: [count]App = undefined;
    for (&list, 0..) |*app, index| app.* = .{ .name = "abcdefghijklmnopqrstuvwxyz"[index..][0..1] };
    return list;
}

test "Home starts with a page for each kind, then the installed apps" {
    const list = apps.bundled ++ [_]App{ .{ .name = "alpha" }, .{ .name = "beta" } };
    const arranged = Layout.arrange(&list, "");
    try std.testing.expectEqual(6, arranged.layout.count);
    try expectPage(&arranged.layout, 0, &.{ "settings", "files", "terminal", "network", "ssh", "tailscale" });
    try expectPage(&arranged.layout, 1, &.{ "keyboard", "gps", "messages", "listener", "nfc", "infrared" });
    try expectPage(&arranged.layout, 2, &.{ "store", "calculator", "camera", "recorder", "scope", "tracker" });
    try expectPage(&arranged.layout, 3, &.{ "editor", "python", "ocaml", "rust", "go" });
    try expectPage(&arranged.layout, 4, &.{ "trace", "bank-shot", "key-lab" });
    try expectPage(&arranged.layout, 5, &.{ "alpha", "beta" });
    // Installed apps have an order to keep. What only comes with the system needs no file.
    try std.testing.expect(arranged.is_new);
    try std.testing.expect(!Layout.arrange(&apps.bundled, "").is_new);
    try std.testing.expectEqual(5, initial.count);
}

test "the text brings the same order back" {
    const list = apps.bundled ++ [_]App{ .{ .name = "Ink, slowly" }, .{ .name = "hello world" } };
    var layout = Layout.arrange(&list, "").layout;
    layout.hide(layout.placeOf(layout.find("scope").?).?);
    _ = layout.carry(.{ .page = 5, .slot = 1 }, .right);
    var buffer: [max_text]u8 = undefined;
    const text = try textOf(&layout, &buffer);
    const again = Layout.arrange(&list, text);
    try std.testing.expect(!again.is_new);
    try std.testing.expect(again.layout.isSame(&layout));
    try std.testing.expect(std.mem.endsWith(u8, text, "page Ink  slowly\npage hello world\nhidden scope\n"));
}

test "an official app keeps its place by its id, whatever its name" {
    const official: App = .{ .id = "official:pet", .name = "a" };
    const list = sample(2) ++ [_]App{official};
    const text = "page official:pet, b, a\n";
    const arranged = Layout.arrange(&list, text);
    try std.testing.expect(!arranged.is_new);
    try std.testing.expectEqual(2, arranged.layout.page(0)[0]);
    var buffer: [max_text]u8 = undefined;
    try std.testing.expect(std.mem.endsWith(u8, try textOf(&arranged.layout, &buffer), text));
    // A new one comes last, as any installed app.
    try std.testing.expect(Layout.arrange(&list, "page b, a").is_new);
    try std.testing.expectEqual(Place{ .page = 0, .slot = 2 }, Layout.arrange(&list, "page b, a").layout.placeOf(2).?);
}

test "a broken text loses the order, and never an app" {
    const list = sample(9);
    for ([_][]const u8{
        "nonsense\n\x00\xff\npages a\npage\nhidden\n",
        "page a, a, gone, ,b\nhidden b, c\npage a\npage c, d",
        "page a, b, c, d, e, f, g, h",
        "hidden a, b, c, d, e, f, g, h, i",
    }) |text| {
        const arranged = Layout.arrange(&list, text);
        try expectWhole(&arranged.layout);
        try std.testing.expect(arranged.layout.count > 0);
    }
    var layout = Layout.arrange(&list, "page a, a, gone, ,b\nhidden b, c\npage a\npage c, d").layout;
    try expectPage(&layout, 0, &.{ "a", "b" });
    try std.testing.expect(layout.hidden.isSet(2));
    // Settings stays on Home whatever the file says.
    layout = Layout.arrange(&apps.bundled, "hidden settings, files").layout;
    try expectPage(&layout, 0, &.{ "settings", "terminal", "network", "ssh", "tailscale" });
}

test "a new app comes last, or on the page of its kind, and a removed one leaves its place" {
    const text = "page files, trace\npage b, settings\npage a";
    const before = [_]App{ .{ .name = "settings", .kind = .system }, .{ .name = "files", .kind = .system }, .{ .name = "trace", .kind = .games }, .{ .name = "a" }, .{ .name = "b" } };
    try std.testing.expect(!Layout.arrange(&before, text).is_new);
    const after = [_]App{ .{ .name = "settings", .kind = .system }, .{ .name = "files", .kind = .system }, .{ .name = "key-lab", .kind = .games }, .{ .name = "editor", .kind = .code }, .{ .name = "0" }, .{ .name = "b" } };
    const arranged = Layout.arrange(&after, text);
    try std.testing.expect(arranged.is_new);
    try expectWhole(&arranged.layout);
    try expectPage(&arranged.layout, 0, &.{"files"});
    try expectPage(&arranged.layout, 1, &.{ "b", "settings" });
    // No page has a game or code any more, so each starts one.
    try expectPage(&arranged.layout, 2, &.{"key-lab"});
    try expectPage(&arranged.layout, 3, &.{"editor"});
    try expectPage(&arranged.layout, 4, &.{"0"});
}

test "a tile changes places on a full page, and goes in where there is room" {
    const list = sample(15);
    // a to f, g to l, and m to o.
    var layout = Layout.arrange(&list, "").layout;
    // Within a page it changes places.
    var place = layout.carry(.{ .page = 0, .slot = 0 }, .down);
    try expectPage(&layout, 0, &.{ "d", "b", "c", "a", "e", "f" });
    try std.testing.expectEqual(Place{ .page = 0, .slot = 3 }, place);
    // Over the edge to a full page: the tile there comes back.
    place = layout.carry(.{ .page = 0, .slot = 2 }, .right);
    try std.testing.expectEqual(Place{ .page = 1, .slot = 0 }, place);
    try expectPage(&layout, 0, &.{ "d", "b", "g", "a", "e", "f" });
    try expectPage(&layout, 1, &.{ "c", "h", "i", "j", "k", "l" });
    // To a page with room: it goes in, and its page closes up.
    place = layout.carry(.{ .page = 1, .slot = 2 }, .right);
    try std.testing.expectEqual(Place{ .page = 2, .slot = 0 }, place);
    try expectPage(&layout, 1, &.{ "c", "h", "j", "k", "l" });
    try expectPage(&layout, 2, &.{ "i", "m", "n", "o" });
    // And back from the left edge, to the end of the row.
    place = layout.carry(place, .left);
    try std.testing.expectEqual(Place{ .page = 1, .slot = 2 }, place);
    try expectPage(&layout, 1, &.{ "c", "h", "i", "j", "k", "l" });
    try expectWhole(&layout);
}

test "right of the last page is a new one, and a page left empty goes" {
    const list = sample(3);
    var layout = Layout.arrange(&list, "").layout;
    var place = layout.carry(.{ .page = 0, .slot = 2 }, .right);
    try std.testing.expectEqual(Place{ .page = 1, .slot = 0 }, place);
    try expectPage(&layout, 1, &.{"c"});
    // Alone on the last page it stays: another page would be the same.
    try std.testing.expectEqual(place, layout.carry(place, .right));
    try std.testing.expectEqual(2, layout.count);
    place = layout.carry(place, .left);
    try std.testing.expectEqual(1, layout.count);
    try expectPage(&layout, 0, &.{ "a", "b", "c" });
    // Its page goes also when it leaves to the right.
    _ = layout.carry(.{ .page = 0, .slot = 2 }, .right);
    layout.hide(.{ .page = 0, .slot = 1 });
    place = layout.carry(.{ .page = 0, .slot = 0 }, .right);
    try std.testing.expectEqual(Place{ .page = 0, .slot = 0 }, place);
    try expectPage(&layout, 0, &.{ "a", "c" });
    try expectWhole(&layout);
}

test "Settings and the last tile can't be hidden, and a hidden app comes back" {
    var layout = initial;
    try std.testing.expect(!layout.canHide(.{}));
    const scope = layout.find("scope").?;
    const place = layout.placeOf(scope).?;
    try std.testing.expect(layout.canHide(place));
    layout.hide(place);
    try std.testing.expectEqual(null, layout.placeOf(scope));
    try expectWhole(&layout);
    layout.show(scope);
    // On the page of its kind again, at its end.
    try std.testing.expectEqual(Place{ .page = 2, .slot = 5 }, layout.placeOf(scope).?);
    const list = sample(2);
    layout = Layout.arrange(&list, "hidden a").layout;
    try std.testing.expect(!layout.canHide(.{}));
    try std.testing.expect(!layout.canMove());
}

test "the most apps fit the pages and the text, also when every page has one" {
    var list: [apps.max_apps]App = undefined;
    var names: [apps.max_apps][apps.max_name]u8 = undefined;
    for (&list, &names, 0..) |*app, *name, index| {
        @memset(name, 'n');
        _ = try std.fmt.bufPrint(name, "{d:0>3}", .{index});
        app.* = .{ .name = name };
    }
    var layout = Layout.arrange(&list, "").layout;
    try expectWhole(&layout);
    for (0..max_pages) |_| _ = layout.carry(.{ .page = layout.count - 1, .slot = layout.pages[layout.count - 1].count - 1 }, .right);
    // Tiles go to new pages from the first page's end on, until there are no more pages.
    while (layout.count < max_pages) {
        var place: Place = .{ .page = 0, .slot = layout.pages[0].count - 1 };
        for (0..max_pages * columns) |_| place = layout.carry(place, .right);
    }
    try expectWhole(&layout);
    var buffer: [max_text]u8 = undefined;
    const text = try textOf(&layout, &buffer);
    try std.testing.expect(Layout.arrange(&list, text).layout.isSame(&layout));
    // Lines for one app each leave too few pages, so the rest go where there is room.
    var writer: std.Io.Writer = .fixed(&buffer);
    for (list) |app| writer.print("page {s}\n", .{app.name}) catch break;
    const crowded = Layout.arrange(&list, writer.buffered());
    try expectWhole(&crowded.layout);
}
