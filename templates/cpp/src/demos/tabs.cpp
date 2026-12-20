// Tabs: several documents in one place. Ctrl+Tab moves to the next.
#include "../demo.hpp"
#include "../ui.hpp"
#include "../control.hpp"

#include <string>
#include <string_view>

namespace tabs {
namespace {
constexpr std::string_view states[] = {"Normal", "Modified", "Disabled"};
constexpr std::string_view documents[] = {"main", "notes", "log"};

int state = 0, current = 0;
std::string_view result;

Reply handle_key(const qubix::Key &key) {
    if (!key.down) return Reply::stay;
    if (qubix::is(key, QUBIX_KEY_ESC)) return Reply::leave;
    if (control::change_state(state, 3, key)) {
        result = {};
        return Reply::stay;
    }
    bool next = qubix::is(key, QUBIX_KEY_TAB) && key.ctrl;
    if (!next && control::step(key) == 0) return Reply::stay;
    if (state == 2) {
        result = control::disabled_result;
        return Reply::stay;
    }
    current = next ? (current + 1) % 3 : control::cycle(current, 3, key);
    result = {};
    return Reply::stay;
}

void render(qubix::Canvas &canvas, const qubix::Context &context) {
    const qubix::Theme &theme = *context.theme;
    for (int index = 0; index < 3; index++) {
        qubix::Rect rect{20 + index * 94, 52, 90, 20};
        bool chosen = index == current;
        canvas.fill(rect, chosen ? theme.selected_tile : theme.tile);
        std::string label = std::string(documents[index]) + (state == 1 && index == 1 ? "*" : "");
        canvas.text(rect.x + 8, rect.y + 6, label, state == 2 ? theme.wallpaper : chosen && theme.selected_fill ? theme.text_on_main : theme.name);
    }
    canvas.stroke({20, 72, 280, 50}, 1, theme.main);
    canvas.text(30, 90, documents[current], theme.text);
    static constexpr qubix::Hint hints[] = {{"ctrl+tab", "next"}, {"z/c", "move"}};
    control::frame(canvas, context, {"Tabs", states, state, result, hints});
}

constexpr std::string_view terms[] = {"documents", "ctrl+tab", "pages"};
} // namespace

extern constexpr Demo demo{
    .info = {
        .name = "Tabs",
        .category = Category::navigation,
        .terms = terms,
        .use = "Several documents or views in one place, as in Editor.",
        .keys = "Ctrl+Tab or Z/C switches. F/X: Normal, Modified and Disabled.",
        .result = "An asterisk marks a modified document.",
    },
    .file = "tabs",
    .handle_key = handle_key,
    .render = render,
};

} // namespace tabs
