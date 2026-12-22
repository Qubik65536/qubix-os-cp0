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
    /// What the step types or does, as the prompt shows it: a character, or a word such as
    /// "Up ". A space after it parts it from the next.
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
        function, named("f", .up, "Up "),     function, named("x", .down, "Down "),
        function, named("s", .quieter, "- "), function, named("d", .louder, "+"),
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
    .{ .title = "Move on Home", .task = "Move right, then open Search", .steps = &.{ .{ .label = "c", .match = .{ .character = 'c' }, .echo = "Right " }, named("Space", .space, "Search") }, .result = "Files selected / Search" },
    .{ .title = "Type in Search", .task = "Type f, then move down", .steps = &.{ typed("f", 'f'), function, named("x", .down, " Down") }, .result = "f / Down" },
    .{ .title = "Input language", .task = "Switch to CN. Type nihao. Pick 1.", .steps = &([_]Step{.{ .label = "Ctrl+Space", .match = .ctrl_space, .echo = "CN " }} ++ letters("nihao") ++ [_]Step{typed("1", '1')}), .result = "CN / candidate 1" },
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
    .{ .label = "Home, A", .value = "All apps" },
    .{ .label = "Home, D", .value = "Quick Controls" },
    .{ .label = "Home, Tab", .value = "Menu of a tile" },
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

/// The room for the sentence under the prompt, in characters.
const sentence_room: usize = @intCast(@divTrunc(kit.width - 2 * kit.ui.screen_padding.left, kit.mono.advance));

/// A key that a step asks for, and whether it is down.
const Cap = struct { label: []const u8, lit: bool = false };

/// Its label in small letters, as the hint bar writes keys, between corner marks. A key that is
/// down is filled.
fn keyCap(ui: *kit.Ui, cap: Cap) *kit.ui.Element {
    var lower: [16]u8 = undefined;
    const shown = cap.label[0..@min(cap.label.len, lower.len)];
    const row = ui.row().paddingX(.small).paddingY(.tiny).corners(.highlight);
    if (cap.lit) _ = row.background(.main);
    return row.child(ui.text(ui.keepBytes(std.ascii.lowerString(&lower, shown))).color(if (cap.lit) .text_on_main else .name));
}

/// The keys of a step, joined by "+".
fn capRow(ui: *kit.Ui, caps: []const Cap) *kit.ui.Element {
    const row = ui.row().alignment(.center).gap(.small);
    for (caps, 0..) |cap, index| {
        if (index > 0) _ = row.child(ui.text("+"));
        _ = row.child(keyCap(ui, cap));
    }
    return row;
}

/// The labels of the modifiers, in the order of the fields of kit.Modifiers.
const modifier_labels = [_][]const u8{ "Ctrl", "Alt", "Shift", "Sym", "Fn" };

fn isDown(modifiers: kit.Modifiers) [modifier_labels.len]bool {
    return .{ modifiers.ctrl, modifiers.alt, modifiers.shift, modifiers.sym, modifiers.function };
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
    /// The modifiers that are down, and how often each went down since the last key: on the
    /// device a tapped one waits for the next key.
    modifiers: kit.Modifiers = .{},
    taps: [modifier_labels.len]u8 = @splat(0),
    /// Esc or Tab while it is down.
    holding: ?kit.NamedKey = null,
    /// The step just done, while its key is still down: its keys stay lit until it comes up.
    done: ?Done = null,

    const Done = struct { first: u8, last: u8, key: @FieldType(kit.KeyEvent, "key") };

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
        self.done = null;
        return .none;
    }

    /// A modifier went down or came up.
    pub fn modifiersChanged(self: *Practice, modifiers: kit.Modifiers) void {
        for (&self.taps, isDown(self.modifiers), isDown(modifiers)) |*taps, was_down, is_down| {
            if (is_down and !was_down) taps.* +|= 1;
        }
        self.modifiers = modifiers;
    }

    /// A key came up, so the step it did stops showing.
    fn released(self: *Practice, key: @FieldType(kit.KeyEvent, "key")) void {
        if (self.done) |done| if (std.meta.eql(done.key, key)) {
            self.done = null;
        };
    }

    /// Esc or Tab went down or came up. What it does comes through tapped and held.
    pub fn touched(self: *Practice, key: kit.NamedKey, is_down: bool) void {
        self.holding = if (is_down) key else null;
        if (is_down) self.done = null else self.released(.{ .named = key });
    }

    pub fn handleKey(self: *Practice, event: kit.KeyEvent) Outcome {
        if (!event.down) {
            self.released(event.key);
            return .none;
        }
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
        // This key used up the modifiers that were tapped.
        self.taps = @splat(0);
        self.done = null;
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
            const first = self.part;
            self.advance(goal + 1, event);
            self.done = .{ .first = first, .last = @intCast(goal), .key = event.key };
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
        if (expected == .hold and expected.hold == key) {
            self.done = .{ .first = self.part, .last = self.part, .key = .{ .named = key } };
            self.advance(self.part + 1, null);
        } else self.wrong = true;
    }

    /// The step that the next key does: the step itself, or the key after the modifiers that
    /// it carries. Past the end once the lesson is done.
    fn nextKey(self: *const Practice) usize {
        var index: usize = self.part;
        while (index < self.steps().len and self.steps()[index].match == .modifier) index += 1;
        return index;
    }

    /// The prompt: what the steps type or do, those done typed and the next one under the
    /// cursor, which shows what a combination makes, such as A for Shift+A.
    fn promptOf(self: *const Practice, buffer: *[64]u8) kit.ui.Prompt {
        const next = self.nextKey();
        var length: usize = 0;
        var typed_end: usize = 0;
        var cursor: usize = 0;
        for (self.steps(), 0..) |step, index| {
            const echo = step.echo[0..@min(step.echo.len, buffer.len - length)];
            if (index == next) {
                typed_end = length + echo.len - std.mem.trimStart(u8, echo, " ").len;
                cursor = std.mem.trim(u8, echo, " ").len;
            }
            @memcpy(buffer[length..][0..echo.len], echo);
            length += echo.len;
        }
        const text = std.mem.trimEnd(u8, buffer[0..length], " ");
        return .{ .text = text, .typed = if (next == self.steps().len) text.len else typed_end, .cursor = cursor };
    }

    /// Lights the caps of modifiers that are down or were tapped: one cap for each tap, as
    /// locking Shift takes two.
    fn light(self: *const Practice, caps: []Cap) void {
        for (modifier_labels, isDown(self.modifiers), self.taps) |label, is_down, taps| {
            var left = @max(taps, @intFromBool(is_down));
            for (caps) |*cap| if (left > 0 and std.mem.eql(u8, cap.label, label)) {
                cap.lit = true;
                left -= 1;
            };
        }
    }

    /// The keys to press now: the modifiers before the next key and the key itself, or the parts
    /// of a label such as Shift+A. Enter once the lesson is done. The keys of the step just done
    /// stay while its key is down. Those that are down are lit.
    fn capsOf(self: *const Practice, buffer: *[4]Cap) []const Cap {
        const next = self.nextKey();
        const first: usize, const last: usize = if (self.done) |done| .{ done.first, done.last } else .{ self.part, next };
        if (last == self.steps().len) {
            buffer[0] = .{ .label = "Enter" };
            return buffer[0..1];
        }
        var count: usize = 0;
        for (self.steps()[first..last]) |step| {
            if (count == buffer.len) break;
            buffer[count] = .{ .label = step.label };
            count += 1;
        }
        const step = self.steps()[last];
        var parts = std.mem.splitScalar(u8, step.label, '+');
        while (parts.next()) |part| {
            if (count == buffer.len) break;
            buffer[count] = .{ .label = part };
            count += 1;
        }
        const caps = buffer[0..count];
        if (self.done != null) {
            for (caps) |*cap| cap.lit = true;
        } else self.light(caps);
        switch (step.match) {
            .tap, .hold => |key| if (self.holding == key) {
                caps[caps.len - 1].lit = true;
            },
            else => {},
        }
        return caps;
    }

    /// The sentence under the prompt: the task, as the caps show the next key. The Pinyin lesson
    /// has its field there, so its sentence names the key.
    fn sentence(self: *const Practice, ui: *kit.Ui, shows_keys: bool) *kit.ui.Element {
        if (self.wrong) {
            const goal = self.steps()[@min(self.part, self.steps().len - 1)];
            return ui.textf("Try {s} next", .{goal.label}).color(.highlight);
        }
        if (self.isReady()) return ui.text(self.current().result).color(.name);
        const task = self.current().task;
        if (shows_keys) return ui.text(task).color(.name);
        const separator = if (std.mem.endsWith(u8, task, ".") or std.mem.endsWith(u8, task, "!")) " " else ". ";
        const line = ui.print("{s}{s}Next: {s}", .{ task, separator, self.steps()[self.nextKey()].label });
        return ui.text(if (line.len <= sentence_room) line else task).color(.name);
    }

    fn viewReference(self: *const Practice, ui: *kit.Ui, list: *const kit.ListState) void {
        _ = self;
        ui.title("keys / reference");
        ui.hints(&.{ .{ .key = "f/x", .action = "move" }, .{ .key = "esc", .action = "guide" } });
        ui.add(ui.list(list, &shortcuts, .{ .compact = true, .scroll_bar = true }));
    }

    pub fn view(self: *const Practice, ui: *kit.Ui) void {
        // Fn+H opens and closes the reference of the lessons.
        ui.ownHelp();
        if (self.reference) |*list| return self.viewReference(ui, list);
        const count = self.range.end - self.range.first;
        const number = self.lesson - self.range.first;
        ui.title(ui.print("keys {d}/{d}", .{ number + 1, count }));
        if (self.isReady()) {
            ui.hints(&.{ .{ .key = "ent", .action = "next" }, .{ .key = "bksp", .action = "undo" }, .{ .key = "esc", .action = "back" } });
        } else ui.hints(&.{ .{ .key = "bksp", .action = "undo" }, .{ .key = "0", .action = "skip" }, .{ .key = "fn+h", .action = "help" } });
        const is_pinyin = std.mem.eql(u8, self.current().title, "Input language");
        var line: [64]u8 = undefined;
        var caps: [4]Cap = undefined;
        const shows_field = is_pinyin and self.part > 0;
        // One block, centred between the progress segments and the hint bar, kept clear of it.
        const lesson = ui.column().grow().alignment(.center).justify(.center).gap(.small).paddingBottom(.small).children(.{
            ui.text(self.current().title).color(.highlight),
            ui.prompt(self.promptOf(&line), kit.width - 2 * kit.ui.screen_padding.left),
        });
        // Once the input language is CN, the real field shows the spelling and its candidates.
        _ = lesson.child(if (shows_field) ui.input(&self.field, "") else capRow(ui, self.capsOf(&caps)));
        _ = lesson.children(.{
            self.sentence(ui, !shows_field),
            ui.text(if (self.isReady()) "Complete. Press Enter." else ui.print("Step {d} of {d}", .{ self.part + 1, self.steps().len })),
        });
        ui.add(.{ meter(ui, number + @intFromBool(self.isReady()), count), lesson });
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

test "the prompt shows what the steps type, and the cursor what the next key makes" {
    var line: [64]u8 = undefined;
    var practice: Practice = .init(first_five);
    _ = press(&practice, "a");
    var shown = practice.promptOf(&line);
    try std.testing.expectEqualStrings("abc", shown.text);
    try std.testing.expect(shown.typed == 1 and shown.cursor == 1);
    // A word for a key without a character.
    practice.lesson = 3;
    practice.part = 0;
    shown = practice.promptOf(&line);
    try std.testing.expectEqualStrings("Up Down - +", shown.text);
    try std.testing.expect(shown.typed == 0 and shown.cursor == 2);
    _ = practice.handleKey(.{ .key = .{ .named = .up }, .down = true });
    shown = practice.promptOf(&line);
    try std.testing.expect(shown.typed == 3 and shown.cursor == 4);
    // Done: the cursor waits after the line.
    for ([_]kit.NamedKey{ .down, .quieter, .louder }) |key| _ = practice.handleKey(.{ .key = .{ .named = key }, .down = true });
    shown = practice.promptOf(&line);
    try std.testing.expect(shown.typed == shown.text.len and shown.cursor == 0);
}

/// Checks the caps that show: their labels joined by spaces, those lit in brackets.
fn expectCaps(expected: []const u8, practice: *const Practice) !void {
    var caps: [4]Cap = undefined;
    var line: [64]u8 = undefined;
    var length: usize = 0;
    for (practice.capsOf(&caps), 0..) |cap, index| {
        const gap = if (index > 0) " " else "";
        const written = if (cap.lit) try std.fmt.bufPrint(line[length..], "{s}[{s}]", .{ gap, cap.label }) else try std.fmt.bufPrint(line[length..], "{s}{s}", .{ gap, cap.label });
        length += written.len;
    }
    try std.testing.expectEqualStrings(expected, line[0..length]);
}

test "a key lights its cap until it comes up, then the next one shows" {
    var practice: Practice = .init(first_five);
    try expectCaps("a", &practice);
    _ = press(&practice, "a");
    try expectCaps("[a]", &practice);
    _ = practice.handleKey(.{ .key = .{ .character = 'a' }, .down = false });
    try expectCaps("b", &practice);
    // A wrong key lights nothing. With two keys down at once, the newer one shows.
    _ = press(&practice, "x");
    try expectCaps("b", &practice);
    _ = press(&practice, "bc");
    try expectCaps("[c]", &practice);
    _ = practice.handleKey(.{ .key = .{ .character = 'b' }, .down = false });
    try expectCaps("[c]", &practice);
    _ = practice.handleKey(.{ .key = .{ .character = 'c' }, .down = false });
    try expectCaps("Enter", &practice);
    _ = press(&practice, "\n");
    try expectCaps("Shift A", &practice);
}

test "a modifier lights its cap while it is down, and after a tap until the next key" {
    var practice: Practice = .init(all);
    practice.lesson = 1;
    practice.modifiersChanged(.{ .shift = true });
    try expectCaps("[Shift] A", &practice);
    _ = practice.handleKey(with('A', .shift));
    practice.modifiersChanged(.{});
    try expectCaps("[Shift] [A]", &practice);
    // Lock Shift takes two taps. One of another modifier lights none.
    practice.done = null;
    practice.lesson = 6;
    practice.part = 0;
    practice.modifiersChanged(.{ .sym = true });
    practice.modifiersChanged(.{});
    practice.modifiersChanged(.{ .shift = true });
    practice.modifiersChanged(.{});
    try expectCaps("[Shift] Shift a", &practice);
    practice.modifiersChanged(.{ .shift = true });
    try expectCaps("[Shift] [Shift] a", &practice);
    practice.modifiersChanged(.{});
    // A wrong key uses the taps up.
    _ = press(&practice, "x");
    try expectCaps("Shift Shift a", &practice);
}

test "esc and tab light their caps while they are down" {
    var practice: Practice = .init(first_five);
    practice.lesson = 4;
    practice.touched(.esc, true);
    try expectCaps("[Esc]", &practice);
    practice.touched(.esc, false);
    _ = practice.tapped(.esc);
    try expectCaps("Hold Esc", &practice);
    practice.touched(.esc, true);
    practice.held(.esc);
    try expectCaps("[Hold Esc]", &practice);
    practice.touched(.esc, false);
    try expectCaps("Tab", &practice);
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
