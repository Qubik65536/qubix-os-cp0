// Hit test: which rectangle a point is in, with Rect.contains.
#include "../demo.hpp"
#include "../ui.hpp"

#include <algorithm>
#include <string_view>

namespace hit_test {
namespace {
struct Target {
    std::string_view name;
    qubix::Rect rect;
};
constexpr Target targets[] = {{"save", {20, 40, 80, 30}}, {"cancel", {120, 40, 80, 30}}, {"list", {20, 84, 180, 40}}};

int x = 60, y = 55;

Reply handle_key(const qubix::Key &key) {
    if (!key.down) return Reply::stay;
    if (qubix::is(key, QUBIX_KEY_ESC)) return Reply::leave;
    if (auto to = ui::direction(key)) switch (*to) {
        case ui::Direction::left: x -= 6; break;
        case ui::Direction::right: x += 6; break;
        case ui::Direction::up: y -= 6; break;
        case ui::Direction::down: y += 6; break;
        }
    x = std::clamp(x, 0, qubix::width - 1);
    y = std::clamp(y, 20, 150);
    return Reply::stay;
}

void render(qubix::Canvas &canvas, const qubix::Context &context) {
    const qubix::Theme &theme = *context.theme;
    std::string_view hit = "nothing";
    for (const Target &target : targets) {
        bool inside = qubix::contains(target.rect, x, y);
        if (inside) hit = target.name;
        canvas.fill(target.rect, inside ? theme.selected_tile : theme.tile);
        canvas.stroke(target.rect, 1, theme.main);
        canvas.text(target.rect.x + 6, target.rect.y + 6, target.name, theme.name);
    }
    canvas.fill({x - 5, y, 11, 1}, theme.highlight);
    canvas.fill({x, y - 5, 1, 11}, theme.highlight);
    canvas.text(216, 50, ui::format("%d,%d", x, y), theme.text);
    canvas.text(216, 70, hit, theme.highlight);
    canvas.title_bar("hit test");
    static constexpr qubix::Hint hints[] = {{"fxzc", "move"}, {"esc", "back"}};
    canvas.hint_bar(hints);
}

constexpr std::string_view terms[] = {"contains", "Rect", "pointer", "mouse"};
} // namespace

extern constexpr Demo demo{
    .info = {
        .name = "Hit test",
        .category = Category::drawing,
        .terms = terms,
        .use = "Find what lies under a point, for a pointer or a touch.",
        .keys = "F/X/Z/C move the cross over the three areas.",
        .result = "An edge pixel counts as inside on the left and top, outside on the right and bottom.",
    },
    .file = "hit_test",
    .handle_key = handle_key,
    .render = render,
};

} // namespace hit_test
