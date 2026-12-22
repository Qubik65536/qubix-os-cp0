//! Number input: a whole number within limits, changed with Z and C.

use crate::control::{guide_picks_states, states, Control, DISABLED_RESULT};
use crate::demo::{Category, Demo, Info, Kind, Reply};
use qubix::{Align, ButtonOptions, FieldOutcome, Key, RangeKey, RangeState, Role, Space, Ui};

pub static INFO: Info = Info {
    name: "Number Input",
    category: Category::Fields,
    kind: Kind::Helper,
    api: &["StepperState", "ui.button"],
    terms: &["stepper", "quantity", "spin box", "count"],
    use_case: "Set a small quantity, such as the number of copies.",
    keys: "Z/C changes it.",
    result: "It never leaves 1 to 99, and says so at either end.",
};

states!(State: Normal, Step5, Disabled);

pub struct NumberInput {
    control: Control<State>,
    /// The kit's state steps it, stays within its limits and gives the hint.
    copies: RangeState,
}

impl Default for NumberInput {
    fn default() -> Self {
        let keys = RangeState::DEFAULT_KEYS.group(RangeKey::Less, RangeKey::More, "-/+");
        NumberInput { control: Control::default(), copies: RangeState { keys, ..RangeState::new(1, 99, 1, 1) } }
    }
}

impl Demo for NumberInput {
    guide_picks_states!();

    fn state_changed(&mut self) {
        self.copies.step = if self.control.state() == State::Step5 { 5 } else { 1 };
        self.copies.disabled = self.control.disabled();
    }

    fn handle_key(&mut self, key: &Key) -> Reply {
        if let Some(reply) = self.control.handle_key(key) {
            return reply;
        }
        match self.copies.handle_key(key) {
            FieldOutcome::Ignored => {}
            FieldOutcome::Used => {
                self.control.result =
                    if self.copies.disabled { DISABLED_RESULT } else { "It stays within 1 to 99." }.into()
            }
            FieldOutcome::Changed => self.control.result = "".into(),
        }
        Reply::Stay
    }

    fn view(&self, ui: &mut Ui) {
        let disabled = self.control.disabled();
        let label = ui.print(format_args!("- {} +", self.copies.value));
        ui.add_hints(&self.copies.hints());
        self.control.view(
            ui,
            &[],
            ui.row().gap(Space::Large).alignment(Align::Center).disabled(disabled).children([
                ui.text("Copies").color(Role::Name),
                ui.button(&label, ButtonOptions { primary: false, disabled }),
            ]),
        );
    }
}
