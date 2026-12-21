// Dialog: a question that keeps the focus until it is answered.
#include "../demo.hpp"
#include "../control.hpp"

#include <format>
#include <span>
#include <string>
#include <string_view>

namespace dialog {
namespace {
using control::Control;

enum class State { normal, three_keys, disabled };
constexpr std::string_view states[] = {"Normal", "Three keys", "Disabled"};
constexpr std::string_view two[] = {"Cancel", "Discard"};
constexpr std::string_view three[] = {"Cancel", "Save", "Discard"};
constexpr qubix::Hint answered_hints[] = {
    {"ent", "ask again"},
    {"esc", "back"},
};
constexpr qubix::Hint asking_hints[] = {
    {"z/c", "move"},
    {"ent", "choose"},
    {"esc", "cancel"},
};

struct Dialog {
    Control<State> control{states};
    qubix::TabsState focus;
    bool answered = false;
    std::string chosen;

    std::span<const std::string_view> answers() const {
        if (control.state() == State::three_keys) return three;
        return two;
    }

    /// The guide picked another state.
    void state_changed() {
        focus = {.disabled = control.disabled()};
        answered = false;
    }

    Reply handle_key(const qubix::Key &key) {
        if (!key.down) return Reply::stay;
        if (qubix::is(key, QUBIX_KEY_ESC)) {
            // Esc first answers Cancel. Only a closed dialog lets Esc leave.
            if (answered) return Reply::leave;
            answered = true;
            focus.selected = 0;
            control.result = "Cancelled: edits kept";
            return Reply::stay;
        }
        if (auto reply = control.handle_key(key)) return *reply;
        if (answered) {
            if (qubix::is(key, QUBIX_KEY_ENTER)) {
                answered = false;
                control.result = {};
            }
            return Reply::stay;
        }
        if (!control::acts(key) || control.refused()) return Reply::stay;
        // Z/C stays inside the dialog: it wraps instead of leaving.
        focus.handle_key(key, answers().size());
        if (qubix::is(key, QUBIX_KEY_ENTER)) {
            answered = true;
            chosen = std::format("Chose {}", answers()[focus.selected]);
            control.result = chosen;
        }
        return Reply::stay;
    }

    void view(qubix::Ui &ui) const {
        auto hints = answered ? std::span<const qubix::Hint>(answered_hints) : std::span<const qubix::Hint>(asking_hints);
        // The question covers the editor until it is answered. Then the focus is back on the
        // editor's file, which shows whether the edits were kept.
        if (!answered) ui.dialog("Discard your edits?", answers(), focus);
        bool discarded = answers()[focus.selected] == "Discard";
        auto editor = answered ? ui.list_row({.label = "notes.txt", .value = discarded ? "as saved" : "changed"}, true) : qubix::Element();
        control.view(ui, hints, ui.column().fill_width().fill_height().child(editor));
    }
};

constexpr std::string_view api[] = {"ui.dialog", "TabsState"};
constexpr std::string_view terms[] = {"Confirmation", "Focus trap", "modal", "question", "discard"};
} // namespace

extern constexpr Demo demo = Demo::of<Dialog>({
    .info = {
        .name = "Dialog",
        .category = Category::views,
        .kind = Kind::component,
        .api = api,
        .terms = terms,
        .use = "A question that must be answered first, such as discarding edits.",
        .keys = "Z/C moves inside it, Enter chooses, Esc cancels.",
        .result = "Cancel keeps the edits and the focus.",
    },
    .file = "dialog",
});

} // namespace dialog
