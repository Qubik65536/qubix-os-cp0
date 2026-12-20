//! The calculator's screen: a history of results above a prompt.
//!
//! Letters type, so the history moves with Fn+F and Fn+X. Enter on an older line puts it back
//! in the prompt to edit and run again.

const std = @import("std");
const kit = @import("kit");
const expression = @import("expression.zig");

const max_input = 38;
const max_history = 32;
const visible_rows = 5;
const row_height = 20;
const history_top = 24;
const prompt_rect: kit.Rect = .{ .x = 4, .y = 128, .w = 312, .h = 23 };

const Entry = struct {
    input: [max_input]u8 = undefined,
    input_len: usize = 0,
    output: [40]u8 = undefined,
    output_len: usize = 0,
    is_error: bool = false,

    fn inputText(self: *const Entry) []const u8 {
        return self.input[0..self.input_len];
    }

    fn outputText(self: *const Entry) []const u8 {
        return self.output[0..self.output_len];
    }
};

/// A line cut to fit `room` pixels, ending in ~ when it was cut.
fn fitted(text: []const u8, room: i32, buffer: []u8) []const u8 {
    const characters: usize = @intCast(@max(1, @divTrunc(room, kit.mono.advance)));
    if (text.len <= characters) return text;
    @memcpy(buffer[0 .. characters - 1], text[0 .. characters - 1]);
    buffer[characters - 1] = '~';
    return buffer[0..characters];
}

pub const Calculator = struct {
    session: expression.Session = .{},
    history: [max_history]Entry = undefined,
    count: usize = 0,
    prompt: [max_input]u8 = undefined,
    length: usize = 0,
    /// A history line chosen with Fn+F/X, counted from the newest.
    selected: ?usize = null,

    fn text(self: *const Calculator) []const u8 {
        return self.prompt[0..self.length];
    }

    fn add(self: *Calculator, line: Entry) void {
        if (self.count == max_history) {
            std.mem.copyForwards(Entry, self.history[0 .. max_history - 1], self.history[1..max_history]);
            self.count -= 1;
        }
        self.history[self.count] = line;
        self.count += 1;
    }

    /// The entry `back` lines before the newest.
    fn entry(self: *const Calculator, back: usize) *const Entry {
        return &self.history[self.count - 1 - back];
    }

    fn runPrompt(self: *Calculator) void {
        const line = std.mem.trim(u8, self.text(), " ");
        if (line.len == 0) return;
        var result: Entry = .{ .input_len = line.len };
        @memcpy(result.input[0..line.len], line);
        var number: [32]u8 = undefined;
        const output = if (self.session.run(line)) |outcome| switch (outcome) {
            .value => |value| std.fmt.bufPrint(&result.output, "= {s}", .{expression.format(value, &number)}),
            .defined => |name| std.fmt.bufPrint(&result.output, "defined {s}", .{name}),
            .angle => |angle| std.fmt.bufPrint(&result.output, "angles in {t}", .{angle}),
        } else |err| blk: {
            result.is_error = true;
            break :blk std.fmt.bufPrint(&result.output, "? {s}", .{expression.describe(err)});
        };
        result.output_len = (output catch unreachable).len;
        self.add(result);
        self.length = 0;
    }

    fn typeCharacter(self: *Calculator, character: u8) void {
        self.selected = null;
        if (self.length == self.prompt.len) return;
        self.prompt[self.length] = character;
        self.length += 1;
    }

    pub fn handleKey(self: *Calculator, event: kit.KeyEvent) kit.Action {
        if (!event.down) return .none;
        switch (event.key) {
            .character => |character| {
                if (event.ctrl and character == 'u') {
                    self.length = 0;
                } else if (!event.ctrl and !event.alt) self.typeCharacter(character);
            },
            .named => |named| switch (named) {
                .esc => {
                    if (self.selected == null) return .quit;
                    self.selected = null;
                },
                .space => self.typeCharacter(' '),
                .backspace => self.length -|= 1,
                .up => if (self.count > 0) {
                    self.selected = if (self.selected) |back| @min(back + 1, self.count - 1) else 0;
                },
                .down => if (self.selected) |back| {
                    self.selected = if (back == 0) null else back - 1;
                },
                .enter => if (self.selected) |back| {
                    const chosen = self.entry(back).inputText();
                    @memcpy(self.prompt[0..chosen.len], chosen);
                    self.length = chosen.len;
                    self.selected = null;
                } else self.runPrompt(),
                else => {},
            },
        }
        return .none;
    }

    fn renderHistory(self: *const Calculator, canvas: *kit.Canvas, theme: *const kit.Theme) void {
        const newest_shown = if (self.selected) |back| back -| (visible_rows - 1) else 0;
        const shown = @min(self.count - newest_shown, visible_rows);
        for (0..shown) |row| {
            const back = newest_shown + shown - 1 - row;
            const line = self.entry(back);
            const y = history_top + @as(i32, @intCast(row)) * row_height;
            const is_selected = self.selected == back;
            if (is_selected) canvas.fill(.{ .x = 4, .y = y - 5, .w = 312, .h = row_height - 1 }, theme.selected_tile);
            const output_width = kit.mono.measure(line.outputText());
            var buffer: [max_input]u8 = undefined;
            const input = fitted(line.inputText(), 312 - 24 - output_width, &buffer);
            const filled = is_selected and theme.selected == .fill;
            kit.mono.draw(canvas, 10, y, input, if (filled) theme.text_on_main else theme.text);
            kit.mono.drawRightAligned(canvas, 310, y, line.outputText(), if (line.is_error) theme.highlight else if (filled) theme.text_on_main else theme.name);
        }
    }

    pub fn render(self: *const Calculator, canvas: *kit.Canvas, context: kit.Context) void {
        const theme = context.theme;
        canvas.clear(theme.background);
        kit.wallpaper.drawDots(canvas, theme);
        if (self.count == 0) {
            kit.mono.draw(canvas, 10, 34, "Type 1 + 2 and press Enter.", theme.name);
            kit.mono.draw(canvas, 10, 56, "square(x) = x^2 defines a function,", theme.text);
            kit.mono.draw(canvas, 10, 72, "r = 2 a variable, ans the last result.", theme.text);
            kit.mono.draw(canvas, 10, 94, "deg and rad switch the angle unit.", theme.text);
        } else self.renderHistory(canvas, theme);
        kit.widgets.drawTextField(canvas, theme, prompt_rect, ">", self.text());
        kit.widgets.drawTitleBar(canvas, theme, if (self.session.angle == .degrees) "calculator  deg" else "calculator", context.status);
        kit.widgets.drawHintBar(canvas, theme, if (self.selected == null) &.{
            .{ .key = "ent", .action = "run" },
            .{ .key = "fn+f/x", .action = "history" },
            .{ .key = "esc", .action = "quit" },
        } else &.{
            .{ .key = "ent", .action = "edit" },
            .{ .key = "fn+f/x", .action = "history" },
            .{ .key = "esc", .action = "back" },
        }, null);
    }
};

fn typeLine(calculator: *Calculator, line: []const u8) void {
    for (line) |character| _ = calculator.handleKey(if (character == ' ')
        .{ .key = .{ .named = .space }, .down = true }
    else
        .{ .key = .{ .character = character }, .down = true });
    _ = press(calculator, .enter);
}

fn press(calculator: *Calculator, named: kit.NamedKey) kit.Action {
    return calculator.handleKey(.{ .key = .{ .named = named }, .down = true });
}

test "lines run and land in the history" {
    var calculator: Calculator = .{};
    typeLine(&calculator, "square(x) = x^2");
    typeLine(&calculator, "square(12)");
    typeLine(&calculator, "1 / 0");
    try std.testing.expectEqual(3, calculator.count);
    try std.testing.expectEqualStrings("defined square", calculator.entry(2).outputText());
    try std.testing.expectEqualStrings("= 144", calculator.entry(1).outputText());
    try std.testing.expectEqualStrings("? division by zero", calculator.entry(0).outputText());
    try std.testing.expectEqual(0, calculator.length);
}

test "an older line comes back to edit" {
    var calculator: Calculator = .{};
    typeLine(&calculator, "2 * 3");
    typeLine(&calculator, "7");
    _ = press(&calculator, .up);
    _ = press(&calculator, .up);
    try std.testing.expectEqual(1, calculator.selected.?);
    _ = press(&calculator, .enter);
    try std.testing.expectEqualStrings("2 * 3", calculator.text());
    _ = press(&calculator, .backspace);
    _ = calculator.handleKey(.{ .key = .{ .character = '4' }, .down = true });
    _ = press(&calculator, .enter);
    try std.testing.expectEqualStrings("= 8", calculator.entry(0).outputText());
}

test "Esc leaves a selection first, then quits" {
    var calculator: Calculator = .{};
    typeLine(&calculator, "1");
    _ = press(&calculator, .up);
    try std.testing.expectEqual(kit.Action.none, press(&calculator, .esc));
    try std.testing.expectEqual(null, calculator.selected);
    try std.testing.expectEqual(kit.Action.quit, press(&calculator, .esc));
}

test "the history keeps the newest lines" {
    var calculator: Calculator = .{};
    for (0..max_history + 5) |_| typeLine(&calculator, "1 + 1");
    try std.testing.expectEqual(max_history, calculator.count);
}

var test_canvas: kit.Canvas = .{};

test "random keys keep the selection in the history and never crash" {
    const theme = kit.BuiltInTheme.orange.load();
    const context: kit.Context = .{ .theme = &theme, .status = .{} };
    var prng: std.Random.DefaultPrng = .init(0xc41c);
    const random = prng.random();
    const keys = [_]kit.NamedKey{ .enter, .space, .backspace, .up, .down, .up, .enter };
    var calculator: Calculator = .{};
    for (0..5000) |step| {
        const event: kit.KeyEvent = if (random.boolean())
            .{ .key = .{ .character = "0123456789+-*/^().=xsqrtpie"[random.uintLessThan(usize, 27)] }, .down = true }
        else
            .{ .key = .{ .named = keys[random.uintLessThan(usize, keys.len)] }, .down = true };
        _ = calculator.handleKey(event);
        if (calculator.selected) |back| try std.testing.expect(back < calculator.count);
        try std.testing.expect(calculator.length <= max_input);
        if (step % 20 == 0) calculator.render(&test_canvas, context);
    }
}
