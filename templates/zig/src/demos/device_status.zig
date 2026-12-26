//! Device status: everything the host reports, in one readout.

const kit = @import("kit");
const Demo = @import("../demo.zig").Demo;
const Reply = @import("../demo.zig").Reply;

const labels = [_][]const u8{ "Clock", "Date", "Battery", "Wi-Fi", "Up" };

const DeviceStatus = struct {
    pub fn handleKey(_: *DeviceStatus, event: kit.KeyEvent) Reply {
        if (event.down and event.is(.esc)) return .leave;
        return .stay;
    }

    pub fn view(_: *const DeviceStatus, ui: *kit.Ui) void {
        ui.hint("Esc", "Back");
        const status = ui.status;
        var date: [12]u8 = undefined;
        const values = [_][]const u8{
            ui.print("{d:0>2}:{d:0>2}", .{ status.clock[0], status.clock[1] }),
            ui.keepBytes(status.date.print(&date)),
            // While the battery doesn't answer, `battery` is an old charge.
            if (status.battery_unknown) "Unknown" else ui.print("{d}%{s}", .{ status.battery, if (status.charging) " Charging" else if (status.plugged) " Plugged In" else "" }),
            ui.print("{d} of 4", .{status.wifi}),
            ui.print("{d} h {d} min", .{ status.uptime / 60, status.uptime % 60 }),
        };
        ui.add(ui.column().padding(.small).gap(.large).children(.{
            ui.text("The Device Status").color(.highlight),
            ui.descriptionList(&labels, &values, .{}),
        }));
    }
};

pub const demo = Demo.of(DeviceStatus, .{
    .info = .{
        .name = "Device Status",
        .category = .runtime,
        .kind = .helper,
        .api = &.{ "Context.status", "ui.descriptionList" },
        .terms = &.{ "DeviceStatus", "context", "clock", "uptime", "wifi" },
        .use = "Every render gets the device status in its context. No polling needed.",
        .keys = "Change values in the emulator panel and watch the readout.",
        .result = "Each change arrives as an event and shows in the next frame.",
    },
    .file = "device_status",
});
