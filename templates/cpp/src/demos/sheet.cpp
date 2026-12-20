// Sheet: details that slide over a list, leaving a strip of it visible.
#include "../demo.hpp"
#include "../ui.hpp"
#include "../control.hpp"

#include <string_view>

namespace sheet {
namespace {
constexpr std::string_view states[] = {"Normal", "Expanded", "Disabled"};
constexpr std::string_view tracks[] = {"Night train", "Harbour lights", "Slow river"};

int state = 0;
bool open = false;
std::string_view result;

Reply handle_key(const qubix::Key &key) {
    if (!key.down) return Reply::stay;
    if (qubix::is(key, QUBIX_KEY_ESC)) {
        if (!open) return Reply::leave;
        open = false;
        result = "Closed";
        return Reply::stay;
    }
    if (control::change_state(state, 3, key)) {
        result = {};
        return Reply::stay;
    }
    if (!qubix::is(key, QUBIX_KEY_ENTER)) return Reply::stay;
    if (state == 2) {
        result = control::disabled_result;
        return Reply::stay;
    }
    open = !open;
    result = open ? "Details open" : "Closed";
    return Reply::stay;
}

void render(qubix::Canvas &canvas, const qubix::Context &context) {
    const qubix::Theme &theme = *context.theme;
    for (int index = 0; index < 3; index++) canvas.list_item({4, 46 + index * 24, 312, 24}, qubix::none, tracks[index], index == 0);
    if (open) {
        // Expanded covers more of the list but always leaves its first row.
        int top = state == 1 ? 70 : 94;
        canvas.fill({4, top, 312, 130 - top}, theme.tile);
        canvas.fill({4, top, 312, 1}, theme.highlight);
        canvas.text(12, top + 6, "Night train  3:18  FLAC", theme.name);
        if (state == 1) canvas.text(12, top + 24, "Album: Platforms, 2024", theme.text);
    }
    const qubix::Hint hints[] = {{"ent", open ? "close" : "details"}};
    control::frame(canvas, context, {"Sheet", states, state, result, hints});
}

constexpr std::string_view terms[] = {"bottom sheet", "details", "drawer", "panel"};
} // namespace

extern constexpr Demo demo{
    .info = {
        .name = "Sheet",
        .category = Category::views,
        .terms = terms,
        .use = "Details of one item without leaving the list, such as a track.",
        .keys = "Enter opens or closes; Esc closes. F/X: Normal, Expanded and Disabled.",
        .result = "A strip of the list always stays visible above it.",
    },
    .file = "sheet",
    .handle_key = handle_key,
    .render = render,
};

} // namespace sheet
