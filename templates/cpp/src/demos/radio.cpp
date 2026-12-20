// Radio: exactly one of a few choices. A new choice clears the old one.
#include "../demo.hpp"
#include "../ui.hpp"
#include "../control.hpp"

#include <algorithm>
#include <string_view>

namespace radio {
namespace {
constexpr std::string_view states[] = {"Normal", "Two choices", "Disabled"};
constexpr std::string_view units[] = {"Degrees", "Radians", "Gradians"};

int state = 0, chosen = 0;
std::string_view result;

int count() { return state == 1 ? 2 : 3; }

Reply handle_key(const qubix::Key &key) {
    if (!key.down) return Reply::stay;
    if (qubix::is(key, QUBIX_KEY_ESC)) return Reply::leave;
    if (control::change_state(state, 3, key)) {
        chosen = std::min(chosen, count() - 1);
        result = {};
        return Reply::stay;
    }
    if (control::step(key) == 0) return Reply::stay;
    if (state == 2) {
        result = control::disabled_result;
        return Reply::stay;
    }
    chosen = control::cycle(chosen, count(), key);
    result = units[chosen];
    return Reply::stay;
}

void render(qubix::Canvas &canvas, const qubix::Context &context) {
    const qubix::Theme &theme = *context.theme;
    for (int index = 0; index < count(); index++) {
        int y = 54 + index * 22;
        canvas.stroke({80, y, 14, 14}, 1, state == 2 ? theme.wallpaper : theme.main);
        if (index == chosen) canvas.fill({84, y + 4, 6, 6}, state == 2 ? theme.wallpaper : theme.highlight);
        canvas.text(104, y + 3, units[index], state == 2 ? theme.wallpaper : theme.name);
    }
    static constexpr qubix::Hint hints[] = {{"z/c", "choose"}};
    control::frame(canvas, context, {"Radio", states, state, result, hints});
}

constexpr std::string_view terms[] = {"Choices", "option", "single choice", "radio button"};
} // namespace

extern constexpr Demo demo{
    .info = {
        .name = "Radio",
        .category = Category::fields,
        .terms = terms,
        .use = "One of a few choices, all visible, such as the angle unit.",
        .keys = "Z/C picks the previous or next. F/X: Normal, Two choices and Disabled.",
        .result = "Exactly one is chosen. Fewer choices keep a valid one.",
    },
    .file = "radio",
    .handle_key = handle_key,
    .render = render,
};

} // namespace radio
