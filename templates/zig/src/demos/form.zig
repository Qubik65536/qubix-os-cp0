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

    fn save(self: *Form) void {
        const value = std.fmt.parseInt(u32, self.quantity.text(), 10) catch {
            self.message = "Quantity must be a whole number. Kept the last one.";
            return;
        };
        if (self.name.text().len == 0) {
            self.message = "A part needs a name.";
            return;
        }
        self.saved = value;
        self.message = "Saved.";
    }

    pub fn handleKey(self: *Form, event: kit.KeyEvent) Reply {
        if (!event.down) return .stay;
        if (event.is(.esc)) return .leave;
        if (event.is(.tab) or event.is(.down)) {
            self.focus = moved(self.focus, 1);
            return .stay;
        }
        if (event.is(.up)) {
            self.focus = moved(self.focus, 2);
            return .stay;
        }
        if (event.is(.enter)) {
            if (self.focus == .save) self.save() else self.focus = moved(self.focus, 1);
            return .stay;
        }
        // The fields take characters, even with Alt, and Backspace.
        const field: ?*kit.TextField = switch (self.focus) {
            .name => &self.name,
            .quantity => &self.quantity,
            .save => null,
        };
        if (field) |typing| if ((event.key == .character and !event.ctrl) or event.is(.backspace)) {
            var plain = event;
            plain.alt = false;
            _ = typing.handleKey(plain);
        };
        self.message = "";
        return .stay;
    }

    pub fn view(self: *const Form, ui: *kit.Ui) void {
        ui.hints(&.{
            .{ .key = "tab", .action = "field" },
            .{ .key = "ent", .action = "next or save" },
            .{ .key = "esc", .action = "back" },
        });
        const width = kit.mono.measure("Quantity");
        ui.add(.{
            line(ui, "Part", width, &self.name, self.focus == .name),
            line(ui, "Quantity", width, &self.quantity, self.focus == .quantity),
            ui.listRow(.{ .label = "Save" }, self.focus == .save),
            ui.column().paddingX(.small).gap(.small).children(.{
                ui.textf("stored: {d}", .{self.saved}),
                ui.text(self.message).wrap().color(.name),
            }),
        });
    }
};

pub const demo = Demo.of(Form, .{
    .info = .{
        .name = "Form",
        .category = .recipes,
        .terms = &.{ "validation", "fields", "tab", "save" },
        .use = "Several fields, Tab between them, and checks before saving.",
        .keys = "Tab to Quantity, type x, then Save with Enter. Fix it and save again.",
        .result = "An invalid quantity is refused and the stored value stays.",
    },
    .file = "form",
});
