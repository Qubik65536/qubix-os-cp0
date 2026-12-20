// Slider: a value between two ends. Z and C step it, Fine steps by one.
#include "../demo.hpp"
#include "../ui.hpp"
#include "../control.hpp"

#include <cmath>
#include <cstdio>
#include <string_view>

namespace slider {
namespace {
constexpr std::string_view states[] = {"Normal", "Fine", "Disabled"};

int state = 0, value = 70;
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
    value = control::adjust(value, state == 1 ? 1 : 10, 0, 100, key);
    result = value == 0 || value == 100 ? "At the end" : "";
    return Reply::stay;
}

void render(qubix::Canvas &canvas, const qubix::Context &context) {
    const qubix::Theme &theme = *context.theme;
    bool muted = state == 2;
    canvas.text(40, 60, "Volume", muted ? theme.wallpaper : theme.name);
    canvas.fill({40, 82, 200, 4}, theme.tile);
    canvas.fill({40, 82, value * 2, 4}, muted ? theme.wallpaper : theme.main);
    canvas.fill({36 + value * 2, 76, 8, 16}, muted ? theme.wallpaper : theme.highlight);
    char percent[8];
    int length = std::snprintf(percent, sizeof percent, "%d%%", value);
    canvas.text(256, 79, std::string_view(percent, static_cast<size_t>(length)), theme.name);
    static constexpr qubix::Hint hints[] = {{"z/c", "-/+"}};
    control::frame(canvas, context, {"Slider", states, state, result, hints});
}

constexpr std::string_view terms[] = {"range", "volume", "value"};
} // namespace

extern constexpr Demo demo{
    .info = {
        .name = "Slider",
        .category = Category::fields,
        .terms = terms,
        .use = "A value between two ends, such as volume.",
        .keys = "C raises it from 70% to 80%. F/X: Normal, Fine and Disabled.",
        .result = "The same key adds one point in Fine and nothing in Disabled.",
    },
    .file = "slider",
    .handle_key = handle_key,
    .render = render,
};

} // namespace slider
