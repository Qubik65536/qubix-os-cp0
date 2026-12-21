// Date math: days since 1970 to a date and its weekday.
#include "../demo.hpp"

#include <cstdint>
#include <string_view>

namespace date_math {
namespace {
using qubix::Role;
using qubix::Space;

struct DateMath {
    /// Dec 18, 2026, as days since Jan 1, 1970.
    uint32_t days = 20805;

    Reply handle_key(const qubix::Key &key) {
        if (!key.down) return Reply::stay;
        if (qubix::is(key, QUBIX_KEY_ESC)) return Reply::leave;
        if (auto to = qubix::nav(key)) switch (*to) {
            case qubix::Nav::left: days = days > 0 ? days - 1 : 0; break;
            case qubix::Nav::right: days += 1; break;
            case qubix::Nav::up: days += 365; break;
            case qubix::Nav::down: days = days > 365 ? days - 365 : 0; break;
            case qubix::Nav::enter:
            case qubix::Nav::back: break;
            }
        return Reply::stay;
    }

    void view(qubix::Ui &ui) const {
        ui.hints({
            {"z/c", "day"},
            {"f/x", "year"},
            {"esc", "back"},
        });
        qubix::Date date = qubix::date_from_days(days);
        // The clock font has digits only; a date has letters.
        ui.add(ui.column().padding(Space::small).gap(Space::large).children(
            ui.column().gap(Space::medium).children(
                ui.text(qubix::print(date)).color(Role::name),
                ui.text(qubix::weekday(date)).color(Role::highlight)),
            ui.column().gap(Space::small).children(
                ui.textf("day {} since Jan 1, 1970", days),
                ui.textf("{:04}-{:02}-{:02}", date.year, date.month, date.day))));
    }
};

constexpr std::string_view api[] = {"Date", "Date.fromDays"};
constexpr std::string_view terms[] = {"weekday", "print", "calendar"};
} // namespace

extern constexpr Demo demo = Demo::of<DateMath>({
    .info = {
        .name = "Date math",
        .category = Category::runtime,
        .kind = Kind::helper,
        .api = api,
        .terms = terms,
        .use = "Dates are written Dec 18, 2026 everywhere. The kit does the calendar.",
        .keys = "Z/C moves a day. F/X moves 365 days.",
        .result = "Feb 29 appears in leap years only. The weekday follows.",
    },
    .file = "date_math",
});

} // namespace date_math
