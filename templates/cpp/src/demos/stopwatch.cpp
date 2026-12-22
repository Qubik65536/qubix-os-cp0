// Stopwatch: start, stop, laps and reset, driven by ticks.
#include "../demo.hpp"

#include <algorithm>
#include <array>
#include <cstdint>
#include <limits>
#include <optional>
#include <string_view>

namespace stopwatch {
namespace {
using qubix::Role;
using qubix::Space;

/// A time as minutes, seconds and tenths, printed into the frame.
std::string_view time(qubix::Ui &ui, uint32_t ms) { return ui.print("{:02}:{:02}.{}", ms / 60000, ms / 1000 % 60, ms / 100 % 10); }

struct Stopwatch {
    bool running = false;
    uint32_t elapsed_ms = 0;
    /// The newest lap first.
    std::array<uint32_t, 3> laps;
    size_t lap_count = 0;

    Reply handle_key(const qubix::Key &key) {
        if (!key.down) return Reply::stay;
        if (qubix::is(key, QUBIX_KEY_ESC)) return Reply::leave;
        if (qubix::is(key, QUBIX_KEY_SPACE)) running = !running;
        if (qubix::is(key, QUBIX_KEY_ENTER) && running) {
            for (size_t index = std::min(lap_count, laps.size() - 1); index > 0; index--) laps[index] = laps[index - 1];
            laps[0] = elapsed_ms;
            lap_count = std::min(lap_count + 1, laps.size());
        }
        if (qubix::is(key, QUBIX_KEY_BACKSPACE) && !running) {
            elapsed_ms = 0;
            lap_count = 0;
        }
        return Reply::stay;
    }

    std::optional<uint32_t> tick_interval() const {
        if (!running) return std::nullopt;
        return 100;
    }

    void tick(uint32_t ms) {
        elapsed_ms = ms > std::numeric_limits<uint32_t>::max() - elapsed_ms ? std::numeric_limits<uint32_t>::max() : elapsed_ms + ms;
    }

    void view(qubix::Ui &ui) const {
        ui.hints({
            {"Spc", running ? "Stop" : "Start"},
            {"Ent", "Lap"},
            {"Bksp", "Reset"},
        });
        auto lines = ui.column().gap(Space::small);
        for (size_t index = 0; index < lap_count; index++) lines.child(ui.textf("Lap {}  {}", lap_count - index, time(ui, laps[index])));
        ui.add(ui.column().padding(Space::small).gap(Space::large).children(
            // The clock font has digits and the colon only, so the tenths are in the system font.
            ui.row().alignment(qubix::Align::end).color(running ? Role::highlight : Role::name).children(
                ui.textf("{:02}:{:02}", elapsed_ms / 60000, elapsed_ms / 1000 % 60).font(qubix::Font::clock),
                ui.textf(".{}", elapsed_ms / 100 % 10)),
            lines));
    }
};

constexpr std::string_view api[] = {"tickInterval", "tick"};
constexpr std::string_view terms[] = {"timer", "lap", "time"};
} // namespace

extern constexpr Demo demo = Demo::of<Stopwatch>({
    .info = {
        .name = "Stopwatch",
        .category = Category::recipes,
        .kind = Kind::recipe,
        .api = api,
        .terms = terms,
        .use = "Measure time with ticks: ten a second while running, none while stopped.",
        .keys = "Space starts and stops. Enter takes a lap. Backspace resets when stopped.",
        .result = "Stopped, the time holds still. Reset only works when stopped.",
    },
    .file = "stopwatch",
});

} // namespace stopwatch
