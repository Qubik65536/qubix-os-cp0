//! Rating: a few stars that Z and C add or remove. Zero clears it.

use crate::control::{guide_picks_states, states, Control, DISABLED_RESULT};
use crate::demo::{Category, Demo, Info, Kind, Reply};
use qubix::{Align, FieldOutcome, Key, RangeKey, RangeState, RatingOptions, Role, Space, Ui};

pub static INFO: Info = Info {
    name: "Rating",
    category: Category::Actions,
    kind: Kind::Component,
    api: &["ui.rating", "StepperState"],
    terms: &["stars", "favourite", "score"],
    use_case: "Give a quick score, such as for a track.",
    keys: "Z/C removes or adds a star.",
    result: "It stops at zero and at the most stars. Zero clears the rating.",
};

states!(State: Normal, ThreeStars, Disabled);

pub struct Rating {
    control: Control<State>,
    /// The kit's state counts the stars, stays within zero and the most, and gives the hint.
    stars: RangeState,
}

impl Default for Rating {
    fn default() -> Self {
        let keys = RangeState::DEFAULT_KEYS.group(RangeKey::Less, RangeKey::More, "-/+");
        Rating { control: Control::default(), stars: RangeState { keys, ..RangeState::new(0, 5, 1, 3) } }
    }
}

impl Demo for Rating {
    guide_picks_states!();

    fn state_changed(&mut self) {
        self.stars.max = if self.control.state() == State::ThreeStars { 3 } else { 5 };
        self.stars.value = self.stars.value.min(self.stars.max);
        self.stars.disabled = self.control.disabled();
    }

    fn handle_key(&mut self, key: &Key) -> Reply {
        if let Some(reply) = self.control.handle_key(key) {
            return reply;
        }
        let outcome = self.stars.handle_key(key);
        let cleared = if self.stars.value == 0 { "Rating Cleared" } else { "" };
        match outcome {
            FieldOutcome::Ignored => {}
            FieldOutcome::Used if self.stars.disabled => self.control.result = DISABLED_RESULT.into(),
            FieldOutcome::Used | FieldOutcome::Changed => self.control.result = cleared.into(),
        }
        Reply::Stay
    }

    fn view(&self, ui: &mut Ui) {
        let (stars, most) = (self.stars.value, self.stars.max);
        ui.add_hints(&self.stars.hints());
        self.control.view(
            ui,
            &[],
            ui.column().alignment(Align::Center).gap(Space::Medium).children([
                ui.rating(stars as usize, most as usize, RatingOptions { disabled: self.stars.disabled }),
                ui.textf(format_args!("{stars} of {most}")).color(Role::Name),
            ]),
        );
    }
}
