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

/// What the guide shows. Keep each part to a sentence or two: the screen has eight lines.
struct Info {
    std::string_view name;
    Category category;
    /// Other words that find this demo in search, such as kit functions or other names.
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
    template <class T> static constexpr Demo of(About about) {
        Demo demo{.info = about.info, .file = about.file, .handle_key = Instance<T>::handle_key, .view = Instance<T>::view};
        if constexpr (requires(T &state) { state.tick(0u); }) {
            demo.tick_interval = Instance<T>::tick_interval;
            demo.tick = Instance<T>::tick;
        }
        return demo;
    }
};
