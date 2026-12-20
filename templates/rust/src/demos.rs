//! The index of demos, in catalogue order within each category.
//!
//! To remove a demo, delete its file in src/demos and its two lines here.

use crate::demo::Demo;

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

pub fn all() -> Vec<Box<dyn Demo>> {
    vec![
        // Widgets
        Box::new(title_bar::TitleBar::default()),
        Box::new(key_hints::KeyHints::default()),
        Box::new(page_dots::PageDots::default()),
        Box::new(tiles::Tiles::default()),
        Box::new(list::List::default()),
        Box::new(empty_state::EmptyState::default()),
        // Input
        Box::new(text_entry::TextEntry::default()),
        Box::new(key_events::KeyEvents::default()),
        Box::new(modifiers::Modifiers::default()),
        Box::new(hold_key::HoldKey::default()),
        // Drawing
        Box::new(shapes::Shapes::default()),
        Box::new(blending::Blending::default()),
        Box::new(clipping::Clipping::default()),
        Box::new(rgb565::Rgb565::default()),
        Box::new(hit_test::HitTest::default()),
        Box::new(frame_size::FrameSize::default()),
        // Style
        Box::new(palette::Palette::default()),
        Box::new(icons::Icons::default()),
        Box::new(fonts::Fonts::default()),
        Box::new(wallpaper::Wallpaper::default()),
        Box::new(alignment::Alignment::default()),
        Box::new(theme_files::ThemeFiles::default()),
        // Runtime
        Box::new(motion::Motion::default()),
        Box::new(date_math::DateMath::default()),
        Box::new(battery::Battery),
        Box::new(caps::Caps),
        Box::new(device_status::DeviceStatus),
        Box::new(app_lifecycle::AppLifecycle::default()),
        // Recipes
        Box::new(parts_counter::PartsCounter::default()),
        Box::new(stopwatch::Stopwatch::default()),
        Box::new(arithmetic::Arithmetic::default()),
        Box::new(search::Search::default()),
        Box::new(form::Form::default()),
        Box::new(event_log::EventLog::default()),
        // Actions
        Box::new(button::Button::default()),
        Box::new(checkbox::Checkbox::default()),
        Box::new(switch::Switch::default()),
        Box::new(clipboard::Clipboard::default()),
        Box::new(rating::Rating::default()),
        Box::new(toolbar::Toolbar::default()),
        // Fields
        Box::new(slider::Slider::default()),
        Box::new(number_input::NumberInput::default()),
        Box::new(radio::Radio::default()),
        Box::new(select::Select::default()),
        Box::new(time_field::TimeField::default()),
        Box::new(colour_picker::ColourPicker::default()),
        Box::new(date_picker::DatePicker::default()),
        // Navigation
        Box::new(tabs::Tabs::default()),
        Box::new(menu::Menu::default()),
        Box::new(accordion::Accordion::default()),
        Box::new(command::Command::default()),
        Box::new(steps::Steps::default()),
        Box::new(scroll_view::ScrollView::default()),
        // Feedback
        Box::new(alert::Alert::default()),
        Box::new(progress::Progress::default()),
        Box::new(spinner::Spinner::default()),
        Box::new(notification::Notification::default()),
        Box::new(badge::Badge::default()),
        Box::new(skeleton::Skeleton::default()),
        Box::new(message::Message::default()),
        // Views
        Box::new(dialog::Dialog::default()),
        Box::new(sheet::Sheet::default()),
        Box::new(popover::Popover::default()),
        Box::new(image::Image::default()),
        Box::new(editor::Editor::default()),
        Box::new(split_view::SplitView::default()),
        // Data
        Box::new(table::Table::default()),
        Box::new(tree::Tree::default()),
        Box::new(chart::Chart::default()),
        Box::new(virtual_list::VirtualList::default()),
        Box::new(diff::Diff::default()),
        Box::new(description_list::DescriptionList::default()),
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
