// Motion: a ball you push around, with live physics numbers. It animates with ticks.
#include "../demo.hpp"
#include "../ui.hpp"

#include <cmath>
#include <cstdio>
#include <string_view>

namespace motion {
namespace {
constexpr int size = 10;
constexpr qubix::Rect area{4, 22, 312, 106};
constexpr float push = 60;    // pixels per second, per key press
constexpr float friction = 1.5f; // the share of speed lost per second

float x = 150, y = 70, speed_x = 0, speed_y = 0;
bool paused = false;

bool moving() { return std::fabs(speed_x) + std::fabs(speed_y) > 1; }

Reply handle_key(const qubix::Key &key) {
    if (!key.down) return Reply::stay;
    if (qubix::is(key, QUBIX_KEY_ESC)) return Reply::leave;
    if (qubix::is(key, QUBIX_KEY_SPACE)) paused = !paused;
    if (qubix::is(key, QUBIX_KEY_ENTER)) speed_x = speed_y = 0;
    if (auto to = ui::direction(key)) switch (*to) {
        case ui::Direction::left: speed_x -= push; break;
        case ui::Direction::right: speed_x += push; break;
        case ui::Direction::up: speed_y -= push; break;
        case ui::Direction::down: speed_y += push; break;
        }
    return Reply::stay;
}

/// 50 ticks a second while the ball moves; none while it rests or is paused.
int32_t tick_interval() { return !paused && moving() ? 20 : -1; }

/// Moves the ball, bounces it off the walls and slows it down.
void tick(uint32_t elapsed_ms) {
    float seconds = static_cast<float>(elapsed_ms < 100 ? elapsed_ms : 100) / 1000;
    x += speed_x * seconds;
    y += speed_y * seconds;
    float right = area.x + area.w - size, bottom = area.y + area.h - size;
    if (x < area.x || x > right) speed_x = -speed_x;
    if (y < area.y || y > bottom) speed_y = -speed_y;
    x = std::fmin(std::fmax(x, static_cast<float>(area.x)), right);
    y = std::fmin(std::fmax(y, static_cast<float>(area.y)), bottom);
    float keep = std::fmax(0.0f, 1 - friction * seconds);
    speed_x *= keep;
    speed_y *= keep;
    if (!moving()) speed_x = speed_y = 0;
}

void render(qubix::Canvas &canvas, const qubix::Context &context) {
    const qubix::Theme &theme = *context.theme;
    canvas.stroke(area, 1, theme.main);
    canvas.fill({static_cast<int>(x), static_cast<int>(y), size, size}, theme.highlight);
    char line[48];
    int length = std::snprintf(line, sizeof line, "x %3d  y %3d  %3d px/s%s", static_cast<int>(x), static_cast<int>(y),
                               static_cast<int>(std::sqrt(speed_x * speed_x + speed_y * speed_y)), paused ? "  paused" : "");
    canvas.text(ui::left, 136, std::string_view(line, static_cast<size_t>(length)), theme.text);
    canvas.title_bar("motion");
    static constexpr qubix::Hint hints[] = {{"fxzc", "push"}, {"spc", "pause"}, {"ent", "stop"}};
    canvas.hint_bar(hints);
}

constexpr std::string_view terms[] = {"tick", "tick_interval", "animation", "physics"};
} // namespace

constexpr Demo demo{
    .info = {
        .name = "Motion",
        .category = Category::runtime,
        .terms = terms,
        .use = "Animation with tick_interval and tick. The app sleeps when nothing moves.",
        .keys = "F/X/Z/C push the ball. Space pauses, Enter stops it.",
        .result = "It slows down and stops asking for ticks. Paused, it asks for none.",
    },
    .file = "motion",
    .handle_key = handle_key,
    .render = render,
    .tick_interval = tick_interval,
    .tick = tick,
};

} // namespace motion
