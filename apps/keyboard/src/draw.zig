//! Drawing of every screen of Keyboard and mouse, after the sketches in the design. Colours come
//! from the roles of the theme only.

const std = @import("std");
const kit = @import("kit");
const hid = @import("hid.zig");
const macros = @import("macros.zig");
const mouse = @import("mouse.zig");
const profiles = @import("profile.zig");
const sessions = @import("session.zig");
const slides = @import("slides.zig");
const Editor = @import("editor.zig").Editor;
const Keyboard = @import("keyboard.zig").Keyboard;
const rowAt = @import("keyboard.zig").rowAt;

const Canvas = kit.Canvas;
const Rect = kit.Rect;
const Theme = kit.Theme;
const Hint = kit.widgets.Hint;
const mono = kit.mono;

const right_edge = 310;

/// Text that fits a width, cut with "~" at the end as tiles do.
fn fit(text: []const u8, width: i32, buffer: []u8) []const u8 {
    const room: usize = @intCast(@max(1, @divTrunc(width, mono.advance)));
    if (text.len <= room) return text;
    const kept = @min(room - 1, buffer.len - 1);
    @memcpy(buffer[0..kept], text[0..kept]);
    buffer[kept] = '~';
    return buffer[0 .. kept + 1];
}

/// The end of a text that fits a width, for a field with the cursor after it.
fn tail(text: []const u8, width: i32) []const u8 {
    const room: usize = @intCast(@max(1, @divTrunc(width, mono.advance)));
    return if (text.len <= room) text else text[text.len - room ..];
}

fn centerText(canvas: *Canvas, rect: Rect, y: i32, text: []const u8, color: kit.Color) void {
    mono.draw(canvas, rect.x + @divTrunc(rect.w - mono.measure(text), 2), y, text, color);
}

fn middle(rect: Rect) i32 {
    return rect.y + @divTrunc(rect.h - mono.cap_height, 2);
}

/// A list line with a name on the left and a value on the right.
fn listRow(canvas: *Canvas, theme: *const Theme, rect: Rect, name: []const u8, value: []const u8, is_selected: bool) void {
    kit.widgets.drawListItem(canvas, theme, rect, null, name, is_selected);
    const filled = is_selected and theme.selected == .fill;
    mono.drawRightAligned(canvas, rect.x + rect.w - 9, middle(rect), value, if (filled) theme.text_on_main else theme.text);
}

/// A box that is filled when it is active, as a key that is down.
fn keyBox(canvas: *Canvas, theme: *const Theme, rect: Rect, is_active: bool) kit.Color {
    canvas.fill(rect, if (is_active) theme.main else theme.tile);
    return if (is_active) theme.text_on_main else theme.name;
}

/// The computer's name and the transport, above a line.
fn sessionHeader(canvas: *Canvas, theme: *const Theme, keyboard: *const Keyboard, emphasis: bool, with_line: bool) void {
    mono.draw(canvas, 10, 26, keyboard.computerName(), theme.name);
    const transport = keyboard.destination.kind().label();
    mono.drawRightAligned(canvas, right_edge, 26, transport, if (emphasis) theme.highlight else theme.text);
    if (with_line) canvas.fill(.{ .x = 8, .y = 44, .w = 304, .h = 1 }, theme.main);
}

fn devices(keyboard: *const Keyboard, canvas: *Canvas, theme: *const Theme) []const Hint {
    mono.draw(canvas, 10, 27, "Destination", theme.text);
    const notice = keyboard.notice orelse if (keyboard.save_problem != null) "Not saved" else "Choose one";
    mono.drawRightAligned(canvas, right_edge, 27, notice, theme.highlight);
    const count = keyboard.rowCount();
    const visible: usize = @min(count, 3);
    const first = @min(keyboard.selected -| (visible - 1), count - visible);
    for (0..visible) |place| {
        const index = first + place;
        const line = rowAt(index);
        // Two lines as in the sketch; three move closer to leave room for the line below.
        const rect: Rect = if (visible < 3)
            .{ .x = 6, .y = 48 + @as(i32, @intCast(place)) * 31, .w = 308, .h = 27 }
        else
            .{ .x = 6, .y = 46 + @as(i32, @intCast(place)) * 29, .w = 308, .h = 26 };
        const value = switch (line) {
            .usb => "Unplugged",
            .pair => "Pair",
            .saved => "Reconnect",
        };
        listRow(canvas, theme, rect, keyboard.rowName(line), value, index == keyboard.selected);
    }
    const info_y: i32 = if (visible < 3) 128 else 138;
    const line = rowAt(keyboard.selected);
    const info = switch (line) {
        .usb => "Right USB-C / device mode",
        .pair => "Switch stays on Host",
        .saved => "Saved computer",
    };
    mono.draw(canvas, 10, info_y, info, theme.text);
    if (line != .pair) mono.drawRightAligned(canvas, right_edge, info_y, keyboard.profileOf(line).label(), theme.text);
    if (line == .pair) return &.{ .{ .key = "f/x", .action = "select" }, .{ .key = "ent", .action = "pair" } };
    return &.{ .{ .key = "f/x", .action = "select" }, .{ .key = "ent", .action = "open" }, .{ .key = "s", .action = "system" } };
}

/// Lines of instructions and a status line, for the screens that wait.
fn waiting(canvas: *Canvas, theme: *const Theme, lines: []const []const u8, warning: ?[]const u8, status: []const u8) void {
    for (lines, 0..) |line, index| mono.draw(canvas, 10, 30 + @as(i32, @intCast(index)) * 27, line, theme.name);
    if (warning) |text| mono.draw(canvas, 10, 30 + @as(i32, @intCast(lines.len)) * 27, text, theme.highlight);
    mono.draw(canvas, 10, 116, status, theme.text);
}

fn typeMode(keyboard: *const Keyboard, canvas: *Canvas, theme: *const Theme) []const Hint {
    const rows = [_]struct { []const u8, []const u8, bool }{
        .{ "Open mode list", "Fn+Space", true },
        .{ "Send Esc to computer", "Fn+Esc", false },
        .{ "Return to Devices", "Esc", false },
    };
    for (rows, 0..) |line, index| {
        const y = 57 + @as(i32, @intCast(index)) * 23;
        mono.draw(canvas, 10, y, line[0], theme.text);
        mono.drawRightAligned(canvas, right_edge, y, line[1], if (line[2]) theme.highlight else theme.name);
    }
    const status = keyboard.session.status();
    mono.draw(canvas, 10, 131, if (status.len == 0) "Ready" else status, theme.highlight);
    return &.{ .{ .key = "fn+space", .action = "modes" }, .{ .key = "fn+esc", .action = "send" }, .{ .key = "esc", .action = "back" } };
}

fn modesList(list: sessions.ModesList, canvas: *Canvas, theme: *const Theme) []const Hint {
    for (std.enums.values(sessions.Mode), 0..) |mode, index| {
        const rect: Rect = .{ .x = 6, .y = 23 + @as(i32, @intCast(index)) * 26, .w = 308, .h = 23 };
        const is_selected = mode == list.selected;
        listRow(canvas, theme, rect, "", mode.summary(), is_selected);
        const filled = is_selected and theme.selected == .fill;
        var number: [1]u8 = .{'1' + @as(u8, @intCast(index))};
        mono.draw(canvas, rect.x + 6, middle(rect), &number, if (filled) theme.text_on_main else theme.name);
        mono.draw(canvas, rect.x + 30, middle(rect), mode.label(), if (filled) theme.text_on_main else theme.name);
    }
    return &.{ .{ .key = "1-5", .action = "open" }, .{ .key = "esc", .action = "back" } };
}

fn mouseMode(keyboard: *const Keyboard, canvas: *Canvas, theme: *const Theme) []const Hint {
    const state = &keyboard.session.mouse;
    const pad = [_]struct { mouse.Direction, Rect, []const u8 }{
        .{ .up, .{ .x = 43, .y = 55, .w = 30, .h = 24 }, "F" },
        .{ .left, .{ .x = 10, .y = 82, .w = 30, .h = 24 }, "Z" },
        .{ .down, .{ .x = 43, .y = 82, .w = 30, .h = 24 }, "X" },
        .{ .right, .{ .x = 76, .y = 82, .w = 30, .h = 24 }, "C" },
    };
    for (pad) |key| {
        const color = keyBox(canvas, theme, key[1], state.isHeld(key[0]));
        centerText(canvas, key[1], middle(key[1]), key[2], color);
    }
    const guide = [_]struct { []const u8, i32, []const u8 }{
        .{ "Space / Enter", 249, "Left" },
        .{ "Bksp / P", 209, "Right / Mid" },
        .{ "R / V", 185, "Scroll up/down" },
    };
    for (guide, 0..) |line, index| {
        const y = 56 + @as(i32, @intCast(index)) * 21;
        const color = if (index == 0) theme.name else theme.text;
        mono.draw(canvas, 121, y, line[0], color);
        mono.draw(canvas, line[1], y, line[2], color);
    }
    const strip: Rect = .{ .x = 7, .y = 119, .w = 306, .h = 26 };
    if (state.drag) |source| {
        canvas.fill(strip, theme.main);
        mono.draw(canvas, 13, middle(strip), "Dragging", theme.text_on_main);
        const drop = switch (source) {
            .d => "D to drop",
            .space => "Release Space to drop",
            .enter => "Release Enter to drop",
        };
        mono.draw(canvas, 109, middle(strip), drop, theme.text_on_main);
    } else {
        canvas.fill(strip, theme.tile);
        mono.draw(canvas, 13, middle(strip), "Drag", theme.highlight);
        mono.draw(canvas, 77, middle(strip), "Hold Space or tap D", theme.highlight);
    }
    return &.{.{ .key = "fn+space", .action = "modes" }};
}

fn triangle(canvas: *Canvas, x: f32, y: f32, pointing_right: bool, color: kit.Color) void {
    const tip: f32 = if (pointing_right) x + 6 else x;
    const back: f32 = if (pointing_right) x else x + 6;
    canvas.fillPolygon(&.{ .{ back, y }, .{ tip, y + 5 }, .{ back, y + 10 } }, color);
}

fn speaker(canvas: *Canvas, x: i32, y: i32, color: kit.Color) void {
    canvas.fill(.{ .x = x, .y = y + 3, .w = 3, .h = 4 }, color);
    const left: f32 = @floatFromInt(x + 3);
    const top: f32 = @floatFromInt(y);
    canvas.fillPolygon(&.{ .{ left, top + 3 }, .{ left + 4, top }, .{ left + 4, top + 10 }, .{ left, top + 7 } }, color);
}

/// The orange symbols printed on Q, W, E, A, S and D.
fn mediaSymbol(canvas: *Canvas, media: hid.Media, x: i32, y: i32, color: kit.Color) void {
    const fx: f32 = @floatFromInt(x);
    const fy: f32 = @floatFromInt(y);
    switch (media) {
        .play_pause => {
            triangle(canvas, fx, fy, true, color);
            canvas.fill(.{ .x = x + 9, .y = y, .w = 2, .h = 10 }, color);
            canvas.fill(.{ .x = x + 13, .y = y, .w = 2, .h = 10 }, color);
        },
        .previous => {
            canvas.fill(.{ .x = x, .y = y, .w = 2, .h = 10 }, color);
            triangle(canvas, fx + 2, fy, false, color);
            triangle(canvas, fx + 8, fy, false, color);
        },
        .next => {
            triangle(canvas, fx, fy, true, color);
            triangle(canvas, fx + 6, fy, true, color);
            canvas.fill(.{ .x = x + 12, .y = y, .w = 2, .h = 10 }, color);
        },
        .mute => {
            speaker(canvas, x, y, color);
            for (0..5) |step| {
                const offset: i32 = @intCast(step);
                canvas.fill(.{ .x = x + 9 + offset, .y = y + 2 + offset, .w = 2, .h = 2 }, color);
                canvas.fill(.{ .x = x + 13 - offset, .y = y + 2 + offset, .w = 2, .h = 2 }, color);
            }
        },
        .quieter => {
            speaker(canvas, x, y, color);
            canvas.fill(.{ .x = x + 9, .y = y + 4, .w = 6, .h = 2 }, color);
        },
        .louder => {
            speaker(canvas, x, y, color);
            canvas.fill(.{ .x = x + 9, .y = y + 4, .w = 6, .h = 2 }, color);
            canvas.fill(.{ .x = x + 11, .y = y + 2, .w = 2, .h = 6 }, color);
        },
    }
}

fn mediaMode(keyboard: *const Keyboard, canvas: *Canvas, theme: *const Theme) []const Hint {
    const layout = [_]struct { hid.Media, []const u8 }{
        .{ .play_pause, "Q" }, .{ .previous, "W" }, .{ .next, "E" },
        .{ .mute, "A" },       .{ .quieter, "S" },  .{ .louder, "D" },
    };
    const last = keyboard.session.media_last;
    for (layout, 0..) |key, index| {
        const column: i32 = @intCast(index % 3);
        const line: i32 = @intCast(index / 3);
        const rect: Rect = .{ .x = 7 + column * 103, .y = 45 + line * 39, .w = 99, .h = 35 };
        const is_last = last == key[0];
        const letter_color = keyBox(canvas, theme, rect, is_last);
        mediaSymbol(canvas, key[0], rect.x + 31, rect.y + 12, if (is_last) theme.text_on_main else theme.highlight);
        mono.draw(canvas, rect.x + 60, middle(rect), key[1], letter_color);
    }
    if (last) |media| {
        mono.draw(canvas, 10, 132, "Sent", theme.highlight);
        mono.draw(canvas, 66, 132, media.label(), theme.highlight);
    } else mono.draw(canvas, 10, 132, "Ready", theme.highlight);
    return &.{.{ .key = "fn+space", .action = "modes" }};
}

fn slidesMode(keyboard: *const Keyboard, canvas: *Canvas, theme: *const Theme) []const Hint {
    const state = &keyboard.session.slides;
    switch (state.view) {
        .controls => {
            const tiles = [_]struct { []const u8, []const u8, slides.Command }{
                .{ "Z", "Previous", .previous },
                .{ "C", "Next", .next },
                .{ "B", "Blank", .blank },
            };
            for (tiles, 0..) |tile, index| {
                const rect: Rect = .{ .x = 8 + @as(i32, @intCast(index)) * 103, .y = 52, .w = 98, .h = 63 };
                const is_last = state.last == tile[2];
                const label_color = keyBox(canvas, theme, rect, is_last);
                centerText(canvas, rect, rect.y + 16, tile[0], if (is_last) theme.text_on_main else theme.highlight);
                centerText(canvas, rect, rect.y + 40, tile[1], label_color);
            }
        },
        .elapsed, .countdown => {
            const is_countdown = state.view == .countdown;
            const left = state.countdown();
            const is_over = is_countdown and left.overtime;
            const label = if (is_countdown) state.countdownLabel() else "Elapsed";
            mono.draw(canvas, 10, 55, label, if (is_over) theme.highlight else theme.text);
            var buffer: [12]u8 = undefined;
            const time = if (is_countdown) slides.formatClock(left.ms, !left.overtime, &buffer) else slides.formatClock(state.elapsed_ms, false, &buffer);
            kit.clock.draw(canvas, 10, 84, time, if (is_over) theme.highlight else theme.name);
            canvas.fill(.{ .x = 145, .y = 51, .w = 1, .h = 64 }, theme.main);
            mono.draw(canvas, 159, 56, "T", theme.highlight);
            mono.draw(canvas, 182, 56, state.timerAction(), theme.highlight);
            mono.draw(canvas, 159, 78, "R", theme.name);
            mono.draw(canvas, 182, 78, "Reset", theme.name);
            if (is_countdown) {
                var minutes: [12]u8 = undefined;
                mono.draw(canvas, 159, 100, "F/X", theme.text);
                mono.draw(canvas, 198, 100, std.fmt.bufPrint(&minutes, "{d} min", .{state.minutes}) catch "", theme.text);
            } else mono.draw(canvas, 159, 100, "Count up", theme.text);
        },
    }
    const strip: Rect = .{ .x = 8, .y = 122, .w = 304, .h = 24 };
    canvas.fill(strip, theme.tile);
    mono.draw(canvas, 14, middle(strip), "V", theme.highlight);
    mono.draw(canvas, 46, middle(strip), "Next view", theme.highlight);
    mono.draw(canvas, 142, middle(strip), state.view.next().label(), theme.highlight);
    if (state.view == .controls) return &.{.{ .key = "fn+space", .action = "modes" }};
    return &.{ .{ .key = "z/c", .action = "move" }, .{ .key = "b", .action = "blank" }, .{ .key = "fn+space", .action = "modes" } };
}

fn macrosMode(keyboard: *const Keyboard, canvas: *Canvas, theme: *const Theme) []const Hint {
    const session = &keyboard.session;
    const library = &keyboard.library;
    const profile = session.profile;
    for ([_]macros.Kind{ .shortcut, .text }, 0..) |kind, index| {
        const rect: Rect = .{ .x = 6 + @as(i32, @intCast(index)) * 154, .y = 23, .w = 152, .h = 20 };
        const color = keyBox(canvas, theme, rect, session.tab == kind);
        mono.draw(canvas, rect.x + 8, middle(rect), if (kind == .shortcut) "Z" else "C", color);
        mono.draw(canvas, rect.x + 32, middle(rect), kind.label(), color);
    }
    const count = library.countOf(session.tab);
    const selected = session.selected();
    const visible: usize = 4;
    const first = if (count <= visible) 0 else @min(selected -| (visible - 1), count - visible);
    for (0..@min(visible, count)) |place| {
        const macro = library.get(session.tab, first + place).?;
        const rect: Rect = .{ .x = 6, .y = 46 + @as(i32, @intCast(place)) * 20, .w = 308, .h = 19 };
        var buffer: [40]u8 = undefined;
        const value = if (macro.kind == .shortcut) macro.shortcut.label(profile, &buffer) else "Text";
        listRow(canvas, theme, rect, macro.name(), value, first + place == selected);
    }
    if (count == 0) mono.draw(canvas, 12, 52, "Nothing saved yet", theme.text);
    const preview_y = 133;
    if (session.typing) |typing| {
        var progress: [32]u8 = undefined;
        const text = std.fmt.bufPrint(&progress, "Typing {d}/{d}", .{ typing.at, typing.len }) catch "";
        mono.draw(canvas, 11, preview_y, text, theme.highlight);
        return &.{.{ .key = "esc", .action = "stop" }};
    }
    if (keyboard.save_problem) |err| {
        var message: [48]u8 = undefined;
        mono.draw(canvas, 11, preview_y, std.fmt.bufPrint(&message, "Not saved: {t}", .{err}) catch "Not saved", theme.highlight);
    } else if (session.show_status) {
        mono.draw(canvas, 11, preview_y, session.status(), theme.highlight);
    } else if (library.get(session.tab, selected)) |macro| {
        var buffer: [48]u8 = undefined;
        switch (macro.kind) {
            .shortcut => {
                mono.draw(canvas, 11, preview_y, "Shortcut", theme.highlight);
                mono.draw(canvas, 99, preview_y, macro.shortcut.label(profile, &buffer), theme.highlight);
            },
            .text => {
                var line: [macros.max_text]u8 = undefined;
                const shown = line[0..macro.text().len];
                // A new line or tab shows as a space in the one-line preview.
                for (shown, macro.text()) |*out, character| out.* = if (character < ' ') ' ' else character;
                mono.draw(canvas, 11, preview_y, fit(shown, 298, &buffer), theme.highlight);
            },
        }
    }
    if (count == 0) return &.{ .{ .key = "z/c", .action = "tab" }, .{ .key = "n", .action = "new" } };
    return &.{ .{ .key = "z/c", .action = "tab" }, .{ .key = "f/x", .action = "pick" }, .{ .key = "ent", .action = "send" }, .{ .key = "e", .action = "edit" } };
}

/// A field of the form. The active one has the prompt and the cursor; the other keeps its value
/// in view.
fn field(canvas: *Canvas, theme: *const Theme, rect: Rect, text: []const u8, is_active: bool) void {
    if (is_active) {
        kit.widgets.drawTextField(canvas, theme, rect, "~$", tail(text, rect.w - 48));
        return;
    }
    canvas.fill(rect, theme.tile);
    var buffer: [48]u8 = undefined;
    mono.draw(canvas, rect.x + 9, middle(rect), fit(text, rect.w - 18, &buffer), theme.name);
}

fn editorScreen(editor: *const Editor, profile: profiles.Profile, canvas: *Canvas, theme: *const Theme) []const Hint {
    const on_name = editor.field == .name;
    switch (editor.kind) {
        .text => {
            mono.draw(canvas, 12, 29, "Name", if (on_name) theme.highlight else theme.text);
            field(canvas, theme, .{ .x = 4, .y = 46, .w = 312, .h = 23 }, editor.name(), on_name);
            mono.draw(canvas, 12, 83, "Text", if (!on_name) theme.highlight else theme.text);
            field(canvas, theme, .{ .x = 4, .y = 99, .w = 312, .h = 23 }, editor.text(), !on_name);
            if (editor.problem) |problem| mono.draw(canvas, 12, 132, problem, theme.highlight);
        },
        .shortcut => {
            mono.draw(canvas, 12, 26, "Name", if (on_name) theme.highlight else theme.text);
            mono.drawRightAligned(canvas, 306, 26, profile.label(), theme.text);
            field(canvas, theme, .{ .x = 4, .y = 42, .w = 312, .h = 22 }, editor.name(), on_name);
            mono.draw(canvas, 12, 71, "Shortcut", if (!on_name) theme.highlight else theme.text);
            mono.drawRightAligned(canvas, 306, 71, "Fixed keys", theme.text);
            const modifiers = editor.shortcut.modifiers;
            const buttons = [_]struct { []const u8, []const u8, bool }{
                .{ "1", "Ctrl", modifiers.ctrl },
                .{ "2", "Shift", modifiers.shift },
                .{ "3", "Alt", modifiers.alt },
                .{ "4", profile.systemKey(), modifiers.system },
            };
            for (buttons, 0..) |button, index| {
                const rect: Rect = .{ .x = 5 + @as(i32, @intCast(index)) * 78, .y = 88, .w = 76, .h = 23 };
                const color = keyBox(canvas, theme, rect, button[2]);
                mono.draw(canvas, rect.x + 5, middle(rect), button[0], color);
                mono.draw(canvas, rect.x + 21, middle(rect), button[1], color);
            }
            var buffer: [48]u8 = undefined;
            const preview = editor.problem orelse if (editor.shortcut.key == .none)
                "Type a key, or 5 for F1 to Right"
            else
                editor.shortcut.label(profile, &buffer);
            mono.draw(canvas, 10, 126, preview, theme.highlight);
        },
    }
    return &.{ .{ .key = "tab", .action = "field" }, .{ .key = "^s", .action = "save" }, .{ .key = "esc", .action = "cancel" } };
}

pub fn screen(keyboard: *const Keyboard, canvas: *Canvas, context: kit.Context) void {
    const theme = context.theme;
    canvas.clear(theme.background);
    kit.wallpaper.drawDots(canvas, theme);
    var title: []const u8 = "keyboard / devices";
    const hints: []const Hint = switch (keyboard.screen) {
        .devices => devices(keyboard, canvas, theme),
        .usb => blk: {
            title = "keyboard / usb";
            waiting(canvas, theme, &.{ "Use the right USB-C port.", "Set the switch to Slave." }, "The hub and Ethernet turn off.", "Waiting for a data cable");
            break :blk &.{.{ .key = "esc", .action = "back" }};
        },
        .pairing => blk: {
            title = "keyboard / pair";
            waiting(canvas, theme, &.{ "Add a Bluetooth device on", "the computer: Qubix.", "The switch stays on Host." }, null, "Waiting for a computer");
            break :blk &.{.{ .key = "esc", .action = "cancel" }};
        },
        .connecting => blk: {
            title = "keyboard / connect";
            waiting(canvas, theme, &.{ keyboard.computerName(), "Bluetooth LE" }, null, "Connecting");
            break :blk &.{.{ .key = "esc", .action = "cancel" }};
        },
        .session => blk: {
            if (keyboard.editor) |*editor| {
                title = if (editor.kind == .text) "macros / text EN" else "macros / shortcut";
                break :blk editorScreen(editor, keyboard.session.profile, canvas, theme);
            }
            if (keyboard.session.modes) |list| {
                title = "keyboard / modes";
                break :blk modesList(list, canvas, theme);
            }
            const mode = keyboard.session.mode;
            title = mode.title();
            if (mode != .macros) sessionHeader(canvas, theme, keyboard, mode == .type, mode != .media);
            break :blk switch (mode) {
                .type => typeMode(keyboard, canvas, theme),
                .mouse => mouseMode(keyboard, canvas, theme),
                .media => mediaMode(keyboard, canvas, theme),
                .slides => slidesMode(keyboard, canvas, theme),
                .macros => macrosMode(keyboard, canvas, theme),
            };
        },
    };
    kit.widgets.drawTitleBar(canvas, theme, title, context.status);
    kit.widgets.drawHintBar(canvas, theme, hints, null);
}
