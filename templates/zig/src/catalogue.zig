//! The catalogue: twelve categories on two pages, the demos of each, search across all of
//! them, and a guide for every demo. Fn+H opens the guide, Esc goes back.

const std = @import("std");
const kit = @import("kit");
const demo = @import("demo.zig");
const demos = @import("demos.zig");
const ui = @import("ui.zig");

const Category = demo.Category;
const Demo = demo.Demo;

const category_count = std.enums.values(Category).len;
const list_rows = 5;
const search_rows = 4;
const row_height = kit.ui.row_height;
/// Lines of text that fit between the title bar and the source path of a guide.
const guide_lines = 8;

const View = enum { grid, list, search, demo };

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

fn drawRows(canvas: *kit.Canvas, theme: *const kit.Theme, top: i32, rows: usize, indexes: []const usize, selected: usize) void {
    const first = (selected + 1) -| rows;
    for (indexes[first..@min(first + rows, indexes.len)], first..) |index, position| {
        const rect: kit.Rect = .{ .x = 4, .y = top + @as(i32, @intCast(position - first)) * row_height, .w = 312, .h = row_height };
        kit.widgets.drawListItem(canvas, theme, rect, null, demos.all[index].info.name, position == selected);
    }
}

pub const Catalogue = struct {
    view: View = .grid,
    category: usize = 0,
    /// The selected demo in each category's list, kept while you look elsewhere.
    rows: [category_count]usize = @splat(0),
    query: [24]u8 = undefined,
    query_length: usize = 0,
    found: usize = 0,
    search_from: View = .grid,
    open: usize = 0,
    open_from: View = .list,
    guide: bool = false,

    fn text(self: *const Catalogue) []const u8 {
        return self.query[0..self.query_length];
    }

    fn openDemo(self: *Catalogue, index: usize, from: View) void {
        self.open = index;
        self.open_from = from;
        self.guide = false;
        self.view = .demo;
    }

    fn gridKey(self: *Catalogue, event: kit.KeyEvent) kit.Action {
        if (ui.direction(event)) |to| {
            self.category = ui.turnPage(self.category, to, category_count);
        } else if (event.is(.enter)) {
            self.view = .list;
        } else if (event.is(.space)) {
            self.startSearch();
        } else if (event.is(.esc)) return .quit;
        return .none;
    }

    fn listKey(self: *Catalogue, event: kit.KeyEvent) void {
        var buffer: [demos.all.len]usize = undefined;
        const listed = inCategory(@fromBackingInt(@intCast(self.category)), &buffer);
        const selected = &self.rows[self.category];
        if (ui.direction(event)) |to| switch (to) {
            .up => selected.* -|= 1,
            .down => if (selected.* + 1 < listed.len) {
                selected.* += 1;
            },
            else => {},
        } else if (event.is(.enter)) {
            if (listed.len > 0) self.openDemo(listed[selected.*], .list);
        } else if (event.is(.space)) {
            self.startSearch();
        } else if (event.is(.esc)) self.view = .grid;
    }

    fn startSearch(self: *Catalogue) void {
        self.search_from = self.view;
        self.query_length = 0;
        self.found = 0;
        self.view = .search;
    }

    fn searchKey(self: *Catalogue, event: kit.KeyEvent) void {
        var buffer: [demos.all.len]usize = undefined;
        const found = search(self.text(), &buffer);
        switch (event.key) {
            .character => |character| if (!event.ctrl and !event.alt) self.type(character),
            .named => |named| switch (named) {
                .space => self.type(' '),
                .backspace => {
                    self.query_length -|= 1;
                    self.found = 0;
                },
                .up => self.found -|= 1,
                .down => if (self.found + 1 < found.len) {
                    self.found += 1;
                },
                .enter => if (found.len > 0) self.openDemo(found[self.found], .search),
                .esc => self.view = self.search_from,
                else => {},
            },
        }
    }

    fn @"type"(self: *Catalogue, character: u8) void {
        if (self.query_length == self.query.len) return;
        self.query[self.query_length] = character;
        self.query_length += 1;
        self.found = 0;
    }

    fn demoKey(self: *Catalogue, event: kit.KeyEvent) kit.Action {
        const entry = demos.all[self.open];
        if (event.down and event.is(.help)) {
            self.guide = !self.guide;
        } else if (self.guide) {
            if (event.down and event.is(.esc)) self.guide = false;
        } else if (entry.handleKey(event) == .leave) self.view = self.open_from;
        return .none;
    }

    pub fn handleKey(self: *Catalogue, event: kit.KeyEvent) kit.Action {
        // A demo sees releases too, for keys that are held.
        if (self.view == .demo) return self.demoKey(event);
        if (!event.down) return .none;
        switch (self.view) {
            .grid => return self.gridKey(event),
            .list => self.listKey(event),
            .search => self.searchKey(event),
            .demo => unreachable,
        }
        return .none;
    }

    /// Only an open demo that is animating asks for time. A closed or paused one never does.
    pub fn tickInterval(self: *const Catalogue) ?u32 {
        if (self.view != .demo or self.guide) return null;
        const interval = demos.all[self.open].tickInterval orelse return null;
        return interval();
    }

    pub fn tick(self: *Catalogue, elapsed_ms: u32) void {
        if (demos.all[self.open].tick) |advance| advance(elapsed_ms);
    }

    fn renderGrid(self: *const Catalogue, canvas: *kit.Canvas, context: kit.Context) void {
        const theme = context.theme;
        const page = self.category / ui.per_page;
        for (0..ui.per_page) |slot| {
            const category: Category = @fromBackingInt(@intCast(page * ui.per_page + slot));
            kit.widgets.drawTile(canvas, theme, ui.tileRect(slot), category.icon(), category.title(), page * ui.per_page + slot == self.category);
        }
        kit.widgets.drawTitleBar(canvas, theme, if (page == 0) "catalogue" else "components", context.status);
        kit.widgets.drawHintBar(canvas, theme, &.{
            .{ .key = "ent", .action = "open" },
            .{ .key = "fxzc", .action = "move" },
            .{ .key = "spc", .action = "find" },
        }, .{ .count = category_count / ui.per_page, .current = page });
    }

    fn renderList(self: *const Catalogue, canvas: *kit.Canvas, context: kit.Context) void {
        const theme = context.theme;
        const category: Category = @fromBackingInt(@intCast(self.category));
        var buffer: [demos.all.len]usize = undefined;
        const listed = inCategory(category, &buffer);
        drawRows(canvas, theme, 22, list_rows, listed, self.rows[self.category]);
        if (listed.len == 0) _ = ui.paragraph(canvas, 30, "No examples here yet. Add one in src/demos and list it in src/demos.zig.", theme.text);
        var title: [16]u8 = undefined;
        kit.widgets.drawTitleBar(canvas, theme, ui.lower(&title, category.title()), context.status);
        kit.widgets.drawHintBar(canvas, theme, &.{
            .{ .key = "f/x", .action = "move" },
            .{ .key = "ent", .action = "open" },
            .{ .key = "spc", .action = "find" },
            .{ .key = "esc", .action = "back" },
        }, null);
    }

    fn renderSearch(self: *const Catalogue, canvas: *kit.Canvas, context: kit.Context) void {
        const theme = context.theme;
        kit.widgets.drawTextField(canvas, theme, .{ .x = 4, .y = 22, .w = 312, .h = 23 }, "~$", self.text());
        var buffer: [demos.all.len]usize = undefined;
        const found = search(self.text(), &buffer);
        drawRows(canvas, theme, 48, search_rows, found, self.found);
        if (found.len == 0) kit.mono.draw(canvas, 12, 58, "no example has this in its name", theme.text);
        kit.widgets.drawTitleBar(canvas, theme, "find", context.status);
        kit.widgets.drawHintBar(canvas, theme, &.{
            .{ .key = "ent", .action = "open" },
            .{ .key = "esc", .action = "back" },
        }, null);
    }

    fn renderGuide(self: *const Catalogue, canvas: *kit.Canvas, context: kit.Context) void {
        const theme = context.theme;
        const info = demos.all[self.open].info;
        var y = ui.paragraph(canvas, 26, info.use, theme.name);
        y = ui.paragraph(canvas, y + 4, info.keys, theme.text);
        _ = ui.paragraph(canvas, y + 4, info.result, theme.text);
        var path: [64]u8 = undefined;
        const source = std.fmt.bufPrint(&path, "src/demos/{s}.zig", .{demos.all[self.open].file}) catch unreachable;
        kit.mono.draw(canvas, ui.left, 138, source, theme.highlight);
        var title: [24]u8 = undefined;
        kit.widgets.drawTitleBar(canvas, theme, ui.lower(&title, info.name), context.status);
        kit.widgets.drawHintBar(canvas, theme, &.{
            .{ .key = "fn+h", .action = "demo" },
            .{ .key = "esc", .action = "back" },
        }, null);
    }

    pub fn render(self: *const Catalogue, canvas: *kit.Canvas, context: kit.Context) void {
        ui.background(canvas, context.theme);
        switch (self.view) {
            .grid => self.renderGrid(canvas, context),
            .list => self.renderList(canvas, context),
            .search => self.renderSearch(canvas, context),
            .demo => if (self.guide) self.renderGuide(canvas, context) else demos.all[self.open].render(canvas, context),
        }
    }
};

fn press(catalogue: *Catalogue, key: @FieldType(kit.KeyEvent, "key")) kit.Action {
    return catalogue.handleKey(.{ .key = key, .down = true });
}

fn pressNamed(catalogue: *Catalogue, named: kit.NamedKey) kit.Action {
    return press(catalogue, .{ .named = named });
}

fn typeText(catalogue: *Catalogue, text: []const u8) void {
    for (text) |character| _ = press(catalogue, .{ .character = character });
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
    try std.testing.expectEqual(View.demo, catalogue.view);
    try std.testing.expectEqual(indexOf("Tiles"), catalogue.open);
    // Tiles keeps Esc for its own placeholder until the grid shows, then leaves.
    while (catalogue.view == .demo) _ = pressNamed(&catalogue, .esc);
    try std.testing.expectEqual(View.search, catalogue.view);
    try std.testing.expectEqualStrings("drawTile", catalogue.text());
    _ = pressNamed(&catalogue, .esc);
    try std.testing.expectEqual(View.grid, catalogue.view);
}

test "other names find a control" {
    for ([_][2][]const u8{ .{ "Choices", "Radio" }, .{ "Toggle", "Button" }, .{ "Focus trap", "Dialog" }, .{ "Confirmation", "Dialog" } }) |pair| {
        var buffer: [demos.all.len]usize = undefined;
        const found = search(pair[0], &buffer);
        try std.testing.expect(found.len > 0);
        try std.testing.expectEqualStrings(pair[1], demos.all[found[0]].info.name);
    }
}

test "an empty search opens nothing" {
    var catalogue: Catalogue = .{};
    _ = pressNamed(&catalogue, .space);
    typeText(&catalogue, "qqq");
    _ = pressNamed(&catalogue, .enter);
    try std.testing.expectEqual(View.search, catalogue.view);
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
    while (catalogue.view == .demo) _ = pressNamed(&catalogue, .esc);
    try std.testing.expectEqual(View.list, catalogue.view);
    try std.testing.expectEqual(1, catalogue.rows[0]);
    _ = pressNamed(&catalogue, .enter);
    try std.testing.expectEqual(opened, catalogue.open);
}

test "every guide fits above its source path" {
    for (demos.all) |entry| {
        const lines = ui.lineCount(entry.info.use) + ui.lineCount(entry.info.keys) + ui.lineCount(entry.info.result);
        std.testing.expect(lines <= guide_lines) catch |err| {
            std.debug.print("the guide of {s} needs {d} lines\n", .{ entry.info.name, lines });
            return err;
        };
    }
}

test "Esc on the grid quits" {
    var catalogue: Catalogue = .{};
    try std.testing.expectEqual(kit.Action.quit, pressNamed(&catalogue, .esc));
}

var test_canvas: kit.Canvas = .{};

test "every screen renders in both themes" {
    for ([_]kit.BuiltInTheme{ .default, .orange }) |name| {
        const theme = name.load();
        const context: kit.Context = .{ .theme = &theme, .status = .{} };
        var catalogue: Catalogue = .{};
        for (0..category_count) |category| {
            catalogue.category = category;
            catalogue.view = .grid;
            catalogue.render(&test_canvas, context);
            catalogue.view = .list;
            catalogue.render(&test_canvas, context);
        }
        for (0..demos.all.len) |index| {
            catalogue.openDemo(index, .list);
            catalogue.render(&test_canvas, context);
            catalogue.guide = true;
            catalogue.render(&test_canvas, context);
        }
    }
}

/// What must hold after any key: every selection is on its list, and only an open demo with
/// its guide closed may ask for time.
fn checkRules(catalogue: *const Catalogue) !void {
    try std.testing.expect(catalogue.category < category_count);
    for (catalogue.rows, 0..) |row, category| {
        var buffer: [demos.all.len]usize = undefined;
        const listed = inCategory(@fromBackingInt(@intCast(category)), &buffer);
        try std.testing.expect(listed.len == 0 or row < listed.len);
    }
    if (catalogue.view == .search) {
        var buffer: [demos.all.len]usize = undefined;
        const found = search(catalogue.text(), &buffer);
        try std.testing.expect(found.len == 0 or catalogue.found < found.len);
    }
    if (catalogue.view != .demo or catalogue.guide) try std.testing.expectEqual(null, catalogue.tickInterval());
    try std.testing.expect(catalogue.query_length <= catalogue.query.len);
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
            if (catalogue.view == .grid and event.down and event.is(.esc)) continue; // that would quit
            _ = catalogue.handleKey(event);
            try checkRules(&catalogue);
            if (step % 25 == 0) catalogue.render(&test_canvas, context);
        }
        // From wherever the walk ended, Esc gets back to the grid, and then quits.
        var presses: usize = 0;
        while (catalogue.view != .grid) : (presses += 1) {
            try std.testing.expect(presses < 20);
            _ = catalogue.handleKey(.{ .key = .{ .named = .esc }, .down = true });
            _ = catalogue.handleKey(.{ .key = .{ .named = .esc }, .down = false });
        }
        try std.testing.expectEqual(kit.Action.quit, pressNamed(&catalogue, .esc));
    }
}
