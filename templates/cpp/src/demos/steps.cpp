// Steps: where you are in a sequence, and what blocks the next step.
#include "../demo.hpp"
#include "../ui.hpp"
#include "../control.hpp"

#include <algorithm>
#include <string_view>

namespace steps {
namespace {
constexpr std::string_view states[] = {"Normal", "Error", "Disabled"};
constexpr std::string_view names[] = {"Account", "Network", "Done"};

int state = 0, current = 0;
std::string_view result;

Reply handle_key(const qubix::Key &key) {
    if (!key.down) return Reply::stay;
    if (qubix::is(key, QUBIX_KEY_ESC)) return Reply::leave;
    if (control::change_state(state, 3, key)) {
        current = std::min(current, 1);
        result = {};
        return Reply::stay;
    }
    int step = control::step(key);
    if (step == 0) return Reply::stay;
    if (state == 2) {
        result = control::disabled_result;
        return Reply::stay;
    }
    if (step > 0 && state == 1 && current == 1) {
        result = "Fix Network first";
        return Reply::stay;
    }
    current = std::clamp(current + step, 0, 2);
    result = {};
    return Reply::stay;
}

void render(qubix::Canvas &canvas, const qubix::Context &context) {
    const qubix::Theme &theme = *context.theme;
    for (int index = 0; index < 3; index++) {
        int x = 30 + index * 96;
        bool failed = state == 1 && index == 1;
        bool reached = index <= current;
        canvas.fill({x, 60, 16, 16}, failed ? theme.highlight : reached && state != 2 ? theme.main : theme.tile);
        if (index + 1 < 3) canvas.fill({x + 20, 67, 72, 2}, index < current ? theme.main : theme.tile);
        canvas.text(x - 4, 86, names[index], index == current ? theme.name : theme.text);
    }
    static constexpr qubix::Hint hints[] = {{"z/c", "step"}};
    control::frame(canvas, context, {"Steps", states, state, result, hints});
}

constexpr std::string_view terms[] = {"progress", "wizard", "setup", "stepper"};
} // namespace

extern constexpr Demo demo{
    .info = {
        .name = "Steps",
        .category = Category::navigation,
        .terms = terms,
        .use = "A sequence such as setup: done, current and still to come.",
        .keys = "Z/C moves between steps. F/X: Normal, Error and Disabled.",
        .result = "An error stops you moving past it until it is fixed.",
    },
    .file = "steps",
    .handle_key = handle_key,
    .render = render,
};

} // namespace steps
