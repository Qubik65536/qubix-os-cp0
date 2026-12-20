// Key events: every press and release as the app gets it, with its modifiers.
#include "../demo.hpp"

#include <algorithm>
#include <array>
#include <string_view>

namespace key_events {
namespace {
using qubix::Role;
using qubix::Space;

constexpr size_t kept = 6;

/// A key event in words, such as "down  ctrl+c", printed into the frame.
std::string_view describe(qubix::Ui &ui, const qubix::Key &key) {
    std::string_view state = key.down ? "down" : "up  ";
    std::string_view ctrl = key.ctrl ? "ctrl+" : "";
    std::string_view alt = key.alt ? "alt+" : "";
    if (qubix::is_character(key)) return ui.print("{}  {}{}{}", state, ctrl, alt, static_cast<char>(key.character));
    return ui.print("{}  {}{}{}", state, ctrl, alt, qubix::key_name(key));
}

struct KeyEvents {
    /// The newest event first.
    std::array<qubix::Key, kept> events;
    size_t count = 0;

    Reply handle_key(const qubix::Key &key) {
        if (key.down && qubix::is(key, QUBIX_KEY_ESC)) return Reply::leave;
        for (size_t index = std::min(count, kept - 1); index > 0; index--) events[index] = events[index - 1];
        events[0] = key;
        count = std::min(count + 1, kept);
        return Reply::stay;
    }

    void view(qubix::Ui &ui) const {
        ui.hint("esc", "back");
        auto lines = ui.column().padding(Space::small).gap(Space::medium);
        if (count == 0) lines.child(ui.text("Press any key. Try f x z c, then Fn with them, then Ctrl+C.").wrap().color(Role::name));
        for (size_t index = 0; index < count; index++) lines.child(ui.text(describe(ui, events[index])).color(index == 0 ? Role::highlight : Role::text));
        ui.add(lines);
    }
};

constexpr std::string_view terms[] = {"KeyEvent", "handleKey", "modifiers", "ctrl", "Fn"};
} // namespace

extern constexpr Demo demo = Demo::of<KeyEvents>({
    .info = {
        .name = "Key events",
        .category = Category::input,
        .terms = terms,
        .use = "What an app receives for a key: the key, down or up, and Ctrl and Alt.",
        .keys = "Type fxzc, then Fn with the same keys, then Ctrl+C.",
        .result = "Plain letters arrive as characters, Fn+F/X/Z/C as up, down, left and right.",
    },
    .file = "key_events",
});

} // namespace key_events
