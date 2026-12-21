// App lifecycle: what the runtime calls, and when.
#include "../demo.hpp"

#include <cstdint>
#include <optional>
#include <string_view>

namespace app_lifecycle {
namespace {
using qubix::Space;

constexpr std::string_view labels[] = {"Keys", "Ticks"};

struct AppLifecycle {
    uint32_t keys = 0;
    uint32_t ticks = 0;
    bool running = false;

    Reply handle_key(const qubix::Key &key) {
        if (!key.down) return Reply::stay;
        if (qubix::is(key, QUBIX_KEY_ESC)) return Reply::leave;
        keys++;
        if (qubix::is(key, QUBIX_KEY_SPACE)) running = !running;
        return Reply::stay;
    }

    /// Asks for a tick each second, only while running.
    std::optional<uint32_t> tick_interval() const {
        if (!running) return std::nullopt;
        return 1000;
    }

    void tick(uint32_t) { ticks++; }

    void view(qubix::Ui &ui) const {
        ui.hints({
            {"spc", running ? "pause" : "run"},
            {"esc", "back"},
        });
        const std::string_view values[] = {
            ui.print("{} keys", keys),
            ui.print("{} s{}", ticks, running ? "" : ", paused"),
        };
        ui.add(ui.column().padding(Space::small).gap(Space::large).children(
            ui.description_list(labels, values),
            ui.text("A frame follows every event. With no tick asked for, the app sleeps.").wrap()));
    }
};

constexpr std::string_view api[] = {"run", "handleKey", "view", "tickInterval", "tick"};
constexpr std::string_view terms[] = {"render", "quit"};
} // namespace

extern constexpr Demo demo = Demo::of<AppLifecycle>({
    .info = {
        .name = "App lifecycle",
        .category = Category::runtime,
        .kind = Kind::helper,
        .api = api,
        .terms = terms,
        .use = "An app handles keys and draws frames. Ticks add time.",
        .keys = "Space runs or pauses the seconds. Any key counts.",
        .result = "Paused, nothing ticks and the CPU rests. Esc on the catalogue quits.",
    },
    .file = "app_lifecycle",
});

} // namespace app_lifecycle
