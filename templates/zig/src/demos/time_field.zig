//! Time field: hours and minutes that wrap around midnight in both directions.

const kit = @import("kit");
const Demo = @import("../demo.zig").Demo;
const Reply = @import("../demo.zig").Reply;
const control = @import("../control.zig");

const day = 24 * 60;

const TimeField = struct {
    control: control.Control(enum { normal, hours, disabled }) = .{},
    minutes: i32 = 23 * 60 + 58,

    pub fn handleKey(self: *TimeField, event: kit.KeyEvent) Reply {
        if (self.control.handleKey(event)) |reply| return reply;
        const step = control.step(event);
        if (step == 0 or self.control.refused()) return .stay;
        const next = self.minutes + step * @as(i32, if (self.control.state() == .hours) 60 else 1);
        self.control.result = if (next < 0 or next >= day) "Crossed midnight" else "";
        self.minutes = @mod(next, day);
        return .stay;
    }

    pub fn view(self: *const TimeField, ui: *kit.Ui) void {
        const hours: u32 = @intCast(@divTrunc(self.minutes, 60));
        const minutes: u32 = @intCast(@mod(self.minutes, 60));
        self.control.view(ui, &.{.{ .key = "z/c", .action = "-/+" }}, ui.column().alignment(.center).gap(.medium).disabled(self.control.disabled()).children(.{
            ui.textf("{d:0>2}:{d:0>2}", .{ hours, minutes }).font(.clock).color(.name),
            ui.text("Alarm"),
        }));
    }
};

pub const demo = Demo.of(TimeField, .{
    .info = .{
        .name = "Time field",
        .category = .fields,
        .terms = &.{ "clock", "alarm", "hours", "minutes" },
        .use = "A time of day, such as an alarm.",
        .keys = "C passes 23:59 to 00:00. F/X: Normal, Hours and Disabled.",
        .result = "It wraps at midnight both ways and says so.",
    },
    .file = "time_field",
});
