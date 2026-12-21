//! Radio: exactly one of a few choices. A new choice clears the old one.

const kit = @import("kit");
const Demo = @import("../demo.zig").Demo;
const Reply = @import("../demo.zig").Reply;
const control = @import("../control.zig");

const units = [_][]const u8{ "Degrees", "Radians", "Gradians" };

const Radio = struct {
    control: control.Control(enum { normal, two_choices, disabled }) = .{},
    chosen: kit.TabsState = .{ .vertical = true },

    fn count(self: *const Radio) usize {
        return if (self.control.state() == .two_choices) 2 else units.len;
    }

    /// The guide picked another state.
    pub fn stateChanged(self: *Radio) void {
        // Fewer choices keep a valid one.
        self.chosen.selected = @min(self.chosen.selected, self.count() - 1);
    }

    pub fn handleKey(self: *Radio, event: kit.KeyEvent) Reply {
        if (self.control.handleKey(event)) |reply| return reply;
        if (control.rowStep(event) == 0 or self.control.refused()) return .stay;
        _ = self.chosen.handleKey(event, self.count());
        self.control.result = units[self.chosen.selected];
        return .stay;
    }

    pub fn view(self: *const Radio, ui: *kit.Ui) void {
        const choices = ui.column().gap(.medium);
        for (units[0..self.count()], 0..) |unit, index| {
            _ = choices.child(ui.radio(unit, .{ .chosen = index == self.chosen.selected, .disabled = self.control.disabled() }));
        }
        self.control.view(ui, &.{.{ .key = "f/x", .action = "choose" }}, choices);
    }
};

pub const demo = Demo.of(Radio, .{
    .info = .{
        .name = "Radio",
        .category = .fields,
        .kind = .component,
        .api = &.{ "ui.radio", "TabsState" },
        .terms = &.{ "Choices", "option", "single choice", "radio button" },
        .use = "One of a few choices, all visible, such as the angle unit.",
        .keys = "F/X picks the one above or below.",
        .result = "Exactly one is chosen. Fewer choices keep a valid one.",
    },
    .file = "radio",
});
