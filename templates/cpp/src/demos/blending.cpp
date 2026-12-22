// Blending: a colour laid over another at a chosen opacity.
#include "../demo.hpp"

#include <algorithm>
#include <cstdint>
#include <string_view>

namespace blending {
namespace {
using qubix::Role;
using qubix::Space;

/// Blends a rectangle, in logical coordinates, pixel by pixel.
void blend_rect(qubix::Canvas &canvas, qubix::Rect rect, qubix::Color color, uint8_t opacity) {
    int scale = static_cast<int>(canvas.scale());
    for (int y = rect.y * scale; y < (rect.y + rect.h) * scale; y++)
        for (int x = rect.x * scale; x < (rect.x + rect.w) * scale; x++) canvas.blend_pixel(x, y, color, opacity);
}

/// Two squares, the second blended over the first at the opacity.
void draw_squares(qubix::Canvas &canvas, qubix::Rect rect, const qubix::Theme &theme, uint8_t alpha) {
    canvas.fill({rect.x + 36, rect.y + 12, 120, 80}, theme.main);
    blend_rect(canvas, {rect.x + 106, rect.y + 32, 120, 80}, theme.highlight, alpha);
}

struct Blending {
    uint8_t alpha = 128;

    Reply handle_key(const qubix::Key &key) {
        if (!key.down) return Reply::stay;
        if (qubix::is(key, QUBIX_KEY_ESC)) return Reply::leave;
        if (auto to = qubix::nav(key)) switch (*to) {
            case qubix::Nav::left:
            case qubix::Nav::down: alpha = static_cast<uint8_t>(std::max(alpha - 32, 0)); break;
            case qubix::Nav::right:
            case qubix::Nav::up: alpha = static_cast<uint8_t>(std::min(alpha + 32, 255)); break;
            default: break;
            }
        return Reply::stay;
    }

    void view(qubix::Ui &ui) const {
        ui.hints({
            {"Z/C", "Opacity"},
            {"Esc", "Back"},
        });
        ui.add(ui.row().grow().children(
            ui.paint<draw_squares>(alpha).grow(),
            ui.textf("{}/255", alpha).color(Role::name).padding(Space::large)));
    }
};

constexpr std::string_view api[] = {"Canvas.blendPixel", "ui.paint"};
constexpr std::string_view terms[] = {"alpha", "opacity", "transparency"};
} // namespace

extern constexpr Demo demo = Demo::of<Blending>({
    .info = {
        .name = "Blending",
        .category = Category::drawing,
        .kind = Kind::helper,
        .api = api,
        .terms = terms,
        .use = "Mix a colour over what is already drawn, for shadows and highlights.",
        .keys = "Z/C lowers or raises the opacity in steps of 32.",
        .result = "At 0 the orange square vanishes; at 255 it covers the blue one.",
    },
    .file = "blending",
});

} // namespace blending
