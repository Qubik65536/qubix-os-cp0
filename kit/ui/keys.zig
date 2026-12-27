//! Keys: the movement keys of the device as one small enum, and the state of lists and tabs,
//! which keep their selection and answer their own keys.
//!
//! The device has no arrow keys. They are printed on F, X, Z and C, and Fn with those letters
//! gives the arrows. So a screen without a text field moves with the plain letters, and one
//! with a field moves only with the arrows, because there the letters type.
//!
//! Lists and tabs take their keys from bindings, which give their hints too, so an app can
//! remap a key or change its hint. They leave keys with Ctrl, Alt, Shift, Sym or Fn to the
//! app's shortcuts. Moving repeats while a key is held; Enter and Esc act only on a fresh
//! press, so a held Enter opens one row. Tabs that are pages turn with L and M too, as on Home.

const std = @import("std");
const events = @import("../event.zig");
const bindings = @import("bindings.zig");

const KeyEvent = events.KeyEvent;
const Hints = bindings.Hints;

pub const Nav = enum { up, down, left, right, enter, back };

fn arrow(event: KeyEvent) ?Nav {
    if (event.key != .named) return null;
    return switch (event.key.named) {
        .up => .up,
        .down => .down,
        .left => .left,
        .right => .right,
        .enter => .enter,
        .esc => .back,
        else => null,
    };
}

/// F, X, Z and C or the arrows, Enter and Esc, whether the key goes down or up. Modifiers are
/// not looked at: an app that gives Ctrl+C a job of its own checks for it first.
pub fn nav(event: KeyEvent) ?Nav {
    return switch (event.key) {
        .named => arrow(event),
        .character => |character| switch (character) {
            'f' => .up,
            'x' => .down,
            'z' => .left,
            'c' => .right,
            else => null,
        },
    };
}

/// L and M turn pages. Page Up and Page Down are printed on them, and Fn gives those.
const page_letters: TabsState.Keys = TabsState.Keys.init(.{
    .previous = .repeatable('l', ""),
    .next = .repeatable('m', ""),
}).group(.previous, .next, "Page");
const page_named: TabsState.Keys = page_letters.remap(.previous, .pgup).remap(.next, .pgdn);

/// Whether a key turns to the next page or to the one before: L and M, or Page Up and Page Down.
/// Modifiers are not looked at, as in nav.
pub fn pageForward(event: KeyEvent) ?bool {
    for ([_]*const TabsState.Keys{ &page_letters, &page_named }) |keys| {
        if (keys.get(.previous).key.matches(event.key)) return false;
        if (keys.get(.next).key.matches(event.key)) return true;
    }
    return null;
}

/// The selection of a list of rows, one under the other, and the rows in view. The app passes
/// the number of rows with each key, so a list that a filter shortens never has a selection
/// past its end.
pub const ListState = struct {
    selected: usize = 0,
    /// How many rows show at once. The list scrolls to keep the selection among them. 0 shows
    /// every row.
    rows: usize = 0,
    scroll: Scroll = .last_row,
    /// The first row in view, which scroll = .as_needed keeps between keys.
    top: usize = 0,
    /// Up at the top goes to the bottom, and down at the bottom to the top.
    wrap: bool = false,
    /// A text field takes the letters, so only the arrows move.
    typing: bool = false,
    /// The keys of the list and their hints.
    keys: Keys = default_keys,

    pub const Keys = bindings.Bindings(enum { up, down, open, back });

    /// F/X or the arrows move, Enter opens and Esc goes back: "f/x select", "ent open" and
    /// "esc back".
    pub const default_keys: Keys = Keys.init(.{
        .up = .repeatable(.up, ""),
        .down = .repeatable(.down, ""),
        .open = .press(.enter, "Open"),
        .back = .press(.esc, "Back"),
    }).group(.up, .down, "Select");

    pub const Scroll = enum {
        /// Once the list scrolls, the selection is on the last row in view, as on Home and in
        /// Search.
        last_row,
        /// The view moves only as far as it must to keep the selection in it.
        as_needed,
    };

    pub const Event = union(enum) {
        /// The selection moved to this row.
        select: usize,
        /// Enter, on this row.
        confirm: usize,
        /// Esc.
        cancel,
    };

    /// Keeps the selection on a list of this many rows, and in view.
    pub fn clamp(self: *ListState, count: usize) void {
        self.selected = @min(self.selected, count -| 1);
        self.top = self.first(count);
    }

    /// Back to the first row, at the top, as when the query of a search changes. The rows,
    /// the keys and how the list scrolls stay.
    pub fn reset(self: *ListState) void {
        self.selected = 0;
        self.top = 0;
    }

    /// Moves the selection by a number of rows, such as a page of them, stopping at the first
    /// and the last row. Null when it was there already.
    pub fn moveBy(self: *ListState, steps: isize, count: usize) ?Event {
        self.clamp(count);
        if (count == 0) return null;
        const target: usize = @intCast(std.math.clamp(@as(isize, @intCast(self.selected)) +| steps, 0, @as(isize, @intCast(count - 1))));
        if (target == self.selected) return null;
        self.selected = target;
        self.top = self.first(count);
        return .{ .select = target };
    }

    /// The first row in view, in a list of count rows.
    pub fn first(self: *const ListState, count: usize) usize {
        if (self.rows == 0) return 0;
        const selected = @min(self.selected, count -| 1);
        const top = switch (self.scroll) {
            .last_row => (selected + 1) -| self.rows,
            .as_needed => if (selected < self.top)
                selected
            else if (selected >= self.top + self.rows)
                selected + 1 - self.rows
            else
                self.top,
        };
        // A list that got shorter shows as many rows as it can.
        return @min(top, count -| self.rows);
    }

    /// The keys in use: where a text field has the letters, the arrows alone.
    fn active(self: *const ListState) Keys {
        return if (self.typing) self.keys.arrowsOnly() else self.keys;
    }

    pub fn handleKey(self: *ListState, event: KeyEvent, count: usize) ?Event {
        self.clamp(count);
        defer self.top = self.first(count);
        switch (self.active().match(event) orelse return null) {
            .up => {
                if (self.selected > 0) {
                    self.selected -= 1;
                } else if (self.wrap and count > 1) {
                    self.selected = count - 1;
                } else return null;
                return .{ .select = self.selected };
            },
            .down => {
                if (self.selected + 1 < count) {
                    self.selected += 1;
                } else if (self.wrap and count > 1) {
                    self.selected = 0;
                } else return null;
                return .{ .select = self.selected };
            },
            .open => return if (count > 0) .{ .confirm = self.selected } else null,
            .back => return .cancel,
        }
    }

    /// The hints of the keys that do something in a list of count rows: none to move or open
    /// in an empty one.
    pub fn hints(self: *const ListState, count: usize) Hints {
        var shown = self.active();
        if (count < 2) shown = shown.relabel(.up, "");
        if (count == 0) shown = shown.relabel(.open, "");
        return shown.hints();
    }
};

/// The chosen one of a few options side by side, such as tabs, the pages of a screen or the states
/// of a demo.
pub const TabsState = struct {
    selected: usize = 0,
    /// Past the last comes the first again.
    wrap: bool = true,
    /// F/X and up/down move, for options one above the other. Otherwise Z/C and left/right.
    vertical: bool = false,
    /// Shown muted. Keys don't change it, but say why.
    disabled: bool = false,
    /// The options are pages, which turn as on Home: L and M turn them too, with Fn or without.
    /// A held key stops at the first and the last page, so nobody runs past the end, and a new
    /// press goes round.
    pages: bool = false,
    /// A text field takes the letters, so only the arrows, Page Up and Page Down move.
    typing: bool = false,
    /// The keys that choose, Z/C or with vertical F/X, and their hint.
    keys: Keys = default_keys,

    const Turn = enum { previous, next };
    pub const Keys = bindings.Bindings(Turn);

    pub const default_keys: Keys = Keys.init(.{
        .previous = .repeatable(.left, ""),
        .next = .repeatable(.right, ""),
    }).group(.previous, .next, "Switch");

    pub const Event = union(enum) {
        select: usize,
        /// A key would have changed the tab, but the tabs are disabled.
        disabled,
    };

    fn move(self: *TabsState, forward: bool, around: bool, count: usize) ?Event {
        if (count == 0) return null;
        if (self.disabled) return .disabled;
        if (forward) {
            if (self.selected + 1 < count) self.selected += 1 else if (around) self.selected = 0 else return null;
        } else {
            if (self.selected > 0) self.selected -= 1 else if (around) self.selected = count - 1 else return null;
        }
        return .{ .select = self.selected };
    }

    /// The next tab, as Ctrl+Tab gives in Editor.
    pub fn next(self: *TabsState, count: usize) ?Event {
        self.selected = @min(self.selected, count -| 1);
        return self.move(true, self.wrap, count);
    }

    /// The keys in use: options one above the other move with F/X, and where a text field has the
    /// letters, the arrows alone.
    fn active(self: *const TabsState) Keys {
        const keys = if (self.vertical) self.keys.remap(.previous, .up).remap(.next, .down) else self.keys;
        return if (self.typing) keys.arrowsOnly() else keys;
    }

    /// What L, M, Page Up or Page Down does, where the options are pages.
    fn turned(self: *const TabsState, event: KeyEvent) ?Turn {
        if (!self.pages) return null;
        return page_named.match(event) orelse if (self.typing) null else page_letters.match(event);
    }

    pub fn handleKey(self: *TabsState, event: KeyEvent, count: usize) ?Event {
        self.selected = @min(self.selected, count -| 1);
        const to = self.active().match(event) orelse self.turned(event) orelse return null;
        return self.move(to == .next, self.wrap and !(self.pages and event.repeat), count);
    }

    /// The hints of the keys that choose, and none while they can't.
    pub fn hints(self: *const TabsState, count: usize) Hints {
        if (self.disabled or count < 2) return .{};
        const own = self.active().hints();
        if (!self.pages) return own;
        return own.concat(if (self.typing) page_named.hints() else page_letters.hints());
    }
};

fn press(key: events.Key) KeyEvent {
    return .{ .key = key, .down = true };
}

const letter_x = press(.{ .character = 'x' });
const arrow_down = press(.{ .named = .down });

test "letters move only where they don't type" {
    try std.testing.expectEqual(Nav.down, nav(letter_x).?);
    try std.testing.expectEqual(null, nav(press(.{ .character = 'X' })));
    var typing: ListState = .{ .typing = true };
    try std.testing.expectEqual(null, typing.handleKey(letter_x, 3));
    try std.testing.expectEqual(ListState.Event{ .select = 1 }, typing.handleKey(arrow_down, 3).?);
}

test "a list scrolls to the last row, or only as far as it must" {
    var list: ListState = .{ .rows = 3 };
    for (0..4) |_| _ = list.handleKey(letter_x, 10);
    try std.testing.expectEqual(2, list.first(10));
    _ = list.handleKey(press(.{ .character = 'f' }), 10);
    try std.testing.expectEqual(1, list.first(10));
    var steady: ListState = .{ .rows = 3, .scroll = .as_needed };
    for (0..4) |_| _ = steady.handleKey(letter_x, 10);
    try std.testing.expectEqual(2, steady.first(10));
    // Up stays in view, so the view stays.
    _ = steady.handleKey(press(.{ .character = 'f' }), 10);
    try std.testing.expectEqual(2, steady.first(10));
    // A filter that leaves four rows shows the last three.
    steady.selected = 3;
    try std.testing.expectEqual(1, steady.first(4));
}

test "a list stops at its ends, or wraps" {
    var list: ListState = .{};
    try std.testing.expectEqual(null, list.handleKey(press(.{ .named = .up }), 3));
    _ = list.handleKey(letter_x, 3);
    _ = list.handleKey(letter_x, 3);
    try std.testing.expectEqual(null, list.handleKey(letter_x, 3));
    try std.testing.expectEqual(2, list.selected);
    list.wrap = true;
    try std.testing.expectEqual(ListState.Event{ .select = 0 }, list.handleKey(letter_x, 3).?);
    try std.testing.expectEqual(ListState.Event{ .confirm = 0 }, list.handleKey(press(.{ .named = .enter }), 3).?);
    try std.testing.expectEqual(null, list.handleKey(press(.{ .named = .enter }), 0));
    try std.testing.expectEqual(ListState.Event.cancel, list.handleKey(press(.{ .named = .esc }), 3).?);
}

test "random keys keep the selection on the list and in view" {
    var prng: std.Random.DefaultPrng = .init(7);
    const random = prng.random();
    for (0..200) |_| {
        const rows = 1 + random.uintLessThan(usize, 6);
        var list: ListState = .{ .rows = rows, .wrap = random.boolean(), .typing = random.boolean(), .scroll = random.enumValue(ListState.Scroll) };
        var count = random.uintLessThan(usize, 20);
        for (0..200) |_| {
            if (random.uintLessThan(u8, 10) == 0) count = random.uintLessThan(usize, 20);
            const keys = [_]events.Key{ .{ .named = .up }, .{ .named = .down }, .{ .character = 'f' }, .{ .character = 'x' }, .{ .named = .enter } };
            _ = list.handleKey(press(keys[random.uintLessThan(usize, keys.len)]), count);
            try std.testing.expect(count == 0 or list.selected < count);
            const top = list.first(count);
            try std.testing.expect(count == 0 or (list.selected >= top and list.selected < top + rows));
            try std.testing.expect(top + rows <= @max(count, rows));
        }
    }
}

test "a held Enter or Esc acts once, and moving repeats" {
    var list: ListState = .{};
    const enter = press(.{ .named = .enter });
    var held = enter;
    held.repeat = true;
    try std.testing.expectEqual(ListState.Event{ .confirm = 0 }, list.handleKey(enter, 3).?);
    try std.testing.expectEqual(null, list.handleKey(held, 3));
    held.key = .{ .named = .esc };
    try std.testing.expectEqual(null, list.handleKey(held, 3));
    held.key = letter_x.key;
    try std.testing.expectEqual(ListState.Event{ .select = 1 }, list.handleKey(held, 3).?);
}

test "keys with Ctrl or Alt are left to the app" {
    var list: ListState = .{};
    var tabs: TabsState = .{};
    for ([_]KeyEvent{
        .{ .key = .{ .character = 'x' }, .down = true, .ctrl = true },
        .{ .key = .{ .character = 'c' }, .down = true, .ctrl = true },
        .{ .key = .{ .named = .enter }, .down = true, .alt = true },
        .{ .key = .{ .named = .right }, .down = true, .ctrl = true },
    }) |event| {
        try std.testing.expectEqual(null, list.handleKey(event, 3));
        try std.testing.expectEqual(null, tabs.handleKey(event, 3));
    }
    try std.testing.expectEqual(0, list.selected);
    try std.testing.expectEqual(0, tabs.selected);
}

test "a list and tabs give the hints of their keys, and none for what can't happen" {
    var buffer: [16]u8 = undefined;
    var list: ListState = .{};
    const all = list.hints(3);
    try std.testing.expectEqual(3, all.len);
    try std.testing.expectEqualStrings("F/X", bindings.badge(all.slice()[0].keys, &buffer));
    try std.testing.expectEqualStrings("Open", all.slice()[1].action);
    try std.testing.expectEqual(1, list.hints(0).len);
    list.typing = true;
    try std.testing.expectEqualStrings("Fn+F/X", bindings.badge(list.hints(3).slice()[0].keys, &buffer));
    var tabs: TabsState = .{ .vertical = true };
    try std.testing.expectEqualStrings("F/X", bindings.badge(tabs.hints(3).slice()[0].keys, &buffer));
    tabs.disabled = true;
    try std.testing.expectEqual(0, tabs.hints(3).len);
}

test "a list's keys can move, and the hint follows" {
    var list: ListState = .{ .keys = ListState.default_keys.remap(.open, .space).relabel(.back, "Quit") };
    try std.testing.expectEqual(null, list.handleKey(press(.{ .named = .enter }), 3));
    try std.testing.expectEqual(ListState.Event{ .confirm = 0 }, list.handleKey(press(.{ .named = .space }), 3).?);
    try std.testing.expectEqualStrings("Spc", list.hints(3).slice()[1].keys.one.badge());
    try std.testing.expectEqualStrings("Quit", list.hints(3).slice()[2].action);
}

test "tabs wrap, follow their axis, and refuse while disabled" {
    var tabs: TabsState = .{};
    try std.testing.expectEqual(TabsState.Event{ .select = 2 }, tabs.handleKey(press(.{ .character = 'z' }), 3).?);
    try std.testing.expectEqual(null, tabs.handleKey(letter_x, 3));
    try std.testing.expectEqual(TabsState.Event{ .select = 0 }, tabs.next(3).?);
    var states: TabsState = .{ .vertical = true };
    try std.testing.expectEqual(TabsState.Event{ .select = 1 }, states.handleKey(letter_x, 3).?);
    tabs.disabled = true;
    try std.testing.expectEqual(TabsState.Event.disabled, tabs.handleKey(press(.{ .character = 'c' }), 3).?);
    try std.testing.expectEqual(0, tabs.selected);
    var stopping: TabsState = .{ .wrap = false };
    try std.testing.expectEqual(null, stopping.handleKey(press(.{ .named = .left }), 3));
    for (0..10) |_| _ = stopping.handleKey(press(.{ .named = .right }), 3);
    try std.testing.expectEqual(2, stopping.selected);
}

test "pages turn with L and M or Page Up and Page Down, go round, and stop at the ends while held" {
    var pages: TabsState = .{ .pages = true };
    const l = press(.{ .character = 'l' });
    const m = press(.{ .character = 'm' });
    try std.testing.expectEqual(TabsState.Event{ .select = 2 }, pages.handleKey(l, 3).?);
    try std.testing.expectEqual(TabsState.Event{ .select = 0 }, pages.handleKey(m, 3).?);
    try std.testing.expectEqual(TabsState.Event{ .select = 2 }, pages.handleKey(press(.{ .named = .pgup }), 3).?);
    try std.testing.expectEqual(TabsState.Event{ .select = 0 }, pages.handleKey(press(.{ .named = .pgdn }), 3).?);
    // Every key that turns stops at the last page while it is held, Z and C too. A new press goes on.
    for ([_]events.Key{ .{ .character = 'm' }, .{ .named = .pgdn }, .{ .character = 'c' }, .{ .named = .right } }) |key| {
        var held = press(key);
        held.repeat = true;
        try std.testing.expectEqual(TabsState.Event{ .select = 1 }, pages.handleKey(press(key), 3).?);
        for (0..5) |_| _ = pages.handleKey(held, 3);
        try std.testing.expectEqual(2, pages.selected);
        try std.testing.expectEqual(null, pages.handleKey(held, 3));
        try std.testing.expectEqual(TabsState.Event{ .select = 0 }, pages.handleKey(press(key), 3).?);
    }
    var held_back = l;
    held_back.repeat = true;
    try std.testing.expectEqual(null, pages.handleKey(held_back, 3));
    // A release and a shortcut turn nothing, and pages that don't go round stop.
    try std.testing.expectEqual(null, pages.handleKey(.{ .key = m.key, .down = false }, 3));
    try std.testing.expectEqual(null, pages.handleKey(.{ .key = m.key, .down = true, .ctrl = true }, 3));
    var stopping: TabsState = .{ .pages = true, .wrap = false };
    try std.testing.expectEqual(null, stopping.handleKey(l, 3));
    pages.disabled = true;
    try std.testing.expectEqual(TabsState.Event.disabled, pages.handleKey(m, 3).?);
}

test "tabs that aren't pages leave L and M alone, and go round while a key is held" {
    var tabs: TabsState = .{};
    for ([_]events.Key{ .{ .character = 'l' }, .{ .character = 'm' }, .{ .named = .pgup }, .{ .named = .pgdn } }) |key| {
        try std.testing.expectEqual(null, tabs.handleKey(press(key), 3));
    }
    var held = press(.{ .character = 'c' });
    held.repeat = true;
    for (0..3) |_| _ = tabs.handleKey(held, 3);
    try std.testing.expectEqual(0, tabs.selected);
}

test "pages leave the letters to a text field, and the hints say so" {
    var pages: TabsState = .{ .pages = true };
    var buffer: [16]u8 = undefined;
    try std.testing.expectEqualStrings("Z/C", bindings.badge(pages.hints(3).slice()[0].keys, &buffer));
    try std.testing.expectEqualStrings("L/M", bindings.badge(pages.hints(3).slice()[1].keys, &buffer));
    pages.typing = true;
    for ("lmzc") |letter| try std.testing.expectEqual(null, pages.handleKey(press(.{ .character = letter }), 3));
    try std.testing.expectEqual(TabsState.Event{ .select = 1 }, pages.handleKey(press(.{ .named = .pgdn }), 3).?);
    try std.testing.expectEqual(TabsState.Event{ .select = 2 }, pages.handleKey(press(.{ .named = .right }), 3).?);
    try std.testing.expectEqualStrings("Fn+Z/C", bindings.badge(pages.hints(3).slice()[0].keys, &buffer));
    try std.testing.expectEqualStrings("Fn+L/M", bindings.badge(pages.hints(3).slice()[1].keys, &buffer));
    try std.testing.expectEqual(0, pages.hints(1).len);
}

test "a page moves by the rows in view and stops at the ends; reset goes back to the top" {
    var list: ListState = .{ .rows = 4, .scroll = .as_needed, .typing = true };
    try std.testing.expectEqual(ListState.Event{ .select = 4 }, list.moveBy(4, 10).?);
    try std.testing.expectEqual(1, list.first(10));
    try std.testing.expectEqual(ListState.Event{ .select = 8 }, list.moveBy(4, 10).?);
    try std.testing.expectEqual(ListState.Event{ .select = 9 }, list.moveBy(4, 10).?);
    try std.testing.expectEqual(null, list.moveBy(4, 10));
    try std.testing.expectEqual(6, list.top);
    try std.testing.expectEqual(ListState.Event{ .select = 5 }, list.moveBy(-4, 10).?);
    // A list that shrinks keeps the selection on it and in view.
    list.clamp(3);
    try std.testing.expectEqual(2, list.selected);
    try std.testing.expectEqual(0, list.top);
    list.reset();
    try std.testing.expectEqual(0, list.selected);
    try std.testing.expect(list.typing and list.rows == 4);
    try std.testing.expectEqual(null, list.moveBy(1, 0));
}

test "a selection past the end is put right before it moves, also by next and by a page" {
    for ([_]bool{ true, false }) |wrap| {
        var tabs: TabsState = .{ .selected = 4, .wrap = wrap };
        try std.testing.expectEqual(if (wrap) TabsState.Event{ .select = 0 } else null, tabs.next(2));
        try std.testing.expectEqual(@as(usize, if (wrap) 0 else 1), tabs.selected);
        tabs.selected = 4;
        tabs.disabled = true;
        try std.testing.expectEqual(TabsState.Event.disabled, tabs.next(2).?);
        try std.testing.expectEqual(1, tabs.selected);
        try std.testing.expectEqual(null, tabs.next(0));
        try std.testing.expectEqual(0, tabs.selected);
    }
    var list: ListState = .{ .selected = 4, .top = 2, .rows = 3, .scroll = .as_needed };
    try std.testing.expectEqual(null, list.moveBy(-1, 0));
    try std.testing.expectEqual(0, list.selected);
    try std.testing.expectEqual(0, list.top);
    list.selected = 4;
    try std.testing.expectEqual(ListState.Event{ .select = 0 }, list.moveBy(-1, 2).?);
    list.selected = 1;
    try std.testing.expectEqual(null, list.moveBy(std.math.maxInt(isize), 2));
}
