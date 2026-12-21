// Hit test: which rectangle a point is in, with Rect.contains.
#include "../demo.hpp"

#include <algorithm>
#include <optional>
#include <string_view>

namespace hit_test {
namespace {
using qubix::Role;
using qubix::Space;

struct Target {
    std::string_view name;
    qubix::Rect rect;
};
/// Areas on the screen, in screen pixels, as a pointer would see them.
constexpr Target targets[] = {
    {"save", {20, 40, 80, 30}},
    {"cancel", {120, 40, 80, 30}},
    {"list", {20, 84, 180, 40}},
};
constexpr int step = 6;
/// The arms of the cross reach this far from the point.
constexpr int arm = 5;

struct Point {
    int x, y;
};

std::optional<size_t> hit_at(Point point) {
    for (size_t index = 0; index < std::size(targets); index++)
        if (qubix::contains(targets[index].rect, point.x, point.y)) return index;
    return std::nullopt;
}

/// The areas, the one under the point filled, and the cross on the point.
void draw_targets(qubix::Canvas &canvas, qubix::Rect, const qubix::Theme &theme, Point point) {
    for (const Target &target : targets) {
        canvas.fill(target.rect, qubix::contains(target.rect, point.x, point.y) ? theme.selected_tile : theme.tile);
        canvas.stroke(target.rect, 1, theme.main);
        canvas.text(target.rect.x + 6, target.rect.y + 6, target.name, theme.name);
    }
    canvas.fill({point.x - arm, point.y, 2 * arm + 1, 1}, theme.highlight);
    canvas.fill({point.x, point.y - arm, 1, 2 * arm + 1}, theme.highlight);
}

struct HitTest {
    Point point{60, 55};

    Reply handle_key(const qubix::Key &key) {
        if (!key.down) return Reply::stay;
        if (qubix::is(key, QUBIX_KEY_ESC)) return Reply::leave;
        if (auto to = qubix::nav(key)) switch (*to) {
            case qubix::Nav::left: point.x -= step; break;
            case qubix::Nav::right: point.x += step; break;
            case qubix::Nav::up: point.y -= step; break;
            case qubix::Nav::down: point.y += step; break;
            default: break;
            }
        point.x = std::clamp(point.x, 0, qubix::width - 1);
        point.y = std::clamp(point.y, 20, 150);
        return Reply::stay;
    }

    void view(qubix::Ui &ui) const {
        ui.hints({
            {"fxzc", "move"},
            {"esc", "back"},
        });
        auto index = hit_at(point);
        std::string_view hit = index ? targets[*index].name : "nothing";
        // The readout sits right of the areas, which keep their screen places.
        ui.add(ui.row().grow().children(
            ui.paint<draw_targets>(point).grow(),
            ui.column().padding(Space::large).gap(Space::medium).children(
                ui.textf("{},{}", point.x, point.y),
                ui.text(hit).color(Role::highlight))));
    }
};

constexpr std::string_view api[] = {"Rect.contains", "Canvas.fill", "ui.paint"};
constexpr std::string_view terms[] = {"Rect", "pointer", "mouse"};
} // namespace

extern constexpr Demo demo = Demo::of<HitTest>({
    .info = {
        .name = "Hit test",
        .category = Category::drawing,
        .kind = Kind::recipe,
        .api = api,
        .terms = terms,
        .use = "Find what lies under a point, for a pointer or a touch.",
        .keys = "F/X/Z/C move the cross over the three areas.",
        .result = "An edge pixel counts as inside on the left and top, outside on the right and bottom.",
    },
    .file = "hit_test",
});

} // namespace hit_test
