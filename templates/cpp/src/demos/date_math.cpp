// Date math: days since 1970 to a date and its weekday.
#include "../demo.hpp"
#include "../ui.hpp"

#include <cstdint>
#include <string_view>

namespace date_math {
namespace {
/// Dec 18, 2026, as days since Jan 1, 1970.
uint32_t days = 20805;

Reply handle_key(const qubix::Key &key) {
    if (!key.down) return Reply::stay;
    if (qubix::is(key, QUBIX_KEY_ESC)) return Reply::leave;
    if (auto to = ui::direction(key)) switch (*to) {
        case ui::Direction::left: days = days > 0 ? days - 1 : 0; break;
        case ui::Direction::right: days += 1; break;
        case ui::Direction::up: days += 365; break;
        case ui::Direction::down: days = days > 365 ? days - 365 : 0; break;
        }
    return Reply::stay;
}

void render(qubix::Canvas &canvas, const qubix::Context &context) {
    const qubix::Theme &theme = *context.theme;
    qubix::Date date = qubix::date_from_days(days);
    // The clock font has digits only; a date has letters.
    canvas.text(ui::left, 40, qubix::print(date), theme.name);
    canvas.text(ui::left, 70, qubix::weekday(date), theme.highlight);
    canvas.text(ui::left, 92, ui::format("day %u since Jan 1, 1970", days), theme.text);
    canvas.text(ui::left, 110, ui::format("%04u-%02u-%02u", date.year, date.month, date.day), theme.text);
    canvas.title_bar("date math");
    static constexpr qubix::Hint hints[] = {{"z/c", "day"}, {"f/x", "year"}, {"esc", "back"}};
    canvas.hint_bar(hints);
}

constexpr std::string_view terms[] = {"Date", "fromDays", "weekday", "print", "calendar"};
} // namespace

extern constexpr Demo demo{
    .info = {
        .name = "Date math",
        .category = Category::runtime,
        .terms = terms,
        .use = "Dates are written Dec 18, 2026 everywhere. The kit does the calendar.",
        .keys = "Z/C moves a day. F/X moves 365 days.",
        .result = "Feb 29 appears in leap years only. The weekday follows.",
    },
    .file = "date_math",
    .handle_key = handle_key,
    .render = render,
};

} // namespace date_math
