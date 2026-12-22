//! Steps: where you are in a sequence, and what blocks the next step.

use crate::control::{self, guide_picks_states, states, Control};
use crate::demo::{Category, Demo, Info, Kind, Reply};
use qubix::{Hint, Key, StepsOptions, Ui};

pub static INFO: Info = Info {
    name: "Steps",
    category: Category::Navigation,
    kind: Kind::Component,
    api: &["ui.steps"],
    terms: &["progress", "wizard", "setup", "stepper"],
    use_case: "Show a sequence, such as setup: done, current and still to come.",
    keys: "Z/C moves between steps.",
    result: "An error stops you moving past it until it is fixed.",
};

const NAMES: [&str; 3] = ["Account", "Network", "Done"];
/// The step that fails in the Error state.
const NETWORK: usize = 1;

states!(State: Normal, Error, Disabled);

#[derive(Default)]
pub struct Steps {
    control: Control<State>,
    current: usize,
}

impl Demo for Steps {
    guide_picks_states!();

    fn state_changed(&mut self) {
        self.current = self.current.min(NETWORK);
    }

    fn handle_key(&mut self, key: &Key) -> Reply {
        if let Some(reply) = self.control.handle_key(key) {
            return reply;
        }
        let step = control::step(key);
        if step == 0 || self.control.refused() {
            return Reply::Stay;
        }
        if step > 0 && self.control.state() == State::Error && self.current == NETWORK {
            self.control.result = "Fix Network first.".into();
            return Reply::Stay;
        }
        self.current = (self.current as i32 + step).clamp(0, NAMES.len() as i32 - 1) as usize;
        self.control.result = "".into();
        Reply::Stay
    }

    fn view(&self, ui: &mut Ui) {
        let options = StepsOptions {
            failed: (self.control.state() == State::Error).then_some(NETWORK),
            disabled: self.control.disabled(),
        };
        self.control.view(ui, &[Hint { key: "Z/C", action: "Step" }], ui.steps(&NAMES, self.current, options));
    }
}
