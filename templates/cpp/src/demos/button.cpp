// Button: an action on Enter that takes a while, and a toggle that stays pressed.
#include "../demo.hpp"
#include "../control.hpp"

#include <cstdint>
#include <format>
#include <limits>
#include <optional>
#include <string>
#include <string_view>

namespace button {
namespace {
using control::Control;
using qubix::Role;
using qubix::Space;

enum class State { normal, toggle, disabled };
constexpr std::string_view states[] = {"Normal", "Toggle", "Disabled"};
/// How long a save takes, in milliseconds, and how often the spinner moves meanwhile.
constexpr uint32_t save_ms = 1500;
constexpr uint32_t tick_ms = 100;

struct Button {
    Control<State> control{states};
    /// Saves started since the demo opened: a second Enter during a save starts none.
    uint32_t started = 0;
    /// Milliseconds into the save that runs, or none while no save runs.
    std::optional<uint32_t> saving;
    bool pinned = false;
    /// The result line, such as "Saved: 2 started".
    std::string printed;

    Reply handle_key(const qubix::Key &key) {
        if (auto reply = control.handle_key(key)) return *reply;
        if (!qubix::is(key, QUBIX_KEY_ENTER) || control.refused()) return Reply::stay;
        if (control.state() == State::toggle) {
            pinned = !pinned;
            control.result = pinned ? "Pinned" : "Unpinned";
        } else if (saving) {
            control.result = "Busy: Enter ignored";
        } else {
            saving = 0;
            started++;
            printed = std::format("Save {} started", started);
            control.result = printed;
        }
        return Reply::stay;
    }

    /// Only a save that runs asks for time.
    std::optional<uint32_t> tick_interval() const {
        if (!saving) return std::nullopt;
        return tick_ms;
    }

    void tick(uint32_t elapsed_ms) {
        if (!saving) return;
        uint32_t so_far = elapsed_ms > std::numeric_limits<uint32_t>::max() - *saving ? std::numeric_limits<uint32_t>::max() : *saving + elapsed_ms;
        if (so_far < save_ms) {
            saving = so_far;
            return;
        }
        saving.reset();
        printed = std::format("Saved: {} started", started);
        control.result = printed;
    }

    void view(qubix::Ui &ui) const {
        if (control.state() == State::toggle) {
            // Pressed shows in the label and the line under it, apart from the button's emphasis.
            control.view(ui, {{"ent", pinned ? "unpin" : "pin"}}, ui.column().gap(Space::medium).alignment(qubix::Align::center).children(
                ui.button(pinned ? "Pinned" : "Pin track"),
                ui.text(pinned ? "pressed" : "not pressed").color(Role::name)));
            return;
        }
        static constexpr qubix::Hint save[] = {{"ent", "save"}};
        float angle = static_cast<float>(saving.value_or(0)) / 1000.0f * 6.0f;
        control.view(ui, saving ? std::span<const qubix::Hint>() : std::span<const qubix::Hint>(save), ui.row().gap(Space::medium).alignment(qubix::Align::center).children(
            ui.button(saving ? "Saving..." : "Save draft", {.primary = true, .disabled = saving || control.disabled()}),
            saving ? ui.spinner(angle, true) : qubix::Element()));
    }
};

constexpr std::string_view api[] = {"ui.button", "ui.spinner", "tickInterval"};
constexpr std::string_view terms[] = {"Toggle", "pressed", "busy", "action"};
} // namespace

extern constexpr Demo demo = Demo::of<Button>({
    .info = {
        .name = "Button",
        .category = Category::actions,
        .kind = Kind::component,
        .api = api,
        .terms = terms,
        .use = "An action, such as Save, or a toggle.",
        .keys = "Enter saves; press it again while it saves.",
        .result = "One save runs at a time, and the count says how many started.",
    },
    .file = "button",
});

} // namespace button
