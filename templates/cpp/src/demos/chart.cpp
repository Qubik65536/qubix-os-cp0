// Chart: values over time, with a cursor that reads one exactly. Dense shows 30
// samples with a small gap, labelled guide lines and a threshold.
#include "../demo.hpp"
#include "../control.hpp"

#include <cstdint>
#include <optional>
#include <span>
#include <string_view>

namespace chart {
namespace {
using control::Control;
using qubix::Role;
using qubix::Space;

enum class State { normal, line, dense, disabled };
constexpr std::string_view states[] = {"Normal", "Line", "Dense", "Disabled"};
/// Wi-Fi signal in dBm. The chart shows -80 at the bottom and -40 at the top.
constexpr int32_t samples[] = {-62, -58, -71, -55, -49, -60, -52, -47};
/// One sample a day for the Dense state, where those from -50 up stand out.
constexpr int32_t month[] = {-68, -66, -71, -64, -62, -67, -73, -70, -65, -58, -54, -57, -63, -69, -74,
                             -72, -66, -61, -55, -49, -46, -51, -59, -65, -68, -62, -56, -52, -48, -53};
constexpr qubix::ChartGuide guides[] = {{-50, "-50"}, {-70, "-70"}};

struct Chart {
    Control<State> control{states};
    size_t cursor = std::size(samples) - 1;

    std::span<const int32_t> shown() const {
        if (control.state() == State::dense) return month;
        return samples;
    }

    void state_changed() { cursor = shown().size() - 1; }

    Reply handle_key(const qubix::Key &key) {
        if (auto reply = control.handle_key(key)) return *reply;
        if (control::step(key) == 0 || control.refused()) return Reply::stay;
        cursor = control::cycle(cursor, shown().size(), key);
        return Reply::stay;
    }

    void view(qubix::Ui &ui) const {
        bool dense = control.state() == State::dense;
        control.view(ui, {{"Z/C", "Sample"}}, ui.row().fill_width().fill_height().gap(Space::large).children(
            ui.chart(shown(), {
                .low = -80,
                .high = -40,
                .cursor = cursor,
                .style = control.state() == State::line ? qubix::ChartStyle::points : qubix::ChartStyle::bars,
                .disabled = control.disabled(),
                .threshold = dense ? std::optional(-50) : std::nullopt,
                .gap = dense ? Space::tiny : Space::medium,
                .guides = dense ? std::span(guides) : std::span<const qubix::ChartGuide>(),
                .unlit = dense ? Role::icon : Role::main,
            }),
            ui.column().justify(qubix::Justify::center).gap(Space::small).children(
                ui.textf("{} dBm", shown()[cursor]).color(Role::name),
                ui.text("Signal").font(qubix::Font::small))));
    }
};

constexpr std::string_view api[] = {"ui.chart"};
constexpr std::string_view terms[] = {"graph", "bars", "line", "history", "signal"};
} // namespace

extern constexpr Demo demo = Demo::of<Chart>({
    .info = {
        .name = "Chart",
        .category = Category::data,
        .kind = Kind::component,
        .api = api,
        .terms = terms,
        .use = "Show a history of values, such as Wi-Fi signal.",
        .keys = "Z/C moves the cursor.",
        .result = "The selected sample gives its exact value beside the chart.",
    },
    .file = "chart",
});

} // namespace chart
