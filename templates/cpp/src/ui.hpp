// Pieces that the catalogue and the demos share: movement keys, page turning and finding text.
#pragma once

#include "qubix.hpp"

#include <cstddef>
#include <optional>
#include <string_view>

namespace ui {

enum class Direction { up, down, left, right };

/// The device has no arrow keys. They are printed on F, X, Z and C, and Fn gives the arrows.
/// With Ctrl or Alt a key is a shortcut, never a move: Ctrl+C leaves a slider alone.
std::optional<Direction> direction(const qubix::Key &key);
/// Only the arrows, for screens where plain letters type.
std::optional<Direction> arrow(const qubix::Key &key);

constexpr int columns = 3;
constexpr int per_page = 6;

/// Moves on pages of six tiles as Home does: stop at the top and bottom, turn at the sides.
int turn_page(int index, Direction to, int count);

/// Where part first occurs in text, letters compared without case, or npos.
size_t find_ignore_case(std::string_view text, std::string_view part);

/// Moves the selection of a list of count rows by a number of rows, such as a page of them,
/// stopping at the first and the last row, as the kit's ListState.moveBy, which the C++
/// binding doesn't have yet. Returns whether it moved.
bool move_by(qubix::ListState &list, std::ptrdiff_t steps, size_t count);

} // namespace ui
