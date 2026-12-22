// App lifecycle: what the runtime calls, and when. Events and frames are counted apart, because
// the runtime draws one frame for the keys that arrive together.
#include "../demo.hpp"

#include <cstdint>
#include <optional>
#include <string_view>

namespace app_lifecycle {
namespace {
using qubix::Space;

constexpr std::string_view labels[] = {"Events", "Frames", "Ticks"};

struct AppLifecycle {
    /// Key presses, each one an event.
    uint32_t events = 0;
    uint32_t ticks = 0;
    bool running = false;
    /// Frames drawn since the catalogue started. Counting is the one thing the view changes, to
    /// show when frames happen, so the count is mutable.
    mutable uint32_t frames = 0;

    Reply handle_key(const qubix::Key &key) {
        if (!key.down) return Reply::stay;
        if (qubix::is(key, QUBIX_KEY_ESC)) return Reply::leave;
        events++;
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
        frames++;
        ui.hints({
            {"Spc", running ? "Pause" : "Run"},
            {"Esc", "Back"},
        });
        const std::string_view values[] = {
            ui.print("{}", events),
            ui.print("{}", frames),
            ui.print("{} s{}", ticks, running ? "" : ", Paused"),
        };
        ui.add(ui.column().padding(Space::small).gap(Space::large).children(
            ui.description_list(labels, values),
            ui.text("Keys that come together make one frame. Paused, no tick comes and the app sleeps.").wrap()));
    }
};

constexpr std::string_view api[] = {"run", "handleKey", "view", "tickInterval", "tick"};
constexpr std::string_view terms[] = {"render", "quit"};
} // namespace

extern constexpr Demo demo = Demo::of<AppLifecycle>({
    .info = {
        .name = "App Lifecycle",
        .category = Category::runtime,
        .kind = Kind::helper,
        .api = api,
        .terms = terms,
        .use = "An app handles keys and draws frames. Ticks add time.",
        .keys = "Press keys fast, then Space runs or pauses the seconds.",
        .result = "Events can outnumber frames. Paused, nothing ticks.",
    },
    .file = "app_lifecycle",
});

} // namespace app_lifecycle
