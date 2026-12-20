// Scroll view: text longer than the screen, with a bar that shows where you are.
#include "../demo.hpp"
#include "../ui.hpp"
#include "../control.hpp"

#include <algorithm>
#include <string_view>

namespace scroll_view {
namespace {
constexpr std::string_view states[] = {"Normal", "Page", "Disabled"};
constexpr std::string_view lines[] = {
    "Qubix keeps every key in reach.", "Home shows six tiles a page.",     "F X Z C move the selection.",    "Enter opens, Space searches.",
    "Hold Tab to lock the device.",    "Hold Esc to go Home.",             "Fn+H shows help anywhere.",      "Themes give colours to roles.",
    "Apps draw into a framebuffer.",   "Events arrive on standard input.", "The kit does the rest for you.", "That is all for now.",
};
constexpr int total = 12;
constexpr int visible = 5;

int state = 0, first = 0;
std::string_view result;

Reply handle_key(const qubix::Key &key) {
    if (!key.down) return Reply::stay;
    if (qubix::is(key, QUBIX_KEY_ESC)) return Reply::leave;
    if (control::change_state(state, 3, key)) {
        result = {};
        return Reply::stay;
    }
    int step = control::step(key);
    if (step == 0) return Reply::stay;
    if (state == 2) {
        result = control::disabled_result;
        return Reply::stay;
    }
    int amount = state == 1 ? visible : 1;
    // Stop at the last complete view.
    first = std::clamp(first + step * amount, 0, total - visible);
    result = first == total - visible ? "The end" : "";
    return Reply::stay;
}

void render(qubix::Canvas &canvas, const qubix::Context &context) {
    const qubix::Theme &theme = *context.theme;
    for (int index = 0; index < visible; index++) canvas.text(ui::left, 48 + index * 16, lines[first + index], state == 2 ? theme.wallpaper : theme.name);
    qubix::Rect track{310, 46, 4, 80};
    canvas.fill(track, theme.tile);
    int thumb_height = track.h * visible / total;
    int thumb_top = track.y + (track.h - thumb_height) * first / (total - visible);
    canvas.fill({track.x, thumb_top, 4, thumb_height}, theme.main);
    static constexpr qubix::Hint hints[] = {{"z/c", "scroll"}};
    control::frame(canvas, context, {"Scroll view", states, state, result, hints});
}

constexpr std::string_view terms[] = {"scroll", "scrollbar", "long text", "pager"};
} // namespace

extern constexpr Demo demo{
    .info = {
        .name = "Scroll view",
        .category = Category::navigation,
        .terms = terms,
        .use = "Read text longer than the screen, such as help.",
        .keys = "Z/C scrolls. F/X: Normal, Page and Disabled.",
        .result = "It stops at the last full view. The bar shows the position.",
    },
    .file = "scroll_view",
    .handle_key = handle_key,
    .render = render,
};

} // namespace scroll_view
