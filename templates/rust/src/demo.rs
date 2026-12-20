//! What a demo gives the catalogue: a description for its list and guide, and its behaviour.

use crate::qubix::{icon, Canvas, Context, Key, Ui};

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
    pub name: &'static str,
    pub category: Category,
    /// The source, without folder and extension: "title_bar" is src/demos/title_bar.rs.
    pub file: &'static str,
    /// Other words that find this demo in search, such as kit functions or other names.
    pub terms: &'static [&'static str],
    pub use_case: &'static str,
    pub keys: &'static str,
    pub result: &'static str,
}

/// After a key: keep the demo open, or go back to the list.
#[derive(PartialEq, Eq, Debug)]
pub enum Reply {
    Stay,
    Leave,
}

pub trait Demo {
    fn info(&self) -> &'static Info;
    /// Gets every key event, including releases.
    fn handle_key(&mut self, key: &Key) -> Reply;
    /// Says what is on the screen, from the demo's state, every frame. The kit lays it out and
    /// draws the bars. The title bar shows the demo's name, unless the view sets another.
    fn view(&self, _ui: &mut Ui) {}
    /// Draws every pixel instead, for a demo that places its parts by hand. Without it, the
    /// demo is its view.
    fn render(&self, canvas: &mut Canvas, context: &Context) {
        Ui::frame(canvas, context, |ui| {
            ui.title(&ui.print(format_args!("{}", self.info().name)).lowercase());
            self.view(ui);
        });
    }
    /// For animations: milliseconds until the next tick, or none while the demo rests.
    fn tick_interval(&self) -> Option<u32> {
        None
    }
    fn tick(&mut self, _elapsed_ms: u32) {}
}
