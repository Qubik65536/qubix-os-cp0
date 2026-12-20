// App lifecycle: what the runtime calls, and when.
#include "../demo.hpp"
#include "../ui.hpp"

#include <cstdint>
#include <string_view>

namespace app_lifecycle {
namespace {
unsigned keys = 0, ticks = 0;
bool running = false;

Reply handle_key(const qubix::Key &key) {
    if (!key.down) return Reply::stay;
    if (qubix::is(key, QUBIX_KEY_ESC)) return Reply::leave;
    keys++;
    if (qubix::is(key, QUBIX_KEY_SPACE)) running = !running;
    return Reply::stay;
}

/// Asks for a tick each second, only while running.
int32_t tick_interval() { return running ? 1000 : -1; }

void tick(uint32_t) { ticks++; }

void render(qubix::Canvas &canvas, const qubix::Context &context) {
    const qubix::Theme &theme = *context.theme;
    ui::readout(canvas, theme, 0, "Keys", ui::format("%u keys", keys));
    ui::readout(canvas, theme, 1, "Ticks", ui::format("%u s%s", ticks, running ? "" : ", paused"));
    ui::paragraph(canvas, 92, "A frame follows every event. With no tick asked for, the app sleeps.", theme.text);
    canvas.title_bar("app lifecycle");
    const qubix::Hint hints[] = {{"spc", running ? "pause" : "run"}, {"esc", "back"}};
    canvas.hint_bar(hints);
}

constexpr std::string_view terms[] = {"handleKey", "render", "tick", "tickInterval", "run", "quit"};
} // namespace

extern constexpr Demo demo{
    .info = {
        .name = "App lifecycle",
        .category = Category::runtime,
        .terms = terms,
        .use = "An app handles keys and draws frames. Ticks add time.",
        .keys = "Space runs or pauses the seconds. Any key counts.",
        .result = "Paused, nothing ticks and the CPU rests. Esc on the catalogue quits.",
    },
    .file = "app_lifecycle",
    .handle_key = handle_key,
    .render = render,
    .tick_interval = tick_interval,
    .tick = tick,
};

} // namespace app_lifecycle
