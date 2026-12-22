// Switch: turns a setting on or off at once, with the value in words too.
#include "../demo.hpp"
#include "../control.hpp"

#include <string_view>

// The namespace has a trailing underscore: switch is a keyword in C++.
namespace switch_ {
namespace {
using control::Control;

enum class State { normal, compact, disabled };
constexpr std::string_view states[] = {"Normal", "Compact", "Disabled"};

struct Switch {
    Control<State> control{states};
    // The kit's state turns it over once for each press and gives the hint.
    qubix::SwitchState mute{{.keys = qubix::ToggleState::default_keys.relabel(qubix::ToggleState::Command::toggle, "Switch")}};

    /// The guide picked another state.
    void state_changed() { mute.disabled = control.disabled(); }

    Reply handle_key(const qubix::Key &key) {
        if (auto reply = control.handle_key(key)) return *reply;
        switch (mute.handle_key(key)) {
        case qubix::Outcome::ignored: break;
        case qubix::Outcome::used: control.result = control::disabled_result; break;
        case qubix::Outcome::changed: control.result = mute.value ? "Sound Muted" : "Sound On"; break;
        }
        return Reply::stay;
    }

    void view(qubix::Ui &ui) const {
        ui.add_hints(mute.hints());
        control.view(ui, {}, ui.toggle_switch(mute.value, {
            .label = control.state() == State::compact ? "" : "Mute Sound",
            .disabled = mute.disabled,
        }));
    }
};

constexpr std::string_view api[] = {"ui.toggleSwitch", "SwitchState"};
constexpr std::string_view terms[] = {"on off", "setting"};
} // namespace

extern constexpr Demo demo = Demo::of<Switch>({
    .info = {
        .name = "Switch",
        .category = Category::actions,
        .kind = Kind::component,
        .api = api,
        .terms = terms,
        .use = "Change a setting that applies at once, such as Mute in Quick Controls.",
        .keys = "Enter switches.",
        .result = "The word On or Off repeats the position, even in Compact.",
    },
    .file = "switch",
});

} // namespace switch_
