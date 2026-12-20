// Spinner: work of unknown length. It turns only while the job runs.
#include "../demo.hpp"
#include "../ui.hpp"
#include "../control.hpp"

#include <cmath>
#include <cstdint>
#include <string_view>

namespace spinner {
namespace {
constexpr std::string_view states[] = {"Normal", "Retry", "Disabled"};
constexpr float tau = 6.28318530717958647692f;

int state = 0;
bool running = false;
float angle = 0;
std::string_view result;

Reply handle_key(const qubix::Key &key) {
    if (!key.down) return Reply::stay;
    if (qubix::is(key, QUBIX_KEY_ESC)) return Reply::leave;
    if (control::change_state(state, 3, key)) {
        running = false;
        result = state == 1 ? "Refresh failed. Enter retries." : "";
        return Reply::stay;
    }
    if (!qubix::is(key, QUBIX_KEY_ENTER)) return Reply::stay;
    if (state == 2) {
        result = control::disabled_result;
        return Reply::stay;
    }
    running = !running;
    result = running ? "Refreshing" : "Stopped";
    return Reply::stay;
}

/// Turns 20 times a second while running. Idle, it asks for nothing.
int32_t tick_interval() { return running ? 50 : -1; }

void tick(uint32_t elapsed_ms) { angle += static_cast<float>(elapsed_ms) / 150; }

void render(qubix::Canvas &canvas, const qubix::Context &context) {
    const qubix::Theme &theme = *context.theme;
    for (int index = 0; index < 8; index++) {
        float turn = angle + static_cast<float>(index) * tau / 8;
        float x = 160 + 18 * std::cos(turn);
        float y = 80 + 18 * std::sin(turn);
        bool lit = running && index == 0;
        const float corners[] = {x - 3, y, x, y - 3, x + 3, y, x, y + 3};
        canvas.polygon(corners, lit ? theme.highlight : running ? theme.main : theme.wallpaper);
    }
    const qubix::Hint hints[] = {{"ent", running ? "stop" : "start"}};
    control::frame(canvas, context, {"Spinner", states, state, result, hints});
}

constexpr std::string_view terms[] = {"loading", "busy", "activity", "refresh"};
} // namespace

extern constexpr Demo demo{
    .info = {
        .name = "Spinner",
        .category = Category::feedback,
        .terms = terms,
        .use = "Work of unknown length, such as refreshing the Store.",
        .keys = "Enter starts or stops. F/X: Normal, Retry and Disabled.",
        .result = "Stopped, it asks for no ticks, so the app sleeps.",
    },
    .file = "spinner",
    .handle_key = handle_key,
    .render = render,
    .tick_interval = tick_interval,
    .tick = tick,
};

} // namespace spinner
