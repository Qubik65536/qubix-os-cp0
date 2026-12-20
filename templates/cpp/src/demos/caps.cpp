// Caps: which add-on board is on the device, LoRa, CC1101 or none.
#include "../demo.hpp"
#include "../ui.hpp"

#include <string_view>

namespace caps {
namespace {
struct Cap {
    std::string_view name, unlocks;
};
/// In the order of the status: none, LoRa, CC1101.
constexpr Cap caps[] = {
    {"no cap", "Network, SSH and the other tools"},
    {"LoRa cap", "Messages, Radio and GPS"},
    {"CC1101 cap", "Sub-GHz listener and NFC"},
};

Reply handle_key(const qubix::Key &key) { return key.down && qubix::is(key, QUBIX_KEY_ESC) ? Reply::leave : Reply::stay; }

void render(qubix::Canvas &canvas, const qubix::Context &context) {
    const qubix::Theme &theme = *context.theme;
    for (int index = 0; index < 3; index++) {
        bool on = index == context.status.cap;
        int y = 28 + index * 34;
        canvas.text(ui::left, y, caps[index].name, on ? theme.highlight : theme.name);
        canvas.text(ui::left, y + 14, caps[index].unlocks, theme.text, qubix::Font::small);
    }
    ui::paragraph(canvas, 132, "Switch the cap in the emulator panel.", theme.text);
    canvas.title_bar("caps");
    static constexpr qubix::Hint hints[] = {{"esc", "back"}};
    canvas.hint_bar(hints);
}

constexpr std::string_view terms[] = {"cap", "lora", "cc1101", "hardware"};
} // namespace

extern constexpr Demo demo{
    .info = {
        .name = "Caps",
        .category = Category::runtime,
        .terms = terms,
        .use = "Some apps need a cap. Show what works with the one attached.",
        .keys = "Switch caps in the emulator panel.",
        .result = "The highlighted line follows the cap event on the next frame.",
    },
    .file = "caps",
    .handle_key = handle_key,
    .render = render,
};

} // namespace caps
