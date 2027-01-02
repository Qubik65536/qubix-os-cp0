//! Components: the kit's controls, made of elements in the theme's colours. Each returns an
//! element, so it can be placed and sized like any other. They only draw: the state they show
//! comes from the app, and ListState and TabsState handle the keys.

const std = @import("std");
const canvases = @import("../canvas.zig");
const icons = @import("../icon.zig");
const mono = @import("../font.zig").mono;
const themes = @import("../theme.zig");
const TextField = @import("../text_field.zig").TextField;
const widgets = @import("../widgets.zig");
const elements = @import("element.zig");
const keys = @import("keys.zig");
const layout = @import("layout.zig");
const Ui = @import("ui.zig").Ui;

const Canvas = canvases.Canvas;
const Rect = canvases.Rect;
const Theme = themes.Theme;
const Element = elements.Element;
const Role = elements.Role;

/// A row of a list: two line boxes high, as on Home and in Search.
pub const row_height = 26;
/// A compact control, such as a tab, a part of a segmented control or a dialog's button: as
/// high as the title bar.
pub const compact_height = 18;
/// Above and below the lines of a notification with more than one.
const banner_padding = 4;
/// A row of a short fixed list that must show every item, such as the eight Quick Controls: a
/// line box with a little room around it.
pub const dense_height = 16;
/// A text field, as drawTextField draws it.
pub const field_height = 23;
/// The gap between the parts of the standard screen, and between tiles and segments.
pub const screen_gap = 3;

/// One row of a list: a name, and optionally an icon before it and a value at its right end.
pub const ListItem = struct {
    label: []const u8,
    value: ?[]const u8 = null,
    icon: ?icons.Icon = null,
    /// An icon read at run time, such as that of an installed app. It takes the place of icon.
    bitmap: ?*const icons.Bitmap = null,
    /// The colour of the value, such as a status that wants attention. It keeps it on a filled
    /// selected row too.
    value_color: ?Role = null,
};

/// How a box shows that it is the selected one of several, as list rows and tabs do: filled in
/// a theme that fills, framed in one that frames. The text and icons follow; a part with a
/// colour of its own takes selectedRole.
pub fn selectable(ui: *Ui, box: *Element, selected: bool) *Element {
    const filled = selected and ui.theme.selected == .fill;
    _ = box.background(if (selected) .selected_tile else .tile).color(if (filled) .text_on_main else .name);
    if (selected and !filled) _ = box.border(.main);
    return box;
}

/// The selected item of a disabled control: a tile with corners in the disabled colour, so
/// its muted text stays readable, where a filled selection would hide it.
pub fn selectableMuted(ui: *Ui, box: *Element, selected: bool) *Element {
    if (!selected) return selectable(ui, box, false);
    return box.background(.tile).corners(.disabled);
}

/// The same for a tile, as Home draws them: short corners, in the highlight colour when the
/// tile is filled, and a frame of 2 pixels in a theme that frames.
pub fn selectableTile(ui: *Ui, box: *Element, selected: bool) *Element {
    const filled = selected and ui.theme.selected == .fill;
    _ = box.background(if (selected) .selected_tile else .tile).color(if (filled) .text_on_main else .name);
    if (selected and !filled) return box.border(.main).borderWidth(2);
    return box.corners(if (filled) .highlight else .main);
}

/// The role of a part that has a colour of its own, such as an icon or a quieter time, inside
/// a box that selectable marks: text on main where the selection is filled, so that it can be
/// read, and its own role elsewhere.
pub fn selectedRole(ui: *const Ui, selected: bool, role: Role) Role {
    return if (selected and ui.theme.selected == .fill) .text_on_main else role;
}

/// A row as lists draw it. The measures are those of drawListItem, which Home and Search
/// use, so a list built with the Ui looks the same as theirs. A label too long for the room
/// its value leaves ends in "...", and the value stays whole.
pub fn listRow(ui: *Ui, item: ListItem, selected: bool) *Element {
    const has_icon = item.icon != null or item.bitmap != null;
    const row = selectable(ui, ui.row().height(row_height).alignment(.center).gap(.px(10)), selected)
        .paddingLeft(if (has_icon) .medium else .px(9)).paddingRight(.medium);
    const icon_color = selectedRole(ui, selected, .icon);
    if (item.bitmap) |shown| {
        _ = row.child(ui.bitmap(shown).color(icon_color));
    } else if (item.icon) |shown| _ = row.child(ui.icon(shown).color(icon_color));
    row.part = if (selected) .selected_row else .row;
    // A long label ends in dots inside the row. Without a value it keeps its own width, so
    // that an app can add parts after it, as Recorder does.
    const label = ui.text(item.label).ellipsis();
    label.part = .row_label;
    _ = row.child(label);
    if (item.value) |value| {
        // The label takes the room the value leaves, and the value stays whole, two gaps after
        // it, unless it alone is wider than the row: then it ends in dots too.
        _ = label.grow().paddingRight(.px(row.style.gap));
        const shown = ui.text(value).ellipsis().color(item.value_color orelse selectedRole(ui, selected, .text));
        shown.part = .row_value;
        _ = row.child(shown);
    }
    return row;
}

fn itemAt(items: anytype, index: usize) ListItem {
    const Item = @TypeOf(items[0]);
    if (Item == ListItem) return items[index];
    return .{ .label = items[index] };
}

pub const ListOptions = struct {
    /// A thin bar in the margin right of the rows that shows which part of a longer list is
    /// in view.
    scroll_bar: bool = false,
    /// Rows as high as a compact control, for more rows in less room. Rows with icons need
    /// the full height.
    compact: bool = false,
    /// Rows of 16 pixels, for a short fixed list that must show every row, such as the eight
    /// Quick Controls. It wins over compact; rows with icons need the full height.
    dense: bool = false,
    /// Muted, with no row marked, as a disabled table.
    disabled: bool = false,
};

/// A list of which only the rows in view are given: those from state.first(total) on, as
/// many as show. It is for a list too long to pass whole, such as one in another language.
pub fn listWindow(ui: *Ui, state: *const keys.ListState, shown: anytype, total: usize, options: ListOptions) *Element {
    const column = ui.column().disabled(options.disabled);
    const first = state.first(total);
    const height: i32 = if (options.dense) dense_height else if (options.compact) compact_height else row_height;
    for (0..shown.len) |offset| _ = column.child(listRow(ui, itemAt(shown, offset), first + offset == state.selected and !options.disabled).height(height));
    if (options.scroll_bar and shown.len < total) {
        _ = column.child(scrollBar(ui, first, shown.len, total).at(.top_right, .px(-3), .none).fillHeight());
    }
    return column;
}

/// The rows in view of a list: names, or ListItems with values and icons. The state says
/// which is selected and how many rows show.
pub fn list(ui: *Ui, state: *const keys.ListState, items: anytype, options: ListOptions) *Element {
    const first = state.first(items.len);
    const shown = if (state.rows == 0) items.len else @min(first + state.rows, items.len) - first;
    return listWindow(ui, state, items[first..][0..shown], items.len, options);
}

/// A label and its value on one line. A value that doesn't fit ends in "...".
pub fn pair(ui: *Ui, label: []const u8, value: []const u8, options: struct { label_width: ?i32 = null, selected: bool = false }) *Element {
    const label_box = ui.text(label).color(if (options.selected) .highlight else .text);
    if (options.label_width) |fixed| _ = label_box.width(fixed);
    return ui.row().gap(.large).children(.{ label_box, ui.text(value).grow().ellipsis().color(.name) });
}

/// Labels and values in two columns, one pair to a line. The labels' column is as wide as the
/// longest label, so the values line up.
pub fn descriptionList(ui: *Ui, labels: []const []const u8, values: []const []const u8, options: struct { selected: ?usize = null }) *Element {
    var label_width: i32 = 0;
    for (labels) |label| label_width = @max(label_width, mono.measure(label));
    const column = ui.column().gap(.medium);
    for (labels, values, 0..) |label, value, index| {
        _ = column.child(pair(ui, label, value, .{ .label_width = label_width, .selected = options.selected == index }));
    }
    return column;
}

pub const TabStyle = enum {
    /// Tabs over a panel, as for documents: each as wide as its name.
    plain,
    /// Equal parts across the width, the chosen one filled, as for the states of a control.
    segmented,
};

/// Several options side by side, the chosen one marked. TabsState handles their keys. A count
/// for a tab, such as the updates that wait, shows as a badge after its name, and none at 0.
pub fn tabs(ui: *Ui, state: *const keys.TabsState, labels: []const []const u8, options: struct { style: TabStyle = .plain, counts: []const usize = &.{} }) *Element {
    const row = ui.row().disabled(state.disabled);
    for (labels, 0..) |label, index| {
        const chosen = index == state.selected;
        const part = ui.row().height(compact_height).alignment(.center).gap(.small).child(ui.text(label));
        if (index < options.counts.len and options.counts[index] > 0) _ = part.child(badge(ui, options.counts[index], .{ .disabled = state.disabled }));
        switch (options.style) {
            .plain => _ = row.gap(.small).child(if (state.disabled)
                selectableMuted(ui, part.paddingX(.medium), chosen)
            else
                selectable(ui, part.paddingX(.medium), chosen)),
            .segmented => {
                _ = row.gap(.px(screen_gap)).child(part.grow().justify(.center));
                _ = if (chosen and state.disabled)
                    part.background(.tile).corners(.disabled)
                else if (chosen)
                    part.background(.main).color(.text_on_main)
                else
                    part.corners(.main);
            },
        }
    }
    return row;
}

/// A button. The primary one is filled; a disabled one is muted and does nothing.
pub fn button(ui: *Ui, label: []const u8, options: struct { primary: bool = false, disabled: bool = false }) *Element {
    return ui.row().height(row_height).alignment(.center).paddingX(.large).disabled(options.disabled)
        .background(if (options.primary and !options.disabled) .main else .tile)
        .corners(.highlight)
        .color(if (options.primary) .text_on_main else .name)
        .child(ui.text(label));
}

/// Marks an item for inclusion. Mixed: only some of a group are on.
pub fn checkbox(ui: *Ui, label: []const u8, options: struct { checked: bool = false, mixed: bool = false, disabled: bool = false }) *Element {
    const mark: ?*Element = if (options.mixed)
        ui.box().size(8, 2).at(.top_left, .small, .px(7)).background(.highlight)
    else if (options.checked)
        ui.box().size(8, 8).at(.top_left, .small, .small).background(if (options.disabled) .muted else .highlight)
    else
        null;
    return ui.row().gap(.medium).alignment(.center).disabled(options.disabled).children(.{
        ui.box().size(16, 16).border(.main).borderWidth(2).child(mark),
        ui.text(label).color(.name),
    });
}

/// One of several choices.
pub fn radio(ui: *Ui, label: []const u8, options: struct { chosen: bool = false, disabled: bool = false }) *Element {
    const dot: ?*Element = if (options.chosen) ui.box().size(6, 6).at(.top_left, .small, .small).background(if (options.disabled) .muted else .highlight) else null;
    return ui.row().gap(.medium).alignment(.center).disabled(options.disabled).children(.{
        ui.box().size(14, 14).border(.main).child(dot),
        ui.text(label).color(.name),
    });
}

/// A setting that applies at once. The word after it repeats the position, even disabled.
pub fn toggleSwitch(ui: *Ui, on: bool, options: struct { label: []const u8 = "", disabled: bool = false }) *Element {
    return ui.row().gap(.medium).alignment(.center).children(.{
        if (options.label.len > 0) ui.text(options.label).color(.name).disabled(options.disabled) else null,
        ui.box().size(36, 16).border(.main).disabled(options.disabled)
            .background(if (on and !options.disabled) .main else .tile)
            .child(ui.box().size(12, 12).at(if (on) .top_right else .top_left, .tiny, .tiny).background(if (options.disabled) .muted else .highlight)),
        ui.text(if (on) "On" else "Off").color(.text),
    });
}

const SliderData = struct { percent: u8, disabled: bool };

fn drawSlider(data: SliderData, canvas: *Canvas, rect: Rect, theme: *const Theme) void {
    const track = rect.w - 8;
    const filled = @divTrunc(track * data.percent, 100);
    canvas.fill(.{ .x = rect.x + 4, .y = rect.y + 6, .w = track, .h = 4 }, theme.tile);
    canvas.fill(.{ .x = rect.x + 4, .y = rect.y + 6, .w = filled, .h = 4 }, if (data.disabled) theme.disabled else theme.main);
    canvas.fill(.{ .x = rect.x + filled, .y = rect.y, .w = 8, .h = 16 }, if (data.disabled) theme.disabled else theme.highlight);
}

/// A value from 0 to 100 on a track, with a thumb that reaches 4 pixels past each end. It is
/// as wide as its parent lets it be.
pub fn slider(ui: *Ui, percent: u8, options: struct { disabled: bool = false }) *Element {
    return ui.paint(SliderData{ .percent = @min(percent, 100), .disabled = options.disabled }, drawSlider).height(16).fillWidth();
}

/// How much of a known amount of work is done, with an optional caption under the bar.
pub fn progress(ui: *Ui, percent: u8, options: struct { caption: []const u8 = "", muted: bool = false }) *Element {
    return ui.column().gap(.medium).children(.{
        ui.box().height(12).border(.main).padding(.tiny)
            .child(ui.box().widthPercent(percent).fillHeight().background(if (options.muted) .muted else .highlight)),
        if (options.caption.len > 0) ui.text(options.caption).color(.text) else null,
    });
}

/// A count that waits, such as unread messages: 99+ above 99, a dot when compact, nothing at 0.
pub fn badge(ui: *Ui, count: usize, options: struct { dot: bool = false, disabled: bool = false }) *Element {
    const fill: Role = if (options.disabled) .muted else .highlight;
    if (count == 0) return ui.box();
    if (options.dot) return ui.box().size(8, 8).background(fill);
    const label = if (count > 99) "99+" else ui.print("{d}", .{count});
    return ui.row().paddingX(.small).paddingY(.px(1)).background(fill).color(.background).child(ui.text(label));
}

/// A key as the hint bar shows it.
pub fn keyBadge(ui: *Ui, key: []const u8) *Element {
    return ui.row().paddingX(.small).paddingBottom(.px(1)).background(.main).color(.text_on_main).child(ui.text(key));
}

/// What a list says when nothing is in it, and how to get out of it.
pub fn emptyState(ui: *Ui, message: []const u8, options: struct { detail: []const u8 = "" }) *Element {
    return ui.column().padding(.medium).gap(.medium).children(.{
        ui.text(message).color(.text),
        if (options.detail.len > 0) ui.text(options.detail).wrap().color(.name) else null,
    });
}

const SpinnerData = struct { angle: f32, running: bool };

fn drawSpinner(data: SpinnerData, canvas: *Canvas, rect: Rect, theme: *const Theme) void {
    const centre_x: f32 = @floatFromInt(rect.x + @divTrunc(rect.w, 2));
    const centre_y: f32 = @floatFromInt(rect.y + @divTrunc(rect.h, 2));
    for (0..8) |index| {
        const turn = data.angle + @as(f32, @floatFromInt(index)) * std.math.tau / 8;
        const x = centre_x + 18 * @cos(turn);
        const y = centre_y + 18 * @sin(turn);
        const lit = data.running and index == 0;
        canvas.fillPolygon(&.{ .{ x - 3, y }, .{ x, y - 3 }, .{ x + 3, y }, .{ x, y + 3 } }, if (lit) theme.highlight else if (data.running) theme.main else theme.wallpaper);
    }
}

/// Eight diamonds in a ring; the lit one turns while work of unknown length runs.
pub fn spinner(ui: *Ui, angle: f32, running: bool) *Element {
    return ui.paint(SpinnerData{ .angle = angle, .running = running }, drawSpinner).size(42, 42);
}

/// A text field with English and Pinyin input. It has the keys, so its hints replace the
/// app's while a word is spelled, and its candidates show over what is below it.
pub fn input(ui: *Ui, field: *const TextField, prompt: []const u8) *Element {
    ui.focus = field;
    return ui.new(.{ .input = .{ .field = field, .prompt = prompt } }).fillWidth();
}

/// Which rows of how many are in view, for a scroll bar.
pub const ScrollData = struct { first: usize, visible: usize, total: usize };

/// The thumb of a scroll bar: as long as the part in view, but at least a pixel, at the top for
/// the first rows and at the bottom for the last.
fn thumbOf(data: ScrollData, height: i32) struct { top: i32, length: i32 } {
    // Wide enough for every count times a height. What comes out is never more than the height.
    const room: u128 = @intCast(@max(0, height));
    // Of a very long list it stays large enough to see.
    const length = @min(room, @max(6, room * data.visible / data.total));
    const hidden = data.total - data.visible;
    return .{ .top = @intCast((room - length) * @min(data.first, hidden) / hidden), .length = @intCast(length) };
}

/// The scroll bar on a canvas, for a screen that draws itself. Nothing when every row is in view.
pub fn drawScrollBar(data: ScrollData, canvas: *Canvas, rect: Rect, theme: *const Theme) void {
    if (data.total <= data.visible) return;
    const thumb = thumbOf(data, rect.h);
    canvas.fill(.{ .x = rect.x, .y = rect.y + thumb.top, .w = rect.w, .h = thumb.length }, theme.main);
}

/// Which part of a long list is in view. Nothing when all of it is.
pub fn scrollBar(ui: *Ui, first: usize, visible: usize, total: usize) *Element {
    return ui.paint(ScrollData{ .first = first, .visible = visible, .total = total }, drawScrollBar).width(2);
}

test "the thumb of a long list shows at the top, in the middle and at the bottom" {
    // 4 rows of 1000 on a track of 104 pixels.
    const top = thumbOf(.{ .first = 0, .visible = 4, .total = 1000 }, 104);
    try std.testing.expectEqual(0, top.top);
    try std.testing.expectEqual(6, top.length);
    const middle = thumbOf(.{ .first = 498, .visible = 4, .total = 1000 }, 104);
    try std.testing.expect(middle.top > 40 and middle.top < 63);
    const bottom = thumbOf(.{ .first = 996, .visible = 4, .total = 1000 }, 104);
    try std.testing.expectEqual(103, bottom.top + bottom.length - 1);
    // A short list scrolled to its end ends at the bottom too.
    const short = thumbOf(.{ .first = 2, .visible = 4, .total = 6 }, 104);
    try std.testing.expectEqual(104, short.top + short.length);
}

test "the thumb of a list of millions of rows is where that of a shorter list is" {
    const most = std.math.maxInt(usize);
    for ([_]ScrollData{
        .{ .first = 24_000_000, .visible = 6, .total = 25_000_000 },
        .{ .first = most / 25 * 24, .visible = 6, .total = most },
    }) |data| {
        const thumb = thumbOf(data, 104);
        try std.testing.expectEqual(6, thumb.length);
        try std.testing.expectEqual(94, thumb.top);
    }
    // Half of it is in view, and the other half after it.
    const half = thumbOf(.{ .first = most / 2 + 1, .visible = most / 2 + 1, .total = most }, 104);
    try std.testing.expectEqual(104, half.top + half.length);
    try std.testing.expectEqual(52, half.length);
    // A track with no room for a thumb.
    try std.testing.expectEqual(0, thumbOf(.{ .first = 1, .visible = 4, .total = 9 }, 0).length);
}

const TileData = struct { icon: icons.Icon, name: []const u8, selected: bool };

fn drawTile(data: TileData, canvas: *Canvas, rect: Rect, theme: *const Theme) void {
    widgets.drawTile(canvas, theme, rect, data.icon, data.name, data.selected);
}

/// A tile of Home: an icon and a name.
pub fn tile(ui: *Ui, icon: icons.Icon, name: []const u8, selected: bool) *Element {
    return ui.paint(TileData{ .icon = icon, .name = name, .selected = selected }, drawTile).size(102, 62);
}

/// The box of a dialog: the question, and a button for each answer, the focused one filled.
pub fn dialogBox(ui: *Ui, message: []const u8, answers: []const []const u8, focus: *const keys.TabsState) *Element {
    return dialogBoxWith(ui, message, answers, focus, null);
}

/// The same, with one answer that can't be given: its label in the disabled colour, and a
/// frame instead of a fill where it has the focus.
pub fn dialogBoxWith(ui: *Ui, message: []const u8, answers: []const []const u8, focus: *const keys.TabsState, disabled_answer: ?usize) *Element {
    const buttons = ui.row().gap(.small).justify(.end).disabled(focus.disabled);
    for (answers, 0..) |answer, index| {
        const focused = index == focus.selected;
        const button_box = ui.row().height(compact_height).alignment(.center).paddingX(.medium).child(ui.text(answer));
        if (disabled_answer == index) {
            _ = button_box.background(.background).disabled(true);
            if (focused) _ = button_box.border(.muted);
        } else _ = button_box.background(if (focused) .main else .background).color(if (focused) .text_on_main else .text);
        _ = buttons.child(button_box);
    }
    return ui.column().padding(.large).gap(.large).background(.tile).border(.main).children(.{
        ui.text(message).wrap().color(.name),
        buttons,
    });
}

/// The box of a notification. A message that fits has one line. A longer one wraps, and where the lines would reach past the screen it
/// takes the small font, so that it can always be read whole. `room` is the width and the height between the bars.
pub fn banner(ui: *Ui, message: []const u8, room: [2]i32) *Element {
    const padding = 8;
    const width = room[0] - 2 * padding;
    if (mono.measure(message) <= width) {
        return ui.row().height(compact_height).alignment(.center).paddingX(.px(padding)).background(.tile).border(.highlight).color(.name).child(ui.text(message));
    }
    const lines: i32 = @intCast(layout.lineCount(message, layout.columnsIn(mono, width)));
    const is_tall = lines * mono.lineHeight() + 2 * banner_padding > room[1];
    return ui.column().paddingX(.px(padding)).paddingY(.px(banner_padding)).background(.tile).border(.highlight).color(.name)
        .child(ui.text(message).wrap().font(if (is_tall) .small else .mono));
}
