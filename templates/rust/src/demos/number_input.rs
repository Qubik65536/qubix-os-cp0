//! Number input: a whole number within limits, changed with Z and C.

use crate::control::{self, guide_picks_states, states, Control};
use crate::demo::{Category, Demo, Info, Kind, Reply};
use qubix::{Align, ButtonOptions, Hint, Key, Role, Space, Ui};

pub static INFO: Info = Info {
    name: "Number input",
    category: Category::Fields,
    kind: Kind::Recipe,
    api: &["ui.button"],
    terms: &["stepper", "quantity", "spin box", "count"],
    use_case: "A small quantity, such as the number of copies.",
    keys: "Z/C changes it.",
    result: "It never leaves 1 to 99, and says so at either end.",
};

const LOWEST: i32 = 1;
const HIGHEST: i32 = 99;

states!(State: Normal, Step5, Disabled);

pub struct NumberInput {
    control: Control<State>,
    value: i32,
}

impl Default for NumberInput {
    fn default() -> Self {
        NumberInput { control: Control::default(), value: 1 }
    }
}

impl Demo for NumberInput {
    guide_picks_states!();

    fn handle_key(&mut self, key: &Key) -> Reply {
        if let Some(reply) = self.control.handle_key(key) {
            return reply;
        }
        if control::step(key) == 0 || self.control.refused() {
            return Reply::Stay;
        }
        let before = self.value;
        let amount = if self.control.state() == State::Step5 { 5 } else { 1 };
        self.value = control::adjust(self.value, amount, LOWEST, HIGHEST, key);
        self.control.result = if self.value == before { "Stays within 1 to 99" } else { "" }.into();
        Reply::Stay
    }

    fn view(&self, ui: &mut Ui) {
        let disabled = self.control.disabled();
        let label = ui.print(format_args!("- {} +", self.value));
        self.control.view(
            ui,
            &[Hint { key: "z/c", action: "-/+" }],
            ui.row().gap(Space::Large).alignment(Align::Center).disabled(disabled).children([
                ui.text("Copies").color(Role::Name),
                ui.button(&label, ButtonOptions { primary: false, disabled }),
            ]),
        );
    }
}
