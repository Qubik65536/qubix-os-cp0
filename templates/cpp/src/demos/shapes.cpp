// Shapes: filled and outlined rectangles, corners, and an anti-aliased polygon.
#include "../demo.hpp"

#include <algorithm>
#include <cmath>
#include <string_view>

namespace shapes {
namespace {
using qubix::Space;

constexpr float tau = 6.28318530717958647692f;

struct Triangle {
    float angle, size;
};

/// A filled and an outlined rectangle, corners, and a triangle turned by the angle around
/// the centre of the right half.
void draw_shapes(qubix::Canvas &canvas, qubix::Rect rect, const qubix::Theme &theme, Triangle triangle) {
    canvas.fill({rect.x + 8, rect.y + 8, 60, 40}, theme.main);
    canvas.stroke({rect.x + 8, rect.y + 58, 60, 40}, 2, theme.main);
    canvas.corners({rect.x + 80, rect.y + 8, 60, 90}, 6, theme.highlight);
    auto centre_x = static_cast<float>(rect.x + 226);
    auto centre_y = static_cast<float>(rect.y + 54);
    float corners[6];
    for (int index = 0; index < 3; index++) {
        float turn = triangle.angle + static_cast<float>(index) * tau / 3;
        corners[index * 2] = centre_x + triangle.size * std::cos(turn);
        corners[index * 2 + 1] = centre_y + triangle.size * std::sin(turn);
    }
    canvas.polygon(corners, theme.highlight);
}

struct Shapes {
    Triangle triangle{0, 30};

    Reply handle_key(const qubix::Key &key) {
        if (!key.down) return Reply::stay;
        if (qubix::is(key, QUBIX_KEY_ESC)) return Reply::leave;
        if (auto to = qubix::nav(key)) switch (*to) {
            case qubix::Nav::left: triangle.angle -= 0.2f; break;
            case qubix::Nav::right: triangle.angle += 0.2f; break;
            case qubix::Nav::up: triangle.size = std::min(triangle.size + 4, 50.0f); break;
            case qubix::Nav::down: triangle.size = std::max(triangle.size - 4, 10.0f); break;
            default: break;
            }
        return Reply::stay;
    }

    void view(qubix::Ui &ui) const {
        ui.hints({
            {"Z/C", "Turn"},
            {"F/X", "Size"},
            {"Esc", "Back"},
        });
        ui.add(ui.paint<draw_shapes>(triangle).grow(),
               ui.text("Fill  Stroke  Corners  Polygon").padding(Space::small));
    }
};

constexpr std::string_view api[] = {"Canvas.fill", "Canvas.stroke", "Canvas.strokeCorners", "Canvas.fillPolygon", "ui.paint"};
constexpr std::string_view terms[] = {"Rect"};
} // namespace

extern constexpr Demo demo = Demo::of<Shapes>({
    .info = {
        .name = "Shapes",
        .category = Category::drawing,
        .kind = Kind::helper,
        .api = api,
        .terms = terms,
        .use = "The canvas draws rectangles, outlines, corners and convex polygons.",
        .keys = "Z/C turns the triangle. F/X makes it bigger or smaller.",
        .result = "Polygon edges are anti-aliased at every turn. Rectangles stay sharp.",
    },
    .file = "shapes",
});

} // namespace shapes
