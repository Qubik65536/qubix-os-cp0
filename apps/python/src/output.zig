//! The output screen: a file run on the app's own pseudoterminal, with its command, what it
//! printed and how it ended. A line typed while it runs goes to the program, such as an
//! answer to Python's input(). While it runs or is built, Esc stops it and its output stays.
//! Once it has ended, Esc goes back to the list, E edits the file, F5 runs it again and T runs it
//! in Terminal, for a program that draws a full screen.

const std = @import("std");
const kit = @import("kit");
const dialects = @import("dialect.zig");
const language = @import("language.zig");
const ptys = @import("pty.zig");
const repls = @import("repl.zig");
const sessions = @import("session.zig");
const transcript = @import("transcript.zig");

const Language = language.Language;
const LineEditor = @import("line_editor.zig").LineEditor;
const Session = sessions.Session;
const Transcript = transcript.Transcript;

const row_height = repls.row_height;
const visible_rows = repls.visible_rows;
const columns = repls.columns;
const text_x = repls.text_x;
/// The rows above the last, which holds the line being typed or how the program ended.
const body_rows = visible_rows - 1;

/// What the runner does after a key: nothing, back to the list, Editor, the same run again,
/// or the same run in Terminal.
pub const Outcome = enum { stay, leave, edit, again, terminal };

/// Screens for the documentation: a run that worked, and one that failed.
pub const Example = enum { done, failed };

/// What the documentation's screens show in a language: the sample file's command, and its
/// output when it works and when it fails.
const Sample = struct {
    command: []const u8,
    output: []const []const u8,
    failure: []const []const u8,
    failure_status: u8,
};

fn sampleOf(chosen: Language) Sample {
    return switch (chosen) {
        .python => .{
            .command = "python3 python/convert.py",
            .output = &.{"69.8"},
            .failure = &.{ "Traceback (most recent call last):", "  File \"python/convert.py\", line 4, in <module>", "    print(F)", "NameError: name 'F' is not defined" },
            .failure_status = 1,
        },
        .ocaml => .{
            .command = "ocaml ocaml/convert.ml",
            .output = &.{"69.8"},
            .failure = &.{ "File \"ocaml/convert.ml\", line 3, characters 8-9:", "Error: Unbound value C" },
            .failure_status = 2,
        },
        .rust => .{
            .command = "rustc rust/hello.rs -o .cache/qubix/rust/hello && .cache/qubix/rust/hello",
            .output = &.{"Hello, world!"},
            .failure = &.{ "error: expected `;`, found `}`", " --> rust/hello.rs:2:31", "error: aborting due to 1 previous error" },
            .failure_status = 1,
        },
        .go => .{
            .command = "go build -o .cache/qubix/go/convert golang/convert.go && .cache/qubix/go/convert",
            .output = &.{"69.8"},
            .failure = &.{"golang/convert.go:8:14: undefined: C"},
            .failure_status = 1,
        },
    };
}

/// How the program ended, in the words of the screen's last row.
fn describeExit(exit: ?ptys.Exit, buffer: *[40]u8) []const u8 {
    return switch (exit orelse .unknown) {
        .code => |code| std.fmt.bufPrint(buffer, "Exited with Status {d}", .{code}),
        .signal => |signal| std.fmt.bufPrint(buffer, "Stopped by Signal {d}", .{signal}),
        .unknown => "Ended",
    } catch unreachable;
}

/// A row of the screen: part of a line of the transcript.
const Row = struct { line: usize, part: usize = 0 };

pub const Output = struct {
    language: Language = .python,
    session: Session = .showing(dialects.ofRun(.python), .ended),
    /// The command first, then what the program printed and the lines typed for it.
    lines: Transcript = .{},
    editor: LineEditor = .{},
    input: kit.InputMethod = .{},
    /// How many rows the view is scrolled back from the newest.
    scroll: usize = 0,
    /// Why the program didn't start, shown instead of its output.
    problem: ?[]const u8 = null,
    problem_buffer: [80]u8 = undefined,
    /// Time since the last output or key, and for the busy indicator.
    quiet_ms: u32 = 0,
    spin_ms: u32 = 0,

    fn reset(self: *Output, chosen: Language, command: []const u8) void {
        self.language = chosen;
        self.session = .showing(dialects.ofRun(chosen), .ended);
        self.lines.clear();
        self.editor.clear();
        self.input.cancel();
        self.scroll = 0;
        self.problem = null;
        self.quiet_ms = 0;
        self.spin_ms = 0;
        var buffer: [transcript.max_text]u8 = undefined;
        self.lines.add(.notice, std.fmt.bufPrint(&buffer, "$ {s}", .{repls.fitting(command, buffer.len - 2)}) catch unreachable);
    }

    /// Runs a shell command line in `folder`. What was typed for the last run stays, for Up
    /// to recall.
    pub fn open(self: *Output, chosen: Language, command: []const u8, environment: *const std.process.Environ.Map, folder: ?[]const u8) void {
        self.reset(chosen, command);
        if (!ptys.supported) {
            self.problem = "Running it needs Linux or macOS.";
            return;
        }
        self.session = Session.startProgram(dialects.ofRun(chosen), command, environment, folder) catch |err| {
            self.problem = std.fmt.bufPrint(&self.problem_buffer, "The run didn't start: {t}.", .{err}) catch "The run didn't start.";
            return;
        };
    }

    /// The same with the fake program of session.zig, for the tests.
    pub fn openFake(self: *Output, chosen: Language, command: []const u8, fake: *sessions.Fake) void {
        self.reset(chosen, command);
        self.session = .startFakeProgram(dialects.ofRun(chosen), fake);
    }

    /// Stops the program, if it still runs.
    pub fn close(self: *Output) void {
        self.session.end();
    }

    /// Whether a program ran and ended by itself, with whatever status: not one that never
    /// started, and not one that was stopped.
    pub fn ranToEnd(self: *const Output) bool {
        if (self.problem != null or self.session.state != .ended or self.session.interrupted) return false;
        return (self.session.exit orelse return false) == .code;
    }

    pub fn isRunning(self: *const Output) bool {
        return self.problem == null and self.session.state != .ended;
    }

    /// Enter: the line goes to the program.
    fn send(self: *Output) void {
        self.editor.remember(self.editor.line());
        self.session.answer(self.editor.line(), &self.lines);
        self.editor.clear();
    }

    fn handleControl(self: *Output, character: u8) Outcome {
        switch (std.ascii.toLower(character)) {
            'c' => {
                self.session.interrupt();
                self.editor.clear();
            },
            // On an empty line, the end of the input, which ends a program reading to it.
            'd' => if (self.editor.len == 0) self.session.endInput() else self.editor.deleteUnder(),
            'a' => self.editor.moveHome(),
            'e' => self.editor.moveEnd(),
            'u' => self.editor.clear(),
            else => {},
        }
        return .stay;
    }

    fn handleRunningKey(self: *Output, event: kit.KeyEvent) Outcome {
        switch (event.key) {
            .character => |character| {
                if (event.ctrl) return self.handleControl(character);
                if (character >= 0x20 and character <= 0x7e) self.editor.insert(&.{character});
            },
            .named => |named| switch (named) {
                .enter => self.send(),
                // Only a fresh press: one that is held clears the line and stops nothing.
                .esc => if (!event.repeat) {
                    if (self.editor.len == 0) self.session.stop() else self.editor.clear();
                },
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

    /// Once the program has ended, the keys of the hints. Others do nothing, so that a key
    /// meant for the program, pressed late, can't leave the output.
    fn handleEndedKey(event: kit.KeyEvent) Outcome {
        // An Esc that is still held from stopping the program doesn't leave its output.
        if (event.ctrl or event.repeat) return .stay;
        return switch (event.key) {
            .character => |character| switch (std.ascii.toLower(character)) {
                'e' => .edit,
                't' => .terminal,
                else => .stay,
            },
            .named => |named| switch (named) {
                .esc => .leave,
                .f5 => .again,
                else => .stay,
            },
        };
    }

    /// The input method has the keys first while the program runs: Ctrl+Space, and every
    /// key while a word is spelled. Returns whether it took the key.
    fn typeText(self: *Output, event: kit.KeyEvent) bool {
        switch (self.input.handleKey(event, self.editor.text.len - self.editor.len)) {
            .ignored => return false,
            .used => {},
            .commit => |text| self.editor.insert(text),
        }
        self.quiet_ms = 0;
        self.scroll = 0;
        return true;
    }

    pub fn handleKey(self: *Output, event: kit.KeyEvent) Outcome {
        const running = self.isRunning();
        if (running and self.typeText(event)) return .stay;
        if (!event.down) return .stay;
        self.quiet_ms = 0;
        if (event.key == .named and !event.ctrl) switch (event.key.named) {
            .pgup => return self.scrollStay(-1),
            .pgdn => return self.scrollStay(1),
            else => {},
        };
        self.scroll = 0;
        if (event.alt) return .stay;
        return if (running) self.handleRunningKey(event) else handleEndedKey(event);
    }

    /// The app has left the front, or come back: a word half spelled is dropped.
    pub fn focused(self: *Output, on: bool) void {
        if (!on) self.input.cancel();
    }

    fn rowsOf(line: *const transcript.Line) usize {
        return repls.wrappedRows(line.slice());
    }

    fn rowsTotal(self: *const Output) usize {
        var total: usize = 0;
        for (0..self.lines.count) |index| total += rowsOf(self.lines.get(index));
        return total;
    }

    fn scrollBy(self: *Output, rows: isize) void {
        const most: isize = @intCast(self.rowsTotal() -| body_rows);
        self.scroll = @intCast(std.math.clamp(@as(isize, @intCast(self.scroll)) + rows, 0, most));
    }

    /// PgUp shows older rows and PgDn newer ones, a screen at a time.
    fn scrollStay(self: *Output, direction: isize) Outcome {
        self.scrollBy(-direction * (body_rows - 1));
        return .stay;
    }

    pub fn tickInterval(self: *const Output) ?u32 {
        if (!self.session.isRunning()) return null;
        // The spinner turns while the program works; one that waits for a line polls less.
        return if (self.quiet_ms < repls.busy_ms) repls.busy_poll_ms else repls.idle_poll_ms;
    }

    pub fn tick(self: *Output, elapsed_ms: u32) void {
        self.quiet_ms +|= elapsed_ms;
        self.spin_ms +%= elapsed_ms;
        if (self.session.poll(&self.lines)) self.quiet_ms = 0;
    }

    /// Puts the screen in a state for a documentation snapshot, without a program.
    pub fn showExample(self: *Output, chosen: Language, example: Example) void {
        const sample = sampleOf(chosen);
        self.reset(chosen, sample.command);
        const failed = example == .failed;
        for (if (failed) sample.failure else sample.output) |text| self.lines.add(if (failed) .failure else .output, text);
        self.session.exit = .{ .code = if (failed) sample.failure_status else 0 };
    }

    /// The rows of the transcript that show, top first, in the rows above the last. Returns
    /// how many.
    fn visible(self: *const Output, rows: *[body_rows]Row) usize {
        var reversed: [body_rows]Row = undefined;
        var count: usize = 0;
        var skipped: usize = 0;
        var index = self.lines.count;
        while (index > 0 and count < body_rows) {
            index -= 1;
            var part = rowsOf(self.lines.get(index));
            while (part > 0 and count < body_rows) {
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

    fn drawLine(canvas: *kit.Canvas, theme: *const kit.Theme, y: i32, line: *const transcript.Line, part: usize) void {
        const color = switch (line.kind) {
            .notice => theme.text,
            .failure => theme.icon,
            else => theme.name,
        };
        // A bar beside errors, as at the prompt, so that they stand out by more than colour.
        if (line.kind == .failure) canvas.fill(.{ .x = 1, .y = y - repls.above_capitals + 2, .w = 2, .h = row_height }, color);
        kit.mono.draw(canvas, text_x, y, repls.wrappedRow(line.slice(), part), color);
    }

    /// The row being typed while the program runs: the spinner, what the program asked
    /// without ending its line, and the line with its cursor. A word being spelled shows
    /// underlined at the cursor, with its candidates.
    fn drawEntry(self: *const Output, canvas: *kit.Canvas, theme: *const kit.Theme, y: i32) void {
        const mark = repls.spinner[(self.spin_ms / repls.spin_ms) % repls.spinner.len ..][0..1];
        kit.mono.draw(canvas, text_x, y, mark, theme.highlight);
        var x = text_x + 2 * kit.mono.advance;
        const room = columns - 2;
        const asked = repls.questionEnd(&self.session, room);
        kit.mono.draw(canvas, x, y, asked, theme.name);
        x += kit.mono.measure(asked);
        const line_room = room - kit.cells(asked);
        const line = self.editor.line();
        const cursor = self.editor.cursor;
        const spelling = self.input.spellingEnd(line_room -| 1);
        const spelled = kit.cells(spelling);
        var start: usize = 0;
        while (start < cursor and kit.cells(line[start..cursor]) + spelled + 1 > line_room) start = kit.utf8.next(line, start);
        const before = line[start..cursor];
        kit.mono.draw(canvas, x, y, before, theme.name);
        x += kit.mono.measure(before);
        if (spelled > 0) {
            const width = kit.mono.measure(spelling);
            kit.mono.draw(canvas, x, y, spelling, theme.highlight);
            canvas.fill(.{ .x = x, .y = y + kit.mono.cap_height + 2, .w = width, .h = 1 }, theme.highlight);
            self.input.drawCandidates(canvas, theme, x, y - repls.above_capitals, y - repls.above_capitals + row_height);
            x += width;
        }
        const after_room = line_room -| (kit.cells(before) + spelled);
        kit.mono.draw(canvas, x, y, repls.fitting(line[cursor..], after_room), theme.name);
        canvas.fill(.{ .x = x, .y = y - 2, .w = 2, .h = kit.mono.cap_height + 4 }, theme.highlight);
    }

    /// The transcript from the top. While the program runs, the line being typed follows it;
    /// once it has ended, the last row says how.
    fn drawRows(self: *const Output, canvas: *kit.Canvas, rect: kit.Rect, theme: *const kit.Theme) void {
        var rows: [body_rows]Row = undefined;
        const count = self.visible(&rows);
        const top = rect.y + repls.above_capitals;
        for (rows[0..count], 0..) |row, position| {
            drawLine(canvas, theme, top + @as(i32, @intCast(position)) * row_height, self.lines.get(row.line), row.part);
        }
        if (self.isRunning()) return self.drawEntry(canvas, theme, top + @as(i32, @intCast(count)) * row_height);
        var buffer: [40]u8 = undefined;
        kit.mono.draw(canvas, text_x, top + body_rows * row_height, describeExit(self.session.exit, &buffer), theme.highlight);
    }

    fn hints(self: *const Output) []const kit.widgets.Hint {
        const ended = [_]kit.widgets.Hint{
            .{ .key = "Esc", .action = "Back" },
            .{ .key = "E", .action = "Edit" },
            .{ .key = "F5", .action = "Again" },
            .{ .key = "T", .action = "Term" },
        };
        if (!self.isRunning()) return &ended;
        if (self.input.hints()) |spelling| return spelling;
        if (self.scroll > 0) return &.{ .{ .key = "PgUp", .action = "Older" }, .{ .key = "PgDn", .action = "Newer" } };
        return repls.runningHints(self.editor.len > 0, self.session.stopping);
    }

    /// The keys that the hint bar doesn't show, for the help.
    fn help(self: *const Output, ui: *kit.Ui) void {
        if (self.problem != null) return;
        const running = self.isRunning();
        // Scrolled back while a program runs, the hints have these two instead of the others.
        const is_scrolled = running and self.scroll > 0;
        if (!is_scrolled and self.rowsTotal() > body_rows) ui.help(&.{.{ .key = "Fn+L/M", .action = "Scroll" }});
        if (!running) return;
        ui.help(&.{.{ .key = "^C", .action = "Stop" }});
        ui.help(&.{
            .{ .key = "Ctrl+Spc", .action = "Input Language" },
            .{ .key = "Fn+F/X", .action = "History" },
            .{ .key = "^D", .action = "End of Input" },
            .{ .key = "^A/E", .action = "Start or End" },
            .{ .key = "^U", .action = "Clear the Line" },
        });
    }

    pub fn view(self: *const Output, ui: *kit.Ui) void {
        const name = self.language.info().name;
        // While the program runs, lines can be typed for it, in either input language.
        ui.title(if (self.isRunning()) ui.print("{s} / Output {s}", .{ name, self.input.language.label() }) else ui.print("{s} / Output", .{name}));
        ui.hints(self.hints());
        self.help(ui);
        if (self.problem) |problem| return ui.add(ui.emptyState(problem, .{}));
        // The rows take the whole width, as at the prompt.
        const root = ui.root();
        root.style.padding = .{};
        root.style.gap = 0;
        ui.add(ui.paint(self, drawRows).grow());
    }

    /// The whole frame, for the tests, which draw the screen outside the runtime.
    pub fn render(self: *const Output, canvas: *kit.Canvas, context: kit.Context) void {
        kit.ui.draw(self, canvas, context);
    }
};

// Too large for the stack.
var test_output: Output = .{};
var test_fake: sessions.Fake = .{};
var test_canvas: kit.Canvas = .{};

fn letterKey(character: u8) kit.KeyEvent {
    return .{ .key = .{ .character = character }, .down = true };
}

fn namedKey(key: kit.NamedKey) kit.KeyEvent {
    return .{ .key = .{ .named = key }, .down = true };
}

fn expectLine(output: *const Output, from_end: usize, kind: transcript.Kind, text: []const u8) !void {
    const line = output.lines.get(output.lines.count - 1 - from_end);
    try std.testing.expectEqualStrings(text, line.slice());
    try std.testing.expectEqual(kind, line.kind);
}

fn renderBoth(output: *const Output) void {
    for ([_]kit.BuiltInTheme{ .default, .orange }) |name| {
        const theme = name.load();
        output.render(&test_canvas, .{ .theme = &theme, .status = .{} });
    }
}

test "a line answers the program's question, and the screen says how it ended" {
    const output = &test_output;
    output.openFake(.python, "python3 python/ask.py", &test_fake);
    try expectLine(output, 0, .notice, "$ python3 python/ask.py");
    output.tick(10);
    try std.testing.expect(output.isRunning());
    try std.testing.expectEqualStrings("Name? ", output.session.reader.partialText());
    renderBoth(output);
    // Keys for the ended screen are text while it runs.
    for ("Ada") |character| try std.testing.expectEqual(Outcome.stay, output.handleKey(letterKey(character)));
    try std.testing.expectEqual(Outcome.stay, output.handleKey(namedKey(.enter)));
    try expectLine(output, 0, .input, "Name? Ada");
    output.tick(10);
    try expectLine(output, 0, .output, "Hello Ada");
    try std.testing.expect(!output.isRunning());
    var buffer: [40]u8 = undefined;
    try std.testing.expectEqualStrings("Exited with Status 0", describeExit(output.session.exit, &buffer));
    renderBoth(output);
    // Now the keys of the hints: E, F5, T and Esc; others stay.
    try std.testing.expectEqual(Outcome.stay, output.handleKey(letterKey('x')));
    try std.testing.expectEqual(Outcome.edit, output.handleKey(letterKey('E')));
    try std.testing.expectEqual(Outcome.again, output.handleKey(namedKey(.f5)));
    try std.testing.expectEqual(Outcome.terminal, output.handleKey(letterKey('t')));
    try std.testing.expectEqual(Outcome.leave, output.handleKey(namedKey(.esc)));
    // Up recalls what was typed, at the next run.
    output.openFake(.python, "python3 python/ask.py", &test_fake);
    _ = output.handleKey(namedKey(.up));
    try std.testing.expectEqualStrings("Ada", output.editor.line());
}

test "Ctrl+C or Esc stops the program, its output stays, and then Esc goes back" {
    const output = &test_output;
    output.openFake(.go, "go build -o ask golang/ask.go && ./ask", &test_fake);
    output.tick(10);
    _ = output.handleKey(.{ .key = .{ .character = 'c' }, .down = true, .ctrl = true });
    output.tick(10);
    try std.testing.expect(!output.isRunning());
    var buffer: [40]u8 = undefined;
    try std.testing.expectEqualStrings("Exited with Status 130", describeExit(output.session.exit, &buffer));

    output.openFake(.go, "go build -o ask golang/ask.go && ./ask", &test_fake);
    _ = output.handleKey(letterKey('a'));
    try std.testing.expectEqual(Outcome.stay, output.handleKey(namedKey(.esc)));
    try std.testing.expectEqual(0, output.editor.len);
    try std.testing.expect(output.isRunning());
    try std.testing.expectEqualStrings("Stop", output.hints()[1].action);
    // The Esc that cleared the line, still held, stops nothing.
    _ = output.handleKey(.{ .key = .{ .named = .esc }, .down = true, .repeat = true });
    try std.testing.expect(!output.session.stopping);
    try std.testing.expectEqual(Outcome.stay, output.handleKey(namedKey(.esc)));
    output.tick(10);
    try std.testing.expect(!output.session.isRunning());
    try std.testing.expect(!output.ranToEnd());
    try expectLine(output, 0, .output, "Name? ^C");
    try std.testing.expectEqual(Outcome.stay, output.handleKey(.{ .key = .{ .named = .esc }, .down = true, .repeat = true }));
    try std.testing.expectEqual(Outcome.leave, output.handleKey(namedKey(.esc)));
}

test "a program that goes on after Esc is ended by the next one, in every language" {
    if (!ptys.supported) return error.SkipZigTest;
    var environment: std.process.Environ.Map = .init(std.testing.allocator);
    defer environment.deinit();
    try environment.put("PATH", "/usr/bin:/bin");
    const output = &test_output;
    for (std.enums.values(Language)) |chosen| {
        output.open(chosen, "trap '' INT; echo up; sleep 60", &environment, null);
        defer output.close();
        for (0..1000) |_| {
            if (output.lines.count > 1) break;
            output.tick(5);
            try std.testing.io.sleep(.fromMilliseconds(5), .awake);
        }
        try expectLine(output, 0, .output, "up");
        _ = output.handleKey(namedKey(.esc));
        for (0..20) |_| {
            output.tick(5);
            try std.testing.io.sleep(.fromMilliseconds(5), .awake);
        }
        try std.testing.expect(output.isRunning());
        try std.testing.expectEqualStrings("End Now", output.hints()[1].action);
        renderBoth(output);
        _ = output.handleKey(namedKey(.esc));
        for (0..1000) |_| {
            if (!output.isRunning()) break;
            output.tick(5);
            try std.testing.io.sleep(.fromMilliseconds(5), .awake);
        }
        try std.testing.expectEqual(ptys.Exit{ .signal = 9 }, output.session.exit.?);
        try expectLine(output, 0, .output, "up");
    }
}

test "how a program ends, in words" {
    var buffer: [40]u8 = undefined;
    try std.testing.expectEqualStrings("Exited with Status 2", describeExit(.{ .code = 2 }, &buffer));
    try std.testing.expectEqualStrings("Stopped by Signal 9", describeExit(.{ .signal = 9 }, &buffer));
    try std.testing.expectEqualStrings("Ended", describeExit(null, &buffer));
}

test "long output keeps the newest rows above the status, and PgUp shows older ones" {
    const output = &test_output;
    output.showExample(.python, .done);
    for (0..20) |index| {
        var buffer: [16]u8 = undefined;
        output.lines.add(.output, std.fmt.bufPrint(&buffer, "line {d}", .{index}) catch unreachable);
    }
    var rows: [body_rows]Row = undefined;
    try std.testing.expectEqual(body_rows, output.visible(&rows));
    try std.testing.expectEqualStrings("line 19", output.lines.get(rows[body_rows - 1].line).slice());
    _ = output.handleKey(namedKey(.pgup));
    try std.testing.expect(output.scroll > 0);
    _ = output.visible(&rows);
    try std.testing.expect(!std.mem.eql(u8, "line 19", output.lines.get(rows[body_rows - 1].line).slice()));
    for (0..10) |_| _ = output.handleKey(namedKey(.pgup));
    _ = output.visible(&rows);
    try std.testing.expectEqualStrings("$ python3 python/convert.py", output.lines.get(rows[0].line).slice());
    renderBoth(output);
}

test "every language's examples render in both themes, with the command first" {
    for (std.enums.values(Language)) |chosen| for (std.enums.values(Example)) |example| {
        test_output.showExample(chosen, example);
        try std.testing.expect(!test_output.isRunning());
        try std.testing.expect(std.mem.startsWith(u8, test_output.lines.get(0).slice(), "$ "));
        renderBoth(&test_output);
    };
}
