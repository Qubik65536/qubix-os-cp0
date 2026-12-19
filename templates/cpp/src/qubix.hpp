// A thin C++ layer over the kit's C interface: string views, a canvas class and key helpers.
#pragma once

#include <qubix.h>

#include <array>
#include <cstdint>
#include <span>
#include <string_view>

namespace qubix {

using Color = qubix_color;
using Rect = qubix_rect;
using Theme = qubix_theme;
using Context = qubix_context;
using Key = qubix_key;
using Status = qubix_status;

enum class Font : uint32_t { small = QUBIX_FONT_SMALL, mono = QUBIX_FONT_MONO, clock = QUBIX_FONT_CLOCK };

constexpr int width = 320;
constexpr int height = 170;
constexpr int none = QUBIX_ICON_NONE;

struct Hint {
    std::string_view key;
    std::string_view action;
};

inline bool is(const Key &key, uint32_t named) { return key.named == named; }
inline bool is_character(const Key &key) { return key.named == QUBIX_KEY_CHARACTER; }

inline int text_width(std::string_view text, Font font = Font::mono) {
    return qubix_text_width(static_cast<uint32_t>(font), text.size());
}

class Canvas {
  public:
    explicit Canvas(qubix_canvas *raw) : raw_(raw) {}

    void fill(Rect rect, Color color) { qubix_fill(raw_, rect, color); }
    void stroke(Rect rect, int thickness, Color color) { qubix_stroke(raw_, rect, thickness, color); }
    void corners(Rect rect, int length, Color color) { qubix_stroke_corners(raw_, rect, length, color); }
    /// A convex polygon, given as x and y pairs.
    void polygon(std::span<const float> xy, Color color) { qubix_fill_polygon(raw_, xy.data(), xy.size() / 2, color); }
    unsigned scale() const { return qubix_canvas_scale(raw_); }
    /// An image of RGB triples, one for each logical pixel of rect, row by row.
    void image(Rect rect, std::span<const uint8_t> rgb) {
        if (rgb.size() >= static_cast<size_t>(rect.w) * static_cast<size_t>(rect.h) * 3) qubix_image(raw_, rect, rgb.data());
    }

    void text(int x, int y, std::string_view text, Color color, Font font = Font::mono) {
        qubix_text(raw_, static_cast<uint32_t>(font), x, y, text.data(), text.size(), color);
    }
    void text_right(int right, int y, std::string_view text, Color color, Font font = Font::mono) {
        this->text(right - text_width(text, font), y, text, color, font);
    }
    void icon(int index, int x, int y, Color color) { qubix_icon(raw_, index, x, y, color); }

    void background() { qubix_background(raw_); }
    void wallpaper(Rect area) { qubix_wallpaper(raw_, area); }
    void title_bar(std::string_view title) { qubix_title_bar(raw_, title.data(), title.size()); }
    void title_bar(std::string_view title, const Status &status) {
        qubix_title_bar_status(raw_, title.data(), title.size(), &status);
    }
    void hint_bar(std::span<const Hint> hints, uint32_t pages = 0, uint32_t page = 0) {
        std::array<qubix_hint, 8> converted{};
        size_t count = hints.size() < converted.size() ? hints.size() : converted.size();
        for (size_t index = 0; index < count; index++)
            converted[index] = {hints[index].key.data(), hints[index].key.size(), hints[index].action.data(), hints[index].action.size()};
        qubix_hint_bar(raw_, converted.data(), count, pages, page);
    }
    void tile(Rect rect, int icon, std::string_view name, bool selected) {
        qubix_tile(raw_, rect, icon, name.data(), name.size(), selected);
    }
    void list_item(Rect rect, int icon, std::string_view name, bool selected) {
        qubix_list_item(raw_, rect, icon, name.data(), name.size(), selected);
    }
    void text_field(Rect rect, std::string_view prompt, std::string_view text) {
        qubix_text_field(raw_, rect, prompt.data(), prompt.size(), text.data(), text.size());
    }

  private:
    qubix_canvas *raw_;
};

} // namespace qubix
