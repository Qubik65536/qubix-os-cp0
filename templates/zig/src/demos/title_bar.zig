//! Title bar: the title on the left; signal, clock and battery on the right.

const kit = @import("kit");
const Demo = @import("../demo.zig").Demo;
const Reply = @import("../demo.zig").Reply;

const labels = [_][]const u8{ "Wi-Fi  Z/C", "Battery  F", "Charging  X", "Clock  Ent" };

/// A simulated device, so that the demo works without hardware.
const TitleBar = struct {
    wifi: u3 = 3,
    charging: bool = false,
    full: bool = false,
    late: bool = false,

    pub fn handleKey(self: *TitleBar, event: kit.KeyEvent) Reply {
        if (!event.down) return .stay;
        switch (kit.nav(event) orelse return .stay) {
            .left => self.wifi -|= 1,
            .right => self.wifi = @min(self.wifi + 1, 4),
            .up => self.full = !self.full,
            .down => self.charging = !self.charging,
            .enter => self.late = !self.late,
            .back => return .leave,
        }
        return .stay;
    }

    pub fn view(self: *const TitleBar, ui: *kit.Ui) void {
        ui.title("qubix@cp0:~$");
        ui.status.wifi = self.wifi;
        ui.status.charging = self.charging;
        ui.status.plugged = self.charging;
        ui.status.battery = if (self.full) 100 else 82;
        ui.status.battery_unknown = false;
        ui.status.clock = if (self.late) .{ 23, 59 } else .{ 14, 7 };
        ui.hints(&.{
            .{ .key = "Z/C", .action = "Wi-Fi" },
            .{ .key = "X", .action = "Charge" },
            .{ .key = "F", .action = "Full" },
            .{ .key = "Ent", .action = "Clock" },
        });
        const values = [_][]const u8{
            ui.print("{d} of 4 Bars", .{self.wifi}),
            if (self.full) "100%" else "82%",
            if (self.charging) "On" else "Off",
            if (self.late) "23:59" else "14:07",
        };
        ui.add(ui.column().padding(.small).gap(.large).children(.{
            ui.text("^ Live Demo: Title Bar").color(.highlight),
            ui.descriptionList(&labels, &values, .{}),
        }));
    }
};

pub const demo = Demo.of(TitleBar, .{
    .info = .{
        .name = "Title Bar",
        .category = .widgets,
        .kind = .component,
        .api = &.{ "ui.title", "drawTitleBar", "Context.status" },
        .terms = &.{ "battery", "clock" },
        .use = "The title names the screen. The right side shows the device.",
        .keys = "Z/C changes Wi-Fi, F the battery, X the charging and Enter the clock.",
        .result = "The clock stays put whatever the battery shows. No bars: Wi-Fi is off.",
    },
    .file = "title_bar",
});
