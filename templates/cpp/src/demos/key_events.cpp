// Key events: every press, repeat and release as the app gets it, with its modifiers.
#include "../demo.hpp"

#include <algorithm>
#include <array>
#include <string_view>

namespace key_events {
namespace {
using qubix::Role;
using qubix::Space;

constexpr size_t kept = 6;

/// A key event in words, such as "down  ctrl+c", printed into the frame. The modifiers come in
/// the order of the event protocol.
std::string_view describe(qubix::Ui &ui, const qubix::Key &key) {
    std::string_view phase = !key.down ? "up  " : key.repeat ? "rep " : "down";
    std::string_view modifiers = ui.print("{}{}{}{}{}", key.ctrl ? "ctrl+" : "", key.alt ? "alt+" : "", key.shift ? "shift+" : "", key.sym ? "sym+" : "", key.function ? "fn+" : "");
    if (qubix::is_character(key)) return ui.print("{}  {}{}", phase, modifiers, static_cast<char>(key.character));
    return ui.print("{}  {}{}", phase, modifiers, qubix::key_name(key));
}

struct KeyEvents {
    /// The newest event first.
    std::array<qubix::Key, kept> events;
    size_t count = 0;

    Reply handle_key(const qubix::Key &key) {
        if (key.down && !key.repeat && qubix::is(key, QUBIX_KEY_ESC)) return Reply::leave;
        for (size_t index = std::min(count, kept - 1); index > 0; index--) events[index] = events[index - 1];
        events[0] = key;
        count = std::min(count + 1, kept);
        return Reply::stay;
    }

    void view(qubix::Ui &ui) const {
        ui.hint("esc", "back");
        auto lines = ui.column().padding(Space::small).gap(Space::medium);
        if (count == 0) lines.child(ui.text("Press any key. Try f x z c, then Fn with them, then Ctrl+C. Hold one down.").wrap().color(Role::name));
        for (size_t index = 0; index < count; index++) lines.child(ui.text(describe(ui, events[index])).color(index == 0 ? Role::highlight : Role::text));
        ui.add(lines);
    }
};

constexpr std::string_view api[] = {"KeyEvent", "KeyEvent.is", "NamedKey"};
constexpr std::string_view terms[] = {"handleKey", "modifiers", "repeat", "release", "ctrl", "Fn"};
} // namespace

extern constexpr Demo demo = Demo::of<KeyEvents>({
    .info = {
        .name = "Key events",
        .category = Category::input,
        .kind = Kind::helper,
        .api = api,
        .terms = terms,
        .use = "What an app gets for a key: the key, its phase and its modifiers.",
        .keys = "Type fxzc, then Fn with the same keys, then Ctrl+C. Hold a key down.",
        .result = "Fn+F/X/Z/C arrive as up, down, left and right. A held key repeats until it comes up.",
    },
    .file = "key_events",
});

} // namespace key_events
