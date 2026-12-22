//! Chart: values over time, with a cursor that reads one exactly. Dense shows 30
//! samples with a small gap, labelled guide lines and a threshold.

use crate::control::{self, guide_picks_states, states, Control};
use crate::demo::{Category, Demo, Info, Kind, Reply};
use qubix::{ChartGuide, ChartOptions, ChartStyle, Font, Hint, Justify, Key, Role, Space, Ui};

pub static INFO: Info = Info {
    name: "Chart",
    category: Category::Data,
    kind: Kind::Component,
    api: &["ui.chart"],
    terms: &["graph", "bars", "line", "history", "signal"],
    use_case: "Show a history of values, such as Wi-Fi signal.",
    keys: "Z/C moves the cursor.",
    result: "The selected sample gives its exact value beside the chart.",
};

/// Wi-Fi signal in dBm. The chart shows -80 at the bottom and -40 at the top.
const SAMPLES: [i32; 8] = [-62, -58, -71, -55, -49, -60, -52, -47];
/// One sample a day for the Dense state, where those from -50 up stand out.
const MONTH: [i32; 30] = [
    -68, -66, -71, -64, -62, -67, -73, -70, -65, -58, -54, -57, -63, -69, -74, -72, -66, -61, -55, -49, -46, -51, -59,
    -65, -68, -62, -56, -52, -48, -53,
];
const GUIDES: [ChartGuide; 2] = [ChartGuide { value: -50, label: "-50" }, ChartGuide { value: -70, label: "-70" }];

states!(State: Normal, Line, Dense, Disabled);

pub struct Chart {
    control: Control<State>,
    cursor: usize,
}

impl Default for Chart {
    fn default() -> Self {
        Chart { control: Control::default(), cursor: SAMPLES.len() - 1 }
    }
}

impl Chart {
    fn shown(&self) -> &'static [i32] {
        if self.control.state() == State::Dense {
            &MONTH
        } else {
            &SAMPLES
        }
    }
}

impl Demo for Chart {
    guide_picks_states!();

    fn state_changed(&mut self) {
        self.cursor = self.shown().len() - 1;
    }

    fn handle_key(&mut self, key: &Key) -> Reply {
        if let Some(reply) = self.control.handle_key(key) {
            return reply;
        }
        if control::step(key) == 0 || self.control.refused() {
            return Reply::Stay;
        }
        self.cursor = control::cycle(self.cursor, self.shown().len(), key);
        Reply::Stay
    }

    fn view(&self, ui: &mut Ui) {
        let dense = self.control.state() == State::Dense;
        let options = ChartOptions {
            low: -80,
            high: -40,
            cursor: Some(self.cursor),
            style: if self.control.state() == State::Line { ChartStyle::Points } else { ChartStyle::Bars },
            disabled: self.control.disabled(),
            threshold: dense.then_some(-50),
            gap: if dense { Space::Tiny } else { Space::Medium },
            guides: if dense { &GUIDES } else { &[] },
            unlit: if dense { Role::Icon } else { Role::Main },
        };
        self.control.view(
            ui,
            &[Hint { key: "Z/C", action: "Sample" }],
            ui.row().fill_width().fill_height().gap(Space::Large).children([
                ui.chart(self.shown(), options),
                ui.column().justify(Justify::Center).gap(Space::Small).children([
                    ui.textf(format_args!("{} dBm", self.shown()[self.cursor])).color(Role::Name),
                    ui.text("Signal").font(Font::Small),
                ]),
            ]),
        );
    }
}
