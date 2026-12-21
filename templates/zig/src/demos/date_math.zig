//! Date math: days since 1970 to a date and its weekday.

const kit = @import("kit");
const Demo = @import("../demo.zig").Demo;
const Reply = @import("../demo.zig").Reply;

const DateMath = struct {
    /// Dec 18, 2026, as days since Jan 1, 1970.
    days: u47 = 20805,

    pub fn handleKey(self: *DateMath, event: kit.KeyEvent) Reply {
        if (!event.down) return .stay;
        if (event.is(.esc)) return .leave;
        if (kit.nav(event)) |to| switch (to) {
            .left => self.days -|= 1,
            .right => self.days += 1,
            .up => self.days += 365,
            .down => self.days -|= 365,
            .enter, .back => {},
        };
        return .stay;
    }

    pub fn view(self: *const DateMath, ui: *kit.Ui) void {
        ui.hints(&.{
            .{ .key = "z/c", .action = "day" },
            .{ .key = "f/x", .action = "year" },
            .{ .key = "esc", .action = "back" },
        });
        const date = kit.Date.fromDays(self.days);
        var printed: [12]u8 = undefined;
        // The clock font has digits only; a date has letters.
        ui.add(ui.column().padding(.small).gap(.large).children(.{
            ui.column().gap(.medium).children(.{
                ui.text(ui.keepBytes(date.print(&printed))).color(.name),
                ui.text(date.weekday()).color(.highlight),
            }),
            ui.column().gap(.small).children(.{
                ui.textf("day {d} since Jan 1, 1970", .{self.days}),
                ui.textf("{d:0>4}-{d:0>2}-{d:0>2}", .{ date.year, date.month, date.day }),
            }),
        }));
    }
};

pub const demo = Demo.of(DateMath, .{
    .info = .{
        .name = "Date math",
        .category = .runtime,
        .kind = .helper,
        .api = &.{ "Date", "Date.fromDays" },
        .terms = &.{ "weekday", "print", "calendar" },
        .use = "Dates are written Dec 18, 2026 everywhere. The kit does the calendar.",
        .keys = "Z/C moves a day. F/X moves 365 days.",
        .result = "Feb 29 appears in leap years only. The weekday follows.",
    },
    .file = "date_math",
});
