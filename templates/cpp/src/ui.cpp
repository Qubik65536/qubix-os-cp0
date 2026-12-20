// Movement keys, page turning and text layout, shared by the catalogue and the demos.
#include "ui.hpp"

#include <algorithm>
#include <cctype>
#include <cstdarg>
#include <cstdio>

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

qubix::Rect tile_rect(int slot) { return {4 + slot % columns * 105, 22 + slot / columns * 66, 102, 62}; }

constexpr size_t line_length = 37;

/// Where the first line of a text ends: at the last space that fits, or at the edge.
static size_t line_end(std::string_view text) {
    if (text.size() <= line_length) return text.size();
    size_t space = text.substr(0, line_length + 1).rfind(' ');
    return space == std::string_view::npos || space == 0 ? line_length : space;
}

static std::string_view rest_after(std::string_view text, size_t end) {
    text.remove_prefix(end);
    while (!text.empty() && text.front() == ' ') text.remove_prefix(1);
    return text;
}

int line_count(std::string_view text) {
    int count = 0;
    for (; !text.empty(); count++) text = rest_after(text, line_end(text));
    return count;
}

int paragraph(qubix::Canvas &canvas, int y, std::string_view text, qubix::Color color) {
    for (; !text.empty(); y += line_height) {
        size_t end = line_end(text);
        canvas.text(left, y, text.substr(0, end), color);
        text = rest_after(text, end);
    }
    return y;
}

void readout(qubix::Canvas &canvas, const qubix::Theme &theme, int index, std::string_view label, std::string_view value) {
    int y = 50 + index * 18;
    canvas.text(left, y, label, theme.text);
    canvas.text(left + 13 * qubix::text_width("x"), y, value, theme.name);
}

std::string format(const char *pattern, ...) {
    char buffer[128];
    va_list arguments;
    va_start(arguments, pattern);
    int length = std::vsnprintf(buffer, sizeof buffer, pattern, arguments);
    va_end(arguments);
    return std::string(buffer, static_cast<size_t>(std::clamp(length, 0, static_cast<int>(sizeof buffer) - 1)));
}

size_t find_ignore_case(std::string_view text, std::string_view part) {
    auto equal = [](char a, char b) { return std::tolower(static_cast<unsigned char>(a)) == std::tolower(static_cast<unsigned char>(b)); };
    auto at = std::search(text.begin(), text.end(), part.begin(), part.end(), equal);
    return at == text.end() && !part.empty() ? std::string_view::npos : static_cast<size_t>(at - text.begin());
}

std::string lower(std::string_view text) {
    std::string result(text);
    for (char &character : result) character = static_cast<char>(std::tolower(static_cast<unsigned char>(character)));
    return result;
}

} // namespace ui
