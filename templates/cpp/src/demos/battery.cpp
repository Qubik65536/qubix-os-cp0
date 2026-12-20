// Battery: the charge and charging state, as the host reports them.
#include "../demo.hpp"
#include "../ui.hpp"

#include <string_view>

namespace battery {
namespace {
Reply handle_key(const qubix::Key &key) { return key.down && qubix::is(key, QUBIX_KEY_ESC) ? Reply::leave : Reply::stay; }

void render(qubix::Canvas &canvas, const qubix::Context &context) {
    const qubix::Theme &theme = *context.theme;
    const qubix::Status &status = context.status;
    canvas.stroke({20, 40, 120, 50}, 2, theme.main);
    canvas.fill({140, 55, 6, 20}, theme.main);
    int level = status.battery * 112 / 100;
    canvas.fill({24, 44, level, 42}, status.battery <= 20 ? theme.highlight : theme.main);
    canvas.text(166, 50, ui::format("%u%%", status.battery), theme.name, qubix::Font::clock);
    canvas.text(20, 104, status.charging ? "charging" : "on battery", theme.text);
    ui::paragraph(canvas, 122, "Change both in the emulator panel.", theme.text);
    canvas.title_bar("battery");
    static constexpr qubix::Hint hints[] = {{"esc", "back"}};
    canvas.hint_bar(hints);
}

constexpr std::string_view terms[] = {"battery", "charging", "DeviceStatus", "status"};
} // namespace

extern constexpr Demo demo{
    .info = {
        .name = "Battery",
        .category = Category::runtime,
        .terms = terms,
        .use = "Show the real charge. The host sends battery and charging events.",
        .keys = "Change the battery and charging in the emulator panel.",
        .result = "The next frame shows the new level. At 20% or less the bar turns orange.",
    },
    .file = "battery",
    .handle_key = handle_key,
    .render = render,
};

} // namespace battery
