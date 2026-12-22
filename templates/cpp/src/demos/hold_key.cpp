// Hold key: telling a tap from a hold, as Esc and Tab do on the device.
#include "../demo.hpp"

#include <algorithm>
#include <cstdint>
#include <optional>
#include <string_view>

namespace hold_key {
namespace {
using qubix::Role;
using qubix::Space;

constexpr uint32_t hold_ms = 600;

struct HoldKey {
    bool down = false;
    uint32_t held_ms = 0;
    std::string_view verdict = "Hold or tap Enter.";

    Reply handle_key(const qubix::Key &key) {
        if (key.down && qubix::is(key, QUBIX_KEY_ESC)) return Reply::leave;
        if (!qubix::is(key, QUBIX_KEY_ENTER)) return Reply::stay;
        if (key.down && !down) {
            down = true;
            held_ms = 0;
            verdict = "Down...";
        } else if (!key.down && down) {
            down = false;
            if (held_ms < hold_ms) verdict = "Tap";
        }
        return Reply::stay;
    }

    /// While the key is down, count time until it becomes a hold.
    std::optional<uint32_t> tick_interval() const {
        if (!down || held_ms >= hold_ms) return std::nullopt;
        return 20;
    }

    void tick(uint32_t elapsed_ms) {
        held_ms += elapsed_ms;
        // A hold acts while the key is still down, as Tab locks before it is released.
        if (held_ms >= hold_ms) verdict = "Hold";
    }

    void view(qubix::Ui &ui) const {
        ui.hints({
            {"Ent", "Tap or Hold"},
            {"Esc", "Back"},
        });
        uint32_t held = std::min(held_ms, hold_ms);
        ui.add(ui.column().padding(Space::small).gap(Space::large).children(
            ui.text(verdict).color(Role::name),
            ui.progress(static_cast<uint8_t>(held * 100 / hold_ms), {.caption = ui.print("{} ms of {}", std::min(held_ms, 9999u), hold_ms)}),
            ui.text("The hold happens at 600 ms, before you let go.").wrap()));
    }
};

constexpr std::string_view api[] = {"KeyEvent.phase", "tickInterval", "ui.progress"};
constexpr std::string_view terms[] = {"hold", "tap", "long press", "key up"};
} // namespace

extern constexpr Demo demo = Demo::of<HoldKey>({
    .info = {
        .name = "Hold Key",
        .category = Category::input,
        .kind = Kind::recipe,
        .api = api,
        .terms = terms,
        .use = "One key, two actions: tap for one, hold for the other.",
        .keys = "Tap Enter, then hold it for a second.",
        .result = "A tap shows on release. A hold shows at 600 ms while the key is still down.",
    },
    .file = "hold_key",
});

} // namespace hold_key
