// Rating: a few stars that Z and C add or remove. Zero clears it.
#include "../demo.hpp"
#include "../control.hpp"

#include <algorithm>
#include <cstdint>
#include <string_view>

namespace rating {
namespace {
using control::Control;
using qubix::Role;
using qubix::Space;

enum class State { normal, three_stars, disabled };
constexpr std::string_view states[] = {"Normal", "Three Stars", "Disabled"};

struct Rating {
    Control<State> control{states};
    // The kit's state counts the stars, stays within zero and the most, and gives the hint.
    qubix::StepperState stars = with_keys(qubix::RangeState::of(0, 5, 1, 3));

    static qubix::StepperState with_keys(qubix::RangeState range) {
        range.keys = qubix::RangeState::default_keys.group(qubix::RangeState::Command::less, qubix::RangeState::Command::more, "-/+");
        return {range};
    }

    /// The guide picked another state.
    void state_changed() {
        stars.max = control.state() == State::three_stars ? 3 : 5;
        stars.value = std::min(stars.value, stars.max);
        stars.disabled = control.disabled();
    }

    Reply handle_key(const qubix::Key &key) {
        if (auto reply = control.handle_key(key)) return *reply;
        switch (stars.handle_key(key)) {
        case qubix::Outcome::ignored: break;
        case qubix::Outcome::used: control.result = stars.disabled ? control::disabled_result : stars.value == 0 ? "Rating Cleared" : ""; break;
        case qubix::Outcome::changed: control.result = stars.value == 0 ? "Rating Cleared" : ""; break;
        }
        return Reply::stay;
    }

    void view(qubix::Ui &ui) const {
        ui.add_hints(stars.hints());
        control.view(ui, {}, ui.column().alignment(qubix::Align::center).gap(Space::medium).children(
            ui.rating(static_cast<uint32_t>(stars.value), static_cast<uint32_t>(stars.max), {.disabled = stars.disabled}),
            ui.textf("{} of {}", stars.value, stars.max).color(Role::name)));
    }
};

constexpr std::string_view api[] = {"ui.rating", "StepperState"};
constexpr std::string_view terms[] = {"stars", "favourite", "score"};
} // namespace

extern constexpr Demo demo = Demo::of<Rating>({
    .info = {
        .name = "Rating",
        .category = Category::actions,
        .kind = Kind::component,
        .api = api,
        .terms = terms,
        .use = "Give a quick score, such as for a track.",
        .keys = "Z/C removes or adds a star.",
        .result = "It stops at zero and at the most stars. Zero clears the rating.",
    },
    .file = "rating",
});

} // namespace rating
