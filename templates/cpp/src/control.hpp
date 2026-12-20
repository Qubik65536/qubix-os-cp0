// What the proposed controls share: states along the top that F/X steps through, a line for
// the result of the last action, and the hint bar. Control is the frame for demos written as
// a struct with a view; the functions after it are for those that draw by hand.
#pragma once

#include "demo.hpp"
#include "qubix.hpp"
#include "ui.hpp"

#include <algorithm>
#include <array>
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

    State state() const { return static_cast<State>(states.selected); }
    bool disabled() const { return state() == State::disabled; }

    /// The keys every control shares: Esc leaves, and F/X moves to another state and clears
    /// the result. None when the key is the control's own.
    std::optional<Reply> handle_key(const qubix::Key &key) {
        if (!key.down) return Reply::stay;
        if (qubix::is(key, QUBIX_KEY_ESC)) return Reply::leave;
        if (!states.handle_key(key, names.size())) return std::nullopt;
        result = {};
        return Reply::stay;
    }

    /// In the Disabled state, says that the key changes nothing. Returns whether it did.
    bool refused() {
        if (disabled()) result = disabled_result;
        return disabled();
    }

    /// The screen: the control's own hints, then F/X and Fn+H while they fit.
    void view(qubix::Ui &screen, std::initializer_list<qubix::Hint> hints, qubix::Element control) const {
        screen.hints(hints);
        screen.hint("f/x", "state");
        screen.hint("fn+h", "help");
        screen.add(screen.tabs(states, names, {.style = qubix::TabStyle::segmented}),
                   screen.column().grow().center().padding(qubix::Space::none, qubix::Space::large).child(control),
                   screen.text(result).color(qubix::Role::highlight).padding(qubix::Space::small));
    }
};

/// F/X, or Fn with them, moves to the previous or next state. Returns whether it did.
inline bool change_state(int &state, int count, const qubix::Key &key) {
    auto to = ui::direction(key);
    if (!to || (*to != ui::Direction::up && *to != ui::Direction::down)) return false;
    state = (state + (*to == ui::Direction::up ? count - 1 : 1)) % count;
    return true;
}

/// Z/C, or Fn with them, as -1 or +1. Anything else is 0.
inline int step(const qubix::Key &key) {
    auto to = ui::direction(key);
    if (to == ui::Direction::left) return -1;
    if (to == ui::Direction::right) return 1;
    return 0;
}

inline bool acts(const qubix::Key &key) { return qubix::is(key, QUBIX_KEY_ENTER) || step(key) != 0; }

inline int cycle(int index, int count, const qubix::Key &key) { return (index + step(key) + count) % count; }

inline int adjust(int value, int amount, int low, int high, const qubix::Key &key) {
    return std::clamp(value + step(key) * amount, low, high);
}

/// The width that the hint bar uses for some hints.
inline int hint_width(std::span<const qubix::Hint> hints) {
    int width = 4;
    for (const qubix::Hint &hint : hints) width += qubix::text_width(hint.key) + 8 + 5 + qubix::text_width(hint.action) + 10;
    return width;
}

struct Screen {
    std::string_view title;
    std::span<const std::string_view> states;
    int state;
    std::string_view result;
    /// The control's own keys. F/X for the state and Fn+H for the guide are added while they fit.
    std::span<const qubix::Hint> hints;
};

/// Draws everything around the control: its title, states, result and hints.
inline void frame(qubix::Canvas &canvas, const qubix::Context &context, const Screen &screen) {
    const qubix::Theme &theme = *context.theme;
    int width = 312 / static_cast<int>(screen.states.size());
    for (int index = 0; index < static_cast<int>(screen.states.size()); index++) {
        qubix::Rect rect{4 + index * width, 22, width - 3, 18};
        bool chosen = index == screen.state;
        if (chosen) canvas.fill(rect, theme.main);
        else canvas.corners(rect, 4, theme.main);
        std::string_view name = screen.states[index];
        canvas.text(rect.x + (rect.w - qubix::text_width(name)) / 2, rect.y + 5, name, chosen ? theme.text_on_main : theme.text);
    }
    canvas.text(ui::left, 136, screen.result, theme.highlight);
    canvas.title_bar(ui::lower(screen.title));
    std::array<qubix::Hint, 5> hints{};
    size_t count = std::min<size_t>(screen.hints.size(), 3);
    std::copy_n(screen.hints.begin(), count, hints.begin());
    for (qubix::Hint extra : {qubix::Hint{"f/x", "state"}, qubix::Hint{"fn+h", "help"}}) {
        hints[count] = extra;
        if (hint_width(std::span(hints.data(), count + 1)) > qubix::width) break;
        count++;
    }
    canvas.hint_bar(std::span(hints.data(), count));
}

/// A labelled box for buttons and fields, centred across the screen.
inline void box(qubix::Canvas &canvas, const qubix::Theme &theme, int y, int width, std::string_view label, bool filled, bool muted) {
    qubix::Rect rect{160 - width / 2, y, width, 24};
    canvas.fill(rect, filled && !muted ? theme.main : theme.tile);
    canvas.corners(rect, 4, muted ? theme.wallpaper : theme.highlight);
    qubix::Color color = muted ? theme.wallpaper : filled ? theme.text_on_main : theme.name;
    canvas.text(rect.x + (width - qubix::text_width(label)) / 2, y + 8, label, color);
}


} // namespace control
