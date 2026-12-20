// Empty state: what a list says when nothing is in it, and how to get out of it.
#include "../demo.hpp"
#include "../ui.hpp"

#include <cstdio>
#include <string>
#include <string_view>
#include <vector>

namespace empty_state {
namespace {
constexpr std::string_view names[] = {"settings", "files", "terminal", "network"};

std::string query = "zz";

Reply handle_key(const qubix::Key &key) {
    if (!key.down) return Reply::stay;
    if (qubix::is_character(key) && !key.ctrl && query.size() < 24) query.push_back(static_cast<char>(key.character));
    if (qubix::is(key, QUBIX_KEY_BACKSPACE) && !query.empty()) query.pop_back();
    if (qubix::is(key, QUBIX_KEY_ESC)) return Reply::leave;
    return Reply::stay;
}

void render(qubix::Canvas &canvas, const qubix::Context &context) {
    const qubix::Theme &theme = *context.theme;
    canvas.text_field({4, 22, 312, 23}, "~$", query);
    int shown = 0;
    for (std::string_view name : names) {
        if (name.find(query) == std::string_view::npos) continue;
        canvas.list_item({4, 48 + shown * 26, 312, 26}, qubix::none, name, shown == 0);
        shown++;
    }
    if (shown == 0) {
        canvas.text(12, 58, "no app has this in its name", theme.text);
        ui::paragraph(canvas, 80, "Say what is missing and how to fix it: Backspace clears the filter.", theme.name);
    }
    canvas.title_bar("find");
    static constexpr qubix::Hint hints[] = {{"bksp", "clear"}, {"esc", "back"}};
    canvas.hint_bar(hints);
}

constexpr std::string_view terms[] = {"empty", "no results", "nothing found"};
} // namespace

extern constexpr Demo demo{
    .info = {
        .name = "Empty state",
        .category = Category::widgets,
        .terms = terms,
        .use = "A list with nothing to show still explains itself and offers the way back.",
        .keys = "Backspace clears the filter and the list returns. Type to empty it again.",
        .result = "The message replaces the rows. The text field keeps what you typed.",
    },
    .file = "empty_state",
    .handle_key = handle_key,
    .render = render,
};

} // namespace empty_state
