//! Chart: values over time, with a cursor that reads one exactly. Dense shows 30
//! samples with a small gap, labelled guide lines and a threshold.

const kit = @import("kit");
const Demo = @import("../demo.zig").Demo;
const Reply = @import("../demo.zig").Reply;
const control = @import("../control.zig");

/// Wi-Fi signal in dBm. The chart shows -80 at the bottom and -40 at the top.
const samples = [_]i32{ -62, -58, -71, -55, -49, -60, -52, -47 };
/// One sample a day for the Dense state, where those from -50 up stand out.
const month = [_]i32{ -68, -66, -71, -64, -62, -67, -73, -70, -65, -58, -54, -57, -63, -69, -74, -72, -66, -61, -55, -49, -46, -51, -59, -65, -68, -62, -56, -52, -48, -53 };
const guides = [_]kit.ui.ChartGuide{ .{ .value = -50, .label = "-50" }, .{ .value = -70, .label = "-70" } };

const Chart = struct {
    control: control.Control(enum { normal, line, dense, disabled }) = .{},
    cursor: usize = samples.len - 1,

    fn shown(self: *const Chart) []const i32 {
        return if (self.control.state() == .dense) &month else &samples;
    }

    pub fn stateChanged(self: *Chart) void {
        self.cursor = self.shown().len - 1;
    }

    pub fn handleKey(self: *Chart, event: kit.KeyEvent) Reply {
        if (self.control.handleKey(event)) |reply| return reply;
        if (control.step(event) == 0 or self.control.refused()) return .stay;
        self.cursor = control.cycle(self.cursor, self.shown().len, event);
        return .stay;
    }

    pub fn view(self: *const Chart, ui: *kit.Ui) void {
        const dense = self.control.state() == .dense;
        self.control.view(ui, &.{.{ .key = "Z/C", .action = "Sample" }}, ui.row().fillWidth().fillHeight().gap(.large).children(.{
            ui.chart(self.shown(), .{
                .low = -80,
                .high = -40,
                .cursor = self.cursor,
                .threshold = if (dense) -50 else null,
                .style = if (self.control.state() == .line) .points else .bars,
                .gap = if (dense) .tiny else .medium,
                .guides = if (dense) &guides else &.{},
                .unlit = if (dense) .icon else .main,
                .disabled = self.control.disabled(),
            }),
            ui.column().justify(.center).gap(.small).children(.{
                ui.textf("{d} dBm", .{self.shown()[self.cursor]}).color(.name),
                ui.text("Signal").font(.small),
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
        .use = "Show a history of values, such as Wi-Fi signal.",
        .keys = "Z/C moves the cursor.",
        .result = "The selected sample gives its exact value beside the chart.",
    },
    .file = "chart",
});
