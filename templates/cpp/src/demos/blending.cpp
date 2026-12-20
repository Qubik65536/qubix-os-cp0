// Blending: a colour laid over another at a chosen opacity.
#include "../demo.hpp"
#include "../ui.hpp"

#include <algorithm>
#include <cstdint>
#include <string_view>

namespace blending {
namespace {
uint8_t alpha = 128;

Reply handle_key(const qubix::Key &key) {
    if (!key.down) return Reply::stay;
    if (qubix::is(key, QUBIX_KEY_ESC)) return Reply::leave;
    if (auto to = ui::direction(key)) switch (*to) {
        case ui::Direction::left:
        case ui::Direction::down: alpha = static_cast<uint8_t>(std::max(alpha - 32, 0)); break;
        case ui::Direction::right:
        case ui::Direction::up: alpha = static_cast<uint8_t>(std::min(alpha + 32, 255)); break;
        }
    return Reply::stay;
}

/// Blends a rectangle, in logical coordinates, pixel by pixel.
void blend_rect(qubix::Canvas &canvas, qubix::Rect rect, qubix::Color color, uint8_t opacity) {
    int scale = static_cast<int>(canvas.scale());
    for (int y = rect.y * scale; y < (rect.y + rect.h) * scale; y++)
        for (int x = rect.x * scale; x < (rect.x + rect.w) * scale; x++) canvas.blend_pixel(x, y, color, opacity);
}

void render(qubix::Canvas &canvas, const qubix::Context &context) {
    const qubix::Theme &theme = *context.theme;
    canvas.fill({40, 34, 120, 80}, theme.main);
    blend_rect(canvas, {110, 54, 120, 80}, theme.highlight, alpha);
    canvas.text(244, 60, ui::format("%u/255", alpha), theme.name);
    canvas.title_bar("blending");
    static constexpr qubix::Hint hints[] = {{"z/c", "opacity"}, {"esc", "back"}};
    canvas.hint_bar(hints);
}

constexpr std::string_view terms[] = {"blendPixel", "alpha", "opacity", "transparency"};
} // namespace

extern constexpr Demo demo{
    .info = {
        .name = "Blending",
        .category = Category::drawing,
        .terms = terms,
        .use = "Mix a colour over what is already drawn, for shadows and highlights.",
        .keys = "Z/C lowers or raises the opacity in steps of 32.",
        .result = "At 0 the orange square vanishes; at 255 it covers the blue one.",
    },
    .file = "blending",
    .handle_key = handle_key,
    .render = render,
};

} // namespace blending
