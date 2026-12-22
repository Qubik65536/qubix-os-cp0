// Checkbox: marks an item for inclusion. Mixed means only some of a group are on.
#include "../demo.hpp"
#include "../control.hpp"

#include <string_view>

namespace checkbox {
namespace {
using control::Control;

enum class State { normal, mixed, disabled };
constexpr std::string_view states[] = {"Normal", "Mixed", "Disabled"};

struct Checkbox {
    Control<State> control{states};
    // The kit's state turns it over once for each press and gives the hint.
    qubix::CheckboxState labels{{.keys = qubix::ToggleState::default_keys.relabel(qubix::ToggleState::Command::toggle, "Check")}};
    /// Only the Mixed state starts with some of the group on.
    bool mixed = false;

    /// The guide picked another state.
    void state_changed() {
        mixed = control.state() == State::mixed;
        labels.disabled = control.disabled();
    }

    Reply handle_key(const qubix::Key &key) {
        if (auto reply = control.handle_key(key)) return *reply;
        switch (labels.handle_key(key)) {
        case qubix::Outcome::ignored: break;
        case qubix::Outcome::used: control.result = control::disabled_result; break;
        case qubix::Outcome::changed:
            // From mixed, Enter checks everything first.
            if (mixed) labels.value = true;
            mixed = false;
            control.result = labels.value ? "Labels Included" : "Labels Left Out";
            break;
        }
        return Reply::stay;
    }

    void view(qubix::Ui &ui) const {
        ui.add_hints(labels.hints());
        control.view(ui, {}, ui.checkbox("Include Labels", {
            .checked = labels.value,
            .mixed = mixed,
            .disabled = labels.disabled,
        }));
    }
};

constexpr std::string_view api[] = {"ui.checkbox", "CheckboxState"};
constexpr std::string_view terms[] = {"tick", "mixed", "indeterminate", "include"};
} // namespace

extern constexpr Demo demo = Demo::of<Checkbox>({
    .info = {
        .name = "Checkbox",
        .category = Category::actions,
        .kind = Kind::component,
        .api = api,
        .terms = terms,
        .use = "Choose items to include, such as rows to copy.",
        .keys = "Enter checks or clears.",
        .result = "From Mixed, Enter checks all. A switch changes a setting at once.",
    },
    .file = "checkbox",
});

} // namespace checkbox
