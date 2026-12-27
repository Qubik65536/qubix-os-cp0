//! Search: type part of a name, then open an app or a setting with Enter.
//!
//! Apps, individual settings and the two guides are found together. Names that start with the
//! query come first, apps before settings. The query is a kit text field, so plain letters and digits
//! type and Ctrl+Space switches to Pinyin. Fn+F/X (up, down) move one result and Fn+L/M
//! (Page Up, Page Down) three. The keys and the hints come from the same bindings.
//!
//! An app that is hidden from Home is found too, and Tab puts it there again. One for a time of the year has its tile only
//! then, so only then Tab does so.

const std = @import("std");
const kit = @import("kit");
const apps = @import("apps.zig");
const layouts = @import("layout.zig");
const everywhere = @import("home.zig").everywhere;

const App = apps.App;
const Layout = layouts.Layout;
const Setting = kit.settings.Setting;

/// A result is two line boxes with room around them, so three fit under the query.
const row_height = 34;
const visible_rows = kit.ui.rowsThatFit(kit.ui.roomLeft(&.{kit.ui.field_height}), row_height);
const page: isize = visible_rows;

/// The keys of search that only the help lists.
const others = [_]kit.widgets.Hint{
    .{ .key = "Fn+F/X", .action = "Move" },
    .{ .key = "Ctrl+Spc", .action = "Input Language" },
};
/// With a hidden app selected, its Tab has the room of the page keys in the hint bar.
const others_with_page = [_]kit.widgets.Hint{.{ .key = "Fn+L/M", .action = "Page" }} ++ others;

/// The walkthrough again, at any time: the launcher tour or the keyboard guide.
pub const Guide = enum {
    tour,
    keyboard,

    fn label(self: Guide) []const u8 {
        return switch (self) {
            .tour => "Launcher Tour",
            .keyboard => "Keyboard Guide",
        };
    }
};

/// A result: an app to open, a setting to open in Settings, or a guide.
pub const Result = union(enum) {
    app: App,
    /// An app that isn't on Home, and that Tab puts there.
    hidden: App,
    setting: Setting,
    guide: Guide,

    /// What shows. The title of an app may lie in the buffer.
    pub fn name(self: *const Result, buffer: *[apps.max_name]u8) []const u8 {
        return switch (self.*) {
            .app, .hidden => |*app| app.title(buffer),
            .setting => |setting| setting.label(),
            .guide => |guide| guide.label(),
        };
    }

    /// What tells it from another result of the same name.
    pub fn key(self: *const Result) []const u8 {
        return switch (self.*) {
            .app, .hidden => |*app| app.key(),
            .setting => |setting| setting.label(),
            .guide => |guide| guide.label(),
        };
    }
};

/// Where the query is in the title of an app or in the name of its folder, whichever has it sooner.
fn positionIn(app: *const App, query: []const u8) ?usize {
    var buffer: [apps.max_name]u8 = undefined;
    const in_name = std.ascii.findIgnoreCase(app.name, query);
    const in_title = std.ascii.findIgnoreCase(app.title(&buffer), query) orelse return in_name;
    return @min(in_title, in_name orelse in_title);
}

const guide_count = std.meta.fieldNames(Guide).len;
pub const max_results = apps.max_apps + std.meta.fieldNames(Setting).len + guide_count;

/// The second line of a setting: where Settings has it.
fn place(setting: Setting, buffer: *[32]u8) []const u8 {
    if (setting == .quick_controls) return "Settings";
    return std.fmt.bufPrint(buffer, "Settings / {s}", .{setting.group()}) catch unreachable;
}

/// One result: its icon, its name, and under it what it is. A setting also shows its value.
fn resultRow(b: kit.Builder, result: *const Result, values: *const kit.settings.Values, is_selected: bool) kit.Element {
    const icon = switch (result.*) {
        .app, .hidden => |*app| app.iconOn(b, if (is_selected) .selected else .tile),
        .setting => b.icon(.settings),
        .guide => |guide| b.icon(if (guide == .tour) .home else .keyboard),
    };
    var place_buffer: [32]u8 = undefined;
    var value_buffer: [16]u8 = undefined;
    var name_buffer: [apps.max_name]u8 = undefined;
    const detail = switch (result.*) {
        .app => |*app| b.text(if (app.isOfficial()) "Official App" else "App"),
        .hidden => b.text("Hidden"),
        .guide => b.text("Guide"),
        .setting => |setting| b.row(.{
            b.text(place(setting, &place_buffer)).grow(),
            b.text(values.describeSetting(setting, &value_buffer)).color(b.selectedRole(is_selected, .highlight)),
        }),
    };
    const lines = b.column(.{ b.text(result.name(&name_buffer)), detail.color(b.selectedRole(is_selected, .text)) }).gap(.tiny).grow();
    const row = b.row(.{ icon.color(b.selectedRole(is_selected, .icon)), lines })
        .height(row_height).alignment(.center).gap(.large).paddingLeft(.px(11)).paddingRight(.px(10));
    return b.selectable(row, is_selected);
}

/// The longest query in bytes: 48 letters, or 16 Chinese characters.
pub const max_query = 48;

pub const Search = struct {
    field: kit.TextField = .init(max_query),
    selected: usize = 0,

    /// Letters type here, so the arrows alone move.
    const keys = kit.Bindings(enum { up, down, page_up, page_down, open, back }).init(.{
        .up = .repeatable(.{ .named = .up }, ""),
        .down = .repeatable(.{ .named = .down }, ""),
        .page_up = .repeatable(.pgup, ""),
        .page_down = .repeatable(.pgdn, ""),
        .open = .press(.enter, "Open"),
        .back = .press(.esc, "Back"),
    }).group(.page_up, .page_down, "Page");

    /// The system passes Tab's tap on, since holding it locks.
    const hidden_hints = [_]kit.widgets.Hint{
        .{ .key = "Ent", .action = "Open" },
        .{ .key = "Tab", .action = "Show on Home" },
        .{ .key = "Esc", .action = "Back" },
    };

    /// What a key did that concerns the system: leave search, or open a result.
    pub const Outcome = union(enum) {
        none,
        back,
        open: Result,
    };

    /// A search in an input language, such as the one the last search used.
    pub fn init(language: kit.InputLanguage) Search {
        var search: Search = .{};
        search.field.input.language = language;
        return search;
    }

    pub fn query(self: *const Search) []const u8 {
        return self.field.text();
    }

    /// Finds the apps, settings and guides whose names contain the query, apps also by the name of their
    /// folder. Names that start with it come first.
    pub fn matches(self: *const Search, layout: *const Layout, buffer: *[max_results]Result) []const Result {
        var count: usize = 0;
        for ([_]bool{ true, false }) |at_start| {
            for (layout.apps, 0..) |app, index| {
                const position = positionIn(&app, self.query()) orelse continue;
                if ((position == 0) != at_start) continue;
                // Outside of its season Tab would bring no tile, so nothing says that it would.
                buffer[count] = if (layout.hidden.isSet(index) and layout.isInSeason(index)) .{ .hidden = app } else .{ .app = app };
                count += 1;
            }
            for (std.enums.values(Setting)) |setting| {
                const position = std.ascii.findIgnoreCase(setting.label(), self.query()) orelse continue;
                if ((position == 0) != at_start) continue;
                buffer[count] = .{ .setting = setting };
                count += 1;
            }
            for (std.enums.values(Guide)) |guide| {
                const position = std.ascii.findIgnoreCase(guide.label(), self.query()) orelse continue;
                if ((position == 0) != at_start) continue;
                buffer[count] = .{ .guide = guide };
                count += 1;
            }
        }
        return buffer[0..count];
    }

    /// The selected result, if anything was found.
    pub fn pick(self: *const Search, layout: *const Layout) ?Result {
        var buffer: [max_results]Result = undefined;
        const found = self.matches(layout, &buffer);
        return if (self.selected < found.len) found[self.selected] else null;
    }

    /// Moves the selection, and stops at the first and the last result.
    fn move(self: *Search, layout: *const Layout, steps: isize) void {
        var buffer: [max_results]Result = undefined;
        const count = self.matches(layout, &buffer).len;
        if (count == 0) return;
        const target = @as(isize, @intCast(self.selected)) + steps;
        self.selected = @intCast(std.math.clamp(target, 0, @as(isize, @intCast(count - 1))));
    }

    /// The field gets every key first, its releases too, so that a word being spelled keeps
    /// them, and Esc ends the word before it leaves search.
    pub fn handleKey(self: *Search, event: kit.KeyEvent, layout: *const Layout) Outcome {
        switch (self.field.handleKey(event)) {
            .changed => {
                self.selected = 0;
                return .none;
            },
            .used => return .none,
            .ignored => {},
        }
        switch (keys.match(event) orelse return .none) {
            .up => self.move(layout, -1),
            .down => self.move(layout, 1),
            .page_up => self.move(layout, -page),
            .page_down => self.move(layout, page),
            .open => if (self.pick(layout)) |found| return .{ .open = found },
            .back => return .back,
        }
        return .none;
    }

    /// The query, and under it the results in view. The candidates of a word being spelled
    /// cover the results.
    pub fn view(self: *const Search, b: kit.Builder, layout: *const Layout, values: *const kit.settings.Values) kit.Screen {
        var buffer: [max_results]Result = undefined;
        const found = self.matches(layout, &buffer);
        const is_hidden = self.selected < found.len and found[self.selected] == .hidden;
        b.help(if (is_hidden) &(others_with_page ++ everywhere) else &(others ++ everywhere));
        const first = (self.selected + 1) -| visible_rows;
        const in_view = found[first..@min(first + visible_rows, found.len)];
        var rows: [visible_rows]kit.Element = undefined;
        for (in_view, rows[0..in_view.len], first..) |*result, *row, index| row.* = resultRow(b, result, values, index == self.selected);
        return .{
            .title = b.format("Find {s}", .{self.field.language().label()}),
            .focus = &self.field,
            .body = b.column(.{
                b.input(&self.field, "~$"),
                if (found.len == 0) b.emptyState("Nothing has this in its name.", .{}) else b.column(rows[0..in_view.len]),
            }).gap(.screen),
            .hints = if (is_hidden) .of(&hidden_hints) else keys.hints(),
        };
    }
};

/// Search with what it shows, the apps of Home and the values of the settings, for the
/// runtime to draw.
pub const Frame = struct {
    search: *const Search,
    layout: *const Layout,
    values: *const kit.settings.Values,

    pub fn view(self: *const Frame, b: kit.Builder) kit.Screen {
        return self.search.view(b, self.layout, self.values);
    }
};

const all_apps = apps.bundled.len;
const all_results = all_apps + std.meta.fieldNames(Setting).len + guide_count;

fn typeText(search: *Search, text: []const u8) void {
    for (text) |character| _ = search.handleKey(.{ .key = .{ .character = character }, .down = true }, &layouts.initial);
}

/// The result that a key opens, if any.
fn opened(outcome: Search.Outcome) ?Result {
    return switch (outcome) {
        .open => |result| result,
        .none, .back => null,
    };
}

fn press(search: *Search, named: kit.NamedKey) ?Result {
    return opened(search.handleKey(.{ .key = .{ .named = named }, .down = true }, &layouts.initial));
}

fn names(search: *const Search, buffer: *[max_results]Result) [max_results][]const u8 {
    var found: [max_results][]const u8 = @splat("");
    for (search.matches(&layouts.initial, buffer), 0..) |*result, index| found[index] = result.key();
    return found;
}

test "names that start with the query come first, apps before settings" {
    var search: Search = .{};
    typeText(&search, "S");
    var buffer: [max_results]Result = undefined;
    const found = names(&search, &buffer);
    // Apps in the order Home starts with, then settings, then names with an s further in.
    const at_start = [_][]const u8{ "settings", "ssh", "scope", "store", "satellites", "Screen Timeout", "Set by Network", "Storage", "Start With", "Stock Launcher" };
    for (at_start, found[0..at_start.len]) |expected, name| try std.testing.expectEqualStrings(expected, name);
    try std.testing.expectEqualStrings("files", found[at_start.len]); // has an s at its end
}

test "enter opens the selected match" {
    var search: Search = .{};
    typeText(&search, "s");
    _ = press(&search, .down);
    try std.testing.expectEqualStrings("ssh", press(&search, .enter).?.app.name);
    for (0..4) |_| _ = press(&search, .down);
    try std.testing.expectEqual(Setting.screen_timeout, press(&search, .enter).?.setting);
}

test "tour and gui find the walkthrough again, which Home replays only through Search" {
    var search: Search = .{};
    typeText(&search, "tour");
    try std.testing.expectEqual(Guide.tour, press(&search, .enter).?.guide);
    search = .{};
    typeText(&search, "gui");
    try std.testing.expectEqual(Guide.keyboard, press(&search, .enter).?.guide);
    search = .{};
    typeText(&search, "guide");
    try std.testing.expectEqual(Guide.keyboard, press(&search, .enter).?.guide);
}

test "a hidden app offers its Tab only in its season, as All Apps does" {
    const list = apps.bundled ++ apps.optional;
    var layout = Layout.arrange(&list, "hidden firework").layout;
    var search: Search = .{};
    typeText(&search, "firework");
    for ([_][]const u8{ "2026-07-01", "2026-12-26", "2027-07-01" }, [_]bool{ false, true, false }) |date, is_in_season| {
        layout.setDate(try .parse(date));
        try std.testing.expectEqual(is_in_season, search.pick(&layout).? == .hidden);
        try std.testing.expectEqualStrings("firework", search.pick(&layout).?.key());
    }
}

test "an official app is found by its name, not by its id" {
    const list = apps.bundled ++ [_]App{.{ .id = "official:org.example.tide", .name = "Moon Tide" }};
    const layout = Layout.arrange(&list, "").layout;
    var buffer: [max_results]Result = undefined;
    var search: Search = .{};
    typeText(&search, "tide");
    const found = search.matches(&layout, &buffer);
    try std.testing.expectEqual(1, found.len);
    try std.testing.expectEqualStrings("official:org.example.tide", found[0].key());
    typeText(&search, "x");
    try std.testing.expectEqual(0, search.matches(&layout, &buffer).len);
    search = .{};
    typeText(&search, "example");
    try std.testing.expectEqual(0, search.matches(&layout, &buffer).len);
}

test "an app is found by its title and by the name of its folder" {
    const list = apps.bundled ++ [_]App{.{ .name = "pet", .own_title = "Tide Pool" }};
    const layout = Layout.arrange(&list, "").layout;
    var buffer: [max_results]Result = undefined;
    for ([_][2][]const u8{ .{ "bank shot", "bank-shot" }, .{ "bank-shot", "bank-shot" }, .{ "tide p", "pet" }, .{ "pet", "pet" } }) |case| {
        var search: Search = .{};
        for (case[0]) |character| _ = search.handleKey(.{ .key = if (character == ' ') .{ .named = .space } else .{ .character = character }, .down = true }, &layout);
        const found = search.matches(&layout, &buffer);
        try std.testing.expectEqual(1, found.len);
        try std.testing.expectEqualStrings(case[1], found[0].key());
    }
}

test "the word quick finds Quick Controls" {
    var search: Search = .{};
    typeText(&search, "quick");
    try std.testing.expectEqual(Setting.quick_controls, press(&search, .enter).?.setting);
}

test "pages move three results and stop at both ends" {
    var search: Search = .{};
    _ = press(&search, .pgup);
    try std.testing.expectEqual(0, search.selected);
    _ = press(&search, .pgdn);
    try std.testing.expectEqual(3, search.selected);
    for (0..20) |_| _ = press(&search, .pgdn);
    try std.testing.expectEqual(all_results - 1, search.selected);
    _ = press(&search, .pgup);
    try std.testing.expectEqual(all_results - 4, search.selected);
    // A short list: one page reaches its end.
    typeText(&search, "ssh");
    _ = press(&search, .pgdn);
    try std.testing.expectEqual(0, search.selected);
    try std.testing.expectEqualStrings("ssh", search.query());
}

test "the selection stays on the list" {
    var search: Search = .{};
    for (0..all_results + 5) |_| _ = press(&search, .down);
    try std.testing.expectEqual(all_results - 1, search.selected);
    typeText(&search, "nfc");
    try std.testing.expectEqual(0, search.selected);
    typeText(&search, "q"); // nothing matches
    _ = press(&search, .down);
    try std.testing.expect(press(&search, .enter) == null);
    for (0..9) |_| _ = press(&search, .backspace);
    try std.testing.expectEqualStrings("", search.query());
}

test "digits type into the query" {
    var search: Search = .{};
    typeText(&search, "7");
    try std.testing.expectEqualStrings("7", search.query());
}

test "a long query is cut" {
    var search: Search = .{};
    for (0..60) |_| typeText(&search, "a");
    try std.testing.expectEqual(max_query, search.query().len);
}

test "a hidden app is found as one, and still opens" {
    var layout = layouts.initial;
    layout.hide(layout.placeOf(layout.find("scope").?).?);
    var search: Search = .{};
    typeText(&search, "scope");
    try std.testing.expectEqualStrings("scope", search.pick(&layout).?.hidden.name);
    const enter: kit.KeyEvent = .{ .key = .{ .named = .enter }, .down = true };
    try std.testing.expectEqualStrings("scope", opened(search.handleKey(enter, &layout)).?.hidden.name);
    layout.show(layout.find("scope").?);
    try std.testing.expectEqualStrings("scope", search.pick(&layout).?.app.name);
    typeText(&search, "q");
    try std.testing.expectEqual(null, search.pick(&layout));
}

fn send(search: *Search, event: kit.KeyEvent) ?Result {
    const result = opened(search.handleKey(event, &layouts.initial));
    var up = event;
    up.down = false;
    _ = search.handleKey(up, &layouts.initial);
    return result;
}

test "ctrl+space types Pinyin into the query, and enter keeps the letters without opening" {
    var search: Search = .{};
    const switch_key: kit.KeyEvent = .{ .key = .{ .named = .space }, .down = true, .ctrl = true };
    try std.testing.expect(send(&search, switch_key) == null);
    for ("nihao") |letter| try std.testing.expect(send(&search, .{ .key = .{ .character = letter }, .down = true }) == null);
    try std.testing.expectEqualStrings("", search.query());
    _ = send(&search, .{ .key = .{ .character = '1' }, .down = true });
    try std.testing.expectEqualStrings("\u{4f60}\u{597d}", search.query());
    for ("ssh") |letter| _ = send(&search, .{ .key = .{ .character = letter }, .down = true });
    // Enter ends the word and opens nothing, even with matches.
    try std.testing.expect(send(&search, .{ .key = .{ .named = .enter }, .down = true }) == null);
    try std.testing.expectEqualStrings("\u{4f60}\u{597d}ssh", search.query());
    _ = send(&search, switch_key);
    try std.testing.expectEqual(kit.InputLanguage.english, search.field.language());
}

test "the title shows the input language" {
    var search: Search = .{};
    var buffer: [16]u8 = undefined;
    try std.testing.expectEqualStrings("Find EN", search.field.title("Find", &buffer));
    search = .init(.chinese);
    try std.testing.expectEqualStrings("Find CN", search.field.title("Find", &buffer));
}
/// The screen as it was drawn before the kit built it, to check that both give the same
/// pixels.
const by_hand = struct {
    const list_top = 48;
    const name_left = 47;
    const value_right = kit.width - 14;
    /// Icons are 24 pixels square.
    const icon_size = 24;

    fn drawResult(canvas: *kit.Canvas, theme: *const kit.Theme, result: *const Result, values: *const kit.settings.Values, row: usize, is_selected: bool) void {
        const rect: kit.Rect = .{ .x = 4, .y = list_top + @as(i32, @intCast(row)) * row_height, .w = kit.width - 8, .h = row_height };
        const filled = is_selected and theme.selected == .fill;
        canvas.fill(rect, if (is_selected) theme.selected_tile else theme.tile);
        if (is_selected and !filled) canvas.stroke(rect, 1, theme.main);
        const icon = switch (result.*) {
            .app, .hidden => |*app| app.bitmap orelse app.icon.bitmap(),
            .setting => kit.Icon.settings.bitmap(),
            .guide => |guide| (if (guide == .tour) kit.Icon.home else kit.Icon.keyboard).bitmap(),
        };
        icon.draw(canvas, rect.x + 11, rect.y + @divTrunc(rect.h - icon_size, 2), if (filled) theme.text_on_main else theme.icon);
        const first_line = rect.y + 5;
        const second_line = rect.y + 20;
        var name_buffer: [apps.max_name]u8 = undefined;
        kit.mono.draw(canvas, rect.x + name_left, first_line, result.name(&name_buffer), if (filled) theme.text_on_main else theme.name);
        const detail_color = if (filled) theme.text_on_main else theme.text;
        switch (result.*) {
            .app => kit.mono.draw(canvas, rect.x + name_left, second_line, "App", detail_color),
            .hidden => kit.mono.draw(canvas, rect.x + name_left, second_line, "Hidden", detail_color),
            .guide => kit.mono.draw(canvas, rect.x + name_left, second_line, "Guide", detail_color),
            .setting => |setting| {
                var place_buffer: [32]u8 = undefined;
                kit.mono.draw(canvas, rect.x + name_left, second_line, place(setting, &place_buffer), detail_color);
                var value_buffer: [16]u8 = undefined;
                kit.mono.drawRightAligned(canvas, value_right, second_line, values.describeSetting(setting, &value_buffer), if (filled) theme.text_on_main else theme.highlight);
            },
        }
    }

    fn render(search: *const Search, canvas: *kit.Canvas, context: kit.Context, layout: *const Layout, values: *const kit.settings.Values) void {
        const theme = context.theme;
        var buffer: [max_results]Result = undefined;
        const found = search.matches(layout, &buffer);
        const is_hidden = search.selected < found.len and found[search.selected] == .hidden;
        const first = (search.selected + 1) -| visible_rows;
        for (found[first..@min(first + visible_rows, found.len)], 0..) |*result, row| {
            drawResult(canvas, theme, result, values, row, first + row == search.selected);
        }
        if (found.len == 0) kit.mono.draw(canvas, 12, 58, "Nothing has this in its name.", theme.text);
        search.field.draw(canvas, theme, .{ .x = 4, .y = 22, .w = 312, .h = 23 }, "~$");
        var title: [16]u8 = undefined;
        kit.widgets.drawTitleBar(canvas, theme, search.field.title("Find", &title), context.status);
        kit.widgets.drawHintBar(canvas, theme, search.field.hints() orelse if (is_hidden) &.{
            .{ .key = "Ent", .action = "Open" },
            .{ .key = "Tab", .action = "Show on Home" },
            .{ .key = "Esc", .action = "Back" },
        } else &.{
            .{ .key = "Fn+L/M", .action = "Page" },
            .{ .key = "Ent", .action = "Open" },
            .{ .key = "Esc", .action = "Back" },
        }, null);
    }
};

// Too large for the stack.
var built: kit.Canvas = .{};
var drawn: kit.Canvas = .{};

test "the screen built with the kit has the pixels it had when drawn by hand" {
    const installed = [_]App{.{ .name = "pet", .program = "/apps/pet/app", .bitmap = .{ .rows = @splat(0x0f0f0f) } }};
    const list = apps.bundled ++ installed;
    var layout = Layout.arrange(&list, "").layout;
    for ([_][]const u8{ "ssh", "scope", "pet" }) |name| layout.hide(layout.placeOf(layout.find(name).?).?);
    var prng: std.Random.DefaultPrng = .init(0x5ea7c4);
    const random = prng.random();
    const keys = [_]kit.KeyEvent{
        .{ .key = .{ .character = 's' }, .down = true },              .{ .key = .{ .character = 'e' }, .down = true },
        .{ .key = .{ .character = 'p' }, .down = true },              .{ .key = .{ .character = 'q' }, .down = true },
        .{ .key = .{ .character = '1' }, .down = true },              .{ .key = .{ .named = .backspace }, .down = true },
        .{ .key = .{ .named = .down }, .down = true },                .{ .key = .{ .named = .up }, .down = true },
        .{ .key = .{ .named = .pgdn }, .down = true },                .{ .key = .{ .named = .pgup }, .down = true },
        .{ .key = .{ .named = .space }, .down = true, .ctrl = true },
    };
    var most_bytes: usize = 0;
    var most_elements: usize = 0;
    for ([_]kit.BuiltInTheme{ .default, .orange }) |name| {
        const theme = name.load();
        const context: kit.Context = .{ .theme = &theme, .status = .{ .battery = 64, .clock = .{ 9, 41 } } };
        var values: kit.settings.Values = .{ .theme = name };
        var search: Search = .{};
        for (0..400) |step| {
            if (step % 50 == 0) values.screen_timeout = @fromBackingInt(@intCast(random.uintLessThan(u8, 4)));
            const event = keys[random.uintLessThan(usize, keys.len)];
            _ = search.handleKey(event, &layout);
            var up = event;
            up.down = false;
            _ = search.handleKey(up, &layout);
            drawn.clear(theme.background);
            by_hand.render(&search, &drawn, context, &layout, &values);
            const frame: Frame = .{ .search = &search, .layout = &layout, .values = &values };
            built.clear(theme.background);
            var ui: kit.Ui = .begin(&built, context);
            kit.ui.build(&ui, &frame);
            ui.end();
            most_bytes = @max(most_bytes, ui.used);
            most_elements = @max(most_elements, ui.count);
            try std.testing.expectEqual(null, ui.problem);
            try std.testing.expectEqualSlices(kit.Color, &drawn.pixels, &built.pixels);
        }
    }
    // Three results and the query take a small part of the frame's storage.
    try std.testing.expect(most_bytes <= 160 and most_elements <= 24);
}
