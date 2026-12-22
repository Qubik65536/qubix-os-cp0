//! Toolbar: a row of actions. Z/C moves, Enter applies, and active styles stay marked.

use crate::control::{self, guide_picks_states, states, Control};
use crate::demo::{Category, Demo, Info, Kind, Reply};
use qubix::{key, Align, Element, Hint, Key, Role, Space, TabsState, Ui, ROW_HEIGHT};

pub static INFO: Info = Info {
    name: "Toolbar",
    category: Category::Actions,
    kind: Kind::Recipe,
    api: &["TabsState"],
    terms: &["formatting", "tools", "bold"],
    use_case: "Offer several actions side by side, such as text styles in Editor.",
    keys: "Z/C moves, Enter applies or removes.",
    result: "Applied styles stay filled while the focus moves on.",
};

const TOOLS: [&str; 3] = ["Bold", "Italic", "Code"];

/// A tool: filled while its style applies, framed while it has the focus, so both show at once.
/// Disabled, it is filled as none applies, as a disabled switch is.
fn tool<'frame>(ui: &Ui<'frame>, label: &str, active: bool, focused: bool, disabled: bool) -> Element<'frame> {
    let tool = ui
        .row()
        .height(ROW_HEIGHT)
        .alignment(Align::Center)
        .padding_x(Space::Large)
        .disabled(disabled)
        .background(if active && !disabled { Role::Main } else { Role::Tile })
        .color(if active { Role::TextOnMain } else { Role::Name })
        .child(ui.text(label));
    if focused {
        tool.border(Role::Highlight)
    } else {
        tool
    }
}

states!(State: Normal, Compact, Disabled);

#[derive(Default)]
pub struct Toolbar {
    control: Control<State>,
    focus: TabsState,
    active: [bool; TOOLS.len()],
}

impl Demo for Toolbar {
    guide_picks_states!();

    fn handle_key(&mut self, key: &Key) -> Reply {
        if let Some(reply) = self.control.handle_key(key) {
            return reply;
        }
        if !control::acts(key) || self.control.refused() {
            return Reply::Stay;
        }
        self.focus.handle_key(key, TOOLS.len());
        if key.is(key::ENTER) {
            let active = &mut self.active[self.focus.selected as usize];
            *active = !*active;
            self.control.result = if *active { "Style Applied" } else { "Style Removed" }.into();
        }
        Reply::Stay
    }

    fn view(&self, ui: &mut Ui) {
        let row = ui.row().gap(Space::Small);
        for (index, (name, active)) in TOOLS.iter().zip(self.active).enumerate() {
            let label = if self.control.state() == State::Compact { &name[..1] } else { name };
            row.child(tool(ui, label, active, index == self.focus.selected as usize, self.control.disabled()));
        }
        self.control.view(ui, &[Hint { key: "Z/C", action: "Move" }, Hint { key: "Ent", action: "Apply" }], row);
    }
}
