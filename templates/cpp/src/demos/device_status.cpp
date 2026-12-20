// Device status: everything the host reports, in one readout.
#include "../demo.hpp"
#include "../ui.hpp"

#include <string_view>

namespace device_status {
namespace {
Reply handle_key(const qubix::Key &key) { return key.down && qubix::is(key, QUBIX_KEY_ESC) ? Reply::leave : Reply::stay; }

void render(qubix::Canvas &canvas, const qubix::Context &context) {
    const qubix::Theme &theme = *context.theme;
    const qubix::Status &status = context.status;
    ui::readout(canvas, theme, 0, "Clock", ui::format("%02u:%02u", status.hour, status.minute));
    ui::readout(canvas, theme, 1, "Date", qubix::print({status.year, status.month, status.day}));
    ui::readout(canvas, theme, 2, "Battery", ui::format("%u%%%s", status.battery, status.charging ? " +" : ""));
    ui::readout(canvas, theme, 3, "Wi-Fi", ui::format("%u of 4", status.wifi));
    ui::readout(canvas, theme, 4, "Up", ui::format("%u h %u min", status.uptime / 60, status.uptime % 60));
    canvas.text(ui::left, 28, "the device status", theme.highlight);
    canvas.title_bar("device status");
    static constexpr qubix::Hint hints[] = {{"esc", "back"}};
    canvas.hint_bar(hints);
}

constexpr std::string_view terms[] = {"DeviceStatus", "context", "clock", "uptime", "wifi"};
} // namespace

extern constexpr Demo demo{
    .info = {
        .name = "Device status",
        .category = Category::runtime,
        .terms = terms,
        .use = "Every render gets the device status in its context. No polling needed.",
        .keys = "Change values in the emulator panel and watch the readout.",
        .result = "Each change arrives as an event and shows in the next frame.",
    },
    .file = "device_status",
    .handle_key = handle_key,
    .render = render,
};

} // namespace device_status
