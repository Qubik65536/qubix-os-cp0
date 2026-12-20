// Time field: hours and minutes that wrap around midnight in both directions.
#include "../demo.hpp"
#include "../ui.hpp"
#include "../control.hpp"

#include <string>
#include <string_view>

namespace time_field {
namespace {
constexpr std::string_view states[] = {"Normal", "Hours", "Disabled"};
constexpr int day = 24 * 60;

int state = 0, minutes = 23 * 60 + 58;
std::string_view result;

Reply handle_key(const qubix::Key &key) {
    if (!key.down) return Reply::stay;
    if (qubix::is(key, QUBIX_KEY_ESC)) return Reply::leave;
    if (control::change_state(state, 3, key)) {
        result = {};
        return Reply::stay;
    }
    int step = control::step(key);
    if (step == 0) return Reply::stay;
    if (state == 2) {
        result = control::disabled_result;
        return Reply::stay;
    }
    int next = minutes + step * (state == 1 ? 60 : 1);
    result = next < 0 || next >= day ? "Crossed midnight" : "";
    minutes = (next % day + day) % day;
    return Reply::stay;
}

void render(qubix::Canvas &canvas, const qubix::Context &context) {
    const qubix::Theme &theme = *context.theme;
    std::string text = ui::format("%02d:%02d", minutes / 60, minutes % 60);
    canvas.text(160 - qubix::text_width(text, qubix::Font::clock) / 2, 64, text, state == 2 ? theme.wallpaper : theme.name, qubix::Font::clock);
    canvas.text(108, 100, "Alarm", theme.text);
    static constexpr qubix::Hint hints[] = {{"z/c", "-/+"}};
    control::frame(canvas, context, {"Time field", states, state, result, hints});
}

constexpr std::string_view terms[] = {"clock", "alarm", "hours", "minutes"};
} // namespace

extern constexpr Demo demo{
    .info = {
        .name = "Time field",
        .category = Category::fields,
        .terms = terms,
        .use = "A time of day, such as an alarm.",
        .keys = "C passes 23:59 to 00:00. F/X: Normal, Hours and Disabled.",
        .result = "It wraps at midnight both ways and says so.",
    },
    .file = "time_field",
    .handle_key = handle_key,
    .render = render,
};

} // namespace time_field
