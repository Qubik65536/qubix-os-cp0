//! Switch: turns a setting on or off at once, with the value in words too.

const kit = @import("kit");
const Demo = @import("../demo.zig").Demo;
const Reply = @import("../demo.zig").Reply;
const Control = @import("../control.zig").Control;

const Switch = struct {
    control: Control(enum { normal, compact, disabled }) = .{},
    on: bool = false,

    pub fn handleKey(self: *Switch, event: kit.KeyEvent) Reply {
        if (self.control.handleKey(event)) |reply| return reply;
        if (!event.is(.enter) or self.control.refused()) return .stay;
        self.on = !self.on;
        self.control.result = if (self.on) "Sound muted" else "Sound on";
        return .stay;
    }

    pub fn view(self: *const Switch, ui: *kit.Ui) void {
        self.control.view(ui, &.{.{ .key = "ent", .action = "switch" }}, ui.toggleSwitch(self.on, .{
            .label = if (self.control.state() == .compact) "" else "Mute sound",
            .disabled = self.control.disabled(),
        }));
    }
};

pub const demo = Demo.of(Switch, .{
    .info = .{
        .name = "Switch",
        .category = .actions,
        .kind = .component,
        .api = &.{"ui.toggleSwitch"},
        .terms = &.{ "on off", "setting" },
        .use = "A setting that applies at once, such as Mute in Quick Controls.",
        .keys = "Enter switches.",
        .result = "The word on or off repeats the position, even in Compact.",
    },
    .file = "switch",
});
