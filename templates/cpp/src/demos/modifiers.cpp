// Modifiers: which of Ctrl and Alt came with the last key. Shift arrives as capitals.
#include "../demo.hpp"

#include <optional>
#include <string_view>

namespace modifiers {
namespace {
using qubix::Role;
using qubix::Space;

/// A lamp: filled while on, framed while off, as the parts of a segmented control.
qubix::Element lamp(qubix::Ui &ui, std::string_view label, bool on) {
    auto part = ui.row().grow().height(qubix::row_height).center().child(ui.text(label));
    return on ? part.background(Role::main).color(Role::text_on_main) : part.border(Role::main);
}

struct Modifiers {
    std::optional<qubix::Key> last;

    Reply handle_key(const qubix::Key &key) {
        if (!key.down) return Reply::stay;
        if (qubix::is(key, QUBIX_KEY_ESC)) return Reply::leave;
        last = key;
        return Reply::stay;
    }

    void view(qubix::Ui &ui) const {
        ui.hint("esc", "back");
        std::string_view key = "press a key";
        bool ctrl = false, alt = false, capital = false;
        if (last) {
            key = qubix::is_character(*last) ? ui.print("key: {}", static_cast<char>(last->character)) : ui.print("key: {}", qubix::key_name(*last));
            ctrl = last->ctrl;
            alt = last->alt;
            capital = qubix::is_character(*last) && last->character >= 'A' && last->character <= 'Z';
        }
        ui.add(ui.column().padding(Space::small).gap(Space::large).children(
            ui.row().gap(qubix::px(qubix::screen_gap)).children(lamp(ui, "ctrl", ctrl), lamp(ui, "alt", alt), lamp(ui, "capital", capital)),
            ui.text(key).color(Role::name),
            ui.text("Try Ctrl+C, Alt+X and Shift+A.").wrap()));
    }
};

constexpr std::string_view terms[] = {"ctrl", "alt", "shift", "KeyEvent"};
} // namespace

extern constexpr Demo demo = Demo::of<Modifiers>({
    .info = {
        .name = "Modifiers",
        .category = Category::input,
        .terms = terms,
        .use = "Shortcuts such as Ctrl+S check the modifier flags of a key event.",
        .keys = "Press Ctrl+C, then Alt+X, then Shift+A.",
        .result = "Ctrl and Alt light up. Shift has no flag: the character is a capital.",
    },
    .file = "modifiers",
});

} // namespace modifiers
