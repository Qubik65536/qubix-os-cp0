// What the components share: states along the top, which the guide picks, a line for
// the result of the last action, and the hint bar. Control is that frame; the functions after
// it read the keys that change a control. The demo keeps every key but Esc, so F/X can move
// through a menu and letters can type into a field.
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
constexpr std::string_view disabled_result = "It's disabled, so nothing changes.";

/// The frame of a control demo: its states along the top, the control in the middle, the
/// result of the last key under it, and the hints. State lists the states, such as
/// enum class State { normal, mixed, disabled }, and names are what the strip shows. The one
/// called disabled refuses every key. The guide picks the state (see Demo::of).
template <class State> struct Control {
    std::span<const std::string_view> names;
    qubix::TabsState states{};
    /// What the last key did, or why it did nothing.
    std::string_view result = {};

    State state() const { return static_cast<State>(states.selected); }
    size_t index() const { return states.selected; }
    bool disabled() const { return state() == State::disabled; }

    /// Moves to another state, as the guide does, and clears the result.
    void select(size_t to) {
        states.selected = std::min(to, names.size() - 1);
        result = {};
    }

    /// The keys every control shares: Esc leaves. None when the key is the control's own.
    std::optional<Reply> handle_key(const qubix::Key &key) const {
        if (!key.down) return Reply::stay;
        // Moving and adjusting repeat while a key is held. Every other key acts once for each
        // press, so a held Enter checks a box once.
        if (key.repeat && !ui::direction(key)) return Reply::stay;
        if (qubix::is(key, QUBIX_KEY_ESC)) return Reply::leave;
        return std::nullopt;
    }

    /// In the Disabled state, says that the key changes nothing. Returns whether it did.
    bool refused() {
        if (disabled()) result = disabled_result;
        return disabled();
    }

    /// The screen: the control's own hints, then Fn+H while it fits. A control that fills the
    /// width, such as a list or a table, lines up with the states above it; a narrower one
    /// sits in the middle.
    void view(qubix::Ui &screen, std::span<const qubix::Hint> hints, qubix::Element control) const {
        frame(screen, hints, control, false);
    }
    void view(qubix::Ui &screen, std::initializer_list<qubix::Hint> hints, qubix::Element control) const {
        view(screen, std::span(hints.begin(), hints.size()), control);
    }
    /// The same screen for a control whose layer covers the top of the content, as a
    /// notification does: the layer's room stays clear, and the states go to the bottom.
    void view_states_below(qubix::Ui &screen, std::initializer_list<qubix::Hint> hints, qubix::Element control) const {
        frame(screen, std::span(hints.begin(), hints.size()), control, true);
    }

  private:
    /// The control's own hints, then Fn+H while it fits, and the parts of the screen: the
    /// states above the control, or at the bottom under a room kept clear at the top.
    void frame(qubix::Ui &screen, std::span<const qubix::Hint> hints, qubix::Element control, bool states_below) const {
        screen.hints(hints);
        screen.hint("Fn+H", "State");
        qubix::Element strip = screen.tabs(states, names, {.style = qubix::TabStyle::segmented});
        qubix::Element body = screen.column().grow().center().child(control);
        qubix::Element shown = screen.text(result).color(qubix::Role::highlight).padding(qubix::Space::small);
        if (states_below) screen.add(screen.column().height(qubix::compact_height), body, shown, strip);
        else screen.add(strip, body, shown);
    }
};

/// Z/C, or Fn with them, as -1 or +1. Anything else is 0.
inline int step(const qubix::Key &key) {
    auto to = ui::direction(key);
    if (to == ui::Direction::left) return -1;
    if (to == ui::Direction::right) return 1;
    return 0;
}

/// F/X, or Fn with them, as -1 or +1: a move up or down a column of choices. Anything else
/// is 0.
inline int row_step(const qubix::Key &key) {
    auto to = ui::direction(key);
    if (to == ui::Direction::up) return -1;
    if (to == ui::Direction::down) return 1;
    return 0;
}

/// Whether a key would act on the control: Enter, Z or C.
inline bool acts(const qubix::Key &key) { return qubix::is(key, QUBIX_KEY_ENTER) || step(key) != 0; }

/// Whether a key would act on a column of choices: Enter, F or X.
inline bool acts_on_rows(const qubix::Key &key) { return qubix::is(key, QUBIX_KEY_ENTER) || row_step(key) != 0; }

namespace detail {
/// An index moved by one within count, wrapping at both ends.
inline size_t wrapped(size_t index, size_t count, int by) {
    switch (by) {
    case -1: return (index + count - 1) % count;
    case 1: return (index + 1) % count;
    default: return index;
    }
}
} // namespace detail

/// Moves an index by Z/C within count, wrapping at both ends.
inline size_t cycle(size_t index, size_t count, const qubix::Key &key) { return detail::wrapped(index, count, step(key)); }

/// Moves an index by F/X within count, wrapping at both ends, for rows down the screen.
inline size_t cycle_rows(size_t index, size_t count, const qubix::Key &key) { return detail::wrapped(index, count, row_step(key)); }

/// Adds Z/C times amount to a value and keeps it within low and high.
inline int adjust(int value, int amount, int low, int high, const qubix::Key &key) {
    return std::clamp(value + step(key) * amount, low, high);
}

} // namespace control
