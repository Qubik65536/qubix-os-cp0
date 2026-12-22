// Alert: a notice that stays until dismissed, and says what to do next.
#include "../demo.hpp"
#include "../control.hpp"

#include <string_view>

namespace alert {
namespace {
using control::Control;

enum class State { normal, error, disabled };
constexpr std::string_view states[] = {"Normal", "Error", "Disabled"};

struct Alert {
    Control<State> control{states};
    bool shown = true;

    /// The guide picked another state.
    void state_changed() {
        shown = true;
    }

    Reply handle_key(const qubix::Key &key) {
        if (auto reply = control.handle_key(key)) return *reply;
        if (!qubix::is(key, QUBIX_KEY_ENTER) || control.refused()) return Reply::stay;
        shown = !shown;
        control.result = shown ? "" : "It's dismissed. Enter shows it again.";
        return Reply::stay;
    }

    void view(qubix::Ui &ui) const {
        bool failed = control.state() == State::error;
        auto notice = !shown ? ui.box() : ui.alert(
            failed ? "Could Not Save" : "Storage Almost Full",
            failed ? "Free 2 MB, then press Enter to retry." : "12 MB are left. Old recordings use most.",
            {.failed = failed}
        ).fill_width().disabled(control.disabled()).child(ui.text("Enter dismisses it."));
        control.view(ui, {{"Ent", "Dismiss"}}, notice);
    }
};

constexpr std::string_view api[] = {"ui.alert"};
constexpr std::string_view terms[] = {"warning", "error", "notice"};
} // namespace

extern constexpr Demo demo = Demo::of<Alert>({
    .info = {
        .name = "Alert",
        .category = Category::feedback,
        .kind = Kind::component,
        .api = api,
        .terms = terms,
        .use = "Something needs attention, such as a failed save.",
        .keys = "Enter dismisses or shows it.",
        .result = "The error says what to do to retry, not only what failed.",
    },
    .file = "alert",
});

} // namespace alert
