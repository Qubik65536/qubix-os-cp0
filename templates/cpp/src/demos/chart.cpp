// Chart: values over time, with a cursor that reads one exactly.
#include "../demo.hpp"
#include "../control.hpp"

#include <cstdint>
#include <string_view>

namespace chart {
namespace {
using control::Control;
using qubix::Role;
using qubix::Space;

enum class State { normal, line, disabled };
constexpr std::string_view states[] = {"Normal", "Line", "Disabled"};
/// Wi-Fi signal in dBm. The chart shows -80 at the bottom and -40 at the top.
constexpr int32_t samples[] = {-62, -58, -71, -55, -49, -60, -52, -47};

struct Chart {
    Control<State> control{states};
    size_t cursor = std::size(samples) - 1;

    Reply handle_key(const qubix::Key &key) {
        if (auto reply = control.handle_key(key)) return *reply;
        if (control::step(key) == 0 || control.refused()) return Reply::stay;
        cursor = control::cycle(cursor, std::size(samples), key);
        return Reply::stay;
    }

    void view(qubix::Ui &ui) const {
        control.view(ui, {{"z/c", "sample"}}, ui.row().fill_width().fill_height().gap(Space::large).children(
            ui.chart(samples, {
                .low = -80,
                .high = -40,
                .cursor = cursor,
                .style = control.state() == State::line ? qubix::ChartStyle::points : qubix::ChartStyle::bars,
                .disabled = control.disabled(),
            }),
            ui.column().justify(qubix::Justify::center).gap(Space::small).children(
                ui.textf("{} dBm", samples[cursor]).color(Role::name),
                ui.text("signal").font(qubix::Font::small))));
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
        .use = "A history of values, such as Wi-Fi signal.",
        .keys = "Z/C moves the cursor.",
        .result = "The selected sample gives its exact value beside the chart.",
    },
    .file = "chart",
});

} // namespace chart
