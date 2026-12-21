//! Number input: a whole number within limits, changed with Z and C.

const kit = @import("kit");
const Demo = @import("../demo.zig").Demo;
const Reply = @import("../demo.zig").Reply;
const control = @import("../control.zig");

const lowest = 1;
const highest = 99;

const NumberInput = struct {
    control: control.Control(enum { normal, step_5, disabled }) = .{},
    value: i32 = 1,

    pub fn handleKey(self: *NumberInput, event: kit.KeyEvent) Reply {
        if (self.control.handleKey(event)) |reply| return reply;
        if (control.step(event) == 0 or self.control.refused()) return .stay;
        const before = self.value;
        self.value = control.adjust(self.value, if (self.control.state() == .step_5) 5 else 1, lowest, highest, event);
        self.control.result = if (self.value == before) "Stays within 1 to 99" else "";
        return .stay;
    }

    pub fn view(self: *const NumberInput, ui: *kit.Ui) void {
        const disabled = self.control.disabled();
        self.control.view(ui, &.{.{ .key = "z/c", .action = "-/+" }}, ui.row().gap(.large).alignment(.center).disabled(disabled).children(.{
            ui.text("Copies").color(.name),
            ui.button(ui.print("- {d} +", .{self.value}), .{ .disabled = disabled }),
        }));
    }
};

pub const demo = Demo.of(NumberInput, .{
    .info = .{
        .name = "Number input",
        .category = .fields,
        .kind = .recipe,
        .api = &.{"ui.button"},
        .terms = &.{ "stepper", "quantity", "spin box", "count" },
        .use = "A small quantity, such as the number of copies.",
        .keys = "Z/C changes it.",
        .result = "It never leaves 1 to 99, and says so at either end.",
    },
    .file = "number_input",
});
