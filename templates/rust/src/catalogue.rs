//! The catalogue: twelve categories on two pages, the demos of each, search across all of
//! them, and a guide for every demo. Fn+H opens the guide, Esc goes back. Its screens are
//! built with the kit's Ui.

use crate::control;
use crate::demo::{Category, Entry, Info, Reply};
use crate::demos;
use crate::ui::{self, Direction, COLUMNS, PER_PAGE};
use qubix::{
    key, Canvas, Context, EmptyStateOptions, Field, FieldOutcome, HeldKeys, Hint, Key, ListEvent, ListOptions,
    ListState, Role, Space, TabsState, Ui, SCREEN_GAP,
};

/// Rows that fill the screen: a list alone, and a list under the search field.
const LIST_ROWS: u32 = 5;
const SEARCH_ROWS: u32 = 4;
/// The longest search in bytes: 24 letters, or 8 Chinese characters.
const MAX_QUERY: usize = 24;

#[derive(Clone, Copy, PartialEq, Eq, Debug)]
enum Screen {
    Grid,
    List,
    Search,
    Demo,
}

/// The six categories of the page that has `selected`, as tiles in two rows of three, spaced
/// as on Home, with page dots for the two pages.
fn grid_screen(ui: &mut Ui, selected: usize) {
    let page = selected / PER_PAGE;
    ui.title(if page == 0 { "catalogue" } else { "components" });
    ui.hints(&[
        Hint { key: "ent", action: "open" },
        Hint { key: "fxzc", action: "move" },
        Hint { key: "spc", action: "find" },
    ]);
    ui.pages((Category::ALL.len() / PER_PAGE) as u32, page as u32);
    let rows = ui.column().gap(Space::Small);
    for line in 0..PER_PAGE / COLUMNS {
        let row = ui.row().gap(Space::Px(SCREEN_GAP));
        for column in 0..COLUMNS {
            let index = page * PER_PAGE + line * COLUMNS + column;
            let category = Category::ALL[index];
            row.child(ui.tile(category.icon(), category.title(), index == selected));
        }
        rows.child(row);
    }
    ui.add(rows);
}

/// The demos of a category by name. Their icons are left out, because an icon in Qubix stands
/// for an app.
fn list_screen(ui: &mut Ui, category: Category, state: &ListState, names: &[&str]) {
    ui.title(&category.title().to_lowercase());
    ui.hints(&[
        Hint { key: "f/x", action: "move" },
        Hint { key: "ent", action: "open" },
        Hint { key: "spc", action: "find" },
        Hint { key: "esc", action: "back" },
    ]);
    if names.is_empty() {
        let detail = "Add one in src/demos and list it in src/demos.rs.";
        return ui.add(ui.empty_state("No examples here yet.", EmptyStateOptions { detail }));
    }
    ui.add(ui.list(state, names, ListOptions::default()));
}

/// Search across all categories: the field, and the demos found. The title shows the input
/// language, as on Home.
fn search_screen(ui: &mut Ui, field: &Field, state: &ListState, names: &[&str]) {
    ui.title(&format!("find {}", field.label()));
    ui.hints(&[
        Hint { key: "ent", action: "open" },
        Hint { key: "fn+f/x", action: "move" },
        Hint { key: "esc", action: "back" },
    ]);
    ui.add([
        ui.input(field, "~$"),
        if names.is_empty() {
            ui.empty_state("no example has this in its name", EmptyStateOptions::default())
        } else {
            ui.list(state, names, ListOptions::default())
        },
    ]);
}

/// The guide of a demo: its states, if it has some, at the place the demo shows them; when to
/// use it, which keys to try and what to check; and at the bottom what kind of demo it is and
/// its source.
fn guide_screen(ui: &mut Ui, entry: &Entry) {
    let Entry { info, demo } = entry;
    let states = demo.states();
    ui.title(&info.name.to_lowercase());
    if !states.is_empty() {
        ui.hint("z/c", "state");
    }
    ui.hint("fn+h", "demo");
    ui.hint("esc", "back");
    let picked = TabsState { selected: demo.state() as u32, ..TabsState::new() };
    ui.add([
        (!states.is_empty()).then(|| control::strip(ui, &picked, states)),
        Some(ui.column().grow().padding_x(Space::Medium).padding_y(Space::Tiny).children([
            ui.column().gap(Space::Small).children([
                ui.text(info.use_case).wrap().color(Role::Name),
                ui.text(info.keys).wrap(),
                ui.text(info.result).wrap(),
            ]),
            ui.spacer(),
            ui.text(info.kind.label()),
            ui.textf(format_args!("src/demos/{}.rs", info.file())).color(Role::Highlight),
        ])),
    ]);
}

/// A name as search compares it: in lowercase, without the underscores, spaces and dashes that
/// part words, so list_window, listWindow and "list window" are the same.
fn normalize(text: &str) -> String {
    text.chars()
        .filter(|character| !matches!(character, '_' | ' ' | '-'))
        .map(|character| character.to_ascii_lowercase())
        .collect()
}

/// The last part of a qualified name: ListState in kit.ListState.
fn last_part(name: &str) -> &str {
    name.rfind('.').map_or(name, |dot| &name[dot + 1..])
}

/// Whether a demo matches, best first: 0 when its name starts with the query, 1 when its name
/// contains it, 2 when the query is one of its public names, 3 when a public name or another
/// term contains it, and none otherwise. A qualified query such as kit.ListState also matches
/// by its last part.
fn rank(info: &Info, query: &str) -> Option<u8> {
    let (wanted, short) = (normalize(query), normalize(last_part(query)));
    let name = normalize(info.name);
    if name.starts_with(&wanted) {
        return Some(0);
    }
    if name.contains(&wanted) {
        return Some(1);
    }
    if info.api.iter().any(|api| normalize(last_part(api)) == short) {
        return Some(2);
    }
    let public = |api: &&str| {
        let public = normalize(api);
        public.contains(&wanted) || public.contains(&short)
    };
    let term = |term: &&str| normalize(term).contains(&wanted);
    (info.api.iter().any(public) || info.terms.iter().any(term)).then_some(3)
}

pub struct Catalogue {
    demos: Vec<Entry>,
    screen: Screen,
    category: usize,
    /// The selection in each category's list, kept while you look elsewhere.
    lists: [ListState; 12],
    query: Field,
    /// Letters type, so only the arrows move.
    found: ListState,
    /// The keys that are down, and the screen they went down on.
    held: HeldKeys,
    search_from: Screen,
    open: usize,
    open_from: Screen,
    guide: bool,
}

impl Catalogue {
    pub fn new() -> Self {
        Catalogue {
            demos: demos::all(),
            screen: Screen::Grid,
            category: 0,
            lists: [ListState { rows: LIST_ROWS, ..ListState::new() }; 12],
            query: Field::new(MAX_QUERY, false).expect("a free text field"),
            found: ListState { rows: SEARCH_ROWS, typing: true, ..ListState::new() },
            held: HeldKeys::default(),
            search_from: Screen::Grid,
            open: 0,
            open_from: Screen::List,
            guide: false,
        }
    }

    /// The demos of a category, as indexes into the index.
    fn in_category(&self, category: usize) -> Vec<usize> {
        (0..self.demos.len()).filter(|index| self.demos[*index].info.category == Category::ALL[category]).collect()
    }

    /// Demos for a query, as on Home: names that start with it come first, then by rank and
    /// in the order of the index.
    fn search(&self, query: &str) -> Vec<usize> {
        let ranked = self.demos.iter().enumerate().filter_map(|(index, entry)| Some((rank(entry.info, query)?, index)));
        let mut found: Vec<(u8, usize)> = ranked.collect();
        found.sort();
        found.into_iter().map(|(_, index)| index).collect()
    }

    /// The names of demos, for a list.
    fn names(&self, indexes: &[usize]) -> Vec<&'static str> {
        indexes.iter().map(|index| self.demos[*index].info.name).collect()
    }

    fn open_demo(&mut self, index: usize, from: Screen) {
        self.open = index;
        self.open_from = from;
        self.guide = false;
        self.screen = Screen::Demo;
    }

    fn start_search(&mut self) {
        self.search_from = self.screen;
        self.query.set_text("");
        self.found.selected = 0;
        self.screen = Screen::Search;
    }

    fn grid_key(&mut self, key: &Key) -> bool {
        if let Some(to) = ui::direction(key) {
            self.category = ui::turn_page(self.category, to, Category::ALL.len());
        } else if key.is(key::ENTER) {
            self.screen = Screen::List;
        } else if key.is(key::SPACE) {
            self.start_search();
        } else if key.is(key::ESC) {
            return true;
        }
        false
    }

    fn list_key(&mut self, key: &Key) {
        if key.is(key::SPACE) {
            return self.start_search();
        }
        let listed = self.in_category(self.category);
        match self.lists[self.category].handle_key(key, listed.len()) {
            Some(ListEvent::Confirm(index)) => self.open_demo(listed[index], Screen::List),
            Some(ListEvent::Cancel) => self.screen = Screen::Grid,
            Some(ListEvent::Select(_)) | None => {}
        }
    }

    /// The field gets every key first, releases too, so that a word being spelled in Pinyin
    /// keeps them. The keys it ignores move through what it found.
    fn search_key(&mut self, key: &Key) {
        match self.query.key(*key) {
            FieldOutcome::Changed => {
                self.found.selected = 0;
                return;
            }
            FieldOutcome::Used => return,
            FieldOutcome::Ignored => {}
        }
        let found = self.search(self.query.text());
        match self.found.handle_key(key, found.len()) {
            Some(ListEvent::Confirm(index)) => self.open_demo(found[index], Screen::Search),
            Some(ListEvent::Cancel) => self.screen = self.search_from,
            Some(ListEvent::Select(_)) | None => {}
        }
    }

    /// In the guide of a control demo, Z/C picks its state, as the strip on top shows.
    fn guide_key(&mut self, key: &Key) {
        if !key.down {
            return;
        }
        if key.is(key::ESC) && !key.repeat {
            self.guide = false;
        }
        let demo = &mut self.demos[self.open].demo;
        let now = demo.state();
        match ui::direction(key) {
            Some(Direction::Left) if now > 0 => demo.pick(now - 1),
            Some(Direction::Right) if now + 1 < demo.states().len() => demo.pick(now + 1),
            _ => {}
        }
    }

    fn demo_key(&mut self, key: &Key) {
        if key.down && key.is(key::HELP) {
            self.guide = !self.guide;
        } else if self.guide {
            self.guide_key(key);
        } else if self.demos[self.open].demo.handle_key(key) == Reply::Leave {
            self.screen = self.open_from;
        }
    }

    fn route_key(&mut self, key: &Key) -> bool {
        // A demo and the search field see releases too, for keys that are held.
        match self.screen {
            Screen::Demo => self.demo_key(key),
            Screen::Search => self.search_key(key),
            Screen::Grid => return key.down && self.grid_key(key),
            Screen::List if key.down => self.list_key(key),
            Screen::List => {}
        }
        false
    }

    /// What is in front: a screen, and over a demo whether its guide shows.
    fn place(&self) -> (Screen, bool) {
        (self.screen, self.screen == Screen::Demo && self.guide)
    }

    /// Returns true when the app should quit. A key held across a change of screen acts no
    /// more: the Enter that opened a demo can't also press its button, and the Space that
    /// opened search types nothing.
    pub fn handle_key(&mut self, key: &Key) -> bool {
        let Some(owned) = self.held.filter(key) else { return false };
        let before = self.place();
        let quit = self.route_key(&owned);
        let after = self.place();
        if before == after {
            return quit;
        }
        let releases = self.held.hand_over();
        // A demo under its guide ends what its held keys started, as their release would.
        if before == (Screen::Demo, false) && after.1 {
            for release in
                releases.iter().filter(|release| !(release.named == key.named && release.character == key.character))
            {
                self.demos[self.open].demo.handle_key(release);
            }
        }
        quit
    }

    /// Only an open demo that is animating asks for time. A closed or paused one never does.
    pub fn tick_interval(&self) -> Option<u32> {
        if self.screen != Screen::Demo || self.guide {
            return None;
        }
        self.demos[self.open].demo.tick_interval()
    }

    pub fn tick(&mut self, elapsed_ms: u32) {
        self.demos[self.open].demo.tick(elapsed_ms);
    }

    fn view(&self, ui: &mut Ui) {
        // Fn+H opens the guide of a demo, not the help of the kit.
        if self.screen == Screen::Demo {
            ui.own_help();
        }
        match self.screen {
            Screen::Grid => grid_screen(ui, self.category),
            Screen::List => {
                let names = self.names(&self.in_category(self.category));
                list_screen(ui, Category::ALL[self.category], &self.lists[self.category], &names);
            }
            Screen::Search => {
                let names = self.names(&self.search(self.query.text()));
                search_screen(ui, &self.query, &self.found, &names);
            }
            Screen::Demo if self.guide => guide_screen(ui, &self.demos[self.open]),
            Screen::Demo => {
                // A demo is under its name in lowercase, as titles are, unless its view sets
                // another.
                let Entry { info, demo } = &self.demos[self.open];
                ui.title(&info.name.to_lowercase());
                demo.view(ui);
            }
        }
    }

    pub fn render(&self, canvas: &mut Canvas, context: &Context) {
        canvas.background();
        Ui::frame(canvas, context, |ui| self.view(ui));
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use qubix::stand_ins::{built, context, Built, THEME};
    use qubix::{Font, Theme};

    fn press(catalogue: &mut Catalogue, named: u32) -> bool {
        catalogue.handle_key(&Key::named(named))
    }

    fn type_text(catalogue: &mut Catalogue, text: &str) {
        for character in text.chars() {
            catalogue.handle_key(&Key::typed(character));
        }
    }

    fn index_of(catalogue: &Catalogue, name: &str) -> usize {
        catalogue.demos.iter().position(|entry| entry.info.name == name).expect("a demo of that name")
    }

    #[test]
    fn c_past_the_right_edge_turns_to_the_components() {
        let mut catalogue = Catalogue::new();
        type_text(&mut catalogue, "ccc");
        assert_eq!(catalogue.category, 6);
        type_text(&mut catalogue, "z");
        assert_eq!(catalogue.category, 2);
    }

    #[test]
    fn search_finds_kit_functions_and_keeps_the_query_after_a_demo() {
        let mut catalogue = Catalogue::new();
        press(&mut catalogue, key::SPACE);
        type_text(&mut catalogue, "drawTile");
        press(&mut catalogue, key::ENTER);
        assert_eq!(catalogue.screen, Screen::Demo);
        assert_eq!(catalogue.open, index_of(&catalogue, "Tiles"));
        // Tiles keeps Esc for its own placeholder until the grid shows, then leaves.
        while catalogue.screen == Screen::Demo {
            press(&mut catalogue, key::ESC);
        }
        assert_eq!(catalogue.screen, Screen::Search);
        assert_eq!(catalogue.query.text(), "drawTile");
        press(&mut catalogue, key::ESC);
        assert_eq!(catalogue.screen, Screen::Grid);
    }

    #[test]
    fn other_names_find_a_control() {
        let catalogue = Catalogue::new();
        for (query, name) in
            [("Choices", "Radio"), ("Toggle", "Button"), ("Focus trap", "Dialog"), ("Confirmation", "Dialog")]
        {
            let found = catalogue.search(query);
            assert!(!found.is_empty(), "nothing found for {query}");
            assert_eq!(catalogue.demos[found[0]].info.name, name);
        }
    }

    #[test]
    fn search_finds_a_public_name_in_any_spelling_and_qualified() {
        let catalogue = Catalogue::new();
        for (query, name) in [
            ("ListState", "List"),
            ("kit.ListState", "List"),
            ("list_state", "List"),
            ("LISTSTATE", "List"),
            ("drawTile", "Tiles"),
            ("draw_tile", "Tiles"),
            ("ui.toggleSwitch", "Switch"),
            ("Canvas.blendPixel", "Blending"),
            ("confirmation", "Dialog"),
            ("focus trap", "Dialog"),
        ] {
            let found = catalogue.search(query);
            assert!(!found.is_empty(), "nothing found for {query}");
            assert_eq!(catalogue.demos[found[0]].info.name, name, "{query} should find {name} first");
        }
    }

    #[test]
    fn a_public_name_a_demo_uses_finds_it() {
        let catalogue = Catalogue::new();
        for (index, entry) in catalogue.demos.iter().enumerate() {
            for api in entry.info.api {
                assert!(catalogue.search(api).contains(&index), "{api} should find {}", entry.info.name);
            }
        }
    }

    #[test]
    fn the_guide_picks_a_controls_state_with_z_and_c_and_the_demo_keeps_f_and_x() {
        let mut catalogue = Catalogue::new();
        catalogue.open_demo(index_of(&catalogue, "Slider"), Screen::List);
        let state = |catalogue: &Catalogue| catalogue.demos[catalogue.open].demo.state();
        let last = catalogue.demos[catalogue.open].demo.states().len() - 1;
        press(&mut catalogue, key::HELP);
        type_text(&mut catalogue, "c");
        assert_eq!(state(&catalogue), 1);
        type_text(&mut catalogue, "ccc");
        assert_eq!(state(&catalogue), last);
        type_text(&mut catalogue, "z");
        assert_eq!(state(&catalogue), 1);
        press(&mut catalogue, key::ESC);
        assert!(!catalogue.guide);
        type_text(&mut catalogue, "fxfx");
        assert_eq!(state(&catalogue), 1);
        assert_eq!(catalogue.screen, Screen::Demo);
    }

    #[test]
    fn an_empty_search_opens_nothing() {
        let mut catalogue = Catalogue::new();
        press(&mut catalogue, key::SPACE);
        type_text(&mut catalogue, "qqq");
        press(&mut catalogue, key::ENTER);
        assert_eq!(catalogue.screen, Screen::Search);
    }

    #[test]
    fn the_space_that_opens_search_types_nothing_while_it_is_held() {
        let mut catalogue = Catalogue::new();
        press(&mut catalogue, key::SPACE);
        type_text(&mut catalogue, "x");
        assert_eq!(catalogue.query.text(), "x");
        // Its fields close first: the kit has room for the fields of one catalogue at a time.
        drop(catalogue);
        let mut catalogue = Catalogue::new();
        press(&mut catalogue, key::SPACE);
        catalogue.handle_key(&Key { repeat: true, ..Key::named(key::SPACE) });
        catalogue.handle_key(&Key { down: false, ..Key::named(key::SPACE) });
        type_text(&mut catalogue, "x");
        assert_eq!(catalogue.query.text(), "x");
    }

    #[test]
    fn help_ends_a_hold_that_its_demo_was_timing() {
        let mut catalogue = Catalogue::new();
        press(&mut catalogue, key::SPACE);
        type_text(&mut catalogue, "Hold key");
        press(&mut catalogue, key::ENTER);
        catalogue.handle_key(&Key { repeat: true, ..Key::named(key::ENTER) });
        assert_eq!(catalogue.tick_interval(), None, "the Enter that opened the demo started a hold");
        catalogue.handle_key(&Key { down: false, ..Key::named(key::ENTER) });
        press(&mut catalogue, key::ENTER);
        assert!(catalogue.tick_interval().is_some());
        press(&mut catalogue, key::HELP);
        catalogue.handle_key(&Key { down: false, ..Key::named(key::ENTER) });
        catalogue.handle_key(&Key { down: false, ..Key::named(key::HELP) });
        press(&mut catalogue, key::HELP);
        assert!(!catalogue.guide);
        assert_eq!(catalogue.tick_interval(), None, "the hold went on after help");
    }

    #[test]
    fn held_keys_belong_to_the_screen_that_saw_them() {
        let mut held = HeldKeys::default();
        let enter = Key::named(key::ENTER);
        let again = Key { repeat: true, ..enter };
        let up = Key { down: false, ..enter };
        assert!(held.filter(&again).is_none() && held.filter(&up).is_none());
        assert!(held.filter(&enter).is_some() && held.filter(&again).is_some());
        assert_eq!(held.hand_over().len(), 1);
        assert!(held.filter(&again).is_none() && held.filter(&up).is_none());
        held.filter(&enter);
        held.hand_over();
        assert!(held.filter(&enter).is_some(), "a fresh press after a lost release");
    }

    #[test]
    fn a_list_keeps_its_selection_across_a_demo() {
        let mut catalogue = Catalogue::new();
        press(&mut catalogue, key::ENTER);
        type_text(&mut catalogue, "x");
        press(&mut catalogue, key::ENTER);
        let opened = catalogue.open;
        press(&mut catalogue, key::HELP);
        assert!(catalogue.guide);
        assert_eq!(catalogue.tick_interval(), None);
        press(&mut catalogue, key::ESC);
        assert!(!catalogue.guide);
        while catalogue.screen == Screen::Demo {
            press(&mut catalogue, key::ESC);
        }
        assert_eq!(catalogue.screen, Screen::List);
        assert_eq!(catalogue.lists[0].selected, 1);
        press(&mut catalogue, key::ENTER);
        assert_eq!(catalogue.open, opened);
    }

    /// The font of an element: its own, or the nearest one above it.
    fn font_of(elements: &[Built], mut at: usize) -> Option<i32> {
        loop {
            let element = &elements[at];
            if let Some((_, font)) = element.style.iter().rev().find(|(style, _)| *style == "font") {
                return Some(*font);
            }
            at = element.parent?;
        }
    }

    /// The first text in the clock font that has a character the font lacks.
    fn clock_lacks(elements: &[Built]) -> Option<&str> {
        let lacks = |text: &str| text.chars().any(|character| !character.is_ascii_digit() && character != ':');
        (0..elements.len())
            .filter(|&at| elements[at].kind == "text" && font_of(elements, at) == Some(Font::Clock as i32))
            .map(|at| elements[at].text.as_str())
            .find(|text| lacks(text))
    }

    #[test]
    fn no_demo_asks_the_clock_font_for_a_character_it_does_not_have() {
        let context = context(&THEME);
        let mut canvas = Canvas::new(std::ptr::null_mut());
        let mut catalogue = Catalogue::new();
        for index in 0..catalogue.demos.len() {
            catalogue.open_demo(index, Screen::List);
            catalogue.render(&mut canvas, &context);
            let lacking = built(|frame| clock_lacks(&frame.elements).map(str::to_owned));
            assert_eq!(lacking, None, "{} draws a box in the clock font", catalogue.demos[index].info.name);
        }
    }

    #[test]
    fn esc_on_the_grid_quits() {
        assert!(press(&mut Catalogue::new(), key::ESC));
    }

    #[test]
    fn every_screen_renders_in_both_themes() {
        // The stand-ins draw nothing, so this checks that no screen panics.
        for theme in [THEME, Theme { selected_fill: false, ..THEME }] {
            let context = context(&theme);
            let mut canvas = Canvas::new(std::ptr::null_mut());
            let mut catalogue = Catalogue::new();
            for category in 0..Category::ALL.len() {
                catalogue.category = category;
                catalogue.screen = Screen::Grid;
                catalogue.render(&mut canvas, &context);
                catalogue.screen = Screen::List;
                catalogue.render(&mut canvas, &context);
            }
            catalogue.screen = Screen::Search;
            catalogue.render(&mut canvas, &context);
            for index in 0..catalogue.demos.len() {
                catalogue.open_demo(index, Screen::List);
                catalogue.render(&mut canvas, &context);
                catalogue.guide = true;
                catalogue.render(&mut canvas, &context);
            }
        }
    }
}
