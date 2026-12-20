// Number input: a whole number within limits, changed with Z and C.
#include "../demo.hpp"
#include "../ui.hpp"
#include "../control.hpp"

#include <string_view>

namespace number_input {
namespace {
constexpr std::string_view states[] = {"Normal", "Step 5", "Disabled"};

int state = 0, value = 1;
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
    int before = value;
    value = control::adjust(value, state == 1 ? 5 : 1, 1, 99, key);
    result = value == before ? "Stays within 1 to 99" : "";
    return Reply::stay;
}

void render(qubix::Canvas &canvas, const qubix::Context &context) {
    const qubix::Theme &theme = *context.theme;
    canvas.text(60, 76, "Copies", theme.name);
    control::box(canvas, theme, 70, 60, ui::format("- %d +", value), false, state == 2);
    static constexpr qubix::Hint hints[] = {{"z/c", "-/+"}};
    control::frame(canvas, context, {"Number input", states, state, result, hints});
}

constexpr std::string_view terms[] = {"stepper", "quantity", "spin box", "count"};
} // namespace

extern constexpr Demo demo{
    .info = {
        .name = "Number input",
        .category = Category::fields,
        .terms = terms,
        .use = "A small quantity, such as the number of copies.",
        .keys = "Z/C changes it. F/X: Normal, Step 5 and Disabled.",
        .result = "It never leaves 1 to 99, and says so at either end.",
    },
    .file = "number_input",
    .handle_key = handle_key,
    .render = render,
};

} // namespace number_input
