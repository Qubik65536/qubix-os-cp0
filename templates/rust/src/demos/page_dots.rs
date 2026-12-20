//! Page dots: which page of several is showing, at the right of the hint bar.

use crate::demo::{Category, Demo, Info, Reply};
use crate::qubix::{key, Canvas, Context, Hint, Key};
use crate::ui::{self, Direction};

static INFO: Info = Info {
    name: "Page dots",
    category: Category::Widgets,
    file: "page_dots",
    terms: &["PageIndicator", "pages", "drawHintBar"],
    use_case: "Shows that a screen has more pages, and which one you are on.",
    keys: "Z/C changes the page. F/X adds or removes pages, from one to six.",
    result: "The highlighted dot follows the page. One page still shows one dot.",
};

pub struct PageDots {
    count: u32,
    current: u32,
}

impl Default for PageDots {
    fn default() -> Self {
        PageDots { count: 3, current: 0 }
    }
}

impl Demo for PageDots {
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
            Some(Direction::Left) => self.current = self.current.saturating_sub(1),
            Some(Direction::Right) => self.current = (self.current + 1).min(self.count - 1),
            Some(Direction::Up) => self.count = (self.count + 1).min(6),
            Some(Direction::Down) => {
                self.count = self.count.saturating_sub(1).max(1);
                self.current = self.current.min(self.count - 1);
            }
            None => {}
        }
        Reply::Stay
    }

    fn render(&self, canvas: &mut Canvas, context: &Context) {
        let theme = context.theme();
        canvas.title_bar("page dots");
        ui::readout(canvas, theme, 0, "Page  z/c", &format!("{} of {}", self.current + 1, self.count));
        ui::readout(canvas, theme, 1, "Pages  f/x", &self.count.to_string());
        canvas.text(ui::LEFT, 26, "pages: a count and the current one", theme.highlight);
        canvas.text(220, 138, "live demo  v", theme.highlight);
        canvas.hint_bar(
            &[Hint { key: "z/c", action: "page" }, Hint { key: "f/x", action: "pages" }],
            self.count,
            self.current,
        );
    }
}
