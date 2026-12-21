//! Table: rows of cells in columns that line up, with the column titles above them.

const std = @import("std");
const canvases = @import("../canvas.zig");
const mono = @import("../font.zig").mono;
const components = @import("components.zig");
const elements = @import("element.zig");
const Ui = @import("ui.zig").Ui;

const Element = elements.Element;
const Role = elements.Role;

/// A column: its title, where its cells sit, and their colour.
pub const Column = struct {
    /// The header shows when any column has a title.
    title: []const u8 = "",
    /// Numbers line up at the end, words at the start.
    alignment: elements.Justify = .start,
    /// The colour of the cells. Null takes the row's. A filled selected row has its own.
    color: ?Role = null,
};

pub const TableOptions = struct {
    /// The row marked as selected, as in a list.
    selected: ?usize = null,
    /// The width the table has, such as a pane of a split view. Columns that don't fit beside
    /// the first are left out from the end, so put them in order of importance.
    width: i32 = canvases.width - 2 * elements.Space.small.pixels(),
    /// Rows as high as a compact control, for more rows in less room.
    compact: bool = false,
    disabled: bool = false,
};

fn hasTitles(columns: []const Column) bool {
    for (columns) |column| if (column.title.len > 0) return true;
    return false;
}

/// A line of the table, with the padding and gaps of every line, so the columns line up.
fn line(ui: *Ui) *Element {
    return ui.row().alignment(.center).paddingX(.medium).gap(.large);
}

/// The most columns a table has.
pub const max_columns = 16;

/// The width of each column but the first: that of its widest cell or title.
fn widthsOf(columns: []const Column, rows: []const []const []const u8) [max_columns]i32 {
    var widths: [max_columns]i32 = @splat(0);
    const count = @min(columns.len, max_columns);
    for (columns[0..count], widths[0..count], 0..) |column, *width, index| {
        width.* = mono.measure(column.title);
        for (rows) |cells| if (index < cells.len) {
            width.* = @max(width.*, mono.measure(cells[index]));
        };
    }
    return widths;
}

/// The least room the first column keeps, so that a name stays readable: six cells.
const first_column_room = 6 * mono.advance;

/// How many columns fit in a width: the first always, and the others from the start while
/// the first keeps its least room.
fn fittingColumns(count: usize, widths: *const [max_columns]i32, width: i32) usize {
    const padding = 2 * elements.Space.medium.pixels();
    const gap = elements.Space.large.pixels();
    var used = padding + first_column_room;
    for (1..count) |index| {
        used += gap + widths[index];
        if (used > width) return index;
    }
    return count;
}

fn textAlignOf(justify: elements.Justify) elements.TextAlign {
    return switch (justify) {
        .start, .between => .start,
        .center => .center,
        .end => .end,
    };
}

/// A cell: the first takes the room the others leave and ends a long text in "...", the
/// others are as wide as they need. Its text sits at the column's side.
fn cell(ui: *Ui, column: Column, index: usize, widths: *const [max_columns]i32, text: *Element) *Element {
    if (index == 0) return ui.row().grow().clip().child(text.grow().ellipsis().textAlign(textAlignOf(column.alignment)));
    return ui.row().justify(column.alignment).width(widths[index]).child(text);
}

/// Rows of text in columns that line up, with the titles of the columns above them when there
/// are any. Each row gives its cells in the order of the columns. The first column, such as a
/// name, takes the room that the others leave.
pub fn table(ui: *Ui, all_columns: []const Column, rows: []const []const []const u8, options: TableOptions) *Element {
    const most = all_columns[0..@min(all_columns.len, max_columns)];
    const widths = widthsOf(most, rows);
    const columns = most[0..fittingColumns(most.len, &widths, options.width)];
    const result = ui.column().disabled(options.disabled);
    if (hasTitles(columns)) {
        const header = line(ui).paddingBottom(.tiny).color(.text);
        for (columns, 0..) |column, index| _ = header.child(cell(ui, column, index, &widths, ui.text(column.title)));
        _ = result.child(header);
    }
    const height: i32 = if (options.compact) components.compact_height else components.row_height;
    for (rows, 0..) |cells, index| {
        const selected = options.selected == index;
        // A filled row has its own text colour, so the columns' colours give way to it.
        const filled = selected and ui.theme.selected == .fill;
        const row = components.selectable(ui, line(ui).height(height), selected);
        for (columns, 0..) |column, at| {
            const text = ui.text(if (at < cells.len) cells[at] else "");
            if (column.color) |role| if (!filled) {
                _ = text.color(role);
            };
            _ = row.child(cell(ui, column, at, &widths, text));
        }
        _ = result.child(row);
    }
    return result;
}

// Too large for the stack.
var test_canvas: @import("../canvas.zig").Canvas = .{};

test "a table lines up its columns, marks the selected row and mutes when disabled" {
    const themes = @import("../theme.zig");
    for ([_]themes.BuiltIn{ .default, .orange }) |name| {
        const theme = name.load();
        var ui: Ui = .begin(&test_canvas, .{ .theme = &theme, .status = .{} });
        test_canvas.clear(theme.background);
        const columns = [_]Column{ .{ .title = "Track" }, .{ .title = "Peak", .alignment = .end, .color = .highlight } };
        const rows = [_][]const []const u8{ &.{ "Bass", "-8" }, &.{ "Drum", "-12" } };
        const shown = table(&ui, &columns, &rows, .{ .selected = 1, .compact = true });
        ui.add(shown);
        ui.end();
        // The header is a line box and a tiny gap; the rows are compact.
        const header = ui.element(shown.first);
        try std.testing.expectEqual(15, header.rect.h);
        const first = ui.element(header.next);
        const second = ui.element(first.next);
        try std.testing.expectEqual(components.compact_height, first.rect.h);
        try std.testing.expectEqual(first.rect.y + first.rect.h, second.rect.y);
        // Numbers end at the same place in every row, words start at the same place.
        const peak = ui.element(ui.element(first.last).first);
        const other_peak = ui.element(ui.element(second.last).first);
        try std.testing.expectEqual(peak.rect.x + peak.rect.w, other_peak.rect.x + other_peak.rect.w);
        try std.testing.expectEqual(ui.element(first.first).rect.x, ui.element(second.first).rect.x);
        // The selected row is filled or framed, as a list row is.
        const filled = theme.selected == .fill;
        try std.testing.expectEqual(if (filled) theme.selected_tile else theme.main, test_canvas.pixels[@intCast(second.rect.y * 320 + second.rect.x)]);
        try std.testing.expectEqual(theme.tile, test_canvas.pixels[@intCast(first.rect.y * 320 + first.rect.x)]);
        // A column's colour gives way to the text of a filled row.
        try std.testing.expectEqual(if (filled) null else elements.Role.highlight, ui.element(ui.element(second.last).first).style.color);
    }
    const theme = @import("../theme.zig").BuiltIn.default.load();
    var ui: Ui = .begin(&test_canvas, .{ .theme = &theme, .status = .{} });
    const muted = table(&ui, &.{.{}}, &.{&.{"a"}}, .{ .disabled = true });
    ui.add(muted);
    ui.end();
    try std.testing.expect(ui.element(ui.element(ui.element(muted.first).first).first).resolved.muted);
    // Without titles there is no header, and rows have the height of list rows.
    try std.testing.expectEqual(components.row_height, ui.element(muted.first).rect.h);
}

test "a narrow table keeps its first column readable and leaves out the last columns" {
    const theme = @import("../theme.zig").BuiltIn.default.load();
    const columns = [_]Column{ .{ .title = "Name" }, .{ .title = "Size", .alignment = .end }, .{ .title = "Modified", .alignment = .end } };
    const rows = [_][]const []const u8{
        &.{ "a-very-long-file-name.txt", "1048576", "2026-12-21 14:07" },
        &.{ "b", "12", "2026-12-20 09:41" },
    };
    for ([_]i32{ 312, 160, 100, 40 }) |width| {
        var ui: Ui = .begin(&test_canvas, .{ .theme = &theme, .status = .{} });
        test_canvas.clear(theme.background);
        const shown = table(&ui, &columns, &rows, .{ .width = width });
        ui.add(ui.row().child(ui.box().width(width).child(shown)));
        ui.end();
        const header = ui.element(shown.first);
        var count: usize = 0;
        var cells = header.iterator();
        while (cells.next()) |each| : (count += 1) {
            // No cell reaches past the table.
            try std.testing.expect(each.rect.x + each.rect.w <= shown.rect.x + shown.rect.w);
        }
        try std.testing.expectEqual(@as(usize, switch (width) {
            312 => 3,
            160 => 2,
            else => 1,
        }), count);
        // The name keeps at least six cells, or the whole width of a very narrow table.
        try std.testing.expect(ui.element(header.first).rect.w >= @min(first_column_room, width - 16));
    }
    // A table without rows still has its header.
    var ui: Ui = .begin(&test_canvas, .{ .theme = &theme, .status = .{} });
    const empty = table(&ui, &columns, &.{}, .{});
    ui.add(empty);
    ui.end();
    try std.testing.expectEqual(empty.first, empty.last);
}
