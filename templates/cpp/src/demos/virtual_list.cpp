// Virtual list: a thousand rows, of which only the visible ones are drawn.
#include "../demo.hpp"
#include "../ui.hpp"
#include "../control.hpp"

#include <algorithm>
#include <string_view>

namespace virtual_list {
namespace {
constexpr std::string_view states[] = {"Normal", "Jump 100", "Disabled"};
constexpr int total = 1000;
constexpr int rows = 4;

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
    selected = control::adjust(selected, state == 1 ? 100 : 1, 0, total - 1, key);
    return Reply::stay;
}

void render(qubix::Canvas &canvas, const qubix::Context &context) {
    const qubix::Theme &theme = *context.theme;
    int first = std::max(0, selected - rows + 1);
    // Only these few rows exist on screen; the others are never drawn or stored.
    for (int row = first; row < first + rows; row++)
        canvas.list_item({4, 44 + (row - first) * 20, 312, 20}, qubix::none, ui::format("event %04d", row + 1), row == selected && state != 2);
    canvas.text(ui::left, 126, ui::format("drew %d of %d rows", rows, total), theme.text, qubix::Font::small);
    static constexpr qubix::Hint hints[] = {{"z/c", "row"}};
    control::frame(canvas, context, {"Virtual list", states, state, result, hints});
}

constexpr std::string_view terms[] = {"long list", "lazy", "thousand rows", "performance"};
} // namespace

extern constexpr Demo demo{
    .info = {
        .name = "Virtual list",
        .category = Category::data,
        .terms = terms,
        .use = "A very long list, such as a log, drawn only where it shows.",
        .keys = "Z/C moves a row. F/X: Normal, Jump 100 and Disabled.",
        .result = "Four rows are drawn at any position, from the first to 1000.",
    },
    .file = "virtual_list",
    .handle_key = handle_key,
    .render = render,
};

} // namespace virtual_list
