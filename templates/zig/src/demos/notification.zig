//! Notification: a brief banner over what you are doing, without taking the focus.

const kit = @import("kit");
const Demo = @import("../demo.zig").Demo;
const Reply = @import("../demo.zig").Reply;
const control = @import("../control.zig");

const chats = [_][]const u8{ "Chat with Ana", "Chat with Ben", "Chat with Cai" };

const Notification = struct {
    control: control.Control(enum { normal, long_text, disabled }) = .{},
    focus: kit.TabsState = .{ .selected = 1 },
    shown: bool = true,

    pub fn handleKey(self: *Notification, event: kit.KeyEvent) Reply {
        const before = self.control.state();
        if (self.control.handleKey(event)) |reply| {
            if (self.control.state() != before) self.shown = true;
            return reply;
        }
        if (!control.acts(event) or self.control.refused()) return .stay;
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
            .{ .key = "z/c", .action = "move" },
            .{ .key = "ent", .action = "dismiss" },
        }, ui.menu(&self.focus, &chats).fillWidth().disabled(self.control.disabled()));
    }
};

pub const demo = Demo.of(Notification, .{
    .info = .{
        .name = "Notification",
        .category = .feedback,
        .terms = &.{ "banner", "toast", "incoming", "notice" },
        .use = "Something arrived, such as a message, while you do something else.",
        .keys = "Z/C still moves the list. Enter dismisses. F/X: Normal, Long text, Disabled.",
        .result = "The focus stays where it was. Long text is shortened.",
    },
    .file = "notification",
});
