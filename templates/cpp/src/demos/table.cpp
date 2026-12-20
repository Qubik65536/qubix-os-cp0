// Table: rows and aligned columns, sortable without losing alignment.
#include "../demo.hpp"
#include "../ui.hpp"
#include "../control.hpp"

#include <string_view>

namespace table {
namespace {
constexpr std::string_view states[] = {"Normal", "By peak", "Disabled"};
struct Row {
    std::string_view track;
    int peak, average;
};
constexpr Row by_name[] = {{"Bass", -8, -18}, {"Drum", -4, -12}, {"Lead", -6, -15}};
constexpr Row by_peak[] = {by_name[1], by_name[2], by_name[0]};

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
    canvas.text(12, 48, "Track", theme.text);
    canvas.text_right(210, 48, "Peak", theme.text);
    canvas.text_right(300, 48, "Average", theme.text);
    const Row *rows = state == 1 ? by_peak : by_name;
    for (int index = 0; index < 3; index++) {
        qubix::Rect rect{4, 62 + index * 20, 312, 20};
        bool chosen = index == selected && state != 2;
        canvas.list_item(rect, qubix::none, rows[index].track, chosen);
        qubix::Color color = chosen && theme.selected_fill ? theme.text_on_main : theme.name;
        canvas.text_right(210, rect.y + 6, ui::format("%d", rows[index].peak), color);
        canvas.text_right(300, rect.y + 6, ui::format("%d", rows[index].average), color);
    }
    static constexpr qubix::Hint hints[] = {{"z/c", "row"}};
    control::frame(canvas, context, {"Table", states, state, result, hints});
}

constexpr std::string_view terms[] = {"columns", "grid", "sort", "levels"};
} // namespace

extern constexpr Demo demo{
    .info = {
        .name = "Table",
        .category = Category::data,
        .terms = terms,
        .use = "Rows with several values each, such as track levels.",
        .keys = "Z/C selects a row. F/X: Normal, By peak and Disabled.",
        .result = "Numbers align on the right in both orders.",
    },
    .file = "table",
    .handle_key = handle_key,
    .render = render,
};

} // namespace table
