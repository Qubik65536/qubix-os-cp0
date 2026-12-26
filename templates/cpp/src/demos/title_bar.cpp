// Title bar: the title on the left; signal, clock and battery on the right.
#include "../demo.hpp"

#include <algorithm>
#include <string_view>

namespace title_bar {
namespace {
using qubix::Role;
using qubix::Space;

constexpr std::string_view labels[] = {"Wi-Fi  Z/C", "Battery  F", "Charging  X", "Clock  Ent"};

/// A simulated device, so that the demo works without hardware.
struct TitleBar {
    int wifi = 3;
    bool charging = false;
    bool full = false;
    bool late = false;

    Reply handle_key(const qubix::Key &key) {
        if (!key.down) return Reply::stay;
        auto to = qubix::nav(key);
        if (!to) return Reply::stay;
        switch (*to) {
        case qubix::Nav::left: wifi = std::max(wifi - 1, 0); break;
        case qubix::Nav::right: wifi = std::min(wifi + 1, 4); break;
        case qubix::Nav::up: full = !full; break;
        case qubix::Nav::down: charging = !charging; break;
        case qubix::Nav::enter: late = !late; break;
        case qubix::Nav::back: return Reply::leave;
        }
        return Reply::stay;
    }

    void view(qubix::Ui &ui) const {
        ui.title("qubix@cp0:~$");
        ui.status.wifi = static_cast<uint8_t>(wifi);
        ui.status.charging = charging;
        ui.status.plugged = charging;
        ui.status.battery = full ? 100 : 82;
        ui.status.battery_unknown = false;
        ui.status.hour = late ? 23 : 14;
        ui.status.minute = late ? 59 : 7;
        ui.hints({
            {"Z/C", "Wi-Fi"},
            {"X", "Charge"},
            {"F", "Full"},
            {"Ent", "Clock"},
        });
        const std::string_view values[] = {
            ui.print("{} of 4 Bars", wifi),
            full ? "100%" : "82%",
            charging ? "On" : "Off",
            late ? "23:59" : "14:07",
        };
        ui.add(ui.column().padding(Space::small).gap(Space::large).children(
            ui.text("^ Live Demo: Title Bar").color(Role::highlight),
            ui.description_list(labels, values)));
    }
};

constexpr std::string_view api[] = {"ui.title", "drawTitleBar", "Context.status"};
constexpr std::string_view terms[] = {"battery", "clock"};
} // namespace

extern constexpr Demo demo = Demo::of<TitleBar>({
    .info = {
        .name = "Title Bar",
        .category = Category::widgets,
        .kind = Kind::component,
        .api = api,
        .terms = terms,
        .use = "The title names the screen. The right side shows the device.",
        .keys = "Z/C changes Wi-Fi, F the battery, X the charging and Enter the clock.",
        .result = "The clock stays put whatever the battery shows. No bars: Wi-Fi is off.",
    },
    .file = "title_bar",
});

} // namespace title_bar
