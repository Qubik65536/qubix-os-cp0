// Command: find an action by typing part of its name.
#include "../demo.hpp"
#include "../ui.hpp"
#include "../control.hpp"

#include <string>
#include <string_view>

namespace command {
namespace {
constexpr std::string_view states[] = {"Normal", "No matches", "Disabled"};
constexpr std::string_view commands[] = {"Open Editor", "Open Files", "Open Terminal"};

int state = 0, focus = 0;
std::string result;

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
    if (state == 1) {
        result = "Nothing to run";
        return Reply::stay;
    }
    focus = control::cycle(focus, 3, key);
    result = qubix::is(key, QUBIX_KEY_ENTER) ? "Ran " + std::string(commands[focus]) : "";
    return Reply::stay;
}

void render(qubix::Canvas &canvas, const qubix::Context &context) {
    const qubix::Theme &theme = *context.theme;
    canvas.text_field({4, 44, 312, 20}, ">", state == 1 ? "xyz" : "open");
    if (state == 1) ui::paragraph(canvas, 74, "No command matches xyz. Backspace widens the search.", theme.text);
    else
        for (int index = 0; index < 3; index++) canvas.list_item({4, 66 + index * 20, 312, 20}, qubix::none, commands[index], index == focus && state != 2);
    static constexpr qubix::Hint hints[] = {{"z/c", "move"}, {"ent", "run"}};
    control::frame(canvas, context, {"Command", states, state, result, hints});
}

constexpr std::string_view terms[] = {"command palette", "quick action", "run"};
} // namespace

extern constexpr Demo demo{
    .info = {
        .name = "Command",
        .category = Category::navigation,
        .terms = terms,
        .use = "Reach any action by name, without menus.",
        .keys = "Z/C moves, Enter runs. F/X: Normal, No matches and Disabled.",
        .result = "With no match, a hint says how to widen the search.",
    },
    .file = "command",
    .handle_key = handle_key,
    .render = render,
};

} // namespace command
