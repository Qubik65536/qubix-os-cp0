// Steps: where you are in a sequence, and what blocks the next step.
#include "../demo.hpp"
#include "../control.hpp"

#include <algorithm>
#include <optional>
#include <string_view>

namespace steps {
namespace {
using control::Control;

enum class State { normal, error, disabled };
constexpr std::string_view states[] = {"Normal", "Error", "Disabled"};
constexpr std::string_view names[] = {"Account", "Network", "Done"};
/// The step that fails in the Error state.
constexpr size_t network = 1;

struct Steps {
    Control<State> control{states};
    size_t current = 0;

    /// The guide picked another state.
    void state_changed() {
        current = std::min(current, network);
    }

    Reply handle_key(const qubix::Key &key) {
        if (auto reply = control.handle_key(key)) return *reply;
        int step = control::step(key);
        if (step == 0 || control.refused()) return Reply::stay;
        if (step > 0 && control.state() == State::error && current == network) {
            control.result = "Fix Network first.";
            return Reply::stay;
        }
        current = static_cast<size_t>(std::clamp(static_cast<int>(current) + step, 0, static_cast<int>(std::size(names)) - 1));
        control.result = {};
        return Reply::stay;
    }

    void view(qubix::Ui &ui) const {
        control.view(ui, {{"Z/C", "Step"}}, ui.steps(names, current, {
            .failed = control.state() == State::error ? std::optional(network) : std::nullopt,
            .disabled = control.disabled(),
        }));
    }
};

constexpr std::string_view api[] = {"ui.steps"};
constexpr std::string_view terms[] = {"progress", "wizard", "setup", "stepper"};
} // namespace

extern constexpr Demo demo = Demo::of<Steps>({
    .info = {
        .name = "Steps",
        .category = Category::navigation,
        .kind = Kind::component,
        .api = api,
        .terms = terms,
        .use = "Show a sequence, such as setup: done, current and still to come.",
        .keys = "Z/C moves between steps.",
        .result = "An error stops you moving past it until it is fixed.",
    },
    .file = "steps",
});

} // namespace steps
