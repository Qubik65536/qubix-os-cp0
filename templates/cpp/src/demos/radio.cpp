// Radio: exactly one of a few choices. A new choice clears the old one.
#include "../demo.hpp"
#include "../control.hpp"

#include <algorithm>
#include <string_view>

namespace radio {
namespace {
using control::Control;
using qubix::Space;

enum class State { normal, two_choices, disabled };
constexpr std::string_view states[] = {"Normal", "Two choices", "Disabled"};
constexpr std::string_view units[] = {"Degrees", "Radians", "Gradians"};

struct Radio {
    Control<State> control{states};
    // The kit's state moves the choice with F/X, and refuses while it is disabled.
    qubix::TabsState chosen{.vertical = true};

    size_t count() const { return control.state() == State::two_choices ? 2 : std::size(units); }

    /// The guide picked another state.
    void state_changed() {
        // Fewer choices keep a valid one.
        chosen.selected = std::min(chosen.selected, count() - 1);
        chosen.disabled = control.disabled();
    }

    Reply handle_key(const qubix::Key &key) {
        if (auto reply = control.handle_key(key)) return *reply;
        std::optional<qubix::TabsEvent> event = chosen.handle_key(key, count());
        if (!event) return Reply::stay;
        control.result = event->kind == qubix::TabsEvent::disabled ? control::disabled_result : units[event->index];
        return Reply::stay;
    }

    void view(qubix::Ui &ui) const {
        auto choices = ui.column().gap(Space::medium);
        for (size_t index = 0; index < count(); index++)
            choices.child(ui.radio(units[index], {.chosen = index == chosen.selected, .disabled = chosen.disabled}));
        control.view(ui, {{"f/x", "choose"}}, choices);
    }
};

constexpr std::string_view api[] = {"ui.radio", "TabsState"};
constexpr std::string_view terms[] = {"Choices", "option", "single choice", "radio button"};
} // namespace

extern constexpr Demo demo = Demo::of<Radio>({
    .info = {
        .name = "Radio",
        .category = Category::fields,
        .kind = Kind::component,
        .api = api,
        .terms = terms,
        .use = "One of a few choices, all visible, such as the angle unit.",
        .keys = "F/X picks the one above or below.",
        .result = "Exactly one is chosen. Fewer choices keep a valid one.",
    },
    .file = "radio",
});

} // namespace radio
