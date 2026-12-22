// Key events: every press, repeat and release as the app gets it, with its modifiers.
#include "../demo.hpp"

#include <algorithm>
#include <array>
#include <cctype>
#include <string_view>

namespace key_events {
namespace {
using qubix::Role;
using qubix::Space;

constexpr size_t kept = 6;

/// A key event in words, such as "Down  Ctrl+C", printed into the frame. The modifiers come in
/// the order of the event protocol.
std::string_view describe(qubix::Ui &ui, const qubix::Key &key) {
    std::string_view phase = !key.down ? "Up  " : key.repeat ? "Rep " : "Down";
    std::string_view modifiers = ui.print("{}{}{}{}{}", key.ctrl ? "Ctrl+" : "", key.alt ? "Alt+" : "", key.shift ? "Shift+" : "", key.sym ? "Sym+" : "", key.function ? "Fn+" : "");
    if (qubix::is_character(key)) return ui.print("{}  {}{}", phase, modifiers, static_cast<char>(key.character));
    std::string_view name = qubix::key_name(key);
    if (name.empty()) return ui.print("{}  {}", phase, modifiers);
    return ui.print("{}  {}{}{}", phase, modifiers, static_cast<char>(std::toupper(static_cast<unsigned char>(name[0]))), name.substr(1));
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
        ui.hint("Esc", "Back");
        auto lines = ui.column().padding(Space::small).gap(Space::medium);
        if (count == 0) lines.child(ui.text("Press any key. Try F X Z C, then Fn with them, then Ctrl+C. Hold one down.").wrap().color(Role::name));
        for (size_t index = 0; index < count; index++) lines.child(ui.text(describe(ui, events[index])).color(index == 0 ? Role::highlight : Role::text));
        ui.add(lines);
    }
};

constexpr std::string_view api[] = {"KeyEvent", "KeyEvent.is", "NamedKey"};
constexpr std::string_view terms[] = {"handleKey", "modifiers", "repeat", "release", "ctrl", "Fn"};
} // namespace

extern constexpr Demo demo = Demo::of<KeyEvents>({
    .info = {
        .name = "Key Events",
        .category = Category::input,
        .kind = Kind::helper,
        .api = api,
        .terms = terms,
        .use = "See what an app gets for a key: the key, its phase and its modifiers.",
        .keys = "Type fxzc, then Fn with the same keys, then Ctrl+C. Hold a key down.",
        .result = "Fn+F/X/Z/C arrive as Up, Down, Left and Right. A held key repeats until it comes up.",
    },
    .file = "key_events",
});

} // namespace key_events
