//! The index of demos, in catalogue order within each category.
//!
//! To remove a demo, delete its file in src/demos and its two lines here.

use crate::demo::Demo;

mod arithmetic;
mod dialog;
mod empty_state;
mod key_hints;
mod list;
mod motion;
mod page_dots;
mod slider;
mod tiles;
mod title_bar;

pub fn all() -> Vec<Box<dyn Demo>> {
    vec![
        // Widgets
        Box::new(title_bar::TitleBar::default()),
        Box::new(key_hints::KeyHints::default()),
        Box::new(page_dots::PageDots::default()),
        Box::new(tiles::Tiles::default()),
        Box::new(list::List::default()),
        Box::new(empty_state::EmptyState::default()),
        // Runtime
        Box::new(motion::Motion::default()),
        // Recipes
        Box::new(arithmetic::Arithmetic::default()),
        // Fields
        Box::new(slider::Slider::default()),
        // Views
        Box::new(dialog::Dialog::default()),
    ]
}

#[cfg(test)]
mod tests {
    #[test]
    fn each_demo_file_is_named_after_it_and_names_are_unique() {
        let all = super::all();
        for (index, demo) in all.iter().enumerate() {
            let info = demo.info();
            assert_eq!(info.name.to_lowercase().replace(' ', "_"), info.file);
            assert!(all[index + 1..].iter().all(|other| other.info().name != info.name));
        }
    }
}
