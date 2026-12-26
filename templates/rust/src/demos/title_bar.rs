//! Title bar: the title on the left; signal, clock and battery on the right.

use crate::demo::{Category, Demo, Info, Kind, Reply};
use qubix::{nav, DescriptionListOptions, Hint, Key, Nav, Role, Space, Ui};

pub static INFO: Info = Info {
    name: "Title Bar",
    category: Category::Widgets,
    kind: Kind::Component,
    api: &["ui.title", "drawTitleBar", "Context.status"],
    terms: &["battery", "clock"],
    use_case: "The title names the screen. The right side shows the device.",
    keys: "Z/C changes Wi-Fi, F the battery, X the charging and Enter the clock.",
    result: "The clock stays put whatever the battery shows. No bars: Wi-Fi is off.",
};

const LABELS: [&str; 4] = ["Wi-Fi  Z/C", "Battery  F", "Charging  X", "Clock  Ent"];

/// A simulated device, so that the demo works without hardware.
pub struct TitleBar {
    wifi: u8,
    charging: bool,
    full: bool,
    late: bool,
}

impl Default for TitleBar {
    fn default() -> Self {
        TitleBar { wifi: 3, charging: false, full: false, late: false }
    }
}

impl Demo for TitleBar {
    fn handle_key(&mut self, key: &Key) -> Reply {
        if !key.down {
            return Reply::Stay;
        }
        match nav(key) {
            Some(Nav::Left) => self.wifi = self.wifi.saturating_sub(1),
            Some(Nav::Right) => self.wifi = (self.wifi + 1).min(4),
            Some(Nav::Up) => self.full = !self.full,
            Some(Nav::Down) => self.charging = !self.charging,
            Some(Nav::Enter) => self.late = !self.late,
            Some(Nav::Back) => return Reply::Leave,
            None => {}
        }
        Reply::Stay
    }

    fn view(&self, ui: &mut Ui) {
        ui.title("qubix@cp0:~$");
        ui.status.wifi = self.wifi;
        ui.status.charging = self.charging;
        ui.status.plugged = self.charging;
        ui.status.battery = if self.full { 100 } else { 82 };
        ui.status.battery_unknown = false;
        (ui.status.hour, ui.status.minute) = if self.late { (23, 59) } else { (14, 7) };
        ui.hints(&[
            Hint { key: "Z/C", action: "Wi-Fi" },
            Hint { key: "X", action: "Charge" },
            Hint { key: "F", action: "Full" },
            Hint { key: "Ent", action: "Clock" },
        ]);
        let bars = ui.print(format_args!("{} of 4 Bars", self.wifi));
        let values = [
            &*bars,
            if self.full { "100%" } else { "82%" },
            if self.charging { "On" } else { "Off" },
            if self.late { "23:59" } else { "14:07" },
        ];
        ui.add(ui.column().padding(Space::Small).gap(Space::Large).children([
            ui.text("^ Live Demo: Title Bar").color(Role::Highlight),
            ui.description_list(&LABELS, &values, DescriptionListOptions::default()),
        ]));
    }
}
