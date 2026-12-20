//! Terminal: the user's shell on a pseudoterminal. A 40-column view wraps long lines; an
//! 80-column view keeps them and pans across them.

const std = @import("std");
const kit = @import("kit");
const grids = @import("grid.zig");
const keys = @import("keys.zig");
const ptys = @import("pty.zig");

const narrow_columns = 40;
const wide_columns = 80;
/// Columns that fit on the screen, at the size of the system font.
const visible_columns = 40;
const rows = 8;
const row_height = 15;
/// The top of the capital letters in the first row.
const first_row_y = 24;
/// The font draws 3 pixels above the capitals, where a cell's background starts.
const above_capitals = 3;
const pan_step = 5;
const bar_y = 146;
const bar_height = 3;
/// Output and keys keep the fast poll this long. Then the app polls less often, to save power.
const busy_ms = 2000;
const busy_poll_ms = 30;
const idle_poll_ms = 200;
const bell_ms = 150;

/// Screens for the documentation, shown without a shell.
pub const Example = enum { shell, wide };

/// What the font can draw for a character: ASCII as it is, box drawing as - | and +, and ?
/// for the rest.
fn glyphFor(character: u21) u8 {
    if (character >= 0x20 and character <= 0x7e) return @intCast(character);
    return switch (character) {
        0x2500, 0x2501, 0x2504, 0x2505, 0x2508, 0x2509, 0x254C, 0x254D, 0x2550, 0x2574, 0x2576, 0x2578, 0x257A, 0x257C, 0x257E, 0x23BA...0x23BD, 0x2013, 0x2014 => '-',
        0x2502, 0x2503, 0x2506, 0x2507, 0x250A, 0x250B, 0x254E, 0x254F, 0x2551, 0x2575, 0x2577, 0x2579, 0x257B, 0x257D, 0x257F => '|',
        0x250C...0x254B, 0x2552...0x2570, 0x25C6 => '+',
        0x2571 => '/',
        0x2572 => '\\',
        0x2573 => 'X',
        0x2580...0x259F => '#',
        0x00A0 => ' ',
        0x00B7, 0x2022, 0x2026 => '.',
        0x2018, 0x2019 => '\'',
        0x201C, 0x201D => '"',
        else => '?',
    };
}

/// Text that the font can draw, from UTF-8 such as a title that a program set.
fn drawable(text: []const u8, buffer: []u8) []const u8 {
    var length: usize = 0;
    var view = std.unicode.Utf8View.init(text) catch return "terminal";
    var characters = view.iterator();
    while (characters.nextCodepoint()) |character| {
        if (length == buffer.len) break;
        buffer[length] = glyphFor(character);
        length += 1;
    }
    return buffer[0..length];
}

/// The 16 colours of a terminal take the colours of theme roles, so that every program
/// matches the theme. Similar colours share a role.
fn foregroundRole(theme: *const kit.Theme, ink: grids.Ink) kit.Color {
    return switch (ink) {
        0 => theme.wallpaper,
        1, 3, 5, 9, 11, 13 => theme.highlight,
        2, 6, 10, 14 => theme.icon,
        4, 12 => theme.main,
        8 => theme.text,
        else => theme.name,
    };
}

fn backgroundRole(theme: *const kit.Theme, ink: grids.Ink) ?kit.Color {
    return switch (ink) {
        0, grids.default_ink => null,
        8 => theme.wallpaper,
        7, 15 => theme.name,
        else => theme.main,
    };
}

const CellColors = struct { foreground: kit.Color, background: ?kit.Color };

fn cellColors(theme: *const kit.Theme, style: grids.Style) CellColors {
    const ink = style.foreground;
    var foreground = foregroundRole(theme, ink);
    const is_plain = ink == grids.default_ink or ink == 7 or ink == 15;
    if (style.dim and is_plain) foreground = theme.text;
    const background = backgroundRole(theme, style.background);
    if (ink == grids.default_ink and background != null) {
        // The default text stays readable on a coloured background.
        foreground = switch (style.background) {
            7, 15 => theme.background,
            8 => theme.name,
            else => theme.text_on_main,
        };
    }
    if (style.reverse) return .{ .foreground = background orelse theme.background, .background = foreground };
    return .{ .foreground = foreground, .background = background };
}

/// The title on the left and the view on the right, such as "40 / wrap".
fn drawTitleBar(canvas: *kit.Canvas, theme: *const kit.Theme, title: []const u8, view: []const u8, ringing: bool) void {
    canvas.fill(.{ .x = 0, .y = 0, .w = kit.width, .h = 18 }, theme.background);
    canvas.fill(.{ .x = 0, .y = 18, .w = kit.width, .h = 1 }, if (ringing) theme.highlight else theme.main);
    const top = @divTrunc(18 - kit.mono.cap_height, 2);
    const right = kit.width - 4;
    kit.mono.drawRightAligned(canvas, right, top, view, theme.name);
    const room: usize = @intCast(@divTrunc(right - kit.mono.measure(view) - 12 - 5, kit.mono.advance));
    kit.mono.draw(canvas, 5, top, title[0..@min(title.len, room)], theme.highlight);
}

// Too large for the stack.
var read_buffer: [4096]u8 = undefined;

pub const Terminal = struct {
    grid: grids.Grid = .{},
    /// What start() runs. Without it, as in a snapshot, no shell starts.
    command: ?ptys.Command = null,
    pty: ?ptys.Pty = null,
    /// Why there is no shell, shown instead of it.
    problem: ?[]const u8 = null,
    problem_buffer: [64]u8 = undefined,
    wide: bool = false,
    /// The first visible column at 80 columns.
    pan: usize = 0,
    /// How many lines of the scrollback the view shows above the screen.
    back: usize = 0,
    /// How long Esc has been down, while it is.
    esc_held_ms: ?u32 = null,
    /// Time since the last output or key.
    quiet_ms: u32 = 0,
    seen_bells: u32 = 0,
    ringing_ms: u32 = 0,

    /// Gets the grid ready. Call it before anything else: the grid is too large to have a
    /// default value.
    pub fn setUp(self: *Terminal, command: ?ptys.Command) void {
        self.grid.init(narrow_columns, rows);
        self.command = command;
        self.pty = null;
        self.problem = null;
        self.wide = false;
        self.pan = 0;
        self.back = 0;
        self.esc_held_ms = null;
        self.quiet_ms = 0;
        self.seen_bells = 0;
        self.ringing_ms = 0;
    }

    fn size(self: *const Terminal) ptys.Size {
        return .{ .columns = @intCast(self.grid.columns), .rows = @intCast(self.grid.rows) };
    }

    pub fn start(self: *Terminal) kit.Action {
        if (!ptys.supported) {
            self.problem = "Terminal needs Linux or macOS.";
            return .none;
        }
        const command = self.command orelse return .none;
        self.pty = ptys.Pty.start(command, self.size()) catch |err| {
            self.problem = std.fmt.bufPrint(&self.problem_buffer, "The shell didn't start: {t}.", .{err}) catch "The shell didn't start.";
            return .none;
        };
        return .none;
    }

    fn setWide(self: *Terminal, wide: bool) void {
        self.wide = wide;
        self.pan = 0;
        self.grid.resize(if (wide) wide_columns else narrow_columns, rows);
        if (self.pty) |pty| pty.resize(self.size());
    }

    fn panBy(self: *Terminal, columns: isize) void {
        if (!self.wide) return;
        const most: isize = wide_columns - visible_columns;
        self.pan = @intCast(std.math.clamp(@as(isize, @intCast(self.pan)) + columns, 0, most));
    }

    fn scrollBack(self: *Terminal, lines: isize) void {
        if (self.grid.using_alternate) return;
        const most: isize = @intCast(self.grid.history_count);
        self.back = @intCast(std.math.clamp(@as(isize, @intCast(self.back)) + lines, 0, most));
    }

    pub fn handleKey(self: *Terminal, event: kit.KeyEvent) kit.Action {
        if (event.is(.esc) and !event.down) {
            // Qubix OS ends an app when Esc is held. Started on its own, Terminal does that itself.
            const held = self.esc_held_ms;
            self.esc_held_ms = null;
            if (held) |ms| if (ms >= kit.hold_ms) return .quit;
            return .none;
        }
        if (!event.down) return .none;
        if (self.problem != null) return if (event.is(.esc)) .quit else .none;
        if (event.is(.esc)) self.esc_held_ms = 0;
        if (event.key == .named and !event.ctrl) switch (event.key.named) {
            .f4 => {
                self.panBy(-pan_step);
                return .none;
            },
            .f5 => {
                self.panBy(pan_step);
                return .none;
            },
            .f6 => {
                self.setWide(!self.wide);
                return .none;
            },
            .pgup => if (event.alt) {
                self.scrollBack(@intCast(self.grid.rows));
                return .none;
            },
            .pgdn => if (event.alt) {
                self.scrollBack(-@as(isize, @intCast(self.grid.rows)));
                return .none;
            },
            else => {},
        };
        var buffer: [keys.max_length]u8 = undefined;
        const bytes = keys.encode(event, self.grid.application_cursor, &buffer);
        if (bytes.len == 0) return .none;
        if (self.pty) |pty| pty.write(bytes);
        self.back = 0;
        self.quiet_ms = 0;
        return .none;
    }

    pub fn tickInterval(self: *const Terminal) ?u32 {
        if (self.pty == null and self.esc_held_ms == null) return null;
        if (self.quiet_ms < busy_ms or self.ringing_ms > 0) return busy_poll_ms;
        return idle_poll_ms;
    }

    /// Feeds the shell's output to the grid and answers its questions, such as for the
    /// cursor position. Returns whether the session is over.
    fn readOutput(self: *Terminal, pty: ptys.Pty) bool {
        var ended = false;
        // A limit, so that a flood of output can't keep the app from drawing.
        for (0..64) |_| switch (pty.read(&read_buffer)) {
            .data => |length| {
                self.grid.feed(read_buffer[0..length]);
                self.quiet_ms = 0;
            },
            .empty => break,
            .closed => {
                ended = true;
                break;
            },
        };
        const response = self.grid.takeResponse();
        if (response.len > 0) pty.write(response);
        if (self.grid.bells != self.seen_bells) {
            self.seen_bells = self.grid.bells;
            self.ringing_ms = bell_ms;
        }
        if (!ended and !pty.hasExited()) return false;
        pty.close();
        return true;
    }

    pub fn tick(self: *Terminal, elapsed_ms: u32) kit.Action {
        if (self.esc_held_ms) |*held| held.* +|= elapsed_ms;
        self.quiet_ms +|= elapsed_ms;
        self.ringing_ms -|= elapsed_ms;
        const pty = self.pty orelse return .none;
        if (!self.readOutput(pty)) return .none;
        self.pty = null;
        return .quit;
    }

    /// Puts the app in a state for a documentation snapshot, without a shell.
    pub fn showExample(self: *Terminal, example: Example) void {
        self.setUp(null);
        const prompt = "\x1b[33m~ $ ";
        self.grid.feed("\x1b]0;qubix@cp0:~/term\x07");
        switch (example) {
            .shell => self.grid.feed(prompt ++ "stty size\x1b[m\r\n8 40\r\n" ++
                prompt ++ "printf 'one\\ntwo\\n' | wc -l\x1b[m\r\n2\r\n" ++
                prompt ++ "cat mix.txt"),
            .wide => {
                self.setWide(true);
                self.pan = 25;
                self.grid.feed(prompt ++ "cat mix.txt\x1b[m\r\n" ++
                    "\x1b[2mTrack                    Part    Pan  RMS (dBFS)   Peak (dBFS)     Note\x1b[m\r\n" ++
                    "Harbour Lights           Lead    L12  -12          -6              solo in bar 9\r\n" ++
                    "Harbour Lights           Echo    R20  -18          -9              tape delay\r\n" ++
                    "Harbour Lights           Bass    C    -14          -8              DI only\r\n" ++
                    "Harbour Lights           Drum    C    -11          -4              room mics\r\n" ++
                    prompt);
            },
        }
    }

    fn renderGrid(self: *const Terminal, canvas: *kit.Canvas, theme: *const kit.Theme) void {
        const grid = &self.grid;
        const back = if (grid.using_alternate) 0 else @min(self.back, grid.history_count);
        const shown = @min(visible_columns, grid.columns - self.pan);
        // Backgrounds first, so that none covers a descender of the row above.
        for (0..grid.rows) |row| {
            const line = grid.viewLine(row, back);
            const top = first_row_y - above_capitals + @as(i32, @intCast(row)) * row_height;
            for (line[self.pan..][0..shown], 0..) |cell, column| {
                const background = cellColors(theme, cell.style).background orelse continue;
                canvas.fill(.{ .x = @as(i32, @intCast(column)) * kit.mono.advance, .y = top, .w = kit.mono.advance, .h = row_height }, background);
            }
        }
        for (0..grid.rows) |row| {
            const line = grid.viewLine(row, back);
            const y = first_row_y + @as(i32, @intCast(row)) * row_height;
            for (line[self.pan..][0..shown], 0..) |cell, column| {
                const x = @as(i32, @intCast(column)) * kit.mono.advance;
                const colors = cellColors(theme, cell.style);
                if (cell.style.underline) canvas.fill(.{ .x = x, .y = y + kit.mono.cap_height + 2, .w = kit.mono.advance, .h = 1 }, colors.foreground);
                if (cell.character == 0 or cell.character == ' ') continue;
                const glyph = [1]u8{glyphFor(cell.character)};
                kit.mono.draw(canvas, x, y, &glyph, colors.foreground);
                if (cell.style.bold) kit.mono.draw(canvas, x + 1, y, &glyph, colors.foreground);
            }
        }
        const cursor = grid.cursor;
        if (grid.cursor_visible and back == 0 and cursor.x >= self.pan and cursor.x < self.pan + shown) {
            const x = @as(i32, @intCast(cursor.x - self.pan)) * kit.mono.advance;
            const y = first_row_y + @as(i32, @intCast(cursor.y)) * row_height;
            canvas.fill(.{ .x = x, .y = y - 2, .w = 2, .h = kit.mono.cap_height + 4 }, theme.highlight);
        }
    }

    /// A thin bar under the text: the visible part of the 80 columns.
    fn renderPanBar(self: *const Terminal, canvas: *kit.Canvas, theme: *const kit.Theme) void {
        canvas.fill(.{ .x = 0, .y = bar_y, .w = kit.width, .h = bar_height }, theme.tile);
        const scale = @divExact(kit.width, wide_columns);
        canvas.fill(.{ .x = @as(i32, @intCast(self.pan)) * scale, .y = bar_y, .w = visible_columns * scale, .h = bar_height }, theme.highlight);
    }

    pub fn render(self: *const Terminal, canvas: *kit.Canvas, context: kit.Context) void {
        const theme = context.theme;
        canvas.clear(theme.background);
        if (self.problem) |problem| {
            kit.mono.draw(canvas, 10, 40, problem, theme.name);
            drawTitleBar(canvas, theme, "terminal", "", false);
            kit.widgets.drawHintBar(canvas, theme, &.{.{ .key = "esc", .action = "quit" }}, null);
            return;
        }
        self.renderGrid(canvas, theme);
        if (self.wide) self.renderPanBar(canvas, theme);

        var title_buffer: [64]u8 = undefined;
        const back = if (self.grid.using_alternate) 0 else @min(self.back, self.grid.history_count);
        const title = if (back > 0)
            std.fmt.bufPrint(&title_buffer, "scrollback -{d}", .{back}) catch unreachable
        else if (self.grid.title_length > 0) drawable(self.grid.titleText(), &title_buffer) else "terminal";
        var view_buffer: [16]u8 = undefined;
        const view = if (self.wide)
            std.fmt.bufPrint(&view_buffer, "{d}-{d} / {d}", .{ self.pan + 1, self.pan + visible_columns, wide_columns }) catch unreachable
        else
            std.fmt.bufPrint(&view_buffer, "{d} / wrap", .{narrow_columns}) catch unreachable;
        drawTitleBar(canvas, theme, title, view, self.ringing_ms > 0);

        kit.widgets.drawHintBar(canvas, theme, if (back > 0) &.{
            .{ .key = "alt+pgup", .action = "older" },
            .{ .key = "alt+pgdn", .action = "newer" },
        } else if (self.wide) &.{
            .{ .key = "f6", .action = "wrap" },
            .{ .key = "f4/f5", .action = "pan" },
        } else &.{
            .{ .key = "f6", .action = "wide" },
            .{ .key = "up", .action = "recall" },
        }, null);
    }
};

// Too large for the stack.
var test_terminal: Terminal = .{};
var test_canvas: kit.Canvas = .{};

fn press(terminal: *Terminal, key: kit.NamedKey, ctrl: bool) kit.Action {
    return terminal.handleKey(.{ .key = .{ .named = key }, .down = true, .ctrl = ctrl });
}

test "F6 switches between 40 columns that wrap and 80 to pan" {
    const terminal = &test_terminal;
    terminal.setUp(null);
    _ = press(terminal, .f6, false);
    try std.testing.expect(terminal.wide);
    try std.testing.expectEqual(80, terminal.grid.columns);
    _ = press(terminal, .f5, false);
    _ = press(terminal, .f5, false);
    try std.testing.expectEqual(10, terminal.pan);
    for (0..20) |_| _ = press(terminal, .f5, false);
    try std.testing.expectEqual(40, terminal.pan);
    for (0..20) |_| _ = press(terminal, .f4, false);
    try std.testing.expectEqual(0, terminal.pan);
    _ = press(terminal, .f6, false);
    try std.testing.expect(!terminal.wide);
    try std.testing.expectEqual(40, terminal.grid.columns);
}

test "with Ctrl, F4, F5 and F6 go to the program instead" {
    const terminal = &test_terminal;
    terminal.setUp(null);
    _ = press(terminal, .f6, true);
    _ = press(terminal, .f5, true);
    try std.testing.expect(!terminal.wide);
    try std.testing.expectEqual(0, terminal.pan);
}

test "a tap of Esc goes to the program; a hold quits" {
    const terminal = &test_terminal;
    terminal.setUp(null);
    try std.testing.expectEqual(kit.Action.none, press(terminal, .esc, false));
    try std.testing.expectEqual(kit.Action.none, terminal.handleKey(.{ .key = .{ .named = .esc }, .down = false }));
    _ = press(terminal, .esc, false);
    _ = terminal.tick(kit.hold_ms);
    try std.testing.expectEqual(kit.Action.quit, terminal.handleKey(.{ .key = .{ .named = .esc }, .down = false }));
}

test "Alt+PgUp looks back into the scrollback, and a key returns" {
    const terminal = &test_terminal;
    terminal.setUp(null);
    for (0..30) |_| terminal.grid.feed("line\r\n");
    _ = terminal.handleKey(.{ .key = .{ .named = .pgup }, .down = true, .alt = true });
    try std.testing.expectEqual(8, terminal.back);
    for (0..10) |_| _ = terminal.handleKey(.{ .key = .{ .named = .pgup }, .down = true, .alt = true });
    try std.testing.expectEqual(terminal.grid.history_count, terminal.back);
    _ = terminal.handleKey(.{ .key = .{ .character = 'a' }, .down = true });
    try std.testing.expectEqual(0, terminal.back);
}

test "colours come from theme roles" {
    const theme = kit.BuiltInTheme.default.load();
    try std.testing.expectEqual(theme.name, cellColors(&theme, .{}).foreground);
    try std.testing.expectEqual(null, cellColors(&theme, .{}).background);
    try std.testing.expectEqual(theme.highlight, cellColors(&theme, .{ .foreground = 1 }).foreground);
    try std.testing.expectEqual(theme.text, cellColors(&theme, .{ .dim = true }).foreground);
    const reversed = cellColors(&theme, .{ .reverse = true });
    try std.testing.expectEqual(theme.background, reversed.foreground);
    try std.testing.expectEqual(theme.name, reversed.background.?);
    try std.testing.expectEqual(theme.text_on_main, cellColors(&theme, .{ .background = 4 }).foreground);
}

test "characters the font lacks show as ?" {
    try std.testing.expectEqual('a', glyphFor('a'));
    try std.testing.expectEqual('-', glyphFor(0x2500));
    try std.testing.expectEqual('+', glyphFor(0x250C));
    try std.testing.expectEqual('?', glyphFor(0x4E2D));
    var buffer: [16]u8 = undefined;
    try std.testing.expectEqualStrings("caf?", drawable("caf\xc3\xa9", &buffer));
}

test "the examples render, and show what the sketches show" {
    const terminal = &test_terminal;
    const theme = kit.BuiltInTheme.orange.load();
    const context: kit.Context = .{ .theme = &theme, .status = .{} };
    var text: [256]u8 = undefined;
    terminal.showExample(.shell);
    terminal.render(&test_canvas, context);
    try std.testing.expectEqualStrings("8 40", terminal.grid.rowText(1, &text));
    try std.testing.expectEqualStrings("~ $ cat mix.txt", terminal.grid.rowText(4, &text));
    terminal.showExample(.wide);
    terminal.render(&test_canvas, context);
    try std.testing.expectEqual(25, terminal.pan);
    try std.testing.expectEqualStrings("Part", terminal.grid.rowText(1, &text)[25..29]);
}

test "random keys and output never crash the view" {
    const terminal = &test_terminal;
    terminal.setUp(null);
    const theme = kit.BuiltInTheme.default.load();
    const context: kit.Context = .{ .theme = &theme, .status = .{} };
    var prng: std.Random.DefaultPrng = .init(0x7e7);
    const random = prng.random();
    const named = [_]kit.NamedKey{ .f4, .f5, .f6, .up, .enter, .pgup, .pgdn, .esc, .tab };
    var bytes: [32]u8 = undefined;
    for (0..3000) |step| {
        _ = terminal.handleKey(.{
            .key = .{ .named = named[random.uintLessThan(usize, named.len)] },
            .down = random.boolean(),
            .ctrl = random.uintLessThan(u8, 4) == 0,
            .alt = random.uintLessThan(u8, 4) == 0,
        });
        random.bytes(&bytes);
        terminal.grid.feed(&bytes);
        terminal.grid.feed("\x1b[4;1m\xe2\x94\x80x\r\n");
        try std.testing.expect(terminal.pan + visible_columns <= terminal.grid.columns or !terminal.wide);
        if (step % 50 == 0) terminal.render(&test_canvas, context);
    }
}
