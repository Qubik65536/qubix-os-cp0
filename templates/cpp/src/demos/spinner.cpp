// Spinner: work of unknown length. It turns only while the job runs.
#include "../demo.hpp"
#include "../control.hpp"

#include <cstdint>
#include <optional>
#include <string_view>

namespace spinner {
namespace {
using control::Control;

enum class State { normal, retry, disabled };
constexpr std::string_view states[] = {"Normal", "Retry", "Disabled"};
/// Milliseconds between frames while it turns: 20 a second.
constexpr uint32_t frame_ms = 50;
/// Milliseconds for the ring to turn one radian.
constexpr float ms_per_radian = 150;

struct Spinner {
    Control<State> control{states};
    bool running = false;
    float angle = 0;

    /// The guide picked another state.
    void state_changed() {
        running = false;
        if (control.state() == State::retry) control.result = "The refresh failed. Enter retries.";
    }

    Reply handle_key(const qubix::Key &key) {
        if (auto reply = control.handle_key(key)) return *reply;
        if (!qubix::is(key, QUBIX_KEY_ENTER) || control.refused()) return Reply::stay;
        running = !running;
        control.result = running ? "Refreshing" : "Stopped";
        return Reply::stay;
    }

    /// Idle, it asks for no ticks, so the app sleeps.
    std::optional<uint32_t> tick_interval() const {
        if (!running) return std::nullopt;
        return frame_ms;
    }

    void tick(uint32_t elapsed_ms) { angle += static_cast<float>(elapsed_ms) / ms_per_radian; }

    void view(qubix::Ui &ui) const {
        const qubix::Hint hints[] = {{"Ent", running ? "Stop" : "Start"}};
        control.view(ui, hints, ui.spinner(angle, running));
    }
};

constexpr std::string_view api[] = {"ui.spinner"};
constexpr std::string_view terms[] = {"loading", "busy", "activity", "refresh"};
} // namespace

extern constexpr Demo demo = Demo::of<Spinner>({
    .info = {
        .name = "Spinner",
        .category = Category::feedback,
        .kind = Kind::component,
        .api = api,
        .terms = terms,
        .use = "Show work of unknown length, such as refreshing the Store.",
        .keys = "Enter starts or stops.",
        .result = "Stopped, it asks for no ticks, so the app sleeps.",
    },
    .file = "spinner",
});

} // namespace spinner
