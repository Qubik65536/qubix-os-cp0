// Title bar: the title on the left; signal, clock and battery on the right.
#include "../demo.hpp"
#include "../ui.hpp"

#include <cstdio>
#include <string_view>

namespace title_bar {
namespace {
// A simulated device, so that the demo works without hardware.
int wifi = 3;
bool charging = false, full = false, late = false;

Reply handle_key(const qubix::Key &key) {
    if (!key.down) return Reply::stay;
    if (qubix::is(key, QUBIX_KEY_ESC)) return Reply::leave;
    if (qubix::is(key, QUBIX_KEY_ENTER)) late = !late;
    if (auto to = ui::direction(key)) switch (*to) {
        case ui::Direction::left: wifi = wifi > 0 ? wifi - 1 : 0; break;
        case ui::Direction::right: wifi = wifi < 4 ? wifi + 1 : 4; break;
        case ui::Direction::up: full = !full; break;
        case ui::Direction::down: charging = !charging; break;
        }
    return Reply::stay;
}

void render(qubix::Canvas &canvas, const qubix::Context &context) {
    const qubix::Theme &theme = *context.theme;
    qubix::Status status = context.status;
    status.wifi = static_cast<uint8_t>(wifi);
    status.charging = charging;
    status.battery = full ? 100 : 82;
    status.hour = late ? 23 : 14;
    status.minute = late ? 59 : 7;
    canvas.title_bar("qubix@cp0:~$", status);
    canvas.text(ui::left, 26, "^ live demo: title bar", theme.highlight);
    char bars[16];
    std::snprintf(bars, sizeof bars, "%d of 4 bars", wifi);
    ui::readout(canvas, theme, 0, "Wi-Fi  z/c", bars);
    ui::readout(canvas, theme, 1, "Battery  f", full ? "100%" : "82%");
    ui::readout(canvas, theme, 2, "Charging  x", charging ? "on" : "off");
    ui::readout(canvas, theme, 3, "Clock  ent", late ? "23:59" : "14:07");
    static constexpr qubix::Hint hints[] = {{"z/c", "wifi"}, {"x", "charge"}, {"f", "full"}, {"ent", "clock"}};
    canvas.hint_bar(hints);
}

constexpr std::string_view terms[] = {"drawTitleBar", "status", "battery", "clock"};
} // namespace

extern constexpr Demo demo{
    .info = {
        .name = "Title bar",
        .category = Category::widgets,
        .terms = terms,
        .use = "The title names the screen. The right side shows the device.",
        .keys = "Z/C: Wi-Fi bars. F: full battery. X: charging. Enter: a later clock.",
        .result = "The clock stays put whatever the battery shows. No bars: Wi-Fi off.",
    },
    .file = "title_bar",
    .handle_key = handle_key,
    .render = render,
};

} // namespace title_bar
