// RGB565: the display has 32 steps of red and blue and 64 of green.
#include "../demo.hpp"

#include <algorithm>
#include <array>
#include <cstdint>
#include <string_view>

namespace rgb565 {
namespace {
using qubix::Role;
using qubix::Space;

constexpr std::string_view names[] = {"red", "green", "blue"};
constexpr int step = 4;
/// A swatch, large enough to compare two close colours.
constexpr int32_t swatch_side = 50;

/// What the display shows: each channel cut to 5, 6 and 5 bits, then widened again.
qubix::Color shown(qubix::Color color) {
    return {
        .r = static_cast<uint8_t>((color.r >> 3) << 3 | color.r >> 5),
        .g = static_cast<uint8_t>((color.g >> 2) << 2 | color.g >> 6),
        .b = static_cast<uint8_t>((color.b >> 3) << 3 | color.b >> 5),
    };
}

/// A colour picked by the user, which need not be one of the theme's.
void draw_swatch(qubix::Canvas &canvas, qubix::Rect rect, const qubix::Theme &, qubix::Color color) { canvas.fill(rect, color); }

struct Rgb565 {
    std::array<uint8_t, 3> channels = {0x56, 0x72, 0x8B};
    size_t channel = 0;

    Reply handle_key(const qubix::Key &key) {
        if (!key.down) return Reply::stay;
        if (qubix::is(key, QUBIX_KEY_ESC)) return Reply::leave;
        uint8_t &amount = channels[channel];
        if (auto to = qubix::nav(key)) switch (*to) {
            case qubix::Nav::up: channel = (channel + 2) % 3; break;
            case qubix::Nav::down: channel = (channel + 1) % 3; break;
            case qubix::Nav::left: amount = static_cast<uint8_t>(std::max(amount - step, 0)); break;
            case qubix::Nav::right: amount = static_cast<uint8_t>(std::min(amount + step, 255)); break;
            default: break;
            }
        return Reply::stay;
    }

    void view(qubix::Ui &ui) const {
        ui.hints({
            {"f/x", "channel"},
            {"z/c", "value"},
            {"esc", "back"},
        });
        auto [red, green, blue] = channels;
        qubix::Color color{.r = red, .g = green, .b = blue};
        auto value = static_cast<uint16_t>((red >> 3) << 11 | (green >> 2) << 5 | blue >> 3);
        auto lines = ui.column().gap(Space::small);
        for (size_t index = 0; index < channels.size(); index++)
            lines.child(ui.textf("{:<6} {:>3}", names[index], channels[index]).color(index == channel ? Role::highlight : Role::name));
        ui.add(ui.column().grow().padding(Space::small).gap(Space::large).children(
            ui.row().children(
                ui.column().grow().gap(Space::large).children(
                    lines,
                    ui.textf("#{:02X}{:02X}{:02X} -> 0x{:04X}", red, green, blue, value).color(Role::name)),
                ui.column().gap(Space::small).children(
                    ui.row().gap(Space::small).children(
                        ui.paint<draw_swatch>(color).size(swatch_side, swatch_side),
                        ui.paint<draw_swatch>(shown(color)).size(swatch_side, swatch_side)),
                    ui.text("24-bit   display").font(qubix::Font::small))),
            ui.text("Dark shades between steps turn green.").wrap()));
    }
};

constexpr std::string_view api[] = {"Color", "Canvas.fill", "ui.paint"};
constexpr std::string_view terms[] = {"encodeRgb565", "framebuffer", "colour depth", "pixel format"};
} // namespace

extern constexpr Demo demo = Demo::of<Rgb565>({
    .info = {
        .name = "RGB565",
        .category = Category::drawing,
        .kind = Kind::helper,
        .api = api,
        .terms = terms,
        .use = "The framebuffer stores each pixel in 16 bits. Pick colours it can show.",
        .keys = "F/X picks red, green or blue. Z/C changes it by 4.",
        .result = "Small changes often show no difference: they fall within one step.",
    },
    .file = "rgb565",
});

} // namespace rgb565
