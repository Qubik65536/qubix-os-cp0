//! Slider: a value between two ends. Z and C step it, Fine steps by one.

use crate::control::{guide_picks_states, states, Control, DISABLED_RESULT};
use crate::demo::{Category, Demo, Info, Kind, Reply};
use qubix::{text_width, Align, FieldOutcome, Key, RangeKey, RangeState, Role, SliderOptions, Space, Ui};

pub static INFO: Info = Info {
    name: "Slider",
    category: Category::Fields,
    kind: Kind::Component,
    api: &["ui.slider", "SliderState"],
    terms: &["range", "volume", "value"],
    use_case: "Set a value between two ends, such as volume.",
    keys: "C raises it from 70% to 80%.",
    result: "The same key adds one point in Fine and nothing in Disabled.",
};

states!(State: Normal, Fine, Disabled);

pub struct Slider {
    control: Control<State>,
    /// The kit's state steps it, stays at the ends and gives the hint.
    volume: RangeState,
}

impl Default for Slider {
    fn default() -> Self {
        let keys = RangeState::DEFAULT_KEYS.group(RangeKey::Less, RangeKey::More, "-/+");
        Slider { control: Control::default(), volume: RangeState { keys, ..RangeState::new(0, 100, 10, 70) } }
    }
}

impl Demo for Slider {
    guide_picks_states!();

    fn state_changed(&mut self) {
        self.volume.step = if self.control.state() == State::Fine { 1 } else { 10 };
        self.volume.disabled = self.control.disabled();
    }

    fn handle_key(&mut self, key: &Key) -> Reply {
        if let Some(reply) = self.control.handle_key(key) {
            return reply;
        }
        const AT_END: &str = "At the End";
        let volume = &mut self.volume;
        match volume.handle_key(key) {
            FieldOutcome::Ignored => {}
            FieldOutcome::Used => self.control.result = if volume.disabled { DISABLED_RESULT } else { AT_END }.into(),
            FieldOutcome::Changed => {
                let at_end = volume.value == volume.min || volume.value == volume.max;
                self.control.result = if at_end { AT_END } else { "" }.into();
            }
        }
        Reply::Stay
    }

    fn view(&self, ui: &mut Ui) {
        let disabled = self.control.disabled();
        ui.add_hints(&self.volume.hints());
        self.control.view(
            ui,
            &[],
            ui.column().fill_width().gap(Space::Medium).disabled(disabled).children([
                ui.text("Volume").color(Role::Name),
                ui.row().gap(Space::Medium).alignment(Align::Center).children([
                    ui.slider(self.volume.percent(), SliderOptions { disabled }),
                    // As wide as the widest value, so the track keeps its length.
                    ui.textf(format_args!("{}%", self.volume.value)).width(text_width("100%")).color(Role::Name),
                ]),
            ]),
        );
    }
}
