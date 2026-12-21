// Button: an action on Enter, a pressed state that stays, and a busy state that ignores repeats.
#include "../demo.hpp"
#include "../control.hpp"

#include <cstdint>
#include <format>
#include <string>
#include <string_view>

namespace button {
namespace {
using control::Control;

enum class State { normal, toggle, busy, disabled };
constexpr std::string_view states[] = {"Normal", "Toggle", "Busy", "Disabled"};

struct Button {
    Control<State> control{states};
    uint32_t saves = 0;
    bool pinned = false;
    /// The result line, such as "Saved 12 times".
    std::string printed;

    Reply handle_key(const qubix::Key &key) {
        if (auto reply = control.handle_key(key)) return *reply;
        if (!qubix::is(key, QUBIX_KEY_ENTER) || control.refused()) return Reply::stay;
        switch (control.state()) {
        case State::normal:
            saves++;
            printed = std::format("Saved {} time{}", saves, saves == 1 ? "" : "s");
            control.result = printed;
            break;
        case State::toggle:
            pinned = !pinned;
            control.result = pinned ? "Pinned" : "Unpinned";
            break;
        case State::busy: control.result = "Busy: Enter ignored, one save runs"; break;
        case State::disabled: break;
        }
        return Reply::stay;
    }

    void view(qubix::Ui &ui) const {
        State state = control.state();
        std::string_view label = state == State::toggle ? "Pin track" : state == State::busy ? "Saving..." : "Save draft";
        control.view(ui, {{"ent", "act"}}, ui.button(label, {
            // A toggle is filled while it is pressed.
            .primary = state != State::toggle || pinned,
            .disabled = state == State::busy || state == State::disabled,
        }));
    }
};

constexpr std::string_view api[] = {"ui.button"};
constexpr std::string_view terms[] = {"Toggle", "pressed", "busy", "action"};
} // namespace

extern constexpr Demo demo = Demo::of<Button>({
    .info = {
        .name = "Button",
        .category = Category::actions,
        .kind = Kind::component,
        .api = api,
        .terms = terms,
        .use = "One action, such as Save. A toggle keeps its pressed state.",
        .keys = "Enter acts.",
        .result = "Busy ignores a second Enter, so only one save runs.",
    },
    .file = "button",
});

} // namespace button
