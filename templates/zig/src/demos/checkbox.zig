//! Checkbox: marks an item for inclusion. Mixed means only some of a group are on.

const kit = @import("kit");
const Demo = @import("../demo.zig").Demo;
const Reply = @import("../demo.zig").Reply;
const Control = @import("../control.zig").Control;

const Checkbox = struct {
    control: Control(enum { normal, mixed, disabled }) = .{},
    checked: bool = false,
    /// Only the Mixed state starts with some of the group on.
    mixed: bool = false,

    /// The guide picked another state.
    pub fn stateChanged(self: *Checkbox) void {
        self.mixed = self.control.state() == .mixed;
    }

    pub fn handleKey(self: *Checkbox, event: kit.KeyEvent) Reply {
        if (self.control.handleKey(event)) |reply| return reply;
        if (!event.is(.enter) or self.control.refused()) return .stay;
        // From mixed, Enter checks everything first.
        self.checked = self.mixed or !self.checked;
        self.mixed = false;
        self.control.result = if (self.checked) "Labels included" else "Labels left out";
        return .stay;
    }

    pub fn view(self: *const Checkbox, ui: *kit.Ui) void {
        self.control.view(ui, &.{.{ .key = "ent", .action = "check" }}, ui.checkbox("Include labels", .{
            .checked = self.checked,
            .mixed = self.mixed,
            .disabled = self.control.disabled(),
        }));
    }
};

pub const demo = Demo.of(Checkbox, .{
    .info = .{
        .name = "Checkbox",
        .category = .actions,
        .kind = .component,
        .api = &.{"ui.checkbox"},
        .terms = &.{ "tick", "mixed", "indeterminate", "include" },
        .use = "Choose items to include, such as rows to copy.",
        .keys = "Enter checks or clears.",
        .result = "From Mixed, Enter checks all. A switch changes a setting at once.",
    },
    .file = "checkbox",
});
