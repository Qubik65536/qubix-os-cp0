// Badge: a small count on something, such as unread messages.
#include "../demo.hpp"
#include "../ui.hpp"
#include "../control.hpp"

#include <string>
#include <string_view>

namespace badge {
namespace {
constexpr std::string_view states[] = {"Normal", "Compact", "Disabled"};

int state = 0, count = 98;
std::string_view result;

Reply handle_key(const qubix::Key &key) {
    if (!key.down) return Reply::stay;
    if (qubix::is(key, QUBIX_KEY_ESC)) return Reply::leave;
    if (control::change_state(state, 3, key)) {
        result = {};
        return Reply::stay;
    }
    if (control::step(key) == 0) return Reply::stay;
    if (state == 2) {
        result = control::disabled_result;
        return Reply::stay;
    }
    count = control::adjust(count, 1, 0, 120, key);
    result = count > 99 ? "Shown as 99+" : "";
    return Reply::stay;
}

void render(qubix::Canvas &canvas, const qubix::Context &context) {
    const qubix::Theme &theme = *context.theme;
    canvas.tile({109, 50, 102, 62}, QUBIX_ICON_MESSAGES, "messages", false);
    if (count > 0) {
        std::string text = state == 1 ? "" : count > 99 ? "99+" : ui::format("%d", count);
        int width = state == 1 ? 8 : qubix::text_width(text) + 8;
        canvas.fill({205 - width, 46, width, state == 1 ? 8 : 15}, state == 2 ? theme.wallpaper : theme.highlight);
        canvas.text(209 - width, 49, text, theme.background);
    }
    static constexpr qubix::Hint hints[] = {{"z/c", "-/+"}};
    control::frame(canvas, context, {"Badge", states, state, result, hints});
}

constexpr std::string_view terms[] = {"count", "unread", "dot"};
} // namespace

extern constexpr Demo demo{
    .info = {
        .name = "Badge",
        .category = Category::feedback,
        .terms = terms,
        .use = "A count that waits for you, such as unread messages.",
        .keys = "Z/C changes the count. F/X: Normal, Compact and Disabled.",
        .result = "Above 99 it shows 99+. At zero it disappears.",
    },
    .file = "badge",
    .handle_key = handle_key,
    .render = render,
};

} // namespace badge
