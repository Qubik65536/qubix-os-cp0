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
constexpr std::string_view states[] = {"Normal", "Three stars", "Disabled"};

struct Rating {
    Control<State> control{states};
    int stars = 3;

    int most() const { return control.state() == State::three_stars ? 3 : 5; }

    /// The guide picked another state.
    void state_changed() {
        stars = std::min(stars, most());
    }

    Reply handle_key(const qubix::Key &key) {
        if (auto reply = control.handle_key(key)) return *reply;
        if (control::step(key) == 0 || control.refused()) return Reply::stay;
        stars = control::adjust(stars, 1, 0, most(), key);
        control.result = stars == 0 ? "Rating cleared" : "";
        return Reply::stay;
    }

    void view(qubix::Ui &ui) const {
        control.view(ui, {{"z/c", "-/+"}}, ui.column().alignment(qubix::Align::center).gap(Space::medium).children(
            ui.rating(static_cast<uint32_t>(stars), static_cast<uint32_t>(most()), {.disabled = control.disabled()}),
            ui.textf("{} of {}", stars, most()).color(Role::name)));
    }
};

constexpr std::string_view api[] = {"ui.rating"};
constexpr std::string_view terms[] = {"stars", "favourite", "score"};
} // namespace

extern constexpr Demo demo = Demo::of<Rating>({
    .info = {
        .name = "Rating",
        .category = Category::actions,
        .kind = Kind::component,
        .api = api,
        .terms = terms,
        .use = "A quick score, such as for a track.",
        .keys = "Z/C removes or adds a star.",
        .result = "It stops at zero and at the most stars. Zero clears the rating.",
    },
    .file = "rating",
});

} // namespace rating
