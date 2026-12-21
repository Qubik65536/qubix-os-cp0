//! Button: an action on Enter, a pressed state that stays, and a busy state that ignores repeats.

const std = @import("std");
const kit = @import("kit");
const Demo = @import("../demo.zig").Demo;
const Reply = @import("../demo.zig").Reply;
const control = @import("../control.zig");

const Button = struct {
    control: control.Control(enum { normal, toggle, busy, disabled }) = .{},
    saves: u32 = 0,
    pinned: bool = false,
    /// The result line, such as "Saved 12 times".
    printed: [24]u8 = undefined,

    pub fn handleKey(self: *Button, event: kit.KeyEvent) Reply {
        if (self.control.handleKey(event)) |reply| return reply;
        if (!event.is(.enter) or self.control.refused()) return .stay;
        switch (self.control.state()) {
            .normal => {
                self.saves += 1;
                self.control.result = std.fmt.bufPrint(&self.printed, "Saved {d} time{s}", .{ self.saves, if (self.saves == 1) "" else "s" }) catch unreachable;
            },
            .toggle => {
                self.pinned = !self.pinned;
                self.control.result = if (self.pinned) "Pinned" else "Unpinned";
            },
            .busy => self.control.result = "Busy: Enter ignored, one save runs",
            .disabled => {},
        }
        return .stay;
    }

    pub fn view(self: *const Button, ui: *kit.Ui) void {
        const state = self.control.state();
        const label = switch (state) {
            .toggle => "Pin track",
            .busy => "Saving...",
            else => "Save draft",
        };
        self.control.view(ui, &.{.{ .key = "ent", .action = "act" }}, ui.button(label, .{
            // A toggle is filled while it is pressed.
            .primary = state != .toggle or self.pinned,
            .disabled = state == .busy or state == .disabled,
        }));
    }
};

pub const demo = Demo.of(Button, .{
    .info = .{
        .name = "Button",
        .category = .actions,
        .kind = .component,
        .api = &.{"ui.button"},
        .terms = &.{ "Toggle", "pressed", "busy", "action" },
        .use = "One action, such as Save. A toggle keeps its pressed state.",
        .keys = "Enter acts.",
        .result = "Busy ignores a second Enter, so only one save runs.",
    },
    .file = "button",
});
