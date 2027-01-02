//! Tests of the Ui: layout, painting in both themes, the components against the widgets they
//! match, and random trees.

const std = @import("std");
const canvases = @import("../canvas.zig");
const font = @import("../font.zig");
const themes = @import("../theme.zig");
const TextField = @import("../text_field.zig").TextField;
const widgets = @import("../widgets.zig");
const kit = @import("../kit.zig");
const layout = @import("layout.zig");
const ui_module = @import("ui.zig");

const Canvas = canvases.Canvas;
const Rect = canvases.Rect;
const Ui = ui_module.Ui;
const Element = ui_module.Element;

// Too large for the stack.
var canvas: Canvas = .{};
var expected: Canvas = .{};

fn context(theme: *const themes.Theme) @import("../app.zig").Context {
    return .{ .theme = theme, .status = .{} };
}

// Parsed at run time: at compile time it would take too long.
var default_theme: themes.Theme = undefined;
var orange_theme: themes.Theme = undefined;

fn loadThemes() void {
    default_theme = themes.BuiltIn.default.load();
    orange_theme = themes.BuiltIn.orange.load();
}

fn expectRect(element: *const Element, x: i32, y: i32, w: i32, h: i32) !void {
    try std.testing.expectEqual(Rect{ .x = x, .y = y, .w = w, .h = h }, element.rect);
}

test "a row puts children side by side, with gaps and padding" {
    loadThemes();
    var ui: Ui = .begin(&canvas, context(&default_theme));
    const a = ui.box().size(10, 10);
    const b = ui.box().size(20, 10);
    const row = ui.row().padding(.tiny).gap(.px(5)).children(.{ a, b });
    ui.add(.{row});
    ui.end();
    // The root fills the content box of the screen, and stretches the row across it.
    try expectRect(row, 4, 3, 312, 14);
    try expectRect(a, 6, 5, 10, 10);
    try expectRect(b, 21, 5, 20, 10);
}

test "a column puts children one under the other, and stretches them" {
    loadThemes();
    var ui: Ui = .begin(&canvas, context(&default_theme));
    ui.title("T");
    const a = ui.box().height(10);
    const b = ui.box().height(5).width(40);
    ui.add(.{ui.column().paddingX(.small).gap(.small).children(.{ a, b })});
    ui.end();
    // The content box starts a gap below the title bar.
    try expectRect(a, 8, 22, 304, 10);
    try expectRect(b, 8, 36, 40, 5);
}

test "growing children share the free room, rounded down" {
    loadThemes();
    var ui: Ui = .begin(&canvas, context(&default_theme));
    const fixed = ui.box().width(20);
    const one = ui.box().grow();
    const two = ui.box().grow();
    const three = ui.box().grow();
    ui.add(.{ui.row().width(102).children(.{ fixed, one, two, three })});
    ui.end();
    try std.testing.expectEqual(27, one.rect.w);
    try std.testing.expectEqual(51, two.rect.x);
    try std.testing.expectEqual(78, three.rect.x);
}

test "children align across and are justified along" {
    loadThemes();
    for ([_]ui_module.Align{ .start, .center, .end }, [_]i32{ 0, 15, 30 }) |alignment, y| {
        var ui: Ui = .begin(&canvas, context(&default_theme));
        const small = ui.box().size(10, 10);
        ui.add(.{ui.row().height(40).alignment(alignment).child(small)});
        ui.end();
        try std.testing.expectEqual(3 + y, small.rect.y);
    }
    for ([_]ui_module.Justify{ .start, .center, .end, .between }, [_][2]i32{ .{ 0, 10 }, .{ 40, 50 }, .{ 80, 90 }, .{ 0, 90 } }) |justify, xs| {
        var ui: Ui = .begin(&canvas, context(&default_theme));
        const a = ui.box().size(10, 10);
        const b = ui.box().size(10, 10);
        ui.add(.{ui.row().width(100).justify(justify).children(.{ a, b })});
        ui.end();
        try std.testing.expectEqual(4 + xs[0], a.rect.x);
        try std.testing.expectEqual(4 + xs[1], b.rect.x);
    }
}

test "nested boxes, text sizes and anchored children" {
    loadThemes();
    var ui: Ui = .begin(&canvas, context(&default_theme));
    const label = ui.text("abc");
    const wide = ui.text("\u{4f60}\u{597d}");
    const small = ui.text("abc").font(.small);
    const wrapped = ui.text("aaaa bbbb cccc").wrap();
    const badge = ui.box().size(8, 8).at(.top_right, .px(6), .px(-4));
    const inner = ui.row().gap(.px(1)).alignment(.start).children(.{ label, wide, small });
    const outer = ui.column().padding(.px(10)).children(.{ inner, ui.column().width(72).child(wrapped), badge });
    ui.add(.{outer});
    ui.end();
    // Each line of text is a line box: the capitals and 2 pixels above and below.
    try expectRect(label, 14, 13, 24, 13);
    try std.testing.expectEqual(32, wide.rect.w);
    try std.testing.expectEqual(21, small.rect.w);
    try std.testing.expectEqual(12, small.rect.h);
    // 72 pixels hold nine cells: two words to a line.
    try std.testing.expectEqual(2 * 13, wrapped.rect.h);
    try expectRect(badge, 316 - 6 - 8, 3 - 4, 8, 8);
    try std.testing.expectEqual(10 + 13 + 26 + 10, outer.rect.h);
}

test "a percent width is a part of the parent's room" {
    loadThemes();
    var ui: Ui = .begin(&canvas, context(&default_theme));
    const bar = ui.box().widthPercent(60).fillHeight();
    ui.add(.{ui.box().size(280, 12).padding(.tiny).child(bar)});
    ui.end();
    try expectRect(bar, 6, 5, 165, 8);
}

test "too many elements still draw, with a marker" {
    loadThemes();
    var ui: Ui = .begin(&canvas, context(&default_theme));
    canvas.clear(default_theme.background);
    const column = ui.column();
    for (0..ui_module.max_elements + 10) |_| _ = column.child(ui.text("x"));
    ui.add(.{column});
    ui.end();
    try std.testing.expect(ui.overflowed);
    try std.testing.expectEqual(default_theme.highlight, canvas.pixels[316]);
}

test "an element joins one parent, and never its own child" {
    loadThemes();
    var ui: Ui = .begin(&canvas, context(&default_theme));
    const a = ui.column();
    const b = ui.column();
    _ = a.child(b);
    _ = b.child(a);
    const c = ui.column().child(b);
    ui.add(.{ a, c });
    ui.end();
    try std.testing.expectEqual(a.index, b.parent);
    try std.testing.expectEqual(ui_module.Element, @TypeOf(a.*));
    try std.testing.expectEqual(@as(u16, ui.root_index), a.parent);
}

test "a list row draws what drawListItem draws, in both themes" {
    loadThemes();
    for ([_]*const themes.Theme{ &default_theme, &orange_theme }) |theme| {
        for ([_]?@import("../icon.zig").Icon{ null, .files }) |icon| for ([_]bool{ false, true }) |selected| {
            const rect: Rect = .{ .x = 4, .y = 48, .w = 312, .h = 26 };
            expected.clear(theme.background);
            widgets.drawListItem(&expected, theme, rect, icon, "settings", selected);
            canvas.clear(theme.background);
            var ui: Ui = .begin(&canvas, context(theme));
            _ = ui.root().padding(.none);
            ui.add(.{ui.column().paddingTop(.px(48)).paddingX(.small).child(ui.listRow(.{ .label = "settings", .icon = icon }, selected))});
            ui.end();
            try std.testing.expectEqualSlices(canvases.Color, &expected.pixels, &canvas.pixels);
        };
    }
}

test "an input draws what drawTextField draws, and the bars what the widgets draw" {
    loadThemes();
    for ([_]*const themes.Theme{ &default_theme, &orange_theme }) |theme| {
        var field: TextField = .init(24);
        field.setText("ter");
        expected.clear(theme.background);
        widgets.drawTextField(&expected, theme, .{ .x = 4, .y = 22, .w = 312, .h = 23 }, "~$", "ter");
        widgets.drawTitleBar(&expected, theme, "Find", .{});
        widgets.drawHintBar(&expected, theme, &.{.{ .key = "Ent", .action = "Open" }}, .{ .count = 2, .current = 1 });
        canvas.clear(theme.background);
        var ui: Ui = .begin(&canvas, context(theme));
        ui.title("Find");
        ui.hint("Ent", "Open");
        ui.pages(2, 1);
        ui.add(ui.input(&field, "~$"));
        ui.end();
        try std.testing.expectEqualSlices(canvases.Color, &expected.pixels, &canvas.pixels);
    }
}

test "hints that don't fit are left out from the end" {
    loadThemes();
    var ui: Ui = .begin(&canvas, context(&default_theme));
    for (0..6) |_| ui.hint("Fn+H", "Help");
    try std.testing.expectEqual(3, ui.fittingHints().len);
    ui.end();
}

test "every component renders in both themes" {
    loadThemes();
    for ([_]*const themes.Theme{ &default_theme, &orange_theme }) |theme| {
        for ([_]bool{ false, true }) |disabled| {
            canvas.clear(theme.background);
            var ui: Ui = .begin(&canvas, context(theme));
            var field: TextField = .init(24);
            field.setText("\u{4f60}\u{597d} ok");
            const list_state: ui_module.ListState = .{ .selected = 3, .rows = 2 };
            const tabs_state: ui_module.TabsState = .{ .selected = 1, .disabled = disabled };
            ui.title("Components");
            ui.hints(&.{ .{ .key = "Ent", .action = "Open" }, .{ .key = "Esc", .action = "Back" } });
            ui.add(.{
                ui.input(&field, "~$"),
                ui.row().gap(.small).children(.{
                    ui.list(&list_state, &[_][]const u8{ "a", "b", "c", "d", "e" }, .{ .scroll_bar = true }).grow(),
                    ui.list(&list_state, &[_]ui_module.ListItem{ .{ .label = "x", .value = "1", .icon = .gps }, .{ .label = "y" } }, .{}).grow(),
                }),
                ui.tabs(&tabs_state, &.{ "one", "two", "three" }, .{}),
                ui.tabs(&tabs_state, &.{ "one", "two" }, .{ .style = .segmented }),
                ui.row().gap(.small).children(.{
                    ui.button("Save", .{ .primary = true, .disabled = disabled }),
                    ui.checkbox("a", .{ .checked = true, .disabled = disabled }),
                    ui.radio("b", .{ .chosen = true, .disabled = disabled }),
                    ui.toggleSwitch(true, .{ .label = "c", .disabled = disabled }),
                }),
                ui.row().gap(.small).children(.{
                    ui.box().width(48).child(ui.slider(70, .{ .disabled = disabled })),
                    ui.progress(40, .{ .caption = "40%", .muted = disabled }).width(60),
                    ui.badge(120, .{ .disabled = disabled }),
                    ui.badge(3, .{ .dot = true }),
                    ui.badge(0, .{}),
                    ui.keyBadge("ent"),
                    ui.spinner(1.0, !disabled),
                    ui.tile(.files, "files", true).at(.bottom_right, .none, .none),
                }),
                ui.descriptionList(&.{ "Title", "Album" }, &.{ "A very long title that does not fit", "x" }, .{ .selected = 0 }),
                ui.emptyState("nothing", .{ .detail = "Backspace clears the filter, and the list returns." }),
                ui.paint(@as(u8, 3), struct {
                    fn draw(value: u8, on: *Canvas, rect: Rect, roles: *const themes.Theme) void {
                        on.fill(.{ .x = rect.x, .y = rect.y, .w = value, .h = value }, roles.icon);
                    }
                }.draw).size(10, 10),
            });
            ui.dialog("Discard your edits?", &.{ "Discard", "Keep" }, &tabs_state);
            ui.notification("Ben: on my way, and this message is far too long to fit");
            ui.end();
            try std.testing.expect(!ui.overflowed);
        }
    }
}

test "centring needs no offsets: a line box sits in the middle of a row" {
    loadThemes();
    var ui: Ui = .begin(&canvas, context(&default_theme));
    const label = ui.text("Mute");
    const centred = ui.column().grow().center().child(label);
    ui.title("T");
    ui.hint("Ent", "Go");
    ui.add(.{centred});
    ui.end();
    // The content box is 312 by 130 at 4, 22, and the line box 32 by 13.
    try expectRect(centred, 4, 22, 312, 130);
    try expectRect(label, 4 + 140, 22 + 58, 32, 13);
    // In a list row the capitals start 8 pixels down, as drawListItem draws them.
    var row: Ui = .begin(&canvas, context(&default_theme));
    const name = row.text("files");
    row.add(row.row().height(ui_module.row_height).alignment(.center).child(name));
    row.end();
    try std.testing.expectEqual(3 + 8, name.rect.y + font.line_room);
}

test "a box that clips cuts what its children draw at its edge" {
    loadThemes();
    canvas.clear(default_theme.background);
    var ui: Ui = .begin(&canvas, context(&default_theme));
    _ = ui.root().padding(.none);
    ui.add(ui.row().size(10, 10).clip().child(ui.box().size(40, 40).background(.highlight)));
    ui.end();
    try std.testing.expectEqual(default_theme.highlight, canvas.pixels[9 * canvases.width + 9]);
    try std.testing.expectEqual(default_theme.background, canvas.pixels[9 * canvases.width + 10]);
    try std.testing.expectEqual(default_theme.background, canvas.pixels[10 * canvases.width + 9]);
    try std.testing.expectEqual(canvases.Rect{ .x = 0, .y = 0, .w = 320, .h = 170 }, canvas.clip);
}

test "a dialog is centred between the bars, and a notification sits at the top" {
    loadThemes();
    var focus: ui_module.TabsState = .{};
    var ui: Ui = .begin(&canvas, context(&default_theme));
    ui.title("T");
    ui.hint("Ent", "Go");
    const behind = ui.box().height(ui_module.row_height).background(.tile);
    ui.add(behind);
    ui.dialog("Discard?", &.{ "Discard", "Keep" }, &focus);
    ui.notification("Ben: on my way");
    ui.end();
    const dialog = ui.element(ui.overlays[0].index);
    try std.testing.expectEqual(@divTrunc(320 - dialog.rect.w, 2), dialog.rect.x);
    try std.testing.expectEqual(19 + @divTrunc(134 - dialog.rect.h, 2), dialog.rect.y);
    // The screen behind the dialog is cleared, and the notification waits for it to close.
    try std.testing.expectEqual(default_theme.background, canvas.pixels[@intCast(behind.rect.y * canvases.width + 10)]);
    try std.testing.expectEqual(0, ui.element(ui.overlays[1].index).rect.h);
    var alone: Ui = .begin(&canvas, context(&default_theme));
    alone.title("t");
    alone.notification("Ben: on my way");
    alone.end();
    try expectRect(alone.element(alone.overlays[0].index), 4, 22, 312, ui_module.compact_height);
}

test "a notification shows every word of its message, in a smaller font where there are many lines" {
    loadThemes();
    const words = "Failed to set the clock, as the service said no. ";
    var buffer: [350]u8 = undefined;
    for (&buffer, 0..) |*byte, index| byte.* = words[index % words.len];
    for ([_]usize{ 10, 38, 39, 120, 240, buffer.len }) |length| {
        const message = buffer[0..length];
        var ui: Ui = .begin(&canvas, context(&default_theme));
        ui.title("T");
        ui.notification(message);
        ui.end();
        const box = ui.element(ui.overlays[0].index);
        const text = ui.element(box.first);
        const face = text.resolved.font.face();
        // Each line that the text needs is between the bars.
        const columns = layout.columnsIn(face, text.rect.w);
        const lines: i32 = if (text.style.wrap) @intCast(layout.lineCount(message, columns)) else 1;
        try std.testing.expect(text.style.wrap or face.measure(message) <= text.rect.w);
        try std.testing.expect(!text.style.ellipsis and text.rect.h >= lines * face.lineHeight());
        try std.testing.expect(box.rect.y >= widgets.content.y and box.rect.y + box.rect.h <= widgets.content.y + widgets.content.h);
        try std.testing.expect(text.rect.y + text.rect.h <= box.rect.y + box.rect.h);
    }
}

/// Builds a random tree under parent, sized so that it can fit, and returns how many
/// elements it made.
fn randomTree(ui: *Ui, random: std.Random, parent: *Element, depth: usize) void {
    const count = random.uintLessThan(usize, 4);
    for (0..count) |_| {
        const leaf = depth == 0 or random.uintLessThan(u8, 3) == 0;
        const made = if (leaf) switch (random.uintLessThan(u8, 4)) {
            0 => ui.text("abc"),
            1 => ui.icon(.gps),
            2 => ui.box().size(random.uintLessThan(u8, 30), random.uintLessThan(u8, 30)),
            else => ui.spacer(),
        } else if (random.boolean()) ui.row() else ui.column();
        _ = made.gap(.px(random.uintLessThan(u8, 4))).padding(.px(random.uintLessThan(u8, 4)));
        _ = made.alignment(random.enumValue(ui_module.Align)).justify(random.enumValue(ui_module.Justify));
        if (random.uintLessThan(u8, 4) == 0) _ = made.grow();
        if (random.uintLessThan(u8, 6) == 0) _ = made.fillWidth();
        if (random.uintLessThan(u8, 6) == 0) _ = made.border(.main).corners(.highlight).background(.tile);
        if (random.uintLessThan(u8, 8) == 0) _ = made.clip();
        _ = parent.child(made);
        if (!leaf) randomTree(ui, random, made, depth - 1);
    }
}

fn checkInside(element: *const Element) !void {
    // A box that clips may be squeezed below its content, which it then cuts.
    if (element.style.clip) return;
    var children = element.iterator();
    while (children.next()) |child| {
        if (child.style.anchor != null) continue;
        const outer = element.rect;
        const inner = child.rect;
        std.testing.expect(inner.x >= outer.x and inner.y >= outer.y and inner.x + inner.w <= outer.x + outer.w and inner.y + inner.h <= outer.y + outer.h) catch |err| {
            std.debug.print("{any} {any} {any}\n is outside {any} {any}\n", .{ inner, child.style, child.content, outer, element.style });
            return err;
        };
        try checkInside(child);
    }
}

test "random trees: what fits lies inside its parent, and nothing panics" {
    loadThemes();
    var prng: std.Random.DefaultPrng = .init(0x51de);
    const random = prng.random();
    var checked: usize = 0;
    for (0..2000) |_| {
        var ui: Ui = .begin(&canvas, context(if (random.boolean()) &default_theme else &orange_theme));
        if (random.boolean()) ui.title("Random");
        const top = if (random.boolean()) ui.row() else ui.column();
        randomTree(&ui, random, top, 4);
        ui.add(.{top});
        const fits = blk: {
            layout.inherit(ui.root(), .mono, .text, false);
            const size = layout.measure(ui.root(), canvases.width);
            break :blk size[0] <= canvases.width and size[1] <= canvases.height - 19;
        };
        ui.end();
        if (fits) {
            try checkInside(ui.root());
            checked += 1;
        }
    }
    try std.testing.expect(checked > 1000);
}

test "a list can have compact rows, and a disabled one is muted with no row marked" {
    loadThemes();
    for ([_]*const themes.Theme{ &default_theme, &orange_theme }) |theme| {
        var ui: Ui = .begin(&canvas, context(theme));
        canvas.clear(theme.background);
        const state: ui_module.ListState = .{ .selected = 1 };
        const compact = ui.list(&state, &[_][]const u8{ "a", "b" }, .{ .compact = true });
        const muted = ui.list(&state, &[_][]const u8{ "a", "b" }, .{ .disabled = true });
        ui.add(.{ compact, muted });
        ui.end();
        const first = ui.element(compact.first);
        try std.testing.expectEqual(ui_module.compact_height, first.rect.h);
        try std.testing.expectEqual(first.rect.y + ui_module.compact_height, ui.element(first.next).rect.y);
        // Disabled, the selected row looks like the others, and its text is muted.
        const row = ui.element(ui.element(muted.first).next);
        try std.testing.expectEqual(ui_module.row_height, row.rect.h);
        try std.testing.expectEqual(theme.tile, canvas.pixels[@intCast(row.rect.y * canvases.width + row.rect.x)]);
        try std.testing.expect(ui.element(row.first).resolved.muted);
    }
}

test "a row's value can have a colour of its own, and a tab a count" {
    loadThemes();
    var ui: Ui = .begin(&canvas, context(&default_theme));
    const bitmap: @import("../icon.zig").Bitmap = .{ .rows = @splat(1) };
    const plain = ui.listRow(.{ .label = "a", .value = "Update", .bitmap = &bitmap, .value_color = .highlight }, false);
    const filled = ui.listRow(.{ .label = "b", .value = "Update", .value_color = .highlight }, true);
    const tabs = ui.tabs(&.{}, &.{ "Browse", "Updates" }, .{ .counts = &.{ 0, 2 } });
    ui.add(.{ plain, filled, tabs });
    ui.end();
    // The bitmap comes first, and the value keeps its colour, on a filled row too.
    try std.testing.expect(ui.element(plain.first).content == .bitmap);
    try std.testing.expectEqual(ui_module.Role.highlight, ui.element(plain.last).style.color.?);
    try std.testing.expectEqual(ui_module.Role.highlight, ui.element(filled.last).style.color.?);
    // Only the tab with a count has a badge after its name.
    try std.testing.expectEqual(ui.element(tabs.first).first, ui.element(tabs.first).last);
    try std.testing.expectEqual(ui_module.Role.highlight, ui.element(ui.element(tabs.last).last).style.background.?);
}

test "dense rows are 16 pixels, so eight fit between the bars with room for a line" {
    loadThemes();
    var ui: Ui = .begin(&canvas, context(&default_theme));
    ui.title("T");
    ui.hint("Esc", "Back");
    const names = [_][]const u8{ "1", "2", "3", "4", "5", "6", "7", "8" };
    const list = ui.list(&.{ .selected = 7 }, &names, .{ .dense = true, .compact = true });
    ui.add(list);
    ui.end();
    try std.testing.expectEqual(8 * ui_module.dense_height, list.rect.h);
    try std.testing.expectEqual(ui_module.dense_height, ui.element(list.last).rect.h);
}

/// The small screen of docs/2-making-apps/07-how-an-app-works.md, as it is written there, so that it keeps
/// compiling. The tests of the C++, Rust and OCaml templates build it in their languages.
const documents = struct {
    const names = [_][]const u8{ "files", "gps", "ssh" };

    const App = struct {
        rows: kit.ListState = .{},

        const keys = kit.Bindings(enum { open }).init(.{ .open = .press(.enter, "Open") });

        pub fn view(self: *const App, b: kit.Builder) kit.Screen {
            return .{
                .title = "Find",
                .body = b.column(.{
                    b.list(&self.rows, &names, .{ .scroll_bar = true }),
                    b.text("3 apps").color(.highlight).paddingX(.small),
                }).gap(.screen),
                .hints = keys.hints(),
            };
        }
    };
};

test "the small screen of the documents draws its list under the title" {
    loadThemes();
    const app: documents.App = .{};
    kit.ui.draw(&app, &canvas, context(&default_theme));
    // The selected row takes the width of the content box, from the top of it.
    try std.testing.expectEqual(default_theme.selected_tile, canvas.pixels[24 * canvases.width + 6]);
    try std.testing.expectEqual(default_theme.selected_tile, canvas.pixels[45 * canvases.width + 313]);
    try std.testing.expectEqual(default_theme.background, canvas.pixels[45 * canvases.width + 317]);
}

/// The layers of docs/2-making-apps/10-component-reference.md, as they are written there, and the
/// same screen in the older form of a view.
const with_layers = struct {
    const names = [_][]const u8{ "Harbour", "Mill", "Tower" };
    const units = [_][]const u8{ "Metric", "Imperial" };

    const Places = struct {
        rows: kit.ListState = .{ .rows = 3 },
        unit: usize = 0,
        shows_details: bool = false,
        shows_help: bool = false,
        /// While the menu of units is open.
        menu: ?kit.TabsState = null,
        message: ?[]const u8 = null,
        question: ?kit.Confirmation = null,

        pub fn view(self: *const Places, b: kit.Builder) kit.Screen {
            const rows = b.list(&self.rows, &names, .{});
            const unit = b.select(&units, self.unit, .{ .open = if (self.menu) |*menu| menu else null });
            return .{
                .title = "Places",
                .body = b.column(.{ rows, unit }).gap(.screen),
                .sheet = if (self.shows_details) .{ .over = rows, .content = b.text("12 km away") } else null,
                .popover = if (self.shows_help) .{ .beside = unit, .content = b.text("For distances") } else null,
                .notification = self.message,
                .modal = if (self.question) |*question| b.dialog(question) else null,
            };
        }
    };

    const Older = struct {
        places: *const Places,

        pub fn view(self: *const Older, ui: *Ui) void {
            const places = self.places;
            const rows = ui.list(&places.rows, &names, .{});
            const unit = ui.select(&units, places.unit, .{ .open = if (places.menu) |*menu| menu else null });
            ui.title("Places");
            ui.add(.{ rows, unit });
            if (places.message) |message| ui.notification(message);
            if (places.shows_details) ui.sheet(rows, ui.text("12 km away"));
            if (places.shows_help) ui.popover(unit, ui.text("For distances"));
            if (places.question) |*question| ui.confirmation(question);
        }
    };
};

test "each layer of a screen draws what its function of the Ui draws" {
    loadThemes();
    var plain: Canvas = .{};
    const closed: with_layers.Places = .{};
    kit.ui.draw(&closed, &plain, context(&default_theme));
    for ([_]with_layers.Places{
        .{ .shows_details = true },
        .{ .shows_help = true },
        .{ .menu = .{ .selected = 1 } },
        .{ .message = "The map is saved." },
        .{ .question = .init(.{ .message = "Remove Mill?", .cancel_label = "Keep", .confirm_label = "Remove", .default_choice = .cancel }) },
    }) |places| {
        kit.ui.draw(&places, &canvas, context(&default_theme));
        kit.ui.draw(&with_layers.Older{ .places = &places }, &expected, context(&default_theme));
        try std.testing.expectEqualSlices(canvases.Color, &expected.pixels, &canvas.pixels);
        try std.testing.expect(!std.mem.eql(u8, std.mem.sliceAsBytes(&plain.pixels), std.mem.sliceAsBytes(&canvas.pixels)));
    }
}

fn pixelAt(target: *const Canvas, x: i32, y: i32) canvases.Color {
    return target.pixels[@intCast(y * canvases.width + x)];
}

test "a box of an app's own takes the selected look of a tile of Home" {
    loadThemes();
    const rect: Rect = .{ .x = 4, .y = 22, .w = 102, .h = 62 };
    for ([_]*const themes.Theme{ &default_theme, &orange_theme }) |theme| for ([_]bool{ false, true }) |selected| {
        expected.clear(theme.background);
        widgets.drawTile(&expected, theme, rect, .settings, "x", selected);
        canvas.clear(theme.background);
        var ui: Ui = .begin(&canvas, context(theme));
        _ = ui.root().padding(.none);
        const tile = ui.selectableTile(ui.box().size(rect.w, rect.h), selected);
        ui.add(ui.column().paddingTop(.px(rect.y)).paddingX(.small).child(tile));
        ui.end();
        try expectRect(tile, rect.x, rect.y, rect.w, rect.h);
        // The frame, the corners and the fill agree; the icon and name are the tile's own.
        for (0..2) |ring| {
            const inset: i32 = @intCast(ring);
            var x = rect.x;
            while (x < rect.x + rect.w) : (x += 1) for ([_]i32{ rect.y + inset, rect.y + rect.h - 1 - inset }) |y| {
                try std.testing.expectEqual(pixelAt(&expected, x, y), pixelAt(&canvas, x, y));
            };
            var y = rect.y;
            while (y < rect.y + rect.h) : (y += 1) for ([_]i32{ rect.x + inset, rect.x + rect.w - 1 - inset }) |at| {
                try std.testing.expectEqual(pixelAt(&expected, at, y), pixelAt(&canvas, at, y));
            };
        }
        try std.testing.expectEqual(pixelAt(&expected, rect.x + 4, rect.y + 4), pixelAt(&canvas, rect.x + 4, rect.y + 4));
        const filled = selected and theme.selected == .fill;
        try std.testing.expectEqual(if (filled) ui_module.Role.text_on_main else .name, tile.style.color.?);
    };
}

test "a part with a colour of its own stays readable on a filled selection" {
    loadThemes();
    var ui: Ui = .begin(&canvas, context(&default_theme));
    try std.testing.expectEqual(ui_module.Role.text_on_main, ui.selectedRole(true, .text));
    try std.testing.expectEqual(ui_module.Role.text, ui.selectedRole(false, .text));
    ui.end();
    var framed: Ui = .begin(&canvas, context(&orange_theme));
    try std.testing.expectEqual(ui_module.Role.icon, framed.selectedRole(true, .icon));
    // A box of an app's own is marked as a list row is.
    const row = framed.selectable(framed.row(), true);
    try std.testing.expectEqual(ui_module.Role.main, row.style.border.?);
    framed.end();
}

test "a long label ends in dots before its value, which stays whole" {
    loadThemes();
    var ui: Ui = .begin(&canvas, context(&default_theme));
    const long = "a label far too long for the room of this row";
    const row = ui.listRow(.{ .label = long, .value = "12.5" }, false);
    const short = ui.listRow(.{ .label = "short", .value = "12.5" }, false);
    ui.add(.{ row, short });
    ui.end();
    const label = ui.element(row.first);
    const value = ui.element(row.last);
    try std.testing.expectEqual(font.mono.measure("12.5"), value.rect.w);
    try std.testing.expectEqual(row.rect.x + row.rect.w - row.style.padding.right, value.rect.x + value.rect.w);
    try std.testing.expect(label.style.ellipsis);
    // The label's text ends two gaps before the value.
    try std.testing.expectEqual(value.rect.x - 2 * row.style.gap, label.rect.x + label.rect.w - label.style.padding.right);
    // A label that fits starts where it always did, and its value ends the row all the same.
    try std.testing.expectEqual(label.rect.x, ui.element(short.first).rect.x);
    try std.testing.expectEqual(value.rect.x, ui.element(short.last).rect.x);
}

const PaneWithField = struct {
    field: *const TextField,
    question: ?ui_module.TabsState = null,

    fn mark(_: u8, target: *Canvas, rect: Rect, theme: *const themes.Theme) void {
        // A drawing that reaches past its box on both sides.
        target.fill(.{ .x = rect.x - 20, .y = rect.y, .w = rect.w + 40, .h = 4 }, theme.highlight);
    }

    pub fn view(self: *const PaneWithField, b: ui_module.screens.Builder) ui_module.screens.Screen {
        const pane = b.column(.{ b.paint(@as(u8, 0), mark).height(4), b.inputWith(self.field, ">", .{}).width(200) }).width(100).clip();
        return .{
            .title = "pane",
            .focus = self.field,
            .body = b.row(pane),
            .modal = if (self.question) |*choice| .{ .content = b.dialogBox("Discard?", &.{ "Keep", "Discard" }, choice) } else null,
        };
    }
};

test "a clipped pane cuts its field and drawings, but not the candidates of a word, which a dialog hides" {
    loadThemes();
    var field: TextField = .init(16);
    _ = field.handleKey(.{ .key = .{ .named = .space }, .down = true, .ctrl = true });
    for ("ni") |letter| _ = field.handleKey(.{ .key = .{ .character = letter }, .down = true });
    try std.testing.expect(field.isComposing());
    var pane: PaneWithField = .{ .field = &field };
    canvas.clear(default_theme.background);
    var ui: Ui = .begin(&canvas, context(&default_theme));
    ui_module.build(&ui, &pane);
    ui.end();
    const box = ui.element(ui.element(ui.body_index).first);
    const right = box.rect.x + box.rect.w;
    // Right of the pane, the field's own box isn't drawn, nor the drawing past its edge.
    const field_rect = ui.element(box.last).rect;
    try std.testing.expectEqual(default_theme.background, canvas.pixels[@intCast((field_rect.y + 2) * canvases.width + right + 4)]);
    const drawing = ui.element(box.first).rect;
    try std.testing.expectEqual(default_theme.background, canvas.pixels[@intCast((drawing.y + 1) * canvases.width + right + 4)]);
    try std.testing.expectEqual(default_theme.background, canvas.pixels[@intCast((drawing.y + 1) * canvases.width + drawing.x - 4)]);
    // The candidates of the word show below the field, past the pane's edge.
    var candidates: usize = 0;
    const below = field_rect.y + field_rect.h + 6;
    for (@intCast(right)..canvases.width) |x| {
        if (!std.meta.eql(canvas.pixels[@as(usize, @intCast(below)) * canvases.width + x], default_theme.background)) candidates += 1;
    }
    try std.testing.expect(candidates > 0);
    // With a dialog open, the dialog has the keys: no candidates, and nothing of the pane.
    pane.question = .{};
    canvas.clear(default_theme.background);
    var asked: Ui = .begin(&canvas, context(&default_theme));
    ui_module.build(&asked, &pane);
    asked.end();
    try std.testing.expectEqual(null, asked.focus);
    for (@intCast(right)..canvases.width) |x| {
        try std.testing.expectEqual(default_theme.background, canvas.pixels[@as(usize, @intCast(below)) * canvases.width + x]);
    }
}

test "a read-only field has no cursor, and a disabled answer is framed, not filled, in both themes" {
    loadThemes();
    for ([_]*const themes.Theme{ &default_theme, &orange_theme }) |theme| {
        var field: TextField = .init(8);
        field.setText("ab");
        canvas.clear(theme.background);
        var ui: Ui = .begin(&canvas, context(theme));
        const b = ui.builder();
        const shown = b.inputWith(&field, ">", .{ .read_only = true });
        ui.submit(.{ .body = shown });
        ui.end();
        // Where the cursor would be after "ab", the tile shows.
        const cursor_x = shown.rect.x + 8 + font.mono.measure(">") + font.mono.advance + font.mono.measure("ab") + 2;
        try std.testing.expectEqual(theme.tile, canvas.pixels[@intCast((shown.rect.y + 11) * canvases.width + cursor_x)]);
        try std.testing.expectEqual(theme.disabled, canvas.pixels[@intCast(shown.rect.y * canvases.width + shown.rect.x)]);

        var question: kit.Confirmation = .init(.{ .message = "Apply?", .confirm_label = "Apply", .cancel_label = "Review", .default_choice = .confirm, .order = .confirm_first, .confirm_disabled = true });
        canvas.clear(theme.background);
        var asked: Ui = .begin(&canvas, context(theme));
        const ab = asked.builder();
        asked.submit(.{ .body = ab.text("behind"), .modal = ab.dialog(&question) });
        asked.end();
        const box = asked.element(asked.overlays[0].index);
        const apply = asked.element(asked.element(box.last).first);
        try std.testing.expectEqual(theme.disabled, canvas.pixels[@intCast(apply.rect.y * canvases.width + apply.rect.x)]);
        try std.testing.expectEqual(theme.background, canvas.pixels[@intCast((apply.rect.y + 2) * canvases.width + apply.rect.x + 2)]);
    }
}

test "a test finds a row by its label, with its value, selection and place" {
    loadThemes();
    var ui: Ui = .begin(&canvas, context(&default_theme));
    const items = [_]ui_module.ListItem{ .{ .label = "Volume", .value = "60%" }, .{ .label = "Brightness" }, .{ .label = "Theme", .value = "orange" } };
    const state: ui_module.ListState = .{ .selected = 2, .rows = 2 };
    ui.add(ui.list(&state, &items, .{}));
    ui.end();
    var buffer: [4]Ui.RowView = undefined;
    const rows = ui.listedRows(&buffer);
    // The list shows the last two rows, with the selection on the last.
    try std.testing.expectEqual(2, rows.len);
    try std.testing.expectEqualStrings("Brightness", rows[0].label);
    try std.testing.expectEqual(null, rows[0].value);
    const theme_row = ui.findRow("Theme").?;
    try std.testing.expectEqualStrings("orange", theme_row.value.?);
    try std.testing.expect(theme_row.selected and !rows[0].selected);
    try std.testing.expectEqual(rows[0].rect.y + ui_module.row_height, theme_row.rect.y);
    try std.testing.expectEqual(null, ui.findRow("Volume"));
}

test "long labels and values stay inside their row, with or without an icon or a value" {
    loadThemes();
    const long = "a label far too long for the room of this row, longer than the screen";
    const items = [_]ui_module.ListItem{
        .{ .label = long },
        .{ .label = long, .icon = .gps },
        .{ .label = long, .value = "12.5" },
        .{ .label = "Path", .value = "/a/value/that/is/wider/than/the/whole/screen/of/the/device" },
    };
    for (items) |item| {
        canvas.clear(default_theme.background);
        var ui: Ui = .begin(&canvas, context(&default_theme));
        const row = ui.listRow(item, false);
        ui.add(row);
        ui.end();
        var parts = row.iterator();
        while (parts.next()) |part| try std.testing.expect(part.rect.x + part.rect.w <= row.rect.x + row.rect.w);
        // Nothing is drawn right of the row.
        for (@intCast(row.rect.x + row.rect.w)..canvases.width) |x| {
            try std.testing.expectEqual(default_theme.background, canvas.pixels[@intCast((row.rect.y + 13) * canvases.width + @as(i32, @intCast(x)))]);
        }
    }
}

test "a title too long for the bar ends in ~ before the device status" {
    loadThemes();
    canvas.clear(default_theme.background);
    var ui: Ui = .begin(&canvas, context(&default_theme));
    ui.title("Calc / Tools: a Title That Would Run Into the Clock");
    ui.end();
    expected.clear(default_theme.background);
    widgets.drawTitleBar(&expected, &default_theme, "Calc / Tools: a Title~", .{});
    try std.testing.expectEqualSlices(canvases.Color, expected.pixels[0 .. 19 * canvases.width], canvas.pixels[0 .. 19 * canvases.width]);
    // Nothing of the title is drawn in the gap before the signal strength.
    const end = 5 + font.mono.advance * @as(i32, ui_module.title_room);
    for (0..18) |y| for (@intCast(end)..212) |x| {
        try std.testing.expectEqual(default_theme.background, canvas.pixels[y * canvases.width + x]);
    };
}

const limits = @import("../limits.zig");
const HeldKeys = @import("../held_keys.zig").HeldKeys;

/// Builds a frame of so many plain elements under a title, and says which limits it reached.
fn frameOfElements(count: usize) std.EnumSet(limits.Limit) {
    _ = limits.take();
    var ui: Ui = .begin(&canvas, context(&default_theme));
    ui.title("Many");
    // The root is one element, so the frame holds count of them in all.
    for (0..count - 1) |_| ui.add(ui.box());
    ui.end();
    return limits.take();
}

test "a frame just below, at and above its element limit says so only above it, and recovers" {
    loadThemes();
    try std.testing.expect(!frameOfElements(ui_module.max_elements - 1).contains(.elements));
    try std.testing.expect(!frameOfElements(ui_module.max_elements).contains(.elements));
    try std.testing.expect(frameOfElements(ui_module.max_elements + 1).contains(.elements));
    // The next frame is whole again.
    try std.testing.expectEqual(0, frameOfElements(10).count());
}

test "frame text, hints, layers and text fields each say when they are full" {
    loadThemes();
    _ = limits.take();
    var ui: Ui = .begin(&canvas, context(&default_theme));
    const b = ui.builder();
    // 8 KiB of text in 64-byte lines; the last one doesn't fit.
    const line = "0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef";
    for (0..ui_module.max_bytes / line.len) |_| _ = b.text(line);
    try std.testing.expect(!ui.limits_reached.contains(.frame_text));
    _ = b.text(line);
    try std.testing.expect(ui.limits_reached.contains(.frame_text));
    for (0..ui_module.max_hints) |_| ui.hint("X", "Y");
    try std.testing.expect(!ui.limits_reached.contains(.hints));
    ui.hint("X", "One Too Many");
    try std.testing.expect(ui.limits_reached.contains(.hints));
    ui.end();
    try std.testing.expect(limits.take().contains(.frame_text));

    var fields: [9]TextField = @splat(.init(4));
    var layered: Ui = .begin(&canvas, context(&default_theme));
    const lb = layered.builder();
    const column = lb.column(.{});
    for (&fields) |*field| _ = column.child(lb.input(field, ">"));
    // Five notifications fill the layers a frame has but the dialog's.
    for (0..5) |_| layered.notification("hello");
    try std.testing.expect(!layered.limits_reached.contains(.layers));
    layered.notification("one too many");
    try std.testing.expect(layered.limits_reached.contains(.layers));
    layered.submit(.{ .body = column, .modal = .{ .content = lb.text("Delete?") } });
    // The dialog still has its place.
    try std.testing.expectEqual(6, layered.overlay_count);
    layered.end();
    const reached = limits.take();
    try std.testing.expect(reached.contains(.layers));
    try std.testing.expect(reached.contains(.fields));
}

test "a hint bar that has no room for all keeps the last hint, and says so" {
    loadThemes();
    _ = limits.take();
    var ui: Ui = .begin(&canvas, context(&default_theme));
    ui.hints(&.{
        .{ .key = "Ent", .action = "Open" },
        .{ .key = "Fn+F/X", .action = "History" },
        .{ .key = "Tab", .action = "Tools" },
        .{ .key = "Ctrl+U", .action = "Clear" },
        .{ .key = "Esc", .action = "Quit" },
    });
    ui.pages(3, 0);
    const shown = ui.fittingHints();
    try std.testing.expectEqualStrings("Esc", shown[shown.len - 1].key);
    try std.testing.expectEqualStrings("Ent", shown[0].key);
    // No badge reaches the page dots.
    var right: i32 = 4;
    for (shown) |each| right += widgets.hintWidth(each);
    try std.testing.expect(right - 10 <= canvases.width - 3 * 8 - 2);
    ui.end();
    try std.testing.expect(limits.take().contains(.hint_room));
    // Hints that fit are all shown, in order, and nothing is reported.
    var fits: Ui = .begin(&canvas, context(&default_theme));
    fits.hints(&.{ .{ .key = "Ent", .action = "Open" }, .{ .key = "Esc", .action = "Back" } });
    try std.testing.expectEqual(2, fits.fittingHints().len);
    fits.end();
    try std.testing.expectEqual(0, limits.take().count());
    // Tighter gaps make room for more.
    const four = [_]widgets.Hint{ .{ .key = "Spc", .action = "Pause" }, .{ .key = "Z/C", .action = "Skip" }, .{ .key = "Ent", .action = "Songs" }, .{ .key = "S", .action = "Source" } };
    for ([_]bool{ false, true }) |is_tight| {
        var bar: Ui = .begin(&canvas, context(&default_theme));
        bar.hints(&four);
        if (is_tight) bar.tightHints();
        const count: usize = if (is_tight) 4 else 3;
        try std.testing.expectEqual(count, bar.fittingHints().len);
        bar.end();
    }
    _ = limits.take();
}

test "HeldKeys says when more keys are down than it follows, and makes room" {
    _ = limits.take();
    var held: HeldKeys = .{};
    const letters = "abcdefghi";
    for (letters[0..HeldKeys.capacity]) |letter| _ = held.filter(.{ .key = .{ .character = letter }, .down = true });
    try std.testing.expect(!limits.take().contains(.held_keys));
    _ = held.filter(.{ .key = .{ .character = letters[HeldKeys.capacity] }, .down = true });
    try std.testing.expect(limits.take().contains(.held_keys));
    try std.testing.expect(held.isDown(.{ .character = letters[HeldKeys.capacity] }));
}

test "every child form works at the root and inside a row, in order, without the absent ones" {
    loadThemes();
    var ui: Ui = .begin(&canvas, context(&default_theme));
    const shown = true;
    const a = ui.text("a");
    const b = ui.text("b");
    const array = [_]*Element{ ui.text("c"), ui.text("d") };
    const maybe: ?*Element = if (shown) ui.text("e") else null;
    const nested = ui.row().child(.{ a, null, maybe, array, @as([]const *Element, &.{b}) });
    const one = ui.text("f");
    ui.add(nested);
    ui.add(&[_]*Element{one});
    ui.end();
    var order: [5]u8 = undefined;
    var children = nested.iterator();
    var count: usize = 0;
    while (children.next()) |each| : (count += 1) order[count] = each.content.text[0];
    try std.testing.expectEqualStrings("aecdb", order[0..count]);
    try std.testing.expectEqual(ui.root_index, one.parent);
    try std.testing.expectEqual(null, ui.problem);
}

test "a border's width and colour give the same lines in either order, and top and bottom add up" {
    loadThemes();
    var ui: Ui = .begin(&canvas, context(&default_theme));
    const width_first = ui.box().borderWidth(2).border(.main);
    const colour_first = ui.box().border(.main).borderWidth(2);
    const both_edges = ui.box().borderTop(.main).borderBottom(.main);
    ui.end();
    try std.testing.expectEqual(width_first.style.border_width, colour_first.style.border_width);
    try std.testing.expectEqual(2, colour_first.style.border_width.left);
    try std.testing.expectEqual(1, both_edges.style.border_width.top);
    try std.testing.expectEqual(1, both_edges.style.border_width.bottom);
    try std.testing.expectEqual(0, both_edges.style.border_width.left);
}

test "text has one overflow: the last of wrap and ellipsis wins, measured as it is painted" {
    loadThemes();
    var ui: Ui = .begin(&canvas, context(&default_theme));
    const long = "a line much too long to fit in the narrow box it is given here";
    const cut = ui.text(long).wrap().ellipsis();
    const wrapped = ui.text(long).ellipsis().wrap();
    ui.add(.{ ui.column().width(80).child(cut), ui.column().width(80).child(wrapped) });
    ui.end();
    try std.testing.expect(cut.style.ellipsis and !cut.style.wrap);
    try std.testing.expect(wrapped.style.wrap and !wrapped.style.ellipsis);
    try std.testing.expectEqual(font.mono.lineHeight(), cut.rect.h);
    try std.testing.expect(wrapped.rect.h > 3 * font.mono.lineHeight());
}

test "a text element puts its own text in the middle, apart from where its children go" {
    loadThemes();
    canvas.clear(default_theme.background);
    var ui: Ui = .begin(&canvas, context(&default_theme));
    const label = ui.text("mid").color(.highlight).textAlign(.center);
    ui.add(label);
    ui.end();
    // The element spans the content box, and its text sits at the middle of it.
    try expectRect(label, 4, 3, 312, font.mono.lineHeight());
    const middle = 4 + @divTrunc(312 - font.mono.measure("mid"), 2);
    var leftmost: i32 = canvases.width;
    for (0..@intCast(font.mono.lineHeight())) |dy| for (0..canvases.width) |x| {
        if (std.meta.eql(canvas.pixels[(3 + dy) * canvases.width + x], default_theme.highlight)) leftmost = @min(leftmost, @as(i32, @intCast(x)));
    };
    try std.testing.expect(leftmost >= middle and leftmost < middle + font.mono.advance);
}
