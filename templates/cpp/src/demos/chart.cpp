// Chart: values over time, with a cursor that reads one exactly.
#include "../demo.hpp"
#include "../ui.hpp"
#include "../control.hpp"

#include <string_view>

namespace chart {
namespace {
constexpr std::string_view states[] = {"Normal", "Line", "Disabled"};
constexpr int samples[] = {-62, -58, -71, -55, -49, -60, -52, -47};
constexpr int count = 8;

int state = 0, cursor = count - 1;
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
    cursor = control::cycle(cursor, count, key);
    return Reply::stay;
}

void render(qubix::Canvas &canvas, const qubix::Context &context) {
    const qubix::Theme &theme = *context.theme;
    constexpr int bottom = 118;
    for (int index = 0; index < count; index++) {
        // -80 dBm at the bottom, -40 dBm at the top.
        int height = (samples[index] + 80) * 64 / 40;
        int x = 20 + index * 26;
        qubix::Color color = index == cursor && state != 2 ? theme.highlight : theme.main;
        if (state == 1) canvas.fill({x + 6, bottom - height - 2, 5, 5}, color);
        else canvas.fill({x, bottom - height, 18, height}, color);
    }
    canvas.fill({16, bottom, 214, 1}, theme.wallpaper);
    canvas.text(238, 60, ui::format("%d dBm", samples[cursor]), theme.name);
    canvas.text(238, 78, "signal", theme.text, qubix::Font::small);
    static constexpr qubix::Hint hints[] = {{"z/c", "sample"}};
    control::frame(canvas, context, {"Chart", states, state, result, hints});
}

constexpr std::string_view terms[] = {"graph", "bars", "line", "history", "signal"};
} // namespace

extern constexpr Demo demo{
    .info = {
        .name = "Chart",
        .category = Category::data,
        .terms = terms,
        .use = "A history of values, such as Wi-Fi signal.",
        .keys = "Z/C moves the cursor. F/X: Normal, Line and Disabled.",
        .result = "The selected sample gives its exact value beside the chart.",
    },
    .file = "chart",
    .handle_key = handle_key,
    .render = render,
};

} // namespace chart
