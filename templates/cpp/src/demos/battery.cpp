// Battery: the charge and charging state, as the host reports them.
#include "../demo.hpp"

#include <cstdint>
#include <string_view>

namespace battery {
namespace {
using qubix::Role;
using qubix::Space;

/// The drawing of a battery: its body, the frame around the charge, and the terminal.
constexpr int32_t body_width = 120;
constexpr int32_t body_height = 50;
constexpr int32_t frame_width = 2;
constexpr int32_t terminal_width = 6;
constexpr int32_t terminal_height = 20;
/// At this charge or less, the charge shows in the highlight colour.
constexpr int low = 20;

struct Battery {
    Reply handle_key(const qubix::Key &key) {
        if (key.down && qubix::is(key, QUBIX_KEY_ESC)) return Reply::leave;
        return Reply::stay;
    }

    void view(qubix::Ui &ui) const {
        ui.hint("esc", "back");
        qubix::Status status = ui.status;
        // The charge sits a frame's width inside the frame.
        auto charge = ui.box().width_percent(status.battery).fill_height().background(status.battery <= low ? Role::highlight : Role::main);
        auto body = ui.box().size(body_width, body_height).border(Role::main).border_width(frame_width).padding(Space::small).child(charge);
        ui.add(ui.column().padding(Space::medium).gap(Space::large).children(
            ui.row().alignment(qubix::Align::center).children(
                body,
                ui.box().size(terminal_width, terminal_height).background(Role::main),
                // The clock font has digits and the colon only, so the sign is in the system font.
                ui.row().alignment(qubix::Align::end).padding_left(Space::large).children(
                    ui.textf("{}", status.battery).font(qubix::Font::clock).color(Role::name),
                    ui.text("%").color(Role::name))),
            ui.text(status.charging ? "charging" : "on battery"),
            ui.text("Change both in the emulator panel.").wrap()));
    }
};

constexpr std::string_view api[] = {"Context.status"};
constexpr std::string_view terms[] = {"battery", "charging", "DeviceStatus"};
} // namespace

extern constexpr Demo demo = Demo::of<Battery>({
    .info = {
        .name = "Battery",
        .category = Category::runtime,
        .kind = Kind::helper,
        .api = api,
        .terms = terms,
        .use = "Show the real charge. The host sends battery and charging events.",
        .keys = "Change the battery and charging in the emulator panel.",
        .result = "The next frame shows the new level. At 20% or less the bar turns orange.",
    },
    .file = "battery",
});

} // namespace battery
