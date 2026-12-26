//! Device status: everything the host reports, in one readout.

use crate::demo::{Category, Demo, Info, Kind, Reply};
use qubix::{key, Date, DescriptionListOptions, Key, Role, Space, Ui};

pub static INFO: Info = Info {
    name: "Device Status",
    category: Category::Runtime,
    kind: Kind::Helper,
    api: &["Context.status", "ui.descriptionList"],
    terms: &["DeviceStatus", "context", "clock", "uptime", "wifi"],
    use_case: "Every render gets the device status in its context. No polling needed.",
    keys: "Change values in the emulator panel and watch the readout.",
    result: "Each change arrives as an event and shows in the next frame.",
};

const LABELS: [&str; 5] = ["Clock", "Date", "Battery", "Wi-Fi", "Up"];

pub struct DeviceStatus;

impl Demo for DeviceStatus {
    fn handle_key(&mut self, key: &Key) -> Reply {
        if key.down && key.is(key::ESC) {
            return Reply::Leave;
        }
        Reply::Stay
    }

    fn view(&self, ui: &mut Ui) {
        ui.hint("Esc", "Back");
        let status = ui.status;
        let clock = ui.print(format_args!("{:02}:{:02}", status.hour, status.minute));
        let date = Date { year: status.year, month: status.month, day: status.day }.print();
        let power = if status.charging {
            " Charging"
        } else if status.plugged {
            " Plugged In"
        } else {
            ""
        };
        // While the battery doesn't answer, `battery` is an old charge.
        let battery = if status.battery_unknown {
            ui.print(format_args!("Unknown"))
        } else {
            ui.print(format_args!("{}%{power}", status.battery))
        };
        let wifi = ui.print(format_args!("{} of 4", status.wifi));
        let up = ui.print(format_args!("{} h {} min", status.uptime / 60, status.uptime % 60));
        ui.add(ui.column().padding(Space::Small).gap(Space::Large).children([
            ui.text("The Device Status").color(Role::Highlight),
            ui.description_list(&LABELS, &[&clock, &date, &battery, &wifi, &up], DescriptionListOptions::default()),
        ]));
    }
}
