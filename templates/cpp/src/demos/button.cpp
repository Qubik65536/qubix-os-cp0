// Button: an action on Enter, a pressed state that stays, and a busy state that ignores repeats.
#include "../demo.hpp"
#include "../ui.hpp"
#include "../control.hpp"

#include <string>
#include <string_view>

namespace button {
namespace {
constexpr std::string_view states[] = {"Normal", "Toggle", "Busy", "Disabled"};

int state = 0;
unsigned saves = 0;
bool pinned = false;
std::string result;

Reply handle_key(const qubix::Key &key) {
    if (!key.down) return Reply::stay;
    if (qubix::is(key, QUBIX_KEY_ESC)) return Reply::leave;
    if (control::change_state(state, 4, key)) {
        result = {};
        return Reply::stay;
    }
    if (!qubix::is(key, QUBIX_KEY_ENTER)) return Reply::stay;
    switch (state) {
    case 0:
        saves++;
        result = ui::format("Saved %u time%s", saves, saves == 1 ? "" : "s");
        break;
    case 1:
        pinned = !pinned;
        result = pinned ? "Pinned" : "Unpinned";
        break;
    case 2: result = "Busy: Enter ignored, one save runs"; break;
    default: result = control::disabled_result; break;
    }
    return Reply::stay;
}

void render(qubix::Canvas &canvas, const qubix::Context &context) {
    const qubix::Theme &theme = *context.theme;
    std::string_view label = state == 1 ? "Pin track" : state == 2 ? "Saving..." : "Save draft";
    control::box(canvas, theme, 70, 168, label, state != 1 || pinned, state >= 2);
    static constexpr qubix::Hint hints[] = {{"ent", "act"}};
    control::frame(canvas, context, {"Button", states, state, result, hints});
}

constexpr std::string_view terms[] = {"Toggle", "pressed", "busy", "action"};
} // namespace

extern constexpr Demo demo{
    .info = {
        .name = "Button",
        .category = Category::actions,
        .terms = terms,
        .use = "One action, such as Save. A toggle keeps its pressed state.",
        .keys = "Enter acts. F/X: Normal, Toggle, Busy and Disabled.",
        .result = "Busy ignores a second Enter, so only one save runs.",
    },
    .file = "button",
    .handle_key = handle_key,
    .render = render,
};

} // namespace button
