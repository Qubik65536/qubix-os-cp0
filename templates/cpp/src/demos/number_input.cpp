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
constexpr int lowest = 1;
constexpr int highest = 99;

struct NumberInput {
    Control<State> control{states};
    int value = 1;

    Reply handle_key(const qubix::Key &key) {
        if (auto reply = control.handle_key(key)) return *reply;
        if (control::step(key) == 0 || control.refused()) return Reply::stay;
        int before = value;
        value = control::adjust(value, control.state() == State::step_5 ? 5 : 1, lowest, highest, key);
        control.result = value == before ? "Stays within 1 to 99" : "";
        return Reply::stay;
    }

    void view(qubix::Ui &ui) const {
        bool disabled = control.disabled();
        control.view(ui, {{"z/c", "-/+"}}, ui.row().gap(Space::large).alignment(qubix::Align::center).disabled(disabled).children(
            ui.text("Copies").color(Role::name),
            ui.button(ui.print("- {} +", value), {.disabled = disabled})));
    }
};

constexpr std::string_view api[] = {"ui.button"};
constexpr std::string_view terms[] = {"stepper", "quantity", "spin box", "count"};
} // namespace

extern constexpr Demo demo = Demo::of<NumberInput>({
    .info = {
        .name = "Number input",
        .category = Category::fields,
        .kind = Kind::recipe,
        .api = api,
        .terms = terms,
        .use = "A small quantity, such as the number of copies.",
        .keys = "Z/C changes it.",
        .result = "It never leaves 1 to 99, and says so at either end.",
    },
    .file = "number_input",
});

} // namespace number_input
