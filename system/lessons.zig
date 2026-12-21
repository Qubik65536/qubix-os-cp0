//! The keyboard guide: twelve short lessons on the printed layers and the Qubix keys.
//!
//! Each lesson is a sequence of steps, one key each. Backspace undoes a step, Enter goes on
//! after a finished lesson, 0 skips the rest and Fn+H browses the shortcuts. Esc and Tab are
//! practised too: the system tells the guide whether they were tapped or held, so holding them
//! here neither goes Home nor locks.

const std = @import("std");
const kit = @import("kit");

/// What a step waits for.
pub const Match = union(enum) {
    /// A character as the key event carries it, with Shift or Sym already applied, such as 'A'
    /// or '!'.
    character: u8,
    /// A key without a character, such as Fn+F, which arrives as up.
    named: kit.NamedKey,
    /// Esc or Tab, tapped or held.
    tap: kit.NamedKey,
    hold: kit.NamedKey,
    ctrl_space,
    /// Shift, Sym or Fn on its own. A modifier alone is no key event, so the key after it does
    /// the step when it carries the modifier: see carries.
    modifier: Modifier,
};

pub const Modifier = enum { shift, sym, function };

pub const Step = struct {
    /// The key as printed, such as "Sym" or "1".
    label: []const u8,
    match: Match,
    /// What the step did, for the line under the keys: a character is typed, a word is said.
    echo: []const u8,
};

pub const Lesson = struct {
    title: []const u8,
    task: []const u8,
    steps: []const Step,
    /// What the whole lesson typed or did.
    result: []const u8,
};

fn typed(comptime label: []const u8, comptime character: u8) Step {
    return .{ .label = label, .match = .{ .character = character }, .echo = &.{character} };
}

fn letters(comptime text: []const u8) [text.len]Step {
    var steps: [text.len]Step = undefined;
    for (&steps, text) |*step, character| step.* = typed(&.{character}, character);
    return steps;
}

const shift: Step = .{ .label = "Shift", .match = .{ .modifier = .shift }, .echo = "" };
const sym: Step = .{ .label = "Sym", .match = .{ .modifier = .sym }, .echo = "" };
const function: Step = .{ .label = "Fn", .match = .{ .modifier = .function }, .echo = "" };
const space: Step = .{ .label = "Space", .match = .{ .named = .space }, .echo = " " };

fn named(comptime label: []const u8, key: kit.NamedKey, comptime echo: []const u8) Step {
    return .{ .label = label, .match = .{ .named = key }, .echo = echo };
}

pub const lessons = [_]Lesson{
    .{ .title = "Plain letters", .task = "Type abc", .steps = &letters("abc"), .result = "abc" },
    .{ .title = "Hold Shift", .task = "Hold Shift and press A", .steps = &.{typed("Shift+A", 'A')}, .result = "A" },
    .{ .title = "Blue symbols", .task = "Type ! @ # with Sym", .steps = &.{ sym, typed("1", '!'), sym, typed("2", '@'), sym, typed("3", '#') }, .result = "!@#" },
    .{ .title = "Orange functions", .task = "Up, down, quieter, louder", .steps = &.{
        function, named("f", .up, "Up "),        function, named("x", .down, "Down "),
        function, named("s", .quieter, "Vol- "), function, named("d", .louder, "Vol+"),
    }, .result = "Up Down - +" },
    .{ .title = "Esc and Tab", .task = "Tap and hold each", .steps = &.{
        .{ .label = "Esc", .match = .{ .tap = .esc }, .echo = "Back " },
        .{ .label = "Hold Esc", .match = .{ .hold = .esc }, .echo = "Home " },
        .{ .label = "Tab", .match = .{ .tap = .tab }, .echo = "Tab " },
        .{ .label = "Hold Tab", .match = .{ .hold = .tab }, .echo = "Lock" },
    }, .result = "Back Home Tab Lock" },
    .{ .title = "Tap Shift", .task = "Tap Shift, then type a b", .steps = &.{ shift, typed("a", 'A'), typed("b", 'b') }, .result = "Ab" },
    .{ .title = "Lock Shift", .task = "Tap twice, then type a b c", .steps = &.{ shift, shift, typed("a", 'A'), typed("b", 'B'), typed("c", 'C') }, .result = "ABC" },
    .{ .title = "Unlock", .task = "Tap Shift, then type a", .steps = &.{ shift, typed("a", 'a') }, .result = "a" },
    .{ .title = "Mix the layers", .task = "Type Hi Qubix!", .steps = &.{
        shift,           typed("h", 'H'), typed("i", 'i'), space,           shift, typed("q", 'Q'),
        typed("u", 'u'), typed("b", 'b'), typed("i", 'i'), typed("x", 'x'), sym,   typed("1", '!'),
    }, .result = "Hi Qubix!" },
    .{ .title = "Move on Home", .task = "Move right, then open Search", .steps = &.{ typed("c", 'c'), named("Space", .space, "Search") }, .result = "Files selected / Search" },
    .{ .title = "Type in Search", .task = "Type f, then move down", .steps = &.{ typed("f", 'f'), function, named("x", .down, " Down") }, .result = "f / Down" },
    .{ .title = "Input language", .task = "Switch to CN. Type nihao. Pick 1.", .steps = &([_]Step{.{ .label = "Ctrl+Space", .match = .ctrl_space, .echo = "" }} ++ letters("nihao") ++ [_]Step{typed("1", '1')}), .result = "CN / candidate 1" },
};

/// The lessons before OS setup teach what setup needs. The rest open the launcher tour.
pub const essentials = 5;
pub const all: Range = .{ .first = 0, .end = lessons.len };
pub const first_five: Range = .{ .first = 0, .end = essentials };
pub const tour_lessons: Range = .{ .first = essentials, .end = lessons.len };

pub const Range = struct { first: u8, end: u8 };

/// The shortcuts that Fn+H lists during practice.
pub const shortcuts = [_]kit.ui.ListItem{
    .{ .label = "Fn+1 ... 0", .value = "F1 ... F10" },
    .{ .label = "Fn+O / P", .value = "F11 / F12" },
    .{ .label = "Fn+Backspace", .value = "Delete" },
    .{ .label = "Fn+Q", .value = "Play / pause" },
    .{ .label = "Fn+W / E", .value = "Prev / next" },
    .{ .label = "Fn+U / I", .value = "Dim / bright" },
    .{ .label = "Fn+A", .value = "Mute" },
    .{ .label = "Fn+S / D", .value = "Volume - / +" },
    .{ .label = "Fn+F X Z C", .value = "Arrows" },
    .{ .label = "Fn+H", .value = "Help" },
    .{ .label = "Fn+J", .value = "Screenshot" },
    .{ .label = "Fn+K / N", .value = "Home / End" },
    .{ .label = "Fn+L / M", .value = "Up / down 3" },
    .{ .label = "Fn+B", .value = "Insert" },
    .{ .label = "Home, D", .value = "Quick Controls" },
    .{ .label = "Home, 1-6", .value = "Visible tiles" },
    .{ .label = "Home, 7-0", .value = "Favourites" },
    .{ .label = "Fn+Tab", .value = "Switch apps" },
    .{ .label = "Switcher, Bksp", .value = "Close an app" },
    .{ .label = "Files, Tab", .value = "N M R D keys" },
    .{ .label = "Editor, Ctrl+M", .value = "Select" },
    .{ .label = "Ctrl+Tab", .value = "Editor files" },
    .{ .label = "Fn+Space", .value = "Keyboard modes" },
    .{ .label = "Ctrl+Space", .value = "EN / CN input" },
};

/// Whether a key carries the modifier of the step before it. It reports Shift and Sym, such as
/// `A` with Shift or `!` with Sym, so a `!` typed as Shift+1 on a computer doesn't do a Sym
/// step. A small letter does a Shift step too: that tap ends Shift lock, so the letter comes
/// without Shift. Fn is not reported with a key that has its own on the Fn layer, such as
/// Fn+F, which arrives as up, so any key does an Fn step.
fn carries(modifier: Modifier, event: kit.KeyEvent) bool {
    return switch (modifier) {
        .shift => event.shift or (event.key == .character and std.ascii.isLower(event.key.character)),
        .sym => event.sym,
        .function => true,
    };
}

fn matches(match: Match, event: kit.KeyEvent) bool {
    if (event.alt) return false;
    return switch (match) {
        .character => |character| !event.ctrl and event.key == .character and event.key.character == character,
        .named => |key| !event.ctrl and event.is(key),
        .ctrl_space => event.ctrl and event.is(.space),
        // The key after it does the step: see Practice.target.
        .modifier => false,
        // The system reports taps and holds through tapped and held.
        .tap, .hold => false,
    };
}

/// The width of a key as drawn: its label with room around it.
fn capWidth(label: []const u8) i32 {
    return kit.mono.measure(label) + 2 * kit.ui.Space.medium.pixels();
}

/// A thin bar of segments, one for each lesson or example, those done lit.
pub const Meter = struct { done: usize, total: usize };

pub fn drawMeter(shown: Meter, canvas: *kit.Canvas, rect: kit.Rect, theme: *const kit.Theme) void {
    if (shown.total == 0) return;
    const total: i32 = @intCast(shown.total);
    for (0..shown.total) |index| {
        const at: i32 = @intCast(index);
        const left = rect.x + @divTrunc(rect.w * at, total);
        const right = rect.x + @divTrunc(rect.w * (at + 1), total) - 2;
        canvas.fill(.{ .x = left, .y = rect.y, .w = right - left, .h = rect.h }, if (index < shown.done) theme.highlight else theme.main);
    }
}

pub fn meter(ui: *kit.Ui, done: usize, total: usize) *kit.ui.Element {
    return ui.paint(Meter{ .done = done, .total = total }, drawMeter).height(3).fillWidth();
}

/// A key as the lessons show it: done in the highlight, the next one selected.
fn cap(ui: *kit.Ui, label: []const u8, state: enum { done, next, later }) *kit.ui.Element {
    const box = ui.row().height(kit.ui.row_height).alignment(.center).paddingX(.medium).background(.tile).child(ui.text(label));
    switch (state) {
        .done => _ = box.color(.highlight),
        .later => _ = box.color(.text),
        .next => if (ui.theme.selected == .fill) {
            _ = box.background(.selected_tile).color(.text_on_main);
        } else {
            _ = box.background(.selected_tile).border(.main).color(.name);
        },
    }
    return box;
}

pub const Practice = struct {
    range: Range = first_five,
    lesson: u8 = 0,
    /// Steps done in this lesson.
    part: u8 = 0,
    /// The last key was not the one asked for.
    wrong: bool = false,
    /// The shortcuts that Fn+H shows, while they show.
    reference: ?kit.ListState = null,
    /// The field of the Pinyin lesson. The keys of its steps go into it.
    field: kit.TextField = .init(32),

    pub const Outcome = enum {
        none,
        /// The last lesson of the range is done.
        finished,
        /// 0: the rest of the lessons are skipped.
        skipped,
        /// Esc where Esc is not practised.
        back,
    };

    pub fn init(range: Range) Practice {
        return .{ .range = range, .lesson = range.first };
    }

    fn current(self: *const Practice) Lesson {
        return lessons[self.lesson];
    }

    fn steps(self: *const Practice) []const Step {
        return self.current().steps;
    }

    pub fn isReady(self: *const Practice) bool {
        return self.part == self.steps().len;
    }

    /// The step that the key does: past the modifier steps before it that it carries.
    fn target(self: *const Practice, event: kit.KeyEvent) usize {
        var index: usize = self.part;
        while (index < self.steps().len) : (index += 1) {
            const match = self.steps()[index].match;
            if (match != .modifier or !carries(match.modifier, event)) break;
        }
        return index;
    }

    /// Plays the field of the Pinyin lesson again, up to the steps done, after an undo.
    fn replayField(self: *Practice) void {
        self.field = .init(32);
        for (self.steps()[0..self.part]) |step| _ = self.field.handleKey(eventOf(step));
    }

    fn eventOf(step: Step) kit.KeyEvent {
        return switch (step.match) {
            .character => |character| .{ .key = .{ .character = character }, .down = true },
            .named => |key| .{ .key = .{ .named = key }, .down = true },
            .ctrl_space => .{ .key = .{ .named = .space }, .down = true, .ctrl = true },
            else => .{ .key = .{ .named = .help }, .down = true },
        };
    }

    fn advance(self: *Practice, to: usize, event: ?kit.KeyEvent) void {
        if (event) |pressed| _ = self.field.handleKey(pressed);
        self.part = @intCast(to);
        self.wrong = false;
    }

    fn nextLesson(self: *Practice) Outcome {
        if (self.lesson + 1 >= self.range.end) return .finished;
        self.lesson += 1;
        self.part = 0;
        self.field = .init(32);
        return .none;
    }

    pub fn handleKey(self: *Practice, event: kit.KeyEvent) Outcome {
        if (!event.down) return .none;
        if (self.reference) |*list| {
            // A held key still moves through the list, but closes it only once.
            if (event.is(.esc) or event.is(.enter) or event.is(.help)) {
                if (!event.repeat) self.reference = null;
            } else _ = list.handleKey(event, shortcuts.len);
            return .none;
        }
        // A held key repeats. Only its first press is a step, or the repeats would do the next
        // steps, or count as wrong keys.
        if (event.repeat) return .none;
        if (event.is(.help)) {
            self.reference = .{ .rows = 7 };
            return .none;
        }
        if (event.is(.esc)) return self.tapped(.esc);
        if (event.is(.tab) and !event.ctrl and !event.function) return self.tapped(.tab);
        if (event.is(.backspace) and !event.ctrl) {
            // Undo the step, and the modifiers just before it.
            self.part -|= 1;
            while (self.part > 0 and self.steps()[self.part - 1].match == .modifier) self.part -= 1;
            self.wrong = false;
            self.replayField();
            return .none;
        }
        if (self.isReady()) return if (event.is(.enter)) self.nextLesson() else .none;
        if (event.key == .character and event.key.character == '0' and !event.ctrl) return .skipped;
        const goal = self.target(event);
        if (goal < self.steps().len and matches(self.steps()[goal].match, event)) {
            self.advance(goal + 1, event);
        } else self.wrong = true;
        return .none;
    }

    /// Esc or Tab, released before it counted as held.
    pub fn tapped(self: *Practice, key: kit.NamedKey) Outcome {
        if (self.reference != null) {
            if (key == .esc) self.reference = null;
            return .none;
        }
        const step = if (self.isReady()) null else self.steps()[self.part];
        if (step) |expected| if (expected.match == .tap and expected.match.tap == key) {
            self.advance(self.part + 1, null);
            return .none;
        };
        if (key == .esc) return .back;
        self.wrong = true;
        return .none;
    }

    /// Esc or Tab, down long enough to count as held.
    pub fn held(self: *Practice, key: kit.NamedKey) void {
        if (self.reference != null or self.isReady()) return;
        const expected = self.steps()[self.part].match;
        if (expected == .hold and expected.hold == key) self.advance(self.part + 1, null) else self.wrong = true;
    }

    fn feedback(self: *const Practice, ui: *kit.Ui) *kit.ui.Element {
        if (self.wrong) {
            const goal = self.steps()[@min(self.part, self.steps().len - 1)];
            return ui.textf("Try {s} next", .{goal.label}).color(.highlight);
        }
        if (self.isReady()) return ui.text(self.current().result).color(.name);
        if (self.part == 0) return ui.textf("Next  {s}", .{self.steps()[0].label}).color(.name);
        var line: [64]u8 = undefined;
        var length: usize = 0;
        for (self.steps()[0..self.part]) |step| {
            const echo = step.echo[0..@min(step.echo.len, line.len - length)];
            @memcpy(line[length..][0..echo.len], echo);
            length += echo.len;
        }
        if (length == 0) return ui.textf("{s} once", .{self.steps()[self.part - 1].label}).color(.name);
        return ui.text(ui.keepBytes(line[0..length])).color(.name);
    }

    fn keys(self: *const Practice, ui: *kit.Ui) *kit.ui.Element {
        const row = ui.row().gap(.px(kit.ui.screen_gap));
        const all_steps = self.steps();
        const room = kit.width - 2 * kit.ui.screen_padding.left;
        var total: i32 = 0;
        for (all_steps) |step| total += capWidth(step.label) + kit.ui.screen_gap;
        // All of them when they fit, or else from the step before the next one.
        const from = if (total <= room or self.part == 0) 0 else @min(self.part - 1, all_steps.len - 1);
        var width: i32 = 0;
        for (all_steps[from..], from..) |step, index| {
            width += capWidth(step.label) + kit.ui.screen_gap;
            if (width > room) break;
            _ = row.child(cap(ui, step.label, if (index < self.part) .done else if (index == self.part) .next else .later));
        }
        return row;
    }

    fn viewReference(self: *const Practice, ui: *kit.Ui, list: *const kit.ListState) void {
        _ = self;
        ui.title("keys / reference");
        ui.hints(&.{ .{ .key = "f/x", .action = "move" }, .{ .key = "esc", .action = "guide" } });
        ui.add(ui.list(list, &shortcuts, .{ .compact = true, .scroll_bar = true }));
    }

    pub fn view(self: *const Practice, ui: *kit.Ui) void {
        if (self.reference) |*list| return self.viewReference(ui, list);
        const count = self.range.end - self.range.first;
        const number = self.lesson - self.range.first;
        ui.title(ui.print("keys {d}/{d}", .{ number + 1, count }));
        if (self.isReady()) {
            ui.hints(&.{ .{ .key = "ent", .action = "next" }, .{ .key = "bksp", .action = "undo" }, .{ .key = "esc", .action = "back" } });
        } else ui.hints(&.{ .{ .key = "bksp", .action = "undo" }, .{ .key = "0", .action = "skip" }, .{ .key = "fn+h", .action = "help" } });
        const is_pinyin = std.mem.eql(u8, self.current().title, "Input language");
        ui.add(.{
            meter(ui, number + @intFromBool(self.isReady()), count),
            ui.column().paddingX(.small).gap(.small).children(.{
                ui.text(self.current().title).color(.highlight),
                ui.text(self.current().task).color(.name),
            }),
            self.keys(ui),
            if (is_pinyin) ui.input(&self.field, "") else ui.column().paddingX(.small).child(self.feedback(ui)),
            ui.text(if (self.isReady()) "Complete. Press Enter." else ui.print("Step {d} of {d}", .{ self.part + 1, self.steps().len })).paddingX(.small),
        });
    }
};

fn press(practice: *Practice, keys: []const u8) Practice.Outcome {
    var outcome: Practice.Outcome = .none;
    for (keys) |character| outcome = practice.handleKey(switch (character) {
        '\n' => .{ .key = .{ .named = .enter }, .down = true },
        '<' => .{ .key = .{ .named = .backspace }, .down = true },
        ' ' => .{ .key = .{ .named = .space }, .down = true },
        else => .{ .key = .{ .character = character }, .down = true },
    });
    return outcome;
}

test "letters, then a capital that carries Shift" {
    var practice: Practice = .init(first_five);
    _ = press(&practice, "abx");
    try std.testing.expect(practice.wrong);
    _ = press(&practice, "c");
    try std.testing.expect(practice.isReady() and !practice.wrong);
    _ = press(&practice, "\n");
    try std.testing.expectEqual(1, practice.lesson);
    _ = press(&practice, "a");
    try std.testing.expect(practice.wrong);
    _ = press(&practice, "A\n");
    try std.testing.expectEqual(2, practice.lesson);
}

/// A character typed with a modifier, as the kit reports it.
fn with(character: u8, modifier: Modifier) kit.KeyEvent {
    return .{ .key = .{ .character = character }, .down = true, .shift = modifier == .shift, .sym = modifier == .sym };
}

test "a symbol typed with Sym does its Sym step too, and backspace undoes both" {
    var practice: Practice = .init(first_five);
    practice.lesson = 2;
    _ = practice.handleKey(with('!', .sym));
    try std.testing.expectEqual(2, practice.part);
    _ = press(&practice, "<");
    try std.testing.expectEqual(0, practice.part);
    // A ! typed another way, such as Shift+1 on a computer, asks for Sym.
    _ = practice.handleKey(with('!', .shift));
    try std.testing.expect(practice.wrong and practice.part == 0);
    for ("!@#") |character| _ = practice.handleKey(with(character, .sym));
    try std.testing.expect(practice.isReady());
}

test "a held key is one step: its repeats do nothing" {
    var practice: Practice = .init(first_five);
    practice.lesson = 2;
    var held = with('!', .sym);
    _ = practice.handleKey(held);
    held.repeat = true;
    _ = practice.handleKey(held);
    _ = practice.handleKey(held);
    try std.testing.expect(practice.part == 2 and !practice.wrong);
    _ = practice.handleKey(with('@', .sym));
    try std.testing.expectEqual(4, practice.part);
    // A held Fn+H opens the shortcuts and leaves them open.
    _ = practice.handleKey(.{ .key = .{ .named = .help }, .down = true });
    _ = practice.handleKey(.{ .key = .{ .named = .help }, .down = true, .repeat = true });
    try std.testing.expect(practice.reference != null);
}

test "a capital with Shift does the Shift step, and a small letter ends Shift lock" {
    var practice: Practice = .init(all);
    practice.lesson = 5;
    // A capital without Shift, as from Caps Lock on a computer, asks for Shift.
    _ = press(&practice, "A");
    try std.testing.expect(practice.wrong and practice.part == 0);
    _ = practice.handleKey(with('A', .shift));
    try std.testing.expectEqual(2, practice.part);
    _ = press(&practice, "b\n");
    // Lock Shift: one capital does both taps.
    _ = practice.handleKey(with('A', .shift));
    try std.testing.expectEqual(3, practice.part);
    for ("BC") |character| _ = practice.handleKey(with(character, .shift));
    _ = press(&practice, "\n");
    // Unlock: the tap leaves the letter without Shift.
    _ = press(&practice, "a");
    try std.testing.expect(practice.isReady());
}

test "fn with a letter arrives as the arrow or the volume key" {
    var practice: Practice = .init(first_five);
    practice.lesson = 3;
    for ([_]kit.NamedKey{ .up, .down, .quieter, .louder }) |key| _ = practice.handleKey(.{ .key = .{ .named = key }, .down = true });
    try std.testing.expect(practice.isReady());
}

test "esc and tab are practised by tap and hold, and leave nothing" {
    var practice: Practice = .init(first_five);
    practice.lesson = 4;
    try std.testing.expectEqual(.none, practice.tapped(.esc));
    practice.held(.tab);
    try std.testing.expect(practice.wrong);
    practice.held(.esc);
    try std.testing.expectEqual(.none, practice.tapped(.tab));
    practice.held(.tab);
    try std.testing.expect(practice.isReady());
    try std.testing.expectEqual(.finished, press(&practice, "\n"));
}

test "0 skips, and esc goes back where esc isn't practised" {
    var practice: Practice = .init(first_five);
    try std.testing.expectEqual(.skipped, press(&practice, "0"));
    try std.testing.expectEqual(.back, practice.tapped(.esc));
}

test "fn+h shows the shortcuts and esc returns to the same step" {
    var practice: Practice = .init(first_five);
    _ = press(&practice, "a");
    _ = practice.handleKey(.{ .key = .{ .named = .help }, .down = true });
    _ = press(&practice, "x");
    try std.testing.expectEqual(1, practice.reference.?.selected);
    try std.testing.expectEqual(.none, practice.tapped(.esc));
    try std.testing.expect(practice.reference == null);
    try std.testing.expectEqual(1, practice.part);
}

test "the Pinyin lesson types into a real field" {
    var practice: Practice = .init(all);
    practice.lesson = lessons.len - 1;
    _ = practice.handleKey(.{ .key = .{ .named = .space }, .down = true, .ctrl = true });
    _ = press(&practice, "nihao1");
    try std.testing.expect(practice.isReady());
    try std.testing.expectEqualStrings("\u{4f60}\u{597d}", practice.field.text());
    _ = press(&practice, "<");
    try std.testing.expectEqualStrings("", practice.field.text());
    try std.testing.expect(practice.field.isComposing());
}

test "every lesson can be done with the keys it shows" {
    var practice: Practice = .init(all);
    while (true) {
        // The modifiers that the next key carries.
        var with_shift = false;
        var with_sym = false;
        for (practice.steps()) |step| switch (step.match) {
            .modifier => |modifier| switch (modifier) {
                .shift => with_shift = true,
                .sym => with_sym = true,
                .function => {},
            },
            .tap => |key| _ = practice.tapped(key),
            .hold => |key| practice.held(key),
            else => {
                var event = Practice.eventOf(step);
                event.shift = with_shift;
                event.sym = with_sym;
                with_shift = false;
                with_sym = false;
                _ = practice.handleKey(event);
            },
        };
        try std.testing.expect(practice.isReady());
        if (press(&practice, "\n") == .finished) break;
    }
    try std.testing.expectEqual(lessons.len - 1, practice.lesson);
}
