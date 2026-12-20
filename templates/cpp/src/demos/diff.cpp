// Diff: what changed, with old and new values together.
#include "../demo.hpp"
#include "../ui.hpp"
#include "../control.hpp"

#include <string>
#include <string_view>

namespace diff {
namespace {
constexpr std::string_view states[] = {"Normal", "Inline", "Disabled"};
struct Change {
    std::string_view name, old_value, new_value;
};
constexpr Change changes[] = {{"timeout", "2 min", "5 min"}, {"theme", "default", "orange"}, {"sounds", "on", "off"}};

int state = 0, selected = 0;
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
    selected = control::cycle(selected, 3, key);
    return Reply::stay;
}

void render(qubix::Canvas &canvas, const qubix::Context &context) {
    const qubix::Theme &theme = *context.theme;
    for (int index = 0; index < 3; index++) {
        const Change &change = changes[index];
        int y = 48 + index * 24;
        if (index == selected && state != 2) canvas.fill({4, y - 4, 312, 22}, theme.tile);
        canvas.text(12, y, change.name, theme.text);
        if (state == 1) {
            canvas.text(100, y, std::string(change.old_value) + " -> " + std::string(change.new_value), theme.name);
        } else {
            canvas.text(100, y, change.old_value, theme.wallpaper);
            canvas.text(210, y, change.new_value, theme.highlight);
        }
    }
    static constexpr qubix::Hint hints[] = {{"z/c", "line"}};
    control::frame(canvas, context, {"Diff", states, state, result, hints});
}

constexpr std::string_view terms[] = {"changes", "compare", "before after", "review"};
} // namespace

extern constexpr Demo demo{
    .info = {
        .name = "Diff",
        .category = Category::data,
        .terms = terms,
        .use = "Review changes before applying them, such as settings.",
        .keys = "Z/C selects a change. F/X: Normal, Inline and Disabled.",
        .result = "Old and new values stay on the same line in both layouts.",
    },
    .file = "diff",
    .handle_key = handle_key,
    .render = render,
};

} // namespace diff
