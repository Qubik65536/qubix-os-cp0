// Frame size: the bytes of one frame at each render scale.
#include "../demo.hpp"
#include "../ui.hpp"

#include <algorithm>
#include <string>
#include <string_view>

namespace frame_size {
namespace {
int chosen = 1;

Reply handle_key(const qubix::Key &key) {
    if (!key.down) return Reply::stay;
    if (qubix::is(key, QUBIX_KEY_ESC)) return Reply::leave;
    if (auto to = ui::direction(key)) switch (*to) {
        case ui::Direction::left:
        case ui::Direction::up: chosen = std::max(chosen - 1, 1); break;
        case ui::Direction::right:
        case ui::Direction::down: chosen = std::min(chosen + 1, 4); break;
        }
    return Reply::stay;
}

void render(qubix::Canvas &canvas, const qubix::Context &context) {
    const qubix::Theme &theme = *context.theme;
    for (int scale = 1; scale <= 4; scale++) {
        int bytes = qubix::width * qubix::height * scale * scale * 2;
        std::string line = ui::format("%dx  %4d by %3d  %7d bytes", scale, qubix::width * scale, qubix::height * scale, bytes);
        canvas.text(ui::left, 28 + (scale - 1) * 18, line, scale == chosen ? theme.highlight : theme.name);
    }
    canvas.text(ui::left, 110, ui::format("this frame: %ux, %zu bytes", canvas.scale(), canvas.frame_size()), theme.text);
    ui::paragraph(canvas, 126, "The emulator's zoom changes the scale.", theme.text);
    canvas.title_bar("frame size");
    static constexpr qubix::Hint hints[] = {{"z/c", "scale"}, {"esc", "back"}};
    canvas.hint_bar(hints);
}

constexpr std::string_view terms[] = {"frameSize", "scale", "setScale", "resolution"};
} // namespace

extern constexpr Demo demo{
    .info = {
        .name = "Frame size",
        .category = Category::drawing,
        .terms = terms,
        .use = "Apps draw in 320 by 170 logical pixels. The host may ask for more.",
        .keys = "Z/C picks a scale. Change the zoom in the emulator panel too.",
        .result = "Twice the scale means four times the bytes.",
    },
    .file = "frame_size",
    .handle_key = handle_key,
    .render = render,
};

} // namespace frame_size
