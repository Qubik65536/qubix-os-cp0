//! The catalogue: twelve categories on two pages, the demos of each, search across all of
//! them, and a guide for every demo. Fn+H opens the guide, Esc goes back. Its screens are built
//! with the kit's Ui by the screen functions below, which the browser catalogue draws with too.

const std = @import("std");
const kit = @import("kit");
const demo = @import("demo.zig");
const demos = @import("demos.zig");
const paging = @import("ui.zig");

pub const Category = demo.Category;
const Demo = demo.Demo;
const Element = kit.ui.Element;

const category_count = std.enums.values(Category).len;
/// Rows that fill the screen: a list alone, and a list under the search field.
pub const list_rows = 5;
pub const search_rows = 4;
/// The longest search in bytes: 24 letters, or 8 Chinese characters.
pub const max_query = 24;

/// The six categories of the page that has `selected`, as tiles in two rows of three, spaced
/// as on Home, with page dots for the two pages.
pub fn gridScreen(ui: *kit.Ui, selected: usize) void {
    const page = selected / paging.per_page;
    ui.title(if (page == 0) "catalogue" else "components");
    ui.hints(&.{
        .{ .key = "ent", .action = "open" },
        .{ .key = "fxzc", .action = "move" },
        .{ .key = "spc", .action = "find" },
    });
    ui.pages(category_count / paging.per_page, page);
    const rows = ui.column().gap(.small);
    for (0..paging.per_page / paging.columns) |line| {
        const row = ui.row().gap(.px(kit.ui.screen_gap));
        for (0..paging.columns) |column| {
            const index = page * paging.per_page + line * paging.columns + column;
            const category: Category = @fromBackingInt(@intCast(index));
            _ = row.child(ui.tile(category.icon(), category.title(), index == selected));
        }
        _ = rows.child(row);
    }
    ui.add(rows);
}

/// The demos of a category by name. Their icons are left out, because an icon in Qubix stands
/// for an app.
pub fn listScreen(ui: *kit.Ui, category: Category, state: *const kit.ListState, names: []const []const u8) void {
    // Category names are lowercase, as titles are.
    ui.title(@tagName(category));
    ui.hints(&.{
        .{ .key = "f/x", .action = "move" },
        .{ .key = "ent", .action = "open" },
        .{ .key = "spc", .action = "find" },
        .{ .key = "esc", .action = "back" },
    });
    if (names.len == 0) return ui.add(ui.emptyState("No examples here yet.", .{ .detail = "Add one in src/demos and list it in src/demos.zig." }));
    ui.add(ui.list(state, names, .{}));
}

/// Search across all categories: the field, and the demos found. The title shows the input
/// language, as on Home.
pub fn searchScreen(ui: *kit.Ui, field: *const kit.TextField, state: *const kit.ListState, names: []const []const u8) void {
    ui.title(ui.print("find {s}", .{field.language().label()}));
    ui.hints(&.{
        .{ .key = "ent", .action = "open" },
        .{ .key = "fn+f/x", .action = "move" },
        .{ .key = "esc", .action = "back" },
    });
    const input = ui.input(field, "~$");
    if (names.len == 0) return ui.add(.{ input, ui.emptyState("no example has this in its name", .{}) });
    ui.add(.{ input, ui.list(state, names, .{}) });
}

/// The guide of a demo: when to use it, which keys to try and what to check, with its source
/// at the bottom. It returns the line of the source, so a test can check that it fits.
pub fn guideScreen(ui: *kit.Ui, title: []const u8, use: []const u8, keys: []const u8, result: []const u8, source: []const u8) *Element {
    ui.title(title);
    ui.hints(&.{
        .{ .key = "fn+h", .action = "demo" },
        .{ .key = "esc", .action = "back" },
    });
    const path = ui.text(source).color(.highlight);
    ui.add(ui.column().grow().paddingX(.medium).paddingY(.tiny).children(.{
        ui.column().gap(.small).children(.{
            ui.text(use).wrap().color(.name),
            ui.text(keys).wrap(),
            if (result.len > 0) ui.text(result).wrap() else null,
        }),
        ui.spacer(),
        path,
    }));
    return path;
}

/// The demos of a category, as indexes into demos.all.
fn inCategory(category: Category, buffer: *[demos.all.len]usize) []const usize {
    var count: usize = 0;
    for (demos.all, 0..) |entry, index| {
        if (entry.info.category != category) continue;
        buffer[count] = index;
        count += 1;
    }
    return buffer[0..count];
}

/// Whether a demo matches: 0 when its name starts with the query, 1 when its name or another
/// term contains it, and none otherwise.
fn rank(entry: Demo, query: []const u8) ?u1 {
    if (std.ascii.startsWithIgnoreCase(entry.info.name, query)) return 0;
    if (std.ascii.findIgnoreCase(entry.info.name, query) != null) return 1;
    for (entry.info.terms) |term| if (std.ascii.findIgnoreCase(term, query) != null) return 1;
    return null;
}

/// Demos for a query, as on Home: names that start with it come first.
fn search(query: []const u8, buffer: *[demos.all.len]usize) []const usize {
    var count: usize = 0;
    for ([_]u1{ 0, 1 }) |wanted| {
        for (demos.all, 0..) |entry, index| {
            if (rank(entry, query) != wanted) continue;
            buffer[count] = index;
            count += 1;
        }
    }
    return buffer[0..count];
}

/// The names of demos, for a list.
fn nameList(indexes: []const usize, buffer: *[demos.all.len][]const u8) []const []const u8 {
    for (indexes, buffer[0..indexes.len]) |index, *name| name.* = demos.all[index].info.name;
    return buffer[0..indexes.len];
}

const Screen = enum { grid, list, search, demo };

pub const Catalogue = struct {
    screen: Screen = .grid,
    category: usize = 0,
    /// The selection in each category's list, kept while you look elsewhere.
    lists: [category_count]kit.ListState = @splat(.{ .rows = list_rows }),
    query: kit.TextField = .init(max_query),
    /// Letters type, so only the arrows move.
    found: kit.ListState = .{ .rows = search_rows, .typing = true },
    /// The keys that are down, and the screen they went down on.
    held: kit.HeldKeys = .{},
    search_from: Screen = .grid,
    open: usize = 0,
    open_from: Screen = .list,
    guide: bool = false,

    fn openDemo(self: *Catalogue, index: usize, from: Screen) void {
        self.open = index;
        self.open_from = from;
        self.guide = false;
        self.screen = .demo;
    }

    fn startSearch(self: *Catalogue) void {
        self.search_from = self.screen;
        self.query.setText("");
        self.found.selected = 0;
        self.screen = .search;
    }

    fn gridKey(self: *Catalogue, event: kit.KeyEvent) kit.Action {
        if (paging.direction(event)) |to| {
            self.category = paging.turnPage(self.category, to, category_count);
        } else if (event.is(.enter)) {
            self.screen = .list;
        } else if (event.is(.space)) {
            self.startSearch();
        } else if (event.is(.esc)) return .quit;
        return .none;
    }

    fn listKey(self: *Catalogue, event: kit.KeyEvent) void {
        if (event.is(.space)) return self.startSearch();
        var buffer: [demos.all.len]usize = undefined;
        const listed = inCategory(@fromBackingInt(@intCast(self.category)), &buffer);
        switch (self.lists[self.category].handleKey(event, listed.len) orelse return) {
            .select => {},
            .confirm => |index| self.openDemo(listed[index], .list),
            .cancel => self.screen = .grid,
        }
    }

    /// The field gets every key first, releases too, so that a word being spelled in Pinyin
    /// keeps them. The keys it ignores move through what it found.
    fn searchKey(self: *Catalogue, event: kit.KeyEvent) void {
        switch (self.query.handleKey(event)) {
            .changed => {
                self.found.selected = 0;
                return;
            },
            .used => return,
            .ignored => {},
        }
        var buffer: [demos.all.len]usize = undefined;
        const found = search(self.query.text(), &buffer);
        switch (self.found.handleKey(event, found.len) orelse return) {
            .select => {},
            .confirm => |index| self.openDemo(found[index], .search),
            .cancel => self.screen = self.search_from,
        }
    }

    fn demoKey(self: *Catalogue, event: kit.KeyEvent) kit.Action {
        const entry = demos.all[self.open];
        if (event.down and event.is(.help)) {
            self.guide = !self.guide;
        } else if (self.guide) {
            if (event.down and event.is(.esc)) self.guide = false;
        } else if (entry.handleKey(event) == .leave) self.screen = self.open_from;
        return .none;
    }

    fn routeKey(self: *Catalogue, event: kit.KeyEvent) kit.Action {
        // A demo and the search field see releases too, for keys that are held.
        switch (self.screen) {
            .demo => return self.demoKey(event),
            .search => self.searchKey(event),
            .grid => if (event.down) return self.gridKey(event),
            .list => if (event.down) self.listKey(event),
        }
        return .none;
    }

    /// What is in front: a screen, and over a demo its guide.
    const Place = struct { screen: Screen, guide: bool };

    fn place(self: *const Catalogue) Place {
        return .{ .screen = self.screen, .guide = self.screen == .demo and self.guide };
    }

    /// A key held across a change of screen acts no more: the Enter that opened a demo can't
    /// also press its button, and the Space that opened search types nothing.
    pub fn handleKey(self: *Catalogue, event: kit.KeyEvent) kit.Action {
        const key = self.held.filter(event) orelse return .none;
        const before = self.place();
        const action = self.routeKey(key);
        const after = self.place();
        if (std.meta.eql(before, after)) return action;
        const releases = self.held.handOver();
        // A demo under its guide ends what its held keys started, as their release would.
        if (before.screen == .demo and !before.guide and after.guide) for (releases.all()) |release| {
            if (!std.meta.eql(release.key, key.key)) _ = demos.all[self.open].handleKey(release);
        };
        return action;
    }

    /// Only an open demo that is animating asks for time. A closed or paused one never does.
    pub fn tickInterval(self: *const Catalogue) ?u32 {
        if (self.screen != .demo or self.guide) return null;
        const interval = demos.all[self.open].tickInterval orelse return null;
        return interval();
    }

    pub fn tick(self: *Catalogue, elapsed_ms: u32) void {
        if (demos.all[self.open].tick) |advance| advance(elapsed_ms);
    }

    fn guideOf(self: *const Catalogue, ui: *kit.Ui) *Element {
        const entry = demos.all[self.open];
        const source = ui.print("src/demos/{s}.zig", .{entry.file});
        return guideScreen(ui, entry.title, entry.info.use, entry.info.keys, entry.info.result, source);
    }

    pub fn view(self: *const Catalogue, ui: *kit.Ui) void {
        var indexes: [demos.all.len]usize = undefined;
        var buffer: [demos.all.len][]const u8 = undefined;
        switch (self.screen) {
            .grid => gridScreen(ui, self.category),
            .list => {
                const category: Category = @fromBackingInt(@intCast(self.category));
                listScreen(ui, category, &self.lists[self.category], nameList(inCategory(category, &indexes), &buffer));
            },
            .search => searchScreen(ui, &self.query, &self.found, nameList(search(self.query.text(), &indexes), &buffer)),
            .demo => if (self.guide) {
                _ = self.guideOf(ui);
            } else demos.all[self.open].view(ui),
        }
    }
};

var test_canvas: kit.Canvas = .{};

fn press(catalogue: *Catalogue, key: @FieldType(kit.KeyEvent, "key")) kit.Action {
    return catalogue.handleKey(.{ .key = key, .down = true });
}

fn pressNamed(catalogue: *Catalogue, named: kit.NamedKey) kit.Action {
    return press(catalogue, .{ .named = named });
}

fn typeText(catalogue: *Catalogue, text: []const u8) void {
    for (text) |character| _ = press(catalogue, .{ .character = character });
}

/// The element that shows this text, if any.
fn findText(element: *const Element, wanted: []const u8) ?*const Element {
    if (element.content == .text and std.mem.eql(u8, element.content.text, wanted)) return element;
    var children = element.iterator();
    while (children.next()) |child| if (findText(child, wanted)) |found| return found;
    return null;
}

fn indexOf(name: []const u8) usize {
    for (demos.all, 0..) |entry, index| if (std.mem.eql(u8, entry.info.name, name)) return index;
    unreachable;
}

test "C past the right edge turns to the components" {
    var catalogue: Catalogue = .{};
    typeText(&catalogue, "ccc");
    try std.testing.expectEqual(6, catalogue.category);
    typeText(&catalogue, "z");
    try std.testing.expectEqual(2, catalogue.category);
}

test "search finds kit functions and keeps the query after a demo" {
    var catalogue: Catalogue = .{};
    _ = pressNamed(&catalogue, .space);
    typeText(&catalogue, "drawTile");
    _ = pressNamed(&catalogue, .enter);
    try std.testing.expectEqual(Screen.demo, catalogue.screen);
    try std.testing.expectEqual(indexOf("Tiles"), catalogue.open);
    // Tiles keeps Esc for its own placeholder until the grid shows, then leaves.
    while (catalogue.screen == .demo) _ = pressNamed(&catalogue, .esc);
    try std.testing.expectEqual(Screen.search, catalogue.screen);
    try std.testing.expectEqualStrings("drawTile", catalogue.query.text());
    _ = pressNamed(&catalogue, .esc);
    try std.testing.expectEqual(Screen.grid, catalogue.screen);
}

test "other names find a control" {
    for ([_][2][]const u8{ .{ "Choices", "Radio" }, .{ "Toggle", "Button" }, .{ "Focus trap", "Dialog" }, .{ "Confirmation", "Dialog" } }) |pair| {
        var buffer: [demos.all.len]usize = undefined;
        const found = search(pair[0], &buffer);
        try std.testing.expect(found.len > 0);
        try std.testing.expectEqualStrings(pair[1], demos.all[found[0]].info.name);
    }
}

fn repeatNamed(catalogue: *Catalogue, named: kit.NamedKey) kit.Action {
    return catalogue.handleKey(.{ .key = .{ .named = named }, .down = true, .repeat = true });
}

test "the Space that opens search types nothing while it is held" {
    var catalogue: Catalogue = .{};
    _ = pressNamed(&catalogue, .space);
    _ = repeatNamed(&catalogue, .space);
    try std.testing.expectEqualStrings("", catalogue.query.text());
    _ = catalogue.handleKey(.{ .key = .{ .named = .space }, .down = false });
    _ = pressNamed(&catalogue, .space);
    try std.testing.expectEqualStrings(" ", catalogue.query.text());
}

test "Ctrl+Space spells in Pinyin, and Esc drops the word before it leaves" {
    var catalogue: Catalogue = .{};
    _ = pressNamed(&catalogue, .space);
    _ = catalogue.handleKey(.{ .key = .{ .named = .space }, .down = false });
    _ = catalogue.handleKey(.{ .key = .{ .named = .space }, .down = true, .ctrl = true });
    try std.testing.expectEqual(kit.InputLanguage.chinese, catalogue.query.language());
    typeText(&catalogue, "ni");
    try std.testing.expect(catalogue.query.isComposing());
    _ = pressNamed(&catalogue, .esc);
    try std.testing.expectEqual(Screen.search, catalogue.screen);
    try std.testing.expect(!catalogue.query.isComposing());
    _ = catalogue.handleKey(.{ .key = .{ .named = .esc }, .down = false });
    _ = pressNamed(&catalogue, .esc);
    try std.testing.expectEqual(Screen.grid, catalogue.screen);
}

test "the Enter that opens a demo doesn't press its button" {
    var catalogue: Catalogue = .{};
    _ = pressNamed(&catalogue, .space);
    typeText(&catalogue, "Checkbox");
    _ = pressNamed(&catalogue, .enter);
    try std.testing.expectEqual(indexOf("Checkbox"), catalogue.open);
    for (0..3) |_| _ = repeatNamed(&catalogue, .enter);
    _ = catalogue.handleKey(.{ .key = .{ .named = .enter }, .down = false });
    const theme = kit.BuiltInTheme.default.load();
    var ui: kit.Ui = .begin(&test_canvas, .{ .theme = &theme, .status = .{} });
    demos.all[catalogue.open].view(&ui);
    ui.end();
    // Nothing was checked: the result line is still empty.
    try std.testing.expect(findText(ui.root(), "Labels included") == null);
    // A fresh press is the demo's.
    _ = pressNamed(&catalogue, .enter);
    ui = .begin(&test_canvas, .{ .theme = &theme, .status = .{} });
    demos.all[catalogue.open].view(&ui);
    ui.end();
    try std.testing.expect(findText(ui.root(), "Labels included") != null);
}

test "help ends a hold that its demo was timing" {
    var catalogue: Catalogue = .{};
    _ = pressNamed(&catalogue, .space);
    typeText(&catalogue, "Hold key");
    _ = pressNamed(&catalogue, .enter);
    _ = catalogue.handleKey(.{ .key = .{ .named = .enter }, .down = false });
    _ = pressNamed(&catalogue, .enter);
    try std.testing.expect(catalogue.tickInterval() != null);
    _ = pressNamed(&catalogue, .help);
    // The release comes while help is open, and help closes before the hold would be done.
    _ = catalogue.handleKey(.{ .key = .{ .named = .enter }, .down = false });
    _ = catalogue.handleKey(.{ .key = .{ .named = .help }, .down = false });
    _ = pressNamed(&catalogue, .help);
    try std.testing.expect(!catalogue.guide);
    try std.testing.expectEqual(null, catalogue.tickInterval());
}

test "an empty search opens nothing" {
    var catalogue: Catalogue = .{};
    _ = pressNamed(&catalogue, .space);
    typeText(&catalogue, "qqq");
    _ = pressNamed(&catalogue, .enter);
    try std.testing.expectEqual(Screen.search, catalogue.screen);
}

test "a list keeps its selection across a demo" {
    var catalogue: Catalogue = .{};
    _ = pressNamed(&catalogue, .enter);
    typeText(&catalogue, "x");
    _ = pressNamed(&catalogue, .enter);
    const opened = catalogue.open;
    _ = pressNamed(&catalogue, .help);
    try std.testing.expect(catalogue.guide);
    try std.testing.expectEqual(null, catalogue.tickInterval());
    _ = pressNamed(&catalogue, .esc);
    try std.testing.expect(!catalogue.guide);
    while (catalogue.screen == .demo) _ = pressNamed(&catalogue, .esc);
    try std.testing.expectEqual(Screen.list, catalogue.screen);
    try std.testing.expectEqual(1, catalogue.lists[0].selected);
    _ = pressNamed(&catalogue, .enter);
    try std.testing.expectEqual(opened, catalogue.open);
}

test "every guide fits above its source path" {
    const theme = kit.BuiltInTheme.default.load();
    var catalogue: Catalogue = .{};
    for (demos.all, 0..) |entry, index| {
        catalogue.openDemo(index, .list);
        test_canvas.clear(theme.background);
        var ui: kit.Ui = .begin(&test_canvas, .{ .theme = &theme, .status = .{} });
        const path = catalogue.guideOf(&ui);
        ui.end();
        // Text that needs more lines than there is room for pushes the path past the content.
        const content = kit.widgets.content;
        std.testing.expect(path.rect.y + path.rect.h <= content.y + content.h) catch |err| {
            std.debug.print("the guide of {s} is too long\n", .{entry.info.name});
            return err;
        };
    }
}

test "Esc on the grid quits" {
    var catalogue: Catalogue = .{};
    try std.testing.expectEqual(kit.Action.quit, pressNamed(&catalogue, .esc));
}

test "every screen renders in both themes" {
    for ([_]kit.BuiltInTheme{ .default, .orange }) |name| {
        const theme = name.load();
        const context: kit.Context = .{ .theme = &theme, .status = .{} };
        var catalogue: Catalogue = .{};
        for (0..category_count) |category| {
            catalogue.category = category;
            catalogue.screen = .grid;
            kit.ui.draw(&catalogue, &test_canvas, context);
            catalogue.screen = .list;
            kit.ui.draw(&catalogue, &test_canvas, context);
        }
        for (0..demos.all.len) |index| {
            catalogue.openDemo(index, .list);
            kit.ui.draw(&catalogue, &test_canvas, context);
            catalogue.guide = true;
            kit.ui.draw(&catalogue, &test_canvas, context);
        }
    }
}

/// What must hold after any key: every selection is on its list, and only an open demo with
/// its guide closed may ask for time.
fn checkRules(catalogue: *const Catalogue) !void {
    try std.testing.expect(catalogue.category < category_count);
    for (catalogue.lists, 0..) |list, category| {
        var buffer: [demos.all.len]usize = undefined;
        const listed = inCategory(@fromBackingInt(@intCast(category)), &buffer);
        try std.testing.expect(listed.len == 0 or list.selected < listed.len);
    }
    if (catalogue.screen == .search) {
        var buffer: [demos.all.len]usize = undefined;
        const found = search(catalogue.query.text(), &buffer);
        try std.testing.expect(found.len == 0 or catalogue.found.selected < found.len);
    }
    if (catalogue.screen != .demo or catalogue.guide) try std.testing.expectEqual(null, catalogue.tickInterval());
    try std.testing.expect(catalogue.query.text().len <= max_query);
}

test "random keys keep every rule, and Esc always leads out" {
    const theme = kit.BuiltInTheme.orange.load();
    const context: kit.Context = .{ .theme = &theme, .status = .{} };
    var prng: std.Random.DefaultPrng = .init(0xca7a);
    const random = prng.random();
    const keys = [_]kit.NamedKey{ .enter, .space, .backspace, .up, .down, .left, .right, .help, .tab, .home, .end, .delete };
    for (0..40) |_| {
        var catalogue: Catalogue = .{};
        for (0..1500) |step| {
            const event: kit.KeyEvent = switch (random.uintLessThan(u8, 10)) {
                0...3 => .{ .key = .{ .character = "fxzcFXZC "[random.uintLessThan(usize, 9)] }, .down = true },
                4...6 => .{ .key = .{ .named = keys[random.uintLessThan(usize, keys.len)] }, .down = random.uintLessThan(u8, 5) != 0 },
                7 => .{ .key = .{ .character = random.intRangeAtMost(u8, 33, 126) }, .down = true, .ctrl = random.boolean() },
                8 => .{ .key = .{ .named = .esc }, .down = random.uintLessThan(u8, 3) == 0 }, // mostly releases: a press on the grid quits
                else => {
                    if (catalogue.tickInterval() != null) catalogue.tick(random.uintLessThan(u32, 500));
                    continue;
                },
            };
            if (catalogue.screen == .grid and event.down and event.is(.esc)) continue; // that would quit
            _ = catalogue.handleKey(event);
            try checkRules(&catalogue);
            if (step % 25 == 0) kit.ui.draw(&catalogue, &test_canvas, context);
        }
        // From wherever the walk ended, Esc gets back to the grid, and then quits.
        var presses: usize = 0;
        while (catalogue.screen != .grid) : (presses += 1) {
            try std.testing.expect(presses < 20);
            _ = catalogue.handleKey(.{ .key = .{ .named = .esc }, .down = true });
            _ = catalogue.handleKey(.{ .key = .{ .named = .esc }, .down = false });
        }
        try std.testing.expectEqual(kit.Action.quit, pressNamed(&catalogue, .esc));
    }
}
