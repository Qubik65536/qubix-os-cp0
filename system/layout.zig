//! The order of Home: which app is on which page, and which apps are hidden. It is kept in
//! home.conf beside the settings file, a line for each page and one for the hidden apps:
//!
//!     page settings, files, terminal
//!     page messages, gps
//!     hidden scope
//!     before official:camera, official:files
//!
//! An official app is there by its id, such as official:tide-table (see apps.zig). The line
//! `before` names those that were there before Qubix. They start off Home. It is there also when
//! it names none: an app that comes later isn't taken for one of them.
//!
//! The last page is always the same one: it has the catalogue, and the apps for a time of the year on their days. No other app
//! goes there, and theirs go nowhere else, so a new page comes before it. It isn't in the file, which names one of these apps
//! only when it is hidden.
//!
//! The file orders apps, and never decides which there are. An app that it doesn't name is
//! added at the end, so a broken file loses only the order.

const std = @import("std");
const kit = @import("kit");
const apps = @import("apps.zig");
const seasons = @import("season.zig");
const Date = kit.Date;

const App = apps.App;

pub const columns = 3;
pub const rows = 2;
const per_page = apps.per_page;
/// Enough for every app on full pages, and for some that the user leaves partly empty.
pub const max_pages = 32;
/// The longest home.conf: every name or id with its comma, every official one again in the line of
/// those from before, a word for each line, and the comment.
pub const max_text = apps.max_apps * (@max(apps.max_name, apps.max_id) + 2) + apps.max_installed * (apps.max_id + 2) + max_pages * 8 + 512;

const comment = "# The order of Home: a line for each page, one for the hidden apps, and one for the\n" ++
    "# official apps that were there before Qubix.\n";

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

/// The official apps, all there are.
fn officialOf(list: []const App) AppSet {
    var found: AppSet = .empty;
    for (list, 0..) |*app, index| if (app.isOfficial()) found.set(index);
    return found;
}

/// The official apps that a text names as there before Qubix. Null when it has no line for them,
/// as at the first start and in a home.conf of an older version.
fn beforeIn(list: []const App, text: []const u8) ?AppSet {
    var found: AppSet = .empty;
    var has_line = false;
    var lines = std.mem.tokenizeAny(u8, text, "\r\n");
    while (lines.next()) |line| {
        var parts = std.mem.splitScalar(u8, line, ' ');
        if (!std.mem.eql(u8, parts.first(), "before")) continue;
        has_line = true;
        var names = std.mem.tokenizeScalar(u8, parts.rest(), ',');
        while (names.next()) |name| for (list, 0..) |*app, index| {
            if (app.isOfficial() and isNamed(app, std.mem.trim(u8, name, " \t"))) found.set(index);
        };
    }
    return if (has_line) found else null;
}

pub const Layout = struct {
    /// Every app, those that come with the system first.
    apps: []const App,
    pages: [max_pages]Page = @splat(.{}),
    /// The pages that the user orders. After them comes the last one: see pageCount.
    count: usize = 0,
    /// The apps of the last page, but for the hidden ones and those whose season it isn't.
    last: Page = .{},
    /// Decides which season it is. Null while nobody knows.
    today: ?Date = null,
    hidden: AppSet = .empty,
    /// The official apps that were there before Qubix. Home starts without them, but you may have
    /// put one there since.
    before: AppSet = .empty,

    pub const Arranged = struct {
        layout: Layout,
        /// An app came on Home that the text doesn't name, or the text doesn't say which were there
        /// before: the order is to be saved.
        is_new: bool,
    };

    /// The pages that Home shows, with the last one unless all its apps are hidden.
    pub fn pageCount(self: *const Layout) usize {
        return self.count + @intFromBool(self.last.count > 0);
    }

    fn isLast(self: *const Layout, index: usize) bool {
        return index == self.count and self.last.count > 0;
    }

    pub fn page(self: *const Layout, index: usize) []const u8 {
        const shown = if (self.isLast(index)) &self.last else &self.pages[index];
        return shown.slots[0..shown.count];
    }

    /// Whether it is the time of the year for an app. For most it always is.
    pub fn isInSeason(self: *const Layout, app: usize) bool {
        const season = self.apps[app].season orelse return true;
        return if (self.today) |date| season.has(date) else false;
    }

    /// Fills the last page for today, in the order of the list, so that the catalogue keeps its place there.
    fn arrangeLast(self: *Layout) void {
        self.last = .{};
        for (self.apps, 0..) |*app, index| {
            if (app.kind != .last or self.hidden.isSet(index) or !self.isInSeason(index)) continue;
            if (self.last.count < per_page) self.last.insert(self.last.count, @intCast(index));
        }
    }

    /// Shows the apps for the season of a date on the last page.
    pub fn setDate(self: *Layout, date: ?Date) void {
        self.today = date;
        self.arrangeLast();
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
        for (0..self.pageCount()) |index| {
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

    /// Gives a place to the apps that have none yet: a page of its kind when there is room, or off
    /// Home for one from before Qubix. Returns whether an app came on Home.
    fn addRest(self: *Layout, known: AppSet) bool {
        var is_any_new = false;
        for (0..self.apps.len) |index| {
            // arrangeLast places those of the last page.
            if (known.isSet(index) or self.apps[index].kind == .last) continue;
            if (self.before.isSet(index)) {
                self.hidden.set(index);
            } else {
                self.add(index);
                is_any_new = true;
            }
        }
        // Every app may be off Home where Settings is missing.
        if (self.count == 0) for (self.apps, 0..) |app, index| if (app.kind != .last) {
            self.show(index);
            break;
        };
        return is_any_new;
    }

    /// The order that a text says, without the apps that aren't there. Those it doesn't name
    /// come after. When it doesn't say which official apps were there before, all there are now
    /// were, and they go off Home this once.
    pub fn arrange(list: []const App, text: []const u8) Arranged {
        const named_before = beforeIn(list, text);
        var layout: Layout = .{ .apps = list, .before = named_before orelse officialOf(list) };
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
                if (named_before == null and layout.before.isSet(app)) continue;
                // In a file of an older version, an app of the last page is on another one.
                if (is_page and list[app].kind == .last) continue;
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
        const is_any_new = layout.addRest(known);
        layout.arrangeLast();
        return .{ .layout = layout, .is_new = is_any_new or named_before == null };
    }

    /// Puts the apps back in the order Home starts with. Those from before Qubix go off Home again,
    /// and every other one comes back.
    pub fn reset(self: *Layout) void {
        self.* = .{ .apps = self.apps, .before = self.before, .today = self.today };
        _ = self.addRest(.empty);
        self.arrangeLast();
    }

    fn writeNames(self: *const Layout, writer: *std.Io.Writer, word: []const u8, app: usize, is_first: bool) !void {
        if (is_first) try writer.print("{s} ", .{word}) else try writer.writeAll(", ");
        for (self.apps[app].key()) |character| try writer.writeByte(if (character == ',') ' ' else character);
    }

    /// A line for some of the apps, with only its word for none.
    fn writeSet(self: *const Layout, writer: *std.Io.Writer, word: []const u8, set: AppSet) !void {
        var members = set.iterator(.{});
        var is_first = true;
        while (members.next()) |app| : (is_first = false) try self.writeNames(writer, word, app, is_first);
        if (is_first) try writer.writeAll(word);
        try writer.writeByte('\n');
    }

    /// The text of home.conf.
    pub fn write(self: *const Layout, writer: *std.Io.Writer) !void {
        try writer.writeAll(comment);
        for (0..self.count) |index| {
            for (self.page(index), 0..) |app, slot| try self.writeNames(writer, "page", app, slot == 0);
            try writer.writeByte('\n');
        }
        if (self.hidden.count() > 0) try self.writeSet(writer, "hidden", self.hidden);
        try self.writeSet(writer, "before", self.before);
    }

    pub fn isSame(self: *const Layout, other: *const Layout) bool {
        if (self.count != other.count or !self.hidden.eql(other.hidden)) return false;
        for (0..self.count) |index| if (!std.mem.eql(u8, self.page(index), other.page(index))) return false;
        return true;
    }

    fn removeFrom(self: *Layout, place: Place) void {
        if (self.isLast(place.page)) return self.last.remove(place.slot);
        self.pages[place.page].remove(place.slot);
        if (self.pages[place.page].count > 0) return;
        std.mem.copyForwards(Page, self.pages[place.page .. self.count - 1], self.pages[place.page + 1 .. self.count]);
        self.count -= 1;
    }

    fn isAlone(self: *const Layout) bool {
        return self.count == 1 and self.pages[0].count == 1;
    }

    /// Whether a tile can go to another place. Those of the last page stay there.
    pub fn canMove(self: *const Layout, place: Place) bool {
        return !self.isLast(place.page) and !self.isAlone();
    }

    /// Whether a tile can go off Home. Settings stays, and so does the last tile.
    pub fn canHide(self: *const Layout, place: Place) bool {
        return !isPinned(self.at(place)) and (self.isLast(place.page) or !self.isAlone());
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
        if (self.apps[app].kind == .last) self.arrangeLast() else self.add(app);
    }

    /// Takes an app that came back as one from before Qubix, as it was: those start off Home.
    pub fn takeBefore(self: *Layout, app: usize) void {
        self.before.set(app);
        const place = self.placeOf(app) orelse return;
        if (self.canHide(place)) self.hide(place);
    }

    /// The nearest tile, such as after one went away.
    pub fn nearest(self: *const Layout, place: Place) Place {
        const index = @min(place.page, self.pageCount() - 1);
        return .{ .page = index, .slot = @min(place.slot, self.page(index).len - 1) };
    }

    /// As `step`, among the first pages alone.
    fn stepWithin(self: *const Layout, page_count: usize, place: Place, direction: Direction) Place {
        const last = self.page(place.page).len - 1;
        const column = place.slot % columns;
        switch (direction) {
            .up => return .{ .page = place.page, .slot = if (place.slot >= columns) place.slot - columns else place.slot },
            .down => return .{ .page = place.page, .slot = if (place.slot + columns <= last) place.slot + columns else place.slot },
            .left => if (column > 0) return .{ .page = place.page, .slot = place.slot - 1 } else if (place.page > 0) return self.enter(place, place.page - 1, columns - 1),
            .right => if (column < columns - 1 and place.slot < last) return .{ .page = place.page, .slot = place.slot + 1 } else if (place.page + 1 < page_count) return self.enter(place, place.page + 1, 0),
        }
        return place;
    }

    /// The tile beside another one. The edge leads to the next page, in the same row if it has
    /// one. At the end it is the tile itself.
    pub fn step(self: *const Layout, place: Place, direction: Direction) Place {
        return self.stepWithin(self.pageCount(), place, direction);
    }

    /// As `step`, but past the last page comes the first one again, and before the first the last.
    pub fn stepAround(self: *const Layout, place: Place, direction: Direction) Place {
        const to = self.step(place, direction);
        if (self.pageCount() == 1 or !std.meta.eql(to, place)) return to;
        return switch (direction) {
            .left => self.enter(place, self.pageCount() - 1, columns - 1),
            .right => self.enter(place, 0, 0),
            .up, .down => place,
        };
    }

    /// The same place on the next page, or on the one before. `around` goes on past the ends.
    pub fn turn(self: *const Layout, place: Place, is_forward: bool, around: bool) Place {
        const last = self.pageCount() - 1;
        if (!around and place.page == if (is_forward) last else 0) return place;
        const target = (place.page + if (is_forward) 1 else last) % self.pageCount();
        return .{ .page = target, .slot = @min(place.slot, self.page(target).len - 1) };
    }

    fn enter(self: *const Layout, from: Place, index: usize, column: usize) Place {
        const last = self.page(index).len - 1;
        const row = from.slot / columns * columns;
        return .{ .page = index, .slot = @min(if (row > last) column else row + column, last) };
    }

    /// Moves a tile one place and says where it went. It changes places with the tile there, but
    /// on another page with room it goes in between the others. Right of the others is a new page,
    /// before the last one.
    pub fn carry(self: *Layout, from: Place, direction: Direction) Place {
        const app = self.page(from.page)[from.slot];
        const to = self.stepWithin(self.count, from, direction);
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

/// The text of the file, or none when there is no file. One that can't be read is an error, and so is one that is longer than
/// any that Home writes: whoever took its start for the whole would lose the rest with the next save.
fn read(io: std.Io, path: []const u8, buffer: *[max_text + 1]u8) ![]const u8 {
    const text = kit.paths.readFile(io, .cwd(), path, buffer) catch |err| return if (err == error.FileNotFound) "" else err;
    return if (text.len > max_text) error.FileTooBig else text;
}

/// Orders the apps as the file says. Without one they come in the order Home starts with. After an error the file must stay as
/// it is.
pub fn load(io: std.Io, path: []const u8, list: []const App) !Layout.Arranged {
    var buffer: [max_text + 1]u8 = undefined;
    return Layout.arrange(list, try read(io, path, &buffer));
}

/// Replaces the file in one step, so a failed save never leaves half a file. A file that can't be read stays.
pub fn save(io: std.Io, path: []const u8, layout: *const Layout) !void {
    var buffer: [max_text + 1]u8 = undefined;
    _ = try read(io, path, &buffer);
    var writer: std.Io.Writer = .fixed(&buffer);
    try layout.write(&writer);
    try kit.paths.replaceFile(io, path, writer.buffered());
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
    try std.testing.expect(index < layout.pageCount());
    try std.testing.expectEqual(names.len, layout.page(index).len);
    for (names, 0..) |name, slot| try std.testing.expectEqualStrings(name, layout.at(.{ .page = index, .slot = slot }).name);
}

/// Every app is in one place: on one page or hidden, or it waits for its season. No page is empty.
pub fn expectWhole(layout: *const Layout) !void {
    var found = layout.hidden;
    var total = layout.hidden.count();
    try std.testing.expect(layout.count > 0);
    for (0..layout.pageCount()) |index| {
        try std.testing.expect(layout.page(index).len > 0);
        for (layout.page(index)) |app| {
            try std.testing.expect(!found.isSet(app));
            // The apps of the last page are there and nowhere else, and no other app is.
            try std.testing.expectEqual(index == layout.count, layout.apps[app].kind == .last);
            try std.testing.expect(layout.isInSeason(app));
            found.set(app);
            total += 1;
        }
    }
    for (layout.apps, 0..) |app, index| if (app.season != null and !layout.isInSeason(index) and !layout.hidden.isSet(index)) {
        total += 1;
    };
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
    try std.testing.expectEqual(7, arranged.layout.count);
    try expectPage(&arranged.layout, 0, &.{ "settings", "files", "terminal", "network", "ssh", "tailscale" });
    try expectPage(&arranged.layout, 1, &.{ "keyboard", "gps", "messages", "listener", "nfc", "infrared" });
    try expectPage(&arranged.layout, 2, &.{ "music", "camera", "recorder", "scope", "tracker" });
    try expectPage(&arranged.layout, 3, &.{ "store", "calculator", "satellites", "aircraft", "radio" });
    try expectPage(&arranged.layout, 4, &.{ "editor", "python", "ocaml", "rust", "go" });
    try expectPage(&arranged.layout, 5, &.{ "trace", "bank-shot", "key-lab" });
    try expectPage(&arranged.layout, 6, &.{ "alpha", "beta" });
    // The first start keeps which official apps were there, also when there are none.
    try std.testing.expect(arranged.is_new);
    try std.testing.expect(Layout.arrange(&apps.bundled, "").is_new);
    try std.testing.expectEqual(6, initial.count);
}

test "the text brings the same order back" {
    const list = apps.bundled ++ [_]App{ .{ .name = "Ink, slowly" }, .{ .name = "hello world" } };
    var layout = Layout.arrange(&list, "").layout;
    layout.hide(layout.placeOf(layout.find("scope").?).?);
    _ = layout.carry(.{ .page = 6, .slot = 1 }, .right);
    var buffer: [max_text]u8 = undefined;
    const text = try textOf(&layout, &buffer);
    const again = Layout.arrange(&list, text);
    try std.testing.expect(!again.is_new);
    try std.testing.expect(again.layout.isSame(&layout));
    try std.testing.expect(std.mem.endsWith(u8, text, "page Ink  slowly\npage hello world\nhidden scope\nbefore\n"));
}

test "an order from before Music came stays, and Music joins it" {
    const old = "page settings, files, terminal, network, ssh, tailscale\npage keyboard, gps, messages, listener, nfc, infrared\n" ++
        "page tracker, store, calculator, camera, recorder, scope\npage editor, python, ocaml, rust, go\npage trace, bank-shot, key-lab\n";
    const layout = Layout.arrange(&apps.bundled, old).layout;
    try expectWhole(&layout);
    try expectPage(&layout, 2, &.{ "tracker", "store", "calculator", "camera", "recorder", "scope" });
    try std.testing.expect(layout.placeOf(layout.find("music").?) != null);
}

test "an official app keeps its place by its id, whatever its name" {
    const official: App = .{ .id = "official:pet", .name = "a" };
    const list = sample(2) ++ [_]App{official};
    const text = "page official:pet, b, a\nbefore\n";
    const arranged = Layout.arrange(&list, text);
    try std.testing.expect(!arranged.is_new);
    try std.testing.expectEqual(2, arranged.layout.page(0)[0]);
    var buffer: [max_text]u8 = undefined;
    try std.testing.expect(std.mem.endsWith(u8, try textOf(&arranged.layout, &buffer), text));
    // A new one comes last, as any installed app.
    try std.testing.expect(Layout.arrange(&list, "page b, a\nbefore").is_new);
    try std.testing.expectEqual(Place{ .page = 0, .slot = 2 }, Layout.arrange(&list, "page b, a\nbefore").layout.placeOf(2).?);
}

/// Two apps of the system and three official ones, one with a comma in its id.
const with_official = [_]App{
    .{ .name = "settings", .kind = .system },
    .{ .name = "files", .kind = .system },
    .{ .id = "official:files", .name = "files" },
    .{ .id = "official:ink,slow", .name = "Ink" },
    .{ .id = "official:pet", .name = "Pet" },
};

test "the official apps of the first start go off Home once, and later ones go on it" {
    var buffer: [max_text]u8 = undefined;
    // Without a file, and with one of an older version, which had them on Home.
    for ([_][]const u8{ "", "page official:pet, files, settings\npage official:files\nhidden official:ink slow\n" }) |text| {
        const first = Layout.arrange(with_official[0..4], text);
        try std.testing.expect(first.is_new);
        try expectWhole(&first.layout);
        try std.testing.expectEqual(1, first.layout.count);
        try std.testing.expectEqual(2, first.layout.pages[0].count);
        const saved = try textOf(&first.layout, &buffer);
        try std.testing.expect(std.mem.endsWith(u8, saved, "\nhidden official:files, official:ink slow\nbefore official:files, official:ink slow\n"));
        try std.testing.expect(!Layout.arrange(with_official[0..4], saved).is_new);
        // One that comes later goes on Home, and isn't from before.
        const later = Layout.arrange(&with_official, saved);
        try std.testing.expect(later.is_new);
        try std.testing.expect(later.layout.placeOf(4) != null and later.layout.placeOf(2) == null);
        try std.testing.expect(!later.layout.before.isSet(4));
    }
    // Without any at the first start, the line is there and empty, so all that come are later ones.
    const none = Layout.arrange(with_official[0..2], "");
    try std.testing.expect(none.is_new);
    const saved = try textOf(&none.layout, &buffer);
    try std.testing.expect(std.mem.endsWith(u8, saved, "\nbefore\n"));
    try std.testing.expectEqual(0, Layout.arrange(&with_official, saved).layout.hidden.count());
}

test "an app from before that you put on Home stays there, until Home is reset" {
    var layout = Layout.arrange(with_official[0..4], "").layout;
    layout.show(2);
    layout.hide(layout.placeOf(1).?);
    var buffer: [max_text]u8 = undefined;
    const again = Layout.arrange(&with_official, try textOf(&layout, &buffer));
    try std.testing.expect(again.layout.placeOf(2) != null);
    layout = again.layout;
    layout.hide(layout.placeOf(4).?);
    layout.reset();
    try expectWhole(&layout);
    // Settings, files and the later one are back, and the two from before are off Home.
    for (0..with_official.len) |index| try std.testing.expectEqual(index == 2 or index == 3, layout.placeOf(index) == null);
    try std.testing.expect(layout.before.isSet(2) and layout.before.isSet(3) and !layout.before.isSet(4));
    // Only apps from before, and no Settings: one keeps a tile, as Home has to show something.
    layout = Layout.arrange(with_official[2..], "").layout;
    try std.testing.expectEqual(1, layout.count);
    layout.reset();
    try expectWhole(&layout);
}

/// An app of the system, those of the last page, and an installed one.
const with_last = [_]App{
    .{ .name = "settings", .kind = .system },
    .{ .name = "catalogue", .kind = .last },
    .{ .name = "tree", .kind = .last, .season = seasons.christmas },
    .{ .name = "firework", .kind = .last, .season = seasons.new_year },
    .{ .name = "pet" },
};

test "the last page has only the catalogue, and on their days the seasonal apps beside it" {
    var layout = Layout.arrange(&with_last, "").layout;
    const bare = layout;
    try expectPage(&layout, 2, &.{"catalogue"});
    for ([_]struct { []const u8, []const []const u8 }{
        .{ "2026-12-09", &.{"catalogue"} },
        .{ "2026-12-10", &.{ "catalogue", "tree" } },
        .{ "2026-12-20", &.{ "catalogue", "tree", "firework" } },
        .{ "2027-01-05", &.{ "catalogue", "tree", "firework" } },
        .{ "2027-01-06", &.{ "catalogue", "firework" } },
        .{ "2027-01-21", &.{"catalogue"} },
    }) |case| {
        layout.setDate(try .parse(case[0]));
        try expectWhole(&layout);
        try std.testing.expectEqual(3, layout.pageCount());
        try expectPage(&layout, 2, case[1]);
        // The order of the user is the same on every day, and so is the file.
        try std.testing.expect(layout.isSame(&bare));
        var buffers: [2][max_text]u8 = undefined;
        try std.testing.expectEqualStrings(try textOf(&bare, &buffers[0]), try textOf(&layout, &buffers[1]));
    }
    layout.setDate(null);
    try expectPage(&layout, 2, &.{"catalogue"});
}

test "every way to turn a page reaches the last one, and no tile moves onto it" {
    var layout = Layout.arrange(&with_last, "").layout;
    layout.setDate(try .parse("2026-12-25"));
    const last: Place = .{ .page = 2 };
    try std.testing.expectEqual(last, layout.turn(.{}, false, true));
    try std.testing.expectEqual(last, layout.turn(.{ .page = 1 }, true, false));
    try std.testing.expectEqual(last, layout.step(.{ .page = 1 }, .right));
    try std.testing.expectEqual(Place{ .page = 2, .slot = 2 }, layout.stepAround(.{}, .left));
    try std.testing.expectEqual(Place{}, layout.stepAround(.{ .page = 2, .slot = 2 }, .right));
    try std.testing.expectEqual(Place{}, layout.turn(last, true, true));
    try std.testing.expectEqual(Place{ .page = 2, .slot = 2 }, layout.nearest(.{ .page = 9, .slot = 5 }));
    // A tile at the end stays there, rather than going to the last page, and those of that page don't move.
    try std.testing.expectEqual(Place{ .page = 1 }, layout.carry(.{ .page = 1 }, .right));
    try std.testing.expect(layout.canMove(.{}) and !layout.canMove(last));
    try expectWhole(&layout);
}

test "a new page comes before the last one, for a new app and for a tile that moves right" {
    const list = with_last[0..4].* ++ sample(7);
    const fewer = with_last[0..4].* ++ sample(6);
    var layout = Layout.arrange(&fewer, "").layout;
    layout.setDate(try .parse("2026-12-25"));
    // One page is full, and the last one has room, but not for another app.
    try expectPage(&layout, 1, &.{ "a", "b", "c", "d", "e", "f" });
    try expectPage(&layout, 2, &.{ "catalogue", "tree", "firework" });
    var buffer: [max_text]u8 = undefined;
    const arranged = Layout.arrange(&list, try textOf(&layout, &buffer));
    try std.testing.expect(arranged.is_new);
    layout = arranged.layout;
    try expectPage(&layout, 2, &.{"g"});
    try expectPage(&layout, 3, &.{"catalogue"});
    // Hidden and shown again, it goes there again.
    layout.hide(.{ .page = 2 });
    try expectPage(&layout, 2, &.{"catalogue"});
    layout.show(layout.find("g").?);
    try expectPage(&layout, 2, &.{"g"});
    try expectPage(&layout, 3, &.{"catalogue"});
    // Carried to the right, a tile gets a page of its own there and no further.
    var place = layout.carry(.{ .page = 1, .slot = 5 }, .right);
    for (0..5) |_| place = layout.carry(place, .right);
    try std.testing.expectEqual(Place{ .page = 3 }, place);
    try expectPage(&layout, 3, &.{"f"});
    try expectPage(&layout, 4, &.{"catalogue"});
    try expectWhole(&layout);
}

test "an app of the last page that was hidden stays so in every season, until it is shown again" {
    var layout = Layout.arrange(&with_last, "").layout;
    layout.setDate(try .parse("2026-12-25"));
    for ([_]usize{ 1, 2, 3 }) |app| layout.hide(layout.placeOf(app).?);
    try expectWhole(&layout);
    // Without any app the page is gone.
    try std.testing.expectEqual(2, layout.pageCount());
    var buffer: [max_text]u8 = undefined;
    const again = Layout.arrange(&with_last, try textOf(&layout, &buffer));
    try std.testing.expect(!again.is_new);
    layout = again.layout;
    layout.setDate(try .parse("2027-12-25"));
    try std.testing.expectEqual(2, layout.pageCount());
    // Each comes back to its own place.
    layout.show(3);
    try expectPage(&layout, 2, &.{"firework"});
    layout.show(1);
    try expectPage(&layout, 2, &.{ "catalogue", "firework" });
    layout.reset();
    try expectPage(&layout, 2, &.{ "catalogue", "tree", "firework" });
    try expectWhole(&layout);
}

test "an order from before the last page keeps every other app in its place" {
    // The catalogue was on a page of its own, also in the middle, or with others, which stay behind.
    for ([_][]const u8{
        "page settings\npage pet\npage catalogue\nbefore\n",
        "page settings\npage catalogue\npage pet\nbefore\n",
        "page settings\npage catalogue, pet\nbefore\n",
        "page settings, tree\npage firework, pet, catalogue\nbefore\n",
        "page catalogue, tree, firework\npage settings\npage tree, pet\nbefore\n",
    }) |text| {
        const arranged = Layout.arrange(&with_last, text);
        try std.testing.expect(!arranged.is_new);
        var layout = arranged.layout;
        layout.setDate(try .parse("2026-12-25"));
        try expectWhole(&layout);
        try std.testing.expectEqual(3, layout.pageCount());
        try expectPage(&layout, 0, &.{"settings"});
        try expectPage(&layout, 1, &.{"pet"});
        try expectPage(&layout, 2, &.{ "catalogue", "tree", "firework" });
        // The next save leaves the last page out.
        var buffer: [max_text]u8 = undefined;
        try std.testing.expect(std.mem.endsWith(u8, try textOf(&layout, &buffer), "page settings\npage pet\nbefore\n"));
    }
    // An app of the user with such a name is one like any other.
    const own = [_]App{ .{ .name = "settings", .kind = .system }, .{ .name = "catalogue" } };
    try expectPage(&Layout.arrange(&own, "page settings, catalogue\nbefore\n").layout, 0, &.{ "settings", "catalogue" });
}

test "a broken line of the apps from before loses no app, and hides only official ones" {
    const layout = Layout.arrange(&with_official, "before settings, files, gone, official:pet,, \t\nbefore official:files\npage official:pet, official:pet\n").layout;
    try expectWhole(&layout);
    try std.testing.expect(layout.placeOf(0) != null and layout.placeOf(1) != null and layout.placeOf(3) != null and layout.placeOf(4) != null);
    try std.testing.expectEqual(null, layout.placeOf(2));
    try std.testing.expectEqual(2, layout.before.count());
}

test "random files never lose an app, and come back the same once saved" {
    const list = apps.bundled ++ apps.optional ++ with_official[2..].* ++ sample(4);
    const words = [_][]const u8{ "page", "hidden", "before", "pages", "", " ", ", ", ",", "\n", "\r\n", "\x00", "\xff", "gone", "settings", "official:", "official:ink slow" };
    var prng: std.Random.DefaultPrng = .init(0x4e57);
    const random = prng.random();
    var text: [2048]u8 = undefined;
    var buffer: [max_text]u8 = undefined;
    for (0..2000) |_| {
        var writer: std.Io.Writer = .fixed(&text);
        for (0..random.uintLessThan(usize, 90)) |_| {
            const piece = if (random.boolean()) words[random.uintLessThan(usize, words.len)] else list[random.uintLessThan(usize, list.len)].key();
            const end = switch (random.uintLessThan(u8, 6)) {
                0 => "\n",
                1...2 => " ",
                else => ", ",
            };
            writer.print("{s}{s}", .{ piece, end }) catch break;
        }
        const arranged = Layout.arrange(&list, writer.buffered());
        var layout = arranged.layout;
        layout.setDate(.fromDays(random.uintLessThan(u16, 30_000)));
        try expectWhole(&layout);
        try std.testing.expect(layout.placeOf(0) != null); // Settings
        // Without the line, every official app is from before and off Home.
        if (beforeIn(&list, writer.buffered()) == null) try std.testing.expect(arranged.is_new and layout.hidden.supersetOf(officialOf(&list)));
        const again = Layout.arrange(&list, try textOf(&layout, &buffer));
        try std.testing.expect(!again.is_new and again.layout.isSame(&layout) and again.layout.before.eql(layout.before));
        const before = layout.before;
        layout.reset();
        try expectWhole(&layout);
        try std.testing.expect(layout.hidden.eql(before));
    }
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
    const text = "page files, trace\npage b, settings\npage a\nbefore";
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
    try std.testing.expectEqual(Place{ .page = 2, .slot = 4 }, layout.placeOf(scope).?);
    const list = sample(2);
    layout = Layout.arrange(&list, "hidden a").layout;
    try std.testing.expect(!layout.canHide(.{}));
    try std.testing.expect(!layout.canMove(.{}));
}

test "the most apps fit the pages and the text, also when every page has one" {
    var list: [apps.max_apps]App = undefined;
    var names: [apps.max_apps][apps.max_id]u8 = undefined;
    // As many official ones as there can be, all from before.
    for (&list, &names, 0..) |*app, *name, index| {
        @memset(name, 'n');
        _ = try std.fmt.bufPrint(name, "{d:0>3}", .{index});
        app.* = .{ .name = name[0..apps.max_name], .id = if (index < apps.max_apps - apps.max_installed) "" else name };
    }
    var layout = Layout.arrange(&list, "").layout;
    for (0..list.len) |index| layout.show(index);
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
    try std.testing.expectEqual(apps.max_installed, Layout.arrange(&list, text).layout.before.count());
    // Lines for one app each leave too few pages, so the rest go where there is room.
    var writer: std.Io.Writer = .fixed(&buffer);
    for (list) |app| writer.print("page {s}\n", .{app.key()}) catch break;
    const crowded = Layout.arrange(&list, writer.buffered());
    try expectWhole(&crowded.layout);
}
