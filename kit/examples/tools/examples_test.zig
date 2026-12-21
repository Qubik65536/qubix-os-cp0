//! Behaviour checks of Counter and Tools: keys as the emulator sends them, and the hints the
//! bar shows after them.
const std = @import("std");
const kit = @import("kit");
const App = @import("app.zig").App;
const Counter = @import("screens/counter.zig").Counter;
const expect = std.testing.expect;

fn send(app: anytype, line: []const u8) !kit.Action {
    const event = try kit.Event.parse(line);
    return app.handleKey(event.key);
}

fn tap(app: anytype, comptime key: []const u8) !void {
    try expect(try send(app, "key down " ++ key) == .none);
    try expect(try send(app, "key up " ++ key) == .none);
}

// Too large for the stack.
var canvas: kit.Canvas = .{};
var frame: kit.Ui = undefined;
var theme: kit.Theme = undefined;

/// Draws a screen as the runtime would, and gives the hints of its bar as "key action" pairs.
fn hintsOf(subject: anytype, buffer: []u8) ![]const u8 {
    theme = kit.BuiltInTheme.default.load();
    canvas.clear(theme.background);
    frame = .begin(&canvas, .{ .theme = &theme, .status = .{} });
    kit.ui.build(&frame, subject);
    frame.end();
    try std.testing.expectEqual(null, frame.problem);
    var length: usize = 0;
    for (frame.fittingHints()) |hint| {
        const written = try std.fmt.bufPrint(buffer[length..], "{s}{s} {s}", .{ if (length > 0) " " else "", hint.key, hint.action });
        length += written.len;
    }
    return buffer[0..length];
}

fn expectHints(subject: anytype, expected: []const u8) !void {
    var buffer: [128]u8 = undefined;
    try std.testing.expectEqualStrings(expected, try hintsOf(subject, &buffer));
}

test "the standalone counter goes back on a fresh Esc, which ends it at the root" {
    var counter: Counter = .{};
    try tap(&counter, "c");
    try expect(counter.parts.count.value == 8);
    try expect(try send(&counter, "key repeat esc") == .none);
    try expect(try send(&counter, "key down esc") == .back);
}

test "a repeat cannot cross a screen or a question" {
    var app: App = .{};
    try expect(try send(&app, "key down enter") == .none);
    try expect(try send(&app, "key repeat enter") == .none);
    try expect(try send(&app, "key up enter") == .none);
    try expect(app.route == .counter and app.counter.question == null);

    try tap(&app, "c");
    try tap(&app, "ctrl+c");
    try expect(app.counter.parts.count.value == 8);
    try tap(&app, "enter");
    try tap(&app, "esc");
    try expect(app.route == .counter and app.counter.question == null);
    try tap(&app, "esc");
    try expect(app.route == .home and app.menu.selected == 0);
    try tap(&app, "enter");
    try expect(app.counter.parts.count.value == 8);

    try expect(try send(&app, "key down enter") == .none);
    try expect(try send(&app, "key repeat enter") == .none);
    try expect(try send(&app, "key up enter") == .none);
    try expect(app.counter.question != null and app.counter.parts.count.value == 8);
    try tap(&app, "c");
    try tap(&app, "enter");
    try expect(app.counter.question == null and app.counter.parts.count.value == 0);
}

test "a C held when the question opens doesn't move its answer" {
    var counter: Counter = .{};
    try expect(try send(&counter, "key down c") == .none);
    try tap(&counter, "enter");
    try expect(try send(&counter, "key repeat c") == .none);
    try expect(try send(&counter, "key up c") == .none);
    try tap(&counter, "enter");
    try expect(counter.question == null and counter.parts.count.value == 8);
}

test "two counters in Tools keep their own counts" {
    var app: App = .{};
    try tap(&app, "enter");
    try tap(&app, "c");
    try tap(&app, "esc");
    try tap(&app, "x");
    try tap(&app, "enter");
    try expect(app.route == .second_counter and app.second_counter.parts.count.value == 7);
    try tap(&app, "esc");
    try tap(&app, "f");
    try tap(&app, "enter");
    try expect(app.route == .counter and app.counter.parts.count.value == 8);
}

test "two rows and the menu keep their own selections" {
    var app: App = .{};
    try tap(&app, "x");
    try tap(&app, "x");
    try tap(&app, "enter");
    try tap(&app, "c");
    try tap(&app, "x");
    try tap(&app, "z");
    try tap(&app, "esc");
    try expect(app.menu.selected == 2);
    try tap(&app, "enter");
    try expect(app.route == .inventory and app.inventory.selected == 1);
    try expect(app.inventory.rows[0].count.value == 13);
    try expect(app.inventory.rows[1].count.value == 6);
    try expect(app.counter.parts.count.value == 7);
    try expectHints(&app, "f/x select z - c + esc back");
}

test "the stopwatch pauses on leaving, keeps its time, and its hint follows" {
    var app: App = .{};
    for (0..3) |_| try tap(&app, "x");
    try tap(&app, "enter");
    try expectHints(&app, "ent start esc back");
    try tap(&app, "enter");
    try expectHints(&app, "ent pause esc back");
    try expect(app.tickInterval() == 100);
    app.tick(350);
    try tap(&app, "esc");
    try expect(app.tickInterval() == null);
    app.tick(500);
    try tap(&app, "enter");
    try expect(!app.stopwatch.running and app.stopwatch.elapsed_ms == 350);
    try expectHints(&app, "ent start esc back");
    try tap(&app, "esc");
    try expect(try send(&app, "key down esc") == .quit);
}

test "the question's hints replace the counter's, which come back when it closes" {
    var counter: Counter = .{};
    try expectHints(&counter, "z - c + ent reset esc back");
    try tap(&counter, "enter");
    try expectHints(&counter, "z/c move ent choose esc keep");
    try tap(&counter, "esc");
    try expectHints(&counter, "z - c + ent reset esc back");
    try expect(counter.parts.count.value == 7);
}

test "Reset on Space instead of Enter: the hint names Space, and Enter does nothing" {
    var counter: Counter = .{ .keys = Counter.default_keys.remap(.reset, .space) };
    try expectHints(&counter, "z - c + spc reset esc back");
    try tap(&counter, "enter");
    try expect(counter.question == null);
    try tap(&counter, "space");
    try expect(counter.question != null);
}

test "a shorter label changes the hint and leaves the key" {
    var counter: Counter = .{ .keys = Counter.default_keys.relabel(.reset, "zero") };
    try expectHints(&counter, "z - c + ent zero esc back");
    try tap(&counter, "enter");
    try expect(counter.question != null);
}

test "every screen of Tools fits in a small part of the frame's storage" {
    var app: App = .{};
    var buffer: [128]u8 = undefined;
    for (std.enums.values(App.Route)) |route| {
        app.route = route;
        _ = try hintsOf(&app, &buffer);
        try expect(frame.used <= 64 and frame.count <= 16);
    }
    app.route = .counter;
    try tap(&app, "enter");
    _ = try hintsOf(&app, &buffer);
    try expect(frame.used <= 64 and frame.count <= 16);
}
