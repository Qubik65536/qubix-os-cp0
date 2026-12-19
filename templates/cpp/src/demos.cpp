// The index of demos, in catalogue order within each category.
//
// Each demo is one file in src/demos, included here so that the build needs no list of its
// own. To remove a demo, delete its file and its two lines here.
#include "demos.hpp"

#include "demos/title_bar.cpp"
#include "demos/key_hints.cpp"
#include "demos/page_dots.cpp"
#include "demos/tiles.cpp"
#include "demos/list.cpp"
#include "demos/empty_state.cpp"
#include "demos/motion.cpp"
#include "demos/arithmetic.cpp"
#include "demos/slider.cpp"
#include "demos/dialog.cpp"

std::span<const Demo *const> all_demos() {
    static constexpr const Demo *all[] = {
        // Widgets
        &title_bar::demo,
        &key_hints::demo,
        &page_dots::demo,
        &tiles::demo,
        &list::demo,
        &empty_state::demo,
        // Runtime
        &motion::demo,
        // Recipes
        &arithmetic::demo,
        // Fields
        &slider::demo,
        // Views
        &dialog::demo,
    };
    return all;
}
