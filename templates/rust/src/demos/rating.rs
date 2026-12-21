//! Rating: a few stars that Z and C add or remove. Zero clears it.

use crate::control::{self, guide_picks_states, states, Control};
use crate::demo::{Category, Demo, Info, Kind, Reply};
use qubix::{Align, Hint, Key, RatingOptions, Role, Space, Ui};

pub static INFO: Info = Info {
    name: "Rating",
    category: Category::Actions,
    kind: Kind::Component,
    api: &["ui.rating"],
    terms: &["stars", "favourite", "score"],
    use_case: "A quick score, such as for a track.",
    keys: "Z/C removes or adds a star.",
    result: "It stops at zero and at the most stars. Zero clears the rating.",
};

states!(State: Normal, ThreeStars, Disabled);

pub struct Rating {
    control: Control<State>,
    stars: i32,
}

impl Default for Rating {
    fn default() -> Self {
        Rating { control: Control::default(), stars: 3 }
    }
}

impl Rating {
    fn most(&self) -> i32 {
        if self.control.state() == State::ThreeStars {
            3
        } else {
            5
        }
    }
}

impl Demo for Rating {
    guide_picks_states!();

    fn state_changed(&mut self) {
        self.stars = self.stars.min(self.most());
    }

    fn handle_key(&mut self, key: &Key) -> Reply {
        if let Some(reply) = self.control.handle_key(key) {
            return reply;
        }
        if control::step(key) == 0 || self.control.refused() {
            return Reply::Stay;
        }
        self.stars = control::adjust(self.stars, 1, 0, self.most(), key);
        self.control.result = if self.stars == 0 { "Rating cleared" } else { "" }.into();
        Reply::Stay
    }

    fn view(&self, ui: &mut Ui) {
        let (stars, most) = (self.stars, self.most());
        self.control.view(
            ui,
            &[Hint { key: "z/c", action: "-/+" }],
            ui.column().alignment(Align::Center).gap(Space::Medium).children([
                ui.rating(stars as usize, most as usize, RatingOptions { disabled: self.control.disabled() }),
                ui.textf(format_args!("{stars} of {most}")).color(Role::Name),
            ]),
        );
    }
}
