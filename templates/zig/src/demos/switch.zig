//! Switch: turns a setting on or off at once, with the value in words too.

const kit = @import("kit");
const Demo = @import("../demo.zig").Demo;
const Reply = @import("../demo.zig").Reply;
const control = @import("../control.zig");

const Switch = struct {
    control: control.Control(enum { normal, compact, disabled }) = .{},
    // The kit's state turns it over once for each press and gives the hint.
    mute: kit.SwitchState = .{ .keys = kit.SwitchState.default_keys.relabel(.toggle, "Switch") },

    /// The guide picked another state.
    pub fn stateChanged(self: *Switch) void {
        self.mute.disabled = self.control.disabled();
    }

    pub fn handleKey(self: *Switch, event: kit.KeyEvent) Reply {
        if (self.control.handleKey(event)) |reply| return reply;
        switch (self.mute.handleKey(event)) {
            .ignored => {},
            .used => self.control.result = control.disabled_result,
            .changed => self.control.result = if (self.mute.value) "Sound Muted" else "Sound On",
        }
        return .stay;
    }

    pub fn view(self: *const Switch, ui: *kit.Ui) void {
        ui.addHints(self.mute.hints());
        self.control.view(ui, &.{}, ui.toggleSwitch(self.mute.value, .{
            .label = if (self.control.state() == .compact) "" else "Mute Sound",
            .disabled = self.mute.disabled,
        }));
    }
};

pub const demo = Demo.of(Switch, .{
    .info = .{
        .name = "Switch",
        .category = .actions,
        .kind = .component,
        .api = &.{ "ui.toggleSwitch", "SwitchState" },
        .terms = &.{ "on off", "setting" },
        .use = "Change a setting that applies at once, such as Mute in Quick Controls.",
        .keys = "Enter switches.",
        .result = "The word On or Off repeats the position, even in Compact.",
    },
    .file = "switch",
});
