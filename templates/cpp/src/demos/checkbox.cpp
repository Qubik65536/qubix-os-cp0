// Checkbox: marks an item for inclusion. Mixed means only some of a group are on.
#include "../demo.hpp"
#include "../ui.hpp"
#include "../control.hpp"

#include <string_view>

namespace checkbox {
namespace {
constexpr std::string_view states[] = {"Normal", "Mixed", "Disabled"};

int state = 0;
// Only the Mixed state starts with some of the group on.
bool checked = false, mixed = false;
std::string_view result;

Reply handle_key(const qubix::Key &key) {
    if (!key.down) return Reply::stay;
    if (qubix::is(key, QUBIX_KEY_ESC)) return Reply::leave;
    if (control::change_state(state, 3, key)) {
        result = {};
        mixed = state == 1;
        return Reply::stay;
    }
    if (!qubix::is(key, QUBIX_KEY_ENTER)) return Reply::stay;
    if (state == 2) {
        result = control::disabled_result;
        return Reply::stay;
    }
    // From mixed, Enter checks everything first.
    checked = mixed ? true : !checked;
    mixed = false;
    result = checked ? "Labels included" : "Labels left out";
    return Reply::stay;
}

void render(qubix::Canvas &canvas, const qubix::Context &context) {
    const qubix::Theme &theme = *context.theme;
    bool muted = state == 2;
    canvas.stroke({100, 72, 16, 16}, 2, muted ? theme.wallpaper : theme.main);
    if (mixed) canvas.fill({104, 79, 8, 2}, theme.highlight);
    else if (checked) canvas.fill({104, 76, 8, 8}, muted ? theme.wallpaper : theme.highlight);
    canvas.text(126, 76, "Include labels", muted ? theme.wallpaper : theme.name);
    static constexpr qubix::Hint hints[] = {{"ent", "check"}};
    control::frame(canvas, context, {"Checkbox", states, state, result, hints});
}

constexpr std::string_view terms[] = {"tick", "mixed", "indeterminate", "include"};
} // namespace

extern constexpr Demo demo{
    .info = {
        .name = "Checkbox",
        .category = Category::actions,
        .terms = terms,
        .use = "Choose items to include, such as rows to copy.",
        .keys = "Enter checks or clears. F/X: Normal, Mixed and Disabled.",
        .result = "From Mixed, Enter checks all. A switch changes a setting at once.",
    },
    .file = "checkbox",
    .handle_key = handle_key,
    .render = render,
};

} // namespace checkbox
