//! The index of demos, in catalogue order within each category.
//!
//! To remove a demo, delete its file in src/demos and its two lines here.

use crate::demo::Entry;

mod accordion;
mod alert;
mod alignment;
mod app_lifecycle;
mod arithmetic;
mod badge;
mod battery;
mod blending;
mod button;
mod caps;
mod chart;
mod checkbox;
mod clipboard;
mod clipping;
mod colour_picker;
mod command;
mod date_math;
mod date_picker;
mod description_list;
mod device_status;
mod dialog;
mod diff;
mod editor;
mod empty_state;
mod event_log;
mod fonts;
mod form;
mod frame_size;
mod hit_test;
mod hold_key;
mod icons;
mod image;
mod key_events;
mod key_hints;
mod list;
mod menu;
mod message;
mod modifiers;
mod motion;
mod notification;
mod number_input;
mod page_dots;
mod palette;
mod parts_counter;
mod popover;
mod progress;
mod radio;
mod rating;
mod rgb565;
mod scroll_view;
mod search;
mod select;
mod shapes;
mod sheet;
mod skeleton;
mod slider;
mod spinner;
mod split_view;
mod steps;
mod stopwatch;
mod switch;
mod table;
mod tabs;
mod text_entry;
mod theme_files;
mod tiles;
mod time_field;
mod title_bar;
mod toolbar;
mod tree;
mod virtual_list;
mod wallpaper;

pub fn all() -> Vec<Entry> {
    vec![
        // Widgets
        Entry::of(&title_bar::INFO, title_bar::TitleBar::default()),
        Entry::of(&key_hints::INFO, key_hints::KeyHints::default()),
        Entry::of(&page_dots::INFO, page_dots::PageDots::default()),
        Entry::of(&tiles::INFO, tiles::Tiles::default()),
        Entry::of(&list::INFO, list::List::default()),
        Entry::of(&empty_state::INFO, empty_state::EmptyState::default()),
        // Input
        Entry::of(&text_entry::INFO, text_entry::TextEntry::default()),
        Entry::of(&key_events::INFO, key_events::KeyEvents::default()),
        Entry::of(&modifiers::INFO, modifiers::Modifiers::default()),
        Entry::of(&hold_key::INFO, hold_key::HoldKey::default()),
        // Drawing
        Entry::of(&shapes::INFO, shapes::Shapes::default()),
        Entry::of(&blending::INFO, blending::Blending::default()),
        Entry::of(&clipping::INFO, clipping::Clipping::default()),
        Entry::of(&rgb565::INFO, rgb565::Rgb565::default()),
        Entry::of(&hit_test::INFO, hit_test::HitTest::default()),
        Entry::of(&frame_size::INFO, frame_size::FrameSize::default()),
        // Style
        Entry::of(&palette::INFO, palette::Palette::default()),
        Entry::of(&icons::INFO, icons::Icons::default()),
        Entry::of(&fonts::INFO, fonts::Fonts::default()),
        Entry::of(&wallpaper::INFO, wallpaper::Wallpaper::default()),
        Entry::of(&alignment::INFO, alignment::Alignment::default()),
        Entry::of(&theme_files::INFO, theme_files::ThemeFiles::default()),
        // Runtime
        Entry::of(&motion::INFO, motion::Motion::default()),
        Entry::of(&date_math::INFO, date_math::DateMath::default()),
        Entry::of(&battery::INFO, battery::Battery),
        Entry::of(&caps::INFO, caps::Caps),
        Entry::of(&device_status::INFO, device_status::DeviceStatus),
        Entry::of(&app_lifecycle::INFO, app_lifecycle::AppLifecycle::default()),
        // Recipes
        Entry::of(&parts_counter::INFO, parts_counter::PartsCounter::default()),
        Entry::of(&stopwatch::INFO, stopwatch::Stopwatch::default()),
        Entry::of(&arithmetic::INFO, arithmetic::Arithmetic::default()),
        Entry::of(&search::INFO, search::Search::default()),
        Entry::of(&form::INFO, form::Form::default()),
        Entry::of(&event_log::INFO, event_log::EventLog::default()),
        // Actions
        Entry::of(&button::INFO, button::Button::default()),
        Entry::of(&checkbox::INFO, checkbox::Checkbox::default()),
        Entry::of(&switch::INFO, switch::Switch::default()),
        Entry::of(&clipboard::INFO, clipboard::Clipboard::default()),
        Entry::of(&rating::INFO, rating::Rating::default()),
        Entry::of(&toolbar::INFO, toolbar::Toolbar::default()),
        // Fields
        Entry::of(&slider::INFO, slider::Slider::default()),
        Entry::of(&number_input::INFO, number_input::NumberInput::default()),
        Entry::of(&radio::INFO, radio::Radio::default()),
        Entry::of(&select::INFO, select::Select::default()),
        Entry::of(&time_field::INFO, time_field::TimeField::default()),
        Entry::of(&colour_picker::INFO, colour_picker::ColourPicker::default()),
        Entry::of(&date_picker::INFO, date_picker::DatePicker::default()),
        // Navigation
        Entry::of(&tabs::INFO, tabs::Tabs::default()),
        Entry::of(&menu::INFO, menu::Menu::default()),
        Entry::of(&accordion::INFO, accordion::Accordion::default()),
        Entry::of(&command::INFO, command::Command::default()),
        Entry::of(&steps::INFO, steps::Steps::default()),
        Entry::of(&scroll_view::INFO, scroll_view::ScrollView::default()),
        // Feedback
        Entry::of(&alert::INFO, alert::Alert::default()),
        Entry::of(&progress::INFO, progress::Progress::default()),
        Entry::of(&spinner::INFO, spinner::Spinner::default()),
        Entry::of(&notification::INFO, notification::Notification::default()),
        Entry::of(&badge::INFO, badge::Badge::default()),
        Entry::of(&skeleton::INFO, skeleton::Skeleton::default()),
        Entry::of(&message::INFO, message::Message::default()),
        // Views
        Entry::of(&dialog::INFO, dialog::Dialog::default()),
        Entry::of(&sheet::INFO, sheet::Sheet::default()),
        Entry::of(&popover::INFO, popover::Popover::default()),
        Entry::of(&image::INFO, image::Image::default()),
        Entry::of(&editor::INFO, editor::Editor::default()),
        Entry::of(&split_view::INFO, split_view::SplitView::default()),
        // Data
        Entry::of(&table::INFO, table::Table::default()),
        Entry::of(&tree::INFO, tree::Tree::default()),
        Entry::of(&chart::INFO, chart::Chart::default()),
        Entry::of(&virtual_list::INFO, virtual_list::VirtualList::default()),
        Entry::of(&diff::INFO, diff::Diff::default()),
        Entry::of(&description_list::INFO, description_list::DescriptionList::default()),
    ]
}

#[cfg(test)]
mod tests {
    #[test]
    fn each_demo_has_its_own_name_and_a_file_named_after_it() {
        let all = super::all();
        let folder = std::path::Path::new(env!("CARGO_MANIFEST_DIR")).join("src/demos");
        for (index, entry) in all.iter().enumerate() {
            let info = entry.info;
            assert!(folder.join(format!("{}.rs", info.file())).exists(), "no file for {}", info.name);
            assert!(all[index + 1..].iter().all(|other| other.info.name != info.name));
        }
    }
}
