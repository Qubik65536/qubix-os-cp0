//! The main program of an app written in C++, Rust or OCaml. The kit runs the app and calls
//! the six qubix_app_ functions; the app draws with the exported functions below and keeps
//! its text fields here. It may also build its screens with the Ui, through the qubix_ui_
//! and qubix_element_ functions. include/qubix.h declares both sides.

const builtin = @import("builtin");
const std = @import("std");
const kit = @import("kit");

/// The revision of the C interface, as QUBIX_INTERFACE in include/qubix.h.
pub const interface = 5;

const migration = "see docs/2-making-apps/12-cpp-rust-and-ocaml.md. The build changed no file of the app.";

/// Stops the build of an app whose build.zig names another revision, or none, before it links.
fn checkInterface(comptime named: ?u32) void {
    const revision = named orelse @compileError(std.fmt.comptimePrint(
        "This app's build.zig names no revision of the kit's C interface, so it was made before revision {d}, and " ++
            "a binding it copied, such as src/qubix.rs, src/qubix.hpp or src/qubix.ml with src/qubix_stubs.c, may misread " ++
            "this kit. Keep the app on the kit it was made with, by pointing build.zig.zon there, or migrate it: use the " ++
            "kit's shared binding instead of the copy, and give b.dependency(\"kit\", ...) in build.zig .interface = {d}; " ++ migration,
        .{ interface, interface },
    ));
    if (revision != interface) @compileError(std.fmt.comptimePrint(
        "This app was written for revision {d} of the kit's C interface, and the kit that build.zig.zon names has " ++
            "revision {d}. Point build.zig.zon at a kit with revision {d}, or move the app to revision {d}; " ++ migration,
        .{ revision, interface, revision, interface },
    ));
}

// The kit's own tests build this file without an app.
comptime {
    if (!builtin.is_test) checkInterface(kit.app_interface);
}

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
    disabled: Color,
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
    plugged: bool,
    battery_unknown: bool,
};
const Context = extern struct { theme: *const Theme, status: Status, scale: u32, frame_size: usize };
/// Passed by value, so a new field changes how it is passed: an app is built with this kit's qubix.h.
const Key = extern struct {
    named: u32,
    character: u8,
    down: bool,
    ctrl: bool,
    alt: bool,
    shift: bool = false,
    function: bool = false,
    repeat: bool = false,
    sym: bool = false,
};
const Hint = extern struct { key: [*]const u8, key_length: usize, action: [*]const u8, action_length: usize };
const Date = extern struct { year: u16, month: u8, day: u8 };

extern fn qubix_app_start() void;
extern fn qubix_app_handle_key(key: Key) bool;
extern fn qubix_app_render(canvas: *kit.Canvas, context: *const Context) void;
extern fn qubix_app_tick_interval() i32;
extern fn qubix_app_tick(elapsed_ms: u32) bool;
extern fn qubix_app_focused(on: bool) void;

/// The context of the frame being drawn, for the widgets.
var frame: kit.Context = undefined;
/// The app's view, when it builds its screens with the Ui instead of rendering them.
var view: ?*const fn (context: *const Context) callconv(.c) void = null;
/// The Ui of the frame being built, between qubix_ui_begin and qubix_ui_end.
var screen: ?kit.Ui = null;
/// What the app does before the kit's own end.
var at_end: ?*const fn () callconv(.c) void = null;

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
        .plugged = status.plugged,
        .battery_unknown = status.battery_unknown,
    };
}

fn enumOf(comptime E: type, value: u32) ?E {
    const all = comptime std.enums.values(E);
    return if (value < all.len) all[value] else null;
}

fn dateOf(date: Date) kit.Date {
    // An app may give any numbers, such as a record of zeros.
    return (kit.Date{ .year = date.year, .month = date.month, .day = date.day }).nearest();
}

fn fromStatus(status: Status) kit.widgets.DeviceStatus {
    return .{
        .battery = status.battery,
        .charging = status.charging,
        .wifi = @intCast(@min(status.wifi, 4)),
        .clock = .{ status.hour, status.minute },
        .date = dateOf(.{ .year = status.year, .month = status.month, .day = status.day }),
        .uptime = status.uptime,
        .cap = enumOf(@FieldType(kit.widgets.DeviceStatus, "cap"), status.cap) orelse .none,
        .plugged = status.plugged,
        .battery_unknown = status.battery_unknown,
    };
}

/// A key from an app, as the kit has it. An unknown name is no key.
fn eventOf(key: Key) ?kit.KeyEvent {
    const all = comptime std.enums.values(kit.NamedKey);
    var event: kit.KeyEvent = .{
        .key = .{ .character = key.character },
        .down = key.down,
        .ctrl = key.ctrl,
        .alt = key.alt,
        .shift = key.shift,
        .function = key.function,
        .repeat = key.repeat,
        .sym = key.sym,
    };
    if (key.named > 0) {
        if (key.named > all.len) return null;
        event.key = .{ .named = all[key.named - 1] };
    }
    return event;
}

fn keyOf(event: kit.KeyEvent) Key {
    var key: Key = .{
        .named = 0,
        .character = 0,
        .down = event.down,
        .ctrl = event.ctrl,
        .alt = event.alt,
        .shift = event.shift,
        .function = event.function,
        .repeat = event.repeat,
        .sym = event.sym,
    };
    switch (event.key) {
        .character => |character| key.character = character,
        .named => |named| key.named = @as(u32, @backingInt(named)) + 1,
    }
    return key;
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

const max_corners = 16;

export fn qubix_fill_polygon(canvas: *kit.Canvas, xy: [*]const f32, corners: usize, value: Color) void {
    var points: [max_corners][2]f32 = undefined;
    const count = @min(corners, points.len);
    for (points[0..count], 0..) |*point, index| point.* = .{ xy[index * 2], xy[index * 2 + 1] };
    canvas.fillPolygon(points[0..count], color(value));
}

export fn qubix_image(canvas: *kit.Canvas, area: Rect, rgb: [*]const u8) void {
    canvas.image(rect(area), rgb[0 .. kit.imageSize(rect(area)) orelse return]);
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

export fn qubix_date_weekday(date: Date, length: *usize) [*]const u8 {
    const name = dateOf(date).weekday();
    length.* = name.len;
    return name.ptr;
}

export fn qubix_date_print(date: Date, buffer: *[12]u8) usize {
    return dateOf(date).print(buffer).len;
}

const DateTime = extern struct { year: u16, month: u8, day: u8, hour: u8, minute: u8, second: u8 };

/// The process's files, environment and time zone, which main gets before the app starts. Tests
/// have none of them: no clipboard, no home folder, and UTC.
var process_io: ?std.Io = null;
var environment: ?*const std.process.Environ.Map = null;
var zone: kit.time.Zone = .utc;

export fn qubix_local_time(seconds: i64) DateTime {
    // Up to the last date there is. Before 1970 an offset may still lead into it.
    const local = zone.local(std.math.clamp(seconds, -std.time.s_per_day, (kit.Date.last_day + 1) * std.time.s_per_day - 1));
    return .{ .year = local.year, .month = local.month, .day = local.day, .hour = local.hour, .minute = local.minute, .second = local.second };
}

/// Writes a path and a NUL, for C's fopen; returns its length without the NUL, 0 for none.
fn writePath(found: ?[]const u8, buffer: [*]u8, size: usize) usize {
    const path = found orelse return 0;
    if (path.len >= size) return 0;
    @memcpy(buffer[0..path.len], path);
    buffer[path.len] = 0;
    return path.len;
}

fn pathIn(base: *const fn (*const std.process.Environ.Map, []const u8, []u8) ?[]const u8, name: [*]const u8, length: usize, buffer: [*]u8, size: usize) usize {
    const map = environment orelse return 0;
    var found: [std.Io.Dir.max_path_bytes]u8 = undefined;
    return writePath(base(map, name[0..length], &found), buffer, size);
}

export fn qubix_config_path(name: [*]const u8, length: usize, buffer: [*]u8, size: usize) usize {
    return pathIn(kit.paths.config, name, length, buffer, size);
}

export fn qubix_state_path(name: [*]const u8, length: usize, buffer: [*]u8, size: usize) usize {
    return pathIn(kit.paths.state, name, length, buffer, size);
}

export fn qubix_clipboard_write(text: ?[*]const u8, length: usize) bool {
    const io = process_io orelse return false;
    const map = environment orelse return false;
    const given = if (text) |bytes| bytes[0..length] else "";
    kit.clipboard.write(io, map, given) catch |err| {
        std.log.info("can't copy to the clipboard: {t}", .{err});
        return false;
    };
    return true;
}

export fn qubix_clipboard_read(buffer: [*]u8, size: usize) usize {
    const io = process_io orelse return 0;
    const map = environment orelse return 0;
    const text = kit.clipboard.read(io, map, buffer[0..size]) catch |err| {
        std.log.info("can't read the clipboard: {t}", .{err});
        return 0;
    };
    return text.len;
}

/// SPI devices open at once: the caps have one or two.
const max_spi = 4;
var spi_devices: [max_spi]?kit.spi.Device = @splat(null);

/// Whether the app may open a device: not in the emulator, unless QUBIX_HARDWARE=real.
fn mayUseHardware() bool {
    return kit.hardware.mayUse(environment orelse return false);
}

export fn qubix_spi_open(path: [*]const u8, length: usize, mode: u8, speed_hz: u32) i32 {
    var terminated: [std.Io.Dir.max_path_bytes]u8 = undefined;
    if (length >= terminated.len or !mayUseHardware()) return -1;
    @memcpy(terminated[0..length], path[0..length]);
    terminated[length] = 0;
    for (&spi_devices, 0..) |*slot, number| {
        if (slot.* != null) continue;
        slot.* = kit.spi.Device.open(terminated[0..length :0], mode, speed_hz) catch return -1;
        return @intCast(number);
    }
    return -1;
}

fn spiDevice(number: i32) ?kit.spi.Device {
    if (number < 0 or number >= max_spi) return null;
    return spi_devices[@intCast(number)];
}

export fn qubix_spi_transfer(number: i32, out: [*]const u8, in: [*]u8, length: usize) bool {
    const device = spiDevice(number) orelse return false;
    device.transfer(out[0..length], in[0..length]) catch return false;
    return true;
}

export fn qubix_spi_close(number: i32) void {
    const device = spiDevice(number) orelse return;
    device.close();
    spi_devices[@intCast(number)] = null;
}

export fn qubix_text(canvas: *kit.Canvas, which: u32, x: i32, y: i32, text: [*]const u8, length: usize, value: Color) void {
    font(which).draw(canvas, x, y, text[0..length], color(value));
}

export fn qubix_text_width(which: u32, length: usize) i32 {
    return font(which).advance * @as(i32, @intCast(length));
}

export fn qubix_line_height(which: u32) i32 {
    return font(which).lineHeight();
}

export fn qubix_rect_contains(area: Rect, x: i32, y: i32) bool {
    return rect(area).contains(x, y);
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

export fn qubix_example_name(length: *usize) ?[*]const u8 {
    const name = kit.example.name() orelse {
        length.* = 0;
        return null;
    };
    length.* = name.len;
    return name.ptr;
}

export fn qubix_example_done() void {
    kit.example.done();
}

export fn qubix_help_open() void {
    kit.help.open();
}

export fn qubix_icon_name(index: i32, length: *usize) [*]const u8 {
    const name = if (iconOf(index)) |icon| @tagName(icon) else "";
    length.* = name.len;
    return name.ptr;
}

export fn qubix_background(canvas: *kit.Canvas) void {
    canvas.clear(frame.theme.background);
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
const max_fields = 16;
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
const Bitmap = extern struct { rows: [24]u32 };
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

/// Notes that a buffer of the C interface was full, on the screen of the open frame.
fn reachedHere(limit: kit.limits.Limit, capacity: usize) void {
    const open = openUi() orelse return kit.limits.reach(limit, capacity, "");
    kit.limits.reach(limit, capacity, open.title_text orelse "");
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
    if (count > max_labels) reachedHere(.labels, max_labels);
    const used = @min(count, max_labels);
    for (labels[0..used], strings[0..used]) |*label, string| label.* = kept(string.text, string.length);
    return labels[0..used];
}

export fn qubix_use_view(function: ?*const fn (context: *const Context) callconv(.c) void) void {
    view = function;
}

export fn qubix_at_end(function: ?*const fn () callconv(.c) void) void {
    at_end = function;
}

/// Lets the app end what it runs. Only once, as it has nothing left then.
fn endApp() void {
    const end = at_end orelse return;
    at_end = null;
    end();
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

export fn qubix_ui_help(given: ?[*]const Hint, count: usize) void {
    const open = openUi() orelse return;
    const all = given orelse return;
    for (all[0..count]) |each| open.help(&.{.{ .key = kept(each.key, each.key_length), .action = kept(each.action, each.action_length) }});
}

export fn qubix_ui_own_help() void {
    if (openUi()) |open| open.ownHelp();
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

export fn qubix_ui_dialog_box(message: [*]const u8, length: usize, answers: [*]const String, count: usize, focus: *const TabsState, disabled: i32) i32 {
    const open = openUi() orelse return no_element;
    var labels: [max_labels][]const u8 = undefined;
    const state = tabsStateOf(focus);
    const answer: ?usize = if (disabled < 0) null else @intCast(disabled);
    return handle(open.builder().dialogBoxWith(kept(message, length), labelsOf(answers, count, &labels), &state, answer));
}

const Range = extern struct { value: i32, min: i32, max: i32, disabled: bool };

export fn qubix_ui_slider_value(range: *const Range) i32 {
    const open = openUi() orelse return no_element;
    const state: kit.SliderState = .{ .value = range.value, .min = range.min, .max = range.max, .disabled = range.disabled };
    return handle(kit.ui.forms.sliderWithValue(open.builder(), &state));
}

export fn qubix_ui_stepper(range: *const Range) i32 {
    const open = openUi() orelse return no_element;
    const state: kit.StepperState = .{ .value = range.value, .min = range.min, .max = range.max, .disabled = range.disabled };
    return handle(open.builder().stepper(&state));
}

export fn qubix_ui_choice(strings: [*]const String, count: usize, chosen: u32, disabled: bool) i32 {
    const open = openUi() orelse return no_element;
    var labels: [max_labels][]const u8 = undefined;
    const state: kit.ChoiceState = .{ .labels = labelsOf(strings, count, &labels), .value = chosen, .disabled = disabled };
    return handle(open.builder().choice(&state));
}

export fn qubix_ui_input_with(field: i32, prompt: [*]const u8, length: usize, active: bool, invalid: bool, read_only: bool) i32 {
    const open = openUi() orelse return no_element;
    const found = fieldAt(field) orelse return no_element;
    return handle(open.builder().inputWith(found, kept(prompt, length), .{ .active = active, .invalid = invalid, .read_only = read_only }));
}

export fn qubix_ui_form_field(label: [*]const u8, length: usize, label_width: i32, control: i32, focused: bool, invalid: bool) i32 {
    const open = openUi() orelse return no_element;
    const shown = elementAt(control) orelse return no_element;
    return handle(kit.ui.forms.fieldRow(open.builder(), kept(label, length), label_width, shown, focused, invalid));
}

export fn qubix_ui_notification(message: [*]const u8, length: usize) void {
    if (openUi()) |open| open.notification(kept(message, length));
}

/// A string of qubix_screen, where a NULL text is none.
const OptionalString = extern struct { text: ?[*]const u8, length: usize };
const ScreenOf = extern struct {
    title: OptionalString,
    title_keep: u32,
    title_suffix: OptionalString,
    body: i32,
    edge_to_edge: bool,
    hints: ?[*]const Hint,
    hint_count: usize,
    pages: u32,
    page: u32,
    focus: i32,
    modal: i32,
    modal_hints: ?[*]const Hint,
    modal_hint_count: usize,
    notification: OptionalString,
    sheet_over: i32,
    sheet_content: i32,
    popover_beside: i32,
    popover_content: i32,
    status: ?*const Status,
};

fn keptOptional(string: OptionalString) ?[]const u8 {
    const text = string.text orelse return null;
    return kept(text, string.length);
}

/// Hints of an app, copied into the frame.
fn hintsOf(list: ?[*]const Hint, count: usize) kit.Hints {
    var hints: kit.Hints = .{};
    if (list) |given| for (given[0..count]) |each| {
        hints = hints.with(kept(each.key, each.key_length), kept(each.action, each.action_length));
    };
    return hints;
}

/// A layer of two elements, or none when either is missing.
fn layerOf(comptime Layer: type, first: i32, second: i32) ?Layer {
    const one = elementAt(first) orelse return null;
    const other = elementAt(second) orelse return null;
    return .{ one, other };
}

export fn qubix_ui_screen(given: *const ScreenOf) void {
    const open = openUi() orelse return;
    const sheet = layerOf(struct { *Element, *Element }, given.sheet_over, given.sheet_content);
    const popover = layerOf(struct { *Element, *Element }, given.popover_beside, given.popover_content);
    open.submit(.{
        .title = keptOptional(given.title),
        .title_fit = .{ .keep = if (given.title_keep == 1) .end else .start, .suffix = keptOptional(given.title_suffix) orelse "" },
        .body = elementAt(given.body),
        .hints = hintsOf(given.hints, given.hint_count),
        .pages = if (given.pages > 0) .{ .count = given.pages, .current = given.page } else null,
        .focus = fieldAt(given.focus),
        .modal = if (elementAt(given.modal)) |content| .{ .content = content, .hints = hintsOf(given.modal_hints, given.modal_hint_count) } else null,
        .notification = keptOptional(given.notification),
        .sheet = if (sheet) |layer| .{ .over = layer[0], .content = layer[1] } else null,
        .popover = if (popover) |layer| .{ .beside = layer[0], .content = layer[1] } else null,
        .layout = if (given.edge_to_edge) .edge_to_edge else .standard,
        .status = if (given.status) |shown| fromStatus(shown.*) else null,
    });
}

export fn qubix_ui_keep(text: [*]const u8, length: usize, kept_length: *usize) ?[*]const u8 {
    const copy = kept(text, length);
    if (openUi() == null or copy.len < length) {
        kept_length.* = 0;
        return null;
    }
    kept_length.* = copy.len;
    return copy.ptr;
}

export fn qubix_limit_reached(limit: u32, capacity: usize) void {
    reachedHere(switch (limit) {
        0 => .formatted_text,
        1 => .paint_data,
        2 => .hints,
        else => return,
    }, capacity);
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

export fn qubix_bitmap_parse(text: [*]const u8, length: usize, bitmap: *Bitmap) bool {
    const parsed = kit.IconBitmap.parse(text[0..length]) catch return false;
    bitmap.rows = parsed.rows;
    return true;
}

export fn qubix_ui_bitmap(bitmap: *const Bitmap) i32 {
    const open = openUi() orelse return no_element;
    // The frame keeps a copy, as it keeps text, and an empty box when it is full.
    const copy = open.keep(kit.IconBitmap{ .rows = bitmap.rows }) orelse return handle(open.box());
    return handle(open.bitmap(copy));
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

export fn qubix_element_padding_x(element: i32, space: i32) i32 {
    return change(element, Element.paddingX, .{spaceOf(space)});
}

export fn qubix_element_padding_y(element: i32, space: i32) i32 {
    return change(element, Element.paddingY, .{spaceOf(space)});
}

export fn qubix_element_padding_top(element: i32, space: i32) i32 {
    return change(element, Element.paddingTop, .{spaceOf(space)});
}

export fn qubix_element_padding_right(element: i32, space: i32) i32 {
    return change(element, Element.paddingRight, .{spaceOf(space)});
}

export fn qubix_element_padding_bottom(element: i32, space: i32) i32 {
    return change(element, Element.paddingBottom, .{spaceOf(space)});
}

export fn qubix_element_padding_left(element: i32, space: i32) i32 {
    return change(element, Element.paddingLeft, .{spaceOf(space)});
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

export fn qubix_element_border_top(element: i32, role: u32) i32 {
    return change(element, Element.borderTop, .{enumOf(kit.Role, role) orelse .main});
}

export fn qubix_element_border_bottom(element: i32, role: u32) i32 {
    return change(element, Element.borderBottom, .{enumOf(kit.Role, role) orelse .main});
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

fn markSelected(element: *Element, selected: bool) void {
    _ = kit.ui.Ui.selectable(element.ui, element, selected);
}

fn markSelectedTile(element: *Element, selected: bool) void {
    _ = kit.ui.Ui.selectableTile(element.ui, element, selected);
}

export fn qubix_element_selectable(element: i32, selected: bool) i32 {
    return change(element, markSelected, .{selected});
}

export fn qubix_element_selectable_tile(element: i32, selected: bool) i32 {
    return change(element, markSelectedTile, .{selected});
}

export fn qubix_ui_selected_role(selected: bool, role: u32) u32 {
    const own = enumOf(kit.Role, role) orelse return role;
    const open = openUi() orelse return role;
    return @backingInt(open.selectedRole(selected, own));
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

export fn qubix_list_clamp(state: *ListState, count: usize) void {
    var list = listStateOf(state);
    list.clamp(count);
    state.selected = @intCast(list.selected);
    state.top = @intCast(list.top);
}

export fn qubix_list_move_by(state: *ListState, steps: i32, count: usize) u32 {
    var list = listStateOf(state);
    defer {
        state.selected = @intCast(list.selected);
        state.top = @intCast(list.top);
    }
    const outcome = list.moveBy(steps, count) orelse return 0;
    return @as(u32, @backingInt(std.meta.activeTag(outcome))) + 1;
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

/// For tabs that are pages, or that stand beside a text field with the letters. Both come as
/// arguments: a new field would change the layout of the state, and so the revision.
export fn qubix_tabs_key_with(state: *TabsState, key: Key, count: usize, pages: bool, typing: bool) u32 {
    const event = eventOf(key) orelse return 0;
    var tabs = tabsStateOf(state);
    tabs.pages = pages;
    tabs.typing = typing;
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

/// A row of the app's, with its text copied into the frame.
fn itemOf(from: ListItem) kit.ui.ListItem {
    return .{
        .label = kept(from.label.text, from.label.length),
        .value = if (from.value.length > 0) kept(from.value.text, from.value.length) else null,
        .icon = iconOf(from.icon),
    };
}

fn listWith(state: *const ListState, list: [*]const ListItem, count: usize, options: kit.ui.ListOptions) i32 {
    const open = openUi() orelse return no_element;
    if (count > max_items) reachedHere(.list_rows, max_items);
    const used = @min(count, max_items);
    const zig_state = listStateOf(state);
    // Only the rows in view are drawn, so only their text is copied.
    const first = zig_state.first(used);
    const last = if (zig_state.rows == 0) used else @min(used, first + zig_state.rows);
    for (items[0..used], list[0..used], 0..) |*item, from, index| {
        item.* = if (index >= first and index < last) itemOf(from) else .{ .label = "" };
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

export fn qubix_ui_pair(label: [*]const u8, label_length: usize, value: [*]const u8, value_length: usize, label_width: i32, selected: bool) i32 {
    const open = openUi() orelse return no_element;
    const width: ?i32 = if (label_width > 0) label_width else null;
    return handle(open.pair(kept(label, label_length), kept(value, value_length), .{ .label_width = width, .selected = selected }));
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

/// dense comes last, so a C app that leaves it out of an initializer gets false, as here.
const ListOptions = extern struct { scroll_bar: bool, compact: bool, disabled: bool, dense: bool = false };
const ListItemWith = extern struct { entry: ListItem, value_color: i32, bitmap: ?*const Bitmap };
const TableColumn = extern struct { title: String, alignment: u32, color: i32 };
/// As many as a table has.
const max_columns = 16;
const max_rows = 64;
const max_cells = 512;
var table_columns: [max_columns]kit.ui.TableColumn = undefined;
var table_cells: [max_cells][]const u8 = undefined;
var table_rows: [max_rows][]const []const u8 = undefined;

fn optionsOf(options: ListOptions) kit.ui.ListOptions {
    return .{ .scroll_bar = options.scroll_bar, .compact = options.compact, .dense = options.dense, .disabled = options.disabled };
}

/// A row of the app's with a coloured value or a bitmap. The frame keeps a copy of the bitmap,
/// as it keeps text.
fn itemWith(open: *kit.Ui, from: ListItemWith) kit.ui.ListItem {
    var row = itemOf(from.entry);
    row.value_color = if (from.value_color < 0) null else enumOf(kit.Role, @intCast(from.value_color));
    if (from.bitmap) |given| row.bitmap = open.keep(kit.IconBitmap{ .rows = given.rows });
    return row;
}

/// How many of the rows given for a window are in view, and fit.
fn windowRows(state: kit.ListState, count: usize, total: usize) usize {
    const first = state.first(total);
    const in_view = if (state.rows == 0) total else @min(first + state.rows, total) - first;
    if (@min(count, in_view) > max_items) reachedHere(.list_rows, max_items);
    return @min(count, in_view, max_items);
}

export fn qubix_ui_list_with(state: *const ListState, list: [*]const ListItem, count: usize, options: ListOptions) i32 {
    return listWith(state, list, count, optionsOf(options));
}

export fn qubix_ui_list_window(state: *const ListState, shown: [*]const ListItem, count: usize, total: usize, options: ListOptions) i32 {
    const open = openUi() orelse return no_element;
    const zig_state = listStateOf(state);
    const used = windowRows(zig_state, count, total);
    for (items[0..used], shown[0..used]) |*item, from| item.* = itemOf(from);
    return handle(open.listWindow(&zig_state, items[0..used], total, optionsOf(options)));
}

export fn qubix_ui_list_window_with(state: *const ListState, shown: [*]const ListItemWith, count: usize, total: usize, options: ListOptions) i32 {
    const open = openUi() orelse return no_element;
    const zig_state = listStateOf(state);
    const used = windowRows(zig_state, count, total);
    for (items[0..used], shown[0..used]) |*item, from| item.* = itemWith(open, from);
    return handle(open.listWindow(&zig_state, items[0..used], total, optionsOf(options)));
}

export fn qubix_ui_list_dense(state: *const ListState, list: [*]const ListItem, count: usize, scroll_bar: bool, disabled: bool) i32 {
    return listWith(state, list, count, .{ .scroll_bar = scroll_bar, .dense = true, .disabled = disabled });
}
/// A row whose value has a colour role of its own, such as a status, and an icon read at run
/// time, as the Store shows apps.
export fn qubix_ui_list_row_with(item: ListItem, selected: bool, value_color: i32, bitmap: ?*const Bitmap) i32 {
    const open = openUi() orelse return no_element;
    return handle(open.listRow(itemWith(open, .{ .entry = item, .value_color = value_color, .bitmap = bitmap }), selected));
}

/// Tabs with a count after the name of each, such as the updates that wait.
export fn qubix_ui_tabs_with(state: *const TabsState, strings: [*]const String, counts: ?[*]const u32, count: usize, style: u32) i32 {
    const open = openUi() orelse return no_element;
    var labels: [max_labels][]const u8 = undefined;
    const used = labelsOf(strings, count, &labels);
    var shown: [max_labels]usize = @splat(0);
    if (counts) |given| for (shown[0..used.len], given[0..used.len]) |*into, from| {
        into.* = from;
    };
    const tabs = tabsStateOf(state);
    return handle(open.tabs(&tabs, used, .{ .style = enumOf(kit.ui.TabStyle, style) orelse .plain, .counts = shown[0..used.len] }));
}

export fn qubix_ui_table(columns: [*]const TableColumn, column_count: usize, cells: [*]const String, row_count: usize, selected: i32, compact: bool, disabled: bool) i32 {
    const open = openUi() orelse return no_element;
    if (column_count > max_columns or row_count > max_rows or row_count * column_count > max_cells) reachedHere(.table, max_cells);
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

const ChartGuide = extern struct { value: i32, label: OptionalString };
/// The fields after threshold may be left out of an initializer in C: 0 is the kit's default.
const ChartOptions = extern struct {
    low: i32,
    high: i32,
    cursor: i32,
    style: u32,
    disabled: bool,
    threshold: i32,
    gap: i32 = 0,
    unlit: u32 = 0,
    guides: ?[*]const ChartGuide = null,
    guide_count: usize = 0,
};

export fn qubix_ui_chart_with(values: [*]const i32, count: usize, options: ChartOptions) i32 {
    const open = openUi() orelse return no_element;
    var guides: [kit.ui.max_chart_guides]kit.ui.ChartGuide = undefined;
    const used = if (options.guides == null) 0 else @min(options.guide_count, guides.len);
    // The chart copies the labels.
    if (options.guides) |given| for (guides[0..used], given[0..used]) |*into, guide| {
        into.* = .{ .value = guide.value, .label = if (guide.label.text) |text| text[0..guide.label.length] else "" };
    };
    return handle(open.chart(values[0..count], .{
        .low = options.low,
        .high = options.high,
        .cursor = if (options.cursor < 0) null else @intCast(options.cursor),
        .threshold = if (options.threshold == kit.ui.missing_sample) null else options.threshold,
        .style = enumOf(kit.ui.ChartStyle, options.style) orelse .bars,
        .gap = if (options.gap == 0) .medium else .px(options.gap),
        .guides = guides[0..used],
        .unlit = enumOf(kit.Role, options.unlit) orelse .main,
        .disabled = options.disabled,
    }));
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
        const theme = themeOf(context.theme);
        const exported_context: Context = .{ .theme = &theme, .status = statusOf(context.status), .scale = @intCast(canvas.scale), .frame_size = canvas.frameSize() };
        if (view) |build| {
            // As the runtime does for a Zig app's view. A view may end the frame itself, and
            // then this end does nothing.
            canvas.clear(context.theme.background);
            qubix_ui_begin(canvas);
            build(&exported_context);
            qubix_ui_end();
            return;
        }
        qubix_app_render(canvas, &exported_context);
    }

    pub fn tickInterval(_: *const App) ?u32 {
        const interval = qubix_app_tick_interval();
        return if (interval < 0) null else @intCast(interval);
    }

    pub fn tick(_: *App, elapsed_ms: u32) kit.Action {
        return if (qubix_app_tick(elapsed_ms)) .quit else .none;
    }

    pub fn focused(_: *App, on: bool) void {
        qubix_app_focused(on);
    }
};

pub fn main(init: std.process.Init) !void {
    // Before the app starts, so that it can read its settings at once.
    process_io = init.io;
    environment = init.environ_map;
    zone = .load(init.io, init.environ_map);
    kit.example.load(init.io, init.environ_map);
    // After this, Zig no longer ignores SIGPIPE. A thread of the app that still writes to a program would end the app then.
    defer endApp();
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
        qubix_ui_title("Find", 4);
        qubix_ui_hint("Ent", 3, "Open", 4);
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
        ui.title("Find");
        ui.hint("Ent", "Open");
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

test "an image larger than the screen through the C interface reads only what is on it" {
    const canvas = &by_c;
    canvas.setScale(1);
    canvas.clear(.{ .r = 0, .g = 0, .b = 0 });
    // Only its first pixel is on the screen, and its bytes are more than an int32_t counts.
    qubix_image(canvas, .{ .x = kit.width - 1, .y = kit.height - 1, .w = 32_000, .h = 24_000 }, &.{ 10, 20, 30 });
    try std.testing.expectEqual(kit.Color{ .r = 10, .g = 20, .b = 30 }, canvas.pixels[kit.width * kit.height - 1]);
    try std.testing.expectEqual(kit.Color{ .r = 0, .g = 0, .b = 0 }, canvas.pixels[0]);
}

test "an app hears of its end once" {
    const Ending = struct {
        var count: u32 = 0;

        fn end() callconv(.c) void {
            count += 1;
        }
    };
    endApp();
    qubix_at_end(Ending.end);
    try std.testing.expectEqual(0, Ending.count);
    endApp();
    endApp();
    try std.testing.expectEqual(1, Ending.count);
}

test "a key keeps its modifiers and its repeat through the C interface" {
    for ([_][]const u8{ "key down shift+a", "key repeat ctrl+shift+tab", "key up fn+tab", "key down alt+f12", "key down sym+!" }) |line| {
        const event = (try kit.Event.parse(line)).key;
        try std.testing.expectEqual(event, eventOf(keyOf(event)).?);
    }
    // An app that gives no Shift, as one built before it existed, gives a plain key.
    try std.testing.expect(!eventOf(press('a')).?.shift);
    try std.testing.expect(!eventOf(press('!')).?.sym);
    try std.testing.expect(keyOf((try kit.Event.parse("key down sym+!")).key).sym);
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
    // Pages turn with M, stop at the last one while it is held, and leave the letters to a field.
    var pages = qubix_tabs_init();
    var held = press('m');
    held.repeat = true;
    try std.testing.expectEqual(0, qubix_tabs_key(&pages, press('m'), 3));
    try std.testing.expectEqual(0, qubix_tabs_key_with(&pages, press('m'), 3, true, true));
    for (0..4) |_| _ = qubix_tabs_key_with(&pages, held, 3, true, false);
    try std.testing.expectEqual(2, pages.selected);
    try std.testing.expectEqual(1, qubix_tabs_key_with(&pages, press('m'), 3, true, false));
    try std.testing.expectEqual(0, pages.selected);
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

/// Whether a struct of the header and one of this file have the same size, alignment and offsets.
fn sameLayout(comptime C: type, comptime Z: type) bool {
    if (@sizeOf(C) != @sizeOf(Z) or @alignOf(C) != @alignOf(Z)) return false;
    for (std.meta.fieldNames(Z)) |name| {
        if (!@hasField(C, name) or @offsetOf(C, name) != @offsetOf(Z, name)) return false;
        if (@sizeOf(@FieldType(C, name)) != @sizeOf(@FieldType(Z, name))) return false;
    }
    return std.meta.fieldNames(C).len == std.meta.fieldNames(Z).len;
}

/// Whether two functions take and give values of the same sizes.
fn sameSignature(comptime C: type, comptime Z: type) bool {
    const c = @typeInfo(C).@"fn";
    const z = @typeInfo(Z).@"fn";
    if (c.param_types.len != z.param_types.len) return false;
    for (c.param_types, z.param_types) |one, other| if (@sizeOf(one.?) != @sizeOf(other.?)) return false;
    return @sizeOf(c.return_type.?) == @sizeOf(z.return_type.?);
}

test "the structs, revision and callbacks of the header are those the kit reads" {
    const c = @import("qubix_h");
    // At compile time, so that a build of these tests for another target checks its layout too.
    comptime {
        for (.{
            .{ c.qubix_color, Color },                  .{ c.qubix_rect, Rect },                .{ c.qubix_theme, Theme },
            .{ c.qubix_status, Status },                .{ c.qubix_context, Context },          .{ c.qubix_key, Key },
            .{ c.qubix_hint, Hint },                    .{ c.qubix_date, Date },                .{ c.qubix_date_time, DateTime },
            .{ c.qubix_string, String },                .{ c.qubix_list_entry, ListItem },      .{ c.qubix_list_state, ListState },
            .{ c.qubix_tabs_state, TabsState },         .{ c.qubix_bitmap, Bitmap },            .{ c.qubix_list_options, ListOptions },
            .{ c.qubix_list_entry_with, ListItemWith }, .{ c.qubix_table_column, TableColumn }, .{ c.qubix_chart_options, ChartOptions },
            .{ c.qubix_screen, ScreenOf },              .{ c.qubix_range, Range },              .{ c.qubix_chart_guide, ChartGuide },
        }) |pair| if (!sameLayout(pair[0], pair[1])) @compileError(@typeName(pair[0]) ++ " differs from " ++ @typeName(pair[1]));
        for (.{
            .{ c.qubix_app_start, qubix_app_start },
            .{ c.qubix_app_handle_key, qubix_app_handle_key },
            .{ c.qubix_app_render, qubix_app_render },
            .{ c.qubix_app_tick_interval, qubix_app_tick_interval },
            .{ c.qubix_app_tick, qubix_app_tick },
            .{ c.qubix_app_focused, qubix_app_focused },
            .{ c.qubix_use_view, qubix_use_view },
            .{ c.qubix_at_end, qubix_at_end },
            .{ c.qubix_ui_screen, qubix_ui_screen },
        }) |pair| if (!sameSignature(@TypeOf(pair[0]), @TypeOf(pair[1]))) @compileError("a callback differs from the header");
        if (c.QUBIX_INTERFACE != interface) @compileError("QUBIX_INTERFACE is not the revision of c_app.zig");
    }
}

test "a screen through the C interface draws what a kit.Screen draws, with a form and a question" {
    const h = @import("qubix_h");
    const field_number = qubix_field_open(32, false);
    defer qubix_field_close(field_number);
    qubix_field_set_text(field_number, "Ada", 3);
    const field = fieldAt(field_number).?;
    for ([_]kit.BuiltInTheme{ .default, .orange }) |name| {
        const theme = name.load();
        frame = .{ .theme = &theme, .status = .{} };
        const answers = [_]String{ stringOf("Keep"), stringOf("Reset") };
        const modes = [_]String{ stringOf("Type"), stringOf("Mouse") };
        var focus = qubix_tabs_init();
        focus.selected = 1;
        const hints = [_]Hint{ .{ .key = "F/X", .key_length = 3, .action = "Field", .action_length = 5 }, .{ .key = "Esc", .key_length = 3, .action = "Back", .action_length = 4 } };
        const modal_hints = [_]Hint{.{ .key = "Esc", .key_length = 3, .action = "Keep", .action_length = 4 }};
        const status: Status = .{ .battery = 40, .charging = true, .wifi = 2, .hour = 9, .minute = 5, .year = 2026, .month = 12, .day = 21, .uptime = 3, .cap = 0, .plugged = true, .battery_unknown = false };
        const width = qubix_text_measure(1, "Brightness", 10);

        by_c.clear(theme.background);
        qubix_ui_begin(&by_c);
        const rows = qubix_element_gap(qubix_ui_column(), h.QUBIX_SPACE_SCREEN);
        const volume: Range = .{ .value = 70, .min = 0, .max = 100, .disabled = false };
        const parts: Range = .{ .value = 3, .min = 0, .max = 9, .disabled = true };
        _ = qubix_element_child(rows, qubix_ui_form_field("Volume", 6, width, qubix_ui_slider_value(&volume), true, false));
        _ = qubix_element_child(rows, qubix_ui_form_field("Brightness", 10, width, qubix_ui_stepper(&parts), false, true));
        _ = qubix_element_child(rows, qubix_ui_form_field("Mode", 4, width, qubix_ui_choice(&modes, modes.len, 1, false), false, false));
        _ = qubix_element_child(rows, qubix_ui_input_with(field_number, "~$", 2, false, true, false));
        qubix_ui_screen(&.{
            .title = .{ .text = "notes/2026/december/shopping.txt", .length = 32 },
            .title_keep = h.QUBIX_KEEP_END,
            .title_suffix = .{ .text = " EN", .length = 3 },
            .body = rows,
            .edge_to_edge = false,
            .hints = &hints,
            .hint_count = hints.len,
            .pages = 3,
            .page = 1,
            .focus = field_number,
            .modal = qubix_ui_dialog_box("Reset the count?", 16, &answers, answers.len, &focus, 1),
            .modal_hints = &modal_hints,
            .modal_hint_count = modal_hints.len,
            .notification = .{ .text = null, .length = 0 },
            .sheet_over = -1,
            .sheet_content = -1,
            .popover_beside = -1,
            .popover_content = -1,
            .status = &status,
        });
        qubix_ui_end();

        by_zig.clear(theme.background);
        var ui: kit.Ui = .begin(&by_zig, frame);
        const b = ui.builder();
        const zig_volume: kit.SliderState = .init(.{ .value = 70 });
        var zig_parts: kit.StepperState = .init(.{ .max = 9, .value = 3 });
        zig_parts.disabled = true;
        const zig_mode: kit.ChoiceState = .{ .labels = &.{ "Type", "Mouse" }, .value = 1 };
        const zig_focus: kit.TabsState = .{ .selected = 1 };
        ui.submit(.{
            .title = "notes/2026/december/shopping.txt",
            .title_fit = .{ .keep = .end, .suffix = " EN" },
            .body = b.column(.{
                kit.ui.forms.fieldRow(b, "Volume", width, kit.ui.forms.sliderWithValue(b, &zig_volume), true, false),
                kit.ui.forms.fieldRow(b, "Brightness", width, b.stepper(&zig_parts), false, true),
                kit.ui.forms.fieldRow(b, "Mode", width, b.choice(&zig_mode), false, false),
                b.inputWith(field, "~$", .{ .active = false, .invalid = true }),
            }).gap(.screen),
            .hints = kit.Hints.of(&.{ .{ .key = "F/X", .action = "Field" }, .{ .key = "Esc", .action = "Back" } }),
            .pages = .{ .count = 3, .current = 1 },
            .focus = field,
            .modal = .{ .content = b.dialogBoxWith("Reset the count?", &.{ "Keep", "Reset" }, &zig_focus, 1), .hints = kit.Hints.of(&.{.{ .key = "Esc", .action = "Keep" }}) },
            .status = fromStatus(status),
        });
        ui.end();
        try std.testing.expectEqualSlices(kit.Color, &by_zig.pixels, &by_c.pixels);
    }
}

test "a screen without a title fills the room of the bar, edge to edge, as in Zig" {
    const h = @import("qubix_h");
    const theme = kit.BuiltInTheme.default.load();
    frame = .{ .theme = &theme, .status = .{} };
    by_c.clear(theme.background);
    qubix_ui_begin(&by_c);
    const box = qubix_element_background(qubix_element_grow(qubix_ui_box()), h.QUBIX_ROLE_DISABLED);
    qubix_ui_screen(&.{
        .title = .{ .text = null, .length = 0 },
        .title_keep = h.QUBIX_KEEP_START,
        .title_suffix = .{ .text = null, .length = 0 },
        .body = box,
        .edge_to_edge = true,
        .hints = null,
        .hint_count = 0,
        .pages = 0,
        .page = 0,
        .focus = -1,
        .modal = -1,
        .modal_hints = null,
        .modal_hint_count = 0,
        .notification = .{ .text = "Saved", .length = 5 },
        .sheet_over = -1,
        .sheet_content = -1,
        .popover_beside = -1,
        .popover_content = -1,
        .status = null,
    });
    qubix_ui_end();

    by_zig.clear(theme.background);
    var ui: kit.Ui = .begin(&by_zig, frame);
    const b = ui.builder();
    ui.submit(.{ .body = b.box().grow().background(.disabled), .layout = .edge_to_edge, .notification = "Saved" });
    ui.end();
    try std.testing.expectEqualSlices(kit.Color, &by_zig.pixels, &by_c.pixels);
}

test "text kept in the frame lasts until it ends, and there is none outside a frame" {
    const theme = kit.BuiltInTheme.default.load();
    frame = .{ .theme = &theme, .status = .{} };
    var length: usize = 99;
    try std.testing.expectEqual(null, qubix_ui_keep("lost", 4, &length));
    try std.testing.expectEqual(0, length);
    by_c.clear(theme.background);
    qubix_ui_begin(&by_c);
    var buffer = "made in the view".*;
    const copy = qubix_ui_keep(&buffer, buffer.len, &length).?;
    buffer[0] = 'X';
    try std.testing.expectEqualStrings("made in the view", copy[0..length]);
    qubix_ui_end();
}

test "a binding's limit and the C interface's are reported, and the frame goes on" {
    const h = @import("qubix_h");
    const theme = kit.BuiltInTheme.default.load();
    frame = .{ .theme = &theme, .status = .{} };
    _ = kit.limits.take();
    by_c.clear(theme.background);
    qubix_ui_begin(&by_c);
    qubix_limit_reached(h.QUBIX_LIMIT_FORMATTED_TEXT, 128);
    var many: [max_labels + 1]String = @splat(stringOf("tab"));
    var focus = qubix_tabs_init();
    qubix_ui_add(qubix_ui_tabs(&focus, &many, many.len, 0));
    qubix_ui_end();
    const reached = kit.limits.take();
    try std.testing.expect(reached.contains(.formatted_text));
    try std.testing.expect(reached.contains(.labels));
}

test "the clipboard of the C interface is the kit's" {
    const io = std.testing.io;
    var directory = std.testing.tmpDir(.{});
    defer directory.cleanup();
    var folder: [1024]u8 = undefined;
    var map: std.process.Environ.Map = .init(std.testing.allocator);
    defer map.deinit();
    try map.put("QUBIX_HOME", folder[0..try directory.dir.realPathFile(io, ".", &folder)]);
    var buffer: [16]u8 = undefined;
    try std.testing.expect(!qubix_clipboard_write("text", 4));
    try std.testing.expectEqual(0, qubix_clipboard_read(&buffer, buffer.len));

    process_io = io;
    environment = &map;
    defer {
        process_io = null;
        environment = null;
    }
    try std.testing.expect(qubix_clipboard_write("text", 4));
    try std.testing.expectEqualStrings("text", buffer[0..qubix_clipboard_read(&buffer, buffer.len)]);
    try std.testing.expectEqualStrings("text", try kit.clipboard.read(io, &map, &buffer));
    // Refused: not UTF-8, and a buffer without room for all of it.
    try std.testing.expect(!qubix_clipboard_write("\xff", 1));
    try std.testing.expectEqual(0, qubix_clipboard_read(&buffer, 3));
    try std.testing.expect(qubix_clipboard_write(null, 0));
    try std.testing.expectEqual(0, qubix_clipboard_read(&buffer, buffer.len));
}

test "the help of a screen of the C interface lists its hints and the other keys" {
    const Screens = struct {
        var own = false;

        pub fn render(_: *const @This(), canvas: *kit.Canvas, context: kit.Context) void {
            frame = context;
            canvas.clear(context.theme.background);
            qubix_ui_begin(canvas);
            defer qubix_ui_end();
            qubix_ui_title("Notes", 5);
            qubix_ui_hint("Esc", 3, "Back", 4);
            // The app's own buffer is gone once the view returns.
            var action = "Save".*;
            const others = [_]Hint{
                .{ .key = "Ctrl+S", .key_length = 6, .action = &action, .action_length = action.len },
                .{ .key = "Tab", .key_length = 3, .action = "Next", .action_length = 4 },
            };
            qubix_ui_help(&others, others.len);
            qubix_ui_help(null, 0);
            action = "XXXX".*;
            if (own) qubix_ui_own_help();
        }

        pub fn handleKey(_: *const @This(), _: kit.KeyEvent) kit.Action {
            return .none;
        }
    };
    const Wanted = struct {
        pub fn view(_: *const @This(), ui: *kit.Ui) void {
            ui.title("Notes");
            ui.hint("Esc", "Back");
            ui.help(&.{ .{ .key = "Ctrl+S", .action = "Save" }, .{ .key = "Tab", .action = "Next" } });
        }
    };
    const theme = kit.BuiltInTheme.default.load();
    const context: kit.Context = .{ .theme = &theme, .status = .{} };
    const app: Screens = .{};
    var layer: kit.help.Layer = .{ .is_open = true };
    layer.draw(&app, &by_c, context);
    const same: Wanted = .{};
    layer.draw(&same, &by_zig, context);
    try std.testing.expect(layer.is_open);
    try std.testing.expectEqualSlices(kit.Color, &by_zig.pixels, &by_c.pixels);
    // A screen with a help of its own keeps the key.
    var held: kit.HeldKeys = .{};
    const help: kit.KeyEvent = .{ .key = .{ .named = .help }, .down = true };
    layer = .{};
    Screens.own = true;
    _ = layer.handleKey(&app, &held, held.filter(help).?, &by_c, context);
    try std.testing.expect(!layer.is_open);
    Screens.own = false;
    _ = layer.handleKey(&app, &held, held.filter(help).?, &by_c, context);
    try std.testing.expect(layer.is_open);
}

/// Whether the header gives a limit this value: "QUBIX_MAX_FIELDS = 16,".
fn headerSays(name: []const u8, number: usize) !bool {
    var buffer: [64]u8 = undefined;
    return std.mem.indexOf(u8, @embedFile("include/qubix.h"), try std.fmt.bufPrint(&buffer, "QUBIX_MAX_{s} = {d},", .{ name, number })) != null;
}

test "the limits in the header are those of the C interface" {
    try std.testing.expect(try headerSays("FIELDS", max_fields));
    try std.testing.expect(try headerSays("LABELS", max_labels));
    try std.testing.expect(try headerSays("LIST_ITEMS", max_items));
    try std.testing.expect(try headerSays("TABLE_ROWS", max_rows));
    try std.testing.expect(try headerSays("TABLE_CELLS", max_cells));
    try std.testing.expect(try headerSays("POLYGON_CORNERS", max_corners));
    try std.testing.expect(try headerSays("SPI", max_spi));
}

test "local time, the paths of files and SPI through the C interface" {
    try std.testing.expectEqual(DateTime{ .year = 2026, .month = 12, .day = 20, .hour = 12, .minute = 7, .second = 0 }, qubix_local_time(1_797_768_420));
    var buffer: [64]u8 = undefined;
    try std.testing.expectEqual(0, qubix_config_path("tree.conf", 9, &buffer, buffer.len));
    var name_length: usize = 9;
    try std.testing.expect(qubix_example_name(&name_length) == null and name_length == 0);
    qubix_example_done();
    var map: std.process.Environ.Map = .init(std.testing.allocator);
    defer map.deinit();
    try map.put("QUBIX_HOME", "/home/pi");
    environment = &map;
    defer environment = null;
    const length = qubix_config_path("tree.conf", 9, &buffer, buffer.len);
    try std.testing.expectEqualStrings("/home/pi/.config/qubix/tree.conf", buffer[0..length]);
    try std.testing.expectEqual(0, buffer[length]);
    try std.testing.expectEqualStrings("/home/pi/.local/state/qubix/scores", buffer[0..qubix_state_path("scores", 6, &buffer, buffer.len)]);
    // The path and its NUL must fit.
    try std.testing.expectEqual(0, qubix_config_path("tree.conf", 9, &buffer, 32));
    try std.testing.expect(mayUseHardware());
    try std.testing.expectEqual(-1, qubix_spi_open("/dev/qubix-no-such-spi", 22, 0, 1_000_000));
    var bytes: [2]u8 = .{ 1, 2 };
    try std.testing.expect(!qubix_spi_transfer(0, &bytes, &bytes, 2));
    try std.testing.expect(!qubix_spi_transfer(-1, &bytes, &bytes, 2));
    qubix_spi_close(9);
    try map.put("QUBIX_FRAMEBUFFER", "frame");
    try std.testing.expect(!mayUseHardware());
}

test "the status given to the Ui is kept whole" {
    const theme = kit.BuiltInTheme.default.load();
    frame = .{ .theme = &theme, .status = .{} };
    const given: Status = .{ .battery = 15, .charging = true, .wifi = 2, .hour = 9, .minute = 41, .year = 2027, .month = 3, .day = 14, .uptime = 75, .cap = 2, .plugged = true, .battery_unknown = true };
    try std.testing.expectEqual(given, statusOf(fromStatus(given)));
    var too_much = given;
    too_much.wifi = 9;
    too_much.cap = 7;
    try std.testing.expectEqual(4, fromStatus(too_much).wifi);
    try std.testing.expectEqual(.none, fromStatus(too_much).cap);
}

var seen_context: ?Context = null;

fn recordingView(context: *const Context) callconv(.c) void {
    seen_context = context.*;
    qubix_ui_title("view", 4);
}

test "a view gets the context of its frame" {
    const theme = kit.BuiltInTheme.orange.load();
    var app: App = .{};
    qubix_use_view(recordingView);
    defer qubix_use_view(null);
    app.render(&by_c, .{ .theme = &theme, .status = .{ .battery = 42, .uptime = 9 } });
    try std.testing.expectEqual(42, seen_context.?.status.battery);
    try std.testing.expectEqual(9, seen_context.?.status.uptime);
    try std.testing.expectEqual(by_c.scale, seen_context.?.scale);
    try std.testing.expectEqual(by_c.frameSize(), seen_context.?.frame_size);
}

test "padding on one side, one-sided borders, a bitmap and a pair through the C interface draw what the Ui draws" {
    // A frame of pixels around the edge of the icon.
    const rows = comptime rows: {
        var text: [24 * 25]u8 = undefined;
        for (0..24) |row| {
            for (0..24) |column| text[row * 25 + column] = if (row == 0 or row == 23 or column == 0 or column == 23) '#' else '.';
            text[row * 25 + 24] = '\n';
        }
        const final = text;
        break :rows &final;
    };
    for ([_]kit.BuiltInTheme{ .default, .orange }) |name| {
        const theme = name.load();
        frame = .{ .theme = &theme, .status = .{} };
        var bitmap: Bitmap = undefined;
        try std.testing.expect(!qubix_bitmap_parse("#", 1, &bitmap));
        try std.testing.expect(qubix_bitmap_parse(rows, rows.len, &bitmap));

        by_c.clear(theme.background);
        qubix_ui_begin(&by_c);
        qubix_ui_add(qubix_element_padding_left(qubix_element_padding_y(qubix_element_border_bottom(qubix_ui_text("Header", 6), 2), 4), 8));
        qubix_ui_add(qubix_element_padding_x(qubix_element_padding_top(qubix_element_border_top(qubix_ui_bitmap(&bitmap), 0), 2), 12));
        qubix_ui_add(qubix_element_padding_right(qubix_element_padding_bottom(qubix_ui_pair("Wi-Fi", 5, "3 of 4", 6, 80, true), 2), 4));
        qubix_ui_add(qubix_ui_pair("Cap", 3, "LoRa", 4, 0, false));
        qubix_ui_end();

        by_zig.clear(theme.background);
        var ui: kit.Ui = .begin(&by_zig, frame);
        const icon = try kit.IconBitmap.parse(rows);
        ui.add(.{
            ui.text("Header").borderBottom(.highlight).paddingY(.small).paddingLeft(.medium),
            ui.bitmap(&icon).borderTop(.main).paddingTop(.tiny).paddingX(.large),
            ui.pair("Wi-Fi", "3 of 4", .{ .label_width = 80, .selected = true }).paddingBottom(.tiny).paddingRight(.small),
            ui.pair("Cap", "LoRa", .{}),
        });
        ui.end();
        try std.testing.expectEqualSlices(kit.Color, &by_zig.pixels, &by_c.pixels);
    }
}

test "a list window through the C interface draws what a whole list draws" {
    for ([_]kit.BuiltInTheme{ .default, .orange }) |name| {
        const theme = name.load();
        frame = .{ .theme = &theme, .status = .{} };
        var names: [600][8]u8 = undefined;
        var whole: [600][]const u8 = undefined;
        for (&names, &whole, 0..) |*buffer, *label, index| label.* = try std.fmt.bufPrint(buffer, "row {d}", .{index});
        var state = qubix_list_init();
        state.rows = 4;
        state.selected = 557;
        const first = qubix_list_first(&state, whole.len);
        var shown: [4]ListItem = undefined;
        for (&shown, first..) |*item, index| item.* = .{ .label = stringOf(whole[index]), .value = stringOf(""), .icon = -1 };

        by_c.clear(theme.background);
        qubix_ui_begin(&by_c);
        qubix_ui_add(qubix_ui_list_window(&state, &shown, shown.len, whole.len, .{ .scroll_bar = true, .compact = false, .disabled = false }));
        qubix_ui_end();

        by_zig.clear(theme.background);
        var ui: kit.Ui = .begin(&by_zig, frame);
        const zig_state: kit.ListState = .{ .rows = 4, .selected = 557 };
        ui.add(ui.list(&zig_state, &whole, .{ .scroll_bar = true }));
        ui.end();
        try std.testing.expectEqualSlices(kit.Color, &by_zig.pixels, &by_c.pixels);
    }
}

test "a row with a coloured value and a bitmap, and tabs with a count, through the C interface" {
    for ([_]kit.BuiltInTheme{ .default, .orange }) |name| {
        const theme = name.load();
        frame = .{ .theme = &theme, .status = .{} };
        const bitmap: Bitmap = .{ .rows = @splat(0xf0f0f) };
        var focus = qubix_tabs_init();
        focus.selected = 2;
        const labels = [_]String{ stringOf("Browse"), stringOf("Installed"), stringOf("Updates") };
        const counts = [_]u32{ 0, 0, 3 };

        by_c.clear(theme.background);
        qubix_ui_begin(&by_c);
        qubix_ui_add(qubix_ui_tabs_with(&focus, &labels, &counts, labels.len, 0));
        qubix_ui_add(qubix_ui_list_row_with(.{ .label = stringOf("Pocket Timer"), .value = stringOf("Update"), .icon = -1 }, false, 2, &bitmap));
        qubix_ui_end();

        by_zig.clear(theme.background);
        var ui: kit.Ui = .begin(&by_zig, frame);
        const zig_focus: kit.TabsState = .{ .selected = 2 };
        const zig_bitmap: kit.IconBitmap = .{ .rows = bitmap.rows };
        ui.add(.{
            ui.tabs(&zig_focus, &.{ "Browse", "Installed", "Updates" }, .{ .counts = &.{ 0, 0, 3 } }),
            ui.listRow(.{ .label = "Pocket Timer", .value = "Update", .bitmap = &zig_bitmap, .value_color = .highlight }, false),
        });
        ui.end();
        try std.testing.expectEqualSlices(kit.Color, &by_zig.pixels, &by_c.pixels);
    }
}

test "a dense list through the C interface draws what the Ui draws" {
    const theme = kit.BuiltInTheme.default.load();
    frame = .{ .theme = &theme, .status = .{} };
    var state = qubix_list_init();
    state.selected = 1;
    const entries = [_]ListItem{ .{ .label = stringOf("Wi-Fi"), .value = stringOf("Row 1"), .icon = -1 }, .{ .label = stringOf("Mute"), .value = stringOf("Spare"), .icon = -1 } };

    by_c.clear(theme.background);
    qubix_ui_begin(&by_c);
    qubix_ui_add(qubix_ui_list_dense(&state, &entries, entries.len, false, false));
    qubix_ui_end();

    by_zig.clear(theme.background);
    var ui: kit.Ui = .begin(&by_zig, frame);
    ui.add(ui.list(&.{ .selected = 1 }, &[_]kit.ui.ListItem{ .{ .label = "Wi-Fi", .value = "Row 1" }, .{ .label = "Mute", .value = "Spare" } }, .{ .dense = true }));
    ui.end();
    try std.testing.expectEqualSlices(kit.Color, &by_zig.pixels, &by_c.pixels);
}

test "line heights, a point in a rect and a clamped list through the C interface are those of the kit" {
    for ([_]u32{ 0, 1, 2 }) |which| try std.testing.expectEqual(font(which).lineHeight(), qubix_line_height(which));
    try std.testing.expectEqual(13, qubix_line_height(1));
    const area: Rect = .{ .x = 10, .y = 20, .w = 30, .h = 40 };
    try std.testing.expect(qubix_rect_contains(area, 10, 20) and qubix_rect_contains(area, 39, 59));
    try std.testing.expect(!qubix_rect_contains(area, 40, 20) and !qubix_rect_contains(area, 10, 60) and !qubix_rect_contains(area, 9, 30));
    var state = qubix_list_init();
    state.selected = 7;
    qubix_list_clamp(&state, 3);
    try std.testing.expectEqual(2, state.selected);
    qubix_list_clamp(&state, 0);
    try std.testing.expectEqual(0, state.selected);
}

test "a list that gets shorter and longer again through the C interface shows the rows that it does in Zig" {
    var state = qubix_list_init();
    state.rows = 3;
    state.scroll = @backingInt(kit.ListState.Scroll.as_needed);
    state.top = 12;
    state.selected = 14;
    var list: kit.ListState = .{ .rows = 3, .scroll = .as_needed, .top = 12, .selected = 14 };
    for ([_]usize{ 18, 5, 18, 1, 0, 18 }) |count| {
        qubix_list_clamp(&state, count);
        list.clamp(count);
        try std.testing.expectEqual(list.selected, state.selected);
        try std.testing.expectEqual(list.top, state.top);
        try std.testing.expectEqual(list.first(18), qubix_list_first(&state, 18));
    }
}

test "every date that comes through the C interface can be printed" {
    var buffer: [12]u8 = undefined;
    var length: usize = 0;
    for ([_]u32{ 0, 2_932_896, 2_932_897, 2_932_906, std.math.maxInt(u32) }) |days| {
        const date = qubix_date_from_days(days);
        const printed = buffer[0..qubix_date_print(date, &buffer)];
        try std.testing.expectEqualStrings(if (days == 0) "Jan 1, 1970" else "Dec 31, 9999", printed);
        const name = qubix_date_weekday(date, &length);
        try std.testing.expectEqualStrings(if (days == 0) "Thursday" else "Friday", name[0..length]);
    }
    const zeros: Date = .{ .year = 0, .month = 0, .day = 0 };
    try std.testing.expectEqualStrings("Jan 1, 1970", buffer[0..qubix_date_print(zeros, &buffer)]);
    const name = qubix_date_weekday(zeros, &length);
    try std.testing.expectEqualStrings("Thursday", name[0..length]);
    try std.testing.expectEqual(1970, fromStatus(std.mem.zeroes(Status)).date.year);
    for ([_]i64{ std.math.minInt(i64), -1, std.math.maxInt(i64) }) |seconds| {
        const local = qubix_local_time(seconds);
        try std.testing.expectEqual(@as(u16, if (seconds < 0) 1970 else 9999), local.year);
    }
}

test "a list moved by a page through the C interface stops at its ends, as ListState.moveBy does" {
    const h = @import("qubix_h");
    var state = qubix_list_init();
    state.rows = 4;
    try std.testing.expectEqual(@as(u32, h.QUBIX_LIST_SELECT), qubix_list_move_by(&state, 4, 10));
    try std.testing.expectEqual(4, state.selected);
    try std.testing.expectEqual(1, state.top);
    try std.testing.expectEqual(@as(u32, h.QUBIX_LIST_SELECT), qubix_list_move_by(&state, 100, 10));
    try std.testing.expectEqual(9, state.selected);
    try std.testing.expectEqual(6, state.top);
    try std.testing.expectEqual(@as(u32, h.QUBIX_LIST_NONE), qubix_list_move_by(&state, 1, 10));
    try std.testing.expectEqual(@as(u32, h.QUBIX_LIST_SELECT), qubix_list_move_by(&state, -20, 10));
    try std.testing.expectEqual(0, state.selected);
    try std.testing.expectEqual(@as(u32, h.QUBIX_LIST_NONE), qubix_list_move_by(&state, 1, 0));
}

test "a list window with coloured values, bitmaps and dense rows through the C interface draws what the Ui draws" {
    for ([_]kit.BuiltInTheme{ .default, .orange }) |name| {
        const theme = name.load();
        frame = .{ .theme = &theme, .status = .{} };
        const bitmap: Bitmap = .{ .rows = @splat(0xf0f0f) };
        var state = qubix_list_init();
        state.selected = 1;
        const entries = [_]ListItemWith{
            .{ .entry = .{ .label = stringOf("Pocket Timer"), .value = stringOf("Update"), .icon = -1 }, .value_color = 2, .bitmap = &bitmap },
            .{ .entry = .{ .label = stringOf("Files"), .value = stringOf("1.2"), .icon = 1 }, .value_color = -1, .bitmap = null },
        };
        const dense = [_]ListItemWith{
            .{ .entry = .{ .label = stringOf("Wi-Fi"), .value = stringOf("on"), .icon = -1 }, .value_color = 2, .bitmap = null },
            .{ .entry = .{ .label = stringOf("Mute"), .value = stringOf("off"), .icon = -1 }, .value_color = -1, .bitmap = null },
        };

        by_c.clear(theme.background);
        qubix_ui_begin(&by_c);
        qubix_ui_add(qubix_ui_list_window_with(&state, &entries, entries.len, entries.len, .{ .scroll_bar = false, .compact = false, .disabled = false, .dense = false }));
        qubix_ui_add(qubix_ui_list_window_with(&state, &dense, dense.len, dense.len, .{ .scroll_bar = false, .compact = true, .disabled = false, .dense = true }));
        qubix_ui_end();

        by_zig.clear(theme.background);
        var ui: kit.Ui = .begin(&by_zig, frame);
        const zig_bitmap: kit.IconBitmap = .{ .rows = bitmap.rows };
        const zig_state: kit.ListState = .{ .selected = 1 };
        ui.add(.{
            ui.list(&zig_state, &[_]kit.ui.ListItem{
                .{ .label = "Pocket Timer", .value = "Update", .bitmap = &zig_bitmap, .value_color = .highlight },
                .{ .label = "Files", .value = "1.2", .icon = .files },
            }, .{}),
            ui.list(&zig_state, &[_]kit.ui.ListItem{ .{ .label = "Wi-Fi", .value = "on", .value_color = .highlight }, .{ .label = "Mute", .value = "off" } }, .{ .dense = true }),
        });
        ui.end();
        try std.testing.expectEqualSlices(kit.Color, &by_zig.pixels, &by_c.pixels);
    }
}

test "boxes of an app's own take the selected look through the C interface" {
    for ([_]kit.BuiltInTheme{ .default, .orange }) |name| {
        const theme = name.load();
        frame = .{ .theme = &theme, .status = .{} };
        by_c.clear(theme.background);
        qubix_ui_begin(&by_c);
        const text_role: u32 = @backingInt(kit.Role.text);
        const time = qubix_element_color(qubix_ui_text("0:12", 4), qubix_ui_selected_role(true, text_role));
        qubix_ui_add(qubix_element_child(qubix_element_height(qubix_element_selectable(qubix_ui_row(), true), 26), time));
        qubix_ui_add(qubix_element_selectable(qubix_ui_text("plain", 5), false));
        qubix_ui_add(qubix_element_child(qubix_ui_row(), qubix_element_selectable_tile(qubix_element_center(qubix_element_width(qubix_element_height(qubix_ui_box(), 62), 102)), true)));
        qubix_ui_add(qubix_element_selectable_tile(qubix_ui_box(), false));
        try std.testing.expectEqual(text_role, qubix_ui_selected_role(false, text_role));
        qubix_ui_end();

        by_zig.clear(theme.background);
        var ui: kit.Ui = .begin(&by_zig, frame);
        ui.add(.{
            ui.selectable(ui.row().height(26), true).child(ui.text("0:12").color(ui.selectedRole(true, .text))),
            ui.selectable(ui.text("plain"), false),
            ui.row().child(ui.selectableTile(ui.box().size(102, 62).center(), true)),
            ui.selectableTile(ui.box(), false),
        });
        ui.end();
        try std.testing.expectEqualSlices(kit.Color, &by_zig.pixels, &by_c.pixels);
    }
}

test "a chart with another gap, colour and guide lines through the C interface draws what the Ui draws" {
    const values = [_]i32{ -62, -58, -71, -45 };
    const guides = [_]ChartGuide{
        .{ .value = -50, .label = .{ .text = "-50", .length = 3 } },  .{ .value = -70, .label = .{ .text = null, .length = 0 } },
        .{ .value = -40, .label = .{ .text = "a", .length = 1 } },    .{ .value = -80, .label = .{ .text = "b", .length = 1 } },
        .{ .value = -60, .label = .{ .text = "past", .length = 4 } },
    };
    const theme = kit.BuiltInTheme.default.load();
    frame = .{ .theme = &theme, .status = .{} };
    by_c.clear(theme.background);
    qubix_ui_begin(&by_c);
    qubix_ui_add(qubix_ui_chart_with(&values, values.len, .{ .low = -80, .high = -40, .cursor = -1, .style = 0, .disabled = false, .threshold = -50, .gap = 2, .unlit = 6, .guides = &guides, .guide_count = guides.len }));
    // Left out, the options after threshold are those of qubix_ui_chart.
    qubix_ui_add(qubix_ui_chart_with(&values, values.len, .{ .low = -80, .high = -40, .cursor = 1, .style = 0, .disabled = false, .threshold = kit.ui.missing_sample }));
    qubix_ui_end();

    by_zig.clear(theme.background);
    var ui: kit.Ui = .begin(&by_zig, frame);
    ui.add(.{
        ui.chart(&values, .{ .low = -80, .high = -40, .threshold = -50, .gap = .tiny, .unlit = .icon, .guides = &.{
            .{ .value = -50, .label = "-50" }, .{ .value = -70 }, .{ .value = -40, .label = "a" }, .{ .value = -80, .label = "b" },
        } }),
        ui.chart(&values, .{ .low = -80, .high = -40, .cursor = 1 }),
    });
    ui.end();
    try std.testing.expectEqualSlices(kit.Color, &by_zig.pixels, &by_c.pixels);
}

test "a chart with gaps and a threshold through the C interface draws what the Ui draws" {
    const missing = kit.ui.missing_sample;
    const values = [_]i32{ -62, missing, -71, -45, missing, -49 };
    for ([_]kit.BuiltInTheme{ .default, .orange }) |name| {
        const theme = name.load();
        frame = .{ .theme = &theme, .status = .{} };
        by_c.clear(theme.background);
        qubix_ui_begin(&by_c);
        qubix_ui_add(qubix_ui_chart_with(&values, values.len, .{ .low = -80, .high = -40, .cursor = 2, .style = 0, .disabled = false, .threshold = -50 }));
        qubix_ui_add(qubix_ui_chart_with(&values, values.len, .{ .low = -80, .high = -40, .cursor = -1, .style = 1, .disabled = false, .threshold = missing }));
        qubix_ui_add(qubix_ui_chart(&values, values.len, -80, -40, -1, 0, true));
        qubix_ui_end();

        by_zig.clear(theme.background);
        var ui: kit.Ui = .begin(&by_zig, frame);
        ui.add(.{
            ui.chart(&values, .{ .low = -80, .high = -40, .cursor = 2, .threshold = -50 }),
            ui.chart(&values, .{ .low = -80, .high = -40, .style = .points }),
            ui.chart(&values, .{ .low = -80, .high = -40, .disabled = true }),
        });
        ui.end();
        try std.testing.expectEqualSlices(kit.Color, &by_zig.pixels, &by_c.pixels);
    }
}
