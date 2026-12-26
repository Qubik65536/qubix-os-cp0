// Device status: everything the host reports, in one readout.
#include "../demo.hpp"

#include <string_view>

namespace device_status {
namespace {
using qubix::Role;
using qubix::Space;

constexpr std::string_view labels[] = {"Clock", "Date", "Battery", "Wi-Fi", "Up"};

struct DeviceStatus {
    Reply handle_key(const qubix::Key &key) {
        if (key.down && qubix::is(key, QUBIX_KEY_ESC)) return Reply::leave;
        return Reply::stay;
    }

    void view(qubix::Ui &ui) const {
        ui.hint("Esc", "Back");
        qubix::Status status = ui.status;
        const std::string_view values[] = {
            ui.print("{:02}:{:02}", status.hour, status.minute),
            ui.print("{}", qubix::print(qubix::Date{status.year, status.month, status.day})),
            // While the battery doesn't answer, `battery` is an old charge.
            status.battery_unknown ? "Unknown" : ui.print("{}%{}", status.battery, status.charging ? " Charging" : status.plugged ? " Plugged In" : ""),
            ui.print("{} of 4", status.wifi),
            ui.print("{} h {} min", status.uptime / 60, status.uptime % 60),
        };
        ui.add(ui.column().padding(Space::small).gap(Space::large).children(
            ui.text("The Device Status").color(Role::highlight),
            ui.description_list(labels, values)));
    }
};

constexpr std::string_view api[] = {"Context.status", "ui.descriptionList"};
constexpr std::string_view terms[] = {"DeviceStatus", "context", "clock", "uptime", "wifi"};
} // namespace

extern constexpr Demo demo = Demo::of<DeviceStatus>({
    .info = {
        .name = "Device Status",
        .category = Category::runtime,
        .kind = Kind::helper,
        .api = api,
        .terms = terms,
        .use = "Every render gets the device status in its context. No polling needed.",
        .keys = "Change values in the emulator panel and watch the readout.",
        .result = "Each change arrives as an event and shows in the next frame.",
    },
    .file = "device_status",
});

} // namespace device_status
