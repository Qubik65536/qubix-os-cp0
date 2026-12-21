//! Notification: a brief banner over what you are doing, without taking the focus.

const std = @import("std");
const kit = @import("kit");
const Demo = @import("../demo.zig").Demo;
const Reply = @import("../demo.zig").Reply;
const control = @import("../control.zig");

const chats = [_][]const u8{ "Chat with Ana", "Chat with Ben", "Chat with Cai" };

const Notification = struct {
    control: control.Control(enum { normal, long_text, disabled }) = .{},
    focus: kit.TabsState = .{ .selected = 1, .vertical = true },
    shown: bool = true,

    /// The guide picked another state.
    pub fn stateChanged(self: *Notification) void {
        self.shown = true;
    }

    pub fn handleKey(self: *Notification, event: kit.KeyEvent) Reply {
        if (self.control.handleKey(event)) |reply| return reply;
        if (!control.actsOnRows(event) or self.control.refused()) return .stay;
        // The list keeps its focus while the banner shows.
        _ = self.focus.handleKey(event, chats.len);
        if (event.is(.enter)) {
            self.shown = !self.shown;
            self.control.result = if (self.shown) "" else "Dismissed";
        }
        return .stay;
    }

    pub fn view(self: *const Notification, ui: *kit.Ui) void {
        // The kit shortens a message that is too long for the banner.
        if (self.shown) ui.notification(if (self.control.state() == .long_text) "Ben: are you coming to the party tonight?" else "Ben: on my way");
        self.control.view(ui, &.{
            .{ .key = "f/x", .action = "move" },
            .{ .key = "ent", .action = "dismiss" },
        }, ui.menu(&self.focus, &chats).fillWidth().disabled(self.control.disabled()));
    }
};

test "the list still moves with F/X while the notice shows" {
    var notification: Notification = .{};
    try std.testing.expect(notification.shown);
    _ = notification.handleKey(.{ .key = .{ .character = 'x' }, .down = true });
    try std.testing.expectEqual(2, notification.focus.selected);
    try std.testing.expect(notification.shown);
}

pub const demo = Demo.of(Notification, .{
    .info = .{
        .name = "Notification",
        .category = .feedback,
        .kind = .component,
        .api = &.{ "ui.notification", "ui.menu" },
        .terms = &.{ "banner", "toast", "incoming", "notice" },
        .use = "Something arrived, such as a message, while you do something else.",
        .keys = "F/X still moves the list. Enter dismisses.",
        .result = "The focus stays. Long text is cut.",
    },
    .file = "notification",
});
