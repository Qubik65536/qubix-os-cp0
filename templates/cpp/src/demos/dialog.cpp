// Dialog: a question that keeps the focus until it is answered.
#include "../demo.hpp"
#include "../ui.hpp"
#include "../control.hpp"

#include <string>

#include <cmath>
#include <cstdio>
#include <string_view>

namespace dialog {
namespace {
constexpr std::string_view states[] = {"Normal", "Three keys", "Disabled"};
constexpr std::string_view two[] = {"Cancel", "Discard"};
constexpr std::string_view three[] = {"Cancel", "Save", "Discard"};

int state = 0, focus = 0;
bool answered = false;
std::string result;

std::span<const std::string_view> choices() { return state == 1 ? std::span<const std::string_view>(three) : std::span<const std::string_view>(two); }

Reply handle_key(const qubix::Key &key) {
    if (!key.down) return Reply::stay;
    if (qubix::is(key, QUBIX_KEY_ESC)) {
        // Esc first answers Cancel. Only a closed dialog lets Esc leave.
        if (answered) return Reply::leave;
        answered = true;
        result = "Cancelled: edits kept. Focus back on Editor.";
        return Reply::stay;
    }
    if (control::change_state(state, 3, key)) {
        focus = 0;
        answered = false;
        result.clear();
        return Reply::stay;
    }
    if (answered) {
        if (qubix::is(key, QUBIX_KEY_ENTER)) answered = false, result.clear();
        return Reply::stay;
    }
    if (!control::acts(key)) return Reply::stay;
    if (state == 2) {
        result = control::disabled_result;
        return Reply::stay;
    }
    // Z/C stays inside the dialog: it wraps instead of leaving.
    focus = control::cycle(focus, static_cast<int>(choices().size()), key);
    if (qubix::is(key, QUBIX_KEY_ENTER)) {
        answered = true;
        result = "Chose " + std::string(choices()[focus]);
    }
    return Reply::stay;
}

void render(qubix::Canvas &canvas, const qubix::Context &context) {
    const qubix::Theme &theme = *context.theme;
    canvas.text(ui::left, 50, "Editor: notes.txt (changed)", theme.text);
    if (!answered) {
        qubix::Rect rect{30, 62, 260, 60};
        canvas.fill(rect, theme.tile);
        canvas.stroke(rect, 1, theme.main);
        canvas.text(42, 70, "Discard your edits?", theme.name);
        int width = 236 / static_cast<int>(choices().size());
        for (int index = 0; index < static_cast<int>(choices().size()); index++) {
            qubix::Rect button{42 + index * width, 92, width - 6, 20};
            bool chosen = index == focus && state != 2;
            canvas.fill(button, chosen ? theme.main : theme.background);
            std::string_view choice = choices()[index];
            canvas.text(button.x + (button.w - qubix::text_width(choice)) / 2, 98, choice, chosen ? theme.text_on_main : theme.text);
        }
    }
    static constexpr qubix::Hint open[] = {{"z/c", "move"}, {"ent", "choose"}, {"esc", "cancel"}};
    static constexpr qubix::Hint closed[] = {{"ent", "ask again"}, {"esc", "back"}};
    control::frame(canvas, context, {"Dialog", states, state, result, answered ? std::span<const qubix::Hint>(closed) : std::span<const qubix::Hint>(open)});
}

constexpr std::string_view terms[] = {"Confirmation", "Focus trap", "modal", "question", "discard"};
} // namespace

extern constexpr Demo demo{
    .info = {
        .name = "Dialog",
        .category = Category::views,
        .terms = terms,
        .use = "A question that must be answered first, such as discarding edits.",
        .keys = "Z/C moves inside it, Enter chooses, Esc cancels. F/X: Normal, Three keys.",
        .result = "Focus cannot leave the dialog. Cancel keeps the edits.",
    },
    .file = "dialog",
    .handle_key = handle_key,
    .render = render,
};

} // namespace dialog
