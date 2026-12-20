// Notification: a brief banner over what you are doing, without taking the focus.
#include "../demo.hpp"
#include "../ui.hpp"
#include "../control.hpp"

#include <string_view>

namespace notification {
namespace {
constexpr std::string_view states[] = {"Normal", "Long text", "Disabled"};
constexpr std::string_view rows[] = {"Chat with Ana", "Chat with Ben", "Chat with Cai"};

int state = 0, focus = 1;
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
    if (state == 2 && control::acts(key)) {
        result = control::disabled_result;
        return Reply::stay;
    }
    // The list keeps its focus while the banner shows.
    focus = control::cycle(focus, 3, key);
    if (qubix::is(key, QUBIX_KEY_ENTER)) {
        shown = !shown;
        result = shown ? "" : "Dismissed";
    }
    return Reply::stay;
}

void render(qubix::Canvas &canvas, const qubix::Context &context) {
    const qubix::Theme &theme = *context.theme;
    for (int index = 0; index < 3; index++) canvas.list_item({4, 70 + index * 22, 312, 22}, qubix::none, rows[index], index == focus);
    if (shown) {
        qubix::Rect banner{20, 44, 280, 22};
        canvas.fill(banner, theme.tile);
        canvas.stroke(banner, 1, theme.highlight);
        canvas.text(28, 51, state == 1 ? "Ben: are you coming to the ..." : "Ben: on my way", theme.name);
    }
    static constexpr qubix::Hint hints[] = {{"z/c", "move"}, {"ent", "dismiss"}};
    control::frame(canvas, context, {"Notification", states, state, result, hints});
}

constexpr std::string_view terms[] = {"banner", "toast", "incoming", "notice"};
} // namespace

extern constexpr Demo demo{
    .info = {
        .name = "Notification",
        .category = Category::feedback,
        .terms = terms,
        .use = "Something arrived, such as a message, while you do something else.",
        .keys = "Z/C still moves the list. Enter dismisses. F/X: Normal, Long text, Disabled.",
        .result = "The focus stays where it was. Long text is shortened.",
    },
    .file = "notification",
    .handle_key = handle_key,
    .render = render,
};

} // namespace notification
