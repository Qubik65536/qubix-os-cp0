//! Colour picker: chooses a colour role, never a literal colour.

use crate::control::{self, guide_picks_states, states, Control};
use crate::demo::{Category, Demo, Info, Kind, Reply};
use qubix::{line_height, text_width, Element, Font, Hint, Key, Role, Space, TabsState, Ui};

pub static INFO: Info = Info {
    name: "Colour Picker",
    category: Category::Fields,
    kind: Kind::Recipe,
    api: &["Role", "TabsState"],
    terms: &["color picker", "colour role", "accent", "swatch"],
    use_case: "Let someone pick a theme colour by its role name.",
    keys: "Z/C chooses a role.",
    result: "The role name names the choice, so it survives a theme change.",
};

/// The roles to choose from, with their names in kit/theme.zig.
const ROLES: [(&str, Role); 4] =
    [("main", Role::Main), ("highlight", Role::Highlight), ("icon", Role::Icon), ("name", Role::Name)];
const SAMPLE: &str = "Aa";

/// A role's colour, framed when it is the chosen one. Contrast shows text in the background
/// colour on it; otherwise an empty box of the same size keeps every swatch one size.
fn swatch<'frame>(ui: &Ui<'frame>, role: Role, contrast: bool, chosen: bool) -> Element<'frame> {
    let inside = if contrast {
        ui.text(SAMPLE).color(Role::Background)
    } else {
        ui.box_().size(text_width(SAMPLE), line_height(Font::Mono))
    };
    let color = ui.row().padding_x(Space::Large).padding_y(Space::Medium).background(role).child(inside);
    let frame = ui.row().padding(Space::Tiny).child(color);
    if chosen {
        frame.border(Role::Name)
    } else {
        frame
    }
}

states!(State: Normal, Contrast, Disabled);

#[derive(Default)]
pub struct ColourPicker {
    control: Control<State>,
    chosen: TabsState,
}

impl Demo for ColourPicker {
    guide_picks_states!();

    fn handle_key(&mut self, key: &Key) -> Reply {
        if let Some(reply) = self.control.handle_key(key) {
            return reply;
        }
        if control::step(key) == 0 || self.control.refused() {
            return Reply::Stay;
        }
        self.chosen.handle_key(key, ROLES.len());
        self.control.result = ROLES[self.chosen.selected as usize].0.into();
        Reply::Stay
    }

    fn view(&self, ui: &mut Ui) {
        let swatches = ui.row().gap(Space::Small);
        for (index, (_, role)) in ROLES.iter().enumerate() {
            let chosen = index == self.chosen.selected as usize;
            swatches.child(swatch(ui, *role, self.control.state() == State::Contrast, chosen));
        }
        self.control.view(
            ui,
            &[Hint { key: "Z/C", action: "Choose" }],
            ui.column()
                .gap(Space::Medium)
                .disabled(self.control.disabled())
                .children([swatches, ui.text(ROLES[self.chosen.selected as usize].0).color(Role::Name)]),
        );
    }
}
