// Shapes: filled and outlined rectangles, corners, and an anti-aliased polygon.
#include "../demo.hpp"
#include "../ui.hpp"

#include <cmath>
#include <string_view>

namespace shapes {
namespace {
constexpr float tau = 6.28318530717958647692f;

float angle = 0, size = 30;

Reply handle_key(const qubix::Key &key) {
    if (!key.down) return Reply::stay;
    if (qubix::is(key, QUBIX_KEY_ESC)) return Reply::leave;
    if (auto to = ui::direction(key)) switch (*to) {
        case ui::Direction::left: angle -= 0.2f; break;
        case ui::Direction::right: angle += 0.2f; break;
        case ui::Direction::up: size = std::fmin(size + 4, 50.0f); break;
        case ui::Direction::down: size = std::fmax(size - 4, 10.0f); break;
        }
    return Reply::stay;
}

void render(qubix::Canvas &canvas, const qubix::Context &context) {
    const qubix::Theme &theme = *context.theme;
    canvas.fill({12, 30, 60, 40}, theme.main);
    canvas.stroke({12, 80, 60, 40}, 2, theme.main);
    canvas.corners({84, 30, 60, 90}, 6, theme.highlight);
    // A triangle turned by the angle, around the centre of the right half.
    float corners[6];
    for (int index = 0; index < 3; index++) {
        float turn = angle + static_cast<float>(index) * tau / 3;
        corners[index * 2] = 230 + size * std::cos(turn);
        corners[index * 2 + 1] = 76 + size * std::sin(turn);
    }
    canvas.polygon(corners, theme.highlight);
    canvas.text(12, 132, "fill  stroke  corners  polygon", theme.text);
    canvas.title_bar("shapes");
    static constexpr qubix::Hint hints[] = {{"z/c", "turn"}, {"f/x", "size"}, {"esc", "back"}};
    canvas.hint_bar(hints);
}

constexpr std::string_view terms[] = {"fill", "stroke", "strokeCorners", "fillPolygon", "Rect"};
} // namespace

extern constexpr Demo demo{
    .info = {
        .name = "Shapes",
        .category = Category::drawing,
        .terms = terms,
        .use = "The canvas draws rectangles, outlines, corners and convex polygons.",
        .keys = "Z/C turns the triangle. F/X makes it bigger or smaller.",
        .result = "Polygon edges are anti-aliased at every turn. Rectangles stay sharp.",
    },
    .file = "shapes",
    .handle_key = handle_key,
    .render = render,
};

} // namespace shapes
