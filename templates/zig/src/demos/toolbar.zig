//! Toolbar: a row of actions. Z/C moves, Enter applies, and active styles stay marked.

const kit = @import("kit");
const Demo = @import("../demo.zig").Demo;
const Reply = @import("../demo.zig").Reply;
const control = @import("../control.zig");

const tools = [_][]const u8{ "Bold", "Italic", "Code" };

/// A tool: filled while its style applies, framed while it has the focus, so both show at once.
/// Disabled, it is filled as none applies, as a disabled switch is.
fn tool(ui: *kit.Ui, label: []const u8, active: bool, focused: bool, disabled: bool) *kit.ui.Element {
    const box = ui.row().height(kit.ui.row_height).alignment(.center).paddingX(.large).disabled(disabled)
        .background(if (active and !disabled) .main else .tile)
        .color(if (active) .text_on_main else .name)
        .child(ui.text(label));
    return if (focused) box.border(.highlight) else box;
}

const Toolbar = struct {
    control: control.Control(enum { normal, compact, disabled }) = .{},
    focus: kit.TabsState = .{},
    active: [tools.len]bool = @splat(false),

    pub fn handleKey(self: *Toolbar, event: kit.KeyEvent) Reply {
        if (self.control.handleKey(event)) |reply| return reply;
        if (!control.acts(event) or self.control.refused()) return .stay;
        _ = self.focus.handleKey(event, tools.len);
        if (event.is(.enter)) {
            const active = &self.active[self.focus.selected];
            active.* = !active.*;
            self.control.result = if (active.*) "Style Applied" else "Style Removed";
        }
        return .stay;
    }

    pub fn view(self: *const Toolbar, ui: *kit.Ui) void {
        const row = ui.row().gap(.small);
        for (tools, self.active, 0..) |name, active, index| {
            const label = if (self.control.state() == .compact) name[0..1] else name;
            _ = row.child(tool(ui, label, active, index == self.focus.selected, self.control.disabled()));
        }
        self.control.view(ui, &.{
            .{ .key = "Z/C", .action = "Move" },
            .{ .key = "Ent", .action = "Apply" },
        }, row);
    }
};

pub const demo = Demo.of(Toolbar, .{
    .info = .{
        .name = "Toolbar",
        .category = .actions,
        .kind = .recipe,
        .api = &.{"TabsState"},
        .terms = &.{ "formatting", "tools", "bold" },
        .use = "Offer several actions side by side, such as text styles in Editor.",
        .keys = "Z/C moves, Enter applies or removes.",
        .result = "Applied styles stay filled while the focus moves on.",
    },
    .file = "toolbar",
});
