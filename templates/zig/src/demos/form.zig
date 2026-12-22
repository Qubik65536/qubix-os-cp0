//! Form: two fields and a save, with validation that keeps the last good value.

const std = @import("std");
const kit = @import("kit");
const Demo = @import("../demo.zig").Demo;
const Reply = @import("../demo.zig").Reply;

const Field = enum { name, quantity, save };

fn filled(limit: usize, text: []const u8) kit.TextField {
    var field: kit.TextField = .init(limit);
    field.setText(text);
    return field;
}

/// The focus moved forward by some fields, past the last to the first.
fn moved(focus: Field, by: u8) Field {
    return @fromBackingInt(@intCast((@as(u8, @backingInt(focus)) + by) % 3));
}

/// A label and its field: a text field with the focus, its text without.
fn line(ui: *kit.Ui, label: []const u8, width: i32, field: *const kit.TextField, focused: bool) *kit.ui.Element {
    return ui.row().height(kit.ui.field_height).alignment(.center).gap(.large).paddingLeft(.small).children(.{
        ui.text(label).width(width).color(if (focused) .highlight else .text),
        if (focused) ui.input(field, ">") else ui.text(field.text()).color(.name).paddingLeft(.medium),
    });
}

const Form = struct {
    name: kit.TextField = filled(16, "Washers"),
    quantity: kit.TextField = filled(5, "12"),
    focus: Field = .name,
    saved: u32 = 12,
    message: []const u8 = "",

    /// The text field with the focus, if the focus is on one.
    fn field(self: *Form) ?*kit.TextField {
        return switch (self.focus) {
            .name => &self.name,
            .quantity => &self.quantity,
            .save => null,
        };
    }

    /// A field that loses the focus drops a word being spelled, so it can't reach the next.
    fn moveFocus(self: *Form, by: u8) void {
        if (self.field()) |left| left.leave();
        self.focus = moved(self.focus, by);
    }

    fn save(self: *Form) void {
        const value = std.fmt.parseInt(u32, self.quantity.text(), 10) catch {
            self.message = "Quantity must be a whole number. The last one is kept.";
            return;
        };
        if (self.name.text().len == 0) {
            self.message = "A part needs a name.";
            return;
        }
        self.saved = value;
        self.message = "Saved.";
    }

    /// The focused field gets every key first, releases too, as in the catalogue's search: it
    /// types Space, and Ctrl+Space switches it to Pinyin. Moving the focus repeats while a key
    /// is held; Enter and Esc act once for each press.
    pub fn handleKey(self: *Form, event: kit.KeyEvent) Reply {
        if (self.field()) |typing| switch (typing.handleKey(event)) {
            .changed => {
                self.message = "";
                return .stay;
            },
            .used => return .stay,
            .ignored => {},
        };
        if (!event.down) return .stay;
        if (event.is(.tab) or event.is(.down)) {
            self.moveFocus(1);
        } else if (event.is(.up)) {
            self.moveFocus(2);
        } else if (event.repeat) {
            return .stay;
        } else if (event.is(.esc)) {
            return .leave;
        } else if (event.is(.enter)) {
            if (self.focus == .save) self.save() else self.moveFocus(1);
        }
        return .stay;
    }

    pub fn view(self: *const Form, ui: *kit.Ui) void {
        ui.hints(&.{
            .{ .key = "Tab", .action = "Field" },
            .{ .key = "Ent", .action = "Next or Save" },
            .{ .key = "Esc", .action = "Back" },
        });
        const width = kit.mono.measure("Quantity");
        ui.add(.{
            line(ui, "Part", width, &self.name, self.focus == .name),
            line(ui, "Quantity", width, &self.quantity, self.focus == .quantity),
            ui.listRow(.{ .label = "Save" }, self.focus == .save),
            ui.column().paddingX(.small).gap(.small).children(.{
                ui.textf("Stored: {d}", .{self.saved}),
                ui.text(self.message).wrap().color(.name),
            }),
        });
    }
};

/// A press and its release, as the keyboard sends them.
fn tap(form: *Form, event: kit.KeyEvent) Reply {
    const reply = form.handleKey(event);
    var release = event;
    release.down = false;
    _ = form.handleKey(release);
    return reply;
}

test "a field types Space, switches language and keeps Esc while a word is spelled" {
    var form: Form = .{};
    const ctrl_space: kit.KeyEvent = .{ .key = .{ .named = .space }, .down = true, .ctrl = true };
    const esc: kit.KeyEvent = .{ .key = .{ .named = .esc }, .down = true };
    _ = tap(&form, .{ .key = .{ .named = .space }, .down = true });
    try std.testing.expectEqualStrings("Washers ", form.name.text());
    _ = tap(&form, ctrl_space);
    _ = tap(&form, .{ .key = .{ .character = 'n' }, .down = true });
    try std.testing.expect(form.name.isComposing());
    try std.testing.expectEqual(Reply.stay, tap(&form, esc));
    try std.testing.expect(!form.name.isComposing());
    try std.testing.expectEqualStrings("Washers ", form.name.text());
    // Two taps of Ctrl+Space bring English back, and the next Esc leaves.
    _ = tap(&form, ctrl_space);
    try std.testing.expectEqual(kit.InputLanguage.english, form.name.language());
    try std.testing.expectEqual(Reply.leave, tap(&form, esc));
}

pub const demo = Demo.of(Form, .{
    .info = .{
        .name = "Form",
        .category = .recipes,
        .kind = .recipe,
        .api = &.{ "TextField", "ui.input", "ui.listRow" },
        .terms = &.{ "validation", "fields", "tab", "save" },
        .use = "Fill several fields, with Tab between them and checks before saving.",
        .keys = "Tab to Quantity, type x, then Save with Enter. Fix it and save again. Ctrl+Space types Pinyin.",
        .result = "An invalid quantity is refused and the stored value stays.",
    },
    .file = "form",
});
