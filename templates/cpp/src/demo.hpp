// What a demo gives the catalogue: a description for its list and guide, and its functions.
#pragma once

#include "qubix.hpp"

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

struct Demo {
    Info info;
    /// The source, without folder and extension: "title_bar" is src/demos/title_bar.cpp.
    std::string_view file;
    /// Gets every key event, including releases.
    Reply (*handle_key)(const qubix::Key &key);
    void (*render)(qubix::Canvas &canvas, const qubix::Context &context);
    /// For animations: milliseconds until the next tick, or -1 while the demo rests.
    int32_t (*tick_interval)() = nullptr;
    void (*tick)(uint32_t elapsed_ms) = nullptr;
};
