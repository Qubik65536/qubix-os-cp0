// Time field: hours and minutes that wrap around midnight in both directions.
#include "../demo.hpp"
#include "../control.hpp"

#include <string_view>

namespace time_field {
namespace {
using control::Control;
using qubix::Role;
using qubix::Space;

enum class State { normal, hours, disabled };
constexpr std::string_view states[] = {"Normal", "Hours", "Disabled"};
constexpr int day = 24 * 60;

struct TimeField {
    Control<State> control{states};
    int minutes = 23 * 60 + 58;

    Reply handle_key(const qubix::Key &key) {
        if (auto reply = control.handle_key(key)) return *reply;
        int step = control::step(key);
        if (step == 0 || control.refused()) return Reply::stay;
        int next = minutes + step * (control.state() == State::hours ? 60 : 1);
        control.result = next < 0 || next >= day ? "Crossed Midnight" : "";
        minutes = (next % day + day) % day;
        return Reply::stay;
    }

    void view(qubix::Ui &ui) const {
        control.view(ui, {{"Z/C", "-/+"}}, ui.column().alignment(qubix::Align::center).gap(Space::medium).disabled(control.disabled()).children(
            ui.textf("{:02}:{:02}", minutes / 60, minutes % 60).font(qubix::Font::clock).color(Role::name),
            ui.text("Alarm")));
    }
};

constexpr std::string_view terms[] = {"clock", "alarm", "hours", "minutes"};
} // namespace

extern constexpr Demo demo = Demo::of<TimeField>({
    .info = {
        .name = "Time Field",
        .category = Category::fields,
        .kind = Kind::recipe,
        .api = {},
        .terms = terms,
        .use = "Set a time of day, such as an alarm.",
        .keys = "C passes 23:59 to 00:00.",
        .result = "It wraps at midnight both ways and says so.",
    },
    .file = "time_field",
});

} // namespace time_field
