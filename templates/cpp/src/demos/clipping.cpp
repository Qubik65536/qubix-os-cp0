// Clipping: drawing past the edge of the screen is safe. The canvas cuts it off.
#include "../demo.hpp"

#include <algorithm>
#include <string_view>

namespace clipping {
namespace {
using qubix::Space;

constexpr int step = 10;
struct Size {
    int w, h;
};
constexpr Size shape{60, 40};

struct Position {
    int x, y;
};

/// The rectangle at its place on the screen, wherever that is: the canvas cuts it at the edge.
void draw_shape(qubix::Canvas &canvas, qubix::Rect, const qubix::Theme &theme, Position at) {
    qubix::Rect rect{at.x, at.y, shape.w, shape.h};
    canvas.fill(rect, theme.highlight);
    canvas.stroke(rect, 2, theme.main);
}

struct Clipping {
    int x = 130;
    int y = 60;

    Reply handle_key(const qubix::Key &key) {
        if (!key.down) return Reply::stay;
        if (qubix::is(key, QUBIX_KEY_ESC)) return Reply::leave;
        if (auto to = qubix::nav(key)) switch (*to) {
            case qubix::Nav::left: x -= step; break;
            case qubix::Nav::right: x += step; break;
            case qubix::Nav::up: y -= step; break;
            case qubix::Nav::down: y += step; break;
            default: break;
            }
        x = std::clamp(x, -80, qubix::width);
        y = std::clamp(y, -60, qubix::height);
        return Reply::stay;
    }

    void view(qubix::Ui &ui) const {
        ui.hints({
            {"FXZC", "Move"},
            {"Esc", "Back"},
        });
        ui.add(ui.paint<draw_shape>(Position{x, y}).grow(),
               ui.textf("x {}  y {}  {} by {}", x, y, shape.w, shape.h).padding_x(Space::small));
    }
};

constexpr std::string_view api[] = {"Canvas.fill", "Canvas.stroke", "ui.paint"};
constexpr std::string_view terms[] = {"clip", "bounds", "edge", "offscreen"};
} // namespace

extern constexpr Demo demo = Demo::of<Clipping>({
    .info = {
        .name = "Clipping",
        .category = Category::drawing,
        .kind = Kind::helper,
        .api = api,
        .terms = terms,
        .use = "Shapes can start or end outside the screen, as when scrolling.",
        .keys = "F/X/Z/C move the rectangle past each edge.",
        .result = "Only the part on screen shows. Negative coordinates are fine.",
    },
    .file = "clipping",
});

} // namespace clipping
