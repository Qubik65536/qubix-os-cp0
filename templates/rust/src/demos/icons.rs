//! Icons: the kit's 24 by 24 icons, one at a time at its real size.

use crate::demo::{Category, Demo, Info, Reply};
use crate::qubix::{icon_count, icon_name, key, text_width, Canvas, Context, Hint, Key};
use crate::ui::{self, Direction};

static INFO: Info = Info {
    name: "Icons",
    category: Category::Style,
    file: "icons",
    terms: &["Icon", "icon.draw", "kit/assets/icons", "icon.txt"],
    use_case: "Icons are text files where # is a pixel, like your app's icon.txt. The kit's are in kit/assets/icons.",
    keys: "Z/C browses every icon.",
    result: "Each icon is centred at 24 by 24 and drawn in the icon role.",
};

#[derive(Default)]
pub struct Icons {
    shown: i32,
}

impl Demo for Icons {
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
        let count = icon_count();
        match ui::direction(key) {
            Some(Direction::Left | Direction::Up) => self.shown = (self.shown + count - 1) % count,
            Some(Direction::Right | Direction::Down) => self.shown = (self.shown + 1) % count,
            None => {}
        }
        Reply::Stay
    }

    fn render(&self, canvas: &mut Canvas, context: &Context) {
        let theme = context.theme();
        // Centred on the screen, not scaled: icons are drawn pixel for pixel.
        canvas.icon(self.shown, 148, 73, theme.icon);
        let name = icon_name(self.shown);
        canvas.text(160 - text_width(name) / 2, 108, name, theme.name);
        let position = format!("{} of {}", self.shown + 1, icon_count());
        canvas.text(160 - text_width(&position) / 2, 126, &position, theme.text);
        canvas.title_bar("icons");
        canvas.hint_bar(&[Hint { key: "z/c", action: "browse" }, Hint { key: "esc", action: "back" }], 0, 0);
    }
}
