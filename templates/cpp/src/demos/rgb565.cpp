// RGB565: the display has 32 steps of red and blue and 64 of green.
#include "../demo.hpp"
#include "../ui.hpp"

#include <algorithm>
#include <cstdint>
#include <string_view>

namespace rgb565 {
namespace {
uint8_t channels[3] = {0x56, 0x72, 0x8B};
int channel = 0;

Reply handle_key(const qubix::Key &key) {
    if (!key.down) return Reply::stay;
    if (qubix::is(key, QUBIX_KEY_ESC)) return Reply::leave;
    if (auto to = ui::direction(key)) switch (*to) {
        case ui::Direction::up: channel = (channel + 2) % 3; break;
        case ui::Direction::down: channel = (channel + 1) % 3; break;
        case ui::Direction::left: channels[channel] = static_cast<uint8_t>(std::max(channels[channel] - 4, 0)); break;
        case ui::Direction::right: channels[channel] = static_cast<uint8_t>(std::min(channels[channel] + 4, 255)); break;
        }
    return Reply::stay;
}

/// Cuts a channel to some bits, then widens it again by repeating its top bits.
uint8_t cut(uint8_t value, int bits) { return static_cast<uint8_t>((value >> (8 - bits)) << (8 - bits) | value >> bits); }

/// What the display shows: each channel cut to 5, 6 and 5 bits, then widened again.
qubix::Color shown(qubix::Color color) { return {cut(color.r, 5), cut(color.g, 6), cut(color.b, 5)}; }

void render(qubix::Canvas &canvas, const qubix::Context &context) {
    const qubix::Theme &theme = *context.theme;
    // The colour being shown is the subject of this demo, so it is not a theme role.
    qubix::Color color{channels[0], channels[1], channels[2]};
    canvas.fill({200, 30, 50, 50}, color);
    canvas.fill({255, 30, 50, 50}, shown(color));
    canvas.text(200, 86, "24-bit   display", theme.text, qubix::Font::small);
    static constexpr const char *names[] = {"red", "green", "blue"};
    for (int index = 0; index < 3; index++)
        canvas.text(ui::left, 34 + index * 18, ui::format("%-6s %3u", names[index], channels[index]), index == channel ? theme.highlight : theme.name);
    unsigned value = (channels[0] >> 3) << 11 | (channels[1] >> 2) << 5 | channels[2] >> 3;
    canvas.text(ui::left, 100, ui::format("#%02X%02X%02X -> 0x%04X", channels[0], channels[1], channels[2], value), theme.name);
    ui::paragraph(canvas, 120, "Dark shades between steps turn green.", theme.text);
    canvas.title_bar("rgb565");
    static constexpr qubix::Hint hints[] = {{"f/x", "channel"}, {"z/c", "value"}, {"esc", "back"}};
    canvas.hint_bar(hints);
}

constexpr std::string_view terms[] = {"encodeRgb565", "framebuffer", "colour depth", "pixel format"};
} // namespace

extern constexpr Demo demo{
    .info = {
        .name = "RGB565",
        .category = Category::drawing,
        .terms = terms,
        .use = "The framebuffer stores each pixel in 16 bits. Pick colours it can show.",
        .keys = "F/X picks red, green or blue. Z/C changes it by 4.",
        .result = "Small changes often show no difference: they fall within one step.",
    },
    .file = "rgb565",
    .handle_key = handle_key,
    .render = render,
};

} // namespace rgb565
