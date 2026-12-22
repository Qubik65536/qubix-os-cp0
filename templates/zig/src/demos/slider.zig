//! Slider: a value between two ends. Z and C step it, Fine steps by one.

const kit = @import("kit");
const Demo = @import("../demo.zig").Demo;
const Reply = @import("../demo.zig").Reply;
const control = @import("../control.zig");

const Slider = struct {
    control: control.Control(enum { normal, fine, disabled }) = .{},
    // The kit's state steps it, stays at the ends and gives the hint.
    volume: kit.SliderState = .init(.{ .step = 10, .value = 70, .keys = kit.SliderState.default_keys.group(.less, .more, "-/+") }),

    /// The guide picked another state.
    pub fn stateChanged(self: *Slider) void {
        self.volume.step = if (self.control.state() == .fine) 1 else 10;
        self.volume.disabled = self.control.disabled();
    }

    pub fn handleKey(self: *Slider, event: kit.KeyEvent) Reply {
        if (self.control.handleKey(event)) |reply| return reply;
        const at_end = "At the End";
        switch (self.volume.handleKey(event)) {
            .ignored => {},
            .used => self.control.result = if (self.volume.disabled) control.disabled_result else at_end,
            .changed => self.control.result = if (self.volume.value == self.volume.min or self.volume.value == self.volume.max) at_end else "",
        }
        return .stay;
    }

    pub fn view(self: *const Slider, ui: *kit.Ui) void {
        const disabled = self.control.disabled();
        ui.addHints(self.volume.hints());
        self.control.view(ui, &.{}, ui.column().fillWidth().gap(.medium).disabled(disabled).children(.{
            ui.text("Volume").color(.name),
            ui.row().gap(.medium).alignment(.center).children(.{
                ui.slider(self.volume.percent(), .{ .disabled = disabled }),
                // As wide as the widest value, so the track keeps its length.
                ui.textf("{d}%", .{self.volume.value}).width(kit.mono.measure("100%")).color(.name),
            }),
        }));
    }
};

test "C steps the volume by ten, by one in Fine, and not at all in Disabled, where no hint offers it" {
    const std = @import("std");
    const c: kit.KeyEvent = .{ .key = .{ .character = 'c' }, .down = true };
    var slider: Slider = .{};
    _ = slider.handleKey(c);
    try std.testing.expectEqual(80, slider.volume.value);
    slider.control.select(1);
    slider.stateChanged();
    _ = slider.handleKey(c);
    try std.testing.expectEqual(81, slider.volume.value);
    slider.control.select(2);
    slider.stateChanged();
    _ = slider.handleKey(c);
    try std.testing.expectEqual(81, slider.volume.value);
    try std.testing.expectEqualStrings(control.disabled_result, slider.control.result);
    try std.testing.expectEqual(0, slider.volume.hints().len);
}

pub const demo = Demo.of(Slider, .{
    .info = .{
        .name = "Slider",
        .category = .fields,
        .kind = .component,
        .api = &.{ "ui.slider", "SliderState" },
        .terms = &.{ "range", "volume", "value" },
        .use = "Set a value between two ends, such as volume.",
        .keys = "C raises it from 70% to 80%.",
        .result = "The same key adds one point in Fine and nothing in Disabled.",
    },
    .file = "slider",
});
