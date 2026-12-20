//! Wallpaper: the Qubix cube, or the plain grid of dots, behind the content.

use crate::demo::{Category, Demo, Info, Reply};
use crate::qubix::{key, nav, Hint, Key, Role, Space, Ui, CONTENT};

pub static INFO: Info = Info {
    name: "Wallpaper",
    category: Category::Style,
    terms: &["wallpaper", "drawDots", "background", "cube"],
    use_case: "Fill space that has no content, such as the end of a short page.",
    keys: "Z/C switches between the cube and the dots.",
    result: "Both use the wallpaper role, so they change with the theme.",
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
        ui.hints(&[Hint { key: "z/c", action: "switch" }, Hint { key: "esc", action: "back" }]);
        let cube = self.cube;
        // Behind the content: the wallpaper over the whole space between the bars, or the dots alone.
        let behind = ui.paint(move |canvas, _, theme| {
            if cube {
                canvas.wallpaper(CONTENT);
            } else {
                canvas.clear(theme.background);
                canvas.dots();
            }
        });
        ui.add(
            behind
                .grow()
                .padding(Space::Small)
                .child(ui.text(if self.cube { "the wallpaper" } else { "the dots alone" }).color(Role::Highlight)),
        );
    }
}
