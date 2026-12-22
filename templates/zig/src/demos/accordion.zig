//! Accordion: a section that opens for details and closes to a summary.

const kit = @import("kit");
const Demo = @import("../demo.zig").Demo;
const Reply = @import("../demo.zig").Reply;
const control = @import("../control.zig");

const Accordion = struct {
    control: control.Control(enum { normal, details, disabled }) = .{},
    open: bool = false,

    /// The guide picked another state.
    pub fn stateChanged(self: *Accordion) void {
        self.open = self.control.state() == .details;
    }

    pub fn handleKey(self: *Accordion, event: kit.KeyEvent) Reply {
        if (self.control.handleKey(event)) |reply| return reply;
        if (!event.is(.enter) or self.control.refused()) return .stay;
        self.open = !self.open;
        self.control.result = if (self.open) "Expanded" else "Collapsed";
        return .stay;
    }

    pub fn view(self: *const Accordion, ui: *kit.Ui) void {
        const disabled = self.control.disabled();
        // Closed, a summary line still shows the values.
        const body = if (self.open)
            ui.descriptionList(&.{ "Volume", "Key Sounds" }, &.{ "70%", "On" }, .{})
        else
            ui.text("Volume 70%, Key Sounds On");
        self.control.view(ui, &.{.{ .key = "Ent", .action = if (self.open) "Collapse" else "Expand" }}, ui.accordion("Audio", self.open, body, .{
            .selected = !disabled,
            .disabled = disabled,
        }).fillWidth());
    }
};

pub const demo = Demo.of(Accordion, .{
    .info = .{
        .name = "Accordion",
        .category = .navigation,
        .kind = .component,
        .api = &.{ "ui.accordion", "ui.descriptionList" },
        .terms = &.{ "expand", "collapse", "section", "show more" },
        .use = "Show details that most people skip, such as extra audio settings.",
        .keys = "Enter opens or closes it.",
        .result = "Closed, a summary line still shows the values.",
    },
    .file = "accordion",
});
