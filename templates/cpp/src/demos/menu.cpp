// Menu: the actions for one item. Z/C moves, Enter picks.
#include "../demo.hpp"
#include "../ui.hpp"
#include "../control.hpp"

#include <span>
#include <string>
#include <string_view>

namespace menu {
namespace {
constexpr std::string_view states[] = {"Normal", "Compact", "Disabled"};
constexpr std::string_view long_names[] = {"Open file", "Edit label", "Move file"};
constexpr std::string_view short_names[] = {"View", "Edit", "Move"};

int state = 0, focus = 0;
std::string result;

std::span<const std::string_view> actions() { return state == 1 ? std::span<const std::string_view>(short_names) : std::span<const std::string_view>(long_names); }

Reply handle_key(const qubix::Key &key) {
    if (!key.down) return Reply::stay;
    if (qubix::is(key, QUBIX_KEY_ESC)) return Reply::leave;
    if (control::change_state(state, 3, key)) {
        result = {};
        return Reply::stay;
    }
    if (!control::acts(key)) return Reply::stay;
    if (state == 2) {
        result = control::disabled_result;
        return Reply::stay;
    }
    focus = control::cycle(focus, 3, key);
    result = qubix::is(key, QUBIX_KEY_ENTER) ? "Picked " + std::string(actions()[focus]) : "";
    return Reply::stay;
}

void render(qubix::Canvas &canvas, const qubix::Context &context) {
    const qubix::Theme &theme = *context.theme;
    canvas.text(20, 52, "notes.txt", theme.name);
    for (int index = 0; index < 3; index++) canvas.list_item({120, 48 + index * 24, 180, 24}, qubix::none, actions()[index], index == focus && state != 2);
    static constexpr qubix::Hint hints[] = {{"z/c", "move"}, {"ent", "pick"}};
    control::frame(canvas, context, {"Menu", states, state, result, hints});
}

constexpr std::string_view terms[] = {"actions", "context menu", "app menu"};
} // namespace

extern constexpr Demo demo{
    .info = {
        .name = "Menu",
        .category = Category::navigation,
        .terms = terms,
        .use = "The actions for one item, such as a file.",
        .keys = "Z/C moves, Enter picks. F/X: Normal, Compact and Disabled.",
        .result = "The action applies to the item named beside the menu.",
    },
    .file = "menu",
    .handle_key = handle_key,
    .render = render,
};

} // namespace menu
