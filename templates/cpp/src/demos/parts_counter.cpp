// Parts counter: a small app. Count three kinds of parts and reset with a confirmation.
#include "../demo.hpp"
#include "../ui.hpp"

#include <algorithm>
#include <iterator>
#include <span>
#include <string_view>

namespace parts_counter {
namespace {
constexpr std::string_view parts[] = {"Screws", "Washers", "Nuts"};
constexpr int count = 3;

unsigned counts[count] = {4, 2, 1};
int selected = 0;
bool confirming = false;

Reply handle_key(const qubix::Key &key) {
    if (!key.down) return Reply::stay;
    if (confirming) {
        if (qubix::is(key, QUBIX_KEY_ENTER)) std::fill(std::begin(counts), std::end(counts), 0u);
        if (qubix::is(key, QUBIX_KEY_ENTER) || qubix::is(key, QUBIX_KEY_ESC)) confirming = false;
        return Reply::stay;
    }
    if (qubix::is(key, QUBIX_KEY_ESC)) return Reply::leave;
    if (qubix::is(key, QUBIX_KEY_BACKSPACE)) confirming = true;
    if (auto to = ui::direction(key)) switch (*to) {
        case ui::Direction::up: selected = (selected + count - 1) % count; break;
        case ui::Direction::down: selected = (selected + 1) % count; break;
        case ui::Direction::left: counts[selected] = counts[selected] > 0 ? counts[selected] - 1 : 0; break;
        case ui::Direction::right: counts[selected] = std::min(counts[selected] + 1, 999u); break;
        }
    return Reply::stay;
}

void render(qubix::Canvas &canvas, const qubix::Context &context) {
    const qubix::Theme &theme = *context.theme;
    unsigned total = 0;
    for (int index = 0; index < count; index++) {
        total += counts[index];
        qubix::Rect rect{4, 22 + index * 26, 312, 26};
        canvas.list_item(rect, qubix::none, parts[index], index == selected);
        bool filled = index == selected && theme.selected_fill;
        canvas.text_right(304, rect.y + 9, ui::format("%u", counts[index]), filled ? theme.text_on_main : theme.name);
    }
    canvas.text(ui::left, 110, ui::format("%u parts in total", total), theme.text);
    if (confirming) {
        qubix::Rect box{40, 40, 240, 60};
        canvas.fill(box, theme.tile);
        canvas.stroke(box, 1, theme.highlight);
        canvas.text(56, 56, "Reset all counts?", theme.name);
        canvas.text(56, 76, "Enter resets. Esc keeps.", theme.text);
    }
    canvas.title_bar("parts");
    static constexpr qubix::Hint asking[] = {{"ent", "reset"}, {"esc", "keep"}};
    static constexpr qubix::Hint counting[] = {{"f/x", "part"}, {"z/c", "-/+"}, {"bksp", "reset"}};
    canvas.hint_bar(confirming ? std::span<const qubix::Hint>(asking) : std::span<const qubix::Hint>(counting));
}

constexpr std::string_view terms[] = {"counter", "confirm", "list", "inventory"};
} // namespace

extern constexpr Demo demo{
    .info = {
        .name = "Parts counter",
        .category = Category::recipes,
        .terms = terms,
        .use = "A list, values that change in place, and a question before losing data.",
        .keys = "F/X picks a part, Z/C counts. Backspace asks to reset; Esc cancels.",
        .result = "Cancelling keeps every count. The total follows each change.",
    },
    .file = "parts_counter",
    .handle_key = handle_key,
    .render = render,
};

} // namespace parts_counter
