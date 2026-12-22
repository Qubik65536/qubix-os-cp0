// Frame size: the bytes of one frame at each render scale.
#include "../demo.hpp"

#include <algorithm>
#include <string_view>

namespace frame_size {
namespace {
using qubix::Role;
using qubix::Space;

/// Bytes of a pixel in RGB565.
constexpr int pixel_bytes = 2;
/// The scales the emulator may ask for. The device stays at 1.
constexpr int largest_scale = 4;

struct FrameSize {
    int chosen = 1;

    Reply handle_key(const qubix::Key &key) {
        if (!key.down) return Reply::stay;
        if (qubix::is(key, QUBIX_KEY_ESC)) return Reply::leave;
        if (auto to = qubix::nav(key)) switch (*to) {
            case qubix::Nav::left:
            case qubix::Nav::up: chosen = std::max(chosen - 1, 1); break;
            case qubix::Nav::right:
            case qubix::Nav::down: chosen = std::min(chosen + 1, largest_scale); break;
            default: break;
            }
        return Reply::stay;
    }

    void view(qubix::Ui &ui) const {
        ui.hints({
            {"Z/C", "Scale"},
            {"Esc", "Back"},
        });
        auto scales = ui.column().gap(Space::small);
        for (int scale = 1; scale <= largest_scale; scale++) {
            int bytes = qubix::width * qubix::height * scale * scale * pixel_bytes;
            scales.child(ui.textf("{}x  {:>4} by {:>3}  {:>7} bytes", scale, qubix::width * scale, qubix::height * scale, bytes)
                             .color(scale == chosen ? Role::highlight : Role::name));
        }
        ui.add(ui.column().padding(Space::small).gap(Space::large).children(
            scales,
            ui.column().gap(Space::small).children(
                ui.textf("This Frame: {}x, {} bytes", ui.scale(), ui.frame_size()),
                ui.text("The emulator's zoom changes the scale.").wrap())));
    }
};

constexpr std::string_view api[] = {"Canvas.frameSize", "width", "height"};
constexpr std::string_view terms[] = {"scale", "setScale", "resolution"};
} // namespace

extern constexpr Demo demo = Demo::of<FrameSize>({
    .info = {
        .name = "Frame Size",
        .category = Category::drawing,
        .kind = Kind::helper,
        .api = api,
        .terms = terms,
        .use = "Apps draw in 320 by 170 logical pixels. The host may ask for more.",
        .keys = "Z/C picks a scale. Change the zoom in the emulator panel too.",
        .result = "Twice the scale means four times the bytes.",
    },
    .file = "frame_size",
});

} // namespace frame_size
