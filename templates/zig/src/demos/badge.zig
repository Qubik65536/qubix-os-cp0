//! Badge: a small count on something, such as unread messages.

const std = @import("std");
const kit = @import("kit");
const Demo = @import("../demo.zig").Demo;
const Reply = @import("../demo.zig").Reply;
const control = @import("../control.zig");

const Badge = struct {
    control: control.Control(enum { normal, compact, disabled }) = .{},
    count: u8 = 98,

    pub fn handleKey(self: *Badge, event: kit.KeyEvent) Reply {
        if (self.control.handleKey(event)) |reply| return reply;
        const step = control.step(event);
        if (step == 0 or self.control.refused()) return .stay;
        self.count = @intCast(std.math.clamp(self.count + step, 0, 120));
        self.control.result = if (self.count > 99) "It shows 99+." else "";
        return .stay;
    }

    pub fn view(self: *const Badge, ui: *kit.Ui) void {
        self.control.view(ui, &.{.{ .key = "Z/C", .action = "-/+" }}, ui.tile(.messages, "Messages", false).child(ui.badge(self.count, .{
            .dot = self.control.state() == .compact,
            .disabled = self.control.disabled(),
        }).at(.top_right, .small, .small)));
    }
};

pub const demo = Demo.of(Badge, .{
    .info = .{
        .name = "Badge",
        .category = .feedback,
        .kind = .component,
        .api = &.{ "ui.badge", "ui.tile" },
        .terms = &.{ "count", "unread", "dot" },
        .use = "Show a count that waits for you, such as unread messages.",
        .keys = "Z/C changes the count.",
        .result = "Above 99 it shows 99+. At zero it disappears.",
    },
    .file = "badge",
});
