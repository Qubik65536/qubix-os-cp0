//! Device status: everything the host reports, in one readout.

use crate::demo::{Category, Demo, Info, Reply};
use crate::qubix::{key, Canvas, Context, Date, Hint, Key};
use crate::ui;

static INFO: Info = Info {
    name: "Device status",
    category: Category::Runtime,
    file: "device_status",
    terms: &["DeviceStatus", "context", "clock", "uptime", "wifi"],
    use_case: "Every render gets the device status in its context. No polling needed.",
    keys: "Change values in the emulator panel and watch the readout.",
    result: "Each change arrives as an event and shows in the next frame.",
};

pub struct DeviceStatus;

impl Demo for DeviceStatus {
    fn info(&self) -> &'static Info {
        &INFO
    }

    fn handle_key(&mut self, key: &Key) -> Reply {
        if key.down && key.is(key::ESC) {
            return Reply::Leave;
        }
        Reply::Stay
    }

    fn render(&self, canvas: &mut Canvas, context: &Context) {
        let theme = context.theme();
        let status = &context.status;
        let date = Date { year: status.year, month: status.month, day: status.day };
        ui::readout(canvas, theme, 0, "Clock", &format!("{:02}:{:02}", status.hour, status.minute));
        ui::readout(canvas, theme, 1, "Date", &date.print());
        let charging = if status.charging { " +" } else { "" };
        ui::readout(canvas, theme, 2, "Battery", &format!("{}%{}", status.battery, charging));
        ui::readout(canvas, theme, 3, "Wi-Fi", &format!("{} of 4", status.wifi));
        ui::readout(canvas, theme, 4, "Up", &format!("{} h {} min", status.uptime / 60, status.uptime % 60));
        canvas.text(ui::LEFT, 28, "the device status", theme.highlight);
        canvas.title_bar("device status");
        canvas.hint_bar(&[Hint { key: "esc", action: "back" }], 0, 0);
    }
}
