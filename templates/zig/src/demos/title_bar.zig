//! Title bar: the title on the left; signal, clock and battery on the right.

const kit = @import("kit");
const Demo = @import("../demo.zig").Demo;
const Reply = @import("../demo.zig").Reply;

const labels = [_][]const u8{ "Wi-Fi  z/c", "Battery  f", "Charging  x", "Clock  ent" };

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
        ui.status.battery = if (self.full) 100 else 82;
        ui.status.clock = if (self.late) .{ 23, 59 } else .{ 14, 7 };
        ui.hints(&.{
            .{ .key = "z/c", .action = "wifi" },
            .{ .key = "x", .action = "charge" },
            .{ .key = "f", .action = "full" },
            .{ .key = "ent", .action = "clock" },
        });
        const values = [_][]const u8{
            ui.print("{d} of 4 bars", .{self.wifi}),
            if (self.full) "100%" else "82%",
            if (self.charging) "on" else "off",
            if (self.late) "23:59" else "14:07",
        };
        ui.add(ui.column().padding(.small).gap(.large).children(.{
            ui.text("^ live demo: title bar").color(.highlight),
            ui.descriptionList(&labels, &values, .{}),
        }));
    }
};

pub const demo = Demo.of(TitleBar, .{
    .info = .{
        .name = "Title bar",
        .category = .widgets,
        .kind = .component,
        .api = &.{ "ui.title", "drawTitleBar", "Context.status" },
        .terms = &.{ "battery", "clock" },
        .use = "The title names the screen. The right side shows the device.",
        .keys = "Z/C: Wi-Fi bars. F: full battery. X: charging. Enter: a later clock.",
        .result = "The clock stays put whatever the battery shows. No bars: Wi-Fi off.",
    },
    .file = "title_bar",
});
