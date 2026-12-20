// Modifiers: which of Ctrl and Alt came with the last key. Shift arrives as capitals.
#include "../demo.hpp"
#include "../ui.hpp"

#include <cctype>
#include <optional>
#include <string>
#include <string_view>

namespace modifiers {
namespace {
std::optional<qubix::Key> last;

Reply handle_key(const qubix::Key &key) {
    if (!key.down) return Reply::stay;
    if (qubix::is(key, QUBIX_KEY_ESC)) return Reply::leave;
    last = key;
    return Reply::stay;
}

void lamp(qubix::Canvas &canvas, const qubix::Theme &theme, int x, std::string_view label, bool on) {
    qubix::Rect rect{x, 40, 90, 40};
    if (on) canvas.fill(rect, theme.main);
    else canvas.stroke(rect, 1, theme.main);
    canvas.text(x + 45 - qubix::text_width(label) / 2, 55, label, on ? theme.text_on_main : theme.text);
}

void render(qubix::Canvas &canvas, const qubix::Context &context) {
    const qubix::Theme &theme = *context.theme;
    lamp(canvas, theme, 10, "ctrl", last && last->ctrl);
    lamp(canvas, theme, 115, "alt", last && last->alt);
    lamp(canvas, theme, 220, "capital", last && qubix::is_character(*last) && std::isupper(last->character));
    std::string key = "press a key";
    if (last && qubix::is_character(*last)) key = ui::format("key: %c", last->character);
    else if (last) key = "key: " + std::string(qubix::key_name(*last));
    canvas.text(ui::left, 98, key, theme.name);
    ui::paragraph(canvas, 118, "Try Ctrl+C, Alt+X and Shift+A.", theme.text);
    canvas.title_bar("modifiers");
    static constexpr qubix::Hint hints[] = {{"esc", "back"}};
    canvas.hint_bar(hints);
}

constexpr std::string_view terms[] = {"ctrl", "alt", "shift", "KeyEvent"};
} // namespace

extern constexpr Demo demo{
    .info = {
        .name = "Modifiers",
        .category = Category::input,
        .terms = terms,
        .use = "Shortcuts such as Ctrl+S check the modifier flags of a key event.",
        .keys = "Press Ctrl+C, then Alt+X, then Shift+A.",
        .result = "Ctrl and Alt light up. Shift has no flag: the character is a capital.",
    },
    .file = "modifiers",
    .handle_key = handle_key,
    .render = render,
};

} // namespace modifiers
