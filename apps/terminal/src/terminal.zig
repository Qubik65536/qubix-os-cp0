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
/// From the top of the content to the top of the first row's cells.
const grid_top = 2;
/// The font draws 3 pixels above the capitals, where a cell's background starts.
const above_capitals = 3;
const pan_step = 5;
/// The pan bar, this far below the last row.
const bar_gap = 5;
const bar_height = 3;
/// Output and keys keep the fast poll this long. Then the app polls less often, to save power.
const busy_ms = 2000;
const busy_poll_ms = 30;
const idle_poll_ms = 200;
/// The kernel holds only a few KiB of output, so a program that writes more waits for each
/// read. After the first output, a tick waits this long for more, at most this many times, so
/// that long output is fast and a slow trickle of it never holds up the keys.
const more_output_ms = 1;
const most_waits = 64;
const bell_ms = 150;
/// How long a command's output may keep coming after it has ended, for a program it left
/// running in the background that keeps the terminal open.
const drain_ms = 500;
/// How long a command may run on after closing its terminal before it gets SIGHUP.
const hang_up_ms = 2000;
/// The most bytes a chosen word may have: the input method checks it before committing.
const commit_room = 128;

/// Screens for the documentation, shown without a shell. `finished` is a command that has
/// ended, as Python runs a script, `fish` the Fish profile after a failed command, with
/// a suggestion, and `pinyin` a Chinese word being spelled after Chinese output.
pub const Example = enum { shell, wide, finished, fish, pinyin, scrolled };

/// The example of the tour, by the name that Terminal is opened with for it.
const tour_example = "terminal-columns";

/// A sentence for each error of the clipboard. It has to fit the message after "Can't paste: ".
fn describeError(err: anyerror) []const u8 {
    return switch (err) {
        error.AccessDenied, error.PermissionDenied => "Access is denied.",
        error.NoSpaceLeft, error.DiskQuota => "The disk is full.",
        error.ReadOnlyFileSystem => "The disk is read-only.",
        error.InvalidUtf8 => "The text isn't UTF-8.",
        error.TooLong => "The text is too long.",
        error.NoFolder => "No home folder is set.",
        error.NotAFile => "It isn't a file.",
        error.ReadFailed => "Reading failed.",
        else => @errorName(err),
    };
}

/// The line that replaces the cursor when a command has ended.
fn endText(exit: ptys.Exit, buffer: *[48]u8) []const u8 {
    return switch (exit) {
        .code => |code| std.fmt.bufPrint(buffer, "[Exited {d}] Press a key.", .{code}),
        .signal => |signal| std.fmt.bufPrint(buffer, "[Signal {d}] Press a key.", .{signal}),
        .unknown => "[Ended] Press a key.",
    } catch unreachable;
}

/// What the font can draw for a character that takes one cell: ASCII as it is, box drawing
/// as - | and +, and ? for the rest. Wide characters, such as Chinese, draw as they are.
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

/// A character as the font draws it: UTF-8 for a wide one, else the glyph of glyphFor. The
/// Chinese font also has wide forms of quotes, dashes and dots, which programs count as one
/// cell, so those draw as ASCII.
fn glyphBytes(character: u21, buffer: *[4]u8) []const u8 {
    if (kit.cellsOf(character) == 2 and grids.characterWidth(character) == 2) {
        const length = std.unicode.utf8Encode(character, buffer) catch return "?";
        return buffer[0..length];
    }
    buffer[0] = glyphFor(character);
    return buffer[0..1];
}

/// The path in a title of the form "user@host: path" or "user@host:path", as shells set it,
/// so that the title bar spends its room on the folder. Other titles stay whole.
fn shellTitlePath(title: []const u8) []const u8 {
    const colon = std.mem.findScalar(u8, title, ':') orelse return title;
    const owner = title[0..colon];
    const at = std.mem.findScalar(u8, owner, '@') orelse return title;
    if (at == 0 or at + 1 == owner.len or std.mem.findScalar(u8, owner, ' ') != null) return title;
    const path = std.mem.trimStart(u8, title[colon + 1 ..], " ");
    return if (path.len == 0) title else path;
}

/// Text that the font can draw, from UTF-8 such as a title that a program set, in at most
/// `room` cells. A longer one is cut and ends in ~.
fn drawable(text: []const u8, room: usize, buffer: []u8) []const u8 {
    var length: usize = 0;
    var cells: usize = 0;
    var view = std.unicode.Utf8View.init(text) catch return "Terminal";
    var characters = view.iterator();
    while (characters.nextCodepoint()) |character| {
        var bytes: [4]u8 = undefined;
        const glyph = glyphBytes(character, &bytes);
        const width = kit.cells(glyph);
        if (cells + width > room or length + glyph.len > buffer.len) {
            // The last cell says that the rest is cut.
            while (length > 0 and cells + 1 > room) {
                const start = kit.utf8.previous(buffer[0..length], length);
                cells -= kit.cells(buffer[start..length]);
                length = start;
            }
            if (length < buffer.len) {
                buffer[length] = '~';
                length += 1;
            }
            break;
        }
        @memcpy(buffer[length..][0..glyph.len], glyph);
        length += glyph.len;
        cells += width;
    }
    return buffer[0..length];
}

/// The 16 colours of a terminal take the colours of theme roles, so that every program
/// matches the theme. Similar colours share a role, as text and as a background.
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
        1, 3, 5, 9, 11, 13 => theme.highlight,
        2, 6, 10, 14 => theme.icon,
        4, 12 => theme.main,
        8 => theme.wallpaper,
        else => theme.name,
    };
}

/// The default text on a coloured background: the role that reads best on it.
fn textOnBackground(theme: *const kit.Theme, ink: grids.Ink) kit.Color {
    return switch (ink) {
        4, 12 => theme.text_on_main,
        8 => theme.name,
        else => theme.background,
    };
}

const CellColors = struct { foreground: kit.Color, background: ?kit.Color };

fn cellColors(theme: *const kit.Theme, style: grids.Style) CellColors {
    const ink = style.foreground;
    var foreground = foregroundRole(theme, ink);
    const is_plain = ink == grids.default_ink or ink == 7 or ink == 15;
    if (style.dim and is_plain) foreground = theme.text;
    const background = backgroundRole(theme, style.background);
    // The default text stays readable on a coloured background.
    if (background) |fill| {
        // So does one of another colour that shares the background's role, such as yellow on red.
        const is_hidden = ink != style.background and std.meta.eql(foreground, fill);
        if (ink == grids.default_ink or is_hidden) foreground = textOnBackground(theme, style.background);
    }
    if (style.reverse) return .{ .foreground = background orelse theme.background, .background = foreground };
    return .{ .foreground = foreground, .background = background };
}

/// How wide a cell's background is drawn. Where two different colours meet, the last pixel
/// stays the screen's own, so that coloured blocks side by side, as in a prompt, read as
/// separate blocks without a cell between them.
fn backgroundWidth(here: kit.Color, next: ?kit.Color) i32 {
    const other = next orelse return kit.mono.advance;
    return if (std.meta.eql(here, other)) kit.mono.advance else kit.mono.advance - 1;
}

/// Fn+Ctrl+Space, which sends the program the Ctrl+Space that switches the input language.
fn isReservedSpace(event: kit.KeyEvent) bool {
    return event.down and event.function and event.ctrl and event.is(.space);
}

/// Ctrl+V, which pastes. With Fn it is the program's, as every other Ctrl+letter is.
fn isPaste(event: kit.KeyEvent) bool {
    return event.key == .character and event.key.character == 'v' and event.ctrl and !event.alt and !event.function;
}

/// The clipboard that all apps share.
const Clipboard = struct { io: std.Io, environment: *const std.process.Environ.Map };

// Too large for the stack.
var read_buffer: [4096]u8 = undefined;
var paste_buffer: [kit.clipboard.max_bytes]u8 = undefined;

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
    /// What goes to the program: a paste goes in parts, as the program reads it.
    outbox: ptys.Outbox = .{},
    /// For Ctrl+V, and for programs that copy with OSC 52. Without it, as in a picture, the
    /// clipboard is empty.
    clipboard: ?Clipboard = null,
    /// What a paste or a copy has to say, until the next key.
    message_buffer: [64]u8 = undefined,
    message_length: usize = 0,
    /// F6 has gone to 80 columns and back, for the example of the tour.
    width_was_compared: bool = false,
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
    /// English, or Chinese spelled in Pinyin: Ctrl+Space switches, and a chosen word goes to
    /// the program as UTF-8.
    input: kit.InputMethod = .{},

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
        self.outbox.start = 0;
        self.outbox.end = 0;
        self.clipboard = null;
        self.message_length = 0;
        self.width_was_compared = false;
        self.problem = null;
        self.wide = false;
        self.pan = 0;
        self.back = 0;
        self.esc_held_ms = null;
        self.quiet_ms = 0;
        self.seen_bells = 0;
        self.ringing_ms = 0;
        self.input = .{};
    }

    /// Pastes from the clipboard that all apps share, and lets programs copy to it. Call it after
    /// setUp.
    pub fn shareClipboard(self: *Terminal, io: std.Io, environment: *const std.process.Environ.Map) void {
        self.clipboard = .{ .io = io, .environment = environment };
    }

    fn say(self: *Terminal, comptime format: []const u8, arguments: anytype) void {
        var writer: std.Io.Writer = .fixed(&self.message_buffer);
        writer.print(format, arguments) catch {};
        self.message_length = writer.end;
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

    /// Gives the program bytes, after those that it hasn't taken yet.
    fn post(self: *Terminal, pty: *const ptys.Pty, bytes: []const u8) void {
        self.outbox.add(bytes);
        _ = self.outbox.flush(pty);
    }

    /// Sends bytes to the program, as typed: the view returns to the newest lines.
    fn send(self: *Terminal, bytes: []const u8) void {
        if (bytes.len == 0) return;
        if (self.pty) |*pty| self.post(pty, bytes);
        self.back = 0;
        self.quiet_ms = 0;
    }

    /// Ctrl+V: the text of the clipboard goes to the program, between marks when it asked for
    /// them. What the program doesn't read at once waits in the outbox.
    fn paste(self: *Terminal) void {
        const shared = self.clipboard orelse return self.say("The clipboard is empty.", .{});
        const read = kit.clipboard.read(shared.io, shared.environment, &paste_buffer) catch |err|
            return self.say("Can't paste: {s}", .{describeError(err)});
        const bracketed = self.grid.bracketed_paste;
        const text = keys.cleanPaste(paste_buffer[0..read.len], bracketed);
        if (text.len == 0) return self.say("The clipboard is empty.", .{});
        if (!self.outbox.hasRoom(text.len + keys.paste_start.len + keys.paste_end.len))
            return self.say("The last paste isn't done yet.", .{});
        if (bracketed) self.send(keys.paste_start);
        self.send(text);
        if (bracketed) self.send(keys.paste_end);
    }

    /// Ctrl+C stops a paste too: what the program hasn't taken yet is dropped. A program that was
    /// promised an end of the paste still gets it.
    fn dropPaste(self: *Terminal) void {
        if (self.outbox.isEmpty()) return;
        self.outbox.start = 0;
        self.outbox.end = 0;
        if (self.grid.bracketed_paste) self.send(keys.paste_end);
    }

    /// Puts what the program copied with OSC 52 on the clipboard.
    fn keepCopy(self: *Terminal, copy: grids.Copy) void {
        const shared = self.clipboard orelse return;
        const result: anyerror!void = switch (copy) {
            .text => |text| kit.clipboard.write(shared.io, shared.environment, text),
            .too_long => error.TooLong,
        };
        result catch |err| self.say("Can't copy: {s}", .{describeError(err)});
    }

    /// The device has no mouse, so Alt+PgUp and Alt+PgDn stand for its wheel while the program
    /// asks for mouse reports, such as less or vi with the mouse on. The wheel turns at the
    /// cursor's cell.
    fn turnWheel(self: *Terminal, up: bool) void {
        var buffer: [keys.max_length]u8 = undefined;
        const column = @min(self.grid.cursor.x, self.grid.columns - 1);
        self.send(keys.wheel(up, column, self.grid.cursor.y, self.grid.mouse_sgr, &buffer));
    }

    /// PgUp and PgDn (Fn+L and Fn+M on the device) look back through the scrollback, a page less
    /// one row, so that a line stays to read on from. On the alternate screen they are the
    /// program's, which has no scrollback. With Alt they turn the mouse wheel for a program that
    /// asks for it, and else look back a whole page. Returns whether Terminal took the key.
    fn pageKey(self: *Terminal, event: kit.KeyEvent) bool {
        const up = event.is(.pgup);
        if (event.ctrl or !(up or event.is(.pgdn))) return false;
        if (event.alt and self.ended == null and self.grid.reportsMouse()) {
            self.turnWheel(up);
            return true;
        }
        if (!event.alt and self.grid.using_alternate) return false;
        const page: isize = @intCast(if (event.alt) self.grid.rows else self.grid.rows - 1);
        self.scrollBack(if (up) page else -page);
        return true;
    }

    /// The input method has the keys first: Ctrl+Space, and every key while a word is spelled.
    /// Returns whether it took the key.
    fn typeText(self: *Terminal, event: kit.KeyEvent) bool {
        if (isReservedSpace(event)) {
            self.send(&.{0});
            return true;
        }
        switch (self.input.handleKey(event, commit_room)) {
            .ignored => return false,
            .used => return true,
            .commit => |text| {
                self.send(text);
                return true;
            },
        }
    }

    /// Whether Terminal was opened for its example of the tour, and its task is done.
    fn exampleIsDone(self: *const Terminal) bool {
        const example = kit.example.name() orelse return false;
        return std.mem.eql(u8, example, tour_example) and self.width_was_compared;
    }

    pub fn handleKey(self: *Terminal, event: kit.KeyEvent) kit.Action {
        if (event.down) self.message_length = 0;
        if (self.problem == null and self.ended == null and self.typeText(event)) {
            // A word being spelled shows at the cursor, on the newest lines.
            if (self.input.isComposing()) self.back = 0;
            return .none;
        }
        if (event.is(.esc) and !event.down) {
            // Qubix OS ends an app when Esc is held. Started on its own, Terminal does that itself.
            const held = self.esc_held_ms;
            self.esc_held_ms = null;
            if (held) |ms| if (ms >= kit.hold_ms) return .quit;
            return .none;
        }
        if (!event.down) return .none;
        if (self.problem != null) return if (event.is(.esc)) .quit else .none;
        if (self.pageKey(event)) return .none;
        // With a modifier, such as Fn+Esc, it is another key, which never goes Home.
        const plain_esc = kit.holdKey(event) == .esc;
        // Held, Esc still does one thing.
        if (event.repeat and (plain_esc or self.ended != null)) return .none;
        if (self.lookingBack() > 0 and (plain_esc or self.ended != null)) {
            self.back = 0;
            return .none;
        }
        if (self.ended != null) return .quit;
        if (plain_esc) self.esc_held_ms = 0;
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
                if (!self.wide) self.width_was_compared = true;
                if (self.exampleIsDone()) kit.example.done();
                return .none;
            },
            else => {},
        };
        if (isPaste(event)) {
            // Held, it pastes once.
            if (!event.repeat) self.paste();
            return .none;
        }
        var buffer: [keys.max_length]u8 = undefined;
        const bytes = keys.encode(event, self.grid.application_cursor, &buffer);
        if (std.mem.eql(u8, bytes, "\x03")) self.dropPaste();
        self.send(bytes);
        return .none;
    }

    /// Out of the front, an unfinished word is dropped, so its letters can't go anywhere else.
    pub fn focused(self: *Terminal, on: bool) void {
        if (!on) self.input.cancel();
    }

    pub fn tickInterval(self: *const Terminal) ?u32 {
        if (self.pty == null and self.esc_held_ms == null) return null;
        if (self.quiet_ms < busy_ms or self.ringing_ms > 0) return busy_poll_ms;
        return idle_poll_ms;
    }

    /// Feeds the shell's output to the grid and answers its questions, such as for the
    /// cursor position. Between the reads the program gets more of a paste. Returns whether the
    /// output has closed.
    fn readOutput(self: *Terminal, pty: *const ptys.Pty) bool {
        var ended = false;
        var waits: usize = 0;
        var any = false;
        const scrolled = self.grid.scrolled;
        // A limit, so that a flood of output can't keep the app from drawing.
        for (0..2 * most_waits) |_| {
            if (!self.outbox.isEmpty() and self.outbox.flush(pty)) {
                self.quiet_ms = 0;
                any = true;
            }
            switch (pty.read(&read_buffer)) {
                .data => |length| {
                    self.grid.feed(read_buffer[0..length]);
                    if (self.grid.takeCopy()) |copy| self.keepCopy(copy);
                    self.quiet_ms = 0;
                    any = true;
                },
                .empty => {
                    if (!any or waits == most_waits or !pty.wait(more_output_ms, !self.outbox.isEmpty())) break;
                    waits += 1;
                },
                .closed => {
                    ended = true;
                    break;
                },
            }
        }
        // Looking back, the view stays on its lines while new ones arrive below.
        if (self.back > 0) self.back = @min(self.back + (self.grid.scrolled -% scrolled), self.grid.history_count);
        const response = self.grid.takeResponse();
        if (response.len > 0) self.post(pty, response);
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
        // As Terminal's rc file for bash draws the prompt: the blocks, then $ and the command.
        const blocks = "\x1b[44m qubix@cp0 \x1b[100m ~/term ";
        const prompt = blocks ++ "\x1b[m\r\n\x1b[33m$\x1b[m ";
        self.grid.feed("\x1b]0;qubix@cp0:~/term\x07");
        switch (example) {
            .shell => self.grid.feed(prompt ++ "stty size\r\n8 40\r\n" ++
                prompt ++ "cat notes\r\ncat: notes: No such file or directory\r\n" ++
                blocks ++ "\x1b[41m 1 \x1b[m\r\n\x1b[33m$\x1b[m printf 'one\\ntwo\\n' | wc -l"),
            .wide => {
                self.setWide(true);
                self.pan = 25;
                self.grid.feed(prompt ++ "cat mix.txt\r\n" ++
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
            // As qubix.fish draws it: the same blocks, a failed status, the suggestion in
            // bright black, and the cursor before the suggestion.
            .fish => {
                self.fish = true;
                const fish_blocks = "\x1b[44m qubix@cp0 \x1b[100m ~/demo ";
                self.grid.feed("\x1b]0;~/demo\x07");
                self.grid.feed(fish_blocks ++ "\x1b[m\r\n\x1b[33m$\x1b[m cat missing\r\n" ++
                    "cat: missing: No such file or directory\r\n" ++
                    fish_blocks ++ "\x1b[41m 1 \x1b[m\r\n\x1b[33m$\x1b[m git log\x1b[90m --oneline --max-count=3\x1b[m\x1b[24D");
            },
            // Chinese output takes two cells a character, and the next word is spelled at the
            // cursor with its candidates.
            .pinyin => {
                self.grid.feed(prompt ++ "echo \u{4f60}\u{597d} > hi.txt\r\n" ++
                    prompt ++ "cat hi.txt\r\n\u{4f60}\u{597d}\r\n" ++
                    prompt ++ "echo \u{4f60}\u{597d}");
                self.input.language = .chinese;
                for ("shijie") |letter| _ = self.input.handleKey(.{ .key = .{ .character = letter }, .down = true }, commit_room);
            },
            // Looking back a page through output that is longer than the screen.
            .scrolled => {
                self.grid.feed(prompt ++ "ls projects\r\n");
                for ([_][]const u8{ "backup.sh", "convert.py", "levels.csv", "mix.txt", "notes.md", "photos", "readme.md", "songs", "tide.ml", "track.gpx", "voice.wav", "weather.py" }) |name| {
                    self.grid.feed(name);
                    self.grid.feed("\r\n");
                }
                self.grid.feed(prompt);
                self.scrollBack(@intCast(self.grid.rows - 1));
            },
        }
    }

    /// How many lines of the scrollback show above the screen.
    fn lookingBack(self: *const Terminal) usize {
        return if (self.grid.using_alternate) 0 else @min(self.back, self.grid.history_count);
    }

    /// While looking back, how many lines of how many, as in "Back 7/120". Else the command, or
    /// the title that the program set, or "Terminal", in `room` cells.
    /// A shell's "user@host: path" shows as the path alone.
    fn titleText(self: *const Terminal, room: usize, buffer: []u8) []const u8 {
        const back = self.lookingBack();
        if (back > 0) return std.fmt.bufPrint(buffer, "Back {d}/{d}", .{ back, self.grid.history_count }) catch unreachable;
        if (self.title_command) |command| return drawable(command, room, buffer);
        if (self.grid.title_length > 0) return drawable(shellTitlePath(self.grid.titleText()), room, buffer);
        return "Terminal";
    }

    /// The columns in view, such as "26-65" of 80, or "40" that wrap.
    fn columnsText(self: *const Terminal, buffer: *[16]u8) []const u8 {
        if (self.wide) return std.fmt.bufPrint(buffer, "{d}-{d}", .{ self.pan + 1, self.pan + visible_columns }) catch unreachable;
        return std.fmt.bufPrint(buffer, "{d}", .{narrow_columns}) catch unreachable;
    }

    /// The title bar: the program's title, then the columns in view and the input language, as
    /// in "~/term 26-65 EN". The kit cuts a long title and keeps the columns and the language
    /// whole; a path keeps its end, so the folder shows.
    fn setTitle(self: *const Terminal, ui: *kit.Ui) void {
        var columns_buffer: [16]u8 = undefined;
        const suffix = ui.print(" {s} {s}", .{ self.columnsText(&columns_buffer), self.input.language.label() });
        var title_buffer: [256]u8 = undefined;
        const title = self.titleText(title_buffer.len, &title_buffer);
        const is_path = title.len > 0 and (title[0] == '~' or title[0] == '/');
        ui.titleWith(ui.keepBytes(title), .{ .keep = if (is_path) .end else .start, .suffix = suffix });
    }

    fn hints(self: *const Terminal) []const kit.widgets.Hint {
        const scroll: kit.widgets.Hint = .{ .key = "Fn+L", .action = "Scroll" };
        if (self.input.hints()) |spelling| return spelling;
        if (self.lookingBack() > 0) return &.{
            .{ .key = "Fn+L/M", .action = "Scroll" },
            .{ .key = "Esc", .action = "Newest" },
        };
        // Page Up is Terminal's only on the main screen, once a line has left it.
        const scrolls = !self.grid.using_alternate and self.grid.history_count > 0;
        if (self.ended != null) {
            const all = &[_]kit.widgets.Hint{ .{ .key = "Any Key", .action = "Close" }, scroll };
            return if (scrolls) all else all[0..1];
        }
        if (self.wide) {
            const all = &[_]kit.widgets.Hint{ .{ .key = "F6", .action = "Wrap" }, .{ .key = "F4/F5", .action = "Pan" }, scroll };
            return if (scrolls) all else all[0..2];
        }
        // A full-screen program gives Up, Right and Tab a meaning of its own.
        if (self.grid.using_alternate) return &.{.{ .key = "F6", .action = "Wide" }};
        if (self.fish) {
            const all = &[_]kit.widgets.Hint{ .{ .key = "Fn+C", .action = "Accept" }, .{ .key = "Tab", .action = "List" }, scroll };
            return if (scrolls) all else all[0..2];
        }
        const all = &[_]kit.widgets.Hint{ .{ .key = "F6", .action = "Wide" }, .{ .key = "Fn+F", .action = "Recall" }, scroll };
        return if (scrolls) all else all[0..2];
    }

    /// The keys that work besides those of the hint bar, for the help.
    fn otherKeys(self: *const Terminal, ui: *kit.Ui) void {
        // A word being spelled, and the end of a command, have only their own keys.
        if (self.input.isComposing() or self.ended != null) return;
        const Hint = kit.widgets.Hint;
        const main_screen = !self.grid.using_alternate;
        const wheel = self.grid.reportsMouse();
        const all = [_]struct { Hint, bool }{
            .{ .{ .key = "Ctrl+V", .action = "Paste" }, true },
            .{ .{ .key = "F6", .action = if (self.wide) "Wrap" else "Wide" }, true },
            .{ .{ .key = "F4/F5", .action = "Pan" }, self.wide },
            .{ .{ .key = "Fn+F", .action = "Recall" }, main_screen },
            .{ .{ .key = "Ctrl+Spc", .action = "Input Language" }, true },
            .{ .{ .key = "Fn+Alt+L/M", .action = if (wheel) "Mouse Wheel" else "Scroll by a Screen" }, wheel or (main_screen and self.grid.history_count > 0) },
            .{ .{ .key = "Ctrl+F4-F6", .action = "Send F4 to F6" }, true },
            .{ .{ .key = "Fn+Ctrl+V", .action = "Send Ctrl+V" }, true },
            .{ .{ .key = "Fn+Ctrl+Spc", .action = "Send Ctrl+Space" }, true },
        };
        for (all) |each| {
            const key, const works = each;
            const is_hint = for (self.hints()) |hint| {
                if (std.mem.eql(u8, hint.key, key.key)) break true;
            } else false;
            if (works and !is_hint) ui.help(&.{key});
        }
    }

    /// Where a cell's text goes: its left edge, and the top of its capitals.
    fn cellPlace(rect: kit.Rect, column: usize, row: usize) [2]i32 {
        return .{
            rect.x + @as(i32, @intCast(column)) * kit.mono.advance,
            rect.y + grid_top + above_capitals + @as(i32, @intCast(row)) * row_height,
        };
    }

    fn drawGrid(self: *const Terminal, canvas: *kit.Canvas, theme: *const kit.Theme, rect: kit.Rect) void {
        const grid = &self.grid;
        const back = self.lookingBack();
        const shown = @min(visible_columns, grid.columns - self.pan);
        // Backgrounds first, so that none covers a descender of the row above.
        for (0..grid.rows) |row| {
            const cells = grid.viewLine(row, back)[self.pan..][0..shown];
            for (cells, 0..) |cell, column| {
                const background = cellColors(theme, cell.style).background orelse continue;
                const next = if (column + 1 < shown) cellColors(theme, cells[column + 1].style).background else null;
                const x, const y = cellPlace(rect, column, row);
                canvas.fill(.{ .x = x, .y = y - above_capitals, .w = backgroundWidth(background, next), .h = row_height }, background);
            }
        }
        for (0..grid.rows) |row| {
            const line = grid.viewLine(row, back);
            for (line[self.pan..][0..shown], 0..) |cell, column| {
                const x, const y = cellPlace(rect, column, row);
                const colors = cellColors(theme, cell.style);
                if (cell.style.underline) canvas.fill(.{ .x = x, .y = y + kit.mono.cap_height + 2, .w = kit.mono.advance, .h = 1 }, colors.foreground);
                // 0 is the right half of a wide character, which its left half draws.
                if (cell.character == 0 or cell.character == ' ') continue;
                var bytes: [4]u8 = undefined;
                const glyph = glyphBytes(cell.character, &bytes);
                kit.mono.draw(canvas, x, y, glyph, colors.foreground);
                if (cell.style.bold) kit.mono.draw(canvas, x + 1, y, glyph, colors.foreground);
            }
        }
    }

    /// The column of the cursor on the screen, kept in view while a word is spelled.
    fn cursorColumn(self: *const Terminal) ?usize {
        const cursor = self.grid.cursor;
        if (cursor.x >= self.pan and cursor.x < self.pan + visible_columns) return cursor.x - self.pan;
        return null;
    }

    /// The letters of the word being spelled, and the column they start in: near the right edge
    /// further left, and only their end when all are longer than the screen, so that the last
    /// one and the cursor always show.
    fn spellingPlace(self: *const Terminal) struct { usize, []const u8 } {
        const shown = self.input.spellingEnd(visible_columns - 1);
        const at = self.cursorColumn() orelse @as(usize, if (self.grid.cursor.x < self.pan) 0 else visible_columns - 1);
        return .{ @min(at, visible_columns - 1 - shown.len), shown };
    }

    /// The cursor, or the word being spelled at it, underlined, with its candidates.
    fn drawCursor(self: *const Terminal, canvas: *kit.Canvas, theme: *const kit.Theme, rect: kit.Rect) void {
        const grid = &self.grid;
        if (self.lookingBack() > 0) return;
        if (self.input.isComposing()) {
            const column, const spelling = self.spellingPlace();
            const x, const y = cellPlace(rect, column, grid.cursor.y);
            const width = kit.mono.measure(spelling);
            // The letters cover what is under them; the program sees none of them yet.
            canvas.fill(.{ .x = x, .y = y - above_capitals, .w = width + 2, .h = row_height }, theme.background);
            kit.mono.draw(canvas, x, y, spelling, theme.highlight);
            canvas.fill(.{ .x = x, .y = y + kit.mono.cap_height + 2, .w = width, .h = 1 }, theme.highlight);
            canvas.fill(.{ .x = x + width, .y = y - 2, .w = 2, .h = kit.mono.cap_height + 4 }, theme.highlight);
            self.input.drawCandidates(canvas, theme, x, y - above_capitals, y - above_capitals + row_height);
            return;
        }
        if (!grid.cursor_visible) return;
        const column = self.cursorColumn() orelse return;
        const x, const y = cellPlace(rect, column, grid.cursor.y);
        canvas.fill(.{ .x = x, .y = y - 2, .w = 2, .h = kit.mono.cap_height + 4 }, theme.highlight);
    }

    /// The screen of the program: the grid, the pan bar at 80 columns, the cursor, and a line
    /// under the title bar while the bell rings.
    fn drawScreen(self: *const Terminal, canvas: *kit.Canvas, rect: kit.Rect, theme: *const kit.Theme) void {
        // A terminal's own background, without the dots of the wallpaper behind the text.
        canvas.fill(rect, theme.background);
        self.drawGrid(canvas, theme, rect);
        if (self.wide) {
            // A thin bar under the text: the visible part of the 80 columns.
            const y = rect.y + grid_top + rows * row_height + bar_gap;
            canvas.fill(.{ .x = rect.x, .y = y, .w = rect.w, .h = bar_height }, theme.tile);
            const scale = @divExact(kit.width, wide_columns);
            canvas.fill(.{ .x = rect.x + @as(i32, @intCast(self.pan)) * scale, .y = y, .w = visible_columns * scale, .h = bar_height }, theme.highlight);
        }
        if (self.ringing_ms > 0) canvas.fill(.{ .x = rect.x, .y = rect.y, .w = rect.w, .h = 1 }, theme.highlight);
        self.drawCursor(canvas, theme, rect);
    }

    pub fn view(self: *const Terminal, ui: *kit.Ui) void {
        if (self.problem) |problem| {
            ui.title("Terminal");
            ui.hint("Esc", "Back");
            return ui.add(ui.emptyState(problem, .{}));
        }
        self.setTitle(ui);
        ui.hints(self.hints());
        self.otherKeys(ui);
        if (self.message_length > 0) ui.notification(self.message_buffer[0..self.message_length]);
        // The grid takes the whole width: 40 columns of the system font fill it exactly.
        const root = ui.root();
        root.style.padding = .{};
        root.style.gap = 0;
        ui.add(ui.paint(self, drawScreen).grow());
    }

    /// The whole frame, for the snapshots, which draw Terminal outside the runtime.
    pub fn render(self: *const Terminal, canvas: *kit.Canvas, context: kit.Context) void {
        kit.ui.draw(self, canvas, context);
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

test "a full-screen program gets no hints for the prompt's keys" {
    const terminal = &test_terminal;
    terminal.setUp(null);
    try std.testing.expectEqualStrings("Recall", terminal.hints()[1].action);
    terminal.grid.feed("\x1b[?1049h");
    try std.testing.expectEqual(1, terminal.hints().len);
    terminal.fish = true;
    try std.testing.expectEqual(1, terminal.hints().len);
    terminal.grid.feed("\x1b[?1049l");
    try std.testing.expectEqualStrings("List", terminal.hints()[1].action);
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
    // Fn+Esc is only ever the program's.
    terminal.setUp(null);
    _ = terminal.handleKey(.{ .key = .{ .named = .esc }, .down = true, .function = true });
    _ = terminal.tick(kit.hold_ms);
    try std.testing.expectEqual(kit.Action.none, terminal.handleKey(.{ .key = .{ .named = .esc }, .down = false }));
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

/// Presses Page Up or Page Down, which are Fn+L and Fn+M on the device.
fn turnPage(terminal: *Terminal, key: kit.NamedKey) void {
    _ = press(terminal, key, false);
}

fn feedNumbers(terminal: *Terminal, count: usize) void {
    var buffer: [16]u8 = undefined;
    for (1..count + 1) |number| terminal.grid.feed(std.fmt.bufPrint(&buffer, "line{d}\r\n", .{number}) catch unreachable);
}

fn expectTopLine(terminal: *const Terminal, expected: []const u8) !void {
    var text: [256]u8 = undefined;
    try std.testing.expectEqualStrings(expected, terminal.grid.lineText(terminal.grid.viewLine(0, terminal.lookingBack()), &text));
}

test "PgUp and PgDn look back a page less one row, and Esc or a key returns" {
    const terminal = &test_terminal;
    terminal.setUp(null);
    // Nothing has left the screen yet, so nothing scrolls and no hint says so.
    turnPage(terminal, .pgup);
    try std.testing.expectEqual(0, terminal.lookingBack());
    try std.testing.expectEqual(2, terminal.hints().len);
    feedNumbers(terminal, 30);
    try std.testing.expectEqualStrings("Fn+L", terminal.hints()[2].key);
    // 30 lines and the empty one with the cursor: the screen starts at line 24.
    try expectTopLine(terminal, "line24");
    turnPage(terminal, .pgup);
    try expectTopLine(terminal, "line17");
    var title: [64]u8 = undefined;
    try std.testing.expectEqualStrings("Back 7/23", terminal.titleText(title.len, &title));
    try std.testing.expectEqualStrings("Fn+L/M", terminal.hints()[0].key);
    try std.testing.expectEqualStrings("Newest", terminal.hints()[1].action);
    turnPage(terminal, .pgup);
    turnPage(terminal, .pgdn);
    try expectTopLine(terminal, "line17");
    for (0..5) |_| turnPage(terminal, .pgup);
    try expectTopLine(terminal, "line1");
    // Esc returns and does only that: it is no held Esc, and a repeat of it is nothing.
    _ = press(terminal, .esc, false);
    try std.testing.expectEqual(0, terminal.back);
    try std.testing.expectEqual(null, terminal.esc_held_ms);
    _ = terminal.handleKey(.{ .key = .{ .named = .esc }, .down = true, .repeat = true });
    try std.testing.expectEqual(null, terminal.esc_held_ms);
    // So does a letter, and the first letter of a word being spelled.
    turnPage(terminal, .pgup);
    _ = terminal.handleKey(.{ .key = .{ .character = 'a' }, .down = true });
    try std.testing.expectEqual(0, terminal.back);
    turnPage(terminal, .pgup);
    terminal.input.language = .chinese;
    _ = terminal.handleKey(.{ .key = .{ .character = 'n' }, .down = true });
    try std.testing.expect(terminal.input.isComposing());
    try std.testing.expectEqual(0, terminal.back);
}

test "lines go into the scrollback at 40 and 80 columns, after F6 and after clear" {
    const terminal = &test_terminal;
    terminal.setUp(null);
    feedNumbers(terminal, 20);
    turnPage(terminal, .pgup);
    // The view stays on its lines when the width changes.
    try expectTopLine(terminal, "line7");
    _ = press(terminal, .f6, false);
    try expectTopLine(terminal, "line7");
    _ = press(terminal, .esc, false);
    const narrow = terminal.grid.history_count;
    try std.testing.expectEqual(13, narrow);
    feedNumbers(terminal, 20);
    try std.testing.expectEqual(narrow + 20, terminal.grid.history_count);
    turnPage(terminal, .pgup);
    try expectTopLine(terminal, "line7");
    _ = press(terminal, .f6, false);
    feedNumbers(terminal, 20);
    try std.testing.expectEqual(narrow + 40, terminal.grid.history_count);
    // "clear" also empties the scrollback, as in xterm. What comes after it scrolls again.
    terminal.back = 0;
    terminal.grid.feed("\x1b[H\x1b[2J\x1b[3J");
    try std.testing.expectEqual(0, terminal.grid.history_count);
    feedNumbers(terminal, 20);
    turnPage(terminal, .pgup);
    try expectTopLine(terminal, "line7");
    // Ctrl+L clears the screen alone, and keeps the scrollback.
    terminal.grid.feed("\x1b[H\x1b[2J");
    try std.testing.expectEqual(13, terminal.grid.history_count);
}

test "how far back fits the title at 80 columns" {
    const terminal = &test_terminal;
    const theme = kit.BuiltInTheme.default.load();
    var ui: kit.Ui = .begin(&test_canvas, .{ .theme = &theme, .status = .{} });
    var shown: [4 * kit.ui.title_room]u8 = undefined;
    terminal.setUp(null);
    _ = press(terminal, .f6, false);
    feedNumbers(terminal, 600);
    for (0..80) |_| turnPage(terminal, .pgup);
    terminal.pan = 25;
    try std.testing.expectEqualStrings("Back 500/500 26-65 EN", shownTitle(terminal, &ui, &shown));
}

test "the hint bar holds the scroll key beside every prompt's hints" {
    const terminal = &test_terminal;
    const theme = kit.BuiltInTheme.default.load();
    for ([_]bool{ false, true }) |fish| for ([_]bool{ false, true }) |wide| {
        terminal.setUp(null);
        terminal.fish = fish;
        if (wide) _ = press(terminal, .f6, false);
        feedNumbers(terminal, 30);
        var ui: kit.Ui = .begin(&test_canvas, .{ .theme = &theme, .status = .{} });
        ui.hints(terminal.hints());
        try std.testing.expectEqual(3, ui.fittingHints().len);
    };
}

test "a finished command's output scrolls, and then a key closes it" {
    const terminal = &test_terminal;
    terminal.setUp(null);
    terminal.title_command = "seq 30";
    feedNumbers(terminal, 30);
    terminal.showEnd(.{ .code = 0 });
    try std.testing.expectEqualStrings("Scroll", terminal.hints()[1].action);
    try std.testing.expectEqual(kit.Action.none, press(terminal, .pgup, false));
    try std.testing.expectEqual(7, terminal.lookingBack());
    try std.testing.expectEqual(kit.Action.none, press(terminal, .enter, false));
    try std.testing.expectEqual(0, terminal.lookingBack());
    try std.testing.expectEqual(kit.Action.quit, press(terminal, .enter, false));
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

/// The contrast of two colours, from 1 to 21, as WCAG measures it.
fn contrast(a: kit.Color, b: kit.Color) f32 {
    const Luminance = struct {
        fn channel(value: u8) f32 {
            const c = @as(f32, @floatFromInt(value)) / 255;
            return if (c <= 0.03928) c / 12.92 else std.math.pow(f32, (c + 0.055) / 1.055, 2.4);
        }
        fn of(color: kit.Color) f32 {
            return 0.2126 * channel(color.r) + 0.7152 * channel(color.g) + 0.0722 * channel(color.b);
        }
    };
    const x = Luminance.of(a);
    const y = Luminance.of(b);
    return (@max(x, y) + 0.05) / (@min(x, y) + 0.05);
}

test "background colours follow the text colours' roles, and default text stays readable on them" {
    for ([_]kit.BuiltInTheme{ .default, .orange }) |name| {
        const theme = name.load();
        const roles = [_]struct { inks: []const grids.Ink, background: kit.Color, text: kit.Color }{
            .{ .inks = &.{ 1, 3, 5, 9, 11, 13 }, .background = theme.highlight, .text = theme.background },
            .{ .inks = &.{ 2, 6, 10, 14 }, .background = theme.icon, .text = theme.background },
            .{ .inks = &.{ 4, 12 }, .background = theme.main, .text = theme.text_on_main },
            .{ .inks = &.{8}, .background = theme.wallpaper, .text = theme.name },
            .{ .inks = &.{ 7, 15 }, .background = theme.name, .text = theme.background },
        };
        for (roles) |role| for (role.inks) |ink| {
            const colors = cellColors(&theme, .{ .background = ink });
            try std.testing.expectEqual(role.background, colors.background.?);
            try std.testing.expectEqual(role.text, colors.foreground);
            // As readable as body text should be.
            try std.testing.expect(contrast(colors.foreground, role.background) >= 4.5);
            // A colour chosen for the text keeps its role.
            try std.testing.expectEqual(foregroundRole(&theme, ink), cellColors(&theme, .{ .foreground = ink, .background = ink }).foreground);
        };
        // Two different colours never look the same, such as yellow on red, or reversed.
        for (0..16) |text| for (1..16) |behind| {
            if (text == behind) continue;
            for ([_]bool{ false, true }) |reverse| {
                const colors = cellColors(&theme, .{ .foreground = @intCast(text), .background = @intCast(behind), .reverse = reverse });
                if (colors.background) |background| try std.testing.expect(!std.meta.eql(colors.foreground, background));
            }
        };
        // Black and the default background stay the screen's own.
        try std.testing.expectEqual(null, cellColors(&theme, .{ .background = 0 }).background);
        try std.testing.expectEqual(null, cellColors(&theme, .{}).background);
    }
}

test "a pixel seam parts two different background colours, and only those" {
    const theme = kit.BuiltInTheme.default.load();
    const advance = kit.mono.advance;
    try std.testing.expectEqual(advance - 1, backgroundWidth(theme.main, theme.wallpaper));
    try std.testing.expectEqual(advance, backgroundWidth(theme.main, theme.main));
    try std.testing.expectEqual(advance, backgroundWidth(theme.main, null));

    // Blocks as a prompt draws them: " ab " on blue, " cd " on bright black, then plain text.
    const terminal = &test_terminal;
    terminal.setUp(null);
    terminal.grid.feed("\x1b[44m ab \x1b[100m cd \x1b[m ef");
    const line = terminal.grid.viewLine(0, 0);
    try std.testing.expectEqual(@as(grids.Ink, 4), line[3].style.background);
    try std.testing.expectEqual(@as(grids.Ink, 8), line[4].style.background);
    test_canvas.setScale(1);
    terminal.drawScreen(&test_canvas, .{ .x = 0, .y = 0, .w = kit.width, .h = 140 }, &theme);
    const y = grid_top + row_height / 2;
    const pixels = test_canvas.pixels[y * kit.width ..];
    // The seam is the last pixel of the blue block. The grey one ends whole before plain text.
    try std.testing.expectEqual(theme.main, pixels[4 * advance - 2]);
    try std.testing.expectEqual(theme.background, pixels[4 * advance - 1]);
    try std.testing.expectEqual(theme.wallpaper, pixels[4 * advance]);
    try std.testing.expectEqual(theme.wallpaper, pixels[8 * advance - 1]);
    try std.testing.expectEqual(theme.background, pixels[8 * advance]);
}

test "characters the font lacks show as ?" {
    try std.testing.expectEqual('a', glyphFor('a'));
    try std.testing.expectEqual('-', glyphFor(0x2500));
    try std.testing.expectEqual('+', glyphFor(0x250C));
    try std.testing.expectEqual('?', glyphFor(0x4E2D));
    var buffer: [16]u8 = undefined;
    try std.testing.expectEqualStrings("caf?", drawable("caf\xc3\xa9", 16, &buffer));
}

test "wide characters keep their glyphs, and a long title is cut to its cells" {
    var bytes: [4]u8 = undefined;
    try std.testing.expectEqualStrings("\u{4f60}", glyphBytes(0x4f60, &bytes));
    try std.testing.expectEqualStrings("-", glyphBytes(0x2500, &bytes));
    // Quotes, a dash and dots take one cell in a program's text, though the font has wide ones.
    for ([_]u21{ 0x2018, 0x2019, 0x201C, 0x201D, 0x2014, 0x2026 }, "''\"\"-.") |character, expected| {
        try std.testing.expectEqualStrings(&.{expected}, glyphBytes(character, &bytes));
    }
    var buffer: [64]u8 = undefined;
    try std.testing.expectEqualStrings("abcdef", drawable("abcdef", 6, &buffer));
    try std.testing.expectEqualStrings("abc~", drawable("abcdef", 4, &buffer));
    // A wide character that would cross the edge goes, so the cut never splits one.
    try std.testing.expectEqualStrings("\u{4f60}\u{597d}~", drawable("\u{4f60}\u{597d}\u{4e16}\u{754c}", 6, &buffer));
    try std.testing.expectEqualStrings("\u{4f60}~", drawable("\u{4f60}\u{597d}\u{4e16}\u{754c}", 4, &buffer));
}

test "the examples render, and show what the sketches show" {
    const terminal = &test_terminal;
    const theme = kit.BuiltInTheme.orange.load();
    const context: kit.Context = .{ .theme = &theme, .status = .{} };
    var text: [256]u8 = undefined;
    terminal.showExample(.shell);
    terminal.render(&test_canvas, context);
    try std.testing.expectEqualStrings(" qubix@cp0  ~/term", terminal.grid.rowText(0, &text));
    try std.testing.expectEqualStrings("$ stty size", terminal.grid.rowText(1, &text));
    try std.testing.expectEqualStrings("8 40", terminal.grid.rowText(2, &text));
    try std.testing.expectEqualStrings(" qubix@cp0  ~/term  1", terminal.grid.rowText(6, &text));
    try std.testing.expectEqualStrings("$ printf 'one\\ntwo\\n' | wc -l", terminal.grid.rowText(7, &text));
    var title: [64]u8 = undefined;
    try std.testing.expectEqualStrings("~/term", terminal.titleText(64, &title));
    terminal.showExample(.wide);
    terminal.render(&test_canvas, context);
    try std.testing.expectEqual(25, terminal.pan);
    try std.testing.expectEqualStrings("Part", terminal.grid.rowText(1, &text)[25..29]);
    terminal.showExample(.fish);
    terminal.render(&test_canvas, context);
    try std.testing.expectEqualStrings("$ git log --oneline --max-count=3", terminal.grid.rowText(4, &text));
    // "$ " leaves 38 of 40 columns, as the design says; the cursor is after "git log".
    try std.testing.expectEqual(9, terminal.grid.cursor.x);
    try std.testing.expectEqualStrings("~/demo", terminal.titleText(64, &title));
}

test "the title shows the columns in view and the input language" {
    const terminal = &test_terminal;
    terminal.showExample(.wide);
    var columns: [16]u8 = undefined;
    try std.testing.expectEqualStrings("26-65", terminal.columnsText(&columns));
    terminal.showExample(.pinyin);
    try std.testing.expectEqualStrings("40", terminal.columnsText(&columns));
    try std.testing.expectEqualStrings("CN", terminal.input.language.label());
    // While a word is spelled, the hints are the input method's.
    try std.testing.expectEqualStrings("Pick", terminal.hints()[0].action);
    // Chinese output takes two cells a character.
    const line = terminal.grid.viewLine(4, 0);
    try std.testing.expectEqual(0x4f60, line[0].character);
    try std.testing.expectEqual(0, line[1].character);
    try std.testing.expectEqual(0x597d, line[2].character);
    const theme = kit.BuiltInTheme.default.load();
    terminal.render(&test_canvas, .{ .theme = &theme, .status = .{} });
}

/// The title as the title bar shows it.
fn shownTitle(terminal: *const Terminal, ui: *kit.Ui, buffer: *[4 * kit.ui.title_room]u8) []const u8 {
    terminal.setTitle(ui);
    return kit.widgets.fittedTitle(ui.title_text.?, ui.title_fit, buffer);
}

test "a long title is cut by the kit: a program's keeps its start, a path its end" {
    const terminal = &test_terminal;
    const theme = kit.BuiltInTheme.default.load();
    var ui: kit.Ui = .begin(&test_canvas, .{ .theme = &theme, .status = .{} });
    var shown: [4 * kit.ui.title_room]u8 = undefined;
    const titles = [_][2][]const u8{
        .{ "vim ~/projects/qubix/apps/terminal", "vim ~/projects/~ 40 EN" },
        .{ "qubix@cp0:~/projects/qubix/apps/terminal", "...apps/terminal 40 EN" },
        .{ "qubix@cp0: ~/a/b/c", "~/a/b/c 40 EN" },
        .{ "/usr/share/doc/bash/examples", "...bash/examples 40 EN" },
    };
    for (titles) |pair| {
        terminal.setUp(null);
        terminal.grid.feed("\x1b]0;");
        terminal.grid.feed(pair[0]);
        terminal.grid.feed("\x07");
        try std.testing.expectEqualStrings(pair[1], shownTitle(terminal, &ui, &shown));
    }
    // A very deep folder keeps its end too, also in Chinese.
    terminal.setUp(null);
    terminal.grid.feed("\x1b]0;qubix@cp0:~");
    for (0..20) |_| terminal.grid.feed("/\u{9879}\u{76ee}");
    terminal.grid.feed("/end\x07");
    try std.testing.expectEqualStrings("...\u{9879}\u{76ee}/\u{9879}\u{76ee}/end 40 EN", shownTitle(terminal, &ui, &shown));
    // At 80 columns the suffix is longer, and stays whole all the same.
    terminal.showExample(.wide);
    terminal.grid.feed("\x1b]0;qubix@cp0:~/projects/qubix/apps/terminal\x07");
    try std.testing.expectEqualStrings("...s/terminal 26-65 EN", shownTitle(terminal, &ui, &shown));
}

test "a shell's user@host: path title shows the path alone; other titles stay whole" {
    const terminal = &test_terminal;
    var title: [64]u8 = undefined;
    const titles = [_][2][]const u8{
        .{ "qubix@cp0: ~/projects", "~/projects" },
        .{ "qubix@cp0:~/projects/qubix/apps/terminal", "~/projects/qubix/apps/terminal" },
        .{ "htop", "htop" },
        .{ "notes: monday", "notes: monday" },
        .{ "mail to a@b: hello", "mail to a@b: hello" },
        .{ "qubix@cp0:", "qubix@cp0:" },
    };
    for (titles) |pair| {
        terminal.setUp(null);
        terminal.grid.feed("\x1b]0;");
        terminal.grid.feed(pair[0]);
        terminal.grid.feed("\x07");
        try std.testing.expectEqualStrings(pair[1], terminal.titleText(title.len, &title));
    }
}

test "Esc drops a word being spelled first, and the next Esc is the program's" {
    const terminal = &test_terminal;
    terminal.setUp(null);
    _ = terminal.handleKey(.{ .key = .{ .named = .space }, .down = true, .ctrl = true });
    _ = terminal.handleKey(.{ .key = .{ .named = .space }, .down = false, .ctrl = true });
    try std.testing.expectEqual(kit.InputLanguage.chinese, terminal.input.language);
    for ("ni") |letter| _ = terminal.handleKey(.{ .key = .{ .character = letter }, .down = true });
    try std.testing.expect(terminal.input.isComposing());
    _ = press(terminal, .esc, false);
    try std.testing.expect(!terminal.input.isComposing());
    try std.testing.expectEqual(null, terminal.esc_held_ms);
    _ = terminal.handleKey(.{ .key = .{ .named = .esc }, .down = false });
    _ = press(terminal, .esc, false);
    try std.testing.expectEqual(0, terminal.esc_held_ms.?);
    // Leaving the front drops a word too.
    for ("hao") |letter| _ = terminal.handleKey(.{ .key = .{ .character = letter }, .down = true });
    terminal.focused(false);
    try std.testing.expect(!terminal.input.isComposing());
}

test "the last letter of a spelling shows at the right edge, however long it is" {
    const terminal = &test_terminal;
    terminal.setUp(null);
    terminal.grid.feed("\x1b[1;38H");
    _ = terminal.handleKey(.{ .key = .{ .named = .space }, .down = true, .ctrl = true });
    for (1..kit.pinyin_protocol.max_letters + 1) |count| {
        _ = terminal.handleKey(.{ .key = .{ .character = 'a' }, .down = true });
        const column, const shown = terminal.spellingPlace();
        try std.testing.expectEqual(@min(count, visible_columns - 1), shown.len);
        try std.testing.expect(column + shown.len < visible_columns);
    }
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
    try std.testing.expectEqualStrings("[Exited 3] Press a key.", terminal.grid.rowText(1, &text));
    var title: [64]u8 = undefined;
    try std.testing.expectEqualStrings("printf hi; exit 3", terminal.titleText(64, &title));
    try std.testing.expectEqual(null, terminal.tickInterval());
    // The key that ended the command may still come up: only a new key quits.
    try std.testing.expectEqual(kit.Action.none, terminal.handleKey(.{ .key = .{ .named = .enter }, .down = false }));
    try std.testing.expectEqual(kit.Action.quit, terminal.handleKey(.{ .key = .{ .character = 'q' }, .down = true }));
}

test "long output takes a few KiB in each tick, not one read" {
    if (!ptys.supported) return error.SkipZigTest;
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    var environment = std.process.Environ.Map.init(arena.allocator());
    try environment.put("PATH", "/usr/bin:/bin");
    const terminal = &test_terminal;
    // 200 KB in 5,000 lines.
    terminal.setUp(try ptys.Command.prepare(arena.allocator(), &environment, &.{"yes 'a line of output, as long as the screen' | head -n 5000"}));
    _ = terminal.start();
    var with_output: usize = 0;
    var waited_ms: u32 = 0;
    while (terminal.ended == null and waited_ms < 20_000) : (waited_ms += 10) {
        const scrolled = terminal.grid.scrolled;
        _ = terminal.tick(10);
        if (terminal.grid.scrolled != scrolled) with_output += 1;
        try std.Io.sleep(std.testing.io, .fromMilliseconds(10), .awake);
    }
    // All of it came, and the last lines are still on the screen.
    try std.testing.expect(terminal.grid.scrolled >= 5000 - terminal.grid.rows);
    // macOS holds 1 KiB, so one read in a tick would take 200 of them.
    try std.testing.expect(with_output < 100);
}

test "a view into the scrollback stays on its lines while output arrives" {
    if (!ptys.supported) return error.SkipZigTest;
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    var environment = std.process.Environ.Map.init(arena.allocator());
    try environment.put("PATH", "/usr/bin:/bin");
    const terminal = &test_terminal;
    // Lines keep coming until the file is there.
    var directory = std.testing.tmpDir(.{});
    defer directory.cleanup();
    var home_buffer: [1024]u8 = undefined;
    try environment.put("HOME", home_buffer[0..try directory.dir.realPathFile(std.testing.io, ".", &home_buffer)]);
    terminal.setUp(try ptys.Command.prepare(arena.allocator(), &environment, &.{"i=0; until [ -f stop ]; do i=$((i+1)); echo line$i; sleep 0.02; done"}));
    _ = terminal.start();
    try waitFor(terminal, "line20");
    _ = terminal.handleKey(.{ .key = .{ .named = .pgup }, .down = true, .alt = true });
    const first = terminal.grid.viewLine(0, terminal.back)[0..8].*;
    const scrolled = terminal.grid.scrolled;
    var waited_ms: u32 = 0;
    while (terminal.grid.scrolled < scrolled + 5 and waited_ms < 10_000) : (waited_ms += 10) {
        _ = terminal.tick(10);
        try std.Io.sleep(std.testing.io, .fromMilliseconds(10), .awake);
    }
    try std.testing.expect(terminal.grid.scrolled >= scrolled + 5);
    try std.testing.expectEqualDeep(first, terminal.grid.viewLine(0, terminal.back)[0..8].*);
    try directory.dir.writeFile(std.testing.io, .{ .sub_path = "stop", .data = "" });
    while (terminal.ended == null and waited_ms < 20_000) : (waited_ms += 10) {
        _ = terminal.tick(10);
        try std.Io.sleep(std.testing.io, .fromMilliseconds(10), .awake);
    }
    try std.testing.expectEqual(ptys.Exit{ .code = 0 }, terminal.ended.?);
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
    try std.testing.expectEqualStrings("printf %s| a b it's $HOME ;exit 4", test_terminal.titleText(64, &title));
}

test "a command killed by a signal says which, and a missing one exits with 127" {
    if (!ptys.supported) return error.SkipZigTest;
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    _ = try runToEnd(arena.allocator(), &.{"kill -TERM $$"});
    try std.testing.expectEqual(ptys.Exit{ .signal = 15 }, test_terminal.ended.?);
    var text: [256]u8 = undefined;
    const kept = test_terminal.grid.cursor.y;
    try std.testing.expectEqualStrings("[Signal 15] Press a key.", test_terminal.grid.rowText(kept, &text));
    _ = try runToEnd(arena.allocator(), &.{ "no-such-program-for-qubix", "x" });
    try std.testing.expectEqual(ptys.Exit{ .code = 127 }, test_terminal.ended.?);
}

/// Starts a command. A test waits for it to print before typing: some systems drop input
/// that reaches the terminal before the program has it.
fn startCommand(arena: std.mem.Allocator, line: [:0]const u8) !*Terminal {
    var environment = std.process.Environ.Map.init(arena);
    try environment.put("PATH", "/usr/bin:/bin");
    const terminal = &test_terminal;
    terminal.setUp(try ptys.Command.prepare(arena, &environment, &.{line}));
    _ = terminal.start();
    return terminal;
}

fn typeEvents(terminal: *Terminal, events: []const kit.KeyEvent) void {
    for (events) |event| {
        _ = terminal.handleKey(event);
        var released = event;
        released.down = false;
        _ = terminal.handleKey(released);
    }
}

fn letterKey(character: u8) kit.KeyEvent {
    return .{ .key = .{ .character = character }, .down = true };
}

const switch_language: kit.KeyEvent = .{ .key = .{ .named = .space }, .down = true, .ctrl = true };

test "A, then Ctrl+Space, nihao and 1, then Ctrl+Space and B reach the program as A你好B" {
    if (!ptys.supported) return error.SkipZigTest;
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    const terminal = try startCommand(arena.allocator(), "printf ready; read line; printf '[%s]' \"$line\"");
    try waitFor(terminal, "ready");
    typeEvents(terminal, &.{ letterKey('A'), switch_language, letterKey('n'), letterKey('i'), letterKey('h'), letterKey('a'), letterKey('o') });
    // The letters stay with the input method until a word is chosen.
    try std.testing.expectEqualStrings("nihao", terminal.input.spelling());
    typeEvents(terminal, &.{ letterKey('1'), switch_language, letterKey('B'), .{ .key = .{ .named = .enter }, .down = true } });
    try waitFor(terminal, "[A\u{4f60}\u{597d}B]");
    try std.testing.expectEqual(kit.InputLanguage.english, terminal.input.language);
}

test "Fn+Ctrl+Space sends Ctrl+Space to the program and keeps the language" {
    if (!ptys.supported) return error.SkipZigTest;
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    const terminal = try startCommand(arena.allocator(), "printf ready; head -c 1 | od -An -tx1");
    try waitFor(terminal, "ready");
    typeEvents(terminal, &.{ .{ .key = .{ .named = .space }, .down = true, .ctrl = true, .function = true }, .{ .key = .{ .named = .enter }, .down = true } });
    try std.testing.expectEqual(kit.InputLanguage.english, terminal.input.language);
    try waitFor(terminal, " 00");
}

test "a program that asks for mouse reporting and bracketed paste gets typed keys plain" {
    if (!ptys.supported) return error.SkipZigTest;
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    // Terminal has no pointer, and typing isn't a paste: no mouse reports and no marks around the
    // keys. Only Alt+PgUp and Alt+PgDn send wheel reports, as the next test shows.
    // macOS's od puts two spaces between bytes, so tr makes it one, as on Linux.
    const terminal = try startCommand(arena.allocator(), "printf '\\033[?1000h\\033[?1006h\\033[?2004hready'; head -c 3 | od -An -tx1 | tr -s ' '");
    try waitFor(terminal, "ready");
    var text: [256]u8 = undefined;
    try std.testing.expect(std.mem.startsWith(u8, terminal.grid.rowText(0, &text), "ready"));
    typeEvents(terminal, &.{ letterKey('a'), letterKey('b'), .{ .key = .{ .named = .enter }, .down = true } });
    try waitFor(terminal, " 61 62 0a");
}

const ctrl_v: kit.KeyEvent = .{ .key = .{ .character = 'v' }, .down = true, .ctrl = true };

fn said(terminal: *const Terminal) []const u8 {
    return terminal.message_buffer[0..terminal.message_length];
}

/// A clipboard in a folder of the test, as QUBIX_HOME moves it there.
const TestClipboard = struct {
    directory: std.testing.TmpDir,
    folder: [1024]u8 = undefined,
    environment: std.process.Environ.Map,

    fn init(self: *TestClipboard) !void {
        self.directory = std.testing.tmpDir(.{});
        self.environment = .init(std.testing.allocator);
        const length = try self.directory.dir.realPathFile(std.testing.io, ".", &self.folder);
        try self.environment.put("QUBIX_HOME", self.folder[0..length]);
    }

    fn deinit(self: *TestClipboard) void {
        self.environment.deinit();
        self.directory.cleanup();
    }

    fn put(self: *const TestClipboard, text: []const u8) !void {
        try kit.clipboard.write(std.testing.io, &self.environment, text);
    }

    fn share(self: *const TestClipboard, terminal: *Terminal) void {
        terminal.shareClipboard(std.testing.io, &self.environment);
    }
};

/// Shows the bytes that a program gets, after the word ready. Raw, so that none of them is
/// changed or acted on. macOS's od puts two spaces between bytes, so tr makes it one.
fn startByteReader(arena: std.mem.Allocator, before: []const u8, count: usize) !*Terminal {
    const line = try std.fmt.allocPrintSentinel(arena, "stty raw -echo; printf '{s}ready'; head -c {d} | od -An -tx1 | tr -s ' '", .{ before, count }, 0);
    const terminal = try startCommand(arena, line);
    try waitFor(terminal, "ready");
    return terminal;
}

test "Ctrl+V pastes what another app copied, with line ends as Enter sends them" {
    if (!ptys.supported) return error.SkipZigTest;
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    var clipboard: TestClipboard = undefined;
    try clipboard.init();
    defer clipboard.deinit();
    const terminal = try startByteReader(arena.allocator(), "", 8);
    clipboard.share(terminal);
    _ = terminal.handleKey(ctrl_v);
    try std.testing.expectEqualStrings("The clipboard is empty.", said(terminal));
    // As Editor copies a line. The next key takes the message away.
    try clipboard.put("ls \x03\u{4f60}\n");
    _ = terminal.handleKey(ctrl_v);
    try std.testing.expectEqualStrings("", said(terminal));
    // Held, it doesn't paste again; Fn+Ctrl+V is the program's Ctrl+V.
    var held = ctrl_v;
    held.repeat = true;
    _ = terminal.handleKey(held);
    var real = ctrl_v;
    real.function = true;
    _ = terminal.handleKey(real);
    try waitFor(terminal, " 6c 73 20 e4 bd a0 0d 16");
}

test "a program that asked for bracketed paste gets marks, and the text can't end them" {
    if (!ptys.supported) return error.SkipZigTest;
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    var clipboard: TestClipboard = undefined;
    try clipboard.init();
    defer clipboard.deinit();
    try clipboard.put("a\n\x1b[201~b\r");
    var terminal = try startByteReader(arena.allocator(), "\\033[?2004h", 6 + 4 + 6);
    clipboard.share(terminal);
    _ = terminal.handleKey(ctrl_v);
    // The line of 16 bytes wraps after 40 columns.
    try waitFor(terminal, " 1b 5b 32 30 30 7e 61 0a 62 0d 1b 5");
    try waitFor(terminal, "b 32 30 31 7e");
    // Once it stops asking, a paste is plain again.
    terminal = try startByteReader(arena.allocator(), "\\033[?2004h\\033[?2004l", 4);
    clipboard.share(terminal);
    _ = terminal.handleKey(ctrl_v);
    try waitFor(terminal, " 61 0d 62 0d");
}

// Too large for the stack.
var long_text: [kit.clipboard.max_bytes]u8 = undefined;
var long_received: [kit.clipboard.max_bytes + 1]u8 = undefined;

test "a paste of all of the clipboard reaches a program that reads late, and the next key comes after it" {
    if (!ptys.supported) return error.SkipZigTest;
    const io = std.testing.io;
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    var clipboard: TestClipboard = undefined;
    try clipboard.init();
    defer clipboard.deinit();
    for (&long_text, 0..) |*byte, index| byte.* = 'a' + @as(u8, @intCast(index % 23));
    try clipboard.put(&long_text);
    const line = try std.fmt.allocPrintSentinel(arena.allocator(), "stty raw -echo; printf ready; until [ -f '{s}/go' ]; do sleep 0.02; done; head -c {d} > '{s}/received'; printf done", .{ clipboard.environment.get("QUBIX_HOME").?, long_received.len, clipboard.environment.get("QUBIX_HOME").? }, 0);
    const terminal = try startCommand(arena.allocator(), line);
    try waitFor(terminal, "ready");
    clipboard.share(terminal);
    _ = terminal.handleKey(ctrl_v);
    _ = terminal.handleKey(letterKey('!'));
    // It waits, and the app goes on. There is no room for another one.
    for (0..5) |_| _ = terminal.tick(30);
    try std.testing.expect(!terminal.outbox.isEmpty());
    _ = terminal.handleKey(ctrl_v);
    try std.testing.expectEqualStrings("The last paste isn't done yet.", said(terminal));
    try clipboard.directory.dir.writeFile(io, .{ .sub_path = "go", .data = "" });
    try waitFor(terminal, "done");
    try std.testing.expect(terminal.outbox.isEmpty());
    const received = try clipboard.directory.dir.readFile(io, "received", &long_received);
    try std.testing.expectEqual(long_received.len, received.len);
    try std.testing.expect(std.mem.eql(u8, &long_text, received[0..long_text.len]));
    try std.testing.expectEqual('!', received[long_text.len]);
}

test "Ctrl+C drops the rest of a long paste" {
    if (!ptys.supported) return error.SkipZigTest;
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    var clipboard: TestClipboard = undefined;
    try clipboard.init();
    defer clipboard.deinit();
    @memset(&long_text, 'a');
    try clipboard.put(&long_text);
    const terminal = try startCommand(arena.allocator(), "stty raw -echo; printf ready; sleep 30");
    try waitFor(terminal, "ready");
    clipboard.share(terminal);
    _ = terminal.handleKey(ctrl_v);
    try std.testing.expect(terminal.outbox.end - terminal.outbox.start > long_text.len / 2);
    var interrupt = letterKey('c');
    interrupt.ctrl = true;
    _ = terminal.handleKey(interrupt);
    // At most the key itself waits.
    try std.testing.expect(terminal.outbox.end - terminal.outbox.start <= 1);
}

test "a program copies with OSC 52, and a clipboard that can't be used says so" {
    if (!ptys.supported) return error.SkipZigTest;
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    var clipboard: TestClipboard = undefined;
    try clipboard.init();
    defer clipboard.deinit();
    const copy = "read line; printf '\\033]52;c;aGVsbG8gd29ybGQ=\\007done'";
    var terminal = try startCommand(arena.allocator(), "printf ready; " ++ copy);
    try waitFor(terminal, "ready");
    clipboard.share(terminal);
    _ = press(terminal, .enter, false);
    try waitFor(terminal, "done");
    var buffer: [64]u8 = undefined;
    try std.testing.expectEqualStrings("hello world", try kit.clipboard.read(std.testing.io, &clipboard.environment, &buffer));
    // A folder stands where the clipboard should be.
    try clipboard.directory.dir.deleteTree(std.testing.io, ".local");
    try clipboard.directory.dir.createDirPath(std.testing.io, ".local/state/qubix/clipboard/folder");
    terminal = try startCommand(arena.allocator(), "printf ready; " ++ copy ++ "; read line");
    try waitFor(terminal, "ready");
    clipboard.share(terminal);
    _ = terminal.handleKey(ctrl_v);
    try std.testing.expectEqualStrings("Can't paste: It isn't a file.", said(terminal));
    const theme = kit.BuiltInTheme.default.load();
    terminal.render(&test_canvas, .{ .theme = &theme, .status = .{} });
    _ = press(terminal, .enter, false);
    try waitFor(terminal, "done");
    try std.testing.expect(std.mem.startsWith(u8, said(terminal), "Can't copy: "));
}

/// Opens the app for an example of the tour, or for none. Nothing is written.
fn loadExample(name: []const u8) !void {
    var environment: std.process.Environ.Map = .init(std.testing.allocator);
    defer environment.deinit();
    try environment.put("QUBIX_EXAMPLE", name);
    kit.example.load(null, &environment);
}

test "the tour's example is done by F6 to 80 columns and back, and only in the example" {
    defer loadExample("") catch unreachable;
    const terminal = &test_terminal;
    for ([_][]const u8{ tour_example, "", "camera-zoom" }) |name| {
        try loadExample(name);
        terminal.setUp(null);
        // With Ctrl it is the program's F6.
        for (0..2) |_| _ = press(terminal, .f6, true);
        try std.testing.expect(!terminal.exampleIsDone());
        _ = press(terminal, .f6, false);
        try std.testing.expect(terminal.wide);
        try std.testing.expect(!terminal.exampleIsDone());
        _ = press(terminal, .f6, false);
        try std.testing.expectEqual(std.mem.eql(u8, name, tour_example), terminal.exampleIsDone());
    }
}

/// Whether the help of the screen has the key beside the hints. Fails when a key is there twice.
fn helpHas(terminal: *const Terminal, key: []const u8) !bool {
    const theme = kit.BuiltInTheme.default.load();
    var ui: kit.Ui = .begin(&test_canvas, .{ .theme = &theme, .status = .{} });
    terminal.view(&ui);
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
    const terminal = &test_terminal;
    for ([_]bool{ false, true }) |fish| for ([_]bool{ false, true }) |wide| {
        terminal.setUp(null);
        terminal.fish = fish;
        if (wide) _ = press(terminal, .f6, false);
        try std.testing.expect(try helpHas(terminal, "Ctrl+V"));
        // Nothing has left the screen yet.
        try std.testing.expect(!try helpHas(terminal, "Fn+Alt+L/M"));
        feedNumbers(terminal, 30);
        try std.testing.expect(try helpHas(terminal, "Fn+Alt+L/M"));
    };
    terminal.setUp(null);
    try std.testing.expect(!try helpHas(terminal, "F6"));
    terminal.fish = true;
    try std.testing.expect(try helpHas(terminal, "F6"));
    // A full-screen program has a meaning of its own for Up.
    terminal.grid.feed("\x1b[?1049h");
    try std.testing.expect(!try helpHas(terminal, "Fn+F"));
    // A word being spelled, and the end of a command, have only their own keys.
    terminal.input.language = .chinese;
    _ = terminal.handleKey(letterKey('n'));
    try std.testing.expect(!try helpHas(terminal, "Ctrl+V"));
    terminal.setUp(null);
    terminal.showEnd(.{ .code = 0 });
    try std.testing.expect(!try helpHas(terminal, "Ctrl+V"));
}

test "while a program asks for mouse reports, Alt+PgUp and Alt+PgDn turn the wheel at the cursor" {
    if (!ptys.supported) return error.SkipZigTest;
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    const alt_page_up: kit.KeyEvent = .{ .key = .{ .named = .pgup }, .down = true, .alt = true };
    const alt_page_down: kit.KeyEvent = .{ .key = .{ .named = .pgdn }, .down = true, .alt = true };
    // Without echo or lines, so the program reads the reports as they come; tr makes them
    // readable on the screen.
    const read_reports = "head -c 20 | tr '\\033' E";
    var terminal = try startCommand(arena.allocator(), "stty -icanon -echo min 1; printf '\\033[?1000h\\033[?1006hready'; " ++ read_reports);
    try waitFor(terminal, "ready");
    typeEvents(terminal, &.{ alt_page_up, alt_page_down });
    try waitFor(terminal, "readyE[<64;6;1ME[<65;6;1M");
    try std.testing.expectEqual(0, terminal.back);
    // On the alternate screen PgUp and PgDn alone are the program's. The alternate screen goes
    // when the program ends, so cat keeps it running.
    terminal = try startCommand(arena.allocator(), "stty -icanon -echo min 1; printf '\\033[?1049hready'; head -c 8 | tr '\\033' E; cat");
    try waitFor(terminal, "ready");
    _ = press(terminal, .pgup, false);
    _ = press(terminal, .pgdn, false);
    try waitFor(terminal, "readyE[5~E[6~");
    // Drags without SGR: the button, column and row as bytes.
    terminal = try startCommand(arena.allocator(), "stty -icanon -echo min 1; printf '\\033[?1002hready'; head -c 12 | tr '\\033' E");
    try waitFor(terminal, "ready");
    typeEvents(terminal, &.{ alt_page_up, alt_page_down });
    try waitFor(terminal, "readyE[M`&!E[Ma&!");
    // When the program stops asking, the keys look back through the scrollback again.
    terminal.setUp(null);
    for (0..30) |_| terminal.grid.feed("line\r\n");
    terminal.grid.feed("\x1b[?1000h\x1b[?1000l");
    _ = terminal.handleKey(alt_page_up);
    try std.testing.expectEqual(8, terminal.back);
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
    try std.testing.expectEqualStrings("[Exited 0] Press a key.", terminal.grid.rowText(1, &text));
    var title: [64]u8 = undefined;
    try std.testing.expectEqualStrings("python3 python/convert.py", terminal.titleText(64, &title));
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
    const terminal = &test_terminal;
    terminal.setUp(try profiles.prepareFish(arena.allocator(), std.testing.io, &environment));
    _ = terminal.start();
    var text: [256]u8 = undefined;
    try std.testing.expectEqualStrings("fish isn't installed, so sh runs.", terminal.grid.rowText(0, &text));
    try std.testing.expectEqual(@as(grids.Ink, 3), terminal.grid.viewLine(0, 0)[0].style.foreground);
    // Keys typed before the shell reads them may be lost, so the test waits for its prompt.
    try waitFor(terminal, if (ptys.isRoot()) "#" else "$");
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

/// Lets the shell run until it shows a prompt of two lines whose first ends in `ending`, with
/// the cursor after "$ " on the second. Returns the row of the first line.
fn waitForPrompt(terminal: *Terminal, ending: []const u8) !usize {
    var text: [256]u8 = undefined;
    var waited_ms: u32 = 0;
    while (waited_ms < 10_000) : (waited_ms += 10) {
        _ = terminal.tick(10);
        const row = terminal.grid.cursor.y;
        if (row > 0 and terminal.grid.cursor.x == 2) {
            const mark = terminal.grid.rowText(row, &text);
            if (std.mem.eql(u8, mark, "$") or std.mem.eql(u8, mark, "#")) {
                if (std.mem.endsWith(u8, terminal.grid.rowText(row - 1, &text), ending)) return row - 1;
            }
        }
        try std.Io.sleep(std.testing.io, .fromMilliseconds(10), .awake);
    }
    std.debug.print("waited for a prompt ending in \"{s}\":\n", .{ending});
    for (0..terminal.grid.rows) |row| std.debug.print("{s}\n", .{terminal.grid.rowText(row, &text)});
    return error.Timeout;
}

/// A folder of 20 Chinese characters, 40 cells.
const wide_name = "\u{9879}\u{76ee}\u{6587}\u{4ef6}\u{5939}\u{4e00}\u{4e8c}\u{4e09}\u{56db}\u{4e94}\u{516d}\u{4e03}\u{516b}\u{4e5d}\u{5341}\u{5f88}\u{957f}\u{540d}\u{5b57}\u{5462}";

/// The background of each block of a prompt's first line, from left to right.
fn blockInks(terminal: *const Terminal, row: usize, inks: []grids.Ink) []const grids.Ink {
    var count: usize = 0;
    var last: grids.Ink = grids.default_ink;
    for (terminal.grid.viewLine(row, 0)[0..terminal.grid.columns]) |cell| {
        const ink = cell.style.background;
        if (ink != last and ink != grids.default_ink and count < inks.len) {
            inks[count] = ink;
            count += 1;
        }
        last = ink;
    }
    return inks[0..count];
}

test "the Fish profile: the blocks, a failed status, long folders, suggestions and a home left alone" {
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
    try system.put("LANG", "C.UTF-8");
    const terminal = &test_terminal;
    // Without Terminal's starship preset, so that fish draws its own prompt.
    terminal.setUp(try profiles.fishCommand(arena.allocator(), &system, fish, null));
    _ = terminal.start();
    // user@host on blue, then home on bright black. Rows end without their trailing spaces.
    var row = try waitForPrompt(terminal, " ~");
    var text: [256]u8 = undefined;
    // A long host name leaves no room for user@host at 40 columns, so its block steps aside.
    const with_user = std.mem.find(u8, terminal.grid.rowText(row, &text), "@") != null;
    var inks: [8]grids.Ink = undefined;
    try std.testing.expectEqualSlices(grids.Ink, if (with_user) &.{ 4, 8 } else &.{8}, blockInks(terminal, row, &inks));
    // A failure adds its status on red, and a success takes it away.
    typeLine(terminal, "false\n");
    row = try waitForPrompt(terminal, "~  1");
    // The status takes room too, so user@host may step aside only now.
    const still_with_user = std.mem.find(u8, terminal.grid.rowText(row, &text), "@") != null;
    try std.testing.expectEqualSlices(grids.Ink, if (still_with_user) &.{ 4, 8, 1 } else &.{ 8, 1 }, blockInks(terminal, row, &inks));
    typeLine(terminal, "true\n");
    _ = try waitForPrompt(terminal, " ~");
    // Too wide for 40 columns: user@host goes, and the folder keeps its end.
    typeLine(terminal, "mkdir -p a-folder-with-a-long-name/another-folder-with-a-long-name; cd a-folder-with-a-long-name/another-folder-with-a-long-name\n");
    row = try waitForPrompt(terminal, "/another-folder-with-a-long-name");
    try std.testing.expectEqualStrings(" ~/.../another-folder-with-a-long-name", terminal.grid.rowText(row, &text));
    // Chinese characters take two cells each, and the cut goes between two of them.
    try directory.dir.createDirPath(io, "wide/" ++ wide_name);
    typeLine(terminal, "cd; cd wide/*\n");
    row = try waitForPrompt(terminal, wide_name[wide_name.len - 48 ..]);
    try std.testing.expectEqualStrings(" ~/..." ++ wide_name[wide_name.len - 48 ..], terminal.grid.rowText(row, &text));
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
    try std.testing.expect(std.mem.find(u8, terminal.titleText(64, &title), home) == null);
    typeLine(terminal, "exit\n");
    try waitForQuit(terminal);
    // fish's own folder is Terminal's; the user's fish folder was never made.
    _ = try directory.dir.statFile(io, ".config/qubix/terminal/fish", .{});
    try std.testing.expectError(error.FileNotFound, directory.dir.statFile(io, ".config/fish", .{}));
}

/// A home folder with a ~/.bashrc that sets a long prompt, and an environment for bash in it.
fn bashHome(arena: std.mem.Allocator, directory: std.testing.TmpDir, path: []const u8) !std.process.Environ.Map {
    try directory.dir.writeFile(std.testing.io, .{ .sub_path = ".bashrc", .data = long_prompt_rc });
    var home_buffer: [1024]u8 = undefined;
    const home = try arena.dupe(u8, home_buffer[0..try directory.dir.realPathFile(std.testing.io, ".", &home_buffer)]);
    var environment = std.process.Environ.Map.init(arena);
    try environment.put("PATH", path);
    try environment.put("HOME", home);
    try environment.put("SHELL", "/bin/bash");
    // macOS's bash would print a notice about zsh first.
    try environment.put("BASH_SILENCE_DEPRECATION_WARNING", "1");
    return environment;
}

const long_prompt_rc = "PS1='qubix@cp0:/a/long/folder/for/the/prompt \\$ '\nalias greet='echo from-bashrc'\n";

test "bash shows the prompt of two lines, after a ~/.bashrc that sets a long one" {
    if (!ptys.supported) return error.SkipZigTest;
    const io = std.testing.io;
    std.Io.Dir.cwd().access(io, "/bin/bash", .{ .execute = true }) catch return error.SkipZigTest;
    var directory = std.testing.tmpDir(.{});
    defer directory.cleanup();
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    var environment = try bashHome(arena.allocator(), directory, "/usr/bin:/bin");
    // Terminal writes its rc file and the starship preset; without the preset's variable, bash
    // draws Terminal's own prompt even where starship is installed.
    const prepared = try profiles.prepare(arena.allocator(), io, &environment, &.{});
    const rc = std.mem.span(prepared.argv[2].?);
    const terminal = &test_terminal;
    terminal.setUp(try ptys.Command.shell(arena.allocator(), &environment, rc, null));
    _ = terminal.start();
    var row = try waitForPrompt(terminal, " ~");
    try std.testing.expect(!screenHas(terminal, "qubix@cp0:/a/long"));
    // Keys typed before the shell reads them may be lost on macOS, so a first command shows
    // that it does.
    typeLine(terminal, "echo ready\n");
    try waitFor(terminal, "ready");
    row = try waitForPrompt(terminal, " ~");
    var text: [256]u8 = undefined;
    const first = terminal.grid.rowText(row, &text);
    try std.testing.expect(first[0] == ' ');
    // A long host name, as on some build machines, leaves no room for user@host at 40
    // columns, so its block steps aside as designed; the folder's block is always there.
    const with_user = std.mem.find(u8, first, "@") != null;
    var inks: [8]grids.Ink = undefined;
    try std.testing.expectEqualSlices(grids.Ink, if (with_user) &.{ 4, 8 } else &.{8}, blockInks(terminal, row, &inks));
    // The user's ~/.bashrc still ran.
    typeLine(terminal, "greet\n");
    try waitFor(terminal, "from-bashrc");
    // A failure adds its status on red, and a success takes it away.
    typeLine(terminal, "false\n");
    row = try waitForPrompt(terminal, "~  1");
    // The status takes room too, so user@host may step aside only now.
    const still_with_user = std.mem.find(u8, terminal.grid.rowText(row, &text), "@") != null;
    try std.testing.expectEqualSlices(grids.Ink, if (still_with_user) &.{ 4, 8, 1 } else &.{ 8, 1 }, blockInks(terminal, row, &inks));
    typeLine(terminal, "true\n");
    _ = try waitForPrompt(terminal, " ~");
    // Too wide for 40 columns: user@host goes, and the folder keeps its end.
    typeLine(terminal, "mkdir -p a-folder-with-a-long-name/another-folder-with-a-long-name; cd a-folder-with-a-long-name/another-folder-with-a-long-name\n");
    row = try waitForPrompt(terminal, "/another-folder-with-a-long-name");
    try std.testing.expectEqualStrings(" ~/.../another-folder-with-a-long-name", terminal.grid.rowText(row, &text));
    // Chinese characters take two cells each, and the cut goes between two of them.
    try directory.dir.createDirPath(io, "wide/" ++ wide_name);
    typeLine(terminal, "cd; cd wide/*\n");
    row = try waitForPrompt(terminal, wide_name[wide_name.len - 48 ..]);
    try std.testing.expectEqualStrings(" ~/..." ++ wide_name[wide_name.len - 48 ..], terminal.grid.rowText(row, &text));
    // A virtual environment and a background job get blocks of their own.
    typeLine(terminal, "cd; VIRTUAL_ENV=/srv/demo-env; sleep 30 & false\n");
    row = try waitForPrompt(terminal, "~  demo-env  1  1");
    // A short user@host, which has room, comes first.
    try std.testing.expect(std.mem.endsWith(grids.Ink, blockInks(terminal, row, &inks), &.{ 8, 2, 7, 1 }));
    typeLine(terminal, "kill %1; exit\n");
    try waitForQuit(terminal);
    var buffer: [4096]u8 = undefined;
    try std.testing.expectEqualStrings(long_prompt_rc, try directory.dir.readFile(io, ".bashrc", &buffer));
    var written: [profiles.bash_rc.len + 1]u8 = undefined;
    try std.testing.expectEqualStrings(profiles.bash_rc, try directory.dir.readFile(io, ".local/state/qubix/terminal/bashrc", &written));
    try std.testing.expectEqualStrings(profiles.starship_preset, try directory.dir.readFile(io, ".local/state/qubix/terminal/starship.toml", &buffer));
}

/// The folder of starship, when it is installed.
fn findStarship(buffer: []u8) ?[]const u8 {
    var system = std.process.Environ.Map.init(std.testing.allocator);
    defer system.deinit();
    system.put("PATH", "/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin") catch return null;
    const path = profiles.findProgram(std.testing.io, &system, "starship", buffer) orelse return null;
    return std.fs.path.dirnamePosix(path);
}

/// Checks that starship draws Terminal's blocks: user@host and home, then a failed status.
fn expectStarshipBlocks(terminal: *Terminal) !void {
    var row = try waitForPrompt(terminal, "  ~");
    var text: [256]u8 = undefined;
    const first = terminal.grid.rowText(row, &text);
    try std.testing.expect(first[0] == ' ' and std.mem.find(u8, first, "@") != null);
    var inks: [8]grids.Ink = undefined;
    try std.testing.expectEqualSlices(grids.Ink, &.{ 4, 8 }, blockInks(terminal, row, &inks));
    // starship never leaves out a block. After a long user@host, the status goes to the next line.
    if (first.len + 1 + " 1 ".len < terminal.grid.columns) {
        typeLine(terminal, "false\n");
        row = try waitForPrompt(terminal, "~  1");
        try std.testing.expectEqualSlices(grids.Ink, &.{ 4, 8, 1 }, blockInks(terminal, row, &inks));
    }
    typeLine(terminal, "exit\n");
    try waitForQuit(terminal);
}

test "with starship installed, bash draws the same blocks from Terminal's preset" {
    if (!ptys.supported) return error.SkipZigTest;
    const io = std.testing.io;
    std.Io.Dir.cwd().access(io, "/bin/bash", .{ .execute = true }) catch return error.SkipZigTest;
    var starship_buffer: [1024]u8 = undefined;
    const folder = findStarship(&starship_buffer) orelse return error.SkipZigTest;
    var directory = std.testing.tmpDir(.{});
    defer directory.cleanup();
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    var environment = try bashHome(arena.allocator(), directory, try std.fmt.allocPrint(arena.allocator(), "{s}:/usr/bin:/bin", .{folder}));
    const terminal = &test_terminal;
    terminal.setUp(try profiles.prepare(arena.allocator(), io, &environment, &.{}));
    _ = terminal.start();
    try expectStarshipBlocks(terminal);
}

test "with starship installed, the Fish profile draws the same blocks from Terminal's preset" {
    if (!ptys.supported) return error.SkipZigTest;
    const io = std.testing.io;
    var starship_buffer: [1024]u8 = undefined;
    const folder = findStarship(&starship_buffer) orelse return error.SkipZigTest;
    var directory = std.testing.tmpDir(.{});
    defer directory.cleanup();
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    var home_buffer: [1024]u8 = undefined;
    const home = home_buffer[0..try directory.dir.realPathFile(io, ".", &home_buffer)];
    var environment = std.process.Environ.Map.init(arena.allocator());
    try environment.put("PATH", try std.fmt.allocPrint(arena.allocator(), "{s}:/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin", .{folder}));
    try environment.put("HOME", home);
    var fish_buffer: [1024]u8 = undefined;
    _ = profiles.findProgram(io, &environment, "fish", &fish_buffer) orelse return error.SkipZigTest;
    const terminal = &test_terminal;
    terminal.setUp(try profiles.prepareFish(arena.allocator(), io, &environment));
    _ = terminal.start();
    try expectStarshipBlocks(terminal);
}
