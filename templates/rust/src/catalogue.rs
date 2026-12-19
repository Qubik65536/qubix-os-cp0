//! The catalogue: twelve categories on two pages, the demos of each, search across all of
//! them, and a guide for every demo. Fn+H opens the guide, Esc goes back.

use crate::demo::{Category, Demo, Reply};
use crate::demos;
use crate::qubix::{key, Canvas, Context, Hint, Key, Rect};
use crate::ui::{self, Direction};

const LIST_ROWS: usize = 5;
const SEARCH_ROWS: usize = 4;
const ROW_HEIGHT: i32 = 26;
const MAX_QUERY: usize = 24;

#[derive(Clone, Copy, PartialEq, Eq, Debug)]
enum View {
    Grid,
    List,
    Search,
    Demo,
}

pub struct Catalogue {
    demos: Vec<Box<dyn Demo>>,
    view: View,
    category: usize,
    /// The selected demo in each category's list, kept while you look elsewhere.
    rows: [usize; 12],
    query: String,
    found: usize,
    search_from: View,
    open: usize,
    open_from: View,
    guide: bool,
}

fn contains(text: &str, part: &str) -> bool {
    text.to_lowercase().contains(&part.to_lowercase())
}

fn draw_rows(canvas: &mut Canvas, demos: &[Box<dyn Demo>], top: i32, rows: usize, indexes: &[usize], selected: usize) {
    let first = (selected + 1).saturating_sub(rows);
    for (position, index) in indexes.iter().enumerate().skip(first).take(rows) {
        let rect = Rect::new(4, top + (position - first) as i32 * ROW_HEIGHT, 312, ROW_HEIGHT);
        canvas.list_item(rect, None, demos[*index].info().name, position == selected);
    }
}

impl Catalogue {
    pub fn new() -> Self {
        Catalogue {
            demos: demos::all(),
            view: View::Grid,
            category: 0,
            rows: [0; 12],
            query: String::new(),
            found: 0,
            search_from: View::Grid,
            open: 0,
            open_from: View::List,
            guide: false,
        }
    }

    /// The demos of a category, as indexes into the index.
    fn in_category(&self, category: usize) -> Vec<usize> {
        (0..self.demos.len()).filter(|index| self.demos[*index].info().category == Category::ALL[category]).collect()
    }

    /// Demos for a query, as on Home: names that start with it come first, then other matches.
    fn search(&self, query: &str) -> Vec<usize> {
        let lower = query.to_lowercase();
        let starts = |index: &usize| self.demos[*index].info().name.to_lowercase().starts_with(&lower);
        let other = |index: &usize| {
            let info = self.demos[*index].info();
            contains(info.name, query) || info.terms.iter().any(|term| contains(term, query))
        };
        let all = 0..self.demos.len();
        all.clone().filter(starts).chain(all.filter(|index| !starts(index) && other(index))).collect()
    }

    fn open_demo(&mut self, index: usize, from: View) {
        self.open = index;
        self.open_from = from;
        self.guide = false;
        self.view = View::Demo;
    }

    fn start_search(&mut self) {
        self.search_from = self.view;
        self.query.clear();
        self.found = 0;
        self.view = View::Search;
    }

    fn grid_key(&mut self, key: &Key) -> bool {
        if let Some(to) = ui::direction(key) {
            self.category = ui::turn_page(self.category, to, Category::ALL.len());
        } else if key.is(key::ENTER) {
            self.view = View::List;
        } else if key.is(key::SPACE) {
            self.start_search();
        } else if key.is(key::ESC) {
            return true;
        }
        false
    }

    fn list_key(&mut self, key: &Key) {
        let listed = self.in_category(self.category);
        let selected = self.rows[self.category];
        match ui::direction(key) {
            Some(Direction::Up) => self.rows[self.category] = selected.saturating_sub(1),
            Some(Direction::Down) if selected + 1 < listed.len() => self.rows[self.category] += 1,
            Some(_) => {}
            None if key.is(key::ENTER) && !listed.is_empty() => self.open_demo(listed[selected], View::List),
            None if key.is(key::SPACE) => self.start_search(),
            None if key.is(key::ESC) => self.view = View::Grid,
            None => {}
        }
    }

    fn search_key(&mut self, key: &Key) {
        let found = self.search(&self.query);
        if let Some(character) = key.character() {
            if !key.ctrl && !key.alt && self.query.len() < MAX_QUERY {
                self.query.push(character);
                self.found = 0;
            }
            return;
        }
        match key.named {
            key::SPACE if self.query.len() < MAX_QUERY => self.query.push(' '),
            key::BACKSPACE => {
                self.query.pop();
                self.found = 0;
            }
            key::UP => self.found = self.found.saturating_sub(1),
            key::DOWN if self.found + 1 < found.len() => self.found += 1,
            key::ENTER if !found.is_empty() => self.open_demo(found[self.found], View::Search),
            key::ESC => self.view = self.search_from,
            _ => {}
        }
    }

    fn demo_key(&mut self, key: &Key) {
        if key.down && key.is(key::HELP) {
            self.guide = !self.guide;
        } else if self.guide {
            if key.down && key.is(key::ESC) {
                self.guide = false;
            }
        } else if self.demos[self.open].handle_key(key) == Reply::Leave {
            self.view = self.open_from;
        }
    }

    /// Returns true when the app should quit.
    pub fn handle_key(&mut self, key: &Key) -> bool {
        // A demo sees releases too, for keys that are held.
        if self.view == View::Demo {
            self.demo_key(key);
            return false;
        }
        if !key.down {
            return false;
        }
        match self.view {
            View::Grid => return self.grid_key(key),
            View::List => self.list_key(key),
            View::Search => self.search_key(key),
            View::Demo => {}
        }
        false
    }

    /// Only an open demo that is animating asks for time. A closed or paused one never does.
    pub fn tick_interval(&self) -> Option<u32> {
        if self.view != View::Demo || self.guide {
            return None;
        }
        self.demos[self.open].tick_interval()
    }

    pub fn tick(&mut self, elapsed_ms: u32) {
        self.demos[self.open].tick(elapsed_ms);
    }

    fn render_grid(&self, canvas: &mut Canvas) {
        let page = self.category / ui::PER_PAGE;
        for slot in 0..ui::PER_PAGE {
            let category = Category::ALL[page * ui::PER_PAGE + slot];
            canvas.tile(
                ui::tile_rect(slot),
                category.icon(),
                category.title(),
                page * ui::PER_PAGE + slot == self.category,
            );
        }
        canvas.title_bar(if page == 0 { "catalogue" } else { "components" });
        let hints = [
            Hint { key: "ent", action: "open" },
            Hint { key: "fxzc", action: "move" },
            Hint { key: "spc", action: "find" },
        ];
        canvas.hint_bar(&hints, (Category::ALL.len() / ui::PER_PAGE) as u32, page as u32);
    }

    fn render_list(&self, canvas: &mut Canvas, context: &Context) {
        let category = Category::ALL[self.category];
        let listed = self.in_category(self.category);
        draw_rows(canvas, &self.demos, 22, LIST_ROWS, &listed, self.rows[self.category]);
        if listed.is_empty() {
            ui::paragraph(
                canvas,
                30,
                "No examples here yet. Add one in src/demos and list it in src/demos.rs.",
                context.theme().text,
            );
        }
        canvas.title_bar(&category.title().to_lowercase());
        let hints = [
            Hint { key: "f/x", action: "move" },
            Hint { key: "ent", action: "open" },
            Hint { key: "spc", action: "find" },
            Hint { key: "esc", action: "back" },
        ];
        canvas.hint_bar(&hints, 0, 0);
    }

    fn render_search(&self, canvas: &mut Canvas, context: &Context) {
        canvas.text_field(Rect::new(4, 22, 312, 23), "~$", &self.query);
        let found = self.search(&self.query);
        draw_rows(canvas, &self.demos, 48, SEARCH_ROWS, &found, self.found);
        if found.is_empty() {
            canvas.text(12, 58, "no example has this in its name", context.theme().text);
        }
        canvas.title_bar("find");
        canvas.hint_bar(&[Hint { key: "ent", action: "open" }, Hint { key: "esc", action: "back" }], 0, 0);
    }

    fn render_guide(&self, canvas: &mut Canvas, context: &Context) {
        let theme = context.theme();
        let info = self.demos[self.open].info();
        let y = ui::paragraph(canvas, 26, info.use_case, theme.name);
        let y = ui::paragraph(canvas, y + 4, info.keys, theme.text);
        ui::paragraph(canvas, y + 4, info.result, theme.text);
        canvas.text(ui::LEFT, 138, &format!("src/demos/{}.rs", info.file), theme.highlight);
        canvas.title_bar(&info.name.to_lowercase());
        canvas.hint_bar(&[Hint { key: "fn+h", action: "demo" }, Hint { key: "esc", action: "back" }], 0, 0);
    }

    pub fn render(&self, canvas: &mut Canvas, context: &Context) {
        canvas.background();
        match self.view {
            View::Grid => self.render_grid(canvas),
            View::List => self.render_list(canvas, context),
            View::Search => self.render_search(canvas, context),
            View::Demo if self.guide => self.render_guide(canvas, context),
            View::Demo => self.demos[self.open].render(canvas, context),
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn press(catalogue: &mut Catalogue, named: u32) -> bool {
        catalogue.handle_key(&Key::named(named))
    }

    fn type_text(catalogue: &mut Catalogue, text: &str) {
        for character in text.chars() {
            catalogue.handle_key(&Key::typed(character));
        }
    }

    #[test]
    fn c_past_the_right_edge_turns_to_the_components() {
        let mut catalogue = Catalogue::new();
        type_text(&mut catalogue, "ccc");
        assert_eq!(catalogue.category, 6);
    }

    #[test]
    fn search_keeps_the_query_after_a_demo() {
        let mut catalogue = Catalogue::new();
        press(&mut catalogue, key::SPACE);
        type_text(&mut catalogue, "motion");
        press(&mut catalogue, key::ENTER);
        assert_eq!(catalogue.view, View::Demo);
        press(&mut catalogue, key::ESC);
        assert_eq!(catalogue.view, View::Search);
        assert_eq!(catalogue.query, "motion");
        press(&mut catalogue, key::ESC);
        assert_eq!(catalogue.view, View::Grid);
    }

    #[test]
    fn other_names_find_a_control() {
        let catalogue = Catalogue::new();
        let found = catalogue.search("Focus trap");
        assert_eq!(catalogue.demos[found[0]].info().name, "Dialog");
    }

    #[test]
    fn every_guide_fits_above_its_source_path() {
        for demo in demos::all() {
            let info = demo.info();
            let lines = ui::line_count(info.use_case) + ui::line_count(info.keys) + ui::line_count(info.result);
            assert!(lines <= 8, "the guide of {} needs {} lines", info.name, lines);
        }
    }

    #[test]
    fn esc_on_the_grid_quits() {
        assert!(press(&mut Catalogue::new(), key::ESC));
    }
}
