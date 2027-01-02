//! The Key Lab screen: the keyboard of the device with the typed keys lit, a panel with the
//! ASCII code of the key shown, and the last eight presses below. Space replays them.

const std = @import("std");
const kit = @import("kit");
const history = @import("history.zig");

const History = history.History;

/// The guide for the first time, until a key is typed.
const guide = [_][]const u8{ "Press a key to see its place, its code", "and its bits. Space plays them again." };

/// How long each press shows during a replay.
const step_ms = 400;

const key_width = 17;
const key_height = 20;
const panel: kit.Rect = .{ .x = 225, .y = 24, .w = 90, .h = 89 };

fn keyRect(row: usize, column: usize) kit.Rect {
    return .{ .x = 6 + 19 * @as(i32, @intCast(column)), .y = 24 + 23 * @as(i32, @intCast(row)), .w = key_width, .h = key_height };
}

fn slotRect(index: usize) kit.Rect {
    return .{ .x = 6 + 39 * @as(i32, @intCast(index)), .y = 121, .w = 36, .h = 24 };
}

/// One character in the middle of a rectangle.
fn drawCentred(canvas: *kit.Canvas, rect: kit.Rect, character: u8, color: kit.Color) void {
    const x = rect.x + @divTrunc(rect.w - kit.mono.advance + 1, 2);
    const y = rect.y + @divTrunc(rect.h - kit.mono.cap_height + 1, 2);
    kit.mono.draw(canvas, x, y, &.{character}, color);
}

/// The keys that the hint bar has no room for, for the help on Fn+H.
const other_keys = [_]kit.widgets.Hint{.{ .key = "0-9", .action = "Type" }};

pub const KeyLab = struct {
    history: History = .{},
    /// The press shown during a replay.
    replay: ?usize = null,
    replay_ms: u32 = 0,

    /// The presses of the design's picture: QUBIX, with X shown. For the documentation's
    /// snapshot.
    pub fn sketched() KeyLab {
        var key_lab: KeyLab = .{};
        for ("qubix") |character| key_lab.history.add(history.shown(character).?);
        return key_lab;
    }

    /// The character the panel shows: the one being replayed, or the last typed.
    pub fn current(self: *const KeyLab) ?u8 {
        if (self.replay) |index| return self.history.characters[index];
        return self.history.last();
    }

    pub fn handleKey(self: *KeyLab, event: kit.KeyEvent) kit.Action {
        // Each press counts once, however long the key is held.
        if (!event.down or event.repeat or event.ctrl or event.alt) return .none;
        switch (event.key) {
            .character => |character| if (history.shown(character)) |key| {
                self.replay = null;
                self.history.add(key);
            },
            .named => |named| switch (named) {
                .space => if (self.history.count > 0) {
                    self.replay = 0;
                    self.replay_ms = 0;
                },
                .esc => {
                    if (self.history.count == 0) return .quit;
                    self.* = .{};
                },
                else => {},
            },
        }
        return .none;
    }

    pub fn tickInterval(self: *const KeyLab) ?u32 {
        if (self.replay == null) return null;
        return step_ms - self.replay_ms;
    }

    pub fn tick(self: *KeyLab, elapsed_ms: u32) void {
        if (self.replay == null) return;
        self.replay_ms +|= elapsed_ms;
        while (self.replay_ms >= step_ms) {
            self.replay_ms -= step_ms;
            const next = self.replay.? + 1;
            if (next == self.history.count) {
                self.replay = null;
                self.replay_ms = 0;
                return;
            }
            self.replay = next;
        }
    }

    /// The keys typed before the one shown, lit in the main colour.
    fn isEarlier(self: *const KeyLab, character: u8) bool {
        const shown_until = self.replay orelse self.history.count;
        return std.mem.indexOfScalar(u8, self.history.items()[0..shown_until], character) != null;
    }

    fn renderKeyboard(self: *const KeyLab, canvas: *kit.Canvas, theme: *const kit.Theme) void {
        const shown = self.current();
        for (history.layout, 0..) |keys, row| for (keys, 0..) |character, column| {
            const rect = keyRect(row, column);
            if (character == '_') {
                canvas.stroke(rect, 1, theme.tile);
                continue;
            }
            if (shown == character) {
                canvas.fill(rect, theme.highlight);
                drawCentred(canvas, rect, character, theme.background);
            } else if (self.isEarlier(character)) {
                canvas.fill(rect, theme.main);
                drawCentred(canvas, rect, character, theme.text_on_main);
            } else {
                canvas.fill(rect, theme.tile);
                drawCentred(canvas, rect, character, theme.name);
            }
        };
    }

    fn renderPanel(self: *const KeyLab, canvas: *kit.Canvas, theme: *const kit.Theme) void {
        canvas.fill(panel, theme.tile);
        const shown = self.current();
        kit.mono.draw(canvas, panel.x + 13, panel.y + 9, "Key", theme.text);
        kit.mono.draw(canvas, panel.x + 61, panel.y + 9, if (shown) |character| &.{character} else "-", theme.highlight);
        kit.mono.draw(canvas, panel.x + 13, panel.y + 30, "ASCII", theme.text);
        var buffer: [4]u8 = undefined;
        const code = if (shown) |character| std.fmt.bufPrint(&buffer, "{d}", .{character}) catch unreachable else "--";
        kit.mono.draw(canvas, panel.x + 57, panel.y + 30, code, theme.name);
        const values = history.bits(shown orelse 0);
        for (values, 0..) |bit, index| {
            const x = panel.x + 7 + 10 * @as(i32, @intCast(index));
            canvas.fill(.{ .x = x, .y = panel.y + 55, .w = 7, .h = 24 }, theme.background);
            if (bit)
                canvas.fill(.{ .x = x, .y = panel.y + 55, .w = 7, .h = 24 }, theme.highlight)
            else
                canvas.fill(.{ .x = x, .y = panel.y + 73, .w = 7, .h = 6 }, theme.main);
        }
    }

    /// What to do and what will be here, in place of the presses. It is there at every start, so nobody has to look for it.
    fn renderGuide(canvas: *kit.Canvas, theme: *const kit.Theme) void {
        const first = slotRect(0);
        for (guide, 0..) |line, index| kit.mono.draw(canvas, first.x, first.y - 2 + 15 * @as(i32, @intCast(index)), line, theme.name);
    }

    fn renderHistory(self: *const KeyLab, canvas: *kit.Canvas, theme: *const kit.Theme) void {
        if (self.history.count == 0) return renderGuide(canvas, theme);
        for (0..History.capacity) |index| {
            const rect = slotRect(index);
            if (index >= self.history.count) {
                canvas.fill(rect, theme.tile);
                drawCentred(canvas, rect, '-', theme.text);
            } else if (self.replay == index) {
                canvas.fill(rect, theme.highlight);
                drawCentred(canvas, rect, self.history.characters[index], theme.background);
            } else {
                canvas.fill(rect, theme.tile);
                drawCentred(canvas, rect, self.history.characters[index], theme.name);
            }
        }
    }

    fn hints(self: *const KeyLab) []const kit.widgets.Hint {
        return if (self.history.count == 0) &.{
            .{ .key = "A-Z", .action = "Type" },
            .{ .key = "Esc", .action = "Back" },
        } else &.{
            .{ .key = "A-Z", .action = "Type" },
            .{ .key = "Spc", .action = "Play" },
            .{ .key = "Esc", .action = "Clear" },
        };
    }

    pub fn render(self: *const KeyLab, canvas: *kit.Canvas, context: kit.Context) void {
        const theme = context.theme;
        canvas.clear(theme.background);
        self.renderKeyboard(canvas, theme);
        self.renderPanel(canvas, theme);
        self.renderHistory(canvas, theme);
        kit.widgets.drawTitleBar(canvas, theme, if (self.replay == null) "Key Lab / Live" else "Key Lab / Replay", context.status);
        kit.widgets.drawHintBar(canvas, theme, self.hints(), null);
        kit.help.offer(context, self.hints(), &other_keys);
    }
};

var test_canvas: kit.Canvas = .{};

fn press(key_lab: *KeyLab, key: @FieldType(kit.KeyEvent, "key")) kit.Action {
    return key_lab.handleKey(.{ .key = key, .down = true });
}

fn typeText(key_lab: *KeyLab, text: []const u8) void {
    for (text) |character| _ = press(key_lab, .{ .character = character });
}

test "the guide fits below the keyboard" {
    for (guide) |line| try std.testing.expect(slotRect(0).x + kit.mono.measure(line) <= kit.width);
}

test "ten keys typed, the last eight replayed in order, and then live again" {
    var key_lab: KeyLab = .{};
    typeText(&key_lab, "keyboard42");
    try std.testing.expectEqualStrings("YBOARD42", key_lab.history.items());
    try std.testing.expectEqual(null, key_lab.tickInterval());
    _ = press(&key_lab, .{ .named = .space });
    var seen: [History.capacity]u8 = undefined;
    for (&seen) |*character| {
        character.* = key_lab.current().?;
        key_lab.tick(step_ms);
    }
    try std.testing.expectEqualStrings("YBOARD42", &seen);
    try std.testing.expectEqual(null, key_lab.replay);
    try std.testing.expectEqual(null, key_lab.tickInterval());
    try std.testing.expectEqual('2', key_lab.current().?);
}

test "Esc stops a replay and clears the history, then quits" {
    var key_lab: KeyLab = .sketched();
    _ = press(&key_lab, .{ .named = .space });
    key_lab.tick(step_ms + 10);
    try std.testing.expectEqual('U', key_lab.current().?);
    try std.testing.expectEqual(kit.Action.none, press(&key_lab, .{ .named = .esc }));
    try std.testing.expectEqual(null, key_lab.replay);
    try std.testing.expectEqual(0, key_lab.history.count);
    try std.testing.expectEqual(kit.Action.quit, press(&key_lab, .{ .named = .esc }));
}

test "typing during a replay stops it, and other keys are left out" {
    var key_lab: KeyLab = .sketched();
    _ = press(&key_lab, .{ .named = .space });
    typeText(&key_lab, "!?");
    _ = key_lab.handleKey(.{ .key = .{ .character = 'c' }, .down = true, .ctrl = true });
    try std.testing.expectEqual(0, key_lab.replay.?);
    typeText(&key_lab, "7");
    try std.testing.expectEqual(null, key_lab.replay);
    try std.testing.expectEqualStrings("QUBIX7", key_lab.history.items());
}

test "a held key is one press, and a held Space doesn't start the replay again" {
    var key_lab: KeyLab = .{};
    typeText(&key_lab, "ab");
    for (0..20) |_| _ = key_lab.handleKey(.{ .key = .{ .character = 'b' }, .down = true, .repeat = true });
    try std.testing.expectEqualStrings("AB", key_lab.history.items());
    _ = press(&key_lab, .{ .named = .space });
    for (0..30) |_| {
        _ = key_lab.handleKey(.{ .key = .{ .named = .space }, .down = true, .repeat = true });
        key_lab.tick(30);
    }
    try std.testing.expectEqual(null, key_lab.replay);
}

test "Fn+H opens the help, and Esc closes it without leaving the game" {
    var key_lab: KeyLab = .sketched();
    const theme = kit.BuiltInTheme.default.load();
    const context: kit.Context = .{ .theme = &theme, .status = .{} };
    var help: kit.help.Layer = .{};
    var held: kit.HeldKeys = .{};
    for ([_]kit.NamedKey{ .help, .esc }, [_]bool{ true, false }) |name, is_open| {
        const event: kit.KeyEvent = .{ .key = .{ .named = name }, .down = true };
        try std.testing.expectEqual(kit.Action.none, help.handleKey(&key_lab, &held, event, &test_canvas, context));
        try std.testing.expectEqual(is_open, help.is_open);
    }
    // The help adds no key that the hints have, and each one types.
    for (key_lab.hints()) |hint| for (other_keys) |other| try std.testing.expect(!std.mem.eql(u8, hint.key, other.key));
    typeText(&key_lab, "09");
    try std.testing.expectEqualStrings("QUBIX09", key_lab.history.items());
}

test "every state renders in both themes" {
    for ([_]kit.BuiltInTheme{ .default, .orange }) |name| {
        const theme = name.load();
        const context: kit.Context = .{ .theme = &theme, .status = .{} };
        var key_lab: KeyLab = .{};
        key_lab.render(&test_canvas, context);
        key_lab = .sketched();
        key_lab.render(&test_canvas, context);
        _ = press(&key_lab, .{ .named = .space });
        key_lab.render(&test_canvas, context);
    }
}

test "random keys keep at most eight presses, and Esc always leads out" {
    const theme = kit.BuiltInTheme.default.load();
    const context: kit.Context = .{ .theme = &theme, .status = .{} };
    var prng: std.Random.DefaultPrng = .init(0x4e7b);
    const random = prng.random();
    var key_lab: KeyLab = .{};
    for (0..5000) |step| {
        const choice = random.uintLessThan(u8, 20);
        const key: @FieldType(kit.KeyEvent, "key") = switch (choice) {
            0...2 => .{ .named = .space },
            3 => .{ .named = .enter },
            4 => .{ .named = .left },
            5 => .{ .named = .esc },
            else => .{ .character = random.intRangeAtMost(u8, '!', '~') },
        };
        if (press(&key_lab, key) == .quit) {
            try std.testing.expectEqual(0, key_lab.history.count);
            continue;
        }
        if (random.boolean()) key_lab.tick(random.uintLessThan(u32, 900));
        try std.testing.expect(key_lab.history.count <= History.capacity);
        for (key_lab.history.items()) |character| try std.testing.expect(history.place(character) != null);
        if (key_lab.replay) |index| try std.testing.expect(index < key_lab.history.count);
        if (step % 25 == 0) key_lab.render(&test_canvas, context);
        if (step % 100 == 0) {
            var copy = key_lab;
            const first = press(&copy, .{ .named = .esc });
            try std.testing.expect(first == .quit or press(&copy, .{ .named = .esc }) == .quit);
        }
    }
}
