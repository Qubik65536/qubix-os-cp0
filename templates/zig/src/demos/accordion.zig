//! Accordion: a section that opens for details and closes to a summary.

const kit = @import("kit");
const Demo = @import("../demo.zig").Demo;
const Reply = @import("../demo.zig").Reply;
const control = @import("../control.zig");

const Accordion = struct {
    control: control.Control(enum { normal, details, disabled }) = .{},
    open: bool = false,

    pub fn handleKey(self: *Accordion, event: kit.KeyEvent) Reply {
        const before = self.control.state();
        if (self.control.handleKey(event)) |reply| {
            if (self.control.state() != before) self.open = self.control.state() == .details;
            return reply;
        }
        if (!event.is(.enter) or self.control.refused()) return .stay;
        self.open = !self.open;
        self.control.result = if (self.open) "Expanded" else "Collapsed";
        return .stay;
    }

    pub fn view(self: *const Accordion, ui: *kit.Ui) void {
        const disabled = self.control.disabled();
        // Closed, a summary line still shows the values.
        const body = if (self.open)
            ui.descriptionList(&.{ "Volume", "Key sounds" }, &.{ "70%", "on" }, .{})
        else
            ui.text("Volume 70%, key sounds on");
        self.control.view(ui, &.{.{ .key = "ent", .action = "expand" }}, ui.accordion("Audio", self.open, body, .{
            .selected = !disabled,
            .disabled = disabled,
        }).fillWidth());
    }
};

pub const demo = Demo.of(Accordion, .{
    .info = .{
        .name = "Accordion",
        .category = .navigation,
        .terms = &.{ "expand", "collapse", "section", "show more" },
        .use = "Details that most people skip, such as extra audio settings.",
        .keys = "Enter opens or closes. F/X: Normal, Details and Disabled.",
        .result = "Closed, a summary line still shows the values.",
    },
    .file = "accordion",
});
