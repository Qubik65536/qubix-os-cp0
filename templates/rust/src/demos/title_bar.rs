//! Title bar: the title on the left; signal, clock and battery on the right.

use crate::demo::{Category, Demo, Info, Reply};
use crate::qubix::{key, Canvas, Context, Hint, Key};
use crate::ui::{self, Direction};

static INFO: Info = Info {
    name: "Title bar",
    category: Category::Widgets,
    file: "title_bar",
    terms: &["drawTitleBar", "status", "battery", "clock"],
    use_case: "The title names the screen. The right side shows the device.",
    keys: "Z/C: Wi-Fi bars. F: full battery. X: charging. Enter: a later clock.",
    result: "The clock stays put whatever the battery shows. No bars: Wi-Fi off.",
};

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
    fn info(&self) -> &'static Info {
        &INFO
    }

    fn handle_key(&mut self, key: &Key) -> Reply {
        if !key.down {
            return Reply::Stay;
        }
        if key.is(key::ESC) {
            return Reply::Leave;
        }
        if key.is(key::ENTER) {
            self.late = !self.late;
        }
        match ui::direction(key) {
            Some(Direction::Left) => self.wifi = self.wifi.saturating_sub(1),
            Some(Direction::Right) => self.wifi = (self.wifi + 1).min(4),
            Some(Direction::Up) => self.full = !self.full,
            Some(Direction::Down) => self.charging = !self.charging,
            None => {}
        }
        Reply::Stay
    }

    fn render(&self, canvas: &mut Canvas, context: &Context) {
        let theme = context.theme();
        let mut status = context.status;
        status.wifi = self.wifi;
        status.charging = self.charging;
        status.battery = if self.full { 100 } else { 82 };
        (status.hour, status.minute) = if self.late { (23, 59) } else { (14, 7) };
        canvas.title_bar_status("qubix@cp0:~$", &status);
        canvas.text(ui::LEFT, 26, "^ live demo: title bar", theme.highlight);
        ui::readout(canvas, theme, 0, "Wi-Fi  z/c", &format!("{} of 4 bars", self.wifi));
        ui::readout(canvas, theme, 1, "Battery  f", if self.full { "100%" } else { "82%" });
        ui::readout(canvas, theme, 2, "Charging  x", if self.charging { "on" } else { "off" });
        ui::readout(canvas, theme, 3, "Clock  ent", if self.late { "23:59" } else { "14:07" });
        let hints = [
            Hint { key: "z/c", action: "wifi" },
            Hint { key: "x", action: "charge" },
            Hint { key: "f", action: "full" },
            Hint { key: "ent", action: "clock" },
        ];
        canvas.hint_bar(&hints, 0, 0);
    }
}
