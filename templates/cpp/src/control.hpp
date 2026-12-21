// What the proposed controls share: states along the top that F/X steps through, a line for
// the result of the last action, and the hint bar. Control is that frame; the functions after
// it read the keys that change a control.
#pragma once

#include "demo.hpp"
#include "qubix.hpp"
#include "ui.hpp"

#include <algorithm>
#include <initializer_list>
#include <optional>
#include <span>
#include <string_view>

namespace control {

/// What a key does in the Disabled state, which every control has.
constexpr std::string_view disabled_result = "Disabled: no change";

/// The frame of a control demo: its states along the top, the control in the middle, the
/// result of the last key under it, and the hints. State lists the states, such as
/// enum class State { normal, mixed, disabled }, and names are what the strip shows. The one
/// called disabled refuses every key.
template <class State> struct Control {
    std::span<const std::string_view> names;
    qubix::TabsState states{.vertical = true};
    /// What the last key did, or why it did nothing.
    std::string_view result = {};
    /// The last key moved to another state, so a demo can reset what the state starts with.
    bool changed = false;

    State state() const { return static_cast<State>(states.selected); }
    bool disabled() const { return state() == State::disabled; }

    /// The keys every control shares: Esc leaves, and F/X moves to another state and clears
    /// the result. None when the key is the control's own.
    std::optional<Reply> handle_key(const qubix::Key &key) {
        changed = false;
        if (!key.down) return Reply::stay;
        // Moving and adjusting repeat while a key is held. Every other key acts once for each
        // press, so a held Enter checks a box once.
        if (key.repeat && !ui::direction(key)) return Reply::stay;
        if (qubix::is(key, QUBIX_KEY_ESC)) return Reply::leave;
        if (!states.handle_key(key, names.size())) return std::nullopt;
        result = {};
        changed = true;
        return Reply::stay;
    }

    /// In the Disabled state, says that the key changes nothing. Returns whether it did.
    bool refused() {
        if (disabled()) result = disabled_result;
        return disabled();
    }

    /// The screen: the control's own hints, then F/X and Fn+H while they fit. A control that
    /// fills the width, such as a list or a table, lines up with the states above it; a
    /// narrower one sits in the middle.
    void view(qubix::Ui &screen, std::span<const qubix::Hint> hints, qubix::Element control) const {
        screen.hints(hints);
        screen.hint("f/x", "state");
        screen.hint("fn+h", "help");
        screen.add(screen.tabs(states, names, {.style = qubix::TabStyle::segmented}),
                   screen.column().grow().center().child(control),
                   screen.text(result).color(qubix::Role::highlight).padding(qubix::Space::small));
    }
    void view(qubix::Ui &screen, std::initializer_list<qubix::Hint> hints, qubix::Element control) const {
        view(screen, std::span(hints.begin(), hints.size()), control);
    }
};

/// Z/C, or Fn with them, as -1 or +1. Anything else is 0.
inline int step(const qubix::Key &key) {
    auto to = ui::direction(key);
    if (to == ui::Direction::left) return -1;
    if (to == ui::Direction::right) return 1;
    return 0;
}

/// Whether a key would act on the control: Enter, Z or C.
inline bool acts(const qubix::Key &key) { return qubix::is(key, QUBIX_KEY_ENTER) || step(key) != 0; }

/// Moves an index by Z/C within count, wrapping at both ends.
inline size_t cycle(size_t index, size_t count, const qubix::Key &key) {
    switch (step(key)) {
    case -1: return (index + count - 1) % count;
    case 1: return (index + 1) % count;
    default: return index;
    }
}

/// Adds Z/C times amount to a value and keeps it within low and high.
inline int adjust(int value, int amount, int low, int high, const qubix::Key &key) {
    return std::clamp(value + step(key) * amount, low, high);
}

} // namespace control
