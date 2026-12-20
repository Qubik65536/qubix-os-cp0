//! The macro form: a name, and the text or the shortcut. Tab changes fields, Ctrl+S saves and
//! Esc discards the draft. Nothing typed here reaches the computer.

const std = @import("std");
const keys = @import("keys.zig");
const macros = @import("macros.zig");
const profiles = @import("profile.zig");
const Tap = @import("session.zig").Tap;

const Press = keys.Press;
const Shortcut = profiles.Shortcut;

pub const Field = enum { name, value };

pub const Outcome = enum { none, save, cancel };

/// Appends a typed character to a field, or takes the last one away with Backspace.
fn editText(buffer: []u8, length: *usize, press: Press) void {
    if (!press.down or press.ctrl or press.alt or press.function) return;
    if (press.is(.backspace)) {
        length.* -|= 1;
        return;
    }
    const character: u8 = if (press.is(.space)) ' ' else press.character() orelse return;
    if (length.* == buffer.len) return;
    buffer[length.*] = character;
    length.* += 1;
}

pub const Editor = struct {
    kind: macros.Kind,
    /// The macro's place among its kind, or null for a new one.
    nth: ?usize = null,
    field: Field = .name,
    name_buffer: [macros.max_name]u8 = undefined,
    name_len: usize = 0,
    text_buffer: [macros.max_text]u8 = undefined,
    text_len: usize = 0,
    shortcut: Shortcut = .{},
    /// Why the last Ctrl+S didn't save.
    problem: ?[]const u8 = null,

    pub fn initNew(kind: macros.Kind) Editor {
        return .{ .kind = kind };
    }

    /// A draft of a saved macro. The saved one stays as it is until Ctrl+S.
    pub fn initEdit(macro: *const macros.Macro, nth: usize) Editor {
        var editor: Editor = .{ .kind = macro.kind, .nth = nth, .shortcut = macro.shortcut };
        editor.name_len = macro.name().len;
        @memcpy(editor.name_buffer[0..editor.name_len], macro.name());
        editor.text_len = macro.text().len;
        @memcpy(editor.text_buffer[0..editor.text_len], macro.text());
        return editor;
    }

    pub fn name(self: *const Editor) []const u8 {
        return self.name_buffer[0..self.name_len];
    }

    pub fn text(self: *const Editor) []const u8 {
        return self.text_buffer[0..self.text_len];
    }

    /// The macro the form describes, or why it can't be saved.
    pub fn result(self: *const Editor) union(enum) { macro: macros.Macro, problem: []const u8 } {
        const trimmed = std.mem.trim(u8, self.name(), " ");
        if (trimmed.len == 0) return .{ .problem = "Name needed" };
        return switch (self.kind) {
            .text => if (self.text_len == 0) .{ .problem = "Text needed" } else .{ .macro = .initText(trimmed, self.text()) },
            .shortcut => if (self.shortcut.press() == null) .{ .problem = "Choose a key" } else .{ .macro = .initShortcut(trimmed, self.shortcut) },
        };
    }

    /// The Shortcut field: 1 to 4 turn modifiers on and off, 5 cycles through special keys,
    /// and any other key becomes the main key.
    fn editShortcut(self: *Editor, press: Press) void {
        if (!press.down or press.ctrl or press.alt or press.function) return;
        const modifiers = &self.shortcut.modifiers;
        if (press.character()) |character| {
            if (press.repeat) return;
            switch (character) {
                '1' => modifiers.ctrl = !modifiers.ctrl,
                '2' => modifiers.shift = !modifiers.shift,
                '3' => modifiers.alt = !modifiers.alt,
                '4' => modifiers.system = !modifiers.system,
                '5' => {
                    // Computed first: the new value must not be written over the one it reads.
                    const special: profiles.Special = switch (self.shortcut.key) {
                        .special => |current| current.next(),
                        else => .f1,
                    };
                    self.shortcut.key = .{ .special = special };
                },
                else => self.shortcut.key = .{ .character = std.ascii.toLower(character) },
            }
            return;
        }
        if (press.is(.backspace)) {
            self.shortcut.key = .none;
            return;
        }
        if (profiles.Special.fromNamed(press.key.named)) |special| self.shortcut.key = .{ .special = special };
    }

    pub fn handle(self: *Editor, press: Press) Outcome {
        if (press.ctrl and press.isLetter('s')) {
            if (!press.isNew()) return .none;
            switch (self.result()) {
                .macro => return .save,
                .problem => |problem| self.problem = problem,
            }
            return .none;
        }
        if (press.down) self.problem = null;
        switch (self.field) {
            .name => editText(&self.name_buffer, &self.name_len, press),
            .value => switch (self.kind) {
                .text => editText(&self.text_buffer, &self.text_len, press),
                .shortcut => self.editShortcut(press),
            },
        }
        return .none;
    }

    pub fn tap(self: *Editor, which: Tap) Outcome {
        switch (which) {
            .esc => return .cancel,
            .tab => self.field = if (self.field == .name) .value else .name,
        }
        return .none;
    }
};

fn typeInto(editor: *Editor, text: []const u8) void {
    for (text) |character| {
        const key: keys.Key = if (character == ' ') .{ .named = .space } else .{ .character = character };
        _ = editor.handle(.{ .key = key, .down = true });
        _ = editor.handle(.{ .key = key, .down = false });
    }
}

const save_keys: Press = .{ .key = .{ .character = 's' }, .down = true, .ctrl = true };

test "Tab keeps both fields, and Ctrl+S works from either" {
    var editor: Editor = .initNew(.text);
    typeInto(&editor, "Break");
    _ = editor.tap(.tab);
    typeInto(&editor, "Back at 3");
    _ = editor.tap(.tab);
    try std.testing.expectEqual(Field.name, editor.field);
    try std.testing.expectEqualStrings("Break", editor.name());
    try std.testing.expectEqualStrings("Back at 3", editor.text());
    try std.testing.expectEqual(Outcome.save, editor.handle(save_keys));
    _ = editor.tap(.tab);
    try std.testing.expectEqual(Outcome.save, editor.handle(save_keys));
}

test "a name and a text or key are needed" {
    var editor: Editor = .initNew(.text);
    try std.testing.expectEqual(Outcome.none, editor.handle(save_keys));
    try std.testing.expectEqualStrings("Name needed", editor.problem.?);
    typeInto(&editor, "  ");
    try std.testing.expectEqual(Outcome.none, editor.handle(save_keys));
    typeInto(&editor, "X");
    try std.testing.expectEqual(Outcome.none, editor.handle(save_keys));
    try std.testing.expectEqualStrings("Text needed", editor.problem.?);
    var shortcut: Editor = .initNew(.shortcut);
    typeInto(&shortcut, "Lock");
    _ = shortcut.tap(.tab);
    _ = shortcut.handle(.{ .key = .{ .character = '4' }, .down = true });
    try std.testing.expectEqual(Outcome.none, shortcut.handle(save_keys));
    try std.testing.expectEqualStrings("Choose a key", shortcut.problem.?);
}

test "1, 2 and K build Ctrl+Shift+K, and a number again turns a modifier off" {
    var editor: Editor = .initNew(.shortcut);
    editor.field = .value;
    typeInto(&editor, "12K");
    var buffer: [32]u8 = undefined;
    try std.testing.expectEqualStrings("Ctrl+Shift+K", editor.shortcut.label(.linux, &buffer));
    typeInto(&editor, "34");
    try std.testing.expectEqualStrings("Ctrl+Shift+Alt+Cmd+K", editor.shortcut.label(.macos, &buffer));
    typeInto(&editor, "1234");
    try std.testing.expectEqualStrings("K", editor.shortcut.label(.linux, &buffer));
}

test "5 cycles through special keys, and Fn keys choose them at once" {
    var editor: Editor = .initNew(.shortcut);
    editor.field = .value;
    typeInto(&editor, "55555");
    var buffer: [32]u8 = undefined;
    try std.testing.expectEqualStrings("F5", editor.shortcut.label(.linux, &buffer));
    for (0..9) |_| typeInto(&editor, "5");
    try std.testing.expectEqualStrings("Tab", editor.shortcut.label(.linux, &buffer));
    _ = editor.handle(.{ .key = .{ .named = .f11 }, .down = true });
    try std.testing.expectEqualStrings("F11", editor.shortcut.label(.linux, &buffer));
    _ = editor.handle(.{ .key = .{ .named = .backspace }, .down = true });
    try std.testing.expectEqual(profiles.MainKey.none, editor.shortcut.key);
}

test "a literal Ctrl+S is built with 1 and S, and Ctrl+S saves it" {
    var editor: Editor = .initNew(.shortcut);
    typeInto(&editor, "Save");
    _ = editor.tap(.tab);
    typeInto(&editor, "1s");
    try std.testing.expectEqual(Outcome.save, editor.handle(save_keys));
    const macro = editor.result().macro;
    var buffer: [32]u8 = undefined;
    try std.testing.expectEqualStrings("ctrl+s", macro.shortcut.format(&buffer));
}

test "editing leaves the saved macro alone until it is saved" {
    const library = macros.Library.samples();
    var editor: Editor = .initEdit(library.get(.text, 2).?, 2);
    _ = editor.tap(.tab);
    _ = editor.handle(.{ .key = .{ .named = .backspace }, .down = true });
    typeInto(&editor, "4");
    try std.testing.expectEqualStrings("Back at 4", editor.text());
    try std.testing.expectEqualStrings("Back at 3", library.get(.text, 2).?.text());
    try std.testing.expectEqual(Outcome.cancel, editor.tap(.esc));
}
