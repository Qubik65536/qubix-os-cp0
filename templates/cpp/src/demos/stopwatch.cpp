// Stopwatch: start, stop, laps and reset, driven by ticks.
#include "../demo.hpp"
#include "../ui.hpp"

#include <algorithm>
#include <cstdint>
#include <string>
#include <string_view>

namespace stopwatch {
namespace {
bool running = false;
uint32_t elapsed_ms = 0;
uint32_t laps[3];
int lap_count = 0;

Reply handle_key(const qubix::Key &key) {
    if (!key.down) return Reply::stay;
    if (qubix::is(key, QUBIX_KEY_ESC)) return Reply::leave;
    if (qubix::is(key, QUBIX_KEY_SPACE)) running = !running;
    if (qubix::is(key, QUBIX_KEY_ENTER) && running) {
        for (int index = std::min(lap_count, 2); index > 0; index--) laps[index] = laps[index - 1];
        laps[0] = elapsed_ms;
        lap_count = std::min(lap_count + 1, 3);
    }
    if (qubix::is(key, QUBIX_KEY_BACKSPACE) && !running) {
        elapsed_ms = 0;
        lap_count = 0;
    }
    return Reply::stay;
}

int32_t tick_interval() { return running ? 100 : -1; }

void tick(uint32_t ms) { elapsed_ms = ms > UINT32_MAX - elapsed_ms ? UINT32_MAX : elapsed_ms + ms; }

std::string format(uint32_t ms) { return ui::format("%02u:%02u.%u", ms / 60000, ms / 1000 % 60, ms / 100 % 10); }

void render(qubix::Canvas &canvas, const qubix::Context &context) {
    const qubix::Theme &theme = *context.theme;
    canvas.text(ui::left, 32, format(elapsed_ms), running ? theme.highlight : theme.name, qubix::Font::clock);
    for (int index = 0; index < lap_count; index++)
        canvas.text(ui::left, 76 + index * 18, ui::format("lap %d  %s", lap_count - index, format(laps[index]).c_str()), theme.text);
    canvas.title_bar("stopwatch");
    const qubix::Hint hints[] = {{"spc", running ? "stop" : "start"}, {"ent", "lap"}, {"bksp", "reset"}};
    canvas.hint_bar(hints);
}

constexpr std::string_view terms[] = {"timer", "tick", "lap", "time"};
} // namespace

extern constexpr Demo demo{
    .info = {
        .name = "Stopwatch",
        .category = Category::recipes,
        .terms = terms,
        .use = "Time with ticks: ten a second while running, none while stopped.",
        .keys = "Space starts and stops. Enter takes a lap. Backspace resets when stopped.",
        .result = "Stopped, the time holds still. Reset only works when stopped.",
    },
    .file = "stopwatch",
    .handle_key = handle_key,
    .render = render,
    .tick_interval = tick_interval,
    .tick = tick,
};

} // namespace stopwatch
