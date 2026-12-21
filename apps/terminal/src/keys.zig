//! Turns key presses into the bytes that a terminal sends to the program: characters,
//! control codes, and xterm's escape sequences for named keys.

const std = @import("std");
const kit = @import("kit");

/// Room for the longest sequence, such as ESC [ 2 4 ; 7 ~.
pub const max_length = 16;

/// xterm's modifier parameter: 1, plus 1 for Shift, 2 for Alt and 4 for Ctrl.
fn modifier(event: kit.KeyEvent) u8 {
    var value: u8 = 1;
    if (event.shift) value += 1;
    if (event.alt) value += 2;
    if (event.ctrl) value += 4;
    return value;
}

/// The control code of Ctrl and a character, as a terminal sends it, or the character.
fn controlCode(byte: u8) u8 {
    return switch (byte) {
        'a'...'z' => byte - 'a' + 1,
        '@', ' ', '2' => 0,
        '[', '3' => 0x1b,
        '\\', '4' => 0x1c,
        ']', '5' => 0x1d,
        '^', '6' => 0x1e,
        '_', '7', '-' => 0x1f,
        '?', '8' => 0x7f,
        'A'...'Z' => byte - 'A' + 1,
        else => byte,
    };
}

/// A cursor key: ESC [ A, or ESC O A in application mode, or ESC [ 1 ; 5 A with Ctrl.
fn cursorKey(event: kit.KeyEvent, final: u8, application: bool, buffer: *[max_length]u8) []const u8 {
    const value = modifier(event);
    if (value > 1) return std.fmt.bufPrint(buffer, "\x1b[1;{d}{c}", .{ value, final }) catch unreachable;
    return std.fmt.bufPrint(buffer, "\x1b{c}{c}", .{ @as(u8, if (application) 'O' else '['), final }) catch unreachable;
}

/// A key with a number, such as Delete: ESC [ 3 ~, or ESC [ 3 ; 5 ~ with Ctrl.
fn tildeKey(event: kit.KeyEvent, number: u8, buffer: *[max_length]u8) []const u8 {
    const value = modifier(event);
    if (value > 1) return std.fmt.bufPrint(buffer, "\x1b[{d};{d}~", .{ number, value }) catch unreachable;
    return std.fmt.bufPrint(buffer, "\x1b[{d}~", .{number}) catch unreachable;
}

/// The bytes for a key press, or none for a key that the program doesn't get. Function keys
/// ignore Ctrl and Alt: Terminal uses Ctrl to pass on F4, F5 and F6.
pub fn encode(event: kit.KeyEvent, application_cursor: bool, buffer: *[max_length]u8) []const u8 {
    if (!event.down) return "";
    // Back tab, which menus and forms use to go back.
    if (event.is(.tab) and event.shift) return std.fmt.bufPrint(buffer, "\x1b[Z", .{}) catch unreachable;
    const prefix: []const u8 = if (event.alt) "\x1b" else "";
    const single: ?u8 = switch (event.key) {
        .character => |byte| if (event.ctrl) controlCode(byte) else byte,
        .named => |key| switch (key) {
            .enter => '\r',
            .tab => '\t',
            .esc => 0x1b,
            .space => if (event.ctrl) 0 else ' ',
            .backspace => if (event.ctrl) 0x08 else 0x7f,
            else => null,
        },
    };
    if (single) |byte| {
        buffer[0] = 0x1b;
        buffer[prefix.len] = byte;
        return buffer[0 .. prefix.len + 1];
    }
    const plain: kit.KeyEvent = .{ .key = event.key, .down = true };
    return switch (event.key.named) {
        .up => cursorKey(event, 'A', application_cursor, buffer),
        .down => cursorKey(event, 'B', application_cursor, buffer),
        .right => cursorKey(event, 'C', application_cursor, buffer),
        .left => cursorKey(event, 'D', application_cursor, buffer),
        .home => cursorKey(event, 'H', application_cursor, buffer),
        .end => cursorKey(event, 'F', application_cursor, buffer),
        .insert => tildeKey(event, 2, buffer),
        .delete => tildeKey(event, 3, buffer),
        .pgup => tildeKey(event, 5, buffer),
        .pgdn => tildeKey(event, 6, buffer),
        .f1 => cursorKey(plain, 'P', true, buffer),
        .f2 => cursorKey(plain, 'Q', true, buffer),
        .f3 => cursorKey(plain, 'R', true, buffer),
        .f4 => cursorKey(plain, 'S', true, buffer),
        .f5 => tildeKey(plain, 15, buffer),
        .f6 => tildeKey(plain, 17, buffer),
        .f7 => tildeKey(plain, 18, buffer),
        .f8 => tildeKey(plain, 19, buffer),
        .f9 => tildeKey(plain, 20, buffer),
        .f10 => tildeKey(plain, 21, buffer),
        .f11 => tildeKey(plain, 23, buffer),
        .f12 => tildeKey(plain, 24, buffer),
        else => "",
    };
}

/// A turn of the mouse wheel at a cell, counted from 0, as xterm reports it: in SGR form,
/// ESC [ < 64 ; column ; row M for up and 65 for down, or else as ESC [ M and three bytes of
/// 32 more than the button, the column and the row. A byte holds columns up to 223.
pub fn wheel(up: bool, column: usize, row: usize, sgr: bool, buffer: *[max_length]u8) []const u8 {
    const button: usize = if (up) 64 else 65;
    if (sgr) return std.fmt.bufPrint(buffer, "\x1b[<{d};{d};{d}M", .{ button, column + 1, row + 1 }) catch unreachable;
    const bytes = [_]u8{ 0x1b, '[', 'M', @intCast(32 + button), @intCast(@min(32 + column + 1, 255)), @intCast(@min(32 + row + 1, 255)) };
    @memcpy(buffer[0..bytes.len], &bytes);
    return buffer[0..bytes.len];
}

/// The marks around a paste for a program that asked for them (mode 2004).
pub const paste_start = "\x1b[200~";
pub const paste_end = "\x1b[201~";

/// Makes the text of the clipboard safe to send, in place. A mark that ends a paste goes, so that
/// the text can't end it early and run as typed commands, and so do all control characters but
/// tabs and line ends. Without marks around it a line ends as Enter does, with a CR.
pub fn cleanPaste(text: []u8, bracketed: bool) []u8 {
    var length: usize = 0;
    var index: usize = 0;
    var after_return = false;
    while (index < text.len) {
        const rest = text[index..];
        if (std.mem.startsWith(u8, rest, paste_end)) {
            index += paste_end.len;
            continue;
        }
        // The control characters from 0x80 to 0x9F, one of which is ESC [ in one, are C2 and a
        // byte in UTF-8.
        if (rest.len > 1 and rest[0] == 0xc2 and rest[1] < 0xa0) {
            index += 2;
            continue;
        }
        index += 1;
        var byte = rest[0];
        // CR LF is one line end.
        const ends_twice = byte == '\n' and after_return;
        after_return = byte == '\r';
        if (byte == '\n' and !bracketed) {
            if (ends_twice) continue;
            byte = '\r';
        }
        if (std.ascii.isControl(byte) and byte != '\t' and byte != '\r' and byte != '\n') continue;
        text[length] = byte;
        length += 1;
    }
    return text[0..length];
}

fn expectKey(expected: []const u8, event: kit.KeyEvent, application_cursor: bool) !void {
    var buffer: [max_length]u8 = undefined;
    try std.testing.expectEqualStrings(expected, encode(event, application_cursor, &buffer));
}

fn named(key: kit.NamedKey) kit.KeyEvent {
    return .{ .key = .{ .named = key }, .down = true };
}

fn typed(byte: u8) kit.KeyEvent {
    return .{ .key = .{ .character = byte }, .down = true };
}

test "characters and the keys that type one byte" {
    try expectKey("a", typed('a'), false);
    try expectKey("\r", named(.enter), false);
    try expectKey("\x7f", named(.backspace), false);
    try expectKey("\t", named(.tab), false);
    try expectKey("\x1b", named(.esc), false);
    try expectKey(" ", named(.space), false);
}

test "Ctrl gives control codes, Alt an escape first" {
    var ctrl_c = typed('c');
    ctrl_c.ctrl = true;
    try expectKey("\x03", ctrl_c, false);
    var ctrl_space = named(.space);
    ctrl_space.ctrl = true;
    try expectKey("\x00", ctrl_space, false);
    var ctrl_bracket = typed('[');
    ctrl_bracket.ctrl = true;
    try expectKey("\x1b", ctrl_bracket, false);
    var alt_b = typed('b');
    alt_b.alt = true;
    try expectKey("\x1bb", alt_b, false);
}

test "cursor keys follow the application cursor mode" {
    try expectKey("\x1b[A", named(.up), false);
    try expectKey("\x1bOA", named(.up), true);
    try expectKey("\x1b[D", named(.left), false);
    try expectKey("\x1bOH", named(.home), true);
    var ctrl_right = named(.right);
    ctrl_right.ctrl = true;
    try expectKey("\x1b[1;5C", ctrl_right, true);
}

test "Shift+Tab is back tab, and Shift marks the keys that move" {
    var back_tab = named(.tab);
    back_tab.shift = true;
    try expectKey("\x1b[Z", back_tab, false);
    var select = named(.right);
    select.shift = true;
    try expectKey("\x1b[1;2C", select, true);
    var capital = typed('A');
    capital.shift = true;
    try expectKey("A", capital, false);
}

test "editing and function keys" {
    try expectKey("\x1b[3~", named(.delete), false);
    try expectKey("\x1b[2~", named(.insert), false);
    try expectKey("\x1b[5~", named(.pgup), false);
    try expectKey("\x1b[6~", named(.pgdn), false);
    try expectKey("\x1bOP", named(.f1), false);
    try expectKey("\x1bOS", named(.f4), false);
    try expectKey("\x1b[15~", named(.f5), false);
    try expectKey("\x1b[24~", named(.f12), false);
    var ctrl_f6 = named(.f6);
    ctrl_f6.ctrl = true;
    try expectKey("\x1b[17~", ctrl_f6, false);
}

test "system keys and key releases send nothing" {
    try expectKey("", named(.louder), false);
    try expectKey("", .{ .key = .{ .character = 'a' }, .down = false }, false);
}

test "the wheel reports its cell, in SGR form or in bytes" {
    var buffer: [max_length]u8 = undefined;
    try std.testing.expectEqualStrings("\x1b[<64;6;1M", wheel(true, 5, 0, true, &buffer));
    try std.testing.expectEqualStrings("\x1b[<65;80;8M", wheel(false, 79, 7, true, &buffer));
    try std.testing.expectEqualStrings("\x1b[M`&!", wheel(true, 5, 0, false, &buffer));
    try std.testing.expectEqualStrings("\x1b[Ma&!", wheel(false, 5, 0, false, &buffer));
}

test "a paste keeps text and tabs, and can't hold a mark or another control character" {
    const pasted = "a\tb\r\nc\n\nd\re\x1b[201~\x03rm\x1b[20\x1b[201~1~\u{9b}201~\x7f\u{4f60}";
    var bytes = pasted.*;
    try std.testing.expectEqualStrings("a\tb\rc\r\rd\rerm[201~201~\u{4f60}", cleanPaste(&bytes, false));
    // Between marks the line ends stay as they are.
    bytes = pasted.*;
    try std.testing.expectEqualStrings("a\tb\r\nc\n\nd\rerm[201~201~\u{4f60}", cleanPaste(&bytes, true));
}

test "Fn+Ctrl+V is the Ctrl+V of the program" {
    var real = typed('v');
    real.ctrl = true;
    real.function = true;
    try expectKey("\x16", real, false);
}
