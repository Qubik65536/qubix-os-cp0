// Toolbar: a row of actions. Z/C moves, Enter applies, and active styles stay marked.
#include "../demo.hpp"
#include "../ui.hpp"
#include "../control.hpp"

#include <string_view>

namespace toolbar {
namespace {
constexpr std::string_view states[] = {"Normal", "Compact", "Disabled"};
constexpr std::string_view tools[] = {"Bold", "Italic", "Code"};

int state = 0, focus = 0;
bool active[3] = {};
std::string_view result;

Reply handle_key(const qubix::Key &key) {
    if (!key.down) return Reply::stay;
    if (qubix::is(key, QUBIX_KEY_ESC)) return Reply::leave;
    if (control::change_state(state, 3, key)) {
        result = {};
        return Reply::stay;
    }
    if (!control::acts(key)) return Reply::stay;
    if (state == 2) {
        result = control::disabled_result;
        return Reply::stay;
    }
    focus = control::cycle(focus, 3, key);
    if (qubix::is(key, QUBIX_KEY_ENTER)) {
        active[focus] = !active[focus];
        result = active[focus] ? "Style applied" : "Style removed";
    }
    return Reply::stay;
}

void render(qubix::Canvas &canvas, const qubix::Context &context) {
    const qubix::Theme &theme = *context.theme;
    for (int index = 0; index < 3; index++) {
        std::string_view label = state == 1 ? tools[index].substr(0, 1) : tools[index];
        int width = state == 1 ? 30 : 80;
        qubix::Rect rect{160 - (width * 3 + 8) / 2 + index * (width + 4), 66, width, 24};
        canvas.fill(rect, active[index] && state != 2 ? theme.main : theme.tile);
        if (index == focus && state != 2) canvas.stroke(rect, 1, theme.highlight);
        canvas.text(rect.x + (width - qubix::text_width(label)) / 2, 74, label, state == 2 ? theme.wallpaper : active[index] ? theme.text_on_main : theme.name);
    }
    static constexpr qubix::Hint hints[] = {{"z/c", "move"}, {"ent", "apply"}};
    control::frame(canvas, context, {"Toolbar", states, state, result, hints});
}

constexpr std::string_view terms[] = {"formatting", "tools", "bold"};
} // namespace

extern constexpr Demo demo{
    .info = {
        .name = "Toolbar",
        .category = Category::actions,
        .terms = terms,
        .use = "Several actions side by side, such as text styles in Editor.",
        .keys = "Z/C moves, Enter applies or removes. F/X: Normal, Compact and Disabled.",
        .result = "Applied styles stay filled while the focus moves on.",
    },
    .file = "toolbar",
    .handle_key = handle_key,
    .render = render,
};

} // namespace toolbar
