// Rating: a few stars that Z and C add or remove. Zero clears it.
#include "../demo.hpp"
#include "../ui.hpp"
#include "../control.hpp"

#include <algorithm>
#include <string_view>

namespace rating {
namespace {
constexpr std::string_view states[] = {"Normal", "Three stars", "Disabled"};

int state = 0, stars = 3;
std::string_view result;

int maximum() { return state == 1 ? 3 : 5; }

Reply handle_key(const qubix::Key &key) {
    if (!key.down) return Reply::stay;
    if (qubix::is(key, QUBIX_KEY_ESC)) return Reply::leave;
    if (control::change_state(state, 3, key)) {
        stars = std::min(stars, maximum());
        result = {};
        return Reply::stay;
    }
    if (control::step(key) == 0) return Reply::stay;
    if (state == 2) {
        result = control::disabled_result;
        return Reply::stay;
    }
    stars = control::adjust(stars, 1, 0, maximum(), key);
    result = stars == 0 ? "Rating cleared" : "";
    return Reply::stay;
}

void star(qubix::Canvas &canvas, float x, qubix::Color color) {
    const float corners[] = {x, 66, x + 9, 76, x, 86, x - 9, 76};
    canvas.polygon(corners, color);
}

void render(qubix::Canvas &canvas, const qubix::Context &context) {
    const qubix::Theme &theme = *context.theme;
    int count = maximum();
    for (int index = 0; index < count; index++) {
        float x = 160 + (static_cast<float>(index) - static_cast<float>(count - 1) / 2) * 26;
        bool lit = index < stars && state != 2;
        star(canvas, x, lit ? theme.highlight : theme.tile);
    }
    canvas.text(128, 96, ui::format("%d of %d", stars, count), theme.name);
    static constexpr qubix::Hint hints[] = {{"z/c", "-/+"}};
    control::frame(canvas, context, {"Rating", states, state, result, hints});
}

constexpr std::string_view terms[] = {"stars", "favourite", "score"};
} // namespace

extern constexpr Demo demo{
    .info = {
        .name = "Rating",
        .category = Category::actions,
        .terms = terms,
        .use = "A quick score, such as for a track.",
        .keys = "Z/C removes or adds a star. F/X: Normal, Three stars and Disabled.",
        .result = "It stops at zero and at the most stars. Zero clears the rating.",
    },
    .file = "rating",
    .handle_key = handle_key,
    .render = render,
};

} // namespace rating
