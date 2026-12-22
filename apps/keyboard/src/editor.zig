//! The macro form: a name, and the text or the shortcut. Tab changes fields, Ctrl+S saves and
//! Esc discards the draft. Name and Text are the kit's text fields, with Pinyin on Ctrl+Space:
//! while a word is spelled, Esc drops the letters first. Nothing typed here reaches the computer.

const std = @import("std");
const kit = @import("kit");
const keys = @import("keys.zig");
const macros = @import("macros.zig");
const profiles = @import("profile.zig");
const Tap = @import("session.zig").Tap;

const Press = keys.Press;
const Shortcut = profiles.Shortcut;

pub const Field = enum { name, value };

pub const Outcome = enum { none, save, cancel };

pub const Editor = struct {
    kind: macros.Kind,
    /// The macro's place among its kind, or null for a new one.
    nth: ?usize = null,
    field: Field = .name,
    name_field: kit.TextField = .init(macros.max_name),
    text_field: kit.TextField = .init(macros.max_text),
    shortcut: Shortcut = .{},
    /// Why the last Ctrl+S didn't save.
    problem: ?[]const u8 = null,

    pub fn initNew(kind: macros.Kind) Editor {
        return .{ .kind = kind };
    }

    /// A draft of a saved macro. The saved one stays as it is until Ctrl+S.
    pub fn initEdit(macro: *const macros.Macro, nth: usize) Editor {
        var editor: Editor = .{ .kind = macro.kind, .nth = nth, .shortcut = macro.shortcut };
        editor.name_field.setText(macro.name());
        editor.text_field.setText(macro.text());
        return editor;
    }

    pub fn name(self: *const Editor) []const u8 {
        return self.name_field.text();
    }

    pub fn text(self: *const Editor) []const u8 {
        return self.text_field.text();
    }

    /// The text field that has the keys, or none while the Shortcut field has them.
    pub fn activeField(self: *Editor) ?*kit.TextField {
        return switch (self.field) {
            .name => &self.name_field,
            .value => if (self.kind == .text) &self.text_field else null,
        };
    }

    pub fn shownField(self: *const Editor) ?*const kit.TextField {
        return @constCast(self).activeField();
    }

    /// Gives a key to the text field that has the keys first. Keys with Fn, such as Fn+Space
    /// for Modes, are never typed.
    pub fn typeKey(self: *Editor, event: kit.KeyEvent) bool {
        if (event.function) return false;
        const field = self.activeField() orelse return false;
        const outcome = field.handleKey(event);
        if (outcome == .changed) self.problem = null;
        return outcome != .ignored;
    }

    /// The macro the form describes, or why it can't be saved.
    pub fn result(self: *const Editor) union(enum) { macro: macros.Macro, problem: []const u8 } {
        const trimmed = std.mem.trim(u8, self.name(), " ");
        if (trimmed.len == 0) return .{ .problem = "It needs a name." };
        return switch (self.kind) {
            .text => if (self.text().len == 0) .{ .problem = "It needs a text." } else .{ .macro = .initText(trimmed, self.text()) },
            .shortcut => if (self.shortcut.press() == null) .{ .problem = "Choose a key." } else .{ .macro = .initShortcut(trimmed, self.shortcut) },
        };
    }

    /// The Shortcut field: 1 to 4 turn modifiers on and off, 5 cycles through special keys,
    /// and any other key becomes the main key. A main key typed with Shift turns Shift on, so
    /// Shift+K records Shift+K. The numbers do the same with Shift or without.
    fn editShortcut(self: *Editor, press: Press) void {
        if (!press.down or press.ctrl or press.alt or press.function) return;
        const modifiers = &self.shortcut.modifiers;
        if (press.character()) |character| {
            if (press.repeat) return;
            if (press.shift and (character < '1' or character > '5')) modifiers.shift = true;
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
        if (profiles.Special.fromNamed(press.key.named)) |special| {
            self.shortcut.key = .{ .special = special };
            if (press.shift) modifiers.shift = true;
        }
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
        if (self.field == .value and self.kind == .shortcut) {
            if (press.down) self.problem = null;
            self.editShortcut(press);
        }
        return .none;
    }

    pub fn tap(self: *Editor, which: Tap) Outcome {
        switch (which) {
            .esc => return .cancel,
            .tab => {
                // An unfinished word stays with its field, never in the next.
                if (self.activeField()) |field| field.leave();
                self.field = if (self.field == .name) .value else .name;
            },
        }
        return .none;
    }
};

/// Types into the form as the app does: the text field first, then the form.
fn typeInto(editor: *Editor, text: []const u8) void {
    for (text) |character| {
        const key: keys.Key = if (character == ' ') .{ .named = .space } else .{ .character = character };
        for ([_]bool{ true, false }) |down| {
            if (!editor.typeKey(.{ .key = key, .down = down })) _ = editor.handle(.{ .key = key, .down = down });
        }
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
    try std.testing.expectEqualStrings("It needs a name.", editor.problem.?);
    typeInto(&editor, "  ");
    try std.testing.expectEqual(Outcome.none, editor.handle(save_keys));
    typeInto(&editor, "X");
    try std.testing.expectEqual(Outcome.none, editor.handle(save_keys));
    try std.testing.expectEqualStrings("It needs a text.", editor.problem.?);
    var shortcut: Editor = .initNew(.shortcut);
    typeInto(&shortcut, "Lock");
    _ = shortcut.tap(.tab);
    _ = shortcut.handle(.{ .key = .{ .character = '4' }, .down = true });
    try std.testing.expectEqual(Outcome.none, shortcut.handle(save_keys));
    try std.testing.expectEqualStrings("Choose a key.", shortcut.problem.?);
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

test "a key typed with Shift records Shift, and Shift doesn't change the numbers" {
    var editor: Editor = .initNew(.shortcut);
    editor.field = .value;
    var buffer: [32]u8 = undefined;
    _ = editor.handle(.{ .key = .{ .character = 'K' }, .down = true, .shift = true });
    try std.testing.expectEqualStrings("Shift+K", editor.shortcut.label(.linux, &buffer));
    // Shift+1 still turns Ctrl on, and Shift stays on.
    _ = editor.handle(.{ .key = .{ .character = '1' }, .down = true, .shift = true });
    try std.testing.expectEqualStrings("Ctrl+Shift+K", editor.shortcut.label(.linux, &buffer));
    _ = editor.handle(.{ .key = .{ .character = '2' }, .down = true, .shift = true });
    try std.testing.expectEqualStrings("Ctrl+K", editor.shortcut.label(.linux, &buffer));
    _ = editor.handle(.{ .key = .{ .named = .f5 }, .down = true, .shift = true });
    try std.testing.expectEqualStrings("Ctrl+Shift+F5", editor.shortcut.label(.linux, &buffer));
    try std.testing.expectEqualStrings("ctrl+shift+f5", editor.shortcut.format(&buffer));
    // A held key repeats nothing.
    _ = editor.handle(.{ .key = .{ .character = '1' }, .down = true, .repeat = true });
    try std.testing.expectEqualStrings("Ctrl+Shift+F5", editor.shortcut.label(.linux, &buffer));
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
    _ = editor.typeKey(.{ .key = .{ .named = .backspace }, .down = true });
    typeInto(&editor, "4");
    try std.testing.expectEqualStrings("Back at 4", editor.text());
    try std.testing.expectEqualStrings("Back at 3", library.get(.text, 2).?.text());
    try std.testing.expectEqual(Outcome.cancel, editor.tap(.esc));
}

test "Ctrl+Space spells a name in Pinyin, Esc drops the letters, and Tab leaves none behind" {
    var editor: Editor = .initNew(.text);
    typeInto(&editor, "A");
    try std.testing.expect(editor.typeKey(.{ .key = .{ .named = .space }, .down = true, .ctrl = true }));
    typeInto(&editor, "nihao");
    try std.testing.expect(editor.name_field.isComposing());
    typeInto(&editor, "1");
    try std.testing.expectEqualStrings("A\u{4f60}\u{597d}", editor.name());
    typeInto(&editor, "ni");
    // Esc belongs to the word being spelled: the form stays.
    try std.testing.expect(editor.typeKey(.{ .key = .{ .named = .esc }, .down = true }));
    try std.testing.expect(!editor.name_field.isComposing());
    typeInto(&editor, "ma");
    _ = editor.tap(.tab);
    try std.testing.expect(!editor.name_field.isComposing());
    try std.testing.expectEqualStrings("A\u{4f60}\u{597d}", editor.name());
    // Fn+Space is never typed, and Ctrl+S is the form's.
    try std.testing.expect(!editor.typeKey(.{ .key = .{ .named = .space }, .down = true, .function = true }));
    try std.testing.expect(!editor.typeKey(.{ .key = .{ .character = 's' }, .down = true, .ctrl = true }));
}

test "the fields hold the bytes a macro keeps" {
    var editor: Editor = .initNew(.text);
    for (0..30) |_| typeInto(&editor, "x");
    try std.testing.expectEqual(macros.max_name, editor.name().len);
    _ = editor.tap(.tab);
    for (0..130) |_| typeInto(&editor, "y");
    try std.testing.expectEqual(macros.max_text, editor.text().len);
}
