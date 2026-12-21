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
    int value = 70;

    Reply handle_key(const qubix::Key &key) {
        if (auto reply = control.handle_key(key)) return *reply;
        if (control::step(key) == 0 || control.refused()) return Reply::stay;
        value = control::adjust(value, control.state() == State::fine ? 1 : 10, 0, 100, key);
        control.result = value == 0 || value == 100 ? "At the end" : "";
        return Reply::stay;
    }

    void view(qubix::Ui &ui) const {
        bool disabled = control.disabled();
        control.view(ui, {{"z/c", "-/+"}}, ui.column().fill_width().gap(Space::medium).disabled(disabled).children(
            ui.text("Volume").color(Role::name),
            ui.row().gap(Space::medium).alignment(qubix::Align::center).children(
                ui.slider(static_cast<uint8_t>(value), {.disabled = disabled}),
                // As wide as the widest value, so the track keeps its length.
                ui.textf("{}%", value).width(qubix::text_width("100%")).color(Role::name))));
    }
};

constexpr std::string_view api[] = {"ui.slider"};
constexpr std::string_view terms[] = {"range", "volume", "value"};
} // namespace

extern constexpr Demo demo = Demo::of<Slider>({
    .info = {
        .name = "Slider",
        .category = Category::fields,
        .kind = Kind::component,
        .api = api,
        .terms = terms,
        .use = "A value between two ends, such as volume.",
        .keys = "C raises it from 70% to 80%.",
        .result = "The same key adds one point in Fine and nothing in Disabled.",
    },
    .file = "slider",
});

} // namespace slider
