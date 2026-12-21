//! Chart: values over time, with a cursor that reads one exactly.

const kit = @import("kit");
const Demo = @import("../demo.zig").Demo;
const Reply = @import("../demo.zig").Reply;
const control = @import("../control.zig");

/// Wi-Fi signal in dBm. The chart shows -80 at the bottom and -40 at the top.
const samples = [_]i32{ -62, -58, -71, -55, -49, -60, -52, -47 };

const Chart = struct {
    control: control.Control(enum { normal, line, disabled }) = .{},
    cursor: usize = samples.len - 1,

    pub fn handleKey(self: *Chart, event: kit.KeyEvent) Reply {
        if (self.control.handleKey(event)) |reply| return reply;
        if (control.step(event) == 0 or self.control.refused()) return .stay;
        self.cursor = control.cycle(self.cursor, samples.len, event);
        return .stay;
    }

    pub fn view(self: *const Chart, ui: *kit.Ui) void {
        self.control.view(ui, &.{.{ .key = "z/c", .action = "sample" }}, ui.row().fillWidth().fillHeight().gap(.large).children(.{
            ui.chart(&samples, .{
                .low = -80,
                .high = -40,
                .cursor = self.cursor,
                .style = if (self.control.state() == .line) .points else .bars,
                .disabled = self.control.disabled(),
            }),
            ui.column().justify(.center).gap(.small).children(.{
                ui.textf("{d} dBm", .{samples[self.cursor]}).color(.name),
                ui.text("signal").font(.small),
            }),
        }));
    }
};

pub const demo = Demo.of(Chart, .{
    .info = .{
        .name = "Chart",
        .category = .data,
        .kind = .component,
        .api = &.{"ui.chart"},
        .terms = &.{ "graph", "bars", "line", "history", "signal" },
        .use = "A history of values, such as Wi-Fi signal.",
        .keys = "Z/C moves the cursor.",
        .result = "The selected sample gives its exact value beside the chart.",
    },
    .file = "chart",
});
