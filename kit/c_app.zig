//! The main program of an app written in C++, Rust or OCaml. The kit runs the app and calls
//! the five qubix_app_ functions; the app draws with the exported functions below and keeps
//! its text fields here. It may also build its screens with the Ui, through the qubix_ui_
//! and qubix_element_ functions. include/qubix.h declares both sides.

const std = @import("std");
const kit = @import("kit");

const Color = extern struct { r: u8, g: u8, b: u8 };
const Rect = extern struct { x: i32, y: i32, w: i32, h: i32 };
const Theme = extern struct {
    main: Color,
    text_on_main: Color,
    highlight: Color,
    background: Color,
    tile: Color,
    selected_tile: Color,
    icon: Color,
    name: Color,
    text: Color,
    wallpaper: Color,
    selected_fill: bool,
};
const Status = extern struct {
    battery: u8,
    charging: bool,
    wifi: u8,
    hour: u8,
    minute: u8,
    year: u16,
    month: u8,
    day: u8,
    uptime: u32,
    cap: u8,
};
const Context = extern struct { theme: *const Theme, status: Status };
const Key = extern struct { named: u32, character: u8, down: bool, ctrl: bool, alt: bool };
const Hint = extern struct { key: [*]const u8, key_length: usize, action: [*]const u8, action_length: usize };
const Date = extern struct { year: u16, month: u8, day: u8 };

extern fn qubix_app_start() void;
extern fn qubix_app_handle_key(key: Key) bool;
extern fn qubix_app_render(canvas: *kit.Canvas, context: *const Context) void;
extern fn qubix_app_tick_interval() i32;
extern fn qubix_app_tick(elapsed_ms: u32) void;

/// The context of the frame being drawn, for the widgets.
var frame: kit.Context = undefined;
/// The app's view, when it builds its screens with the Ui instead of rendering them.
var view: ?*const fn () callconv(.c) void = null;
/// The Ui of the frame being built, between qubix_ui_begin and qubix_ui_end.
var screen: ?kit.Ui = null;

fn color(value: Color) kit.Color {
    return .{ .r = value.r, .g = value.g, .b = value.b };
}

fn exported(value: kit.Color) Color {
    return .{ .r = value.r, .g = value.g, .b = value.b };
}

fn rect(value: Rect) kit.Rect {
    return .{ .x = value.x, .y = value.y, .w = value.w, .h = value.h };
}

fn themeOf(theme: *const kit.Theme) Theme {
    var result: Theme = undefined;
    inline for (comptime std.meta.fieldNames(Theme)) |field| {
        if (comptime std.mem.eql(u8, field, "selected_fill")) {
            result.selected_fill = theme.selected == .fill;
        } else @field(result, field) = exported(@field(theme, field));
    }
    return result;
}

fn statusOf(status: kit.widgets.DeviceStatus) Status {
    return .{
        .battery = status.battery,
        .charging = status.charging,
        .wifi = status.wifi,
        .hour = status.clock[0],
        .minute = status.clock[1],
        .year = status.date.year,
        .month = status.date.month,
        .day = status.date.day,
        .uptime = status.uptime,
        .cap = @backingInt(status.cap),
    };
}

fn fromStatus(status: Status) kit.widgets.DeviceStatus {
    var result = frame.status;
    result.battery = status.battery;
    result.charging = status.charging;
    result.wifi = @intCast(@min(status.wifi, 4));
    result.clock = .{ status.hour, status.minute };
    return result;
}

/// A key from an app, as the kit has it. An unknown name is no key.
fn eventOf(key: Key) ?kit.KeyEvent {
    const all = comptime std.enums.values(kit.NamedKey);
    var event: kit.KeyEvent = .{ .key = .{ .character = key.character }, .down = key.down, .ctrl = key.ctrl, .alt = key.alt };
    if (key.named > 0) {
        if (key.named > all.len) return null;
        event.key = .{ .named = all[key.named - 1] };
    }
    return event;
}

fn keyOf(event: kit.KeyEvent) Key {
    return switch (event.key) {
        .character => |character| .{ .named = 0, .character = character, .down = event.down, .ctrl = event.ctrl, .alt = event.alt },
        .named => |named| .{ .named = @as(u32, @backingInt(named)) + 1, .character = 0, .down = event.down, .ctrl = event.ctrl, .alt = event.alt },
    };
}

fn font(index: u32) @TypeOf(kit.mono) {
    return switch (index) {
        0 => kit.small,
        2 => kit.clock,
        else => kit.mono,
    };
}

fn iconOf(index: i32) ?kit.Icon {
    const all = comptime std.enums.values(kit.Icon);
    if (index < 0 or index >= all.len) return null;
    return all[@intCast(index)];
}

export fn qubix_fill(canvas: *kit.Canvas, area: Rect, value: Color) void {
    canvas.fill(rect(area), color(value));
}

export fn qubix_stroke(canvas: *kit.Canvas, area: Rect, thickness: i32, value: Color) void {
    canvas.stroke(rect(area), thickness, color(value));
}

export fn qubix_stroke_corners(canvas: *kit.Canvas, area: Rect, length: i32, value: Color) void {
    canvas.strokeCorners(rect(area), length, color(value));
}

export fn qubix_fill_polygon(canvas: *kit.Canvas, xy: [*]const f32, corners: usize, value: Color) void {
    var points: [16][2]f32 = undefined;
    const count = @min(corners, points.len);
    for (points[0..count], 0..) |*point, index| point.* = .{ xy[index * 2], xy[index * 2 + 1] };
    canvas.fillPolygon(points[0..count], color(value));
}

export fn qubix_image(canvas: *kit.Canvas, area: Rect, rgb: [*]const u8) void {
    if (area.w <= 0 or area.h <= 0) return;
    canvas.image(rect(area), rgb[0..@intCast(area.w * area.h * 3)]);
}

export fn qubix_canvas_scale(canvas: *const kit.Canvas) u32 {
    return @intCast(canvas.scale);
}

export fn qubix_frame_size(canvas: *const kit.Canvas) usize {
    return canvas.frameSize();
}

export fn qubix_clear(canvas: *kit.Canvas, value: Color) void {
    canvas.clear(color(value));
}

export fn qubix_blend_pixel(canvas: *kit.Canvas, x: i32, y: i32, value: Color, alpha: u8) void {
    canvas.blendPixel(x, y, color(value), alpha);
}

export fn qubix_theme_count() u32 {
    return std.enums.values(kit.BuiltInTheme).len;
}

export fn qubix_theme_name(index: u32, length: *usize) [*]const u8 {
    const all = comptime std.enums.values(kit.BuiltInTheme);
    const name = if (index < all.len) @tagName(all[index]) else "";
    length.* = name.len;
    return name.ptr;
}

export fn qubix_theme_builtin(index: u32, theme: *Theme) bool {
    const all = comptime std.enums.values(kit.BuiltInTheme);
    if (index >= all.len) return false;
    const loaded = all[index].load();
    theme.* = themeOf(&loaded);
    return true;
}

export fn qubix_theme_parse(source: [*]const u8, length: usize, theme: *Theme, @"error": *[*]const u8, error_length: *usize) bool {
    const parsed = kit.Theme.parse(source[0..length]) catch |err| {
        const name = @errorName(err);
        @"error".* = name.ptr;
        error_length.* = name.len;
        return false;
    };
    theme.* = themeOf(&parsed);
    return true;
}

export fn qubix_date_from_days(days: u32) Date {
    const date = kit.Date.fromDays(days);
    return .{ .year = date.year, .month = date.month, .day = date.day };
}

fn dateOf(date: Date) kit.Date {
    return .{ .year = date.year, .month = std.math.clamp(date.month, 1, 12), .day = date.day };
}

export fn qubix_date_weekday(date: Date, length: *usize) [*]const u8 {
    const name = dateOf(date).weekday();
    length.* = name.len;
    return name.ptr;
}

export fn qubix_date_print(date: Date, buffer: *[12]u8) usize {
    return dateOf(date).print(buffer).len;
}

export fn qubix_text(canvas: *kit.Canvas, which: u32, x: i32, y: i32, text: [*]const u8, length: usize, value: Color) void {
    font(which).draw(canvas, x, y, text[0..length], color(value));
}

export fn qubix_text_width(which: u32, length: usize) i32 {
    return font(which).advance * @as(i32, @intCast(length));
}

export fn qubix_text_height(which: u32) i32 {
    return font(which).cap_height;
}

export fn qubix_icon(canvas: *kit.Canvas, index: i32, x: i32, y: i32, value: Color) void {
    if (iconOf(index)) |icon| icon.draw(canvas, x, y, color(value));
}

export fn qubix_icon_count() u32 {
    return std.enums.values(kit.Icon).len;
}

export fn qubix_icon_name(index: i32, length: *usize) [*]const u8 {
    const name = if (iconOf(index)) |icon| @tagName(icon) else "";
    length.* = name.len;
    return name.ptr;
}

export fn qubix_background(canvas: *kit.Canvas) void {
    canvas.clear(frame.theme.background);
    kit.wallpaper.drawDots(canvas, frame.theme);
}

export fn qubix_dots(canvas: *kit.Canvas) void {
    kit.wallpaper.drawDots(canvas, frame.theme);
}

export fn qubix_wallpaper(canvas: *kit.Canvas, area: Rect) void {
    kit.wallpaper.draw(canvas, frame.theme, rect(area));
}

export fn qubix_title_bar(canvas: *kit.Canvas, title: [*]const u8, length: usize) void {
    kit.widgets.drawTitleBar(canvas, frame.theme, title[0..length], frame.status);
}

export fn qubix_title_bar_status(canvas: *kit.Canvas, title: [*]const u8, length: usize, status: *const Status) void {
    kit.widgets.drawTitleBar(canvas, frame.theme, title[0..length], fromStatus(status.*));
}

export fn qubix_hint_bar(canvas: *kit.Canvas, hints: [*]const Hint, count: usize, pages: u32, page: u32) void {
    var converted: [8]kit.widgets.Hint = undefined;
    const used = @min(count, converted.len);
    for (converted[0..used], hints[0..used]) |*into, hint| into.* = .{ .key = hint.key[0..hint.key_length], .action = hint.action[0..hint.action_length] };
    const indicator: ?kit.widgets.PageIndicator = if (pages > 0) .{ .count = pages, .current = page } else null;
    kit.widgets.drawHintBar(canvas, frame.theme, converted[0..used], indicator);
}

export fn qubix_tile(canvas: *kit.Canvas, area: Rect, icon: i32, name: [*]const u8, length: usize, selected: bool) void {
    kit.widgets.drawTile(canvas, frame.theme, rect(area), iconOf(icon) orelse .widgets, name[0..length], selected);
}

export fn qubix_list_item(canvas: *kit.Canvas, area: Rect, icon: i32, name: [*]const u8, length: usize, selected: bool) void {
    kit.widgets.drawListItem(canvas, frame.theme, rect(area), iconOf(icon), name[0..length], selected);
}

export fn qubix_text_field(canvas: *kit.Canvas, area: Rect, prompt: [*]const u8, prompt_length: usize, text: [*]const u8, length: usize) void {
    kit.widgets.drawTextField(canvas, frame.theme, rect(area), prompt[0..prompt_length], text[0..length]);
}

export fn qubix_text_measure(which: u32, text: [*]const u8, length: usize) i32 {
    return font(which).measure(text[0..length]);
}

/// Text fields of the app, by number. A field is too large to pass by value, and an app needs
/// only a few.
const max_fields = 8;
var fields: [max_fields]?kit.TextField = @splat(null);

fn fieldAt(id: i32) ?*kit.TextField {
    if (id < 0 or id >= max_fields) return null;
    if (fields[@intCast(id)]) |*field| return field;
    return null;
}

export fn qubix_field_open(limit: usize, wrap: bool) i32 {
    for (&fields, 0..) |*slot, id| if (slot.* == null) {
        slot.* = .init(limit);
        slot.*.?.wrap = wrap;
        return @intCast(id);
    };
    return -1;
}

export fn qubix_field_close(id: i32) void {
    if (fieldAt(id) != null) fields[@intCast(id)] = null;
}

export fn qubix_field_key(id: i32, key: Key) u32 {
    const field = fieldAt(id) orelse return 0;
    const event = eventOf(key) orelse return 0;
    return @backingInt(field.handleKey(event));
}

export fn qubix_field_text(id: i32, length: *usize) [*]const u8 {
    const text = if (fieldAt(id)) |field| field.text() else "";
    length.* = text.len;
    return text.ptr;
}

export fn qubix_field_set_text(id: i32, text: [*]const u8, length: usize) void {
    if (fieldAt(id)) |field| field.setText(text[0..length]);
}

export fn qubix_field_composing(id: i32) bool {
    return if (fieldAt(id)) |field| field.isComposing() else false;
}

export fn qubix_field_leave(id: i32) void {
    if (fieldAt(id)) |field| field.leave();
}

export fn qubix_field_label(id: i32, length: *usize) [*]const u8 {
    const label = if (fieldAt(id)) |field| field.language().label() else "";
    length.* = label.len;
    return label.ptr;
}

export fn qubix_field_draw(canvas: *kit.Canvas, id: i32, area: Rect, prompt: [*]const u8, prompt_length: usize) void {
    if (fieldAt(id)) |field| field.draw(canvas, frame.theme, rect(area), prompt[0..prompt_length]);
}

export fn qubix_field_hints(id: i32, hints: [*]Hint, room: usize) usize {
    const field = fieldAt(id) orelse return 0;
    const shown = field.hints() orelse return 0;
    const count = @min(shown.len, room);
    for (shown[0..count], hints[0..count]) |hint, *into| into.* = .{ .key = hint.key.ptr, .key_length = hint.key.len, .action = hint.action.ptr, .action_length = hint.action.len };
    return count;
}

// The Ui. Elements are numbers into the frame being built; text is copied into the frame, so
// a string of the app may change or go away once the call returns.

const Element = kit.ui.Element;
const String = extern struct { text: [*]const u8, length: usize };
const ListItem = extern struct { label: String, value: String, icon: i32 };
const ListState = extern struct { selected: u32, rows: u32, top: u32, scroll: u32, wrap: bool, typing: bool };
const TabsState = extern struct { selected: u32, wrap: bool, vertical: bool, disabled: bool };
const PaintFunction = *const fn (canvas: *kit.Canvas, area: Rect, theme: *const Theme, data: ?*anyopaque) callconv(.c) void;

const no_element: i32 = -1;
/// Room for the labels of tabs, a description list or a dialog, and for the items of a list.
const max_labels = 32;
const max_items = 512;
var items: [max_items]kit.ui.ListItem = undefined;

fn openUi() ?*kit.Ui {
    return if (screen) |*open| open else null;
}

fn kept(text: [*]const u8, length: usize) []const u8 {
    const open = openUi() orelse return "";
    return open.keepBytes(text[0..length]);
}

fn handle(element: *Element) i32 {
    return element.index;
}

/// The element a number stands for, or null for one that isn't in the frame.
fn elementAt(number: i32) ?*Element {
    const open = openUi() orelse return null;
    if (number < 0 or number > kit.ui.max_elements) return null;
    const index: u16 = @intCast(number);
    if (index >= open.count and index != kit.ui.max_elements) return null;
    return open.element(index);
}

/// Applies a change to an element and gives back its number, so that calls nest.
fn change(number: i32, comptime apply: anytype, arguments: anytype) i32 {
    if (elementAt(number)) |element| _ = @call(.auto, apply, .{element} ++ arguments);
    return number;
}

fn enumOf(comptime E: type, value: u32) ?E {
    const all = comptime std.enums.values(E);
    return if (value < all.len) all[value] else null;
}

fn spaceOf(pixels: i32) kit.ui.Space {
    return .px(pixels);
}

fn listStateOf(state: *const ListState) kit.ListState {
    return .{
        .selected = state.selected,
        .rows = state.rows,
        .top = state.top,
        .scroll = enumOf(kit.ListState.Scroll, state.scroll) orelse .last_row,
        .wrap = state.wrap,
        .typing = state.typing,
    };
}

fn tabsStateOf(state: *const TabsState) kit.TabsState {
    return .{ .selected = state.selected, .wrap = state.wrap, .vertical = state.vertical, .disabled = state.disabled };
}

/// Copies an array of strings into the frame; returns how many fit in labels.
fn labelsOf(strings: [*]const String, count: usize, labels: *[max_labels][]const u8) []const []const u8 {
    const used = @min(count, max_labels);
    for (labels[0..used], strings[0..used]) |*label, string| label.* = kept(string.text, string.length);
    return labels[0..used];
}

export fn qubix_use_view(function: ?*const fn () callconv(.c) void) void {
    view = function;
}

export fn qubix_ui_begin(canvas: *kit.Canvas) void {
    screen = kit.Ui.begin(canvas, frame);
}

export fn qubix_ui_end() void {
    if (openUi()) |open| open.end();
    screen = null;
}

export fn qubix_ui_root() i32 {
    const open = openUi() orelse return no_element;
    return handle(open.root());
}

export fn qubix_ui_add(element: i32) void {
    const open = openUi() orelse return;
    if (elementAt(element)) |found| open.add(found);
}

export fn qubix_ui_title(title: [*]const u8, length: usize) void {
    if (openUi()) |open| open.title(kept(title, length));
}

export fn qubix_ui_status(status: *const Status) void {
    if (openUi()) |open| open.status = fromStatus(status.*);
}

export fn qubix_ui_hint(key: [*]const u8, key_length: usize, action: [*]const u8, action_length: usize) void {
    if (openUi()) |open| open.hint(kept(key, key_length), kept(action, action_length));
}

export fn qubix_ui_pages(count: u32, current: u32) void {
    if (openUi()) |open| open.pages(count, current);
}

export fn qubix_ui_dialog(message: [*]const u8, length: usize, answers: [*]const String, count: usize, focus: *const TabsState) void {
    const open = openUi() orelse return;
    var labels: [max_labels][]const u8 = undefined;
    const state = tabsStateOf(focus);
    open.dialog(kept(message, length), labelsOf(answers, count, &labels), &state);
}

export fn qubix_ui_notification(message: [*]const u8, length: usize) void {
    if (openUi()) |open| open.notification(kept(message, length));
}

export fn qubix_ui_column() i32 {
    const open = openUi() orelse return no_element;
    return handle(open.column());
}

export fn qubix_ui_row() i32 {
    const open = openUi() orelse return no_element;
    return handle(open.row());
}

export fn qubix_ui_box() i32 {
    const open = openUi() orelse return no_element;
    return handle(open.box());
}

export fn qubix_ui_spacer() i32 {
    const open = openUi() orelse return no_element;
    return handle(open.spacer());
}

export fn qubix_ui_text(text: [*]const u8, length: usize) i32 {
    const open = openUi() orelse return no_element;
    return handle(open.text(kept(text, length)));
}

export fn qubix_ui_icon(icon: i32) i32 {
    const open = openUi() orelse return no_element;
    return handle(open.icon(iconOf(icon) orelse .widgets));
}

const PaintCall = struct { function: PaintFunction, data: ?*anyopaque };

fn paintCall(call: PaintCall, canvas: *kit.Canvas, area: kit.Rect, theme: *const kit.Theme) void {
    const exported_theme = themeOf(theme);
    call.function(canvas, .{ .x = area.x, .y = area.y, .w = area.w, .h = area.h }, &exported_theme, call.data);
}

export fn qubix_ui_paint(function: PaintFunction, data: ?*anyopaque) i32 {
    const open = openUi() orelse return no_element;
    return handle(open.paint(PaintCall{ .function = function, .data = data }, paintCall));
}

export fn qubix_element_child(parent: i32, child: i32) i32 {
    if (elementAt(child)) |found| return change(parent, Element.child, .{found});
    return parent;
}

export fn qubix_element_gap(element: i32, space: i32) i32 {
    return change(element, Element.gap, .{spaceOf(space)});
}

export fn qubix_element_padding(element: i32, top: i32, right: i32, bottom: i32, left: i32) i32 {
    if (elementAt(element)) |found| found.style.padding = .{ .top = top, .right = right, .bottom = bottom, .left = left };
    return element;
}

export fn qubix_element_width(element: i32, width: i32) i32 {
    return change(element, Element.width, .{width});
}

export fn qubix_element_height(element: i32, height: i32) i32 {
    return change(element, Element.height, .{height});
}

export fn qubix_element_fill_width(element: i32) i32 {
    return change(element, Element.fillWidth, .{});
}

export fn qubix_element_fill_height(element: i32) i32 {
    return change(element, Element.fillHeight, .{});
}

export fn qubix_element_width_percent(element: i32, percent: u8) i32 {
    return change(element, Element.widthPercent, .{percent});
}

export fn qubix_element_grow(element: i32) i32 {
    return change(element, Element.grow, .{});
}

export fn qubix_element_alignment(element: i32, alignment: u32) i32 {
    return change(element, Element.alignment, .{enumOf(kit.ui.Align, alignment) orelse .stretch});
}

export fn qubix_element_justify(element: i32, justify: u32) i32 {
    return change(element, Element.justify, .{enumOf(kit.ui.Justify, justify) orelse .start});
}

export fn qubix_element_center(element: i32) i32 {
    return change(element, Element.center, .{});
}

export fn qubix_element_background(element: i32, role: u32) i32 {
    return change(element, Element.background, .{enumOf(kit.Role, role) orelse .background});
}

export fn qubix_element_border(element: i32, role: u32) i32 {
    return change(element, Element.border, .{enumOf(kit.Role, role) orelse .main});
}

export fn qubix_element_border_width(element: i32, width: i32) i32 {
    return change(element, Element.borderWidth, .{width});
}

export fn qubix_element_corners(element: i32, role: u32) i32 {
    return change(element, Element.corners, .{enumOf(kit.Role, role) orelse .main});
}

export fn qubix_element_color(element: i32, role: u32) i32 {
    return change(element, Element.color, .{enumOf(kit.Role, role) orelse .text});
}

export fn qubix_element_font(element: i32, which: u32) i32 {
    const chosen: kit.ui.Font = switch (which) {
        0 => .small,
        2 => .clock,
        else => .mono,
    };
    return change(element, Element.font, .{chosen});
}

export fn qubix_element_disabled(element: i32, disabled: bool) i32 {
    return change(element, Element.disabled, .{disabled});
}

export fn qubix_element_clip(element: i32) i32 {
    return change(element, Element.clip, .{});
}

export fn qubix_element_at(element: i32, corner: u32, x: i32, y: i32) i32 {
    return change(element, Element.at, .{ enumOf(kit.ui.Corner, corner) orelse .top_left, spaceOf(x), spaceOf(y) });
}

export fn qubix_element_wrap(element: i32) i32 {
    return change(element, Element.wrap, .{});
}

export fn qubix_element_ellipsis(element: i32) i32 {
    return change(element, Element.ellipsis, .{});
}

export fn qubix_list_init() ListState {
    return .{ .selected = 0, .rows = 0, .top = 0, .scroll = 0, .wrap = false, .typing = false };
}

export fn qubix_list_key(state: *ListState, key: Key, count: usize) u32 {
    const event = eventOf(key) orelse return 0;
    var list = listStateOf(state);
    defer {
        state.selected = @intCast(list.selected);
        state.top = @intCast(list.top);
    }
    const outcome = list.handleKey(event, count) orelse return 0;
    return @as(u32, @backingInt(std.meta.activeTag(outcome))) + 1;
}

export fn qubix_list_first(state: *const ListState, count: usize) u32 {
    return @intCast(listStateOf(state).first(count));
}

export fn qubix_tabs_init() TabsState {
    return .{ .selected = 0, .wrap = true, .vertical = false, .disabled = false };
}

fn tabsReply(state: *TabsState, tabs: kit.TabsState, outcome: ?kit.TabsState.Event) u32 {
    state.selected = @intCast(tabs.selected);
    const happened = outcome orelse return 0;
    return @as(u32, @backingInt(std.meta.activeTag(happened))) + 1;
}

export fn qubix_tabs_key(state: *TabsState, key: Key, count: usize) u32 {
    const event = eventOf(key) orelse return 0;
    var tabs = tabsStateOf(state);
    const outcome = tabs.handleKey(event, count);
    return tabsReply(state, tabs, outcome);
}

export fn qubix_tabs_next(state: *TabsState, count: usize) u32 {
    var tabs = tabsStateOf(state);
    const outcome = tabs.next(count);
    return tabsReply(state, tabs, outcome);
}

export fn qubix_nav(key: Key) u32 {
    const event = eventOf(key) orelse return 0;
    const direction = kit.nav(event) orelse return 0;
    return @as(u32, @backingInt(direction)) + 1;
}

fn listWith(state: *const ListState, list: [*]const ListItem, count: usize, options: kit.ui.ListOptions) i32 {
    const open = openUi() orelse return no_element;
    const used = @min(count, max_items);
    const zig_state = listStateOf(state);
    // Only the rows in view are drawn, so only their text is copied.
    const first = zig_state.first(used);
    const last = if (zig_state.rows == 0) used else @min(used, first + zig_state.rows);
    for (items[0..used], list[0..used], 0..) |*item, from, index| {
        const shown = index >= first and index < last;
        item.* = .{
            .label = if (shown) kept(from.label.text, from.label.length) else "",
            .value = if (shown and from.value.length > 0) kept(from.value.text, from.value.length) else null,
            .icon = iconOf(from.icon),
        };
    }
    return handle(open.list(&zig_state, items[0..used], options));
}

export fn qubix_ui_list(state: *const ListState, list: [*]const ListItem, count: usize, scroll_bar: bool) i32 {
    return listWith(state, list, count, .{ .scroll_bar = scroll_bar });
}

export fn qubix_ui_list_row(item: ListItem, selected: bool) i32 {
    const open = openUi() orelse return no_element;
    return handle(open.listRow(.{
        .label = kept(item.label.text, item.label.length),
        .value = if (item.value.length > 0) kept(item.value.text, item.value.length) else null,
        .icon = iconOf(item.icon),
    }, selected));
}

export fn qubix_ui_tabs(state: *const TabsState, strings: [*]const String, count: usize, style: u32) i32 {
    const open = openUi() orelse return no_element;
    var labels: [max_labels][]const u8 = undefined;
    const tabs = tabsStateOf(state);
    return handle(open.tabs(&tabs, labelsOf(strings, count, &labels), .{ .style = enumOf(kit.ui.TabStyle, style) orelse .plain }));
}

export fn qubix_ui_button(label: [*]const u8, length: usize, primary: bool, disabled: bool) i32 {
    const open = openUi() orelse return no_element;
    return handle(open.button(kept(label, length), .{ .primary = primary, .disabled = disabled }));
}

export fn qubix_ui_checkbox(label: [*]const u8, length: usize, checked: bool, mixed: bool, disabled: bool) i32 {
    const open = openUi() orelse return no_element;
    return handle(open.checkbox(kept(label, length), .{ .checked = checked, .mixed = mixed, .disabled = disabled }));
}

export fn qubix_ui_radio(label: [*]const u8, length: usize, chosen: bool, disabled: bool) i32 {
    const open = openUi() orelse return no_element;
    return handle(open.radio(kept(label, length), .{ .chosen = chosen, .disabled = disabled }));
}

export fn qubix_ui_toggle_switch(on: bool, label: [*]const u8, length: usize, disabled: bool) i32 {
    const open = openUi() orelse return no_element;
    return handle(open.toggleSwitch(on, .{ .label = kept(label, length), .disabled = disabled }));
}

export fn qubix_ui_slider(percent: u8, disabled: bool) i32 {
    const open = openUi() orelse return no_element;
    return handle(open.slider(percent, .{ .disabled = disabled }));
}

export fn qubix_ui_progress(percent: u8, caption: [*]const u8, length: usize, muted: bool) i32 {
    const open = openUi() orelse return no_element;
    return handle(open.progress(percent, .{ .caption = kept(caption, length), .muted = muted }));
}

export fn qubix_ui_badge(count: u32, dot: bool, disabled: bool) i32 {
    const open = openUi() orelse return no_element;
    return handle(open.badge(count, .{ .dot = dot, .disabled = disabled }));
}

export fn qubix_ui_key_badge(key: [*]const u8, length: usize) i32 {
    const open = openUi() orelse return no_element;
    return handle(open.keyBadge(kept(key, length)));
}

export fn qubix_ui_empty_state(message: [*]const u8, length: usize, detail: [*]const u8, detail_length: usize) i32 {
    const open = openUi() orelse return no_element;
    return handle(open.emptyState(kept(message, length), .{ .detail = kept(detail, detail_length) }));
}

export fn qubix_ui_spinner(angle: f32, running: bool) i32 {
    const open = openUi() orelse return no_element;
    return handle(open.spinner(angle, running));
}

export fn qubix_ui_input(field: i32, prompt: [*]const u8, length: usize) i32 {
    const open = openUi() orelse return no_element;
    const found = fieldAt(field) orelse return no_element;
    return handle(open.input(found, kept(prompt, length)));
}

export fn qubix_ui_scroll_bar(first: u32, visible: u32, total: u32) i32 {
    const open = openUi() orelse return no_element;
    return handle(open.scrollBar(first, visible, total));
}

export fn qubix_ui_tile(icon: i32, name: [*]const u8, length: usize, selected: bool) i32 {
    const open = openUi() orelse return no_element;
    return handle(open.tile(iconOf(icon) orelse .widgets, kept(name, length), selected));
}

export fn qubix_ui_description_list(label_strings: [*]const String, value_strings: [*]const String, count: usize, selected: i32) i32 {
    const open = openUi() orelse return no_element;
    var labels: [max_labels][]const u8 = undefined;
    var values: [max_labels][]const u8 = undefined;
    const chosen: ?usize = if (selected < 0) null else @intCast(selected);
    return handle(open.descriptionList(labelsOf(label_strings, count, &labels), labelsOf(value_strings, count, &values), .{ .selected = chosen }));
}

// The components of the catalogue's controls: accordion, alert, menu, rating, select, skeleton
// and steps.

export fn qubix_ui_accordion(title: [*]const u8, length: usize, expanded: bool, body: i32, selected: bool, disabled: bool) i32 {
    const open = openUi() orelse return no_element;
    const content = elementAt(body) orelse open.column();
    return handle(open.accordion(kept(title, length), expanded, content, .{ .selected = selected, .disabled = disabled }));
}

export fn qubix_ui_alert(title: [*]const u8, title_length: usize, message: [*]const u8, message_length: usize, failed: bool) i32 {
    const open = openUi() orelse return no_element;
    return handle(open.alert(kept(title, title_length), kept(message, message_length), .{ .failed = failed }));
}

export fn qubix_ui_menu(state: *const TabsState, strings: [*]const String, count: usize) i32 {
    const open = openUi() orelse return no_element;
    var labels: [max_labels][]const u8 = undefined;
    const focus = tabsStateOf(state);
    return handle(open.menu(&focus, labelsOf(strings, count, &labels)));
}

export fn qubix_ui_rating(value: u32, most: u32, disabled: bool) i32 {
    const open = openUi() orelse return no_element;
    return handle(open.rating(value, most, .{ .disabled = disabled }));
}

export fn qubix_ui_select(strings: [*]const String, count: usize, saved: u32, focus: ?*const TabsState, disabled: bool) i32 {
    const open = openUi() orelse return no_element;
    var labels: [max_labels][]const u8 = undefined;
    const state: ?kit.TabsState = if (focus) |given| tabsStateOf(given) else null;
    return handle(open.select(labelsOf(strings, count, &labels), saved, .{ .open = if (state) |*shown| shown else null, .disabled = disabled }));
}

export fn qubix_ui_skeleton(characters: u32) i32 {
    const open = openUi() orelse return no_element;
    return handle(open.skeleton(characters));
}

export fn qubix_ui_steps(strings: [*]const String, count: usize, current: u32, failed: i32, disabled: bool) i32 {
    const open = openUi() orelse return no_element;
    var names: [max_labels][]const u8 = undefined;
    const failed_step: ?usize = if (failed < 0) null else @intCast(failed);
    return handle(open.steps(labelsOf(strings, count, &names), current, .{ .failed = failed_step, .disabled = disabled }));
}

// The views and data of the catalogue: table, chart, split view, sheet and popover, and lists
// with more options.

const ListOptions = extern struct { scroll_bar: bool, compact: bool, disabled: bool };
const TableColumn = extern struct { title: String, alignment: u32, color: i32 };
/// As many as a table has.
const max_columns = 16;
const max_rows = 64;
const max_cells = 512;
var table_columns: [max_columns]kit.ui.TableColumn = undefined;
var table_cells: [max_cells][]const u8 = undefined;
var table_rows: [max_rows][]const []const u8 = undefined;

export fn qubix_ui_list_with(state: *const ListState, list: [*]const ListItem, count: usize, options: ListOptions) i32 {
    return listWith(state, list, count, .{ .scroll_bar = options.scroll_bar, .compact = options.compact, .disabled = options.disabled });
}

export fn qubix_ui_table(columns: [*]const TableColumn, column_count: usize, cells: [*]const String, row_count: usize, selected: i32, compact: bool, disabled: bool) i32 {
    const open = openUi() orelse return no_element;
    const width: usize = @min(column_count, max_columns);
    for (table_columns[0..width], columns[0..width]) |*into, column| into.* = .{
        .title = kept(column.title.text, column.title.length),
        .alignment = enumOf(kit.ui.Justify, column.alignment) orelse .start,
        .color = if (column.color < 0) null else enumOf(kit.Role, @intCast(column.color)),
    };
    // Each row is a slice of the cells, so only as many rows as the cells hold are shown.
    const height = if (width == 0) 0 else @min(row_count, max_rows, max_cells / width);
    for (table_rows[0..height], 0..) |*row, index| {
        const shown = table_cells[index * width ..][0..width];
        for (shown, cells[index * column_count ..][0..width]) |*into, cell| into.* = kept(cell.text, cell.length);
        row.* = shown;
    }
    const chosen: ?usize = if (selected < 0) null else @intCast(selected);
    return handle(open.table(table_columns[0..width], table_rows[0..height], .{ .selected = chosen, .compact = compact, .disabled = disabled }));
}

export fn qubix_ui_chart(values: [*]const i32, count: usize, low: i32, high: i32, cursor: i32, style: u32, disabled: bool) i32 {
    const open = openUi() orelse return no_element;
    const marked: ?usize = if (cursor < 0) null else @intCast(cursor);
    return handle(open.chart(values[0..count], .{ .low = low, .high = high, .cursor = marked, .style = enumOf(kit.ui.ChartStyle, style) orelse .bars, .disabled = disabled }));
}

export fn qubix_ui_sheet(over: i32, content: i32) void {
    const open = openUi() orelse return;
    open.sheet(elementAt(over) orelse return, elementAt(content) orelse return);
}

export fn qubix_ui_popover(beside: i32, content: i32) void {
    const open = openUi() orelse return;
    open.popover(elementAt(beside) orelse return, elementAt(content) orelse return);
}

export fn qubix_ui_split_view(first: i32, second: i32, share: u8, stacked: bool, disabled: bool) i32 {
    const open = openUi() orelse return no_element;
    const leading = elementAt(first) orelse open.column();
    const trailing = elementAt(second) orelse open.column();
    return handle(open.splitView(leading, trailing, .{ .share = share, .stacked = stacked, .disabled = disabled }));
}

const App = struct {
    pub fn handleKey(_: *App, event: kit.KeyEvent) kit.Action {
        return if (qubix_app_handle_key(keyOf(event))) .quit else .none;
    }

    pub fn render(_: *const App, canvas: *kit.Canvas, context: kit.Context) void {
        frame = context;
        if (view) |build| {
            // As the runtime does for a Zig app's view.
            canvas.clear(context.theme.background);
            kit.wallpaper.drawDots(canvas, context.theme);
            qubix_ui_begin(canvas);
            build();
            qubix_ui_end();
            return;
        }
        const theme = themeOf(context.theme);
        const exported_context: Context = .{ .theme = &theme, .status = statusOf(context.status) };
        qubix_app_render(canvas, &exported_context);
    }

    pub fn tickInterval(_: *const App) ?u32 {
        const interval = qubix_app_tick_interval();
        return if (interval < 0) null else @intCast(interval);
    }

    pub fn tick(_: *App, elapsed_ms: u32) void {
        qubix_app_tick(elapsed_ms);
    }
};

pub fn main(init: std.process.Init) !void {
    qubix_app_start();
    var app: App = .{};
    try kit.run(init, &app);
}

var by_c: kit.Canvas = .{};
var by_zig: kit.Canvas = .{};

fn stringOf(text: []const u8) String {
    return .{ .text = text.ptr, .length = text.len };
}

fn press(character: u8) Key {
    return .{ .named = 0, .character = character, .down = true, .ctrl = false, .alt = false };
}

test "a screen built through the C interface draws what the Ui draws" {
    for ([_]kit.BuiltInTheme{ .default, .orange }) |name| {
        const theme = name.load();
        frame = .{ .theme = &theme, .status = .{} };
        var list = qubix_list_init();
        list.rows = 2;
        list.selected = 2;
        var focus = qubix_tabs_init();
        focus.selected = 1;
        const entries = [_]ListItem{
            .{ .label = stringOf("files"), .value = stringOf(""), .icon = 1 },
            .{ .label = stringOf("gps"), .value = stringOf("on"), .icon = -1 },
            .{ .label = stringOf("ssh"), .value = stringOf(""), .icon = -1 },
        };
        const answers = [_]String{ stringOf("Discard"), stringOf("Keep") };

        by_c.clear(theme.background);
        qubix_ui_begin(&by_c);
        qubix_ui_title("find", 4);
        qubix_ui_hint("ent", 3, "open", 4);
        qubix_ui_add(qubix_ui_list(&list, &entries, entries.len, true));
        qubix_ui_add(qubix_ui_tabs(&focus, &answers, answers.len, 1));
        const middle = qubix_element_center(qubix_element_grow(qubix_ui_column()));
        _ = qubix_element_child(middle, qubix_ui_checkbox("Include labels", 14, true, false, false));
        qubix_ui_add(middle);
        qubix_ui_add(qubix_element_padding(qubix_element_color(qubix_ui_text("Labels included", 15), 2), 4, 4, 4, 4));
        qubix_ui_dialog("Discard your edits?", 19, &answers, answers.len, &focus);
        qubix_ui_end();

        by_zig.clear(theme.background);
        var ui: kit.Ui = .begin(&by_zig, frame);
        const zig_list: kit.ListState = .{ .rows = 2, .selected = 2 };
        const zig_focus: kit.TabsState = .{ .selected = 1 };
        ui.title("find");
        ui.hint("ent", "open");
        ui.add(.{
            ui.list(&zig_list, &[_]kit.ui.ListItem{ .{ .label = "files", .icon = .files }, .{ .label = "gps", .value = "on" }, .{ .label = "ssh" } }, .{ .scroll_bar = true }),
            ui.tabs(&zig_focus, &.{ "Discard", "Keep" }, .{ .style = .segmented }),
            ui.column().grow().center().child(ui.checkbox("Include labels", .{ .checked = true })),
            ui.text("Labels included").color(.highlight).padding(.small),
        });
        ui.dialog("Discard your edits?", &.{ "Discard", "Keep" }, &zig_focus);
        ui.end();
        try std.testing.expectEqualSlices(kit.Color, &by_zig.pixels, &by_c.pixels);
    }
}

test "keys through the C interface move lists and tabs, and elements outside the frame do nothing" {
    var list = qubix_list_init();
    list.rows = 2;
    try std.testing.expectEqual(1, qubix_list_key(&list, press('x'), 5));
    try std.testing.expectEqual(1, qubix_list_key(&list, press('x'), 5));
    try std.testing.expectEqual(2, list.selected);
    try std.testing.expectEqual(1, qubix_list_first(&list, 5));
    const enter: Key = .{ .named = 1, .character = 0, .down = true, .ctrl = false, .alt = false };
    try std.testing.expectEqual(2, qubix_list_key(&list, enter, 5));
    var tabs = qubix_tabs_init();
    try std.testing.expectEqual(1, qubix_tabs_key(&tabs, press('z'), 3));
    try std.testing.expectEqual(2, tabs.selected);
    tabs.disabled = true;
    try std.testing.expectEqual(2, qubix_tabs_next(&tabs, 3));
    try std.testing.expectEqual(4, qubix_nav(press('c')));
    // No frame is open, so nothing is made.
    try std.testing.expectEqual(-1, qubix_ui_text("a", 1));
    try std.testing.expectEqual(7, qubix_element_gap(7, 4));
}

test "the components of controls through the C interface draw what the Ui draws" {
    for ([_]kit.BuiltInTheme{ .default, .orange }) |name| {
        const theme = name.load();
        frame = .{ .theme = &theme, .status = .{} };
        var focus = qubix_tabs_init();
        focus.selected = 1;
        const labels = [_]String{ stringOf("Default"), stringOf("Orange") };
        const names = [_]String{ stringOf("Account"), stringOf("Network"), stringOf("Done") };

        by_c.clear(theme.background);
        qubix_ui_begin(&by_c);
        qubix_ui_add(qubix_ui_accordion("Audio", 5, true, qubix_ui_text("Volume 70%", 10), true, false));
        qubix_ui_add(qubix_ui_alert("Could not save", 14, "Free 2 MB.", 10, true));
        const row = qubix_element_gap(qubix_ui_row(), 4);
        _ = qubix_element_child(row, qubix_ui_select(&labels, labels.len, 0, &focus, false));
        _ = qubix_element_child(row, qubix_ui_select(&labels, labels.len, 1, null, true));
        _ = qubix_element_child(row, qubix_ui_rating(2, 3, false));
        _ = qubix_element_child(row, qubix_ui_skeleton(6));
        qubix_ui_add(row);
        qubix_ui_add(qubix_ui_steps(&names, names.len, 1, 1, false));
        qubix_ui_add(qubix_ui_menu(&focus, &labels, labels.len));
        qubix_ui_end();

        by_zig.clear(theme.background);
        var ui: kit.Ui = .begin(&by_zig, frame);
        const zig_focus: kit.TabsState = .{ .selected = 1 };
        const choices = [_][]const u8{ "Default", "Orange" };
        ui.add(.{
            ui.accordion("Audio", true, ui.text("Volume 70%"), .{ .selected = true }),
            ui.alert("Could not save", "Free 2 MB.", .{ .failed = true }),
            ui.row().gap(.small).children(.{
                ui.select(&choices, 0, .{ .open = &zig_focus }),
                ui.select(&choices, 1, .{ .disabled = true }),
                ui.rating(2, 3, .{}),
                ui.skeleton(6),
            }),
            ui.steps(&.{ "Account", "Network", "Done" }, 1, .{ .failed = 1 }),
            ui.menu(&zig_focus, &choices),
        });
        ui.end();
        try std.testing.expectEqualSlices(kit.Color, &by_zig.pixels, &by_c.pixels);
    }
}

test "a table, a chart, a sheet and a popover through the C interface draw what the Ui draws" {
    for ([_]kit.BuiltInTheme{ .default, .orange }) |name| {
        const theme = name.load();
        frame = .{ .theme = &theme, .status = .{} };
        const columns = [_]TableColumn{ .{ .title = stringOf("Track"), .alignment = 0, .color = -1 }, .{ .title = stringOf("Peak"), .alignment = 2, .color = 2 } };
        const cells = [_]String{ stringOf("Bass"), stringOf("-8"), stringOf("Drum"), stringOf("-4") };
        const values = [_]i32{ -62, -58, -71 };
        var list = qubix_list_init();
        list.rows = 2;

        by_c.clear(theme.background);
        qubix_ui_begin(&by_c);
        qubix_ui_add(qubix_ui_table(&columns, columns.len, &cells, 2, 1, true, false));
        const rows = qubix_ui_list_with(&list, &[_]ListItem{ .{ .label = stringOf("a"), .value = stringOf(""), .icon = -1 }, .{ .label = stringOf("b"), .value = stringOf(""), .icon = -1 } }, 2, .{ .scroll_bar = false, .compact = true, .disabled = false });
        qubix_ui_add(rows);
        qubix_ui_add(qubix_element_height(qubix_ui_chart(&values, values.len, -80, -40, 1, 1, false), 30));
        qubix_ui_sheet(rows, qubix_ui_text("Night train", 11));
        qubix_ui_popover(rows, qubix_ui_text("Dims", 4));
        qubix_ui_end();

        by_zig.clear(theme.background);
        var ui: kit.Ui = .begin(&by_zig, frame);
        const zig_list: kit.ListState = .{ .rows = 2 };
        const zig_rows = ui.list(&zig_list, &[_][]const u8{ "a", "b" }, .{ .compact = true });
        ui.add(.{
            ui.table(&.{ .{ .title = "Track" }, .{ .title = "Peak", .alignment = .end, .color = .highlight } }, &.{ &.{ "Bass", "-8" }, &.{ "Drum", "-4" } }, .{ .selected = 1, .compact = true }),
            zig_rows,
            ui.chart(&values, .{ .low = -80, .high = -40, .cursor = 1, .style = .points }).height(30),
        });
        ui.sheet(zig_rows, ui.text("Night train"));
        ui.popover(zig_rows, ui.text("Dims"));
        ui.end();
        try std.testing.expectEqualSlices(kit.Color, &by_zig.pixels, &by_c.pixels);
    }
}
