//! Modifiers: which of Ctrl, Alt, Shift, Sym and Fn came with the last key, and whether it
//! repeats because it is held.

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

    /// Presses and repeats show; a release would turn the lamps off before you could read them.
    pub fn handleKey(self: *Modifiers, event: kit.KeyEvent) Reply {
        if (!event.down) return .stay;
        if (event.is(.esc) and !event.repeat) return .leave;
        self.last = event;
        return .stay;
    }

    pub fn view(self: *const Modifiers, ui: *kit.Ui) void {
        ui.hint("Esc", "Back");
        const event: kit.KeyEvent = self.last orelse .{ .key = .{ .named = .esc }, .down = false };
        const held = if (event.repeat) "  Held" else "";
        const key = if (self.last == null) "Press a key." else switch (event.key) {
            .character => |character| ui.print("Key: {c}{s}", .{ character, held }),
            .named => |named| ui.print("Key: {c}{s}{s}", .{ std.ascii.toUpper(@tagName(named)[0]), @tagName(named)[1..], held }),
        };
        ui.add(ui.column().padding(.small).gap(.large).children(.{
            ui.row().gap(.px(kit.ui.screen_gap)).children(.{
                lamp(ui, "Ctrl", event.ctrl),
                lamp(ui, "Alt", event.alt),
                lamp(ui, "Shift", event.shift),
                lamp(ui, "Sym", event.sym),
                lamp(ui, "Fn", event.function),
            }),
            ui.text(key).color(.name),
            ui.text("Try Ctrl+C, Alt+X, Shift+A, Sym+1 and Fn+Space. Hold one down.").wrap(),
        }));
    }
};

pub const demo = Demo.of(Modifiers, .{
    .info = .{
        .name = "Modifiers",
        .category = .input,
        .kind = .helper,
        .api = &.{"KeyEvent"},
        .terms = &.{ "ctrl", "alt", "shift", "sym", "fn" },
        .use = "Shortcuts such as Ctrl+S check the modifier flags of a key event.",
        .keys = "Press Ctrl+C, Alt+X, Shift+A, Sym+1 and Fn+Space, then hold a key.",
        .result = "Each modifier lights with its key. Shift+A is a capital A, Sym+1 is !. A held key says Held.",
    },
    .file = "modifiers",
});
