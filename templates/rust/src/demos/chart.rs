//! Chart: values over time, with a cursor that reads one exactly.

use crate::control::{self, guide_picks_states, states, Control};
use crate::demo::{Category, Demo, Info, Kind, Reply};
use qubix::{ChartOptions, ChartStyle, Font, Hint, Justify, Key, Role, Space, Ui};

pub static INFO: Info = Info {
    name: "Chart",
    category: Category::Data,
    kind: Kind::Component,
    api: &["ui.chart"],
    terms: &["graph", "bars", "line", "history", "signal"],
    use_case: "A history of values, such as Wi-Fi signal.",
    keys: "Z/C moves the cursor.",
    result: "The selected sample gives its exact value beside the chart.",
};

/// Wi-Fi signal in dBm. The chart shows -80 at the bottom and -40 at the top.
const SAMPLES: [i32; 8] = [-62, -58, -71, -55, -49, -60, -52, -47];

states!(State: Normal, Line, Disabled);

pub struct Chart {
    control: Control<State>,
    cursor: usize,
}

impl Default for Chart {
    fn default() -> Self {
        Chart { control: Control::default(), cursor: SAMPLES.len() - 1 }
    }
}

impl Demo for Chart {
    guide_picks_states!();

    fn handle_key(&mut self, key: &Key) -> Reply {
        if let Some(reply) = self.control.handle_key(key) {
            return reply;
        }
        if control::step(key) == 0 || self.control.refused() {
            return Reply::Stay;
        }
        self.cursor = control::cycle(self.cursor, SAMPLES.len(), key);
        Reply::Stay
    }

    fn view(&self, ui: &mut Ui) {
        let options = ChartOptions {
            low: -80,
            high: -40,
            cursor: Some(self.cursor),
            style: if self.control.state() == State::Line { ChartStyle::Points } else { ChartStyle::Bars },
            disabled: self.control.disabled(),
            threshold: None,
        };
        self.control.view(
            ui,
            &[Hint { key: "z/c", action: "sample" }],
            ui.row().fill_width().fill_height().gap(Space::Large).children([
                ui.chart(&SAMPLES, options),
                ui.column().justify(Justify::Center).gap(Space::Small).children([
                    ui.textf(format_args!("{} dBm", SAMPLES[self.cursor])).color(Role::Name),
                    ui.text("signal").font(Font::Small),
                ]),
            ]),
        );
    }
}
