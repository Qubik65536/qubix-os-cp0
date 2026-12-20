// Progress: how much of a known amount of work is done.
#include "../demo.hpp"
#include "../ui.hpp"
#include "../control.hpp"

#include <string_view>

namespace progress {
namespace {
constexpr std::string_view states[] = {"Normal", "Paused", "Disabled"};

int state = 0, done = 60;
std::string_view result;

Reply handle_key(const qubix::Key &key) {
    if (!key.down) return Reply::stay;
    if (qubix::is(key, QUBIX_KEY_ESC)) return Reply::leave;
    if (control::change_state(state, 3, key)) {
        result = {};
        return Reply::stay;
    }
    if (control::step(key) == 0) return Reply::stay;
    if (state != 0) {
        result = state == 1 ? "Paused: the value stays" : control::disabled_result;
        return Reply::stay;
    }
    done = control::adjust(done, 10, 0, 100, key);
    result = done == 100 ? "Copied" : "";
    return Reply::stay;
}

void render(qubix::Canvas &canvas, const qubix::Context &context) {
    const qubix::Theme &theme = *context.theme;
    canvas.text(20, 56, "Copying holiday.mp4", theme.name);
    canvas.stroke({20, 74, 280, 12}, 1, theme.main);
    canvas.fill({22, 76, 276 * done / 100, 8}, state == 0 ? theme.highlight : theme.wallpaper);
    canvas.text(20, 96, ui::format("%d%%%s", done, state == 1 ? "  paused" : ""), theme.text);
    static constexpr qubix::Hint hints[] = {{"z/c", "-/+"}};
    control::frame(canvas, context, {"Progress", states, state, result, hints});
}

constexpr std::string_view terms[] = {"progress bar", "percent", "copy"};
} // namespace

extern constexpr Demo demo{
    .info = {
        .name = "Progress",
        .category = Category::feedback,
        .terms = terms,
        .use = "Work of known size, such as copying a file.",
        .keys = "C advances, Z goes back. F/X: Normal, Paused and Disabled.",
        .result = "Paused keeps the known value instead of resetting it.",
    },
    .file = "progress",
    .handle_key = handle_key,
    .render = render,
};

} // namespace progress
