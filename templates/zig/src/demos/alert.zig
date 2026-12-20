//! Alert: a notice that stays until dismissed, and says what to do next.

const kit = @import("kit");
const Demo = @import("../demo.zig").Demo;
const Reply = @import("../demo.zig").Reply;
const control = @import("../control.zig");

const Alert = struct {
    control: control.Control(enum { normal, @"error", disabled }) = .{},
    shown: bool = true,

    pub fn handleKey(self: *Alert, event: kit.KeyEvent) Reply {
        const before = self.control.state();
        if (self.control.handleKey(event)) |reply| {
            if (self.control.state() != before) self.shown = true;
            return reply;
        }
        if (!event.is(.enter) or self.control.refused()) return .stay;
        self.shown = !self.shown;
        self.control.result = if (self.shown) "" else "Dismissed. Enter shows it again.";
        return .stay;
    }

    pub fn view(self: *const Alert, ui: *kit.Ui) void {
        const failed = self.control.state() == .@"error";
        const notice = if (!self.shown) ui.box() else ui.alert(
            if (failed) "Could not save" else "Storage almost full",
            if (failed) "Free 2 MB, then press Enter to retry." else "12 MB left. Old recordings use most.",
            .{ .failed = failed },
        ).fillWidth().disabled(self.control.disabled()).child(ui.text("Enter dismisses"));
        self.control.view(ui, &.{.{ .key = "ent", .action = "dismiss" }}, notice);
    }
};

pub const demo = Demo.of(Alert, .{
    .info = .{
        .name = "Alert",
        .category = .feedback,
        .terms = &.{ "warning", "error", "notice" },
        .use = "Something needs attention, such as a failed save.",
        .keys = "Enter dismisses or shows it. F/X: Normal, Error and Disabled.",
        .result = "The error says what to do to retry, not only what failed.",
    },
    .file = "alert",
});
