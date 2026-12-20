// Text entry: a field where plain letters type, with Backspace and a line to commit.
#include "../demo.hpp"
#include "../ui.hpp"

#include <algorithm>
#include <string>
#include <string_view>

namespace text_entry {
namespace {
constexpr size_t most = 30;

std::string line;
std::string committed[3];
int count = 0;

void commit() {
    if (line.empty()) return;
    // The newest line goes first.
    for (int index = std::min(count, 2); index > 0; index--) committed[index] = committed[index - 1];
    committed[0] = line;
    count = std::min(count + 1, 3);
    line.clear();
}

Reply handle_key(const qubix::Key &key) {
    if (!key.down) return Reply::stay;
    if (qubix::is_character(key)) {
        if (line.size() < most && !key.ctrl && !key.alt) line.push_back(static_cast<char>(key.character));
        else if (key.ctrl && key.character == 'u') line.clear();
        return Reply::stay;
    }
    switch (key.named) {
    case QUBIX_KEY_ESC: return Reply::leave;
    case QUBIX_KEY_SPACE:
        if (line.size() < most) line.push_back(' ');
        break;
    case QUBIX_KEY_BACKSPACE:
        if (!line.empty()) line.pop_back();
        break;
    case QUBIX_KEY_ENTER: commit(); break;
    default: break;
    }
    return Reply::stay;
}

void render(qubix::Canvas &canvas, const qubix::Context &context) {
    const qubix::Theme &theme = *context.theme;
    canvas.text_field({4, 22, 312, 23}, "~$", line);
    canvas.text(ui::left, 52, ui::format("%zu of %zu characters", line.size(), most), theme.text);
    for (int index = 0; index < count; index++) canvas.text(ui::left, 74 + index * 18, committed[index], index == 0 ? theme.name : theme.text);
    canvas.title_bar("text entry");
    static constexpr qubix::Hint hints[] = {{"ent", "commit"}, {"bksp", "delete"}, {"ctrl+u", "clear"}};
    canvas.hint_bar(hints);
}

constexpr std::string_view terms[] = {"drawTextField", "typing", "field", "input"};
} // namespace

extern constexpr Demo demo{
    .info = {
        .name = "Text entry",
        .category = Category::input,
        .terms = terms,
        .use = "Typing into a field. Plain letters type, so they cannot move.",
        .keys = "Type fxzc: they appear as text. Backspace deletes, Ctrl+U clears, Enter commits.",
        .result = "The field stops at 30 characters. Committed lines list below, newest first.",
    },
    .file = "text_entry",
    .handle_key = handle_key,
    .render = render,
};

} // namespace text_entry
