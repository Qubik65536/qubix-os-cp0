// Motion: a ball you push around, with live physics numbers. It animates with ticks.
#include "../demo.hpp"

#include <algorithm>
#include <cmath>
#include <cstdint>
#include <optional>
#include <string_view>

namespace motion {
namespace {
using qubix::Space;

constexpr int size = 10;
/// Where the ball moves, in screen pixels: the top of the content box, the full width.
constexpr qubix::Rect area{4, 22, 312, 106};
constexpr float push = 60; // pixels per second, per key press
constexpr float friction = 1.5; // the share of speed lost per second

struct Ball {
    float x, y;
};

/// The frame of the area and the ball in it.
void draw_area(qubix::Canvas &canvas, qubix::Rect rect, const qubix::Theme &theme, Ball ball) {
    canvas.stroke(rect, 1, theme.main);
    canvas.fill({static_cast<int>(ball.x), static_cast<int>(ball.y), size, size}, theme.highlight);
}

struct Motion {
    float x = 150;
    float y = 70;
    float speed_x = 0;
    float speed_y = 0;
    bool paused = false;

    bool moving() const { return std::fabs(speed_x) + std::fabs(speed_y) > 1; }

    Reply handle_key(const qubix::Key &key) {
        if (!key.down) return Reply::stay;
        if (qubix::is(key, QUBIX_KEY_ESC)) return Reply::leave;
        if (qubix::is(key, QUBIX_KEY_SPACE)) paused = !paused;
        if (qubix::is(key, QUBIX_KEY_ENTER)) {
            speed_x = 0;
            speed_y = 0;
        }
        if (auto to = qubix::nav(key)) switch (*to) {
            case qubix::Nav::left: speed_x -= push; break;
            case qubix::Nav::right: speed_x += push; break;
            case qubix::Nav::up: speed_y -= push; break;
            case qubix::Nav::down: speed_y += push; break;
            case qubix::Nav::enter:
            case qubix::Nav::back: break;
            }
        return Reply::stay;
    }

    /// 50 ticks a second while the ball moves; none while it rests or is paused.
    std::optional<uint32_t> tick_interval() const {
        if (paused || !moving()) return std::nullopt;
        return 20;
    }

    /// Moves the ball, bounces it off the walls and slows it down.
    void tick(uint32_t elapsed_ms) {
        float seconds = static_cast<float>(std::min(elapsed_ms, 100u)) / 1000;
        x += speed_x * seconds;
        y += speed_y * seconds;
        auto left = static_cast<float>(area.x);
        auto top = static_cast<float>(area.y);
        auto right = static_cast<float>(area.x + area.w - size);
        auto bottom = static_cast<float>(area.y + area.h - size);
        if (x < left || x > right) speed_x = -speed_x;
        if (y < top || y > bottom) speed_y = -speed_y;
        x = std::clamp(x, left, right);
        y = std::clamp(y, top, bottom);
        float keep = std::max(0.0f, 1 - friction * seconds);
        speed_x *= keep;
        speed_y *= keep;
        if (!moving()) {
            speed_x = 0;
            speed_y = 0;
        }
    }

    void view(qubix::Ui &ui) const {
        ui.hints({
            {"fxzc", "push"},
            {"spc", "pause"},
            {"ent", "stop"},
        });
        float speed = std::sqrt(speed_x * speed_x + speed_y * speed_y);
        // The area is the top of the content box, so the ball's numbers are screen pixels.
        ui.add(ui.paint<draw_area>(Ball{x, y}).height(area.h),
               ui.textf("x {:>3}  y {:>3}  {:>3} px/s{}",
                        static_cast<uint32_t>(std::max(0.0f, x)),
                        static_cast<uint32_t>(std::max(0.0f, y)),
                        static_cast<uint32_t>(std::max(0.0f, speed)),
                        paused ? "  paused" : "").padding_x(Space::small));
    }
};

constexpr std::string_view api[] = {"tickInterval", "tick", "ui.paint"};
constexpr std::string_view terms[] = {"animation", "physics"};
} // namespace

extern constexpr Demo demo = Demo::of<Motion>({
    .info = {
        .name = "Motion",
        .category = Category::runtime,
        .kind = Kind::helper,
        .api = api,
        .terms = terms,
        .use = "Animation with ticks. The app sleeps when nothing moves.",
        .keys = "F/X/Z/C push the ball. Space pauses, Enter stops it.",
        .result = "It slows down and stops asking for ticks. Paused, it asks for none.",
    },
    .file = "motion",
});

} // namespace motion
