// Date picker: a day that Z and C move, across months and years.
#include "../demo.hpp"
#include "../control.hpp"

#include <algorithm>
#include <cstdint>
#include <string_view>

namespace date_picker {
namespace {
using control::Control;
using qubix::Role;
using qubix::Space;

enum class State { normal, week, disabled };
constexpr std::string_view states[] = {"Normal", "Week", "Disabled"};

qubix::Date date_of(int32_t days) { return qubix::date_from_days(static_cast<uint32_t>(days)); }

struct DatePicker {
    Control<State> control{states};
    /// Dec 18, 2026, as days since Jan 1, 1970, where dates start.
    int32_t days = 20805;

    Reply handle_key(const qubix::Key &key) {
        if (auto reply = control.handle_key(key)) return *reply;
        int step = control::step(key);
        if (step == 0 || control.refused()) return Reply::stay;
        qubix::Date before = date_of(days);
        days = std::max(0, days + step * (control.state() == State::week ? 7 : 1));
        control.result = date_of(days).month != before.month ? "A New Month" : "";
        return Reply::stay;
    }

    void view(qubix::Ui &ui) const {
        qubix::Date date = date_of(days);
        // In the system font: the clock font has digits only, and a date has letters.
        control.view(ui, {{"Z/C", "Day"}}, ui.column().alignment(qubix::Align::center).gap(Space::medium).disabled(control.disabled()).children(
            ui.text(qubix::print(date)).color(Role::name),
            ui.text(qubix::weekday(date))));
    }
};

constexpr std::string_view api[] = {"Date.fromDays"};
constexpr std::string_view terms[] = {"calendar", "day", "Date"};
} // namespace

extern constexpr Demo demo = Demo::of<DatePicker>({
    .info = {
        .name = "Date Picker",
        .category = Category::fields,
        .kind = Kind::recipe,
        .api = api,
        .terms = terms,
        .use = "Pick a day, such as for an event.",
        .keys = "Z/C moves a day.",
        .result = "Crossing the end of a month says so. Dec 31 leads to Jan 1.",
    },
    .file = "date_picker",
});

} // namespace date_picker
