//! The terminal emulator's core: a grid of styled characters, and the parser that turns a
//! program's output into changes of the grid. It understands the part of xterm's control
//! sequences that shells, pagers and full-screen editors use.

const std = @import("std");
const kit = @import("kit");

pub const max_columns = 80;
pub const max_rows = 24;
/// Lines that scrolled off the top of the main screen, kept to look back at.
pub const scrollback_lines = 500;

/// One of the 16 colours of a terminal, 0 to 15, or the program's default.
pub const Ink = u5;
pub const default_ink: Ink = 16;

pub const Style = packed struct(u16) {
    foreground: Ink = default_ink,
    background: Ink = default_ink,
    bold: bool = false,
    dim: bool = false,
    underline: bool = false,
    reverse: bool = false,
    _: u2 = 0,
};

pub const Cell = struct {
    /// A Unicode code point. 0 marks the right half of a wide character.
    character: u21 = ' ',
    style: Style = .{},
};

pub const Line = [max_columns]Cell;

const blank_line: Line = @splat(.{});

/// Where the next character goes, and what it looks like. ESC 7 saves all of it.
const Cursor = struct {
    x: usize = 0,
    y: usize = 0,
    /// Set after a character in the last column: the next one starts a new line. Programs
    /// rely on this delay to fill the last column without scrolling.
    pending_wrap: bool = false,
    pen: Style = .{},
    /// Rows count from the top of the scroll region.
    origin: bool = false,
    /// The DEC line drawing set replaces letters in G0 or G1, as ncurses uses for boxes.
    g0_line_drawing: bool = false,
    g1_line_drawing: bool = false,
    /// SO chose G1; SI goes back to G0.
    shifted: bool = false,
};

/// What OSC 52 gave: a text to copy, or more than the clipboard holds.
pub const Copy = union(enum) { text: []const u8, too_long };

const State = enum { ground, escape, escape_intermediate, csi, osc, string };

const max_parameters = 16;
/// Room for a deep folder, whose end is what the title bar shows.
const max_title = 256;

/// What the DEC line drawing set shows for the characters from '_' to '~'.
const line_drawing_set = [_]u21{
    ' ',    0x25C6, 0x2592, 'H',    'F',    'C',    'L',    0x00B0, 0x00B1, 'N',    'V',
    0x2518, 0x2510, 0x250C, 0x2514, 0x253C, 0x23BA, 0x23BB, 0x2500, 0x23BC, 0x23BD, 0x251C,
    0x2524, 0x2534, 0x252C, 0x2502, 0x2264, 0x2265, 0x03C0, 0x2260, 0x00A3, 0x00B7,
};

/// Columns a character takes: 2 for East Asian wide characters and emoji, 0 for combining
/// marks. The wide ones are those of Unicode's EastAsianWidth.txt, as wcwidth has them, so
/// that the cursor stays where programs expect it.
pub fn characterWidth(character: u21) u2 {
    const zero = [_][2]u21{
        .{ 0x0300, 0x036F }, .{ 0x0483, 0x0489 }, .{ 0x0591, 0x05BD }, .{ 0x0610, 0x061A },
        .{ 0x064B, 0x065F }, .{ 0x200B, 0x200F }, .{ 0x202A, 0x202E }, .{ 0x2060, 0x2064 },
        .{ 0x20D0, 0x20FF }, .{ 0xFE00, 0xFE0F }, .{ 0xFE20, 0xFE2F }, .{ 0xE0100, 0xE01EF },
    };
    const wide = [_][2]u21{
        .{ 0x1100, 0x115F },   .{ 0x231A, 0x231B },   .{ 0x2329, 0x232A },   .{ 0x23E9, 0x23EC },
        .{ 0x23F0, 0x23F0 },   .{ 0x23F3, 0x23F3 },   .{ 0x25FD, 0x25FE },   .{ 0x2614, 0x2615 },
        .{ 0x2648, 0x2653 },   .{ 0x267F, 0x267F },   .{ 0x2693, 0x2693 },   .{ 0x26A1, 0x26A1 },
        .{ 0x26AA, 0x26AB },   .{ 0x26BD, 0x26BE },   .{ 0x26C4, 0x26C5 },   .{ 0x26CE, 0x26CE },
        .{ 0x26D4, 0x26D4 },   .{ 0x26EA, 0x26EA },   .{ 0x26F2, 0x26F3 },   .{ 0x26F5, 0x26F5 },
        .{ 0x26FA, 0x26FA },   .{ 0x26FD, 0x26FD },   .{ 0x2705, 0x2705 },   .{ 0x270A, 0x270B },
        .{ 0x2728, 0x2728 },   .{ 0x274C, 0x274C },   .{ 0x274E, 0x274E },   .{ 0x2753, 0x2755 },
        .{ 0x2757, 0x2757 },   .{ 0x2795, 0x2797 },   .{ 0x27B0, 0x27B0 },   .{ 0x27BF, 0x27BF },
        .{ 0x2B1B, 0x2B1C },   .{ 0x2B50, 0x2B50 },   .{ 0x2B55, 0x2B55 },   .{ 0x2E80, 0x303E },
        .{ 0x3041, 0x3247 },   .{ 0x3250, 0x4DBF },   .{ 0x4E00, 0xA4C6 },   .{ 0xA960, 0xA97C },
        .{ 0xAC00, 0xD7A3 },   .{ 0xF900, 0xFAD9 },   .{ 0xFE10, 0xFE19 },   .{ 0xFE30, 0xFE6B },
        .{ 0xFF01, 0xFF60 },   .{ 0xFFE0, 0xFFE6 },   .{ 0x16FE0, 0x18CD5 }, .{ 0x18D00, 0x18D08 },
        .{ 0x1AFF0, 0x1B2FB }, .{ 0x1F004, 0x1F004 }, .{ 0x1F0CF, 0x1F0CF }, .{ 0x1F18E, 0x1F18E },
        .{ 0x1F191, 0x1F19A }, .{ 0x1F200, 0x1F265 }, .{ 0x1F300, 0x1F320 }, .{ 0x1F32D, 0x1F335 },
        .{ 0x1F337, 0x1F37C }, .{ 0x1F37E, 0x1F393 }, .{ 0x1F3A0, 0x1F3CA }, .{ 0x1F3CF, 0x1F3D3 },
        .{ 0x1F3E0, 0x1F3F0 }, .{ 0x1F3F4, 0x1F3F4 }, .{ 0x1F3F8, 0x1F43E }, .{ 0x1F440, 0x1F440 },
        .{ 0x1F442, 0x1F4FC }, .{ 0x1F4FF, 0x1F53D }, .{ 0x1F54B, 0x1F54E }, .{ 0x1F550, 0x1F567 },
        .{ 0x1F57A, 0x1F57A }, .{ 0x1F595, 0x1F596 }, .{ 0x1F5A4, 0x1F5A4 }, .{ 0x1F5FB, 0x1F64F },
        .{ 0x1F680, 0x1F6C5 }, .{ 0x1F6CC, 0x1F6CC }, .{ 0x1F6D0, 0x1F6D2 }, .{ 0x1F6D5, 0x1F6DF },
        .{ 0x1F6EB, 0x1F6EC }, .{ 0x1F6F4, 0x1F6FC }, .{ 0x1F7E0, 0x1F7F0 }, .{ 0x1F90C, 0x1F93A },
        .{ 0x1F93C, 0x1F945 }, .{ 0x1F947, 0x1F9FF }, .{ 0x1FA70, 0x1FAF8 }, .{ 0x20000, 0x2EE5D },
        .{ 0x2F800, 0x2FA1D }, .{ 0x30000, 0x323AF },
    };
    if (character < 0x300) return 1;
    for (zero) |range| if (character >= range[0] and character <= range[1]) return 0;
    for (wide) |range| if (character >= range[0] and character <= range[1]) return 2;
    return 1;
}

/// The nearest of the 16 colours to a colour given as red, green and blue.
fn inkForRgb(red: u32, green: u32, blue: u32) Ink {
    const high = @max(red, @max(green, blue));
    const low = @min(red, @min(green, blue));
    if (high - low < 48) {
        if (high < 64) return 0;
        if (high < 160) return 8;
        if (high < 224) return 7;
        return 15;
    }
    const middle = (high + low) / 2;
    var ink: Ink = 0;
    if (red > middle) ink |= 1;
    if (green > middle) ink |= 2;
    if (blue > middle) ink |= 4;
    return if (high > 200) ink + 8 else ink;
}

/// The nearest of the 16 colours to one of the 256 of xterm.
fn inkForIndex(index: u32) Ink {
    if (index < 16) return @intCast(index);
    if (index < 232) {
        const levels = [_]u32{ 0, 95, 135, 175, 215, 255 };
        const cube = index - 16;
        return inkForRgb(levels[cube / 36], levels[cube / 6 % 6], levels[cube % 6]);
    }
    const gray = 8 + (@min(index, @as(u32, 255)) - 232) * 10;
    return inkForRgb(gray, gray, gray);
}

pub const Grid = struct {
    // The lines come first: reset() keeps them and the scrollback, and sets everything else.
    main: [max_rows]Line = undefined,
    alternate: [max_rows]Line = undefined,
    history: [scrollback_lines]Line = undefined,
    /// The text of an OSC 52, by which a program copies, decoded from base64 as it comes.
    copied: [kit.clipboard.max_bytes]u8 = undefined,
    history_start: usize = 0,
    history_count: usize = 0,
    /// Counts the lines that went into the scrollback, so that a view of it can stay on its
    /// lines while more arrive.
    scrolled: usize = 0,

    columns: usize = 40,
    rows: usize = 8,
    using_alternate: bool = false,
    cursor: Cursor = .{},
    /// For ESC 7 and ESC 8.
    saved: Cursor = .{},
    /// The cursor of the main screen while the alternate screen shows.
    saved_for_alternate: Cursor = .{},
    scroll_top: usize = 0,
    scroll_bottom: usize = 7,
    tab_stops: [max_columns]bool = @splat(false),
    autowrap: bool = true,
    insert: bool = false,
    cursor_visible: bool = true,
    /// Arrow keys send ESC O A instead of ESC [ A.
    application_cursor: bool = false,
    /// The mouse reports a program asked for, one bit each: 1000 clicks, 1002 drags and 1003
    /// all motion. Any of them gets the wheel.
    mouse_modes: u3 = 0,
    /// The program wants to know a paste from typing (2004): ESC [ 200 ~ and ESC [ 201 ~ go
    /// around it.
    bracketed_paste: bool = false,
    /// Mouse reports in SGR form (1006), ESC [ < b ; x ; y M, instead of bytes after ESC [ M.
    mouse_sgr: bool = false,
    last_printed: u21 = ' ',

    title: [max_title]u8 = undefined,
    title_length: usize = 0,
    /// Counts BEL characters, so that the app can show each one.
    bells: u32 = 0,
    /// Answers to the program, such as the cursor position. The app sends them on.
    response: [256]u8 = undefined,
    response_length: usize = 0,

    state: State = .ground,
    parameters: [max_parameters]u32 = undefined,
    /// Whether a parameter followed a colon: a sub-parameter, as in 38:2::255:0:0.
    is_sub: [max_parameters]bool = undefined,
    parameter_count: usize = 0,
    current: u32 = 0,
    has_digits: bool = false,
    next_is_sub: bool = false,
    private: u8 = 0,
    intermediate: u8 = 0,
    /// The sequence is malformed or too long. It is read to its end without effect.
    ignored: bool = false,
    osc: [max_title + 8]u8 = undefined,
    osc_length: usize = 0,
    /// The rest of the OSC is the base64 of a text to copy: its bits so far, how many of them
    /// don't fill a byte yet, and what became of it.
    copying: bool = false,
    copy_bits: u32 = 0,
    copy_bit_count: u5 = 0,
    copied_length: usize = 0,
    copy_result: enum { good, invalid, too_long } = .good,
    /// The copy is whole, and waits for the app to take it.
    copy_waits: bool = false,
    string_escape: bool = false,
    utf8: [4]u8 = undefined,
    utf8_length: u3 = 0,
    utf8_needed: u3 = 0,

    /// Sets the size and clears the screens, the modes and the parser, but keeps the
    /// scrollback, as xterm does.
    pub fn reset(self: *Grid, columns: usize, rows: usize) void {
        const info = @typeInfo(Grid).@"struct";
        inline for (info.field_names, info.field_types, info.field_attrs) |name, Field, attributes| {
            const kept = comptime for ([_][]const u8{ "main", "alternate", "history", "copied", "history_start", "history_count", "scrolled" }) |big| {
                if (std.mem.eql(u8, name, big)) break true;
            } else false;
            if (!kept) @field(self, name) = attributes.defaultValue(Field).?;
        }
        self.columns = std.math.clamp(columns, 2, max_columns);
        self.rows = std.math.clamp(rows, 2, max_rows);
        self.scroll_bottom = self.rows - 1;
        for (&self.main) |*line| line.* = blank_line;
        for (&self.alternate) |*line| line.* = blank_line;
        for (&self.tab_stops, 0..) |*stop, column| stop.* = column % 8 == 0;
    }

    /// A reset that also forgets the scrollback.
    pub fn init(self: *Grid, columns: usize, rows: usize) void {
        self.history_start = 0;
        self.history_count = 0;
        self.scrolled = 0;
        self.reset(columns, rows);
    }

    /// Whether the program asked for mouse reports.
    pub fn reportsMouse(self: *const Grid) bool {
        return self.mouse_modes != 0;
    }

    pub fn lines(self: *Grid) *[max_rows]Line {
        return if (self.using_alternate) &self.alternate else &self.main;
    }

    fn linesConst(self: *const Grid) *const [max_rows]Line {
        return if (self.using_alternate) &self.alternate else &self.main;
    }

    /// A line of the scrollback, 0 being the oldest.
    fn historyLine(self: *const Grid, position: usize) *const Line {
        return &self.history[(self.history_start + position) % scrollback_lines];
    }

    fn pushHistory(self: *Grid, line: *const Line) void {
        self.scrolled +%= 1;
        if (self.history_count < scrollback_lines) {
            self.history[(self.history_start + self.history_count) % scrollback_lines] = line.*;
            self.history_count += 1;
        } else {
            self.history[self.history_start] = line.*;
            self.history_start = (self.history_start + 1) % scrollback_lines;
        }
    }

    /// The line shown in a row when the view is some lines back in the scrollback.
    pub fn viewLine(self: *const Grid, row: usize, back: usize) *const Line {
        const screen = self.linesConst();
        if (self.using_alternate or back == 0) return &screen[row];
        const shown = @min(back, self.history_count);
        if (row >= shown) return &screen[row - shown];
        return self.historyLine(self.history_count - shown + row);
    }

    /// A line of the scrollback, then of the screen: 0 is the oldest line kept.
    pub fn anyLine(self: *const Grid, position: usize) *const Line {
        if (position < self.history_count) return self.historyLine(position);
        return &self.linesConst()[position - self.history_count];
    }

    /// The text of a line without its trailing spaces, as UTF-8. For tests and snapshots.
    pub fn lineText(self: *const Grid, line: *const Line, buffer: []u8) []const u8 {
        var length: usize = 0;
        for (line[0..self.columns]) |cell| {
            if (cell.character == 0) continue;
            if (length + 4 > buffer.len) break;
            length += std.unicode.utf8Encode(cell.character, buffer[length..]) catch 0;
        }
        return std.mem.trimEnd(u8, buffer[0..length], " ");
    }

    pub fn rowText(self: *const Grid, row: usize, buffer: []u8) []const u8 {
        return self.lineText(&self.linesConst()[row], buffer);
    }

    pub fn titleText(self: *const Grid) []const u8 {
        return self.title[0..self.title_length];
    }

    /// The answers for the program since the last call.
    pub fn takeResponse(self: *Grid) []const u8 {
        defer self.response_length = 0;
        return self.response[0..self.response_length];
    }

    /// What the program copied since the last call. The text is good until the next feed.
    pub fn takeCopy(self: *Grid) ?Copy {
        if (!self.copy_waits) return null;
        self.copy_waits = false;
        return if (self.copy_result == .too_long) .too_long else .{ .text = self.copied[0..self.copied_length] };
    }

    fn respond(self: *Grid, bytes: []const u8) void {
        if (self.response_length + bytes.len > self.response.len) return;
        @memcpy(self.response[self.response_length..][0..bytes.len], bytes);
        self.response_length += bytes.len;
    }

    // Changes of the grid. Each keeps the cursor on the grid.

    /// An empty cell, in the current background colour, as xterm erases.
    fn blank(self: *const Grid) Cell {
        return .{ .style = .{ .background = self.cursor.pen.background } };
    }

    fn fill(self: *const Grid, cells: []Cell) void {
        @memset(cells, self.blank());
    }

    fn scrollUpIn(self: *Grid, top: usize, bottom: usize, count: usize, keep: bool) void {
        const screen = self.lines();
        const n = @min(count, bottom + 1 - top);
        if (keep and top == 0 and !self.using_alternate) {
            for (screen[0..n]) |*line| self.pushHistory(line);
        }
        var row = top;
        while (row + n <= bottom) : (row += 1) screen[row] = screen[row + n];
        for (screen[bottom + 1 - n .. bottom + 1]) |*line| self.fill(line);
    }

    fn scrollDownIn(self: *Grid, top: usize, bottom: usize, count: usize) void {
        const screen = self.lines();
        const n = @min(count, bottom + 1 - top);
        var row = bottom;
        while (row >= top + n) : (row -= 1) screen[row] = screen[row - n];
        for (screen[top .. top + n]) |*line| self.fill(line);
    }

    fn index(self: *Grid) void {
        self.cursor.pending_wrap = false;
        if (self.cursor.y == self.scroll_bottom) {
            self.scrollUpIn(self.scroll_top, self.scroll_bottom, 1, true);
        } else if (self.cursor.y + 1 < self.rows) self.cursor.y += 1;
    }

    fn reverseIndex(self: *Grid) void {
        self.cursor.pending_wrap = false;
        if (self.cursor.y == self.scroll_top) {
            self.scrollDownIn(self.scroll_top, self.scroll_bottom, 1);
        } else if (self.cursor.y > 0) self.cursor.y -= 1;
    }

    fn moveTo(self: *Grid, row: usize, column: usize) void {
        self.cursor.pending_wrap = false;
        self.cursor.x = @min(column, self.columns - 1);
        if (self.cursor.origin) {
            self.cursor.y = @min(self.scroll_top +| row, self.scroll_bottom);
        } else self.cursor.y = @min(row, self.rows - 1);
    }

    fn moveUp(self: *Grid, n: usize) void {
        const top = if (self.cursor.y >= self.scroll_top) self.scroll_top else 0;
        self.cursor.y = @max(self.cursor.y -| n, top);
        self.cursor.pending_wrap = false;
    }

    fn moveDown(self: *Grid, n: usize) void {
        const bottom = if (self.cursor.y <= self.scroll_bottom) self.scroll_bottom else self.rows - 1;
        self.cursor.y = @min(self.cursor.y +| n, bottom);
        self.cursor.pending_wrap = false;
    }

    fn moveForward(self: *Grid, n: usize) void {
        self.cursor.x = @min(self.cursor.x +| n, self.columns - 1);
        self.cursor.pending_wrap = false;
    }

    fn moveBack(self: *Grid, n: usize) void {
        self.cursor.x -|= n;
        self.cursor.pending_wrap = false;
    }

    fn tab(self: *Grid, count: usize) void {
        self.cursor.pending_wrap = false;
        for (0..@min(count, self.columns)) |_| {
            var column = self.cursor.x + 1;
            while (column < self.columns and !self.tab_stops[column]) column += 1;
            self.cursor.x = @min(column, self.columns - 1);
        }
    }

    fn backTab(self: *Grid, count: usize) void {
        self.cursor.pending_wrap = false;
        for (0..@min(count, self.columns)) |_| {
            var column = self.cursor.x;
            while (column > 0) {
                column -= 1;
                if (self.tab_stops[column]) break;
            }
            self.cursor.x = column;
        }
    }

    /// Clears each half of a wide character that lost its other half, as when a part of the
    /// line was erased or moved.
    fn mend(self: *const Grid, line: *Line) void {
        for (line[0..self.columns], 0..) |*cell, x| {
            if (cell.character == 0) {
                if (x == 0 or characterWidth(line[x - 1].character) != 2) cell.character = ' ';
            } else if (characterWidth(cell.character) == 2) {
                if (x + 1 == self.columns or line[x + 1].character != 0) cell.character = ' ';
            }
        }
    }

    fn eraseLine(self: *Grid, mode: usize) void {
        const line = &self.lines()[self.cursor.y];
        const x = self.cursor.x;
        switch (mode) {
            0 => self.fill(line[x..self.columns]),
            1 => self.fill(line[0 .. x + 1]),
            2 => self.fill(line[0..self.columns]),
            else => {},
        }
        self.mend(line);
        self.cursor.pending_wrap = false;
    }

    fn eraseDisplay(self: *Grid, mode: usize) void {
        const screen = self.lines();
        const y = self.cursor.y;
        switch (mode) {
            0 => {
                self.eraseLine(0);
                for (screen[y + 1 .. self.rows]) |*line| self.fill(line);
            },
            1 => {
                for (screen[0..y]) |*line| self.fill(line);
                self.eraseLine(1);
            },
            2 => for (screen[0..self.rows]) |*line| self.fill(line),
            3 => {
                self.history_start = 0;
                self.history_count = 0;
            },
            else => {},
        }
        self.cursor.pending_wrap = false;
    }

    fn eraseCharacters(self: *Grid, n: usize) void {
        const line = &self.lines()[self.cursor.y];
        self.fill(line[self.cursor.x..@min(self.cursor.x +| n, self.columns)]);
        self.mend(line);
        self.cursor.pending_wrap = false;
    }

    fn insertCharacters(self: *Grid, count: usize) void {
        const line = self.lines()[self.cursor.y][0..self.columns];
        const x = self.cursor.x;
        const n = @min(count, self.columns - x);
        std.mem.copyBackwards(Cell, line[x + n ..], line[x .. self.columns - n]);
        self.fill(line[x .. x + n]);
        self.mend(&self.lines()[self.cursor.y]);
        self.cursor.pending_wrap = false;
    }

    fn deleteCharacters(self: *Grid, count: usize) void {
        const line = self.lines()[self.cursor.y][0..self.columns];
        const x = self.cursor.x;
        const n = @min(count, self.columns - x);
        std.mem.copyForwards(Cell, line[x .. self.columns - n], line[x + n ..]);
        self.fill(line[self.columns - n ..]);
        self.mend(&self.lines()[self.cursor.y]);
        self.cursor.pending_wrap = false;
    }

    fn insertLines(self: *Grid, n: usize) void {
        if (self.cursor.y < self.scroll_top or self.cursor.y > self.scroll_bottom) return;
        self.scrollDownIn(self.cursor.y, self.scroll_bottom, n);
        self.cursor.x = 0;
        self.cursor.pending_wrap = false;
    }

    fn deleteLines(self: *Grid, n: usize) void {
        if (self.cursor.y < self.scroll_top or self.cursor.y > self.scroll_bottom) return;
        self.scrollUpIn(self.cursor.y, self.scroll_bottom, n, false);
        self.cursor.x = 0;
        self.cursor.pending_wrap = false;
    }

    fn setScrollRegion(self: *Grid, top: usize, bottom: usize) void {
        const last = @min(bottom, self.rows);
        if (top == 0 or top >= last) return;
        self.scroll_top = top - 1;
        self.scroll_bottom = last - 1;
        self.moveTo(0, 0);
    }

    /// Before a cell is written, clears the other half of a wide character it belongs to.
    fn splitWide(line: *Line, at: usize) void {
        if (line[at].character == 0 and at > 0) line[at - 1].character = ' ';
        if (at + 1 < max_columns and line[at + 1].character == 0) line[at + 1].character = ' ';
    }

    fn print(self: *Grid, code_point: u21) void {
        var character = code_point;
        const drawing = if (self.cursor.shifted) self.cursor.g1_line_drawing else self.cursor.g0_line_drawing;
        if (drawing and character >= '_' and character <= '~') character = line_drawing_set[character - '_'];
        // C1 control characters, which arrive as UTF-8, show nothing.
        if (character >= 0x80 and character < 0xA0) return;
        const width = characterWidth(character);
        if (width == 0) return;
        if (self.cursor.pending_wrap) {
            self.cursor.x = 0;
            self.index();
        }
        if (width == 2 and self.cursor.x + 1 >= self.columns) {
            if (self.autowrap) {
                self.fill(self.lines()[self.cursor.y][self.cursor.x..self.columns]);
                self.cursor.x = 0;
                self.index();
            } else self.cursor.x = self.columns - 2;
        }
        if (self.insert) self.insertCharacters(width);
        const line = &self.lines()[self.cursor.y];
        const x = self.cursor.x;
        splitWide(line, x);
        line[x] = .{ .character = character, .style = self.cursor.pen };
        if (width == 2) {
            splitWide(line, x + 1);
            line[x + 1] = .{ .character = 0, .style = self.cursor.pen };
        }
        self.last_printed = character;
        if (x + width >= self.columns) {
            self.cursor.x = self.columns - 1;
            self.cursor.pending_wrap = self.autowrap;
        } else self.cursor.x = x + width;
    }

    fn saveCursor(self: *Grid) void {
        self.saved = self.cursor;
    }

    /// Puts a saved cursor back. In origin mode it stays inside the scroll region, which may be another one by now.
    fn restoreCursor(self: *Grid, saved: Cursor) void {
        self.cursor = saved;
        self.cursor.x = @min(self.cursor.x, self.columns - 1);
        self.cursor.y = if (saved.origin) std.math.clamp(self.cursor.y, self.scroll_top, self.scroll_bottom) else @min(self.cursor.y, self.rows - 1);
    }

    fn useAlternate(self: *Grid, on: bool, clear: bool) void {
        if (on == self.using_alternate) return;
        self.using_alternate = on;
        if (on and clear) for (self.alternate[0..self.rows]) |*line| self.fill(line);
    }

    /// DECSTR: the modes a program may have left behind, back to their defaults.
    fn softReset(self: *Grid) void {
        self.cursor_visible = true;
        self.insert = false;
        self.autowrap = true;
        self.application_cursor = false;
        self.scroll_top = 0;
        self.scroll_bottom = self.rows - 1;
        self.cursor.pen = .{};
        self.cursor.origin = false;
        self.cursor.g0_line_drawing = false;
        self.cursor.g1_line_drawing = false;
        self.cursor.shifted = false;
        self.saved = .{};
    }

    /// DECALN: fills the screen with E, to line up a display.
    fn alignmentTest(self: *Grid) void {
        for (self.lines()[0..self.rows]) |*line| @memset(line[0..self.columns], .{ .character = 'E' });
        self.scroll_top = 0;
        self.scroll_bottom = self.rows - 1;
        self.cursor.origin = false;
        self.moveTo(0, 0);
    }

    /// Changes the size. Lines above the cursor go into the scrollback when the grid gets
    /// shorter, and cells beyond the last column are cleared when it gets narrower.
    pub fn resize(self: *Grid, columns: usize, rows: usize) void {
        const new_columns = std.math.clamp(columns, 2, max_columns);
        const new_rows = std.math.clamp(rows, 2, max_rows);
        const screens = [_]*[max_rows]Line{ &self.main, &self.alternate };
        if (new_columns < self.columns) for (screens) |screen| {
            for (screen) |*line| @memset(line[new_columns..], .{});
        };
        if (new_rows < self.rows) {
            const shift = (self.cursor.y + 1) -| new_rows;
            if (shift > 0) {
                for (self.main[0..shift]) |*line| self.pushHistory(line);
                for (screens) |screen| std.mem.copyForwards(Line, screen[0 .. self.rows - shift], screen[shift..self.rows]);
                self.cursor.y -= shift;
            }
        }
        for (screens) |screen| {
            for (screen[@min(new_rows, self.rows)..]) |*line| line.* = blank_line;
        }
        self.columns = new_columns;
        self.rows = new_rows;
        for (screens) |screen| {
            for (screen) |*line| self.mend(line);
        }
        self.scroll_top = 0;
        self.scroll_bottom = new_rows - 1;
        for ([_]*Cursor{ &self.cursor, &self.saved, &self.saved_for_alternate }) |cursor| {
            cursor.x = @min(cursor.x, new_columns - 1);
            cursor.y = @min(cursor.y, new_rows - 1);
            cursor.pending_wrap = false;
        }
    }

    // The parser follows the state machine of the VT500 series: escape sequences, control
    // sequences (CSI), operating system commands (OSC), and strings that it skips.

    /// A parameter of the current sequence. 0 and a missing one mean the default.
    fn parameter(self: *const Grid, position: usize, default: usize) usize {
        if (position >= self.parameter_count or self.parameters[position] == 0) return default;
        return self.parameters[position];
    }

    fn pushParameter(self: *Grid) void {
        if (self.parameter_count == max_parameters) {
            self.ignored = true;
            return;
        }
        self.parameters[self.parameter_count] = self.current;
        self.is_sub[self.parameter_count] = self.next_is_sub;
        self.parameter_count += 1;
        self.current = 0;
        self.has_digits = false;
        self.next_is_sub = false;
    }

    /// A colour after 38 or 48, as 5;n or 2;r;g;b, or with colons. Returns the ink and the
    /// position of the last parameter it used.
    fn extendedInk(self: *const Grid, start: usize) struct { ink: ?Ink, last: usize } {
        const count = self.parameter_count;
        if (start + 1 >= count) return .{ .ink = null, .last = count - 1 };
        if (self.is_sub[start + 1]) {
            var end = start + 1;
            while (end + 1 < count and self.is_sub[end + 1]) end += 1;
            const group = self.parameters[start + 1 .. end + 1];
            const ink: ?Ink = switch (group[0]) {
                5 => if (group.len >= 2) inkForIndex(group[1]) else null,
                2 => if (group.len >= 5) inkForRgb(group[2], group[3], group[4]) else if (group.len == 4) inkForRgb(group[1], group[2], group[3]) else null,
                else => null,
            };
            return .{ .ink = ink, .last = end };
        }
        const values = self.parameters[0..count];
        switch (values[start + 1]) {
            5 => if (start + 2 < count) return .{ .ink = inkForIndex(values[start + 2]), .last = start + 2 },
            2 => if (start + 4 < count) return .{ .ink = inkForRgb(values[start + 2], values[start + 3], values[start + 4]), .last = start + 4 },
            else => {},
        }
        return .{ .ink = null, .last = count - 1 };
    }

    fn selectGraphicRendition(self: *Grid) void {
        const pen = &self.cursor.pen;
        if (self.parameter_count == 0) {
            pen.* = .{};
            return;
        }
        var position: usize = 0;
        while (position < self.parameter_count) : (position += 1) {
            const code = self.parameters[position];
            const has_sub = position + 1 < self.parameter_count and self.is_sub[position + 1];
            switch (code) {
                0 => pen.* = .{},
                1 => pen.bold = true,
                2 => pen.dim = true,
                4 => pen.underline = !(has_sub and self.parameters[position + 1] == 0),
                7 => pen.reverse = true,
                21 => pen.underline = true,
                22 => {
                    pen.bold = false;
                    pen.dim = false;
                },
                24 => pen.underline = false,
                27 => pen.reverse = false,
                30...37 => pen.foreground = @intCast(code - 30),
                39 => pen.foreground = default_ink,
                40...47 => pen.background = @intCast(code - 40),
                49 => pen.background = default_ink,
                90...97 => pen.foreground = @intCast(code - 90 + 8),
                100...107 => pen.background = @intCast(code - 100 + 8),
                38, 48 => {
                    const found = self.extendedInk(position);
                    if (found.ink) |ink| {
                        if (code == 38) pen.foreground = ink else pen.background = ink;
                    }
                    position = found.last;
                    continue;
                },
                else => {},
            }
            while (position + 1 < self.parameter_count and self.is_sub[position + 1]) position += 1;
        }
    }

    fn setModes(self: *Grid, on: bool) void {
        for (self.parameters[0..self.parameter_count]) |mode| {
            if (mode == 4) self.insert = on;
        }
    }

    fn setPrivateModes(self: *Grid, on: bool) void {
        for (self.parameters[0..self.parameter_count]) |mode| switch (mode) {
            1 => self.application_cursor = on,
            6 => {
                self.cursor.origin = on;
                self.moveTo(0, 0);
            },
            7 => {
                self.autowrap = on;
                if (!on) self.cursor.pending_wrap = false;
            },
            25 => self.cursor_visible = on,
            1000, 1002, 1003 => {
                const bit = @as(u3, 1) << @intCast(@min(mode - 1000, 2));
                if (on) self.mouse_modes |= bit else self.mouse_modes &= ~bit;
            },
            1006 => self.mouse_sgr = on,
            2004 => self.bracketed_paste = on,
            47 => self.useAlternate(on, false),
            1047 => self.useAlternate(on, true),
            1048 => if (on) self.saveCursor() else self.restoreCursor(self.saved),
            1049 => if (on) {
                if (!self.using_alternate) self.saved_for_alternate = self.cursor;
                self.useAlternate(true, true);
            } else if (self.using_alternate) {
                self.useAlternate(false, false);
                self.restoreCursor(self.saved_for_alternate);
            },
            else => {},
        };
    }

    fn reportStatus(self: *Grid, kind: usize) void {
        switch (kind) {
            5 => self.respond("\x1b[0n"),
            6 => {
                const top = if (self.cursor.origin) self.scroll_top else 0;
                var buffer: [32]u8 = undefined;
                self.respond(std.fmt.bufPrint(&buffer, "\x1b[{d};{d}R", .{ self.cursor.y -| top + 1, self.cursor.x + 1 }) catch unreachable);
            },
            else => {},
        }
    }

    fn dispatchControlSequence(self: *Grid, final: u8) void {
        switch (self.private) {
            0 => {},
            '?' => {
                if (self.intermediate != 0) return;
                if (final == 'h') self.setPrivateModes(true);
                if (final == 'l') self.setPrivateModes(false);
                return;
            },
            '>' => {
                if (final == 'c' and self.intermediate == 0 and self.parameter(0, 0) == 0) self.respond("\x1b[>0;0;0c");
                return;
            },
            else => return,
        }
        if (self.intermediate != 0) {
            if (self.intermediate == '!' and final == 'p') self.softReset();
            return;
        }
        const n = @min(self.parameter(0, 1), 9999);
        switch (final) {
            'A' => self.moveUp(n),
            'B', 'e' => self.moveDown(n),
            'C', 'a' => self.moveForward(n),
            'D' => self.moveBack(n),
            'E' => {
                self.moveDown(n);
                self.cursor.x = 0;
            },
            'F' => {
                self.moveUp(n);
                self.cursor.x = 0;
            },
            // CHA, and HPA, whose final byte is the grave accent.
            'G', 0x60 => {
                self.cursor.x = @min(n - 1, self.columns - 1);
                self.cursor.pending_wrap = false;
            },
            'H', 'f' => self.moveTo(self.parameter(0, 1) - 1, self.parameter(1, 1) - 1),
            'd' => self.moveTo(n - 1, self.cursor.x),
            'I' => self.tab(n),
            'Z' => self.backTab(n),
            'J' => self.eraseDisplay(self.parameter(0, 0)),
            'K' => self.eraseLine(self.parameter(0, 0)),
            'X' => self.eraseCharacters(n),
            '@' => self.insertCharacters(n),
            'P' => self.deleteCharacters(n),
            'L' => self.insertLines(n),
            'M' => self.deleteLines(n),
            'S' => self.scrollUpIn(self.scroll_top, self.scroll_bottom, n, false),
            // With more parameters, T starts mouse highlighting, which isn't supported.
            'T' => if (self.parameter_count <= 1) self.scrollDownIn(self.scroll_top, self.scroll_bottom, n),
            'b' => for (0..@min(n, self.columns * self.rows)) |_| self.print(self.last_printed),
            'm' => self.selectGraphicRendition(),
            'r' => self.setScrollRegion(self.parameter(0, 1), self.parameter(1, self.rows)),
            'h' => self.setModes(true),
            'l' => self.setModes(false),
            'n' => self.reportStatus(self.parameter(0, 0)),
            'c' => if (self.parameter(0, 0) == 0) self.respond("\x1b[?1;2c"),
            'g' => switch (self.parameter(0, 0)) {
                0 => self.tab_stops[self.cursor.x] = false,
                3 => @memset(&self.tab_stops, false),
                else => {},
            },
            's' => self.saveCursor(),
            'u' => self.restoreCursor(self.saved),
            else => {},
        }
    }

    /// Once "52;c;" has come, what follows is the text to copy. The part between the semicolons
    /// names a selection of the desktop; there is one clipboard here, so any will do.
    fn startCopy(self: *Grid) void {
        const command = self.osc[0..self.osc_length];
        if (command.len <= "52;".len or command[command.len - 1] != ';' or !std.mem.startsWith(u8, command, "52;")) return;
        self.copying = true;
        self.copy_bits = 0;
        self.copy_bit_count = 0;
        self.copied_length = 0;
        self.copy_result = .good;
        self.copy_waits = false;
    }

    /// One character of the base64. A ? asks for the clipboard's text, which no program gets: like
    /// everything that isn't base64, it makes the command invalid, and nothing answers.
    fn decodeCopy(self: *Grid, byte: u8) void {
        const value = switch (byte) {
            'A'...'Z' => byte - 'A',
            'a'...'z' => byte - 'a' + 26,
            '0'...'9' => byte - '0' + 52,
            '+' => 62,
            '/' => 63,
            '=', '\r', '\n' => return,
            else => {
                self.copy_result = .invalid;
                return;
            },
        };
        self.copy_bits = self.copy_bits << 6 | value;
        self.copy_bit_count += 6;
        if (self.copy_bit_count < 8) return;
        self.copy_bit_count -= 8;
        if (self.copied_length == self.copied.len) {
            if (self.copy_result == .good) self.copy_result = .too_long;
            return;
        }
        self.copied[self.copied_length] = @truncate(self.copy_bits >> self.copy_bit_count);
        self.copied_length += 1;
    }

    fn finishOperatingSystemCommand(self: *Grid) void {
        if (self.copying) {
            self.copying = false;
            self.copy_waits = self.copied_length > 0 and self.copy_result != .invalid;
            return;
        }
        const command = self.osc[0..self.osc_length];
        if (command.len < 2 or command[1] != ';' or (command[0] != '0' and command[0] != '2')) return;
        const title = command[2..];
        var length = @min(title.len, max_title);
        // A title too long to keep ends before a character that is cut.
        if (length < title.len) while (length > 0 and title[length] & 0xc0 == 0x80) {
            length -= 1;
        };
        @memcpy(self.title[0..length], title[0..length]);
        self.title_length = length;
    }

    /// C0 control characters. They act even in the middle of an escape sequence.
    fn control(self: *Grid, byte: u8) void {
        switch (byte) {
            0x07 => self.bells +%= 1,
            0x08 => self.moveBack(1),
            0x09 => self.tab(1),
            0x0a, 0x0b, 0x0c => self.index(),
            0x0d => {
                self.cursor.x = 0;
                self.cursor.pending_wrap = false;
            },
            0x0e => self.cursor.shifted = true,
            0x0f => self.cursor.shifted = false,
            0x18, 0x1a => self.state = .ground,
            0x1b => {
                self.state = .escape;
                self.intermediate = 0;
            },
            else => {},
        }
    }

    fn startControlSequence(self: *Grid) void {
        self.state = .csi;
        self.parameter_count = 0;
        self.current = 0;
        self.has_digits = false;
        self.next_is_sub = false;
        self.private = 0;
        self.intermediate = 0;
        self.ignored = false;
    }

    fn escape(self: *Grid, byte: u8) void {
        if (byte < 0x20) return self.control(byte);
        self.state = .ground;
        switch (byte) {
            '[' => self.startControlSequence(),
            ']' => {
                self.state = .osc;
                self.osc_length = 0;
                self.copying = false;
                self.string_escape = false;
            },
            'P', 'X', '^', '_' => {
                self.state = .string;
                self.string_escape = false;
            },
            0x20...0x2f => {
                self.state = .escape_intermediate;
                self.intermediate = byte;
            },
            '7' => self.saveCursor(),
            '8' => self.restoreCursor(self.saved),
            'D' => self.index(),
            'E' => {
                self.cursor.x = 0;
                self.index();
            },
            'M' => self.reverseIndex(),
            'H' => self.tab_stops[self.cursor.x] = true,
            'c' => self.reset(self.columns, self.rows),
            else => {},
        }
    }

    fn escapeIntermediate(self: *Grid, byte: u8) void {
        if (byte < 0x20) return self.control(byte);
        if (byte < 0x30) return;
        self.state = .ground;
        switch (self.intermediate) {
            '(' => self.cursor.g0_line_drawing = byte == '0',
            ')' => self.cursor.g1_line_drawing = byte == '0',
            '#' => if (byte == '8') self.alignmentTest(),
            else => {},
        }
    }

    fn controlSequence(self: *Grid, byte: u8) void {
        switch (byte) {
            0x00...0x1f => self.control(byte),
            '0'...'9' => {
                if (self.intermediate != 0) self.ignored = true;
                self.current = @min(self.current * 10 + (byte - '0'), 99_999);
                self.has_digits = true;
            },
            ';', ':' => {
                self.pushParameter();
                self.next_is_sub = byte == ':';
            },
            '<'...'?' => {
                if (self.parameter_count == 0 and !self.has_digits and self.private == 0) self.private = byte else self.ignored = true;
            },
            0x20...0x2f => self.intermediate = byte,
            0x40...0x7e => {
                if (self.has_digits or self.parameter_count > 0) self.pushParameter();
                self.state = .ground;
                if (!self.ignored) self.dispatchControlSequence(byte);
            },
            else => {},
        }
    }

    fn operatingSystemCommand(self: *Grid, byte: u8) void {
        if (self.string_escape) {
            self.string_escape = false;
            self.finishOperatingSystemCommand();
            self.state = .escape;
            return self.escape(byte);
        }
        switch (byte) {
            0x07 => {
                self.finishOperatingSystemCommand();
                self.state = .ground;
            },
            0x1b => self.string_escape = true,
            0x18, 0x1a => self.state = .ground,
            else => if (self.copying) self.decodeCopy(byte) else if (self.osc_length < self.osc.len) {
                self.osc[self.osc_length] = byte;
                self.osc_length += 1;
                if (byte == ';') self.startCopy();
            },
        }
    }

    /// DCS, SOS, PM and APC strings, which are skipped to their end.
    fn skippedString(self: *Grid, byte: u8) void {
        if (self.string_escape) {
            self.string_escape = false;
            self.state = .escape;
            return self.escape(byte);
        }
        switch (byte) {
            0x1b => self.string_escape = true,
            0x18, 0x1a => self.state = .ground,
            else => {},
        }
    }

    fn ground(self: *Grid, byte: u8) void {
        if (self.utf8_needed > 0) {
            if (byte & 0xc0 == 0x80) {
                self.utf8[self.utf8_length] = byte;
                self.utf8_length += 1;
                if (self.utf8_length == self.utf8_needed) {
                    self.utf8_needed = 0;
                    self.print(std.unicode.utf8Decode(self.utf8[0..self.utf8_length]) catch 0xfffd);
                }
                return;
            }
            // The sequence broke off: the byte is read again on its own.
            self.utf8_needed = 0;
            self.print(0xfffd);
        }
        switch (byte) {
            0x00...0x1f => self.control(byte),
            0x20...0x7e => self.print(byte),
            0x7f => {},
            else => {
                const length = std.unicode.utf8ByteSequenceLength(byte) catch return self.print(0xfffd);
                self.utf8[0] = byte;
                self.utf8_length = 1;
                self.utf8_needed = length;
            },
        }
    }

    pub fn feed(self: *Grid, bytes: []const u8) void {
        for (bytes) |byte| switch (self.state) {
            .ground => self.ground(byte),
            .escape => self.escape(byte),
            .escape_intermediate => self.escapeIntermediate(byte),
            .csi => self.controlSequence(byte),
            .osc => self.operatingSystemCommand(byte),
            .string => self.skippedString(byte),
        };
    }
};

// Too large for the stack.
var test_grid: Grid = .{};

fn fresh(columns: usize, rows: usize) *Grid {
    test_grid.init(columns, rows);
    return &test_grid;
}

fn expectRows(grid: *const Grid, expected: []const []const u8) !void {
    var buffer: [max_columns * 4]u8 = undefined;
    for (0..grid.rows) |row| {
        const want = if (row < expected.len) expected[row] else "";
        try std.testing.expectEqualStrings(want, grid.rowText(row, &buffer));
    }
}

fn expectCursor(grid: *const Grid, x: usize, y: usize) !void {
    try std.testing.expectEqual(x, grid.cursor.x);
    try std.testing.expectEqual(y, grid.cursor.y);
}

test "text, carriage return and line feed" {
    const grid = fresh(40, 4);
    grid.feed("one\r\ntwo\r\nthree");
    try expectRows(grid, &.{ "one", "two", "three" });
    try expectCursor(grid, 5, 2);
}

test "long lines wrap at 40 columns, and a full line doesn't leave an empty one" {
    const grid = fresh(40, 4);
    const a: [45]u8 = @splat('a');
    const b: [40]u8 = @splat('b');
    grid.feed(&a);
    try expectRows(grid, &.{ a[0..40], "aaaaa" });
    grid.feed("\r\n");
    grid.feed(&b);
    grid.feed("\r\nc");
    try expectRows(grid, &.{ a[0..40], "aaaaa", &b, "c" });
}

test "text scrolls up into the scrollback" {
    const grid = fresh(10, 3);
    grid.feed("1\r\n2\r\n3\r\n4\r\n5");
    try expectRows(grid, &.{ "3", "4", "5" });
    try std.testing.expectEqual(2, grid.history_count);
    try std.testing.expectEqual('1', grid.viewLine(0, 2)[0].character);
    try std.testing.expectEqual('3', grid.viewLine(2, 2)[0].character);
    try std.testing.expectEqual('3', grid.viewLine(0, 0)[0].character);
    grid.feed("\x1b[3J");
    try std.testing.expectEqual(0, grid.history_count);
}

test "backspace, tab and bell" {
    const grid = fresh(40, 2);
    grid.feed("abc\x08\x08X\tY\x07");
    try expectRows(grid, &.{"aXc     Y"});
    try std.testing.expectEqual(1, grid.bells);
    grid.feed("\x1b[3g\r\tW");
    try std.testing.expectEqual(39, grid.cursor.x);
    grid.feed("\r\x1b[5C\x1bH\r\t");
    try std.testing.expectEqual(5, grid.cursor.x);
}

test "cursor movement" {
    const grid = fresh(20, 6);
    grid.feed("\x1b[3;5H");
    try expectCursor(grid, 4, 2);
    grid.feed("\x1b[2A\x1b[3C");
    try expectCursor(grid, 7, 0);
    grid.feed("\x1b[9B\x1b[99D");
    try expectCursor(grid, 0, 5);
    grid.feed("\x1b[10G\x1b[2d");
    try expectCursor(grid, 9, 1);
    grid.feed("\x1b[2E");
    try expectCursor(grid, 0, 3);
    grid.feed("\x1b[5;5f\x1b[F");
    try expectCursor(grid, 0, 3);
    grid.feed("\x1b[H\x1b[;7H");
    try expectCursor(grid, 6, 0);
    grid.feed("\x1b[99;99H");
    try expectCursor(grid, 19, 5);
}

test "erasing in the line and the display" {
    const grid = fresh(10, 3);
    grid.feed("aaaaaaaaaa\r\nbbbbbbbbbb\r\ncccccccccc");
    grid.feed("\x1b[2;5H\x1b[K");
    try expectRows(grid, &.{ "aaaaaaaaaa", "bbbb", "cccccccccc" });
    grid.feed("\x1b[1;3H\x1b[1K");
    try expectRows(grid, &.{ "   aaaaaaa", "bbbb", "cccccccccc" });
    grid.feed("\x1b[3;2H\x1b[3X");
    try expectRows(grid, &.{ "   aaaaaaa", "bbbb", "c   cccccc" });
    grid.feed("\x1b[2;2H\x1b[J");
    try expectRows(grid, &.{ "   aaaaaaa", "b" });
    grid.feed("\x1b[1;5H\x1b[1J");
    try expectRows(grid, &.{ "     aaaaa", "b" });
    grid.feed("\x1b[2J");
    try expectRows(grid, &.{});
}

test "inserting and deleting characters" {
    const grid = fresh(10, 2);
    grid.feed("abcdef\x1b[1;3H\x1b[2@");
    try expectRows(grid, &.{"ab  cdef"});
    grid.feed("\x1b[3P");
    try expectRows(grid, &.{"abdef"});
    grid.feed("\x1b[4hXY\x1b[4l");
    try expectRows(grid, &.{"abXYdef"});
    grid.feed("\x1b[1;1H\x1b[99P");
    try expectRows(grid, &.{});
}

test "inserting and deleting lines inside the scroll region" {
    const grid = fresh(10, 5);
    grid.feed("1\r\n2\r\n3\r\n4\r\n5");
    grid.feed("\x1b[2;4r\x1b[2;1H\x1b[L");
    try expectRows(grid, &.{ "1", "", "2", "3", "5" });
    grid.feed("\x1b[M\x1b[M");
    try expectRows(grid, &.{ "1", "3", "", "", "5" });
    grid.feed("\x1b[5;1H\x1b[L");
    try expectRows(grid, &.{ "1", "3", "", "", "5" });
}

test "the scroll region keeps the lines outside it" {
    const grid = fresh(10, 5);
    grid.feed("top\x1b[2;4r\x1b[4;1Ha\nb\nc");
    try expectRows(grid, &.{ "top", "a", " b", "  c", "" });
    try std.testing.expectEqual(0, grid.history_count);
    grid.feed("\x1b[2S");
    try expectRows(grid, &.{ "top", "  c", "", "", "" });
    grid.feed("\x1b[T");
    try expectRows(grid, &.{ "top", "", "  c", "", "" });
    grid.feed("\x1b[r");
    try std.testing.expectEqual(4, grid.scroll_bottom);
    try expectCursor(grid, 0, 0);
}

test "origin mode counts rows from the scroll region" {
    const grid = fresh(10, 5);
    grid.feed("\x1b[2;4r\x1b[?6h\x1b[1;1Hx\x1b[9;1Hy\x1b[6n");
    try expectRows(grid, &.{ "", "x", "", "y" });
    try std.testing.expectEqualStrings("\x1b[3;2R", grid.takeResponse());
    grid.feed("\x1b[?6l");
    try expectCursor(grid, 0, 0);
}

test "reverse index scrolls down at the top" {
    const grid = fresh(10, 3);
    grid.feed("1\r\n2\r\n3\x1b[H\x1bM");
    try expectRows(grid, &.{ "", "1", "2" });
    grid.feed("\x1bD\x1bD");
    try expectCursor(grid, 0, 2);
    grid.feed("\x1bEz");
    try expectRows(grid, &.{ "1", "2", "z" });
}

test "colours and attributes" {
    const grid = fresh(20, 2);
    grid.feed("\x1b[1;31ma\x1b[2;44mb\x1b[0;7;4mc\x1b[22;24;27;93;102md\x1b[39;49me\x1b[mf");
    const line = grid.lines()[0];
    try std.testing.expectEqual(Style{ .foreground = 1, .bold = true }, line[0].style);
    try std.testing.expectEqual(Style{ .foreground = 1, .background = 4, .bold = true, .dim = true }, line[1].style);
    try std.testing.expectEqual(Style{ .reverse = true, .underline = true }, line[2].style);
    try std.testing.expectEqual(Style{ .foreground = 11, .background = 10 }, line[3].style);
    try std.testing.expectEqual(Style{}, line[4].style);
    try std.testing.expectEqual(Style{}, line[5].style);
}

test "256 colours and true colours become the nearest of the 16" {
    const grid = fresh(20, 2);
    grid.feed("\x1b[38;5;196ma\x1b[38;5;21mb\x1b[48;5;250mc\x1b[38;2;255;128;0md\x1b[38:2::0:200:0me\x1b[38:5:4;1mf\x1b[38;5;3mg");
    const line = grid.lines()[0];
    try std.testing.expectEqual(9, line[0].style.foreground);
    try std.testing.expectEqual(12, line[1].style.foreground);
    try std.testing.expectEqual(7, line[2].style.background);
    try std.testing.expectEqual(11, line[3].style.foreground);
    try std.testing.expectEqual(2, line[4].style.foreground);
    try std.testing.expectEqual(4, line[5].style.foreground);
    try std.testing.expect(line[5].style.bold);
    try std.testing.expectEqual(3, line[6].style.foreground);
    grid.feed("\x1b[4m\x1b[4:0mh\x1b[38;5mi");
    try std.testing.expect(!grid.lines()[0][7].style.underline);
}

test "erasing uses the background colour" {
    const grid = fresh(10, 2);
    grid.feed("\x1b[44m\x1b[2J\x1b[0m");
    try std.testing.expectEqual(4, grid.lines()[1][9].style.background);
}

test "the alternate screen keeps the main screen and its cursor" {
    const grid = fresh(10, 3);
    grid.feed("shell $ ");
    grid.feed("\x1b[?1049h\x1b[Heditor");
    try std.testing.expect(grid.using_alternate);
    try expectRows(grid, &.{"editor"});
    grid.feed("\x1b[?1049l");
    try expectRows(grid, &.{"shell $"});
    try expectCursor(grid, 8, 0);
    grid.feed("\x1b[?47hX\x1b[?47l");
    try expectRows(grid, &.{"shell $"});
}

test "the alternate screen adds nothing to the scrollback" {
    const grid = fresh(10, 2);
    grid.feed("\x1b[?1049h1\r\n2\r\n3\r\n4\x1b[?1049l");
    try std.testing.expectEqual(0, grid.history_count);
}

test "save and restore the cursor" {
    const grid = fresh(10, 3);
    grid.feed("\x1b[2;3H\x1b[31m\x1b7\x1b[H\x1b[0mA\x1b8B");
    try expectRows(grid, &.{ "A", "  B" });
    try std.testing.expectEqual(1, grid.lines()[1][2].style.foreground);
    grid.feed("\x1b[3;1H\x1b[s\x1b[H\x1b[uC");
    try expectRows(grid, &.{ "A", "  B", "C" });
}

test "a cursor put back in origin mode stays inside the scroll region of now" {
    // Saved in the first row with the whole screen as the region, or in the last one. The region is rows 3 to 7 when it comes back.
    for ([_][2][]const u8{ .{ "\x1b7", "\x1b8" }, .{ "\x1b[?1048h", "\x1b[?1048l" }, .{ "\x1b[?1049h", "\x1b[?1049l" } }) |way| {
        for ([_][2][]const u8{ .{ "\x1b[1;5H", "\x1b[1;5R" }, .{ "\x1b[8;5H", "\x1b[5;5R" } }) |place| {
            errdefer std.debug.print("{s}, {s}\n", .{ way[0][1..], place[0][1..] });
            const grid = fresh(40, 8);
            for ([_][]const u8{ "\x1b[?6h", place[0], way[0], "\x1b[3;7r", way[1], "\x1b[6n" }) |piece| grid.feed(piece);
            try std.testing.expectEqualStrings(place[1], grid.takeResponse());
        }
    }
}

test "the cursor position and the device are reported" {
    const grid = fresh(40, 8);
    grid.feed("\x1b[4;7H\x1b[6n\x1b[5n\x1b[c\x1b[>c");
    try std.testing.expectEqualStrings("\x1b[4;7R\x1b[0n\x1b[?1;2c\x1b[>0;0;0c", grid.takeResponse());
    try std.testing.expectEqualStrings("", grid.takeResponse());
}

test "mouse reports: any of 1000, 1002 and 1003 turns them on, 1006 picks SGR, and a reset ends them" {
    const grid = fresh(5, 2);
    try std.testing.expect(!grid.reportsMouse());
    grid.feed("\x1b[?1000;1006h");
    try std.testing.expect(grid.reportsMouse() and grid.mouse_sgr);
    grid.feed("\x1b[?1002h\x1b[?1000l");
    try std.testing.expect(grid.reportsMouse());
    grid.feed("\x1b[?1002l\x1b[?1006l");
    try std.testing.expect(!grid.reportsMouse() and !grid.mouse_sgr);
    grid.feed("\x1b[?1003h\x1bc");
    try std.testing.expect(!grid.reportsMouse());
}

test "modes: application cursor keys, autowrap and cursor visibility" {
    const grid = fresh(5, 2);
    grid.feed("\x1b[?1h\x1b[?25l");
    try std.testing.expect(grid.application_cursor and !grid.cursor_visible);
    grid.feed("\x1b[?1l\x1b[?25h");
    try std.testing.expect(!grid.application_cursor and grid.cursor_visible);
    grid.feed("\x1b[?7labcdefg");
    try expectRows(grid, &.{"abcdg"});
    grid.feed("\x1b[?7h\rabcdefg");
    try expectRows(grid, &.{ "abcde", "fg" });
}

test "a private sequence is not mistaken for its plain one" {
    const grid = fresh(10, 2);
    grid.feed("\x1b[>4;1m\x1b[?2004hx\x1b[=5u\x1b[ q");
    try std.testing.expectEqual(Style{}, grid.lines()[0][0].style);
    try expectRows(grid, &.{"x"});
}

test "operating system commands set the title and are never printed" {
    const grid = fresh(40, 2);
    grid.feed("\x1b]0;qubix@cp0:~/term\x07\x1b]7;file://host/home\x1b\\\x1b]2;long title");
    grid.feed("\x1b\\ok\x1bPq#0;2;0;0;0\x1b\\\x1b_hidden\x1b\\!");
    try std.testing.expectEqualStrings("long title", grid.titleText());
    try expectRows(grid, &.{"ok!"});
}

test "OSC 52 gives a text to copy, never the clipboard's, and nothing that isn't base64" {
    const grid = fresh(40, 8);
    try std.testing.expectEqual(null, grid.takeCopy());
    // In parts, with ESC \ or BEL at the end, for any selection or none.
    grid.feed("\x1b]52;c;aGVsbG8");
    try std.testing.expectEqual(null, grid.takeCopy());
    grid.feed("gd29ybGQ=\x07");
    try std.testing.expectEqualStrings("hello world", grid.takeCopy().?.text);
    try std.testing.expectEqual(null, grid.takeCopy());
    grid.feed("\x1b]52;;5L2g5aW9\x1b\\");
    try std.testing.expectEqualStrings("\u{4f60}\u{597d}", grid.takeCopy().?.text);
    for ([_][]const u8{ "\x1b]52;c;?\x07", "\x1b]52;c;\x07", "\x1b]52;c;aGV*sbG8=\x07", "\x1b]52;c;aGVsbG8=\x18" }) |refused| {
        grid.feed(refused);
        try std.testing.expectEqual(null, grid.takeCopy());
        try std.testing.expectEqualStrings("", grid.takeResponse());
    }
    // The title is still the title, and nothing of a copy is printed.
    grid.feed("\x1b]2;52;c;x\x07");
    try std.testing.expectEqualStrings("52;c;x", grid.titleText());
    try expectRows(grid, &.{""});
}

test "a text of the clipboard's size is copied whole, and a longer one is refused" {
    const grid = fresh(40, 8);
    // Three bytes to four characters: 256 KiB is one byte more than a multiple of three.
    grid.feed("\x1b]52;c;");
    for (0..kit.clipboard.max_bytes / 3) |_| grid.feed("YWJj");
    grid.feed("ZA==\x07");
    const text = grid.takeCopy().?.text;
    try std.testing.expectEqual(kit.clipboard.max_bytes, text.len);
    try std.testing.expectEqualStrings("abcabcd", text[text.len - 7 ..]);
    grid.feed("\x1b]52;c;");
    for (0..kit.clipboard.max_bytes / 3 + 1) |_| grid.feed("YWJj");
    grid.feed("\x07");
    try std.testing.expectEqual(Copy.too_long, grid.takeCopy().?);
}

test "UTF-8, also split between reads, and invalid bytes" {
    const grid = fresh(12, 2);
    grid.feed("caf\xc3");
    grid.feed("\xa9 \xff\xe4\xb8\xadx\xe2\x82");
    grid.feed("A");
    var buffer: [64]u8 = undefined;
    try std.testing.expectEqualStrings("café \u{fffd}\u{4e2d}x\u{fffd}A", grid.rowText(0, &buffer));
    try std.testing.expectEqual(0, grid.lines()[0][7].character);
    try std.testing.expectEqual(11, grid.cursor.x);
}

test "a wide character that doesn't fit starts the next line" {
    const grid = fresh(4, 2);
    grid.feed("abc\xe4\xb8\xad");
    var buffer: [64]u8 = undefined;
    try std.testing.expectEqualStrings("abc", grid.rowText(0, &buffer));
    try std.testing.expectEqualStrings("\u{4e2d}", grid.rowText(1, &buffer));
    grid.feed("\r\x1b[2;2Hx");
    try std.testing.expectEqualStrings(" x", grid.rowText(1, &buffer));
}

test "a wide character that loses a half goes whole" {
    const grid = fresh(6, 2);
    var buffer: [64]u8 = undefined;
    const pair = "\r\u{4e2d}\u{6587}ab";
    // Each cuts through 中 or 文: erase to the left and right, erase, delete and insert.
    const cuts = [_][2][]const u8{
        .{ "\x1b[1;4H\x1b[K", "\u{4e2d}" },
        .{ "\x1b[1;1H\x1b[1K", "  \u{6587}ab" },
        .{ "\x1b[1;2H\x1b[2X", "    ab" },
        .{ "\x1b[1;2H\x1b[P", " \u{6587}ab" },
        .{ "\x1b[1;4H\x1b[@", "\u{4e2d}   a" },
        .{ "\x1b[1;1H\x1b[3@", "   \u{4e2d}" },
    };
    for (cuts) |cut| {
        grid.feed(pair);
        grid.feed(cut[0]);
        try std.testing.expectEqualStrings(cut[1], grid.rowText(0, &buffer));
        for (grid.lines()[0][0..6], 0..) |cell, x| if (cell.character == 0) try std.testing.expectEqual(2, characterWidth(grid.lines()[0][x - 1].character));
    }
    // Narrower by one, the last character doesn't fit.
    grid.feed("\x1b[2J\x1b[1;5H\u{4e2d}");
    grid.resize(5, 2);
    try std.testing.expectEqualStrings("", grid.rowText(0, &buffer));
}

test "emoji take two cells as wcwidth counts them, and C1 controls none" {
    for ([_]u21{ 0x2705, 0x26A1, 0x1F680, 0x1F600, 0x1FA80, 0x4E2D }) |character| try std.testing.expectEqual(2, characterWidth(character));
    for ([_]u21{ 0x26A0, 0x2714, 0x1F321, 0x2019, 0x2500 }) |character| try std.testing.expectEqual(1, characterWidth(character));
    const grid = fresh(10, 2);
    grid.feed("\xc2\x9ba\u{1f680}b");
    try expectCursor(grid, 4, 0);
}

test "a title too long to keep ends at a whole character" {
    const grid = fresh(10, 2);
    grid.feed("\x1b]2;x");
    for (0..100) |_| grid.feed("\u{4e2d}");
    grid.feed("\x07");
    try std.testing.expect(std.unicode.utf8ValidateSlice(grid.titleText()));
    try std.testing.expectEqual(256, grid.title_length);
    grid.feed("\x1b]2;xy");
    for (0..100) |_| grid.feed("\u{4e2d}");
    grid.feed("\x07");
    try std.testing.expect(std.unicode.utf8ValidateSlice(grid.titleText()));
}

test "DEC line drawing, as ncurses draws boxes" {
    const grid = fresh(10, 2);
    grid.feed("\x1b(0lqk\x1b(Bq\x1b)0\x0ex\x0fx");
    var buffer: [64]u8 = undefined;
    try std.testing.expectEqualStrings("\u{250c}\u{2500}\u{2510}q\u{2502}x", grid.rowText(0, &buffer));
}

test "repeat, alignment test and reset" {
    const grid = fresh(6, 2);
    grid.feed("ab\x1b[3b");
    try expectRows(grid, &.{"abbbb"});
    grid.feed("\x1b#8");
    try expectRows(grid, &.{ "EEEEEE", "EEEEEE" });
    grid.feed("\x1b[31m\x1b[?25l\x1bc");
    try expectRows(grid, &.{});
    try std.testing.expect(grid.cursor_visible);
    try std.testing.expectEqual(Style{}, grid.cursor.pen);
}

test "a soft reset leaves the text" {
    const grid = fresh(6, 3);
    grid.feed("hi\x1b[2;3r\x1b[?7l\x1b[!p");
    try expectRows(grid, &.{"hi"});
    try std.testing.expect(grid.autowrap);
    try std.testing.expectEqual(2, grid.scroll_bottom);
}

test "resizing keeps the cursor on the grid" {
    const grid = fresh(80, 8);
    grid.feed("\x1b[1;70Hwide\x1b[8;75Hx");
    grid.resize(40, 4);
    try std.testing.expectEqual(3, grid.cursor.y);
    try std.testing.expectEqual(39, grid.cursor.x);
    try std.testing.expectEqual(4, grid.history_count);
    grid.resize(80, 8);
    try std.testing.expectEqual(' ', grid.lines()[3][74].character);
    try std.testing.expectEqual(' ', grid.lines()[7][0].character);
}

test "random bytes and sequences keep the cursor on the grid" {
    var prng: std.Random.DefaultPrng = .init(0x7e5a);
    const random = prng.random();
    const pieces = [_][]const u8{
        "\x1b[",    "\x1b]",        "\x1b",        "\x1b[?",     ";",      ":",     "\x07",  "\x1b\\",
        "\r\n",     "\x1b[?1049h",  "\x1b[?1049l", "\x1b(0",     "\x1b(B", "\x1b7", "\x1b8", "\x1bM",
        "\x1b[r",   "\xe4\xb8\xad", "\x1b[38;2;",  "\x1b[48:5:", "99999",  "0",     "1",     "\x1b[2;5r",
        "\x1b[?6h", "\x1b#8",       "\x1b[4h",     "\x1bP",
    };
    const alphabet = "AH@PLMJKXSTrmdbhlsu0123456789;?[\x1b";
    const grid = fresh(40, 8);
    var buffer: [64]u8 = undefined;
    for (0..60_000) |step| {
        if (random.uintLessThan(u8, 3) == 0) {
            grid.feed(pieces[random.uintLessThan(usize, pieces.len)]);
        } else {
            const length = random.uintLessThan(usize, buffer.len);
            for (buffer[0..length]) |*byte| {
                byte.* = if (random.boolean()) random.int(u8) else alphabet[random.uintLessThan(usize, alphabet.len)];
            }
            grid.feed(buffer[0..length]);
        }
        if (step % 5000 == 4999) grid.resize(random.intRangeAtMost(usize, 2, max_columns), random.intRangeAtMost(usize, 2, max_rows));
        try std.testing.expect(grid.cursor.x < grid.columns);
        try std.testing.expect(grid.cursor.y < grid.rows);
        try std.testing.expect(!grid.cursor.origin or (grid.cursor.y >= grid.scroll_top and grid.cursor.y <= grid.scroll_bottom));
        try std.testing.expect(grid.scroll_top < grid.scroll_bottom and grid.scroll_bottom < grid.rows);
        try std.testing.expect(grid.history_count <= scrollback_lines);
        _ = grid.takeResponse();
    }
}
