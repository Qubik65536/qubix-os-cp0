//! Render launcher screens and shared kit widgets for the browser catalogue.
const kit = @import("kit");
const System = @import("launcher").System;
const std = @import("std");

const Mode = enum(u32) { launcher = 0, grid = 1, list = 2, search = 3, fonts = 5, wallpaper = 6, bars = 8, arithmetic = 9, form = 10 };
var system: System = .{};
var canvas: kit.Canvas = .{};
var frame: [kit.max_frame_size]u8 = undefined;
var data: [2048]u8 = undefined;
var env: kit.Environment = undefined;
export fn input() [*]u8 {
    return &data;
}
export fn start() void {
    system = .{};
    env = kit.Environment.init();
    env.status = .{ .clock = .{ 14, 7 }, .battery = 82, .wifi = 3, .date = .{ .year = 2026, .month = 12, .day = 18 }, .uptime = 192 };
}
export fn event(len: usize) void {
    const e = kit.Event.parse(data[0..len]) catch return;
    env.apply(e);
    if (e == .key) _ = system.handleKey(e.key);
}
export fn wait(ms: u32) void {
    system.tick(ms);
}
// Let the tour follow the launcher's real input focus, including both unlock steps.
const View = enum(u32) { home, search, app, locked, ready };
export fn view() View {
    if (system.lock) |lock| return if (lock.is_ready) .ready else .locked;
    return switch (system.screen) {
        .home => .home,
        .search => .search,
        .app => .app,
    };
}
export fn homePage() usize {
    return system.home.group;
}
export fn homeSelection() usize {
    return system.home.selected;
}
// Number shortcuts are a sketch. Open the sample app without moving the cursor.
export fn previewTile(page: usize, index: usize) void {
    const counts = [_]usize{ 6, 4 };
    if (view() != .home or page >= counts.len or index >= counts[page]) return;
    const previous = system.home;
    defer system.home = previous;
    system.home = .{ .group = page, .selected = index };
    _ = system.handleKey(.{ .key = .{ .named = .enter }, .down = true });
}
var grid_pages: ?kit.widgets.PageIndicator = null;
var icon_set: u32 = 0;

/// 0 borrows app icons. 1 and 2 are the catalogue's kit and component pages, whose
/// lists show names only. 3 is the tour's topic grid.
export fn setIconSet(set: u32) void {
    icon_set = set;
}

/// Shows page dots under the next grid, as on Home. A count below two hides them.
export fn setPages(count: usize, current: usize) void {
    grid_pages = if (count > 1) .{ .count = count, .current = current } else null;
}

export fn paint(scale: u32, mode: Mode, selected: u32, len: usize) [*]u8 {
    canvas.setScale(scale);
    const t = &env.theme;
    const c = &canvas;
    var lines = std.mem.splitScalar(u8, data[0..len], '\n');
    if (mode == .launcher) system.render(c, env.context()) else {
        c.clear(t.background);
        kit.wallpaper.drawDots(c, t);
        const title = lines.next() orelse "";
        kit.widgets.drawTitleBar(c, t, title, env.status);
        var h: [6]kit.widgets.Hint = undefined;
        var n: usize = 0;
        var fields = std.mem.tokenizeScalar(u8, lines.next() orelse "", '|');
        while (fields.next()) |key| {
            if (n == h.len) break;
            h[n] = .{ .key = key, .action = fields.next() orelse break };
            n += 1;
        }
        kit.widgets.drawHintBar(c, t, h[0..n], if (mode == .grid) grid_pages else null);
        const icons = switch (icon_set) {
            1 => [_]kit.Icon{ .widgets, .keyboard, .drawing, .style, .runtime, .recipes },
            2 => [_]kit.Icon{ .actions, .fields, .navigation, .feedback, .views, .data },
            3 => [_]kit.Icon{ .home, .keyboard, .apps, .share, .sensors, .tools },
            else => [_]kit.Icon{ .settings, .keyboard, .files, .messages, .gps, .terminal },
        };
        if (mode == .grid) {
            for (icons, 0..) |ic, i| {
                kit.widgets.drawTile(c, t, .{ .x = 4 + 105 * @as(i32, @intCast(i % 3)), .y = 22 + 66 * @as(i32, @intCast(i / 3)), .w = 102, .h = 62 }, ic, lines.next() orelse "", selected == i);
            }
        }
        if (mode == .list or mode == .search) {
            if (mode == .search) kit.widgets.drawTextField(c, t, .{ .x = 4, .y = 22, .w = 312, .h = 23 }, "~$", lines.next() orelse "");
            for (0..if (mode == .search) @as(usize, 4) else 5) |i| {
                const label = lines.next() orelse break;
                if (label.len == 0) break;
                kit.widgets.drawListItem(c, t, .{ .x = 4, .y = (if (mode == .search) @as(i32, 48) else 22) + 26 * @as(i32, @intCast(i)), .w = 312, .h = 26 }, if (icon_set == 0) icons[i] else null, label, i == selected);
            }
        }
        if (mode == .arithmetic or mode == .form) kit.widgets.drawTextField(c, t, .{ .x = 4, .y = if (mode == .arithmetic) 29 else 54, .w = 312, .h = 23 }, "~$", lines.next() orelse "");
        if (mode == .fonts) {
            const font = ([_]@TypeOf(kit.mono){ kit.small, kit.mono, kit.clock })[selected];
            const sample = "14:07";
            font.draw(c, @divTrunc(320 - font.measure(sample), 2), 58, sample, t.name);
            kit.mono.draw(c, 80, 110, lines.next() orelse "", t.text);
        }
        if (mode == .wallpaper and selected == 0) kit.wallpaper.draw(c, t, kit.widgets.content);
    }
    c.encodeRgb565(frame[0..c.frameSize()]);
    return &frame;
}
// Separate demo state keeps help and catalogue navigation from changing the selection.
var pages: [2]System = .{ .{}, .{} };
export fn loadPage(index: usize, reset: bool) void {
    if (reset) {
        pages[index] = .{};
        if (index == 1) _ = pages[index].handleKey(.{ .key = .{ .named = .space }, .down = true });
    }
    system = pages[index];
}
export fn savePage(index: usize) u32 {
    pages[index] = system;
    return switch (system.screen) {
        .home => 0,
        .search => 1,
        .app => 2,
    };
}
export fn isApp() bool {
    return system.screen == .app;
}
