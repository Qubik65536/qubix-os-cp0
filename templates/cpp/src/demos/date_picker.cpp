// Date picker: a day that Z and C move, across months and years.
#include "../demo.hpp"
#include "../ui.hpp"
#include "../control.hpp"

#include <algorithm>
#include <cstdint>
#include <string>
#include <string_view>

namespace date_picker {
namespace {
constexpr std::string_view states[] = {"Normal", "Week", "Disabled"};

int state = 0;
/// Dec 18, 2026, as days since 1970.
int days = 20805;
std::string_view result;

qubix::Date date() { return qubix::date_from_days(static_cast<uint32_t>(std::max(days, 0))); }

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
    qubix::Date before = date();
    // Dates start at Jan 1, 1970.
    days = std::max(0, days + step * (state == 1 ? 7 : 1));
    result = date().month != before.month ? "A new month" : "";
    return Reply::stay;
}

void render(qubix::Canvas &canvas, const qubix::Context &context) {
    const qubix::Theme &theme = *context.theme;
    std::string text = qubix::print(date());
    // The clock font has digits only; a date has letters.
    canvas.text(160 - qubix::text_width(text) / 2, 70, text, state == 2 ? theme.wallpaper : theme.name);
    std::string_view weekday = qubix::weekday(date());
    canvas.text(160 - qubix::text_width(weekday) / 2, 96, weekday, theme.text);
    static constexpr qubix::Hint hints[] = {{"z/c", "day"}};
    control::frame(canvas, context, {"Date picker", states, state, result, hints});
}

constexpr std::string_view terms[] = {"calendar", "day", "Date"};
} // namespace

extern constexpr Demo demo{
    .info = {
        .name = "Date picker",
        .category = Category::fields,
        .terms = terms,
        .use = "A day, such as for an event.",
        .keys = "Z/C moves a day. F/X: Normal, Week and Disabled.",
        .result = "Crossing the end of a month says so. Dec 31 leads to Jan 1.",
    },
    .file = "date_picker",
    .handle_key = handle_key,
    .render = render,
};

} // namespace date_picker
