//! Modifiers: which of Ctrl and Alt came with the last key. Shift arrives as capitals.

const std = @import("std");
const kit = @import("kit");
const Demo = @import("../demo.zig").Demo;
const Reply = @import("../demo.zig").Reply;

/// A lamp: filled while on, framed while off, as the parts of a segmented control.
fn lamp(ui: *kit.Ui, label: []const u8, on: bool) *kit.ui.Element {
    const part = ui.row().grow().height(kit.ui.row_height).center().child(ui.text(label));
    return if (on) part.background(.main).color(.text_on_main) else part.border(.main);
}

const Modifiers = struct {
    last: ?kit.KeyEvent = null,

    pub fn handleKey(self: *Modifiers, event: kit.KeyEvent) Reply {
        if (!event.down) return .stay;
        if (event.is(.esc)) return .leave;
        self.last = event;
        return .stay;
    }

    pub fn view(self: *const Modifiers, ui: *kit.Ui) void {
        ui.hint("esc", "back");
        const key, const ctrl, const alt, const capital = if (self.last) |event| .{
            switch (event.key) {
                .character => |character| ui.print("key: {c}", .{character}),
                .named => |named| ui.print("key: {t}", .{named}),
            },
            event.ctrl,
            event.alt,
            event.key == .character and std.ascii.isUpper(event.key.character),
        } else .{ "press a key", false, false, false };
        ui.add(ui.column().padding(.small).gap(.large).children(.{
            ui.row().gap(.px(kit.ui.screen_gap)).children(.{ lamp(ui, "ctrl", ctrl), lamp(ui, "alt", alt), lamp(ui, "capital", capital) }),
            ui.text(key).color(.name),
            ui.text("Try Ctrl+C, Alt+X and Shift+A.").wrap(),
        }));
    }
};

pub const demo = Demo.of(Modifiers, .{
    .info = .{
        .name = "Modifiers",
        .category = .input,
        .terms = &.{ "ctrl", "alt", "shift", "KeyEvent" },
        .use = "Shortcuts such as Ctrl+S check the modifier flags of a key event.",
        .keys = "Press Ctrl+C, then Alt+X, then Shift+A.",
        .result = "Ctrl and Alt light up. Shift has no flag: the character is a capital.",
    },
    .file = "modifiers",
});
