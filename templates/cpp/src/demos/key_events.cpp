// Key events: every press and release as the app gets it, with its modifiers.
#include "../demo.hpp"
#include "../ui.hpp"

#include <algorithm>
#include <string>
#include <string_view>

namespace key_events {
namespace {
constexpr int kept = 6;

qubix::Key events[kept];
int count = 0;

Reply handle_key(const qubix::Key &key) {
    if (key.down && qubix::is(key, QUBIX_KEY_ESC)) return Reply::leave;
    // The newest event goes first.
    for (int index = std::min(count, kept - 1); index > 0; index--) events[index] = events[index - 1];
    events[0] = key;
    count = std::min(count + 1, kept);
    return Reply::stay;
}

std::string describe(const qubix::Key &key) {
    const char *state = key.down ? "down" : "up  ";
    const char *ctrl = key.ctrl ? "ctrl+" : "";
    const char *alt = key.alt ? "alt+" : "";
    if (qubix::is_character(key)) return ui::format("%s  %s%s%c", state, ctrl, alt, key.character);
    std::string_view name = qubix::key_name(key);
    return ui::format("%s  %s%s%.*s", state, ctrl, alt, static_cast<int>(name.size()), name.data());
}

void render(qubix::Canvas &canvas, const qubix::Context &context) {
    const qubix::Theme &theme = *context.theme;
    canvas.title_bar("key events");
    if (count == 0) ui::paragraph(canvas, 30, "Press any key. Try f x z c, then Fn with them, then Ctrl+C.", theme.name);
    for (int index = 0; index < count; index++) canvas.text(ui::left, 28 + index * 20, describe(events[index]), index == 0 ? theme.highlight : theme.text);
    static constexpr qubix::Hint hints[] = {{"esc", "back"}};
    canvas.hint_bar(hints);
}

constexpr std::string_view terms[] = {"KeyEvent", "handleKey", "modifiers", "ctrl", "Fn"};
} // namespace

extern constexpr Demo demo{
    .info = {
        .name = "Key events",
        .category = Category::input,
        .terms = terms,
        .use = "What an app receives for a key: the key, down or up, and Ctrl and Alt.",
        .keys = "Type fxzc, then Fn with the same keys, then Ctrl+C.",
        .result = "Plain letters arrive as characters, Fn+F/X/Z/C as up, down, left and right.",
    },
    .file = "key_events",
    .handle_key = handle_key,
    .render = render,
};

} // namespace key_events
