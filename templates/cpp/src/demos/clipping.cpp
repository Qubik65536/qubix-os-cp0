// Clipping: drawing past the edge of the screen is safe. The canvas cuts it off.
#include "../demo.hpp"
#include "../ui.hpp"

#include <algorithm>
#include <string_view>

namespace clipping {
namespace {
int x = 130, y = 60;

Reply handle_key(const qubix::Key &key) {
    if (!key.down) return Reply::stay;
    if (qubix::is(key, QUBIX_KEY_ESC)) return Reply::leave;
    if (auto to = ui::direction(key)) switch (*to) {
        case ui::Direction::left: x -= 10; break;
        case ui::Direction::right: x += 10; break;
        case ui::Direction::up: y -= 10; break;
        case ui::Direction::down: y += 10; break;
        }
    x = std::clamp(x, -80, qubix::width);
    y = std::clamp(y, -60, qubix::height);
    return Reply::stay;
}

void render(qubix::Canvas &canvas, const qubix::Context &context) {
    const qubix::Theme &theme = *context.theme;
    canvas.fill({x, y, 60, 40}, theme.highlight);
    canvas.stroke({x, y, 60, 40}, 2, theme.main);
    canvas.text(ui::left, 136, ui::format("x %d  y %d  60 by 40", x, y), theme.text);
    canvas.title_bar("clipping");
    static constexpr qubix::Hint hints[] = {{"fxzc", "move"}, {"esc", "back"}};
    canvas.hint_bar(hints);
}

constexpr std::string_view terms[] = {"clip", "bounds", "edge", "offscreen"};
} // namespace

extern constexpr Demo demo{
    .info = {
        .name = "Clipping",
        .category = Category::drawing,
        .terms = terms,
        .use = "Shapes can start or end outside the screen, as when scrolling.",
        .keys = "F/X/Z/C move the rectangle past each edge.",
        .result = "Only the part on screen shows. Negative coordinates are fine.",
    },
    .file = "clipping",
    .handle_key = handle_key,
    .render = render,
};

} // namespace clipping
