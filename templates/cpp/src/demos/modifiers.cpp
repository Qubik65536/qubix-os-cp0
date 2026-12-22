// Modifiers: which of Ctrl, Alt, Shift, Sym and Fn came with the last key, and whether it
// repeats because it is held.
#include "../demo.hpp"

#include <cctype>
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

    /// Presses and repeats show; a release would turn the lamps off before you could read them.
    Reply handle_key(const qubix::Key &key) {
        if (!key.down) return Reply::stay;
        if (qubix::is(key, QUBIX_KEY_ESC) && !key.repeat) return Reply::leave;
        last = key;
        return Reply::stay;
    }

    void view(qubix::Ui &ui) const {
        ui.hint("Esc", "Back");
        // Before the first key every lamp is off.
        qubix::Key shown = last.value_or(qubix::Key{});
        std::string_view held = shown.repeat ? "  Held" : "";
        std::string_view key = "Press a key.";
        std::string_view name = qubix::key_name(shown);
        if (last && qubix::is_character(shown)) key = ui.print("Key: {}{}", static_cast<char>(shown.character), held);
        else if (!name.empty()) key = ui.print("Key: {}{}{}", static_cast<char>(std::toupper(static_cast<unsigned char>(name[0]))), name.substr(1), held);
        ui.add(ui.column().padding(Space::small).gap(Space::large).children(
            ui.row().gap(qubix::px(qubix::screen_gap)).children(lamp(ui, "Ctrl", shown.ctrl), lamp(ui, "Alt", shown.alt), lamp(ui, "Shift", shown.shift), lamp(ui, "Sym", shown.sym), lamp(ui, "Fn", shown.function)),
            ui.text(key).color(Role::name),
            ui.text("Try Ctrl+C, Alt+X, Shift+A, Sym+1 and Fn+Space. Hold one down.").wrap()));
    }
};

constexpr std::string_view api[] = {"KeyEvent"};
constexpr std::string_view terms[] = {"ctrl", "alt", "shift", "sym", "fn"};
} // namespace

extern constexpr Demo demo = Demo::of<Modifiers>({
    .info = {
        .name = "Modifiers",
        .category = Category::input,
        .kind = Kind::helper,
        .api = api,
        .terms = terms,
        .use = "Shortcuts such as Ctrl+S check the modifier flags of a key event.",
        .keys = "Press Ctrl+C, Alt+X, Shift+A, Sym+1 and Fn+Space, then hold a key.",
        .result = "Each modifier lights with its key. Shift+A is a capital A, Sym+1 is !. A held key says Held.",
    },
    .file = "modifiers",
});

} // namespace modifiers
