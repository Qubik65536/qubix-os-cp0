//! What a demo gives the catalogue: a description for its list and guide, and its behaviour.

use crate::qubix::{icon, Key, Ui};

/// Where a demo is listed. The kit's examples fill the first page, the proposed controls the second.
#[derive(Clone, Copy, PartialEq, Eq, Debug)]
pub enum Category {
    Widgets,
    Input,
    Drawing,
    Style,
    Runtime,
    Recipes,
    Actions,
    Fields,
    Navigation,
    Feedback,
    Views,
    Data,
}

impl Category {
    pub const ALL: [Category; 12] = [
        Category::Widgets,
        Category::Input,
        Category::Drawing,
        Category::Style,
        Category::Runtime,
        Category::Recipes,
        Category::Actions,
        Category::Fields,
        Category::Navigation,
        Category::Feedback,
        Category::Views,
        Category::Data,
    ];

    pub fn title(self) -> &'static str {
        match self {
            Category::Widgets => "Widgets",
            Category::Input => "Input",
            Category::Drawing => "Drawing",
            Category::Style => "Style",
            Category::Runtime => "Runtime",
            Category::Recipes => "Recipes",
            Category::Actions => "Actions",
            Category::Fields => "Fields",
            Category::Navigation => "Navigation",
            Category::Feedback => "Feedback",
            Category::Views => "Views",
            Category::Data => "Data",
        }
    }

    pub fn icon(self) -> i32 {
        match self {
            Category::Widgets => icon::WIDGETS,
            Category::Input => icon::KEYBOARD,
            Category::Drawing => icon::DRAWING,
            Category::Style => icon::STYLE,
            Category::Runtime => icon::RUNTIME,
            Category::Recipes => icon::RECIPES,
            Category::Actions => icon::ACTIONS,
            Category::Fields => icon::FIELDS,
            Category::Navigation => icon::NAVIGATION,
            Category::Feedback => icon::FEEDBACK,
            Category::Views => icon::VIEWS,
            Category::Data => icon::DATA,
        }
    }
}

/// What the guide shows. Keep each part to a sentence or two: the screen has eight lines.
pub struct Info {
    /// The name, which also names the source: "Title bar" is src/demos/title_bar.rs.
    pub name: &'static str,
    pub category: Category,
    /// Other words that find this demo in search, such as kit functions or other names.
    pub terms: &'static [&'static str],
    pub use_case: &'static str,
    pub keys: &'static str,
    pub result: &'static str,
}

impl Info {
    /// The source, without folder and extension, such as "title_bar".
    pub fn file(&self) -> String {
        self.name.to_lowercase().replace(' ', "_")
    }
}

/// After a key: keep the demo open, or go back to the list.
#[derive(PartialEq, Eq, Debug)]
pub enum Reply {
    Stay,
    Leave,
}

/// A demo: a struct whose fields are its state. The catalogue keeps one of each, so a demo
/// keeps its state while you look elsewhere.
pub trait Demo {
    /// Gets every key event, including releases.
    fn handle_key(&mut self, key: &Key) -> Reply;
    /// Says what is on the screen, from the demo's state, every frame. The kit lays it out and
    /// draws the bars. The title bar shows the demo's name, unless the view sets another.
    fn view(&self, ui: &mut Ui);
    /// For animations: milliseconds until the next tick, or none while the demo rests.
    fn tick_interval(&self) -> Option<u32> {
        None
    }
    fn tick(&mut self, _elapsed_ms: u32) {}
}

/// A demo and what its guide says, as the catalogue lists them.
pub struct Entry {
    pub info: &'static Info,
    pub demo: Box<dyn Demo>,
}

impl Entry {
    pub fn of(info: &'static Info, demo: impl Demo + 'static) -> Entry {
        Entry { info, demo: Box::new(demo) }
    }
}
