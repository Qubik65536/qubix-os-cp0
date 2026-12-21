//! Colour picker: chooses a colour role, never a literal colour.

const kit = @import("kit");
const Demo = @import("../demo.zig").Demo;
const Reply = @import("../demo.zig").Reply;
const control = @import("../control.zig");

const roles = [_]kit.Role{ .main, .highlight, .icon, .name };
const sample = "Aa";

/// A role's colour, framed when it is the chosen one. Contrast shows text in the background
/// colour on it; otherwise an empty box of the same size keeps every swatch one size.
fn swatch(ui: *kit.Ui, role: kit.Role, contrast: bool, chosen: bool) *kit.ui.Element {
    const inside = if (contrast) ui.text(sample).color(.background) else ui.box().size(kit.mono.measure(sample), kit.mono.lineHeight());
    const frame = ui.row().padding(.tiny).child(ui.row().paddingX(.large).paddingY(.medium).background(role).child(inside));
    return if (chosen) frame.border(.name) else frame;
}

const ColourPicker = struct {
    control: control.Control(enum { normal, contrast, disabled }) = .{},
    chosen: kit.TabsState = .{},

    pub fn handleKey(self: *ColourPicker, event: kit.KeyEvent) Reply {
        if (self.control.handleKey(event)) |reply| return reply;
        if (control.step(event) == 0 or self.control.refused()) return .stay;
        _ = self.chosen.handleKey(event, roles.len);
        self.control.result = @tagName(roles[self.chosen.selected]);
        return .stay;
    }

    pub fn view(self: *const ColourPicker, ui: *kit.Ui) void {
        const swatches = ui.row().gap(.small);
        for (roles, 0..) |role, index| _ = swatches.child(swatch(ui, role, self.control.state() == .contrast, index == self.chosen.selected));
        self.control.view(ui, &.{.{ .key = "z/c", .action = "choose" }}, ui.column().gap(.medium).disabled(self.control.disabled()).children(.{
            swatches,
            ui.text(@tagName(roles[self.chosen.selected])).color(.name),
        }));
    }
};

pub const demo = Demo.of(ColourPicker, .{
    .info = .{
        .name = "Colour picker",
        .category = .fields,
        .kind = .recipe,
        .api = &.{ "Role", "TabsState" },
        .terms = &.{ "color picker", "colour role", "accent", "swatch" },
        .use = "Let someone pick a theme colour by its role name.",
        .keys = "Z/C chooses a role.",
        .result = "The role name names the choice, so it survives a theme change.",
    },
    .file = "colour_picker",
});
