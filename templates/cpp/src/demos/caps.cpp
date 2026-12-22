// Caps: which add-on board is on the device, LoRa, CC1101 or none.
#include "../demo.hpp"

#include <string_view>

namespace caps {
namespace {
using qubix::Role;
using qubix::Space;

struct Cap {
    std::string_view name;
    std::string_view unlocks;
};
/// In the order of the status's cap: none, LoRa, CC1101.
constexpr Cap caps[] = {
    {"No Cap", "Network, SSH and the Other Tools"},
    {"LoRa Cap", "Messages, Radio and GPS"},
    {"CC1101 Cap", "Sub-GHz Listener and NFC"},
};

struct Caps {
    Reply handle_key(const qubix::Key &key) {
        if (key.down && qubix::is(key, QUBIX_KEY_ESC)) return Reply::leave;
        return Reply::stay;
    }

    void view(qubix::Ui &ui) const {
        ui.hint("Esc", "Back");
        auto list = ui.column().gap(Space::medium);
        for (size_t index = 0; index < std::size(caps); index++) {
            bool on = index == ui.status.cap;
            list.child(ui.column().children(
                ui.text(caps[index].name).color(on ? Role::highlight : Role::name),
                ui.text(caps[index].unlocks).font(qubix::Font::small)));
        }
        ui.add(ui.column().grow().padding(Space::small).children(
            list,
            ui.spacer(),
            ui.text("Switch the cap in the emulator panel.").wrap()));
    }
};

constexpr std::string_view api[] = {"Context.status"};
constexpr std::string_view terms[] = {"cap", "lora", "cc1101", "hardware"};
} // namespace

extern constexpr Demo demo = Demo::of<Caps>({
    .info = {
        .name = "Caps",
        .category = Category::runtime,
        .kind = Kind::helper,
        .api = api,
        .terms = terms,
        .use = "Some apps need a cap. Show what works with the one attached.",
        .keys = "Switch caps in the emulator panel.",
        .result = "The highlighted line follows the cap event on the next frame.",
    },
    .file = "caps",
});

} // namespace caps
