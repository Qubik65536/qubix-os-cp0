// What a demo gives the catalogue: a description for its list and guide, and its functions.
#pragma once

#include "qubix.hpp"

#include <cstdint>
#include <optional>
#include <span>
#include <string_view>

/// Where a demo is listed. The kit's examples fill the first page, the proposed controls the second.
enum class Category { widgets, input, drawing, style, runtime, recipes, actions, fields, navigation, feedback, views, data };
constexpr int category_count = 12;

std::string_view title(Category category);
int icon(Category category);

/// What a demo is, which says what a developer takes from it. The guide shows it above the
/// source.
enum class Kind {
    /// The kit draws it, and the demo gives it values and keys.
    component,
    /// The kit does the work, such as reading keys or drawing pixels, and the demo shows it.
    helper,
    /// The demo builds it from simpler parts of the kit: copy its file and change it.
    recipe,
    /// The demo pretends the effect, such as a copy that goes nowhere, to show how it would look.
    simulation,
};

constexpr std::string_view label(Kind kind) {
    switch (kind) {
    case Kind::component: return "Kit component";
    case Kind::helper: return "Kit helper";
    case Kind::recipe: return "Recipe: built in this file";
    case Kind::simulation: return "Simulation: the effect is pretend";
    }
    return {};
}

/// What the guide shows. Keep each part to a sentence or two: the screen has eight lines.
struct Info {
    std::string_view name;
    Category category;
    Kind kind;
    /// The public names of the kit that the demo uses, as Zig spells them, such as ListState
    /// and ui.list, so that a name finds the same demo in every language. Search finds them in
    /// any spelling: list_window finds listWindow.
    std::span<const std::string_view> api;
    /// Other words that find this demo in search, such as other names for it.
    std::span<const std::string_view> terms;
    std::string_view use;
    std::string_view keys;
    std::string_view result;
};

/// After a key: keep the demo open, or go back to the list.
enum class Reply { stay, leave };

/// What a demo written as a struct says about itself: see Demo::of.
struct About {
    Info info;
    std::string_view file;
};

/// The one state of a demo written as a struct, made when it is first used, and its
/// functions as the catalogue calls them.
template <class T> struct Instance {
    static T &state() {
        static T value;
        return value;
    }
    static Reply handle_key(const qubix::Key &key) { return state().handle_key(key); }
    static void view(qubix::Ui &ui) { state().view(ui); }
    static int32_t tick_interval() { return state().tick_interval().value_or(-1); }
    static void tick(uint32_t elapsed_ms) { state().tick(elapsed_ms); }
    static void reset() { state() = T{}; }
    static std::span<const std::string_view> states() { return state().control.names; }
    static size_t current() { return state().control.index(); }
    static void pick(size_t index) {
        state().control.select(index);
        if constexpr (requires(T &value) { value.state_changed(); }) state().state_changed();
    }
};

struct Demo {
    Info info;
    /// The source, without folder and extension: "title_bar" is src/demos/title_bar.cpp.
    std::string_view file;
    /// Gets every key event, including releases.
    Reply (*handle_key)(const qubix::Key &key);
    /// Builds the screen with the Ui. The title is the demo's name unless it sets another.
    void (*view)(qubix::Ui &ui);
    /// For animations: milliseconds until the next tick, or -1 while the demo rests.
    int32_t (*tick_interval)() = nullptr;
    void (*tick)(uint32_t elapsed_ms) = nullptr;
    /// Back to how the demo starts, for a run that must start the same each time.
    void (*reset)() = nullptr;
    /// The states of a control demo, which its guide picks: their names, the one shown, and a
    /// change of it. Null for other demos.
    std::span<const std::string_view> (*states)() = nullptr;
    size_t (*state)() = nullptr;
    void (*pick)(size_t index) = nullptr;

    /// A demo written as a struct whose members are its state, with
    ///
    ///     Reply handle_key(const qubix::Key &key);
    ///     void view(qubix::Ui &ui) const;
    ///
    /// and, if it animates,
    ///
    ///     std::optional<uint32_t> tick_interval() const; // none while it rests
    ///     void tick(uint32_t elapsed_ms);
    ///
    /// The catalogue keeps one of each, so a demo keeps its state while you look elsewhere.
    ///
    /// A control demo has a member control (see control.hpp), whose states its guide picks.
    /// After a pick the catalogue calls void state_changed() if the demo has one, to set what
    /// the new state starts with.
    template <class T> static constexpr Demo of(About about) {
        Demo demo{.info = about.info, .file = about.file, .handle_key = Instance<T>::handle_key, .view = Instance<T>::view, .reset = Instance<T>::reset};
        if constexpr (requires(T &state) { state.tick(0u); }) {
            demo.tick_interval = Instance<T>::tick_interval;
            demo.tick = Instance<T>::tick;
        }
        if constexpr (requires(T &state) { state.control.select(0u); }) {
            demo.states = Instance<T>::states;
            demo.state = Instance<T>::current;
            demo.pick = Instance<T>::pick;
        }
        return demo;
    }
};
