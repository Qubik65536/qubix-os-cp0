//! Behaviour checks of Counter, Tools and the two forms: keys as the emulator sends them, and the
//! hints the bar shows after them.
const std = @import("std");
const kit = @import("kit");
const App = @import("app.zig").App;
const Contact = @import("screens/contact.zig").Contact;
const Counter = @import("screens/counter.zig").Counter;
const Preferences = @import("screens/preferences.zig").Preferences;
const Stopwatch = @import("screens/stopwatch.zig").Stopwatch;
const expect = std.testing.expect;

fn send(app: anytype, line: []const u8) !kit.Action {
    const event = try kit.Event.parse(line);
    return app.handleKey(event.key);
}

fn tap(app: anytype, comptime key: []const u8) !void {
    try expect(try send(app, "key down " ++ key) == .none);
    try expect(try send(app, "key up " ++ key) == .none);
}

fn typeText(app: anytype, comptime text: []const u8) !void {
    inline for (text) |character| try tap(app, &.{character});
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
    const counter = app.navigation.screen(.counter);
    try expect(try send(&app, "key down enter") == .none);
    try expect(try send(&app, "key repeat enter") == .none);
    try expect(try send(&app, "key up enter") == .none);
    try expect(app.navigation.current == .counter and counter.question == null);

    try tap(&app, "c");
    try tap(&app, "ctrl+c");
    try expect(counter.parts.count.value == 8);
    try tap(&app, "enter");
    try tap(&app, "esc");
    try expect(app.navigation.current == .counter and counter.question == null);
    try tap(&app, "esc");
    try expect(app.navigation.current == null and app.menu.selected == 0);
    try tap(&app, "enter");
    try expect(counter.parts.count.value == 8);

    try expect(try send(&app, "key down enter") == .none);
    try expect(try send(&app, "key repeat enter") == .none);
    try expect(try send(&app, "key up enter") == .none);
    try expect(counter.question != null and counter.parts.count.value == 8);
    try tap(&app, "c");
    try tap(&app, "enter");
    try expect(counter.question == null and counter.parts.count.value == 0);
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

test "Esc closes the question, then goes back to the menu, then ends Tools" {
    var app: App = .{};
    try tap(&app, "enter");
    try tap(&app, "enter");
    try tap(&app, "esc");
    try expect(app.navigation.current == .counter);
    try tap(&app, "esc");
    try expect(app.navigation.current == null);
    try expect(try send(&app, "key down esc") == .back);
}

test "two counters in Tools keep their own counts" {
    var app: App = .{};
    try tap(&app, "enter");
    try tap(&app, "c");
    try tap(&app, "esc");
    try tap(&app, "x");
    try tap(&app, "enter");
    try expect(app.navigation.current == .second_counter and app.navigation.screen(.second_counter).parts.count.value == 7);
    try tap(&app, "esc");
    try tap(&app, "f");
    try tap(&app, "enter");
    try expect(app.navigation.current == .counter and app.navigation.screen(.counter).parts.count.value == 8);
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
    const inventory = app.navigation.screen(.inventory);
    try expect(app.navigation.current == .inventory and inventory.selected == 1);
    try expect(inventory.rows[0].count.value == 13);
    try expect(inventory.rows[1].count.value == 6);
    try expect(app.navigation.screen(.counter).parts.count.value == 7);
    try expectHints(&app, "F/X Select Z - C + Esc Back");
}

test "the stopwatch pauses on leaving, keeps its time, and its hint follows" {
    var app: App = .{};
    for (0..3) |_| try tap(&app, "x");
    try tap(&app, "enter");
    try expectHints(&app, "Ent Start Esc Back");
    try tap(&app, "enter");
    try expectHints(&app, "Ent Pause Esc Back");
    try expect(app.tickInterval() == 100);
    _ = app.tick(350);
    try tap(&app, "esc");
    // The menu asks for no time.
    try expect(app.tickInterval() == null);
    _ = app.tick(500);
    try tap(&app, "enter");
    const stopwatch = app.navigation.screen(.stopwatch);
    try expect(!stopwatch.running and stopwatch.elapsed_ms == 350);
    try expectHints(&app, "Ent Start Esc Back");
    try tap(&app, "esc");
    try expectHints(&app, "F/X Select Ent Open Esc Quit");
}

test "the question's hints replace the counter's, which come back when it closes" {
    var counter: Counter = .{};
    try expectHints(&counter, "Z - C + Ent Reset Esc Back");
    try tap(&counter, "enter");
    try expectHints(&counter, "Z/C Move Ent Choose Esc Keep");
    try tap(&counter, "esc");
    try expectHints(&counter, "Z - C + Ent Reset Esc Back");
    try expect(counter.parts.count.value == 7);
}

test "Reset on Space instead of Enter: the hint names Space, and Enter does nothing" {
    var counter: Counter = .{ .keys = Counter.default_keys.remap(.reset, .space) };
    try expectHints(&counter, "Z - C + Spc Reset Esc Back");
    try tap(&counter, "enter");
    try expect(counter.question == null);
    try tap(&counter, "space");
    try expect(counter.question != null);
}

test "a shorter label changes the hint and leaves the key" {
    var counter: Counter = .{ .keys = Counter.default_keys.relabel(.reset, "Zero") };
    try expectHints(&counter, "Z - C + Ent Zero Esc Back");
    try tap(&counter, "enter");
    try expect(counter.question != null);
}

test "two sliders in one form: X moves the focus, C changes Brightness, and the hints follow" {
    var preferences: Preferences = .{};
    try expectHints(&preferences, "F/X Field Z - C + Esc Back");
    try tap(&preferences, "x");
    try tap(&preferences, "c");
    try expect(preferences.controls.value(.brightness) == 45 and preferences.controls.value(.volume) == 70);
    try expect(preferences.pending_brightness == 45 and preferences.pending_volume == null);
    try tap(&preferences, "f");
    try tap(&preferences, "z");
    try tap(&preferences, "ctrl+c");
    try expect(preferences.pending_volume == 60 and preferences.pending_brightness == 45);
    try expect(try send(&preferences, "key down esc") == .back);
}

test "Brightness at 95: the first C reports one change to 100, the second none" {
    var preferences: Preferences = .{};
    preferences.controls.control(.brightness).value = 95;
    try tap(&preferences, "x");
    try tap(&preferences, "c");
    try expect(preferences.pending_brightness == 100);
    preferences.pending_brightness = null;
    try tap(&preferences, "c");
    try expect(preferences.pending_brightness == null and preferences.controls.value(.brightness) == 100);
}

test "a contact: a missing name and an unknown city are refused, then it is saved after the question" {
    var contact: Contact = .{};
    try expectHints(&contact, "Fn+F/X Field Ent Save Esc Back");
    try tap(&contact, "enter");
    try expect(contact.problem != null and contact.form.focus == .name and contact.form.invalid.contains(.name));
    try typeText(&contact, "Ana");
    try expect(contact.problem == null and !contact.form.invalid.contains(.name));
    try tap(&contact, "down");
    try typeText(&contact, "l");
    try tap(&contact, "enter");
    // Three cities start with L.
    try expect(contact.form.focus == .city and contact.form.invalid.contains(.city));
    try typeText(&contact, "is");
    try tap(&contact, "enter");
    try expect(contact.question != null and std.mem.eql(u8, contact.form.value(.city), "Lisbon"));
    try expectHints(&contact, "Z/C Move Ent Choose Esc Edit");
    // Save is selected first, but Esc keeps the form as it is.
    try tap(&contact, "esc");
    try expect(contact.question == null and contact.saved == 0 and std.mem.eql(u8, contact.form.value(.name), "Ana"));
    try tap(&contact, "enter");
    try tap(&contact, "enter");
    try expect(contact.saved == 1 and contact.form.value(.name).len == 0);
}

test "a contact in Chinese: Pinyin spells the city, and Esc drops a word before it leaves" {
    var contact: Contact = .{};
    try typeText(&contact, "Li");
    try tap(&contact, "down");
    try tap(&contact, "ctrl+space");
    try expectHints(&contact, "Fn+F/X Field Ent Save Esc Back");
    try typeText(&contact, "beijing");
    try expect(contact.form.controlConst(.city).isComposing());
    // While a word is spelled its hints replace the screen's, and Esc only drops it.
    var buffer: [128]u8 = undefined;
    try expect(std.mem.indexOf(u8, try hintsOf(&contact, &buffer), "Save") == null);
    try tap(&contact, "esc");
    try expect(contact.form.value(.city).len == 0);
    try typeText(&contact, "beijing");
    try tap(&contact, "space");
    try expect(std.mem.eql(u8, contact.form.value(.city), "北京"));
    try tap(&contact, "enter");
    try expect(contact.question != null);
    try tap(&contact, "enter");
    try expect(contact.saved == 1);
}

/// A screen with a command that ends the whole app, wherever it is open.
const Quitter = struct {
    const keys = kit.Bindings(enum { quit, back }).init(.{
        .quit = .press('q', "Quit"),
        .back = .press(.esc, "Back"),
    });

    pub fn handleKey(_: *Quitter, event: kit.KeyEvent) kit.Action {
        return switch (keys.match(event) orelse return .none) {
            .quit => .quit,
            .back => .back,
        };
    }

    pub fn view(_: *const Quitter, b: kit.Builder) kit.Screen {
        return .{ .title = "Quitter", .body = b.text("Q ends the app."), .hints = keys.hints() };
    }
};

/// An app with a home of its own: it opens its pages by name and owns a recording that goes on
/// while a page is open, on its own clock.
const Recorder = struct {
    const Pages = kit.Navigation(.{
        .stopwatch = kit.page("Stopwatch", Stopwatch),
        .quitter = kit.page("Quitter", Quitter),
    });

    pages: Pages = .{},
    recorded_ms: u32 = 0,

    pub fn handleKey(self: *Recorder, event: kit.KeyEvent) kit.Action {
        if (self.pages.handleKey(event)) |action| return action;
        if (event.phase() != .press) return .none;
        if (event.is(.enter)) self.pages.open(.stopwatch);
        if (event.key == .character and event.key.character == 'q') self.pages.open(.quitter);
        if (event.is(.esc)) return .back;
        return .none;
    }

    pub fn tickInterval(self: *const Recorder) ?u32 {
        const page = self.pages.tickInterval() orelse return 250;
        return @min(page, 250);
    }

    pub fn tick(self: *Recorder, elapsed_ms: u32) kit.Action {
        self.recorded_ms += elapsed_ms;
        return self.pages.tick(elapsed_ms);
    }

    pub fn view(self: *const Recorder, b: kit.Builder) kit.Screen {
        return self.pages.view(b) orelse .{ .title = "Recorder", .body = b.textf("{d} ms Recorded", .{self.recorded_ms}) };
    }
};

test "a home of the app's own: its recording goes on while the stopwatch is open and after" {
    var app: Recorder = .{};
    try tap(&app, "enter");
    try tap(&app, "enter");
    _ = app.tick(350);
    try tap(&app, "esc");
    _ = app.tick(500);
    try expect(app.recorded_ms == 850 and app.pages.screen(.stopwatch).elapsed_ms == 350);
    try expect(app.tickInterval() == 250);
}

test "quit from an open page ends the app; back returns home" {
    var app: Recorder = .{};
    try tap(&app, "q");
    try expect(app.pages.current == .quitter);
    try tap(&app, "esc");
    try expect(app.pages.current == null);
    try tap(&app, "q");
    try expect(try send(&app, "key down q") == .quit);
}

/// A screen that sounds while Space is down, and writes down what it hears.
const Tone = struct {
    heard: [8]u8 = undefined,
    count: usize = 0,

    fn hear(self: *Tone, what: u8) void {
        self.heard[self.count] = what;
        self.count += 1;
    }

    pub fn handleKey(self: *Tone, event: kit.KeyEvent) kit.Action {
        if (event.is(.esc) and event.down) return .back;
        if (event.is(.space)) self.hear(if (event.down) '+' else '-');
        return .none;
    }

    pub fn view(_: *const Tone, b: kit.Builder) kit.Screen {
        return .{ .title = "Tone", .body = b.text("Hold Space.") };
    }

    pub fn focused(self: *Tone, on: bool) void {
        self.hear(if (on) 'f' else 'o');
    }
};

test "the open page of a menu gets its releases, and hears that the app left the front" {
    var app: kit.MenuApp("Tones", .{ .tone = kit.page("Tone", Tone), .counter = kit.page("Counter", Counter) }) = .{};
    const tone = app.navigation.screen(.tone);
    // A closed page hears nothing.
    app.focused(false);
    app.focused(true);
    try expect(tone.count == 0);
    try tap(&app, "enter");
    _ = try send(&app, "key down space");
    app.focused(false);
    app.focused(true);
    // The release came with the change, so one that arrives late isn't the page's.
    _ = try send(&app, "key up space");
    try std.testing.expectEqualStrings("+-of", tone.heard[0..tone.count]);
    try tap(&app, "space");
    try std.testing.expectEqualStrings("+-of+-", tone.heard[0..tone.count]);
    try expect(try send(&app, "key down esc") == .none);
    app.focused(false);
    try expect(tone.count == 6);
    // A page without focused only gets the releases.
    try tap(&app, "x");
    try tap(&app, "enter");
    app.focused(false);
    try expect(app.navigation.current == .counter);
}

test "a page opened over another gives it its releases, and gets no key that is down" {
    const Pages = kit.Navigation(.{ .first = kit.page("First", Tone), .second = kit.page("Second", Tone) });
    for ([_]Pages.Id{ .second, .first }) |next| {
        var pages: Pages = .{};
        const first = pages.screen(.first);
        const second = pages.screen(.second);
        const space: kit.KeyEvent = .{ .key = .{ .named = .space }, .down = true };
        var again = space;
        again.repeat = true;
        var release = space;
        release.down = false;
        pages.open(.first);
        _ = pages.handleKey(space);
        pages.open(next);
        try expect(pages.current == next);
        try std.testing.expectEqualStrings("+-", first.heard[0..first.count]);
        // The key is still down, and comes up later. Neither page hears more of it.
        _ = pages.handleKey(again);
        _ = pages.handleKey(release);
        pages.close();
        try std.testing.expectEqualStrings("+-", first.heard[0..first.count]);
        try expect(second.count == 0);
        // A new press is the open page's.
        pages.open(next);
        _ = pages.handleKey(space);
        try expect(pages.screen(.first).count + pages.screen(.second).count == 3);
    }
}

test "every screen of Tools fits in a small part of the frame's storage" {
    var app: App = .{};
    var buffer: [128]u8 = undefined;
    const Id = App.Pages.Id;
    for ([_]?Id{ null, .counter, .inventory, .stopwatch, .preferences, .contact }) |id| {
        app.navigation.current = id;
        _ = try hintsOf(&app, &buffer);
        try expect(frame.used <= 160 and frame.count <= 32);
    }
    app.navigation.current = .counter;
    try tap(&app, "enter");
    _ = try hintsOf(&app, &buffer);
    try expect(frame.used <= 160 and frame.count <= 32);
}
