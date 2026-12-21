// Movement keys, page turning and finding text, shared by the catalogue and the demos.
#include "ui.hpp"

#include <algorithm>
#include <cctype>

namespace ui {

std::optional<Direction> arrow(const qubix::Key &key) {
    switch (key.named) {
    case QUBIX_KEY_UP: return Direction::up;
    case QUBIX_KEY_DOWN: return Direction::down;
    case QUBIX_KEY_LEFT: return Direction::left;
    case QUBIX_KEY_RIGHT: return Direction::right;
    default: return std::nullopt;
    }
}

std::optional<Direction> direction(const qubix::Key &key) {
    if (key.ctrl || key.alt) return std::nullopt;
    if (!qubix::is_character(key)) return arrow(key);
    switch (key.character) {
    case 'f': return Direction::up;
    case 'x': return Direction::down;
    case 'z': return Direction::left;
    case 'c': return Direction::right;
    default: return std::nullopt;
    }
}

int turn_page(int index, Direction to, int count) {
    int page = index / per_page * per_page, column = index % columns, row = index % per_page / columns;
    int target = index;
    switch (to) {
    case Direction::up: target = page + column; break;
    case Direction::down: target = page + columns + column; break;
    case Direction::left: target = column > 0 ? index - 1 : page > 0 ? page - per_page + row * columns + columns - 1 : index; break;
    case Direction::right: target = column < columns - 1 ? index + 1 : page + per_page < count ? page + per_page + row * columns : index; break;
    }
    // A row or page that is shorter than the others ends at its last tile.
    if (target < count) return target;
    return target / per_page == index / per_page ? index : count - 1;
}

size_t find_ignore_case(std::string_view text, std::string_view part) {
    auto equal = [](char a, char b) { return std::tolower(static_cast<unsigned char>(a)) == std::tolower(static_cast<unsigned char>(b)); };
    auto at = std::search(text.begin(), text.end(), part.begin(), part.end(), equal);
    return at == text.end() && !part.empty() ? std::string_view::npos : static_cast<size_t>(at - text.begin());
}

bool move_by(qubix::ListState &list, std::ptrdiff_t steps, size_t count) {
    if (count == 0) return false;
    list.clamp(count);
    auto last = static_cast<std::ptrdiff_t>(count - 1);
    auto target = static_cast<size_t>(std::clamp(static_cast<std::ptrdiff_t>(list.selected) + steps, std::ptrdiff_t{0}, last));
    if (target == list.selected) return false;
    list.selected = target;
    list.top = list.first(count);
    return true;
}

} // namespace ui
