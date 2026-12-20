//! The main program of an app written in C++, Rust or OCaml. The kit runs the app and calls
//! the five qubix_app_ functions; the app draws with the exported functions below and keeps
//! its text fields here. include/qubix.h declares both sides.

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

const App = struct {
    pub fn handleKey(_: *App, event: kit.KeyEvent) kit.Action {
        return if (qubix_app_handle_key(keyOf(event))) .quit else .none;
    }

    pub fn render(_: *const App, canvas: *kit.Canvas, context: kit.Context) void {
        frame = context;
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

pub fn main(init: std.process.Init) !void {
    qubix_app_start();
    var app: App = .{};
    try kit.run(init, &app);
}
