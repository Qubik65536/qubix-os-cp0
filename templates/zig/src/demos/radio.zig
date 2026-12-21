//! Radio: exactly one of a few choices. A new choice clears the old one.

const kit = @import("kit");
const Demo = @import("../demo.zig").Demo;
const Reply = @import("../demo.zig").Reply;
const control = @import("../control.zig");

const units = [_][]const u8{ "Degrees", "Radians", "Gradians" };

const Radio = struct {
    control: control.Control(enum { normal, two_choices, disabled }) = .{},
    // The kit's state moves the choice with F/X, and refuses while it is disabled.
    chosen: kit.TabsState = .{ .vertical = true },

    fn count(self: *const Radio) usize {
        return if (self.control.state() == .two_choices) 2 else units.len;
    }

    /// The guide picked another state.
    pub fn stateChanged(self: *Radio) void {
        // Fewer choices keep a valid one.
        self.chosen.selected = @min(self.chosen.selected, self.count() - 1);
        self.chosen.disabled = self.control.disabled();
    }

    pub fn handleKey(self: *Radio, event: kit.KeyEvent) Reply {
        if (self.control.handleKey(event)) |reply| return reply;
        switch (self.chosen.handleKey(event, self.count()) orelse return .stay) {
            .select => |index| self.control.result = units[index],
            .disabled => self.control.result = control.disabled_result,
        }
        return .stay;
    }

    pub fn view(self: *const Radio, ui: *kit.Ui) void {
        const choices = ui.column().gap(.medium);
        for (units[0..self.count()], 0..) |unit, index| {
            _ = choices.child(ui.radio(unit, .{ .chosen = index == self.chosen.selected, .disabled = self.chosen.disabled }));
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
