//! Wallpaper: the Qubix cube, or a plain background, behind the content.

use crate::demo::{Category, Demo, Info, Kind, Reply};
use qubix::{key, nav, Hint, Key, Role, Space, Ui, CONTENT};

pub static INFO: Info = Info {
    name: "Wallpaper",
    category: Category::Style,
    kind: Kind::Helper,
    api: &["wallpaper.draw", "ui.paint"],
    terms: &["wallpaper", "background", "cube"],
    use_case: "Fill space that has no content, such as the end of a short page.",
    keys: "Z/C switches between the cube and a plain background.",
    result: "Both use roles of the theme, so they change with it.",
};

pub struct Wallpaper {
    cube: bool,
}

impl Default for Wallpaper {
    fn default() -> Self {
        Wallpaper { cube: true }
    }
}

impl Demo for Wallpaper {
    fn handle_key(&mut self, key: &Key) -> Reply {
        if !key.down {
            return Reply::Stay;
        }
        if key.is(key::ESC) {
            return Reply::Leave;
        }
        if nav(key).is_some() {
            self.cube = !self.cube;
        }
        Reply::Stay
    }

    fn view(&self, ui: &mut Ui) {
        ui.hints(&[Hint { key: "Z/C", action: "Switch" }, Hint { key: "Esc", action: "Back" }]);
        let cube = self.cube;
        // Behind the content: the wallpaper over the whole space between the bars, or the background alone.
        let behind = ui.paint(move |canvas, _, theme| {
            if cube {
                canvas.wallpaper(CONTENT);
            } else {
                canvas.clear(theme.background);
            }
        });
        ui.add(
            behind.grow().padding(Space::Small).child(
                ui.text(if self.cube { "The Wallpaper" } else { "The Plain Background" }).color(Role::Highlight),
            ),
        );
    }
}
