//! Steps: where you are in a sequence, and what blocks the next step.

const std = @import("std");
const kit = @import("kit");
const Demo = @import("../demo.zig").Demo;
const Reply = @import("../demo.zig").Reply;
const control = @import("../control.zig");

const names = [_][]const u8{ "Account", "Network", "Done" };
/// The step that fails in the Error state.
const network = 1;

const Steps = struct {
    control: control.Control(enum { normal, @"error", disabled }) = .{},
    current: usize = 0,

    /// The guide picked another state.
    pub fn stateChanged(self: *Steps) void {
        self.current = @min(self.current, network);
    }

    pub fn handleKey(self: *Steps, event: kit.KeyEvent) Reply {
        if (self.control.handleKey(event)) |reply| return reply;
        const step = control.step(event);
        if (step == 0 or self.control.refused()) return .stay;
        if (step > 0 and self.control.state() == .@"error" and self.current == network) {
            self.control.result = "Fix Network first.";
            return .stay;
        }
        self.current = @intCast(std.math.clamp(@as(i32, @intCast(self.current)) + step, 0, names.len - 1));
        self.control.result = "";
        return .stay;
    }

    pub fn view(self: *const Steps, ui: *kit.Ui) void {
        self.control.view(ui, &.{.{ .key = "Z/C", .action = "Step" }}, ui.steps(&names, self.current, .{
            .failed = if (self.control.state() == .@"error") network else null,
            .disabled = self.control.disabled(),
        }));
    }
};

pub const demo = Demo.of(Steps, .{
    .info = .{
        .name = "Steps",
        .category = .navigation,
        .kind = .component,
        .api = &.{"ui.steps"},
        .terms = &.{ "progress", "wizard", "setup", "stepper" },
        .use = "Show a sequence, such as setup: done, current and still to come.",
        .keys = "Z/C moves between steps.",
        .result = "An error stops you moving past it until it is fixed.",
    },
    .file = "steps",
});
