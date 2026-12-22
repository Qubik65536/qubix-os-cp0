// Number input: a whole number within limits, changed with Z and C.
#include "../demo.hpp"
#include "../control.hpp"

#include <string_view>

namespace number_input {
namespace {
using control::Control;
using qubix::Role;
using qubix::Space;

enum class State { normal, step_5, disabled };
constexpr std::string_view states[] = {"Normal", "Step 5", "Disabled"};
struct NumberInput {
    Control<State> control{states};
    // The kit's state steps it, stays within its limits and gives the hint.
    qubix::StepperState copies = with_keys(qubix::RangeState::of(1, 99, 1, 1));

    static qubix::StepperState with_keys(qubix::RangeState range) {
        range.keys = qubix::RangeState::default_keys.group(qubix::RangeState::Command::less, qubix::RangeState::Command::more, "-/+");
        return {range};
    }

    /// The guide picked another state.
    void state_changed() {
        copies.step = control.state() == State::step_5 ? 5 : 1;
        copies.disabled = control.disabled();
    }

    Reply handle_key(const qubix::Key &key) {
        if (auto reply = control.handle_key(key)) return *reply;
        switch (copies.handle_key(key)) {
        case qubix::Outcome::ignored: break;
        case qubix::Outcome::used: control.result = copies.disabled ? control::disabled_result : "It stays within 1 to 99."; break;
        case qubix::Outcome::changed: control.result = ""; break;
        }
        return Reply::stay;
    }

    void view(qubix::Ui &ui) const {
        bool disabled = control.disabled();
        ui.add_hints(copies.hints());
        control.view(ui, {}, ui.row().gap(Space::large).alignment(qubix::Align::center).disabled(disabled).children(
            ui.text("Copies").color(Role::name),
            ui.button(ui.print("- {} +", copies.value), {.disabled = disabled})));
    }
};

constexpr std::string_view api[] = {"StepperState", "ui.button"};
constexpr std::string_view terms[] = {"stepper", "quantity", "spin box", "count"};
} // namespace

extern constexpr Demo demo = Demo::of<NumberInput>({
    .info = {
        .name = "Number Input",
        .category = Category::fields,
        .kind = Kind::helper,
        .api = api,
        .terms = terms,
        .use = "Set a small quantity, such as the number of copies.",
        .keys = "Z/C changes it.",
        .result = "It never leaves 1 to 99, and says so at either end.",
    },
    .file = "number_input",
});

} // namespace number_input
