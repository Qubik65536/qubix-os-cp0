// Slider: a value between two ends. Z and C step it, Fine steps by one.
#include "../demo.hpp"
#include "../control.hpp"

#include <cstdint>
#include <string_view>

namespace slider {
namespace {
using control::Control;
using qubix::Role;
using qubix::Space;

enum class State { normal, fine, disabled };
constexpr std::string_view states[] = {"Normal", "Fine", "Disabled"};

struct Slider {
    Control<State> control{states};
    // The kit's state steps it, stays at the ends and gives the hint.
    qubix::SliderState volume = with_keys(qubix::RangeState::of(0, 100, 10, 70));

    static qubix::SliderState with_keys(qubix::RangeState range) {
        range.keys = qubix::RangeState::default_keys.group(qubix::RangeState::Command::less, qubix::RangeState::Command::more, "-/+");
        return {range};
    }

    /// The guide picked another state.
    void state_changed() {
        volume.step = control.state() == State::fine ? 1 : 10;
        volume.disabled = control.disabled();
    }

    Reply handle_key(const qubix::Key &key) {
        if (auto reply = control.handle_key(key)) return *reply;
        constexpr std::string_view at_end = "At the End";
        switch (volume.handle_key(key)) {
        case qubix::Outcome::ignored: break;
        case qubix::Outcome::used: control.result = volume.disabled ? control::disabled_result : at_end; break;
        case qubix::Outcome::changed: control.result = volume.value == volume.min || volume.value == volume.max ? at_end : ""; break;
        }
        return Reply::stay;
    }

    void view(qubix::Ui &ui) const {
        bool disabled = control.disabled();
        ui.add_hints(volume.hints());
        control.view(ui, {}, ui.column().fill_width().gap(Space::medium).disabled(disabled).children(
            ui.text("Volume").color(Role::name),
            ui.row().gap(Space::medium).alignment(qubix::Align::center).children(
                ui.slider(volume.percent(), {.disabled = disabled}),
                // As wide as the widest value, so the track keeps its length.
                ui.textf("{}%", volume.value).width(qubix::text_width("100%")).color(Role::name))));
    }
};

constexpr std::string_view api[] = {"ui.slider", "SliderState"};
constexpr std::string_view terms[] = {"range", "volume", "value"};
} // namespace

extern constexpr Demo demo = Demo::of<Slider>({
    .info = {
        .name = "Slider",
        .category = Category::fields,
        .kind = Kind::component,
        .api = api,
        .terms = terms,
        .use = "Set a value between two ends, such as volume.",
        .keys = "C raises it from 70% to 80%.",
        .result = "The same key adds one point in Fine and nothing in Disabled.",
    },
    .file = "slider",
});

} // namespace slider
