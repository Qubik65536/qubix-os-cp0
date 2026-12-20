// Popover: a short explanation next to what has the focus.
#include "../demo.hpp"
#include "../ui.hpp"
#include "../control.hpp"

#include <string_view>

namespace popover {
namespace {
constexpr std::string_view states[] = {"Normal", "Extended", "Disabled"};
constexpr std::string_view rows[] = {"Screen timeout", "Key sounds", "Theme"};
constexpr std::string_view help[] = {"Dims the screen", "Click per key", "Screen colours"};

int state = 0, focus = 0;
bool open = false;
std::string_view result;

Reply handle_key(const qubix::Key &key) {
    if (!key.down) return Reply::stay;
    if (qubix::is(key, QUBIX_KEY_ESC)) {
        // Close the hint before leaving the page.
        if (!open) return Reply::leave;
        open = false;
        return Reply::stay;
    }
    if (control::change_state(state, 3, key)) {
        result = {};
        return Reply::stay;
    }
    if (!control::acts(key)) return Reply::stay;
    if (state == 2) {
        result = control::disabled_result;
        return Reply::stay;
    }
    focus = control::cycle(focus, 3, key);
    if (qubix::is(key, QUBIX_KEY_ENTER)) open = !open;
    return Reply::stay;
}

void render(qubix::Canvas &canvas, const qubix::Context &context) {
    const qubix::Theme &theme = *context.theme;
    for (int index = 0; index < 3; index++) canvas.list_item({4, 46 + index * 24, 180, 24}, qubix::none, rows[index], index == focus);
    if (open) {
        int y = 46 + focus * 24;
        qubix::Rect rect{190, y, 126, state == 1 ? 38 : 24};
        canvas.fill(rect, theme.tile);
        canvas.stroke(rect, 1, theme.highlight);
        canvas.text(196, y + 8, help[focus], theme.name, qubix::Font::small);
        if (state == 1) canvas.text(196, y + 22, "Fn+H for more", theme.text, qubix::Font::small);
    }
    static constexpr qubix::Hint hints[] = {{"z/c", "move"}, {"ent", "explain"}};
    control::frame(canvas, context, {"Popover", states, state, result, hints});
}

constexpr std::string_view terms[] = {"tooltip", "hint", "explain", "help"};
} // namespace

extern constexpr Demo demo{
    .info = {
        .name = "Popover",
        .category = Category::views,
        .terms = terms,
        .use = "A short explanation of one setting, next to it.",
        .keys = "Z/C moves, Enter shows or hides the hint. F/X: Normal, Extended, Disabled.",
        .result = "Esc closes the hint first, then leaves.",
    },
    .file = "popover",
    .handle_key = handle_key,
    .render = render,
};

} // namespace popover
