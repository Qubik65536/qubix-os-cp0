//! Run the launcher and the Zig template's catalogue for the browser pages. The catalogue page
//! runs the app itself, demos and all, so the browser shows what the native catalogue does.
const kit = @import("kit");
const System = @import("launcher").System;
const app = @import("catalogue");
const std = @import("std");

const Mode = enum(u32) { launcher = 0, grid = 1, search = 3, bars = 8, form = 10 };
var system: System = .{};
// As in the runtime: the keys that are down, and the help that Fn+H opens.
var system_held: kit.HeldKeys = .{};
var system_help: kit.help.Layer = .{};
var canvas: kit.Canvas = .{};
var frame: [kit.max_frame_size]u8 = undefined;
var data: [2048]u8 = undefined;
var env: kit.Environment = undefined;
export fn input() [*]u8 {
    return &data;
}
export fn start() void {
    system = .{};
    system_held = .{};
    system_help = .{};
    env = kit.Environment.init();
    env.status = .{ .clock = .{ 14, 7 }, .battery = 82, .wifi = 3, .date = .{ .year = 2026, .month = 12, .day = 18 }, .uptime = 192 };
}
export fn event(len: usize) void {
    const e = kit.Event.parse(data[0..len]) catch return;
    env.apply(e);
    // The page has no settings file, and Search shows the theme that is set.
    if (e == .theme) system.values.theme = e.theme;
    if (e != .key) return;
    const key = system_held.filter(e.key) orelse return;
    _ = system_help.handleKey(&system, &system_held, key, &canvas, env.context());
}
export fn wait(ms: u32) void {
    system.tick(ms);
}
// Let the tour follow the launcher's real input focus, including both unlock steps.
const View = enum(u32) { home, search, app, locked, ready, all };
export fn view() View {
    if (system.lock) |lock| return if (lock.is_ready) .ready else .locked;
    return switch (system.screen) {
        .home => .home,
        .all => .all,
        .search => .search,
        .app => .app,
    };
}
export fn homePage() usize {
    return system.home.place.page;
}
export fn homeSelection() usize {
    return system.home.place.slot;
}
/// What the keys do on Home, in the order that tour.js names them.
export fn homeMode() u32 {
    return switch (system.home.mode) {
        .tiles => 0,
        .menu => 1,
        .favourite => 2,
        .moving => 3,
        .reset => 4,
    };
}
/// The selected entry of the menu of a tile.
export fn homeEntry() usize {
    return system.home.menu.selected;
}
var icon_set: u32 = 0;

/// 0 borrows app icons. 3 is the tour's topic grid.
export fn setIconSet(set: u32) void {
    icon_set = set;
}

fn encode(c: *kit.Canvas) [*]u8 {
    c.encodeRgb565(frame[0..c.frameSize()]);
    return &frame;
}

export fn paint(scale: u32, mode: Mode, selected: u32, len: usize) [*]u8 {
    canvas.setScale(scale);
    const t = &env.theme;
    const c = &canvas;
    var lines = std.mem.splitScalar(u8, data[0..len], '\n');
    if (mode == .launcher) {
        system_help.draw(&system, c, env.context());
        return encode(c);
    }
    c.clear(t.background);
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
    kit.widgets.drawHintBar(c, t, h[0..n], null);
    const icons = switch (icon_set) {
        3 => [_]kit.Icon{ .home, .keyboard, .apps, .share, .sensors, .tools },
        else => [_]kit.Icon{ .settings, .keyboard, .files, .messages, .gps, .terminal },
    };
    if (mode == .grid) {
        for (icons, 0..) |ic, i| {
            kit.widgets.drawTile(c, t, .{ .x = 4 + 105 * @as(i32, @intCast(i % 3)), .y = 22 + 66 * @as(i32, @intCast(i / 3)), .w = 102, .h = 62 }, ic, lines.next() orelse "", selected == i);
        }
    }
    if (mode == .search) {
        kit.widgets.drawTextField(c, t, .{ .x = 4, .y = 22, .w = 312, .h = 23 }, "~$", lines.next() orelse "");
        for (0..4) |i| {
            const label = lines.next() orelse break;
            if (label.len == 0) break;
            kit.widgets.drawListItem(c, t, .{ .x = 4, .y = 48 + 26 * @as(i32, @intCast(i)), .w = 312, .h = 26 }, if (icon_set == 0) icons[i] else null, label, i == selected);
        }
    }
    if (mode == .form) kit.widgets.drawTextField(c, t, .{ .x = 4, .y = 54, .w = 312, .h = 23 }, "~$", lines.next() orelse "");
    return encode(c);
}

// The catalogue app, as the native one runs it: keys, time, device events and frames.
var catalogue: app.Catalogue = .{};
var catalogue_held: kit.HeldKeys = .{};
var catalogue_help: kit.help.Layer = .{};
const demos = app.demos.all;

/// Starts the catalogue over, with every demo as it starts.
export fn appStart() void {
    catalogue = .{};
    catalogue_held = .{};
    catalogue_help = .{};
    for (demos) |entry| entry.reset();
}

/// A line of the event protocol: a key goes to the catalogue, anything else to the device
/// state, as the runtime does. Esc on the grid would quit; the page has nothing to quit to.
export fn appEvent(len: usize) void {
    const e = kit.Event.parse(data[0..len]) catch return;
    switch (e) {
        .key => |pressed| {
            const key = catalogue_held.filter(pressed) orelse return;
            _ = catalogue_help.handleKey(&catalogue, &catalogue_held, key, &canvas, env.context());
        },
        .tick => |ms| catalogue.tick(ms),
        else => env.apply(e),
    }
}

/// Milliseconds until the catalogue wants a tick, or -1 while it rests.
export fn appInterval() i32 {
    const interval = catalogue.tickInterval() orelse return -1;
    return @intCast(@min(interval, std.math.maxInt(i32)));
}

export fn appPaint(scale: u32) [*]u8 {
    canvas.setScale(scale);
    catalogue_help.draw(&catalogue, &canvas, env.context());
    return encode(&canvas);
}

/// Opens a demo as its list would, for a link: Esc goes back to its list.
export fn appOpen(index: usize) void {
    if (index >= demos.len) return;
    catalogue_help = .{};
    catalogue.show(index);
}

/// Puts one demo back as it starts, for a run that starts the same each time.
export fn appReset(index: usize) void {
    if (index < demos.len) demos[index].reset();
}

/// What is in front: -1 for the catalogue's own screens, or the open demo's index, plus 1000
/// while its guide shows.
export fn appShowing() i32 {
    if (catalogue.screen != .demo) return -1;
    return @as(i32, @intCast(catalogue.open)) + @as(i32, if (catalogue.guide) 1000 else 0);
}

export fn entryCount() usize {
    return demos.len;
}

/// The source of a demo in each language. Every catalogue names its files after the Zig one,
/// except that OCaml's List is list_screen.ml, because list.ml would hide OCaml's List module.
fn sources(file: []const u8, buffer: []u8) []const u8 {
    const ocaml = if (std.mem.eql(u8, file, "list")) "list_screen" else file;
    return std.fmt.bufPrint(buffer, "templates/zig/src/demos/{s}.zig\ttemplates/cpp/src/demos/{s}.cpp\ttemplates/rust/src/demos/{s}.rs\ttemplates/ocaml/src/demos/{s}.ml", .{ file, file, file, ocaml }) catch "";
}

/// Writes one entry of the index as lines: name, category, kind, its label, the public names
/// and the other terms (each tab-separated), use, keys, result, the sources in Zig, C++, Rust and
/// OCaml (tab-separated) and the states. Returns the length.
export fn entryInfo(index: usize) usize {
    const entry = demos[index];
    var writer: std.Io.Writer = .fixed(&data);
    var paths: [512]u8 = undefined;
    writer.print("{s}\n{s}\n{t}\n{s}\n", .{ entry.info.name, entry.info.category.title(), entry.info.kind, entry.info.kind.label() }) catch return 0;
    for (entry.info.api, 0..) |name, at| writer.print("{s}{s}", .{ if (at > 0) "\t" else "", name }) catch return 0;
    writer.writeByte('\n') catch return 0;
    for (entry.info.terms, 0..) |term, at| writer.print("{s}{s}", .{ if (at > 0) "\t" else "", term }) catch return 0;
    writer.print("\n{s}\n{s}\n{s}\n{s}\n", .{ entry.info.use, entry.info.keys, entry.info.result, sources(entry.file, &paths) }) catch return 0;
    for (entry.states, 0..) |state, at| writer.print("{s}{s}", .{ if (at > 0) "\t" else "", state }) catch return 0;
    return writer.end;
}

/// The demos that the catalogue's search finds for the query in the input buffer, best first,
/// as one byte each.
export fn appSearch(len: usize) usize {
    var found: [demos.len]usize = undefined;
    const result = app.search(data[0..@min(len, app.max_query)], &found);
    for (result, 0..) |index, at| data[at] = @intCast(index);
    return result.len;
}
