//! Fonts: the three sizes of the kit's monospaced font.

use crate::demo::{Category, Demo, Info, Reply};
use crate::qubix::{advance, cap_height, key, Canvas, Context, Font, Hint, Key, WIDTH};
use crate::ui::{self, Direction};

static INFO: Info = Info {
    name: "Fonts",
    category: Category::Style,
    file: "fonts",
    terms: &["mono", "small", "clock", "Font", "measure", "text"],
    use_case: "One typeface in three sizes: small labels, body text and the big clock.",
    keys: "Z/C switches between small, mono and clock.",
    result: "Mono fits 40 characters on a line. Measures stay the same at every scale.",
};

const FONTS: [(&str, Font); 3] = [("kit.small", Font::Small), ("kit.mono", Font::Mono), ("kit.clock", Font::Clock)];

pub struct Fonts {
    chosen: usize,
}

impl Default for Fonts {
    fn default() -> Self {
        Fonts { chosen: 1 }
    }
}

impl Demo for Fonts {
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
        match ui::direction(key) {
            Some(Direction::Left | Direction::Up) => self.chosen = (self.chosen + FONTS.len() - 1) % FONTS.len(),
            Some(Direction::Right | Direction::Down) => self.chosen = (self.chosen + 1) % FONTS.len(),
            None => {}
        }
        Reply::Stay
    }

    fn render(&self, canvas: &mut Canvas, context: &Context) {
        let theme = context.theme();
        let (name, font) = FONTS[self.chosen];
        canvas.text_in(font, ui::LEFT, 36, "14:07 Qubix", theme.name);
        canvas.text(ui::LEFT, 84, name, theme.highlight);
        let measures = format!("advance {}  cap height {}", advance(font), cap_height(font));
        canvas.text(ui::LEFT, 102, &measures, theme.text);
        canvas.text(ui::LEFT, 120, &format!("{} characters a line", WIDTH / advance(font)), theme.text);
        canvas.title_bar("fonts");
        canvas.hint_bar(&[Hint { key: "z/c", action: "font" }, Hint { key: "esc", action: "back" }], 0, 0);
    }
}
