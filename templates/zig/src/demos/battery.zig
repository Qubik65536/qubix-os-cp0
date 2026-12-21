//! Battery: the charge and charging state, as the host reports them.

const kit = @import("kit");
const Demo = @import("../demo.zig").Demo;
const Reply = @import("../demo.zig").Reply;

/// The drawing of a battery: its body, the frame around the charge, and the terminal.
const body_width = 120;
const body_height = 50;
const frame_width = 2;
const terminal_width = 6;
const terminal_height = 20;
/// At this charge or less, the charge shows in the highlight colour.
const low = 20;

const Battery = struct {
    pub fn handleKey(_: *Battery, event: kit.KeyEvent) Reply {
        if (event.down and event.is(.esc)) return .leave;
        return .stay;
    }

    pub fn view(_: *const Battery, ui: *kit.Ui) void {
        ui.hint("esc", "back");
        const status = ui.status;
        // The charge sits a frame's width inside the frame.
        const charge = ui.box().widthPercent(status.battery).fillHeight().background(if (status.battery <= low) .highlight else .main);
        const body = ui.box().size(body_width, body_height).border(.main).borderWidth(frame_width).padding(.small).child(charge);
        ui.add(ui.column().padding(.medium).gap(.large).children(.{
            ui.row().alignment(.center).children(.{
                body,
                ui.box().size(terminal_width, terminal_height).background(.main),
                // The clock font has digits and the colon only, so the sign is in the system font.
                ui.row().alignment(.end).paddingLeft(.large).children(.{
                    ui.textf("{d}", .{status.battery}).font(.clock).color(.name),
                    ui.text("%").color(.name),
                }),
            }),
            ui.text(if (status.charging) "charging" else "on battery"),
            ui.text("Change both in the emulator panel.").wrap(),
        }));
    }
};

pub const demo = Demo.of(Battery, .{
    .info = .{
        .name = "Battery",
        .category = .runtime,
        .kind = .helper,
        .api = &.{"Context.status"},
        .terms = &.{ "battery", "charging", "DeviceStatus" },
        .use = "Show the real charge. The host sends battery and charging events.",
        .keys = "Change the battery and charging in the emulator panel.",
        .result = "The next frame shows the new level. At 20% or less the bar turns orange.",
    },
    .file = "battery",
});
