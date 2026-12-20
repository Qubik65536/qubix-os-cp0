// Hold key: telling a tap from a hold, as Esc and Tab do on the device.
#include "../demo.hpp"
#include "../ui.hpp"

#include <algorithm>
#include <cstdint>
#include <string_view>

namespace hold_key {
namespace {
constexpr uint32_t hold_ms = 600;

bool down = false;
uint32_t held_ms = 0;
std::string_view verdict = "hold or tap Enter";

Reply handle_key(const qubix::Key &key) {
    if (key.down && qubix::is(key, QUBIX_KEY_ESC)) return Reply::leave;
    if (!qubix::is(key, QUBIX_KEY_ENTER)) return Reply::stay;
    if (key.down && !down) {
        down = true;
        held_ms = 0;
        verdict = "down...";
    } else if (!key.down && down) {
        down = false;
        if (held_ms < hold_ms) verdict = "tap";
    }
    return Reply::stay;
}

/// While the key is down, count time until it becomes a hold.
int32_t tick_interval() { return down && held_ms < hold_ms ? 20 : -1; }

void tick(uint32_t elapsed_ms) {
    held_ms += elapsed_ms;
    // A hold acts while the key is still down, as Tab locks before it is released.
    if (held_ms >= hold_ms) verdict = "hold";
}

void render(qubix::Canvas &canvas, const qubix::Context &context) {
    const qubix::Theme &theme = *context.theme;
    qubix::Rect bar{ui::left, 50, 300, 12};
    canvas.stroke(bar, 1, theme.main);
    int filled = static_cast<int>(std::min(held_ms, hold_ms) * 298 / hold_ms);
    canvas.fill({bar.x + 1, bar.y + 1, filled, 10}, theme.highlight);
    canvas.text(ui::left, 30, verdict, theme.name);
    canvas.text(ui::left, 74, ui::format("%u ms of %u", std::min(held_ms, 9999u), hold_ms), theme.text);
    ui::paragraph(canvas, 98, "The hold happens at 600 ms, before you let go.", theme.text);
    canvas.title_bar("hold key");
    static constexpr qubix::Hint hints[] = {{"ent", "tap or hold"}, {"esc", "back"}};
    canvas.hint_bar(hints);
}

constexpr std::string_view terms[] = {"hold", "tap", "long press", "key up"};
} // namespace

extern constexpr Demo demo{
    .info = {
        .name = "Hold key",
        .category = Category::input,
        .terms = terms,
        .use = "One key, two actions: tap for one, hold for the other.",
        .keys = "Tap Enter, then hold it for a second.",
        .result = "A tap shows on release. A hold shows at 600 ms while the key is still down.",
    },
    .file = "hold_key",
    .handle_key = handle_key,
    .render = render,
    .tick_interval = tick_interval,
    .tick = tick,
};

} // namespace hold_key
