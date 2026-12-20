// Split view: two panes side by side, with a divider you can move.
#include "../demo.hpp"
#include "../ui.hpp"
#include "../control.hpp"

#include <string_view>

namespace split_view {
namespace {
constexpr std::string_view states[] = {"Normal", "Stacked", "Disabled"};

int state = 0;
/// The left pane's share, in tenths.
int share = 5;
std::string_view result;

Reply handle_key(const qubix::Key &key) {
    if (!key.down) return Reply::stay;
    if (qubix::is(key, QUBIX_KEY_ESC)) return Reply::leave;
    if (control::change_state(state, 3, key)) {
        result = {};
        return Reply::stay;
    }
    if (control::step(key) == 0) return Reply::stay;
    if (state == 2) {
        result = control::disabled_result;
        return Reply::stay;
    }
    // Keep room for the smaller pane.
    share = control::adjust(share, 1, 3, 7, key);
    result = share == 3 || share == 7 ? "Smallest pane reached" : "";
    return Reply::stay;
}

void render(qubix::Canvas &canvas, const qubix::Context &context) {
    const qubix::Theme &theme = *context.theme;
    qubix::Rect area{4, 46, 312, 80};
    if (state == 1) {
        int top_height = area.h * share / 10;
        canvas.stroke({area.x, area.y, area.w, top_height}, 1, theme.main);
        canvas.stroke({area.x, area.y + top_height, area.w, area.h - top_height}, 1, theme.main);
        canvas.text(12, area.y + 6, "Files", theme.name);
        canvas.text(12, area.y + top_height + 6, "Preview", theme.name);
    } else {
        int left_width = area.w * share / 10;
        canvas.stroke({area.x, area.y, left_width, area.h}, 1, theme.main);
        canvas.stroke({area.x + left_width, area.y, area.w - left_width, area.h}, 1, state == 2 ? theme.wallpaper : theme.main);
        canvas.fill({area.x + left_width - 1, area.y + 30, 3, 20}, state == 2 ? theme.wallpaper : theme.highlight);
        canvas.text(12, area.y + 6, "Files", theme.name);
        canvas.text(area.x + left_width + 8, area.y + 6, "Preview", theme.name);
    }
    static constexpr qubix::Hint hints[] = {{"z/c", "resize"}};
    control::frame(canvas, context, {"Split view", states, state, result, hints});
}

constexpr std::string_view terms[] = {"panes", "divider", "preview", "columns"};
} // namespace

extern constexpr Demo demo{
    .info = {
        .name = "Split view",
        .category = Category::views,
        .terms = terms,
        .use = "Two things side by side, such as files and a preview.",
        .keys = "Z/C moves the divider. F/X: Normal, Stacked and Disabled.",
        .result = "Neither pane gets smaller than three tenths.",
    },
    .file = "split_view",
    .handle_key = handle_key,
    .render = render,
};

} // namespace split_view
