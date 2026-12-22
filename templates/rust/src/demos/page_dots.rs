//! Page dots: which page of several is showing, at the right of the hint bar. The pages turn with L
//! and M and go round, as on Home.

use crate::demo::{Category, Demo, Info, Kind, Reply};
use qubix::{nav, DescriptionListOptions, Hint, Justify, Key, Nav, Role, Space, TabsState, Ui};

pub static INFO: Info = Info {
    name: "Page Dots",
    category: Category::Widgets,
    kind: Kind::Component,
    api: &["ui.pages", "PageIndicator", "TabsState.pages"],
    terms: &["drawHintBar"],
    use_case: "Shows that a screen has more pages, and which one you are on.",
    keys: "L/M or Z/C turns the pages, which go round. F/X adds or removes one, up to six.",
    result: "The highlighted dot follows the page. A held key stops at the last one.",
};

const LABELS: [&str; 2] = ["Page  L/M", "Pages  F/X"];
const MOST: usize = 6;

pub struct PageDots {
    pages: TabsState,
    count: usize,
}

impl Default for PageDots {
    fn default() -> Self {
        PageDots { pages: TabsState { pages: true, ..TabsState::new() }, count: 3 }
    }
}

impl Demo for PageDots {
    fn handle_key(&mut self, key: &Key) -> Reply {
        if self.pages.handle_key(key, self.count).is_some() {
            return Reply::Stay;
        }
        if !key.down {
            return Reply::Stay;
        }
        match nav(key) {
            Some(Nav::Up) => self.count = (self.count + 1).min(MOST),
            Some(Nav::Down) => {
                self.count = (self.count - 1).max(1);
                self.pages.selected = self.pages.selected.min(self.count as u32 - 1);
            }
            Some(Nav::Back) => return Reply::Leave,
            Some(Nav::Left | Nav::Right | Nav::Enter) | None => {}
        }
        Reply::Stay
    }

    fn view(&self, ui: &mut Ui) {
        ui.hints(&[Hint { key: "L/M", action: "Page" }, Hint { key: "F/X", action: "Pages" }]);
        ui.pages(self.count as u32, self.pages.selected);
        let page = ui.print(format_args!("{} of {}", self.pages.selected + 1, self.count));
        let pages = ui.print(format_args!("{}", self.count));
        ui.add([
            ui.column().padding(Space::Small).gap(Space::Large).children([
                ui.text("Pages: a Count and the Current One").color(Role::Highlight),
                ui.description_list(&LABELS, &[&page, &pages], DescriptionListOptions::default()),
            ]),
            ui.spacer(),
            // Over the dots, at the right end of the hint bar.
            ui.row().justify(Justify::End).padding(Space::Small).child(ui.text("Live Demo  v").color(Role::Highlight)),
        ]);
    }
}
