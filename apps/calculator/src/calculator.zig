//! The calculator's screens: the history of results above the prompt, the searchable tools
//! that Tab opens, and the graph of a plot.
//!
//! Letters type, so the history moves with Fn+F and Fn+X. Enter on an older line puts it back
//! in the prompt to edit and run again.

const std = @import("std");
const kit = @import("kit");
const expression = @import("expression.zig");
const graphs = @import("graph.zig");
const number = @import("number.zig");
const tools = @import("tools.zig");

/// As long as the body of a function may be.
const max_input = expression.max_body;
const max_output = 48;
const max_history = 32;
const max_query = 24;
/// The room above the prompt, or below the field of the tools, and the rows that fit in it.
const room_above_prompt = kit.ui.roomLeft(&.{kit.ui.field_height});
const history_rows = kit.ui.rowsThatFit(room_above_prompt, kit.ui.row_height);
const tool_rows = kit.ui.rowsThatFit(room_above_prompt, kit.ui.compact_height);

const Entry = struct {
    input: [max_input]u8 = undefined,
    input_len: usize = 0,
    output: [max_output]u8 = undefined,
    output_len: usize = 0,
    is_error: bool = false,

    fn inputText(self: *const Entry) []const u8 {
        return self.input[0..self.input_len];
    }

    fn outputText(self: *const Entry) []const u8 {
        return self.output[0..self.output_len];
    }
};

const Screen = enum { history, tools, graph };

/// The key as the graph reads it: Shift doesn't change what a letter does.
fn lowered(event: kit.KeyEvent) kit.KeyEvent {
    var plain = event;
    if (event.key == .character) plain.key = .{ .character = std.ascii.toLower(event.key.character) };
    return plain;
}

/// The example of the tour, by the name that Calculator is opened with for it.
const tour_example = "calculator-plot";

/// A history row: the kit's list row ends a long input in "..." before its result, which
/// stays whole.
fn historyRow(ui: *kit.Ui, line: *const Entry, selected: bool) *kit.ui.Element {
    return ui.listRow(.{
        .label = line.inputText(),
        .value = line.outputText(),
        .value_color = if (line.is_error) kit.Role.highlight else null,
    }, selected);
}

pub const Calculator = struct {
    session: expression.Session = .{},
    history: [max_history]Entry = undefined,
    count: usize = 0,
    prompt: kit.TextField = .init(max_input),
    /// A history line chosen with Fn+F/X, counted from the newest.
    selected: ?usize = null,
    screen: Screen = .history,
    query: kit.TextField = .init(max_query),
    tool_list: kit.ListState = .{ .rows = tool_rows, .typing = true },
    graph: graphs.Graph = .{},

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

    fn describeOutcome(self: *Calculator, outcome: expression.Outcome, writer: *std.Io.Writer) std.Io.Writer.Error!void {
        switch (outcome) {
            .value => |result| try number.write(writer, result.value, result.target, self.session.angle),
            .defined => |name| try writer.print("Defined {s}", .{name}),
            .angle => |angle| try writer.writeAll(if (angle == .degrees) "Angles in Degrees" else "Angles in Radians"),
            .domain => |domain| try writer.writeAll(if (domain == .complex) "Complex Results" else "Real Results Only"),
            .plot => |plot| {
                self.graph = .open(&self.session, plot);
                self.screen = .graph;
                try writer.writeAll("Graph");
            },
        }
    }

    /// Whether Calculator was opened for its example of the tour, and the result shows: the curve
    /// of x squared, from the tool or from a function square(x). Before that function is defined
    /// its graph is empty.
    fn exampleIsDone(self: *const Calculator) bool {
        const example = kit.example.name() orelse return false;
        const body = self.graph.bodyText();
        return std.mem.eql(u8, example, tour_example) and self.screen == .graph and
            (std.mem.eql(u8, body, "square(x)") or std.mem.eql(u8, body, tools.plot_body)) and self.graph.at(&self.session, self.graph.cursor) != null;
    }

    fn runPrompt(self: *Calculator) void {
        const line = std.mem.trim(u8, self.prompt.text(), " ");
        if (line.len == 0) return;
        var result: Entry = .{ .input_len = line.len };
        @memcpy(result.input[0..line.len], line);
        var writer: std.Io.Writer = .fixed(&result.output);
        if (self.session.run(line)) |outcome| {
            self.describeOutcome(outcome, &writer) catch {
                writer.end = 0;
                writer.writeAll("? Too Long to Show") catch unreachable;
                result.is_error = true;
            };
        } else |err| {
            result.is_error = true;
            writer.print("? {s}", .{expression.describe(err)}) catch unreachable;
        }
        result.output_len = writer.end;
        self.add(result);
        self.prompt.setText("");
        if (self.exampleIsDone()) kit.example.done();
    }

    fn openTools(self: *Calculator) void {
        self.prompt.leave();
        self.query.setText("");
        self.tool_list = .{ .rows = tool_rows, .typing = true };
        self.screen = .tools;
    }

    /// Puts a tool's example into the prompt at the cursor, to edit or run. One that doesn't
    /// fit beside the draft is left out, and the list stays open.
    fn insertExample(self: *Calculator, example: []const u8) void {
        const draft = self.prompt.text();
        if (draft.len + example.len > self.prompt.limit) return;
        var joined: [max_input]u8 = undefined;
        const cursor = self.prompt.cursor;
        @memcpy(joined[0..cursor], draft[0..cursor]);
        @memcpy(joined[cursor..][0..example.len], example);
        @memcpy(joined[cursor + example.len ..][0 .. draft.len - cursor], draft[cursor..]);
        self.prompt.setText(joined[0 .. draft.len + example.len]);
        self.prompt.cursor = cursor + example.len;
        self.closeTools();
    }

    fn closeTools(self: *Calculator) void {
        self.query.leave();
        self.screen = .history;
    }

    fn handleToolKey(self: *Calculator, event: kit.KeyEvent) void {
        switch (self.query.handleKey(event)) {
            .changed => {
                // A new search starts at its first match.
                self.tool_list.reset();
                return;
            },
            .used => return,
            .ignored => {},
        }
        if (event.phase() == .press and event.is(.tab)) return self.closeTools();
        var found: [tools.all.len]u8 = undefined;
        const matches = tools.search(self.query.text(), &found);
        switch (self.tool_list.handleKey(event, matches.len) orelse return) {
            .select => {},
            .confirm => |index| self.insertExample(tools.all[matches[index]].example),
            .cancel => self.closeTools(),
        }
    }

    /// Z and C trace the curve, F and X zoom in and out, the arrows pan and Esc goes back.
    fn handleGraphKey(self: *Calculator, event: kit.KeyEvent) void {
        if (event.ctrl or event.alt) return;
        switch (lowered(event).key) {
            .character => |character| switch (character) {
                'z' => self.graph.trace(-1),
                'c' => self.graph.trace(1),
                'f' => self.graph.zoom(&self.session, true),
                'x' => self.graph.zoom(&self.session, false),
                else => {},
            },
            .named => |named| switch (named) {
                .left => self.graph.pan(-1, 0),
                .right => self.graph.pan(1, 0),
                .up => self.graph.pan(0, 1),
                .down => self.graph.pan(0, -1),
                // A held Esc goes back once, and doesn't quit the app after.
                .esc => if (!event.repeat) {
                    self.screen = .history;
                },
                else => {},
            },
        }
    }

    /// Keys while a history line is chosen. Returns false for a key that types instead.
    fn handleSelectionKey(self: *Calculator, back: usize, event: kit.KeyEvent) bool {
        if (event.key != .named) return false;
        switch (event.key.named) {
            .up => self.selected = @min(back + 1, self.count - 1),
            .down => self.selected = if (back == 0) null else back - 1,
            .esc => if (!event.repeat) {
                self.selected = null;
            },
            .enter => if (!event.repeat) {
                self.prompt.setText(self.entry(back).inputText());
                self.selected = null;
            },
            else => return false,
        }
        return true;
    }

    /// The fields get releases too: their input method follows the keys it holds, such as the
    /// Ctrl+Space that switched the language.
    pub fn handleKey(self: *Calculator, event: kit.KeyEvent) kit.Action {
        switch (self.screen) {
            .tools => {
                self.handleToolKey(event);
                return .none;
            },
            .graph => {
                if (event.down) self.handleGraphKey(event);
                return .none;
            },
            .history => {},
        }
        if (!event.down) {
            _ = self.prompt.handleKey(event);
            return .none;
        }
        if (self.selected) |back| {
            if (self.handleSelectionKey(back, event)) return .none;
            self.selected = null;
        }
        if (event.ctrl and event.key == .character and event.key.character == 'u') {
            self.prompt.setText("");
            return .none;
        }
        // The prompt first: while it spells a word, Enter and Esc are its own.
        if (self.prompt.handleKey(event) != .ignored) return .none;
        // Running, opening the tools and quitting take a fresh press.
        if (event.key != .named or (event.repeat and !event.is(.up))) return .none;
        switch (event.key.named) {
            .enter => self.runPrompt(),
            .tab => self.openTools(),
            .up => if (self.count > 0) {
                self.selected = 0;
            },
            .esc => return .quit,
            else => {},
        }
        return .none;
    }

    fn historyList(self: *const Calculator, ui: *kit.Ui) *kit.ui.Element {
        if (self.count == 0) return ui.emptyState("Type 1 + 2 and press Enter.", .{
            .detail = "Tab finds tools: graphs, units, bases and complex numbers.",
        });
        const newest_shown = if (self.selected) |back| back -| (history_rows - 1) else 0;
        const shown = @min(self.count - newest_shown, history_rows);
        const column = ui.column();
        for (0..shown) |row| {
            const back = newest_shown + shown - 1 - row;
            _ = column.child(historyRow(ui, self.entry(back), self.selected == back));
        }
        return column;
    }

    fn historyView(self: *const Calculator, ui: *kit.Ui) void {
        // Both modes always show, so a result is never a surprise.
        const angle = if (self.session.angle == .degrees) "deg" else "rad";
        const domain = if (self.session.domain == .complex) "cplx" else "real";
        ui.title(ui.print("Calc {s} {s} {s}", .{ angle, domain, self.prompt.language().label() }));
        if (self.selected == null) {
            ui.hints(&.{ .{ .key = "Ent", .action = "Run" }, .{ .key = "Fn+F/X", .action = "History" }, .{ .key = "Tab", .action = "Tools" } });
        } else ui.hints(&.{ .{ .key = "Ent", .action = "Edit" }, .{ .key = "Fn+F/X", .action = "History" }, .{ .key = "Esc", .action = "Back" } });
        // While a word is spelled, only the keys of the input method work.
        if (!self.prompt.isComposing()) {
            if (self.selected != null) ui.help(&.{.{ .key = "Tab", .action = "Tools" }});
            ui.help(&.{
                .{ .key = "Fn+Z/C", .action = "Move the Cursor" },
                .{ .key = "Ctrl+U", .action = "Clear the Line" },
                .{ .key = "Ctrl+Spc", .action = "Input Language" },
            });
        }
        // The history takes the room above the prompt, which stays one gap above the hint bar.
        ui.add(.{ self.historyList(ui).grow(), ui.input(&self.prompt, ">") });
    }

    fn toolsView(self: *const Calculator, ui: *kit.Ui) void {
        ui.title(ui.print("Calc / Tools {s}", .{self.query.language().label()}));
        ui.hints(&.{ .{ .key = "Ent", .action = "Insert" }, .{ .key = "Esc", .action = "Back" } });
        if (!self.query.isComposing()) ui.help(&.{
            .{ .key = "Fn+F/X", .action = "Choose" },
            .{ .key = "Fn+Z/C", .action = "Move the Cursor" },
            .{ .key = "Tab", .action = "Close the Tools" },
            .{ .key = "Ctrl+Spc", .action = "Input Language" },
        });
        var found: [tools.all.len]u8 = undefined;
        const matches = tools.search(self.query.text(), &found);
        const field = ui.input(&self.query, "Find");
        if (matches.len == 0) return ui.add(.{ field, ui.emptyState("No tool matches.", .{ .detail = "Esc returns to the prompt." }) });
        var items: [tools.all.len]kit.ui.ListItem = undefined;
        for (items[0..matches.len], matches) |*item, index| {
            item.* = .{ .label = tools.all[index].name, .value = tools.all[index].example };
        }
        ui.add(.{ field, ui.list(&self.tool_list, items[0..matches.len], .{ .compact = true }) });
    }

    fn graphView(self: *const Calculator, ui: *kit.Ui) void {
        ui.title(if (self.session.angle == .degrees) "Calc / Graph deg" else "Calc / Graph rad");
        ui.hints(&.{
            .{ .key = "Z/C", .action = "Trace" },
            .{ .key = "F/X", .action = "Zoom" },
            .{ .key = "Fn", .action = "Pan" },
            .{ .key = "Esc", .action = "Back" },
        });
        var x_text: [32]u8 = undefined;
        var y_text: [32]u8 = undefined;
        const y = self.graph.at(&self.session, self.graph.cursor);
        ui.add(.{
            ui.row().gap(.large).paddingX(.small).children(.{
                ui.text(self.graph.bodyText()).ellipsis().grow().color(.name),
                ui.textf("x = {s}", .{number.format(self.graph.cursor, &x_text)}).color(.highlight),
                if (y) |value| ui.textf("y = {s}", .{number.format(value, &y_text)}).color(.highlight) else ui.text("No Real y").color(.highlight),
            }),
            ui.paint(graphs.Drawing{ .graph = &self.graph, .session = &self.session }, graphs.draw).grow(),
        });
    }

    /// Out of the front, a held key comes up elsewhere: the fields let go of it.
    pub fn focused(self: *Calculator, on: bool) void {
        if (on) return;
        self.prompt.leave();
        self.query.leave();
    }

    pub fn view(self: *const Calculator, ui: *kit.Ui) void {
        switch (self.screen) {
            .history => self.historyView(ui),
            .tools => self.toolsView(ui),
            .graph => self.graphView(ui),
        }
    }

    /// The whole frame, for the snapshots, which draw Calculator outside the runtime.
    pub fn render(self: *const Calculator, canvas: *kit.Canvas, context: kit.Context) void {
        kit.ui.draw(self, canvas, context);
    }
};

fn typeText(calculator: *Calculator, text: []const u8) void {
    for (text) |character| _ = calculator.handleKey(if (character == ' ')
        .{ .key = .{ .named = .space }, .down = true }
    else
        .{ .key = .{ .character = character }, .down = true });
}

fn typeLine(calculator: *Calculator, line: []const u8) void {
    typeText(calculator, line);
    _ = press(calculator, .enter);
}

fn press(calculator: *Calculator, named: kit.NamedKey) kit.Action {
    return calculator.handleKey(.{ .key = .{ .named = named }, .down = true });
}

fn pressCharacter(calculator: *Calculator, character: u8) void {
    _ = calculator.handleKey(.{ .key = .{ .character = character }, .down = true });
}

/// A press and its release, as the keyboard sends them.
fn tap(calculator: *Calculator, event: kit.KeyEvent) kit.Action {
    const action = calculator.handleKey(event);
    var release = event;
    release.down = false;
    _ = calculator.handleKey(release);
    return action;
}

const ctrl_space: kit.KeyEvent = .{ .key = .{ .named = .space }, .down = true, .ctrl = true };

test "two taps of Ctrl+Space bring English back" {
    var calculator: Calculator = .{};
    _ = tap(&calculator, ctrl_space);
    try std.testing.expectEqual(kit.InputLanguage.chinese, calculator.prompt.language());
    _ = tap(&calculator, ctrl_space);
    try std.testing.expectEqual(kit.InputLanguage.english, calculator.prompt.language());
}

test "after Enter keeps the Pinyin letters, the next Enter runs the line" {
    var calculator: Calculator = .{};
    _ = tap(&calculator, ctrl_space);
    typeText(&calculator, "ni");
    _ = tap(&calculator, .{ .key = .{ .named = .enter }, .down = true });
    try std.testing.expectEqualStrings("ni", calculator.prompt.text());
    try std.testing.expectEqual(0, calculator.count);
    _ = tap(&calculator, .{ .key = .{ .named = .enter }, .down = true });
    try std.testing.expectEqual(1, calculator.count);
}

test "a held Enter runs once, and a held Esc leaves the graph without quitting" {
    var calculator: Calculator = .{};
    typeText(&calculator, "plot(x)");
    _ = calculator.handleKey(.{ .key = .{ .named = .enter }, .down = true });
    for (0..3) |_| _ = calculator.handleKey(.{ .key = .{ .named = .enter }, .down = true, .repeat = true });
    try std.testing.expectEqual(1, calculator.count);
    try std.testing.expectEqual(.graph, calculator.screen);
    _ = calculator.handleKey(.{ .key = .{ .named = .esc }, .down = true });
    for (0..3) |_| try std.testing.expectEqual(kit.Action.none, calculator.handleKey(.{ .key = .{ .named = .esc }, .down = true, .repeat = true }));
    try std.testing.expectEqual(.history, calculator.screen);
    // The release of the Tab that opened the tools leaves them open.
    _ = tap(&calculator, .{ .key = .{ .named = .tab }, .down = true });
    try std.testing.expectEqual(.tools, calculator.screen);
}

test "a field that leaves the front with Ctrl+Space down switches at the next press" {
    var calculator: Calculator = .{};
    _ = calculator.handleKey(ctrl_space);
    calculator.focused(false);
    calculator.focused(true);
    _ = calculator.handleKey(ctrl_space);
    try std.testing.expectEqual(kit.InputLanguage.english, calculator.prompt.language());
}

test "lines run and land in the history" {
    var calculator: Calculator = .{};
    typeLine(&calculator, "square(x) = x^2");
    typeLine(&calculator, "square(12)");
    typeLine(&calculator, "1 / 0");
    try std.testing.expectEqual(3, calculator.count);
    try std.testing.expectEqualStrings("Defined square", calculator.entry(2).outputText());
    try std.testing.expectEqualStrings("144", calculator.entry(1).outputText());
    try std.testing.expectEqualStrings("? Division by Zero", calculator.entry(0).outputText());
    try std.testing.expectEqualStrings("", calculator.prompt.text());
}

test "an older line comes back to edit" {
    var calculator: Calculator = .{};
    typeLine(&calculator, "2 * 3");
    typeLine(&calculator, "7");
    _ = press(&calculator, .up);
    _ = press(&calculator, .up);
    try std.testing.expectEqual(1, calculator.selected.?);
    _ = press(&calculator, .enter);
    try std.testing.expectEqualStrings("2 * 3", calculator.prompt.text());
    _ = press(&calculator, .backspace);
    pressCharacter(&calculator, '4');
    _ = press(&calculator, .enter);
    try std.testing.expectEqualStrings("8", calculator.entry(0).outputText());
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

test "Tab finds a tool, Enter inserts its example to edit, and Esc keeps the draft" {
    var calculator: Calculator = .{};
    typeText(&calculator, "1 + ");
    _ = press(&calculator, .tab);
    try std.testing.expectEqual(.tools, calculator.screen);
    typeText(&calculator, "sci");
    _ = press(&calculator, .enter);
    try std.testing.expectEqual(.history, calculator.screen);
    try std.testing.expectEqualStrings("1 + sqrt(144)", calculator.prompt.text());
    // The example is a draft to edit: typing goes on after it.
    _ = press(&calculator, .backspace);
    _ = press(&calculator, .backspace);
    _ = press(&calculator, .backspace);
    _ = press(&calculator, .backspace);
    typeText(&calculator, "16)");
    // Esc closes the list and keeps the draft, and the search starts afresh.
    _ = press(&calculator, .tab);
    typeText(&calculator, "zzz");
    _ = press(&calculator, .esc);
    try std.testing.expectEqual(.history, calculator.screen);
    try std.testing.expectEqualStrings("1 + sqrt(16)", calculator.prompt.text());
    _ = press(&calculator, .enter);
    // Typed and inserted lines share one history.
    typeLine(&calculator, "2 + 3");
    try std.testing.expectEqualStrings("1 + sqrt(16)", calculator.entry(1).inputText());
    try std.testing.expectEqualStrings("5", calculator.entry(1).outputText());
    try std.testing.expectEqualStrings("5", calculator.entry(0).outputText());
}

test "the arrows choose a tool; Tab also closes the list" {
    var calculator: Calculator = .{};
    _ = press(&calculator, .tab);
    _ = press(&calculator, .down);
    _ = press(&calculator, .down);
    try std.testing.expectEqual(2, calculator.tool_list.selected);
    _ = press(&calculator, .enter);
    try std.testing.expectEqualStrings(tools.all[2].example, calculator.prompt.text());
    _ = press(&calculator, .tab);
    _ = press(&calculator, .tab);
    try std.testing.expectEqual(.history, calculator.screen);
}

test "a plot opens the graph; z/c trace, f/x zoom, the arrows pan and Esc goes back" {
    var calculator: Calculator = .{};
    typeLine(&calculator, "square(x) = x^2");
    _ = press(&calculator, .tab);
    typeText(&calculator, "plot");
    _ = press(&calculator, .enter);
    _ = press(&calculator, .enter);
    try std.testing.expectEqual(.graph, calculator.screen);
    try std.testing.expectEqualStrings("Graph", calculator.entry(0).outputText());
    for (0..10) |_| pressCharacter(&calculator, 'c');
    _ = press(&calculator, .right);
    pressCharacter(&calculator, 'F');
    pressCharacter(&calculator, 'c');
    try std.testing.expectApproxEqAbs(2.1, calculator.graph.cursor, 1e-12);
    try std.testing.expectApproxEqAbs(4.41, calculator.graph.at(&calculator.session, calculator.graph.cursor).?, 1e-12);
    pressCharacter(&calculator, 'z');
    try std.testing.expectApproxEqAbs(2, calculator.graph.cursor, 1e-12);
    _ = press(&calculator, .esc);
    try std.testing.expectEqual(.history, calculator.screen);
    try std.testing.expectEqual(kit.Action.quit, press(&calculator, .esc));
}

/// Opens the app for an example of the tour, or for none. Nothing is written.
fn loadExample(name: []const u8) !void {
    var environment: std.process.Environ.Map = .init(std.testing.allocator);
    defer environment.deinit();
    try environment.put("QUBIX_EXAMPLE", name);
    kit.example.load(null, &environment);
}

test "the tour's example is done by the graph of x squared, and only in the example" {
    defer loadExample("") catch unreachable;
    for ([_][]const u8{ tour_example, "", "camera-zoom" }) |name| {
        try loadExample(name);
        var calculator: Calculator = .{};
        // Without the function the graph is empty.
        typeLine(&calculator, "plot(square(x))");
        try std.testing.expect(!calculator.exampleIsDone());
        _ = press(&calculator, .esc);
        typeLine(&calculator, "square(x) = x^2");
        typeLine(&calculator, "plot(x)");
        try std.testing.expectEqual(.graph, calculator.screen);
        try std.testing.expect(!calculator.exampleIsDone());
        _ = press(&calculator, .esc);
        const is_example = std.mem.eql(u8, name, tour_example);
        typeLine(&calculator, "plot(square(x))");
        try std.testing.expectEqual(is_example, calculator.exampleIsDone());
        _ = press(&calculator, .esc);
        // The steps of the tour: Tab, Enter on Plot graph, and one step short of Enter again.
        _ = press(&calculator, .tab);
        _ = press(&calculator, .enter);
        try std.testing.expectEqualStrings("plot(x^2)", calculator.prompt.text());
        try std.testing.expect(!calculator.exampleIsDone());
        _ = press(&calculator, .enter);
        try std.testing.expectEqual(.graph, calculator.screen);
        try std.testing.expectEqual(is_example, calculator.exampleIsDone());
    }
}

test "Ctrl+Space switches the prompt to Pinyin, as in every text field" {
    var calculator: Calculator = .{};
    _ = calculator.handleKey(.{ .key = .{ .named = .space }, .down = true, .ctrl = true });
    try std.testing.expectEqual(kit.InputLanguage.chinese, calculator.prompt.language());
    typeText(&calculator, "ni");
    // Enter keeps the spelling and doesn't run it.
    _ = press(&calculator, .enter);
    try std.testing.expectEqual(0, calculator.count);
    try std.testing.expectEqualStrings("ni", calculator.prompt.text());
}

var test_canvas: kit.Canvas = .{};

fn renderBoth(calculator: *const Calculator) void {
    for ([_]kit.BuiltInTheme{ .default, .orange }) |name| {
        const theme = name.load();
        calculator.render(&test_canvas, .{ .theme = &theme, .status = .{} });
    }
}

test "every screen draws in both themes, with a long line cut before its result" {
    var calculator: Calculator = .{};
    renderBoth(&calculator);
    typeLine(&calculator, "1 + 2 + 3 + 4 + 5 + 6 + 7 + 8 + 9 + 10 + 11 + 12 + 13");
    typeLine(&calculator, "polar(3+4i)");
    renderBoth(&calculator);
    _ = press(&calculator, .up);
    renderBoth(&calculator);
    _ = press(&calculator, .esc);
    _ = press(&calculator, .tab);
    renderBoth(&calculator);
    typeText(&calculator, "zzz");
    renderBoth(&calculator);
    _ = press(&calculator, .esc);
    typeLine(&calculator, "plot(1/x)");
    renderBoth(&calculator);
    for (0..30) |_| pressCharacter(&calculator, 'z');
    renderBoth(&calculator);

    // The long input ends in dots before its result, which stays whole.
    const theme = kit.BuiltInTheme.default.load();
    var ui: kit.Ui = .begin(&test_canvas, .{ .theme = &theme, .status = .{} });
    calculator.screen = .history;
    calculator.view(&ui);
    ui.end();
    const long = ui.findRow("1 + 2 + 3").?;
    try std.testing.expectEqualStrings("91", long.value.?);
    // The label's room is what the value leaves: less than the whole input needs.
    try std.testing.expect(kit.mono.measure(long.label) + kit.mono.measure("91") > long.rect.w);
}

/// Whether the help of the screen has the key beside the hints. Fails when a key is there twice.
fn helpHas(calculator: *const Calculator, key: []const u8) !bool {
    const theme = kit.BuiltInTheme.default.load();
    var ui: kit.Ui = .begin(&test_canvas, .{ .theme = &theme, .status = .{} });
    calculator.view(&ui);
    ui.end();
    const others = ui.help_buffer[0..ui.help_count];
    var found = false;
    for (others, 0..) |each, index| {
        for (ui.hint_buffer[0..ui.hint_count]) |hint| try std.testing.expect(!std.mem.eql(u8, hint.key, each.key));
        for (others[0..index]) |before| try std.testing.expect(!std.mem.eql(u8, before.key, each.key));
        if (std.mem.eql(u8, each.key, key)) found = true;
    }
    return found;
}

test "the help lists the keys that no hint names, each once" {
    var calculator: Calculator = .{};
    try std.testing.expect(try helpHas(&calculator, "Ctrl+U"));
    try std.testing.expect(!try helpHas(&calculator, "Tab"));
    typeLine(&calculator, "1 + 1");
    _ = press(&calculator, .up);
    try std.testing.expect(try helpHas(&calculator, "Tab"));
    _ = press(&calculator, .tab);
    try std.testing.expect(try helpHas(&calculator, "Fn+F/X"));
    // A word being spelled has only its own keys.
    _ = press(&calculator, .esc);
    _ = tap(&calculator, ctrl_space);
    typeText(&calculator, "ni");
    try std.testing.expect(!try helpHas(&calculator, "Ctrl+U"));
}

/// The top and the bottom of the prompt on the history screen.
fn promptEdges(calculator: *const Calculator) [2]i32 {
    const theme = kit.BuiltInTheme.default.load();
    var ui: kit.Ui = .begin(&test_canvas, .{ .theme = &theme, .status = .{} });
    calculator.view(&ui);
    ui.end();
    var parts = ui.root().iterator();
    _ = parts.next();
    const prompt = parts.next().?;
    std.debug.assert(prompt.content == .input);
    std.testing.expectEqual(null, ui.problem) catch unreachable;
    return .{ prompt.rect.y, prompt.rect.y + prompt.rect.h };
}

test "the prompt keeps its place with none to five lines of history, inside the body" {
    var calculator: Calculator = .{};
    const edges = promptEdges(&calculator);
    // One gap above the hint bar's line, as the body's padding keeps.
    try std.testing.expectEqual(kit.widgets.content.y + kit.widgets.content.h - kit.ui.screen_padding.bottom, edges[1]);
    for (1..6) |count| {
        typeLine(&calculator, "1 + 1");
        try std.testing.expectEqual(count, calculator.count);
        try std.testing.expectEqual(edges, promptEdges(&calculator));
    }
    // Four rows show, the newest last, right above the prompt.
    const theme = kit.BuiltInTheme.default.load();
    var ui: kit.Ui = .begin(&test_canvas, .{ .theme = &theme, .status = .{} });
    calculator.view(&ui);
    ui.end();
    var buffer: [8]kit.Ui.RowView = undefined;
    const rows = ui.listedRows(&buffer);
    try std.testing.expectEqual(4, rows.len);
    try std.testing.expectEqual(edges[0] - kit.ui.screen_gap, rows[3].rect.y + rows[3].rect.h);
}

test "random keys keep the selection in the history and never crash" {
    const theme = kit.BuiltInTheme.orange.load();
    const context: kit.Context = .{ .theme = &theme, .status = .{} };
    var prng: std.Random.DefaultPrng = .init(0xc41c);
    const random = prng.random();
    const keys = [_]kit.NamedKey{ .enter, .space, .backspace, .up, .down, .up, .enter, .tab, .esc, .left, .right };
    var calculator: Calculator = .{};
    for (0..8000) |step| {
        const event: kit.KeyEvent = if (random.boolean())
            .{ .key = .{ .character = "0123456789+-*/^().=xsqrtpiezcf<>&|~ikm,"[random.uintLessThan(usize, 39)] }, .down = true }
        else
            .{ .key = .{ .named = keys[random.uintLessThan(usize, keys.len)] }, .down = true };
        if (calculator.handleKey(event) == .quit) calculator.screen = .history;
        if (calculator.selected) |back| try std.testing.expect(back < calculator.count);
        try std.testing.expect(calculator.prompt.text().len <= max_input);
        if (step % 20 == 0) calculator.render(&test_canvas, context);
    }
}
