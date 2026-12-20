// Pieces that the catalogue and the demos share: movement keys, page turning and text layout.
#pragma once

#include "qubix.hpp"

#include <optional>
#include <string>
#include <string_view>

namespace ui {

enum class Direction { up, down, left, right };

/// The device has no arrow keys. They are printed on F, X, Z and C, and Fn gives the arrows.
std::optional<Direction> direction(const qubix::Key &key);
/// Only the arrows, for screens where plain letters type.
std::optional<Direction> arrow(const qubix::Key &key);

constexpr int columns = 3;
constexpr int per_page = 6;

/// Moves on pages of six tiles as Home does: stop at the top and bottom, turn at the sides.
int turn_page(int index, Direction to, int count);
qubix::Rect tile_rect(int slot);

constexpr int left = 10;
constexpr int line_height = 13;

/// How many lines paragraph needs for a text.
int line_count(std::string_view text);
/// Draws text in lines of whole words. Returns the y below the last line.
int paragraph(qubix::Canvas &canvas, int y, std::string_view text, qubix::Color color);
/// A label and its value on one line of a readout.
void readout(qubix::Canvas &canvas, const qubix::Theme &theme, int index, std::string_view label, std::string_view value);
/// Text from a printf pattern, for numbers in labels.
std::string format(const char *pattern, ...) __attribute__((format(printf, 1, 2)));
/// Text for the title bar, which shows names in lowercase.
std::string lower(std::string_view text);
/// Where part first occurs in text, letters compared without case, or npos.
size_t find_ignore_case(std::string_view text, std::string_view part);

} // namespace ui
