// Colour picker: chooses a colour role, never a literal colour.
#include "../demo.hpp"
#include "../ui.hpp"
#include "../control.hpp"

#include <string_view>

namespace colour_picker {
namespace {
constexpr std::string_view states[] = {"Normal", "Contrast", "Disabled"};
constexpr std::string_view roles[] = {"main", "highlight", "icon", "name"};
constexpr qubix::Color qubix::Theme::*colors[] = {&qubix::Theme::main, &qubix::Theme::highlight, &qubix::Theme::icon, &qubix::Theme::name};

int state = 0, chosen = 0;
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
    chosen = control::cycle(chosen, 4, key);
    result = roles[chosen];
    return Reply::stay;
}

void render(qubix::Canvas &canvas, const qubix::Context &context) {
    const qubix::Theme &theme = *context.theme;
    for (int index = 0; index < 4; index++) {
        qubix::Rect rect{60 + index * 52, 56, 44, 30};
        canvas.fill(rect, theme.*colors[index]);
        if (index == chosen && state != 2) canvas.stroke({rect.x - 3, rect.y - 3, rect.w + 6, rect.h + 6}, 1, theme.name);
        if (state == 1) canvas.text(rect.x + 10, rect.y + 11, "Aa", theme.background);
    }
    canvas.text(60, 100, roles[chosen], theme.name);
    static constexpr qubix::Hint hints[] = {{"z/c", "choose"}};
    control::frame(canvas, context, {"Colour picker", states, state, result, hints});
}

constexpr std::string_view terms[] = {"color picker", "colour role", "accent", "swatch"};
} // namespace

extern constexpr Demo demo{
    .info = {
        .name = "Colour picker",
        .category = Category::fields,
        .terms = terms,
        .use = "Let someone pick a theme colour by its role name.",
        .keys = "Z/C chooses a role. F/X: Normal, Contrast and Disabled.",
        .result = "The role name names the choice, so it survives a theme change.",
    },
    .file = "colour_picker",
    .handle_key = handle_key,
    .render = render,
};

} // namespace colour_picker
