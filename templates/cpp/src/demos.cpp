// The index of demos, in catalogue order within each category.
//
// Each demo is one file in src/demos, which the build compiles on its own. To remove a demo,
// delete its file and its two lines here.
#include "demos.hpp"

namespace title_bar { extern const Demo demo; }
namespace key_hints { extern const Demo demo; }
namespace page_dots { extern const Demo demo; }
namespace tiles { extern const Demo demo; }
namespace list { extern const Demo demo; }
namespace empty_state { extern const Demo demo; }
namespace text_entry { extern const Demo demo; }
namespace key_events { extern const Demo demo; }
namespace modifiers { extern const Demo demo; }
namespace hold_key { extern const Demo demo; }
namespace shapes { extern const Demo demo; }
namespace blending { extern const Demo demo; }
namespace clipping { extern const Demo demo; }
namespace rgb565 { extern const Demo demo; }
namespace hit_test { extern const Demo demo; }
namespace frame_size { extern const Demo demo; }
namespace palette { extern const Demo demo; }
namespace icons { extern const Demo demo; }
namespace fonts { extern const Demo demo; }
namespace wallpaper { extern const Demo demo; }
namespace alignment { extern const Demo demo; }
namespace theme_files { extern const Demo demo; }
namespace motion { extern const Demo demo; }
namespace date_math { extern const Demo demo; }
namespace battery { extern const Demo demo; }
namespace caps { extern const Demo demo; }
namespace device_status { extern const Demo demo; }
namespace app_lifecycle { extern const Demo demo; }
namespace parts_counter { extern const Demo demo; }
namespace stopwatch { extern const Demo demo; }
namespace arithmetic { extern const Demo demo; }
namespace search { extern const Demo demo; }
namespace form { extern const Demo demo; }
namespace event_log { extern const Demo demo; }
namespace button { extern const Demo demo; }
namespace checkbox { extern const Demo demo; }
namespace switch_ { extern const Demo demo; }
namespace clipboard { extern const Demo demo; }
namespace rating { extern const Demo demo; }
namespace toolbar { extern const Demo demo; }
namespace slider { extern const Demo demo; }
namespace number_input { extern const Demo demo; }
namespace radio { extern const Demo demo; }
namespace select_ { extern const Demo demo; }
namespace time_field { extern const Demo demo; }
namespace colour_picker { extern const Demo demo; }
namespace date_picker { extern const Demo demo; }
namespace tabs { extern const Demo demo; }
namespace menu { extern const Demo demo; }
namespace accordion { extern const Demo demo; }
namespace command { extern const Demo demo; }
namespace steps { extern const Demo demo; }
namespace scroll_view { extern const Demo demo; }
namespace alert { extern const Demo demo; }
namespace progress { extern const Demo demo; }
namespace spinner { extern const Demo demo; }
namespace notification { extern const Demo demo; }
namespace badge { extern const Demo demo; }
namespace skeleton { extern const Demo demo; }
namespace message { extern const Demo demo; }
namespace dialog { extern const Demo demo; }
namespace sheet { extern const Demo demo; }
namespace popover { extern const Demo demo; }
namespace image { extern const Demo demo; }
namespace editor { extern const Demo demo; }
namespace split_view { extern const Demo demo; }
namespace table { extern const Demo demo; }
namespace tree { extern const Demo demo; }
namespace chart { extern const Demo demo; }
namespace virtual_list { extern const Demo demo; }
namespace diff { extern const Demo demo; }
namespace description_list { extern const Demo demo; }

std::span<const Demo *const> all_demos() {
    static constexpr const Demo *all[] = {
        // Widgets
        &title_bar::demo,
        &key_hints::demo,
        &page_dots::demo,
        &tiles::demo,
        &list::demo,
        &empty_state::demo,
        // Input
        &text_entry::demo,
        &key_events::demo,
        &modifiers::demo,
        &hold_key::demo,
        // Drawing
        &shapes::demo,
        &blending::demo,
        &clipping::demo,
        &rgb565::demo,
        &hit_test::demo,
        &frame_size::demo,
        // Style
        &palette::demo,
        &icons::demo,
        &fonts::demo,
        &wallpaper::demo,
        &alignment::demo,
        &theme_files::demo,
        // Runtime
        &motion::demo,
        &date_math::demo,
        &battery::demo,
        &caps::demo,
        &device_status::demo,
        &app_lifecycle::demo,
        // Recipes
        &parts_counter::demo,
        &stopwatch::demo,
        &arithmetic::demo,
        &search::demo,
        &form::demo,
        &event_log::demo,
        // Actions
        &button::demo,
        &checkbox::demo,
        &switch_::demo,
        &clipboard::demo,
        &rating::demo,
        &toolbar::demo,
        // Fields
        &slider::demo,
        &number_input::demo,
        &radio::demo,
        &select_::demo,
        &time_field::demo,
        &colour_picker::demo,
        &date_picker::demo,
        // Navigation
        &tabs::demo,
        &menu::demo,
        &accordion::demo,
        &command::demo,
        &steps::demo,
        &scroll_view::demo,
        // Feedback
        &alert::demo,
        &progress::demo,
        &spinner::demo,
        &notification::demo,
        &badge::demo,
        &skeleton::demo,
        &message::demo,
        // Views
        &dialog::demo,
        &sheet::demo,
        &popover::demo,
        &image::demo,
        &editor::demo,
        &split_view::demo,
        // Data
        &table::demo,
        &tree::demo,
        &chart::demo,
        &virtual_list::demo,
        &diff::demo,
        &description_list::demo,
    };
    return all;
}
