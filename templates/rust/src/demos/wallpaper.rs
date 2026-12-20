//! Wallpaper: the Qubix cube, or the plain grid of dots, behind the content.

use crate::demo::{Category, Demo, Info, Reply};
use crate::qubix::{key, Canvas, Context, Hint, Key, Rect};
use crate::ui;

static INFO: Info = Info {
    name: "Wallpaper",
    category: Category::Style,
    file: "wallpaper",
    terms: &["wallpaper", "drawDots", "background", "cube"],
    use_case: "Fill space that has no content, such as the end of a short page.",
    keys: "Z/C switches between the cube and the dots.",
    result: "Both use the wallpaper role, so they change with the theme.",
};

/// The space between the title bar and the hint bar, where the wallpaper goes.
const CONTENT: Rect = Rect::new(0, 19, 320, 134);

pub struct Wallpaper {
    cube: bool,
}

impl Default for Wallpaper {
    fn default() -> Self {
        Wallpaper { cube: true }
    }
}

impl Demo for Wallpaper {
    fn info(&self) -> &'static Info {
        &INFO
    }

    fn handle_key(&mut self, key: &Key) -> Reply {
        if !key.down {
            return Reply::Stay;
        }
        if key.is(key::ESC) {
            return Reply::Leave;
        }
        if ui::direction(key).is_some() || key.is(key::ENTER) {
            self.cube = !self.cube;
        }
        Reply::Stay
    }

    fn render(&self, canvas: &mut Canvas, context: &Context) {
        let theme = context.theme();
        if self.cube {
            canvas.wallpaper(CONTENT);
        } else {
            canvas.clear(theme.background);
            canvas.dots();
        }
        canvas.text(ui::LEFT, 30, if self.cube { "the wallpaper" } else { "the dots alone" }, theme.highlight);
        canvas.title_bar("wallpaper");
        canvas.hint_bar(&[Hint { key: "z/c", action: "switch" }, Hint { key: "esc", action: "back" }], 0, 0);
    }
}
