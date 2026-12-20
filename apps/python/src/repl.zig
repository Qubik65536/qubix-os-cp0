//! The interactive prompt's screen: the entries and answers scroll up, and the entry being
//! typed is at the bottom, after the language's prompt. Enter runs it in the interpreter,
//! Up and Down recall earlier ones, Ctrl+C stops a running entry, and Esc or Ctrl+D on an
//! empty line leaves.

const std = @import("std");
const kit = @import("kit");
const dialects = @import("dialect.zig");
const language = @import("language.zig");
const ptys = @import("pty.zig");
const sessions = @import("session.zig");
const transcript = @import("transcript.zig");
const LineEditor = @import("line_editor.zig").LineEditor;

const Language = language.Language;
const Session = sessions.Session;
const Transcript = transcript.Transcript;

pub const visible_rows = 7;
const row_height = 18;
/// The top of the capital letters in the first row.
const first_row_y = 24;
const text_x = 5;
pub const columns = 39;
/// Output keeps the fast poll this long. Then the screen polls less often, to save power.
const busy_ms = 2000;
const busy_poll_ms = 30;
const idle_poll_ms = 200;
const spin_ms = 120;
const spinner = "-\\|/";

pub const Outcome = enum { stay, leave };

/// Screens for the documentation: the sketch's conversion, a block being typed, an error,
/// and an entry that is still running.
pub const Example = enum { sketch, more, failure, busy };

/// A row of the screen: part of a line of the transcript, or the entry being typed.
const Row = struct { line: ?usize, part: usize = 0 };

/// What the documentation's screens show in a language: the sketch's conversion and the
/// next entry, a block being typed, an entry that fails, and one that runs long.
const Samples = struct {
    entry: []const u8,
    value: []const u8,
    next: []const u8,
    block: [2][]const u8,
    failed_entry: []const u8,
    failure: []const []const u8,
    busy: []const u8,
};

/// The samples of a language with a prompt.
fn samplesOf(chosen: Language) ?Samples {
    return switch (chosen) {
        .python => .{
            .entry = "21 * 9 / 5 + 32",
            .value = "69.8",
            .next = "25 * 9 / 5 + 32",
            .block = .{ "def fahrenheit(c):", "    return c * 9 / 5 + 32" },
            .failed_entry = "21 * 9 / 5 +",
            .failure = &.{ "  File \"<stdin>\", line 1", "    21 * 9 / 5 +", "                ^", "SyntaxError: invalid syntax" },
            .busy = "sum(range(10 ** 9))",
        },
        .ocaml => .{
            .entry = "21. *. 9. /. 5. +. 32.;;",
            .value = "- : float = 69.8",
            .next = "25. *. 9. /. 5. +. 32.;;",
            .block = .{ "let fahrenheit c =", "  c *. 9. /. 5. +. 32.;;" },
            .failed_entry = "21. *. 9. /. 5. +.;;",
            .failure = &.{ "Line 1, characters 20-22:", "Error: Syntax error" },
            .busy = "let rec loop () = loop () in loop ();;",
        },
        .rust => null,
    };
}

pub const Repl = struct {
    language: Language = .python,
    dialect: dialects.Dialect = dialects.of(.python).?,
    session: Session = .showing(dialects.of(.python).?, .ended),
    lines: Transcript = .{},
    editor: LineEditor = .{},
    /// How many rows the view is scrolled back from the newest.
    scroll: usize = 0,
    /// Why there is no interpreter, shown instead of it.
    problem: ?[]const u8 = null,
    problem_buffer: [80]u8 = undefined,
    /// Time since the last output or key, and for the busy indicator.
    quiet_ms: u32 = 0,
    spin_ms: u32 = 0,

    /// The language must have a prompt.
    fn reset(self: *Repl, chosen: Language) void {
        self.language = chosen;
        self.dialect = dialects.of(chosen).?;
        self.session = .showing(self.dialect, .ended);
        self.lines.clear();
        self.editor.clear();
        self.scroll = 0;
        self.problem = null;
        self.quiet_ms = 0;
        self.spin_ms = 0;
    }

    /// Starts the language's interpreter in `folder`. The history of entries stays from
    /// the last time, for Up to recall.
    pub fn open(self: *Repl, chosen: Language, environment: *const std.process.Environ.Map, folder: ?[]const u8) void {
        self.reset(chosen);
        if (!ptys.supported) {
            self.problem = "The interactive prompt needs Linux or macOS.";
            return;
        }
        self.session = Session.start(self.dialect, environment, folder) catch |err| {
            self.problem = std.fmt.bufPrint(&self.problem_buffer, "{t} didn't start: {t}.", .{ self.dialect.tool, err }) catch "It didn't start.";
            return;
        };
    }

    /// The same with the fake interpreter of session.zig, for the tests.
    pub fn openFake(self: *Repl, chosen: Language, fake: *sessions.Fake) void {
        self.reset(chosen);
        self.session = .startFake(self.dialect, fake);
    }

    /// Stops the interpreter.
    pub fn close(self: *Repl) void {
        self.session.end();
    }

    /// Whether a further line of an entry is being typed.
    fn isContinuing(self: *const Repl) bool {
        return self.session.state == .more;
    }

    /// Enter: runs the entry, or sends a line of it, or a line of input to a running entry.
    fn enter(self: *Repl) Outcome {
        const text = self.editor.line();
        switch (self.session.state) {
            .starting => return .stay,
            .ended => return .leave,
            .busy => {
                self.lines.add(.input, text);
                self.session.sendInput(text);
            },
            .ready, .more => {
                self.lines.add(if (self.isContinuing()) .continuation else .entry, text);
                self.editor.remember(text);
                self.session.send(text);
            },
        }
        self.editor.clear();
        return .stay;
    }

    /// Ctrl+C: stops a running entry, or drops an unfinished one, or the line being typed.
    fn cancel(self: *Repl) void {
        switch (self.session.state) {
            .busy => self.session.interrupt(),
            .more => {
                self.session.interrupt();
                self.session.state = .busy;
            },
            else => {},
        }
        self.editor.clear();
    }

    fn leave(self: *Repl) Outcome {
        self.close();
        return .leave;
    }

    fn handleControl(self: *Repl, character: u8) Outcome {
        switch (std.ascii.toLower(character)) {
            'c' => self.cancel(),
            'd' => if (self.editor.len == 0) return self.leave() else self.editor.deleteUnder(),
            'a' => self.editor.moveHome(),
            'e' => self.editor.moveEnd(),
            'u' => self.editor.clear(),
            'l' => self.lines.clear(),
            else => {},
        }
        return .stay;
    }

    fn rowsTotal(self: *const Repl) usize {
        var total: usize = @intFromBool(self.session.state != .ended);
        for (0..self.lines.count) |index| total += self.rowsOf(self.lines.get(index));
        return total;
    }

    fn scrollBy(self: *Repl, rows: isize) void {
        const most: isize = @intCast(self.rowsTotal() -| visible_rows);
        self.scroll = @intCast(std.math.clamp(@as(isize, @intCast(self.scroll)) + rows, 0, most));
    }

    pub fn handleKey(self: *Repl, event: kit.KeyEvent) Outcome {
        if (!event.down) return .stay;
        self.quiet_ms = 0;
        if (self.problem != null or self.session.state == .ended) return self.leave();
        if (event.key == .named and !event.ctrl) switch (event.key.named) {
            .pgup => return self.scrollStay(-1),
            .pgdn => return self.scrollStay(1),
            else => {},
        };
        self.scroll = 0;
        if (event.alt) return .stay;
        switch (event.key) {
            .character => |character| {
                if (event.ctrl) return self.handleControl(character);
                if (character >= 0x20 and character <= 0x7e) self.editor.insert(&.{character});
            },
            .named => |named| switch (named) {
                .enter => return self.enter(),
                .esc => if (self.editor.len == 0) return self.leave() else self.editor.clear(),
                .space => self.editor.insert(" "),
                .tab => self.editor.insert("    "),
                .backspace => self.editor.deleteBefore(),
                .delete => self.editor.deleteUnder(),
                .left => self.editor.moveLeft(),
                .right => self.editor.moveRight(),
                .home => self.editor.moveHome(),
                .end => self.editor.moveEnd(),
                .up => self.editor.recall(true),
                .down => self.editor.recall(false),
                else => {},
            },
        }
        return .stay;
    }

    /// PgUp shows older rows and PgDn newer ones, a screen at a time.
    fn scrollStay(self: *Repl, direction: isize) Outcome {
        self.scrollBy(-direction * (visible_rows - 1));
        return .stay;
    }

    pub fn tickInterval(self: *const Repl) ?u32 {
        if (!self.session.isRunning()) return null;
        const state = self.session.state;
        if (state == .busy or state == .starting or self.quiet_ms < busy_ms) return busy_poll_ms;
        return idle_poll_ms;
    }

    pub fn tick(self: *Repl, elapsed_ms: u32) void {
        self.quiet_ms +|= elapsed_ms;
        self.spin_ms +%= elapsed_ms;
        if (self.session.poll(&self.lines)) self.quiet_ms = 0;
    }

    /// Puts the screen in a state for a documentation snapshot, without an interpreter. The
    /// language must have a prompt.
    pub fn showExample(self: *Repl, chosen: Language, example: Example) void {
        self.reset(chosen);
        self.editor = .{};
        const sample = samplesOf(chosen).?;
        self.lines.add(.entry, sample.entry);
        self.lines.add(.output, sample.value);
        self.editor.remember(sample.entry);
        var state: sessions.State = .ready;
        switch (example) {
            .sketch => self.editor.insert(sample.next),
            .more => {
                self.lines.add(.entry, sample.block[0]);
                self.editor.insert(sample.block[1]);
                state = .more;
            },
            .failure => {
                self.lines.add(.entry, sample.failed_entry);
                for (sample.failure) |text| self.lines.add(.failure, text);
            },
            .busy => {
                self.lines.add(.entry, sample.busy);
                self.spin_ms = spin_ms;
                state = .busy;
            },
        }
        self.session = .showing(self.dialect, state);
    }

    /// How many rows a line takes, wrapped at the width of the screen.
    fn rowsOf(self: *const Repl, line: *const transcript.Line) usize {
        const mark = self.markOf(line.kind);
        const length = if (mark.len > 0) mark.len + 1 + line.len else line.len;
        return @max(1, (length + columns - 1) / columns);
    }

    /// The prompt shown before a line of an entry, with its space.
    fn markOf(self: *const Repl, kind: transcript.Kind) []const u8 {
        return switch (kind) {
            .entry => self.dialect.mark,
            .continuation => self.dialect.continuation_mark,
            else => "",
        };
    }

    /// The rows that the view shows, top first. Returns how many.
    fn visible(self: *const Repl, rows: *[visible_rows]Row) usize {
        var reversed: [visible_rows]Row = undefined;
        var count: usize = 0;
        var skipped: usize = 0;
        const has_entry_row = self.session.state != .ended;
        if (has_entry_row) {
            if (self.scroll == 0) {
                reversed[0] = .{ .line = null };
                count = 1;
            } else skipped = 1;
        }
        var index = self.lines.count;
        while (index > 0 and count < visible_rows) {
            index -= 1;
            var part = self.rowsOf(self.lines.get(index));
            while (part > 0 and count < visible_rows) {
                part -= 1;
                if (skipped < self.scroll) {
                    skipped += 1;
                    continue;
                }
                reversed[count] = .{ .line = index, .part = part };
                count += 1;
            }
        }
        for (0..count) |position| rows[position] = reversed[count - 1 - position];
        return count;
    }

    fn renderLine(self: *const Repl, canvas: *kit.Canvas, theme: *const kit.Theme, y: i32, line: *const transcript.Line, part: usize) void {
        var buffer: [8 + transcript.max_text]u8 = undefined;
        const mark = self.markOf(line.kind);
        const text = if (line.kind == .entry or line.kind == .continuation)
            std.fmt.bufPrint(&buffer, "{s} {s}", .{ mark, line.slice() }) catch line.slice()
        else
            line.slice();
        const start = @min(part * columns, text.len);
        const shown = text[start..@min(text.len, start + columns)];
        const color = switch (line.kind) {
            .entry, .continuation, .input => theme.name,
            .output => theme.highlight,
            .failure => theme.icon,
            .notice => theme.text,
        };
        // A bar beside errors, so that they stand out by more than their colour.
        if (line.kind == .failure) canvas.fill(.{ .x = 1, .y = y - 3, .w = 2, .h = row_height }, color);
        kit.mono.draw(canvas, text_x, y, shown, color);
    }

    fn renderEntry(self: *const Repl, canvas: *kit.Canvas, theme: *const kit.Theme, y: i32) void {
        const state = self.session.state;
        const working = state == .busy or state == .starting;
        var mark_buffer: [1]u8 = undefined;
        const mark: []const u8 = if (working) blk: {
            mark_buffer[0] = spinner[(self.spin_ms / spin_ms) % spinner.len];
            break :blk &mark_buffer;
        } else if (self.isContinuing()) self.dialect.continuation_mark else self.dialect.mark;
        kit.mono.draw(canvas, text_x, y, mark, theme.highlight);
        const left = text_x + kit.mono.measure(mark) + kit.mono.advance;
        if (state == .starting and self.editor.len == 0) {
            var buffer: [32]u8 = undefined;
            const text = std.fmt.bufPrint(&buffer, "starting {t}", .{self.dialect.tool}) catch "starting";
            kit.mono.draw(canvas, left, y, text, theme.text);
            return;
        }
        const room = columns - mark.len - 1;
        const cursor = self.editor.cursor;
        const start = if (cursor < room) 0 else cursor + 1 - room;
        const line = self.editor.line();
        kit.mono.draw(canvas, left, y, line[start..@min(line.len, start + room)], theme.name);
        const x = left + @as(i32, @intCast(cursor - start)) * kit.mono.advance;
        canvas.fill(.{ .x = x, .y = y - 2, .w = 2, .h = kit.mono.cap_height + 4 }, theme.highlight);
    }

    fn hints(self: *const Repl) []const kit.widgets.Hint {
        if (self.problem != null or self.session.state == .ended) return &.{.{ .key = "any key", .action = "back" }};
        if (self.scroll > 0) return &.{ .{ .key = "pgup", .action = "older" }, .{ .key = "pgdn", .action = "newer" } };
        return switch (self.session.state) {
            .busy, .starting => &.{ .{ .key = "^c", .action = "stop" }, .{ .key = "^d", .action = "exit" } },
            else => &.{ .{ .key = "ent", .action = "run" }, .{ .key = "up", .action = "history" }, .{ .key = "^d", .action = "exit" } },
        };
    }

    pub fn render(self: *const Repl, canvas: *kit.Canvas, context: kit.Context) void {
        const theme = context.theme;
        canvas.clear(theme.background);
        if (self.problem) |problem| {
            kit.mono.draw(canvas, 10, 40, problem, theme.name);
        } else {
            var rows: [visible_rows]Row = undefined;
            const count = self.visible(&rows);
            for (rows[0..count], 0..) |row, position| {
                const y = first_row_y + @as(i32, @intCast(position)) * row_height;
                if (row.line) |index| self.renderLine(canvas, theme, y, self.lines.get(index), row.part) else self.renderEntry(canvas, theme, y);
            }
        }
        kit.widgets.drawTitleBar(canvas, theme, self.language.info().name, context.status);
        kit.widgets.drawHintBar(canvas, theme, self.hints(), null);
    }
};

// Too large for the stack.
var test_repl: Repl = .{};
var test_fake: sessions.Fake = .{};
var test_canvas: kit.Canvas = .{};

fn letterKey(character: u8) kit.KeyEvent {
    return .{ .key = .{ .character = character }, .down = true };
}

fn namedKey(key: kit.NamedKey) kit.KeyEvent {
    return .{ .key = .{ .named = key }, .down = true };
}

fn ctrlKey(character: u8) kit.KeyEvent {
    return .{ .key = .{ .character = character }, .down = true, .ctrl = true };
}

fn typeText(repl: *Repl, text: []const u8) void {
    for (text) |character| _ = repl.handleKey(if (character == ' ') namedKey(.space) else letterKey(character));
}

fn typeLine(repl: *Repl, text: []const u8) Outcome {
    typeText(repl, text);
    const outcome = repl.handleKey(namedKey(.enter));
    repl.tick(10);
    return outcome;
}

fn expectLine(repl: *const Repl, from_end: usize, kind: transcript.Kind, text: []const u8) !void {
    const line = repl.lines.get(repl.lines.count - 1 - from_end);
    try std.testing.expectEqualStrings(text, line.slice());
    try std.testing.expectEqual(kind, line.kind);
}

test "an entry runs, shows its answer, and goes into the history" {
    const repl = &test_repl;
    repl.* = .{};
    repl.openFake(.python, &test_fake);
    try std.testing.expectEqual(sessions.State.starting, repl.session.state);
    // Enter waits until the interpreter is ready.
    _ = repl.handleKey(namedKey(.enter));
    repl.tick(10);
    try std.testing.expectEqual(0, repl.lines.count);
    _ = typeLine(repl, "21 * 9");
    try expectLine(repl, 1, .entry, "21 * 9");
    try expectLine(repl, 0, .output, "= 21 * 9");
    try std.testing.expectEqual(0, repl.editor.len);
    _ = repl.handleKey(namedKey(.up));
    try std.testing.expectEqualStrings("21 * 9", repl.editor.line());
    _ = typeLine(repl, "bad");
    try expectLine(repl, 0, .output, "= 21 * 9bad");
}

test "a block continues with the continuation prompt, and Ctrl+C stops a running entry" {
    const repl = &test_repl;
    repl.* = .{};
    repl.openFake(.python, &test_fake);
    repl.tick(10);
    _ = typeLine(repl, "def f:");
    try std.testing.expectEqual(sessions.State.more, repl.session.state);
    _ = typeLine(repl, "body");
    _ = typeLine(repl, "");
    try expectLine(repl, 2, .continuation, "body");
    try expectLine(repl, 1, .continuation, "");
    try expectLine(repl, 0, .output, "block");
    _ = typeLine(repl, "loop");
    try std.testing.expectEqual(sessions.State.busy, repl.session.state);
    try std.testing.expectEqual(busy_poll_ms, repl.tickInterval().?);
    _ = repl.handleKey(ctrlKey('c'));
    repl.tick(10);
    try expectLine(repl, 0, .failure, "KeyboardInterrupt");
    try std.testing.expectEqual(sessions.State.ready, repl.session.state);
    // While an entry runs, Enter sends a line of input to it.
    _ = typeLine(repl, "ask");
    _ = typeLine(repl, "yes");
    try expectLine(repl, 1, .input, "yes");
    try expectLine(repl, 0, .output, "got yes");
}

test "the cursor edits the line, and Esc or Ctrl+D on an empty line leaves" {
    const repl = &test_repl;
    repl.* = .{};
    repl.openFake(.python, &test_fake);
    repl.tick(10);
    typeText(repl, "abd");
    _ = repl.handleKey(namedKey(.left));
    typeText(repl, "c");
    _ = repl.handleKey(namedKey(.home));
    _ = repl.handleKey(namedKey(.delete));
    _ = repl.handleKey(namedKey(.end));
    _ = repl.handleKey(namedKey(.backspace));
    try std.testing.expectEqualStrings("bc", repl.editor.line());
    // Ctrl+D deletes while there is text, and Esc clears it.
    _ = repl.handleKey(namedKey(.home));
    try std.testing.expectEqual(Outcome.stay, repl.handleKey(ctrlKey('d')));
    try std.testing.expectEqualStrings("c", repl.editor.line());
    try std.testing.expectEqual(Outcome.stay, repl.handleKey(namedKey(.esc)));
    try std.testing.expectEqual(0, repl.editor.len);
    try std.testing.expectEqual(Outcome.leave, repl.handleKey(namedKey(.esc)));
    try std.testing.expect(!repl.session.isRunning());
    repl.openFake(.python, &test_fake);
    try std.testing.expectEqual(Outcome.leave, repl.handleKey(ctrlKey('d')));
}

test "an interpreter that ends leaves its screen at the next key" {
    const repl = &test_repl;
    repl.* = .{};
    repl.openFake(.python, &test_fake);
    repl.tick(10);
    _ = typeLine(repl, "quit");
    try std.testing.expectEqual(sessions.State.ended, repl.session.state);
    try expectLine(repl, 0, .notice, "python3 has ended.");
    try std.testing.expectEqual(null, repl.tickInterval());
    try std.testing.expectEqual(Outcome.leave, repl.handleKey(letterKey('a')));
}

test "the view keeps the newest rows, wraps long lines and scrolls back" {
    const repl = &test_repl;
    repl.* = .{};
    repl.showExample(.python, .sketch);
    var rows: [visible_rows]Row = undefined;
    try std.testing.expectEqual(3, repl.visible(&rows));
    try std.testing.expectEqual(null, rows[2].line);
    const long: [2 * columns + 1]u8 = @splat('x');
    repl.lines.add(.output, &long);
    try std.testing.expectEqual(3, repl.rowsOf(repl.lines.get(2)));
    for (0..10) |_| repl.lines.add(.output, "y");
    try std.testing.expectEqual(visible_rows, repl.visible(&rows));
    try std.testing.expectEqual(null, rows[visible_rows - 1].line);
    _ = repl.handleKey(namedKey(.pgup));
    try std.testing.expectEqual(visible_rows - 1, repl.scroll);
    try std.testing.expectEqual(visible_rows, repl.visible(&rows));
    for (rows) |row| try std.testing.expect(row.line != null);
    for (0..10) |_| _ = repl.handleKey(namedKey(.pgup));
    try std.testing.expectEqual(repl.rowsTotal() - visible_rows, repl.scroll);
    _ = repl.visible(&rows);
    try std.testing.expectEqual(0, rows[0].line.?);
    try std.testing.expectEqual(0, rows[0].part);
    // A key that edits comes back to the newest rows.
    _ = repl.handleKey(letterKey('1'));
    try std.testing.expectEqual(0, repl.scroll);
}

test "every example renders in both themes" {
    for ([_]kit.BuiltInTheme{ .default, .orange }) |name| {
        const theme = name.load();
        const context: kit.Context = .{ .theme = &theme, .status = .{} };
        for (std.enums.values(Language)) |chosen| for (std.enums.values(Example)) |example| {
            if (chosen.info().prompt == null) continue;
            test_repl.showExample(chosen, example);
            test_repl.render(&test_canvas, context);
        };
    }
    test_repl.showExample(.python, .sketch);
    try std.testing.expectEqualStrings("25 * 9 / 5 + 32", test_repl.editor.line());
    try std.testing.expectEqualStrings("69.8", test_repl.lines.get(1).slice());
}

fn expectRules(repl: *const Repl, history_before: usize) !void {
    try std.testing.expect(repl.editor.cursor <= repl.editor.len);
    try std.testing.expect(repl.editor.len <= repl.editor.text.len);
    try std.testing.expect(repl.scroll <= repl.rowsTotal() -| visible_rows);
    // The history never shrinks, and never repeats its newest entry.
    try std.testing.expect(repl.editor.history_count >= history_before);
    const count = repl.editor.history_count;
    if (count >= 2) try std.testing.expect(!std.mem.eql(u8, repl.editor.historyEntry(count - 1), repl.editor.historyEntry(count - 2)));
    if (repl.editor.browsing) |index| try std.testing.expect(index < count);
    var rows: [visible_rows]Row = undefined;
    const shown = repl.visible(&rows);
    try std.testing.expect(shown <= visible_rows);
    for (rows[0..shown]) |row| if (row.line) |index| {
        try std.testing.expect(index < repl.lines.count);
        try std.testing.expect(row.part < repl.rowsOf(repl.lines.get(index)));
    };
}

test "thousands of random keys keep every rule against the fake interpreter" {
    const keys = [_]kit.KeyEvent{
        letterKey('a'),   letterKey('1'),   letterKey(':'),   letterKey('l'),                                               letterKey('o'),                                  letterKey('p'),
        namedKey(.space), namedKey(.enter), namedKey(.enter), namedKey(.backspace),                                         namedKey(.delete),                               namedKey(.left),
        namedKey(.right), namedKey(.home),  namedKey(.end),   namedKey(.up),                                                namedKey(.down),                                 namedKey(.pgup),
        namedKey(.pgdn),  namedKey(.tab),   namedKey(.esc),   ctrlKey('c'),                                                 ctrlKey('d'),                                    ctrlKey('a'),
        ctrlKey('u'),     ctrlKey('l'),     namedKey(.f1),    .{ .key = .{ .character = 'x' }, .down = true, .alt = true }, .{ .key = .{ .named = .enter }, .down = false },
    };
    const theme = kit.BuiltInTheme.default.load();
    const context: kit.Context = .{ .theme = &theme, .status = .{} };
    for (std.enums.values(Language), 0..) |chosen, seed| {
        if (chosen.info().prompt == null) continue;
        const repl = &test_repl;
        repl.* = .{};
        repl.openFake(chosen, &test_fake);
        var prng: std.Random.DefaultPrng = .init(0x5e1 + seed);
        const random = prng.random();
        var leaves: usize = 0;
        var entries: usize = 0;
        for (0..4000) |step| {
            const history_before = repl.editor.history_count;
            const lines_before = repl.lines.added;
            const event = keys[random.uintLessThan(usize, keys.len)];
            const outcome = repl.handleKey(event);
            if (random.boolean()) repl.tick(@intCast(random.uintLessThan(u32, 300)));
            if (repl.lines.added > lines_before) entries += 1;
            if (outcome == .leave) {
                leaves += 1;
                try std.testing.expect(!repl.session.isRunning());
                repl.openFake(chosen, &test_fake);
                continue;
            }
            try expectRules(repl, history_before);
            repl.render(&test_canvas, context);
            // Esc, and then Esc again, always lead out.
            if (step % 97 == 0 and repl.problem == null) {
                if (repl.handleKey(namedKey(.esc)) != .leave) try std.testing.expectEqual(Outcome.leave, repl.handleKey(namedKey(.esc)));
                repl.openFake(chosen, &test_fake);
            }
        }
        try std.testing.expect(leaves > 0 and entries > 0);
    }
}
