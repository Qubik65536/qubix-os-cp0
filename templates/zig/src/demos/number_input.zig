//! Number input: a whole number within limits, changed with Z and C.

const kit = @import("kit");
const Demo = @import("../demo.zig").Demo;
const Reply = @import("../demo.zig").Reply;
const control = @import("../control.zig");

const NumberInput = struct {
    control: control.Control(enum { normal, step_5, disabled }) = .{},
    // The kit's state steps it, stays within its limits and gives the hint.
    copies: kit.StepperState = .init(.{ .min = 1, .max = 99, .value = 1, .keys = kit.StepperState.default_keys.group(.less, .more, "-/+") }),

    /// The guide picked another state.
    pub fn stateChanged(self: *NumberInput) void {
        self.copies.step = if (self.control.state() == .step_5) 5 else 1;
        self.copies.disabled = self.control.disabled();
    }

    pub fn handleKey(self: *NumberInput, event: kit.KeyEvent) Reply {
        if (self.control.handleKey(event)) |reply| return reply;
        switch (self.copies.handleKey(event)) {
            .ignored => {},
            .used => self.control.result = if (self.copies.disabled) control.disabled_result else "It stays within 1 to 99.",
            .changed => self.control.result = "",
        }
        return .stay;
    }

    pub fn view(self: *const NumberInput, ui: *kit.Ui) void {
        const disabled = self.control.disabled();
        ui.addHints(self.copies.hints());
        self.control.view(ui, &.{}, ui.row().gap(.large).alignment(.center).disabled(disabled).children(.{
            ui.text("Copies").color(.name),
            ui.button(ui.print("- {d} +", .{self.copies.value}), .{ .disabled = disabled }),
        }));
    }
};

pub const demo = Demo.of(NumberInput, .{
    .info = .{
        .name = "Number Input",
        .category = .fields,
        .kind = .helper,
        .api = &.{ "StepperState", "ui.button" },
        .terms = &.{ "stepper", "quantity", "spin box", "count" },
        .use = "Set a small quantity, such as the number of copies.",
        .keys = "Z/C changes it.",
        .result = "It never leaves 1 to 99, and says so at either end.",
    },
    .file = "number_input",
});
