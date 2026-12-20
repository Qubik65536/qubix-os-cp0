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
    bool checked = false;
    /// Only the Mixed state starts with some of the group on.
    bool mixed = false;

    Reply handle_key(const qubix::Key &key) {
        State before = control.state();
        if (auto reply = control.handle_key(key)) {
            if (control.state() != before) mixed = control.state() == State::mixed;
            return *reply;
        }
        if (!qubix::is(key, QUBIX_KEY_ENTER) || control.refused()) return Reply::stay;
        // From mixed, Enter checks everything first.
        checked = mixed || !checked;
        mixed = false;
        control.result = checked ? "Labels included" : "Labels left out";
        return Reply::stay;
    }

    void view(qubix::Ui &ui) const {
        control.view(ui, {{"ent", "check"}}, ui.checkbox("Include labels", {
            .checked = checked,
            .mixed = mixed,
            .disabled = control.disabled(),
        }));
    }
};

constexpr std::string_view terms[] = {"tick", "mixed", "indeterminate", "include"};
} // namespace

extern constexpr Demo demo = Demo::of<Checkbox>({
    .info = {
        .name = "Checkbox",
        .category = Category::actions,
        .terms = terms,
        .use = "Choose items to include, such as rows to copy.",
        .keys = "Enter checks or clears. F/X: Normal, Mixed and Disabled.",
        .result = "From Mixed, Enter checks all. A switch changes a setting at once.",
    },
    .file = "checkbox",
});

} // namespace checkbox
