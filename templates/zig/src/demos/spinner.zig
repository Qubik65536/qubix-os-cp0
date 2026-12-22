//! Spinner: work of unknown length. It turns only while the job runs.

const kit = @import("kit");
const Demo = @import("../demo.zig").Demo;
const Reply = @import("../demo.zig").Reply;
const control = @import("../control.zig");

/// Milliseconds between frames while it turns: 20 a second.
const frame_ms = 50;
/// Milliseconds for the ring to turn one radian.
const ms_per_radian = 150;

const Spinner = struct {
    control: control.Control(enum { normal, retry, disabled }) = .{},
    running: bool = false,
    angle: f32 = 0,

    /// The guide picked another state.
    pub fn stateChanged(self: *Spinner) void {
        self.running = false;
        if (self.control.state() == .retry) self.control.result = "The refresh failed. Enter retries.";
    }

    pub fn handleKey(self: *Spinner, event: kit.KeyEvent) Reply {
        if (self.control.handleKey(event)) |reply| return reply;
        if (!event.is(.enter) or self.control.refused()) return .stay;
        self.running = !self.running;
        self.control.result = if (self.running) "Refreshing" else "Stopped";
        return .stay;
    }

    /// Idle, it asks for no ticks, so the app sleeps.
    pub fn tickInterval(self: *const Spinner) ?u32 {
        return if (self.running) frame_ms else null;
    }

    pub fn tick(self: *Spinner, elapsed_ms: u32) void {
        self.angle += @as(f32, @floatFromInt(elapsed_ms)) / ms_per_radian;
    }

    pub fn view(self: *const Spinner, ui: *kit.Ui) void {
        const hints = [_]kit.widgets.Hint{.{ .key = "Ent", .action = if (self.running) "Stop" else "Start" }};
        self.control.view(ui, &hints, ui.spinner(self.angle, self.running));
    }
};

pub const demo = Demo.of(Spinner, .{
    .info = .{
        .name = "Spinner",
        .category = .feedback,
        .kind = .component,
        .api = &.{"ui.spinner"},
        .terms = &.{ "loading", "busy", "activity", "refresh" },
        .use = "Show work of unknown length, such as refreshing the Store.",
        .keys = "Enter starts or stops.",
        .result = "Stopped, it asks for no ticks, so the app sleeps.",
    },
    .file = "spinner",
});
