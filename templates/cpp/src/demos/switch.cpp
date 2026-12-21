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
    bool on = false;

    Reply handle_key(const qubix::Key &key) {
        if (auto reply = control.handle_key(key)) return *reply;
        if (!qubix::is(key, QUBIX_KEY_ENTER) || control.refused()) return Reply::stay;
        on = !on;
        control.result = on ? "Sound muted" : "Sound on";
        return Reply::stay;
    }

    void view(qubix::Ui &ui) const {
        control.view(ui, {{"ent", "switch"}}, ui.toggle_switch(on, {
            .label = control.state() == State::compact ? "" : "Mute sound",
            .disabled = control.disabled(),
        }));
    }
};

constexpr std::string_view api[] = {"ui.toggleSwitch"};
constexpr std::string_view terms[] = {"on off", "setting"};
} // namespace

extern constexpr Demo demo = Demo::of<Switch>({
    .info = {
        .name = "Switch",
        .category = Category::actions,
        .kind = Kind::component,
        .api = api,
        .terms = terms,
        .use = "A setting that applies at once, such as Mute in Quick Controls.",
        .keys = "Enter switches.",
        .result = "The word on or off repeats the position, even in Compact.",
    },
    .file = "switch",
});

} // namespace switch_
