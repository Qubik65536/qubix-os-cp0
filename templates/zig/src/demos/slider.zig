//! Slider: a value between two ends. Z and C step it, Fine steps by one.

const kit = @import("kit");
const Demo = @import("../demo.zig").Demo;
const Reply = @import("../demo.zig").Reply;
const control = @import("../control.zig");

const Slider = struct {
    control: control.Control(enum { normal, fine, disabled }) = .{},
    value: i32 = 70,

    pub fn handleKey(self: *Slider, event: kit.KeyEvent) Reply {
        if (self.control.handleKey(event)) |reply| return reply;
        if (control.step(event) == 0 or self.control.refused()) return .stay;
        self.value = control.adjust(self.value, if (self.control.state() == .fine) 1 else 10, 0, 100, event);
        self.control.result = if (self.value == 0 or self.value == 100) "At the end" else "";
        return .stay;
    }

    pub fn view(self: *const Slider, ui: *kit.Ui) void {
        const disabled = self.control.disabled();
        self.control.view(ui, &.{.{ .key = "z/c", .action = "-/+" }}, ui.column().fillWidth().gap(.medium).disabled(disabled).children(.{
            ui.text("Volume").color(.name),
            ui.row().gap(.medium).alignment(.center).children(.{
                ui.slider(@intCast(self.value), .{ .disabled = disabled }),
                // As wide as the widest value, so the track keeps its length.
                ui.textf("{d}%", .{self.value}).width(kit.mono.measure("100%")).color(.name),
            }),
        }));
    }
};

pub const demo = Demo.of(Slider, .{
    .info = .{
        .name = "Slider",
        .category = .fields,
        .kind = .component,
        .api = &.{"ui.slider"},
        .terms = &.{ "range", "volume", "value" },
        .use = "A value between two ends, such as volume.",
        .keys = "C raises it from 70% to 80%.",
        .result = "The same key adds one point in Fine and nothing in Disabled.",
    },
    .file = "slider",
});
