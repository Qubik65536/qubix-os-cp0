//! Terminal: the user's shell on a pseudoterminal. A 40-column view wraps long lines; an
//! 80-column view keeps them and pans across them.

const std = @import("std");
const kit = @import("kit");
const grids = @import("grid.zig");
const keys = @import("keys.zig");
const profiles = @import("profile.zig");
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
/// How long a command's output may keep coming after it has ended, for a program it left
/// running in the background that keeps the terminal open.
const drain_ms = 500;
/// How long a command may run on after closing its terminal before it gets SIGHUP.
const hang_up_ms = 2000;

/// Screens for the documentation, shown without a shell. `finished` is a command that has
/// ended, as Python runs a script, and `fish` the Fish profile after a failed command, with
/// a suggestion.
pub const Example = enum { shell, wide, finished, fish };

/// The line that replaces the cursor when a command has ended.
fn endText(exit: ptys.Exit, buffer: *[48]u8) []const u8 {
    return switch (exit) {
        .code => |code| std.fmt.bufPrint(buffer, "[exited {d}] press a key", .{code}),
        .signal => |signal| std.fmt.bufPrint(buffer, "[signal {d}] press a key", .{signal}),
        .unknown => "[ended] press a key",
    } catch unreachable;
}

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
    /// The command line in the title, when Terminal runs a command instead of the shell.
    /// Then the screen stays when the command ends.
    title_command: ?[]const u8 = null,
    /// How the command ended. The next key quits.
    ended: ?ptys.Exit = null,
    /// Time since the command ended while its output is still open.
    exited_ms: u32 = 0,
    /// Time since the command closed its terminal while it still runs.
    closed_ms: u32 = 0,
    hung_up: bool = false,
    /// The Fish profile runs, whose keys the hint bar shows.
    fish: bool = false,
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
        self.title_command = if (command) |prepared| prepared.line else null;
        self.fish = if (command) |prepared| prepared.fish else false;
        self.ended = null;
        self.exited_ms = 0;
        self.closed_ms = 0;
        self.hung_up = false;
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
        // Once, above the shell's first prompt.
        if (command.notice) |notice| {
            self.grid.feed("\x1b[33m");
            self.grid.feed(notice);
            self.grid.feed("\x1b[m\r\n");
        }
        self.pty = ptys.Pty.start(command, self.size()) catch |err| {
            const what = if (command.line == null) "shell" else "command";
            self.problem = std.fmt.bufPrint(&self.problem_buffer, "The {s} didn't start: {t}.", .{ what, err }) catch "It didn't start.";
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
        if (self.ended != null) return .quit;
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
    /// cursor position. Returns whether the output has closed.
    fn readOutput(self: *Terminal, pty: *const ptys.Pty) bool {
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
        return ended;
    }

    /// Writes how the command ended below its output, where the cursor was.
    fn showEnd(self: *Terminal, exit: ptys.Exit) void {
        self.ended = exit;
        self.back = 0;
        // The program may have left colours or the alternate screen behind.
        self.grid.feed("\x1b[m\x1b[?1049l");
        if (self.grid.cursor.x != 0) self.grid.feed("\r\n");
        var buffer: [48]u8 = undefined;
        self.grid.feed("\x1b[33m");
        self.grid.feed(endText(exit, &buffer));
        self.grid.feed("\x1b[m\x1b[?25l");
    }

    /// A command's screen stays when it ends, with how it ended, until a key.
    fn followCommand(self: *Terminal, pty: *ptys.Pty, closed: bool, elapsed_ms: u32) void {
        const exited = pty.hasExited();
        if (closed and !exited) {
            self.closed_ms +|= elapsed_ms;
            if (self.closed_ms >= hang_up_ms and !self.hung_up) {
                pty.hangUp();
                self.hung_up = true;
            }
            return;
        }
        if (!exited) return;
        self.exited_ms +|= elapsed_ms;
        // Output written just before the end may still be on its way.
        if (!closed and self.exited_ms < drain_ms) return;
        pty.close();
        const exit = pty.exit orelse .unknown;
        self.pty = null;
        self.showEnd(exit);
    }

    pub fn tick(self: *Terminal, elapsed_ms: u32) kit.Action {
        if (self.esc_held_ms) |*held| held.* +|= elapsed_ms;
        self.quiet_ms +|= elapsed_ms;
        self.ringing_ms -|= elapsed_ms;
        const pty = if (self.pty) |*pty| pty else return .none;
        const closed = self.readOutput(pty);
        if (self.title_command != null) {
            self.followCommand(pty, closed, elapsed_ms);
            return .none;
        }
        // The shell: Terminal ends with it.
        if (!closed and !pty.hasExited()) return .none;
        pty.close();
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
            .finished => {
                self.title_command = "python3 python/convert.py";
                self.grid.feed("69.8\r\n");
                self.showEnd(.{ .code = 0 });
            },
            // As qubix.fish draws it: the prompt in yellow, the suggestion in bright black,
            // and the cursor before the suggestion.
            .fish => {
                self.fish = true;
                self.grid.feed("\x1b]0;~/t/demo\x07");
                self.grid.feed("\x1b[33mdemo >\x1b[m cat missing\r\n" ++
                    "cat: missing: No such file or directory\r\n" ++
                    "\x1b[33mdemo !\x1b[m git log\x1b[90m --oneline --max-count=3\x1b[m\x1b[24D");
            },
        }
    }

    /// The command, or else the title that the program set, or else "terminal".
    fn titleText(self: *const Terminal, buffer: *[64]u8) []const u8 {
        const back = if (self.grid.using_alternate) 0 else @min(self.back, self.grid.history_count);
        if (back > 0) return std.fmt.bufPrint(buffer, "scrollback -{d}", .{back}) catch unreachable;
        if (self.title_command) |command| return drawable(command, buffer);
        if (self.grid.title_length > 0) return drawable(self.grid.titleText(), buffer);
        return "terminal";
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
        const title = self.titleText(&title_buffer);
        var view_buffer: [16]u8 = undefined;
        const view = if (self.wide)
            std.fmt.bufPrint(&view_buffer, "{d}-{d} / {d}", .{ self.pan + 1, self.pan + visible_columns, wide_columns }) catch unreachable
        else
            std.fmt.bufPrint(&view_buffer, "{d} / wrap", .{narrow_columns}) catch unreachable;
        drawTitleBar(canvas, theme, title, view, self.ringing_ms > 0);

        kit.widgets.drawHintBar(canvas, theme, if (self.ended != null) &.{
            .{ .key = "any key", .action = "close" },
        } else if (back > 0) &.{
            .{ .key = "alt+pgup", .action = "older" },
            .{ .key = "alt+pgdn", .action = "newer" },
        } else if (self.wide) &.{
            .{ .key = "f6", .action = "wrap" },
            .{ .key = "f4/f5", .action = "pan" },
        } else if (self.fish) &.{
            .{ .key = "right", .action = "accept" },
            .{ .key = "tab", .action = "complete" },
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
    terminal.showExample(.fish);
    terminal.render(&test_canvas, context);
    try std.testing.expectEqualStrings("demo ! git log --oneline --max-count=3", terminal.grid.rowText(2, &text));
    // "demo ! " leaves 33 of 40 columns, as the design says; the cursor is after "git log".
    try std.testing.expectEqual(14, terminal.grid.cursor.x);
    var title: [64]u8 = undefined;
    try std.testing.expectEqualStrings("~/t/demo", terminal.titleText(&title));
}

test "random keys and output never crash the view" {
    const terminal = &test_terminal;
    terminal.setUp(null);
    const theme = kit.BuiltInTheme.default.load();
    const context: kit.Context = .{ .theme = &theme, .status = .{} };
    var prng: std.Random.DefaultPrng = .init(0x7e7);
    const random = prng.random();
    // Right accepts a suggestion and Tab completes in the Fish profile; both go to the program.
    const named = [_]kit.NamedKey{ .f4, .f5, .f6, .up, .enter, .pgup, .pgdn, .esc, .tab, .right, .left, .space, .backspace };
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

/// Runs the arguments as Terminal does, until the command has ended or 10 s have passed.
fn runToEnd(arena: std.mem.Allocator, arguments: []const [:0]const u8) !kit.Action {
    var environment = std.process.Environ.Map.init(arena);
    try environment.put("PATH", "/usr/bin:/bin");
    const terminal = &test_terminal;
    terminal.setUp(try ptys.Command.prepare(arena, &environment, arguments));
    _ = terminal.start();
    var waited_ms: u32 = 0;
    while (waited_ms < 10_000) : (waited_ms += 10) {
        const action = terminal.tick(10);
        if (action != .none or terminal.ended != null) return action;
        try std.Io.sleep(std.testing.io, .fromMilliseconds(10), .awake);
    }
    return error.Timeout;
}

test "a command keeps its screen and exit status until a key" {
    if (!ptys.supported) return error.SkipZigTest;
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    try std.testing.expectEqual(kit.Action.none, try runToEnd(arena.allocator(), &.{"printf hi; exit 3"}));
    const terminal = &test_terminal;
    try std.testing.expectEqual(ptys.Exit{ .code = 3 }, terminal.ended.?);
    var text: [256]u8 = undefined;
    try std.testing.expectEqualStrings("hi", terminal.grid.rowText(0, &text));
    try std.testing.expectEqualStrings("[exited 3] press a key", terminal.grid.rowText(1, &text));
    var title: [64]u8 = undefined;
    try std.testing.expectEqualStrings("printf hi; exit 3", terminal.titleText(&title));
    try std.testing.expectEqual(null, terminal.tickInterval());
    // The key that ended the command may still come up: only a new key quits.
    try std.testing.expectEqual(kit.Action.none, terminal.handleKey(.{ .key = .{ .named = .enter }, .down = false }));
    try std.testing.expectEqual(kit.Action.quit, terminal.handleKey(.{ .key = .{ .character = 'q' }, .down = true }));
}

test "one argument is a command line, so its quotes group words" {
    if (!ptys.supported) return error.SkipZigTest;
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    _ = try runToEnd(arena.allocator(), &.{"printf '%s|' 'a b' \"it's\" '$HOME' 'x\"y'"});
    var text: [256]u8 = undefined;
    try std.testing.expectEqualStrings("a b|it's|$HOME|x\"y|", test_terminal.grid.rowText(0, &text));
    try std.testing.expectEqual(ptys.Exit{ .code = 0 }, test_terminal.ended.?);
}

test "several arguments reach the program unchanged" {
    if (!ptys.supported) return error.SkipZigTest;
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    _ = try runToEnd(arena.allocator(), &.{ "printf", "%s|", "a b", "it's", "$HOME", ";exit 4" });
    var text: [256]u8 = undefined;
    try std.testing.expectEqualStrings("a b|it's|$HOME|;exit 4|", test_terminal.grid.rowText(0, &text));
    try std.testing.expectEqual(ptys.Exit{ .code = 0 }, test_terminal.ended.?);
    var title: [64]u8 = undefined;
    try std.testing.expectEqualStrings("printf %s| a b it's $HOME ;exit 4", test_terminal.titleText(&title));
}

test "a command killed by a signal says which, and a missing one exits with 127" {
    if (!ptys.supported) return error.SkipZigTest;
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    _ = try runToEnd(arena.allocator(), &.{"kill -TERM $$"});
    try std.testing.expectEqual(ptys.Exit{ .signal = 15 }, test_terminal.ended.?);
    var text: [256]u8 = undefined;
    const kept = test_terminal.grid.cursor.y;
    try std.testing.expectEqualStrings("[signal 15] press a key", test_terminal.grid.rowText(kept, &text));
    _ = try runToEnd(arena.allocator(), &.{ "no-such-program-for-qubix", "x" });
    try std.testing.expectEqual(ptys.Exit{ .code = 127 }, test_terminal.ended.?);
}

test "the shell, unlike a command, quits as soon as it ends" {
    if (!ptys.supported) return error.SkipZigTest;
    const argv = [_:null]?[*:0]const u8{ "/bin/sh", "-c", "exit 2" };
    const envp = [_:null]?[*:0]const u8{"PATH=/usr/bin:/bin"};
    const terminal = &test_terminal;
    terminal.setUp(.{ .path = "/bin/sh", .argv = &argv, .envp = &envp });
    _ = terminal.start();
    var waited_ms: u32 = 0;
    while (waited_ms < 10_000) : (waited_ms += 10) {
        if (terminal.tick(10) == .quit) break;
        try std.Io.sleep(std.testing.io, .fromMilliseconds(10), .awake);
    } else return error.Timeout;
    try std.testing.expectEqual(null, terminal.ended);
}

test "a status from wait() reads as an exit status or a signal" {
    try std.testing.expectEqual(ptys.Exit{ .code = 3 }, ptys.decodeStatus(0x0300));
    try std.testing.expectEqual(ptys.Exit{ .code = 0 }, ptys.decodeStatus(0));
    try std.testing.expectEqual(ptys.Exit{ .signal = 15 }, ptys.decodeStatus(0x000f));
    try std.testing.expectEqual(ptys.Exit{ .signal = 9 }, ptys.decodeStatus(0x0089));
    try std.testing.expectEqual(ptys.Exit.unknown, ptys.decodeStatus(0x137f));
}

test "the finished example shows the output and how the command ended" {
    const terminal = &test_terminal;
    terminal.showExample(.finished);
    var text: [256]u8 = undefined;
    try std.testing.expectEqualStrings("69.8", terminal.grid.rowText(0, &text));
    try std.testing.expectEqualStrings("[exited 0] press a key", terminal.grid.rowText(1, &text));
    var title: [64]u8 = undefined;
    try std.testing.expectEqualStrings("python3 python/convert.py", terminal.titleText(&title));
    const theme = kit.BuiltInTheme.default.load();
    terminal.render(&test_canvas, .{ .theme = &theme, .status = .{} });
}

/// Whether a row of the screen holds the text.
fn screenHas(terminal: *const Terminal, wanted: []const u8) bool {
    var text: [256]u8 = undefined;
    for (0..terminal.grid.rows) |row| {
        if (std.mem.find(u8, terminal.grid.rowText(row, &text), wanted) != null) return true;
    }
    return false;
}

/// Lets the program run until the screen shows the text, or 10 s have passed.
fn waitFor(terminal: *Terminal, wanted: []const u8) !void {
    var waited_ms: u32 = 0;
    while (waited_ms < 10_000) : (waited_ms += 10) {
        _ = terminal.tick(10);
        if (screenHas(terminal, wanted)) return;
        try std.Io.sleep(std.testing.io, .fromMilliseconds(10), .awake);
    }
    var text: [256]u8 = undefined;
    std.debug.print("waited for \"{s}\":\n", .{wanted});
    for (0..terminal.grid.rows) |row| std.debug.print("{s}\n", .{terminal.grid.rowText(row, &text)});
    return error.Timeout;
}

/// Types keys as the keyboard sends them: a space and Enter are named keys.
fn typeLine(terminal: *Terminal, line: []const u8) void {
    for (line) |character| _ = switch (character) {
        ' ' => press(terminal, .space, false),
        '\n' => press(terminal, .enter, false),
        else => terminal.handleKey(.{ .key = .{ .character = character }, .down = true }),
    };
}

/// Lets the program run until Terminal quits, or 10 s have passed.
fn waitForQuit(terminal: *Terminal) !void {
    var waited_ms: u32 = 0;
    while (waited_ms < 10_000) : (waited_ms += 10) {
        if (terminal.tick(10) == .quit) return;
        try std.Io.sleep(std.testing.io, .fromMilliseconds(10), .awake);
    }
    return error.Timeout;
}

test "a notice says once why the shell runs instead of fish" {
    if (!ptys.supported) return error.SkipZigTest;
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    var environment = std.process.Environ.Map.init(arena.allocator());
    try environment.put("PATH", "/nowhere");
    try environment.put("SHELL", "/bin/sh");
    try environment.put("ENV", "");
    // The same prompt for root, whose shell would show "# ".
    try environment.put("PS1", "$ ");
    const terminal = &test_terminal;
    terminal.setUp(try profiles.prepareFish(arena.allocator(), std.testing.io, &environment));
    _ = terminal.start();
    var text: [256]u8 = undefined;
    try std.testing.expectEqualStrings("fish isn't installed: using sh.", terminal.grid.rowText(0, &text));
    try std.testing.expectEqual(@as(grids.Ink, 3), terminal.grid.viewLine(0, 0)[0].style.foreground);
    // Keys typed before the shell reads them may be lost, so the test waits for its prompt.
    try waitFor(terminal, "$");
    typeLine(terminal, "exit\n");
    try waitForQuit(terminal);
}

test "fish gets Terminal's own configuration folder, and its programs the user's" {
    if (!ptys.supported) return error.SkipZigTest;
    const io = std.testing.io;
    var directory = std.testing.tmpDir(.{});
    defer directory.cleanup();
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    var folder_buffer: [1024]u8 = undefined;
    const folder = folder_buffer[0..try directory.dir.realPathFile(io, ".", &folder_buffer)];
    // A fake fish, which shows what it was given.
    try directory.dir.writeFile(io, .{ .sub_path = "fish", .data = "#!/bin/sh\nprintf '%s|%s\\n%s|%s' \"$1\" \"$2\" \"$XDG_CONFIG_HOME\" \"$QUBIX_XDG_CONFIG_HOME\"\n" });
    const fake = try directory.dir.openFile(io, "fish", .{});
    try fake.setPermissions(io, .executable_file);
    fake.close(io);
    var environment = std.process.Environ.Map.init(arena.allocator());
    try environment.put("PATH", folder);
    try environment.put("HOME", "/home/qubix");
    try environment.put("XDG_CONFIG_HOME", "/mine");
    const terminal = &test_terminal;
    terminal.setUp(try profiles.prepareFish(arena.allocator(), io, &environment));
    _ = terminal.start();
    try waitForQuit(terminal);
    try std.testing.expect(screenHas(terminal, "--interactive|--init-command"));
    try std.testing.expect(screenHas(terminal, "/mine/qubix/terminal|/mine"));
}

test "the Fish profile: prompt, failure marker, long folders, suggestions and a home left alone" {
    if (!ptys.supported) return error.SkipZigTest;
    const io = std.testing.io;
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    var system = std.process.Environ.Map.init(arena.allocator());
    try system.put("PATH", "/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin");
    var fish_buffer: [1024]u8 = undefined;
    const fish = profiles.findProgram(io, &system, "fish", &fish_buffer) orelse return error.SkipZigTest;

    var directory = std.testing.tmpDir(.{});
    defer directory.cleanup();
    var home_buffer: [1024]u8 = undefined;
    const home = home_buffer[0..try directory.dir.realPathFile(io, ".", &home_buffer)];
    try system.put("HOME", home);
    const terminal = &test_terminal;
    terminal.setUp(try profiles.fishCommand(arena.allocator(), &system, fish));
    _ = terminal.start();
    // Rows end without their trailing spaces.
    try waitFor(terminal, "~ >");
    typeLine(terminal, "false\n");
    try waitFor(terminal, "~ !");
    typeLine(terminal, "mkdir a-folder-with-a-long-name; cd a-folder-with-a-long-name\n");
    try waitFor(terminal, "a-folder-with-.. >");
    // The programs see the user's configuration folder again.
    typeLine(terminal, "set -q XDG_CONFIG_HOME; or echo restored\n");
    try waitFor(terminal, "restored");
    // History suggests the rest of a command, dimmed; Right takes it.
    typeLine(terminal, "set -q XDG");
    var waited_ms: u32 = 0;
    while (waited_ms < 10_000) : (waited_ms += 10) {
        _ = terminal.tick(10);
        const cursor = terminal.grid.cursor;
        const suggested = terminal.grid.viewLine(cursor.y, 0)[cursor.x];
        // Bright black, which Terminal draws in the theme's text colour.
        if (suggested.character == '_' and suggested.style.foreground == 8) break;
        try std.Io.sleep(std.testing.io, .fromMilliseconds(10), .awake);
    } else return error.Timeout;
    _ = press(terminal, .right, false);
    typeLine(terminal, "\n");
    var text: [256]u8 = undefined;
    waited_ms = 0;
    // A second "restored" shows that Enter ran the whole suggestion.
    while (waited_ms < 10_000) : (waited_ms += 10) {
        _ = terminal.tick(10);
        var found: usize = 0;
        for (0..terminal.grid.rows) |line| {
            if (std.mem.eql(u8, std.mem.trim(u8, terminal.grid.rowText(line, &text), " "), "restored")) found += 1;
        }
        if (found >= 2) break;
        try std.Io.sleep(std.testing.io, .fromMilliseconds(10), .awake);
    } else return error.Timeout;
    var title: [64]u8 = undefined;
    try std.testing.expect(std.mem.find(u8, terminal.titleText(&title), home) == null);
    typeLine(terminal, "exit\n");
    try waitForQuit(terminal);
    // fish's own folder is Terminal's; the user's fish folder was never made.
    _ = try directory.dir.statFile(io, ".config/qubix/terminal/fish", .{});
    try std.testing.expectError(error.FileNotFound, directory.dir.statFile(io, ".config/fish", .{}));
}
