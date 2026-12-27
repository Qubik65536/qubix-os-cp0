//! The screens of Keyboard and mouse, built with the kit's Ui after the sketches in the design.
//! The kit draws the bars, lists, tabs and fields; this file draws only the media symbols. Colours
//! come from the roles of the theme only.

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

const Element = kit.ui.Element;
const Hint = kit.widgets.Hint;
const Ui = kit.Ui;

/// Devices shows three destinations at once, Macros five of a tab.
const shown_devices = 3;
const shown_macros = 5;

/// The media keys for the help, as the keyboard prints them: with Fn in Type, alone in Media.
fn mediaHelp(comptime prefix: []const u8) [6]Hint {
    return .{
        .{ .key = prefix ++ "Q", .action = "Play or Pause" },
        .{ .key = prefix ++ "W", .action = "Previous" },
        .{ .key = prefix ++ "E", .action = "Next" },
        .{ .key = prefix ++ "A", .action = "Mute" },
        .{ .key = prefix ++ "S", .action = "Quieter" },
        .{ .key = prefix ++ "D", .action = "Louder" },
    };
}

/// A key of the device on the screen: filled while it is down or was the last one used.
fn keyBox(ui: *Ui, is_active: bool) *Element {
    return ui.row().alignment(.center).justify(.center).gap(.small)
        .background(if (is_active) .main else .tile)
        .color(if (is_active) .text_on_main else .name);
}

/// A line with a label on the left and its value on the right.
fn spread(ui: *Ui, label: *Element, value: *Element) *Element {
    return ui.row().paddingX(.small).alignment(.center).children(.{ label, ui.spacer(), value });
}

/// The computer's name and the transport, above a line.
fn sessionHeader(ui: *Ui, keyboard: *const Keyboard, emphasis: bool, with_line: bool) *Element {
    const header = spread(ui, ui.text(keyboard.computerName()).ellipsis().color(.name), ui.text(keyboard.destination.kind().label()).color(if (emphasis) .highlight else .text));
    if (!with_line) return header;
    return ui.column().paddingBottom(.small).borderBottom(.main).child(header);
}

/// The characters that fit beside "Destination".
const notice_room = 26;

/// The line above the list: what it is, and what happened. A long reason, such as why there is
/// no root, takes two lines.
fn listHeader(ui: *Ui, notice: []const u8) *Element {
    const label = ui.text("Destination");
    if (notice.len <= notice_room) return spread(ui, label, ui.text(notice).color(.highlight));
    return ui.row().paddingX(.small).children(.{ label, ui.spacer(), ui.text(notice).wrap().width(notice_room * kit.mono.measure("0")).color(.highlight) });
}

/// The line at the bottom of a screen, with the room above it.
fn footer(ui: *Ui, content: *Element) *Element {
    return ui.column().grow().justify(.end).child(content);
}

fn devices(keyboard: *const Keyboard, ui: *Ui) []const Hint {
    const notice = keyboard.notice orelse if (keyboard.computersAreUnread()) "The list can't be read, so nothing is saved." else if (keyboard.save_problem != null) "The list isn't saved." else "Choose one.";
    var items: [2 + @import("computers.zig").max_saved]kit.ui.ListItem = undefined;
    const count = keyboard.rowCount();
    for (items[0..count], 0..) |*item, index| {
        const line = rowAt(index);
        item.* = .{ .label = keyboard.rowName(line), .value = switch (line) {
            .usb => "Connect",
            .pair => "Pair",
            .saved => "Reconnect",
        } };
    }
    const line = rowAt(keyboard.selected);
    const info = switch (line) {
        .usb => "Right USB-C / Device Mode",
        .pair => "The switch stays on Host.",
        .saved => "Saved Computer",
    };
    ui.add(.{
        listHeader(ui, notice),
        ui.list(&.{ .selected = keyboard.selected, .rows = shown_devices }, items[0..count], .{ .scroll_bar = true }),
        footer(ui, spread(ui, ui.text(info), ui.text(if (line == .pair) "" else keyboard.profileOf(line).label()))),
    });
    if (line == .pair) return &.{ .{ .key = "F/X", .action = "Select" }, .{ .key = "Ent", .action = "Pair" } };
    if (line == .saved) return &.{ .{ .key = "F/X", .action = "Pick" }, .{ .key = "Ent", .action = "Open" }, .{ .key = "S", .action = "System" }, .{ .key = "D", .action = "Forget" } };
    return &.{ .{ .key = "F/X", .action = "Select" }, .{ .key = "Ent", .action = "Open" }, .{ .key = "S", .action = "System" } };
}

/// Lines of instructions, a warning and a status line, for the screens that wait.
fn waiting(ui: *Ui, lines: []const []const u8, warnings: []const []const u8, status: []const u8) *Element {
    // Five lines leave room for the status only when they stand closer.
    const column = ui.column().gap(if (lines.len + warnings.len > 4) .medium else .large).paddingX(.small).paddingTop(.small);
    for (lines) |line| _ = column.child(ui.text(line).color(.name));
    for (warnings) |line| _ = column.child(ui.text(line).color(.highlight));
    const all = ui.column().grow().gap(.px(kit.ui.screen_gap)).children(.{ column, footer(ui, ui.row().paddingX(.small).child(ui.text(status))) });
    ui.add(all);
    return all;
}

fn typeMode(keyboard: *const Keyboard, ui: *Ui) []const Hint {
    const rows = [_]struct { []const u8, []const u8, bool }{
        .{ "Open the Mode List", "Fn+Space", true },
        .{ "Send Esc to the Computer", "Fn+Esc", false },
        .{ "Return to Devices", "Esc", false },
    };
    const guide = ui.column().gap(.medium).paddingTop(.small);
    for (rows) |line| _ = guide.child(spread(ui, ui.text(line[0]), ui.text(line[1]).color(if (line[2]) .highlight else .name)));
    const status = keyboard.session.status();
    ui.add(.{ sessionHeader(ui, keyboard, true, true), guide, footer(ui, ui.row().paddingX(.small).child(ui.text(if (status.len == 0) "Ready" else status).ellipsis().color(.highlight))) });
    ui.help(&mediaHelp("Fn+"));
    return &.{ .{ .key = "Fn+Space", .action = "Modes" }, .{ .key = "Fn+Esc", .action = "Send" }, .{ .key = "Esc", .action = "Back" } };
}

fn modesList(list: sessions.ModesList, ui: *Ui) []const Hint {
    var items: [std.enums.values(sessions.Mode).len]kit.ui.ListItem = undefined;
    for (&items, std.enums.values(sessions.Mode), 1..) |*item, mode, number| {
        item.* = .{ .label = ui.print("{d}  {s}", .{ number, mode.label() }), .value = mode.summary() };
    }
    ui.add(ui.list(&.{ .selected = @backingInt(list.selected) }, &items, .{}));
    ui.help(&.{ .{ .key = "F/X", .action = "Select" }, .{ .key = "Ent", .action = "Open" } });
    return &.{ .{ .key = "1-5", .action = "Open" }, .{ .key = "Esc", .action = "Back" } };
}

fn mouseMode(keyboard: *const Keyboard, ui: *Ui) []const Hint {
    const state = &keyboard.session.mouse;
    const key = struct {
        fn of(inner: *Ui, held: bool, letter: []const u8) *Element {
            return keyBox(inner, held).size(30, 24).child(inner.text(letter));
        }
    }.of;
    // F above X, between Z and C, as they are printed on the keys.
    const pad = ui.column().gap(.tiny).children(.{
        ui.row().gap(.tiny).children(.{ ui.box().size(30, 24), key(ui, state.isHeld(.up), "F") }),
        ui.row().gap(.tiny).children(.{ key(ui, state.isHeld(.left), "Z"), key(ui, state.isHeld(.down), "X"), key(ui, state.isHeld(.right), "C") }),
    });
    const guide = ui.column().grow().gap(.medium).children(.{
        ui.row().color(.name).children(.{ ui.text("Space / Enter"), ui.spacer(), ui.text("Left") }),
        ui.row().children(.{ ui.text("Bksp / P"), ui.spacer(), ui.text("Right / Mid") }),
        ui.row().children(.{ ui.text("R / V"), ui.spacer(), ui.text("Scroll Up/Down") }),
    });
    const strip = if (state.drag) |source| keyBox(ui, true).justify(.start).children(.{
        ui.text("Dragging"),
        ui.text(switch (source) {
            .d => "Press D to drop.",
            .space => "Release Space to drop.",
            .enter => "Release Enter to drop.",
        }),
    }) else keyBox(ui, false).justify(.start).color(.highlight).children(.{ ui.text("Drag"), ui.text("Hold Space or tap D.") });
    ui.add(.{
        sessionHeader(ui, keyboard, false, true),
        ui.row().gap(.large).paddingX(.small).children(.{ pad, guide }),
        footer(ui, strip.height(kit.ui.row_height).gap(.large).paddingX(.medium)),
    });
    ui.help(&.{
        .{ .key = "FXZC", .action = "Move" },
        .{ .key = "Spc/Ent", .action = "Left Button" },
        .{ .key = "Bksp", .action = "Right Button" },
        .{ .key = "P", .action = "Middle Button" },
        .{ .key = "D", .action = "Drag or Drop" },
        .{ .key = "R/V", .action = "Scroll" },
    });
    return &.{.{ .key = "Fn+Space", .action = "Modes" }};
}

fn triangle(canvas: *kit.Canvas, x: f32, y: f32, pointing_right: bool, color: kit.Color) void {
    const tip: f32 = if (pointing_right) x + 6 else x;
    const back: f32 = if (pointing_right) x else x + 6;
    canvas.fillPolygon(&.{ .{ back, y }, .{ tip, y + 5 }, .{ back, y + 10 } }, color);
}

fn speaker(canvas: *kit.Canvas, x: i32, y: i32, color: kit.Color) void {
    canvas.fill(.{ .x = x, .y = y + 3, .w = 3, .h = 4 }, color);
    const left: f32 = @floatFromInt(x + 3);
    const top: f32 = @floatFromInt(y);
    canvas.fillPolygon(&.{ .{ left, top + 3 }, .{ left + 4, top }, .{ left + 4, top + 10 }, .{ left, top + 7 } }, color);
}

/// A media symbol as the keys print it, in the highlight, or on the main colour when it was sent.
const Symbol = struct { media: hid.Media, sent: bool };

/// The orange symbols printed on Q, W, E, A, S and D, 15 by 10 pixels.
fn drawSymbol(symbol: Symbol, canvas: *kit.Canvas, rect: kit.Rect, theme: *const kit.Theme) void {
    const color = if (symbol.sent) theme.text_on_main else theme.highlight;
    const x = rect.x;
    const y = rect.y;
    const fx: f32 = @floatFromInt(x);
    const fy: f32 = @floatFromInt(y);
    switch (symbol.media) {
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

fn mediaMode(keyboard: *const Keyboard, ui: *Ui) []const Hint {
    const layout = [2][3]struct { hid.Media, []const u8 }{
        .{ .{ .play_pause, "Q" }, .{ .previous, "W" }, .{ .next, "E" } },
        .{ .{ .mute, "A" }, .{ .quieter, "S" }, .{ .louder, "D" } },
    };
    const last = keyboard.session.media_last;
    const keys = ui.column().gap(.small);
    for (layout) |line| {
        const row = ui.row().gap(.small);
        for (line) |key| {
            const sent = last == key[0];
            _ = row.child(keyBox(ui, sent).grow().height(35).gap(.large).children(.{
                ui.paint(Symbol{ .media = key[0], .sent = sent }, drawSymbol).size(15, 10),
                ui.text(key[1]),
            }));
        }
        _ = keys.child(row);
    }
    ui.help(&mediaHelp(""));
    const status = if (last) |media| ui.print("Sent {s}", .{media.label()}) else "Ready";
    ui.add(.{ sessionHeader(ui, keyboard, false, false), keys, footer(ui, ui.row().paddingX(.small).child(ui.text(status).color(.highlight))) });
    return &.{.{ .key = "Fn+Space", .action = "Modes" }};
}

fn slidesMode(keyboard: *const Keyboard, ui: *Ui) []const Hint {
    const state = &keyboard.session.slides;
    const body: *Element = switch (state.view) {
        .controls => body: {
            const tiles = [_]struct { []const u8, []const u8, slides.Command }{
                .{ "Z", "Previous", .previous },
                .{ "C", "Next", .next },
                .{ "B", "Blank", .blank },
            };
            const row = ui.row().gap(.px(kit.ui.screen_gap)).grow();
            for (tiles) |tile| {
                const is_last = state.last == tile[2];
                _ = row.child(keyBox(ui, is_last).grow().fillHeight().gap(.large).children(.{
                    ui.text(tile[0]).color(if (is_last) .text_on_main else .highlight),
                    ui.text(tile[1]),
                }));
            }
            break :body ui.column().grow().paddingY(.small).child(row);
        },
        .elapsed, .countdown => body: {
            const is_countdown = state.view == .countdown;
            const left = state.countdown();
            const is_over = is_countdown and left.overtime;
            var buffer: [12]u8 = undefined;
            const time = if (is_countdown) slides.formatClock(left.ms, !left.overtime, &buffer) else slides.formatClock(state.elapsed_ms, false, &buffer);
            const length = if (is_countdown) ui.print("{d} min", .{state.minutes}) else "Count Up";
            break :body ui.row().grow().gap(.large).paddingX(.small).paddingY(.small).children(.{
                ui.column().width(kit.clock.measure("00:00")).gap(.large).children(.{
                    ui.text(if (is_countdown) state.countdownLabel() else "Elapsed").color(if (is_over) .highlight else .text),
                    ui.text(ui.keepBytes(time)).font(.clock).color(if (is_over) .highlight else .name),
                }),
                ui.box().width(1).fillHeight().background(.main),
                ui.column().gap(.medium).children(.{
                    ui.row().gap(.large).color(.highlight).children(.{ ui.text("T").width(kit.mono.measure("F/X")), ui.text(state.timerAction()) }),
                    ui.row().gap(.large).color(.name).children(.{ ui.text("R").width(kit.mono.measure("F/X")), ui.text("Reset") }),
                    ui.row().gap(.large).children(.{ ui.text(if (is_countdown) "F/X" else "").width(kit.mono.measure("F/X")), ui.text(length) }),
                }),
            });
        },
    };
    const strip = ui.row().height(kit.ui.row_height).alignment(.center).gap(.large).paddingX(.medium).background(.tile).color(.highlight)
        .children(.{ ui.text("V"), ui.text("Next View"), ui.spacer(), ui.text(state.view.next().label()) });
    ui.add(.{ sessionHeader(ui, keyboard, false, true), body, strip });
    ui.help(&.{.{ .key = "V", .action = "Next View" }});
    if (state.view == .controls) {
        ui.help(&.{ .{ .key = "Z/C", .action = "Previous or Next" }, .{ .key = "B", .action = "Blank" } });
        return &.{.{ .key = "Fn+Space", .action = "Modes" }};
    }
    ui.help(&.{ .{ .key = "T", .action = if (state.running) "Pause" else "Start" }, .{ .key = "R", .action = "Reset" } });
    if (state.view == .countdown) ui.help(&.{.{ .key = "F/X", .action = "Minutes" }});
    return &.{ .{ .key = "Z/C", .action = "Move" }, .{ .key = "B", .action = "Blank" }, .{ .key = "Fn+Space", .action = "Modes" } };
}

/// The line under the list: progress while typing, a failed save, what was sent, or a preview of
/// the selected macro.
fn macroPreview(keyboard: *const Keyboard, ui: *Ui) *Element {
    const session = &keyboard.session;
    if (session.typing) |*typing| {
        const done, const total = typing.progress();
        return ui.textf("Typing {d}/{d}", .{ done, total });
    }
    // An empty list has it above already.
    if (keyboard.macrosAreUnread()) return ui.text(if (keyboard.library.count > 0) "Not saved. The macros can't be read." else "");
    if (keyboard.save_problem) |err| return ui.textf("It isn't saved: {t}.", .{err});
    if (session.show_status) return ui.text(session.status());
    const macro = keyboard.library.get(session.tab, session.selected()) orelse return ui.text("");
    switch (macro.kind) {
        .shortcut => {
            var buffer: [48]u8 = undefined;
            return ui.row().gap(.large).children(.{ ui.text("Shortcut"), ui.text(ui.keepBytes(macro.shortcut.label(session.profile, &buffer))) });
        },
        .text => {
            // A new line or tab shows as a space in the one-line preview.
            var line: [macros.max_text]u8 = undefined;
            const shown = line[0..macro.text().len];
            for (shown, macro.text()) |*out, character| out.* = if (character < ' ') ' ' else character;
            const preview = ui.text(ui.keepBytes(shown)).ellipsis();
            // Before Enter sends it, not after.
            var buffer: [sessions.missing_size]u8 = undefined;
            const missing = profiles.missingIn(macro.text(), &buffer);
            if (missing.len == 0) return preview;
            return ui.row().grow().gap(.large).children(.{ preview.grow(), ui.textf("Skips {s}", .{missing}) });
        },
    }
}

fn macrosMode(keyboard: *const Keyboard, ui: *Ui) []const Hint {
    const session = &keyboard.session;
    const library = &keyboard.library;
    var items: [macros.max_macros]kit.ui.ListItem = undefined;
    const count = library.countOf(session.tab);
    for (items[0..count], 0..) |*item, nth| {
        const macro = library.get(session.tab, nth).?;
        var buffer: [40]u8 = undefined;
        item.* = .{ .label = macro.name(), .value = if (macro.kind == .shortcut) ui.keepBytes(macro.shortcut.label(session.profile, &buffer)) else "Text" };
    }
    const list = if (keyboard.macrosAreUnread() and library.count == 0)
        ui.emptyState("The macros can't be read.", .{ .detail = "Their file stays as it is. New ones last until you quit." })
    else if (count == 0)
        ui.emptyState("Nothing is saved yet.", .{ .detail = "N adds one." })
    else
        ui.list(&.{ .selected = session.selected(), .rows = shown_macros }, items[0..count], .{ .compact = true, .scroll_bar = true });
    ui.add(.{
        ui.tabs(&.{ .selected = @backingInt(session.tab) }, &.{ "Z  Shortcuts", "C  Text" }, .{ .style = .segmented }),
        list,
        footer(ui, ui.row().paddingX(.small).child(macroPreview(keyboard, ui).ellipsis().color(.highlight))),
    });
    ui.help(&.{.{ .key = "Fn+Space", .action = "Modes" }});
    if (session.typing != null) return &.{.{ .key = "Esc", .action = "Stop" }};
    if (count > 0) ui.help(&.{.{ .key = "N", .action = "New" }});
    if (count == 0) return &.{ .{ .key = "Z/C", .action = "Tab" }, .{ .key = "N", .action = "New" } };
    return &.{ .{ .key = "Z/C", .action = "Tab" }, .{ .key = "F/X", .action = "Pick" }, .{ .key = "Ent", .action = "Send" }, .{ .key = "E", .action = "Edit" } };
}

/// A field of the form. The active one is the kit's text field, with the cursor and the input
/// language; the other keeps its value in view.
fn formField(ui: *Ui, field: *const kit.TextField, is_active: bool) *Element {
    if (is_active) return ui.input(field, "~$");
    return ui.row().height(kit.ui.field_height).alignment(.center).paddingX(.medium).background(.tile)
        .child(ui.text(field.text()).ellipsis().color(.name));
}

/// A field's label, in the highlight while the field has the keys, with a note at its right.
fn formLabel(ui: *Ui, label: []const u8, is_active: bool, note: []const u8) *Element {
    return spread(ui, ui.text(label).color(if (is_active) .highlight else .text), ui.text(note));
}

/// Names what a US keyboard can't type, while the text can still be changed.
fn textNote(editor: *const Editor, ui: *Ui) []const u8 {
    var buffer: [sessions.missing_size]u8 = undefined;
    const missing = profiles.missingIn(editor.text(), &buffer);
    return if (missing.len > 0) ui.print("A US keyboard can't type {s}.", .{missing}) else "";
}

fn editorScreen(editor: *const Editor, profile: profiles.Profile, ui: *Ui) []const Hint {
    const on_name = editor.field == .name;
    switch (editor.kind) {
        .text => ui.add(.{
            formLabel(ui, "Name", on_name, ""),
            formField(ui, &editor.name_field, on_name),
            formLabel(ui, "Text", !on_name, ""),
            formField(ui, &editor.text_field, !on_name),
            footer(ui, ui.row().paddingX(.small).child(ui.text(editor.problem orelse textNote(editor, ui)).color(.highlight))),
        }),
        .shortcut => {
            const modifiers = editor.shortcut.modifiers;
            const buttons = [_]struct { []const u8, []const u8, bool }{
                .{ "1", "Ctrl", modifiers.ctrl },
                .{ "2", "Shift", modifiers.shift },
                .{ "3", "Alt", modifiers.alt },
                .{ "4", profile.systemKey(), modifiers.system },
            };
            const row = ui.row().gap(.px(kit.ui.screen_gap));
            for (buttons) |button| _ = row.child(keyBox(ui, button[2] and !on_name).grow().height(kit.ui.field_height).justify(.start).paddingX(.small).gap(.medium).children(.{ ui.text(button[0]), ui.text(button[1]) }));
            var buffer: [48]u8 = undefined;
            const preview = editor.problem orelse if (editor.shortcut.key == .none)
                "Type a key, or 5 for F1 to Right."
            else
                ui.keepBytes(editor.shortcut.label(profile, &buffer));
            ui.add(.{
                formLabel(ui, "Name", on_name, profile.label()),
                formField(ui, &editor.name_field, on_name),
                formLabel(ui, "Shortcut", !on_name, "Fixed Keys"),
                row,
                // The combination right below the modifiers that make it.
                ui.row().paddingX(.small).paddingTop(.small).child(ui.text(preview).color(.highlight)),
            });
        },
    }
    if (on_name or editor.kind == .text) {
        ui.help(&.{.{ .key = "Ctrl+Spc", .action = "Input Language" }});
    } else ui.help(&.{
        .{ .key = "1-4", .action = "Modifier Keys" },
        .{ .key = "5", .action = "Special Key" },
        .{ .key = "Bksp", .action = "Clear the Key" },
    });
    return &.{ .{ .key = "Tab", .action = "Field" }, .{ .key = "Ctrl+S", .action = "Save" }, .{ .key = "Esc", .action = "Cancel" } };
}

/// What to do about a phone that knows this device from Music: it lists the keyboard only after both
/// have forgotten each other.
fn classicHelp(keyboard: *const Keyboard, name: []const u8, status: []const u8, ui: *Ui) void {
    _ = waiting(ui, &.{ name, "is connected for Music only.", "Forget the pairing on both sides,", "then pair Keyboard first:" }, &.{ui.keepBytes(keyboard.out.transport.ownName().get())}, status);
}

pub fn view(keyboard: *const Keyboard, ui: *Ui) void {
    var title: []const u8 = "Keyboard / Devices";
    const hints: []const Hint = switch (keyboard.screen) {
        .devices => devices(keyboard, ui),
        .usb => blk: {
            title = "Keyboard / USB";
            const body = waiting(ui, &.{ "Use the right USB-C port.", "Set the switch to Slave." }, &.{ "The hub and Ethernet turn off.", "USB, with ADB, drops for a moment." }, if (keyboard.password.isOpen()) "" else if (keyboard.out.transport.isSettingUp()) "Setting Up USB" else "Waiting for a Data Cable");
            if (keyboard.password.isOpen()) {
                keyboard.password.show(ui, body);
                break :blk &.{};
            }
            break :blk &.{.{ .key = "Esc", .action = "Back" }};
        },
        .pairing => blk: {
            title = "Keyboard / Pair";
            const status = if (keyboard.out.transport.passkey()) |code|
                ui.print("Type {d:0>3} {d:0>3} on the computer.", .{ code / 1000 % 1000, code % 1000 })
            else
                "Waiting for a Computer";
            if (keyboard.out.transport.classicName()) |name| classicHelp(keyboard, name, status, ui) else _ = waiting(ui, &.{ "Within 3 minutes, add a Bluetooth", "device on the computer or phone:" }, &.{ ui.keepBytes(keyboard.out.transport.ownName().get()), "It may show without \"Keyboard\".", "Music and Keyboard pair separately." }, status);
            break :blk &.{.{ .key = "Esc", .action = "Cancel" }};
        },
        .connecting => blk: {
            title = "Keyboard / Connect";
            const status = "Connecting with Bluetooth LE";
            if (keyboard.out.transport.classicName()) |name| classicHelp(keyboard, name, status, ui) else _ = waiting(ui, &.{ keyboard.computerName(), "It connects by itself. If it doesn't,", "choose this in its Bluetooth settings:" }, &.{ui.keepBytes(keyboard.out.transport.ownName().get())}, status);
            break :blk &.{.{ .key = "Esc", .action = "Cancel" }};
        },
        .session => blk: {
            if (keyboard.editor) |*editor| {
                // The language of the field that has the keys, as every text field shows it.
                const kind = if (editor.kind == .text) "Text" else "Shortcut";
                title = if (editor.shownField()) |field| ui.print("Macros / {s} {s}", .{ kind, field.language().label() }) else ui.print("Macros / {s}", .{kind});
                break :blk editorScreen(editor, keyboard.session.profile, ui);
            }
            if (keyboard.session.modes) |list| {
                title = "Keyboard / Modes";
                break :blk modesList(list, ui);
            }
            const mode = keyboard.session.mode;
            title = mode.title();
            break :blk switch (mode) {
                .type => typeMode(keyboard, ui),
                .mouse => mouseMode(keyboard, ui),
                .media => mediaMode(keyboard, ui),
                .slides => slidesMode(keyboard, ui),
                .macros => macrosMode(keyboard, ui),
            };
        },
    };
    ui.title(title);
    if (keyboard.dialog) |*dialog| return ui.confirmation(&dialog.box);
    ui.hints(hints);
}
