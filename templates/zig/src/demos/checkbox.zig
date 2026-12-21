//! Checkbox: marks an item for inclusion. Mixed means only some of a group are on.

const kit = @import("kit");
const Demo = @import("../demo.zig").Demo;
const Reply = @import("../demo.zig").Reply;
const control = @import("../control.zig");

const Checkbox = struct {
    control: control.Control(enum { normal, mixed, disabled }) = .{},
    // The kit's state turns it over once for each press and gives the hint.
    labels: kit.CheckboxState = .{ .keys = kit.CheckboxState.default_keys.relabel(.toggle, "check") },
    /// Only the Mixed state starts with some of the group on.
    mixed: bool = false,

    /// The guide picked another state.
    pub fn stateChanged(self: *Checkbox) void {
        self.mixed = self.control.state() == .mixed;
        self.labels.disabled = self.control.disabled();
    }

    pub fn handleKey(self: *Checkbox, event: kit.KeyEvent) Reply {
        if (self.control.handleKey(event)) |reply| return reply;
        switch (self.labels.handleKey(event)) {
            .ignored => {},
            .used => self.control.result = control.disabled_result,
            .changed => {
                // From mixed, Enter checks everything first.
                if (self.mixed) self.labels.value = true;
                self.mixed = false;
                self.control.result = if (self.labels.value) "Labels included" else "Labels left out";
            },
        }
        return .stay;
    }

    pub fn view(self: *const Checkbox, ui: *kit.Ui) void {
        ui.addHints(self.labels.hints());
        self.control.view(ui, &.{}, ui.checkbox("Include labels", .{
            .checked = self.labels.value,
            .mixed = self.mixed,
            .disabled = self.labels.disabled,
        }));
    }
};

pub const demo = Demo.of(Checkbox, .{
    .info = .{
        .name = "Checkbox",
        .category = .actions,
        .kind = .component,
        .api = &.{ "ui.checkbox", "CheckboxState" },
        .terms = &.{ "tick", "mixed", "indeterminate", "include" },
        .use = "Choose items to include, such as rows to copy.",
        .keys = "Enter checks or clears.",
        .result = "From Mixed, Enter checks all. A switch changes a setting at once.",
    },
    .file = "checkbox",
});
