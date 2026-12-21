//! Page dots: which page of several is showing, at the right of the hint bar.

use crate::demo::{Category, Demo, Info, Kind, Reply};
use qubix::{nav, DescriptionListOptions, Hint, Justify, Key, Nav, Role, Space, Ui};

pub static INFO: Info = Info {
    name: "Page dots",
    category: Category::Widgets,
    kind: Kind::Component,
    api: &["ui.pages", "PageIndicator"],
    terms: &["drawHintBar"],
    use_case: "Shows that a screen has more pages, and which one you are on.",
    keys: "Z/C changes the page. F/X adds or removes pages, from one to six.",
    result: "The highlighted dot follows the page. One page still shows one dot.",
};

const LABELS: [&str; 2] = ["Page  z/c", "Pages  f/x"];
const MOST: usize = 6;

pub struct PageDots {
    count: usize,
    current: usize,
}

impl Default for PageDots {
    fn default() -> Self {
        PageDots { count: 3, current: 0 }
    }
}

impl Demo for PageDots {
    fn handle_key(&mut self, key: &Key) -> Reply {
        if !key.down {
            return Reply::Stay;
        }
        match nav(key) {
            Some(Nav::Left) => self.current = self.current.saturating_sub(1),
            Some(Nav::Right) => self.current = (self.current + 1).min(self.count - 1),
            Some(Nav::Up) => self.count = (self.count + 1).min(MOST),
            Some(Nav::Down) => {
                self.count = (self.count - 1).max(1);
                self.current = self.current.min(self.count - 1);
            }
            Some(Nav::Back) => return Reply::Leave,
            Some(Nav::Enter) | None => {}
        }
        Reply::Stay
    }

    fn view(&self, ui: &mut Ui) {
        ui.hints(&[Hint { key: "z/c", action: "page" }, Hint { key: "f/x", action: "pages" }]);
        ui.pages(self.count as u32, self.current as u32);
        let page = ui.print(format_args!("{} of {}", self.current + 1, self.count));
        let pages = ui.print(format_args!("{}", self.count));
        ui.add([
            ui.column().padding(Space::Small).gap(Space::Large).children([
                ui.text("pages: a count and the current one").color(Role::Highlight),
                ui.description_list(&LABELS, &[&page, &pages], DescriptionListOptions::default()),
            ]),
            ui.spacer(),
            // Over the dots, at the right end of the hint bar.
            ui.row().justify(Justify::End).padding(Space::Small).child(ui.text("live demo  v").color(Role::Highlight)),
        ]);
    }
}
