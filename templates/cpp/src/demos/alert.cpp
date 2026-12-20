// Alert: a notice that stays until dismissed, and says what to do next.
#include "../demo.hpp"
#include "../ui.hpp"
#include "../control.hpp"

#include <string_view>

namespace alert {
namespace {
constexpr std::string_view states[] = {"Normal", "Error", "Disabled"};

int state = 0;
bool shown = true;
std::string_view result;

Reply handle_key(const qubix::Key &key) {
    if (!key.down) return Reply::stay;
    if (qubix::is(key, QUBIX_KEY_ESC)) return Reply::leave;
    if (control::change_state(state, 3, key)) {
        shown = true;
        result = {};
        return Reply::stay;
    }
    if (!qubix::is(key, QUBIX_KEY_ENTER)) return Reply::stay;
    if (state == 2) {
        result = control::disabled_result;
        return Reply::stay;
    }
    shown = !shown;
    result = shown ? "" : "Dismissed. Enter shows it again.";
    return Reply::stay;
}

void render(qubix::Canvas &canvas, const qubix::Context &context) {
    const qubix::Theme &theme = *context.theme;
    if (shown) {
        qubix::Rect rect{20, 50, 280, 60};
        canvas.fill(rect, theme.tile);
        canvas.fill({rect.x, rect.y, 4, rect.h}, state == 1 ? theme.highlight : theme.main);
        canvas.text(32, 58, state == 1 ? "Could not save" : "Storage almost full", theme.name);
        canvas.text(32, 78, state == 1 ? "Free 2 MB, then press Enter to retry." : "12 MB left. Old recordings use most.", theme.text, qubix::Font::small);
        canvas.text(32, 94, "Enter dismisses", theme.text, qubix::Font::small);
    }
    static constexpr qubix::Hint hints[] = {{"ent", "dismiss"}};
    control::frame(canvas, context, {"Alert", states, state, result, hints});
}

constexpr std::string_view terms[] = {"warning", "error", "notice"};
} // namespace

extern constexpr Demo demo{
    .info = {
        .name = "Alert",
        .category = Category::feedback,
        .terms = terms,
        .use = "Something needs attention, such as a failed save.",
        .keys = "Enter dismisses or shows it. F/X: Normal, Error and Disabled.",
        .result = "The error says what to do to retry, not only what failed.",
    },
    .file = "alert",
    .handle_key = handle_key,
    .render = render,
};

} // namespace alert
