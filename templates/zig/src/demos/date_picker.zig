//! Date picker: a day that Z and C move, across months and years.

const kit = @import("kit");
const Demo = @import("../demo.zig").Demo;
const Reply = @import("../demo.zig").Reply;
const control = @import("../control.zig");

const DatePicker = struct {
    control: control.Control(enum { normal, week, disabled }) = .{},
    /// Dec 18, 2026, as days since Jan 1, 1970, where dates start.
    days: i32 = 20805,

    pub fn handleKey(self: *DatePicker, event: kit.KeyEvent) Reply {
        if (self.control.handleKey(event)) |reply| return reply;
        const step = control.step(event);
        if (step == 0 or self.control.refused()) return .stay;
        const before = kit.Date.fromDays(@intCast(self.days));
        self.days = @max(0, self.days + step * @as(i32, if (self.control.state() == .week) 7 else 1));
        self.control.result = if (kit.Date.fromDays(@intCast(self.days)).month != before.month) "A New Month" else "";
        return .stay;
    }

    pub fn view(self: *const DatePicker, ui: *kit.Ui) void {
        const date = kit.Date.fromDays(@intCast(self.days));
        var printed: [12]u8 = undefined;
        // In the system font: the clock font has digits only, and a date has letters.
        self.control.view(ui, &.{.{ .key = "Z/C", .action = "Day" }}, ui.column().alignment(.center).gap(.medium).disabled(self.control.disabled()).children(.{
            ui.text(ui.keepBytes(date.print(&printed))).color(.name),
            ui.text(date.weekday()),
        }));
    }
};

pub const demo = Demo.of(DatePicker, .{
    .info = .{
        .name = "Date Picker",
        .category = .fields,
        .kind = .recipe,
        .api = &.{"Date.fromDays"},
        .terms = &.{ "calendar", "day", "Date" },
        .use = "Pick a day, such as for an event.",
        .keys = "Z/C moves a day.",
        .result = "Crossing the end of a month says so. Dec 31 leads to Jan 1.",
    },
    .file = "date_picker",
});
