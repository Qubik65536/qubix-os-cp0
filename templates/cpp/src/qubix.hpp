// A thin C++ layer over the kit's C interface: string views, a canvas class and key helpers.
#pragma once

#include <qubix.h>

#include <array>
#include <cstdint>
#include <span>
#include <string>
#include <string_view>
#include <vector>

namespace qubix {

using Color = qubix_color;
using Rect = qubix_rect;
using Theme = qubix_theme;
using Context = qubix_context;
using Key = qubix_key;
using Status = qubix_status;
using Date = qubix_date;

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

/// Chinese characters take two cells.
inline int text_width(std::string_view text, Font font = Font::mono) {
    return qubix_text_measure(static_cast<uint32_t>(font), text.data(), text.size());
}
inline int text_height(Font font = Font::mono) { return qubix_text_height(static_cast<uint32_t>(font)); }

/// Whether a point is inside: the left and top edges are, the right and bottom ones are not.
inline bool contains(Rect rect, int x, int y) { return x >= rect.x && y >= rect.y && x < rect.x + rect.w && y < rect.y + rect.h; }

/// The name of a key without a character, such as "enter" or "pgup".
inline std::string_view key_name(const Key &key) {
    // Index 0 is a character, which has no name.
    static constexpr std::string_view names[] = {
        "",       "enter",    "esc",        "tab",  "space",    "backspace", "delete", "insert", "up",  "down",
        "left",   "right",    "home",       "end",  "pgup",     "pgdn",      "help",   "mute",   "quieter", "louder",
        "darker", "brighter", "screenshot", "play", "previous", "next",      "f1",     "f2",     "f3",  "f4",
        "f5",     "f6",       "f7",         "f8",   "f9",       "f10",       "f11",    "f12"};
    return key.named < std::size(names) ? names[key.named] : "";
}

inline int icon_count() { return static_cast<int>(qubix_icon_count()); }
inline std::string_view icon_name(int icon) {
    size_t length = 0;
    const char *name = qubix_icon_name(icon, &length);
    return {name, length};
}

/// The themes that come with the system.
inline int theme_count() { return static_cast<int>(qubix_theme_count()); }
inline std::string_view theme_name(int index) {
    size_t length = 0;
    const char *name = qubix_theme_name(static_cast<uint32_t>(index), &length);
    return {name, length};
}
inline Theme builtin_theme(int index) {
    Theme theme{};
    qubix_theme_builtin(static_cast<uint32_t>(index), &theme);
    return theme;
}

/// A theme file read: the theme, or the name of its mistake, such as "MissingRole".
struct ParsedTheme {
    bool ok;
    Theme theme;
    std::string_view error;
};
inline ParsedTheme parse_theme(std::string_view source) {
    ParsedTheme parsed{};
    const char *error = nullptr;
    size_t length = 0;
    parsed.ok = qubix_theme_parse(source.data(), source.size(), &parsed.theme, &error, &length);
    if (!parsed.ok) parsed.error = {error, length};
    return parsed;
}

/// days after Jan 1, 1970.
inline Date date_from_days(uint32_t days) { return qubix_date_from_days(days); }
inline std::string_view weekday(Date date) {
    size_t length = 0;
    const char *name = qubix_date_weekday(date, &length);
    return {name, length};
}
/// The date as dates are written everywhere, such as "Dec 18, 2026".
inline std::string print(Date date) {
    char buffer[12];
    return std::string(buffer, qubix_date_print(date, buffer));
}

/// What a text field did with a key. The app acts on the keys it ignored.
enum class FieldOutcome : uint32_t { ignored = QUBIX_FIELD_IGNORED, used = QUBIX_FIELD_USED, changed = QUBIX_FIELD_CHANGED };

/// A text field with English and Pinyin input, kept by the kit: Ctrl+Space switches. Pass it
/// every key, releases too. It closes when it goes out of scope.
class Field {
  public:
    /// A field for at most limit bytes of UTF-8. ok() is false when eight are open.
    explicit Field(size_t limit, bool wrap = false) : id_(qubix_field_open(limit, wrap)) {}
    ~Field() { qubix_field_close(id_); }
    Field(const Field &) = delete;
    Field &operator=(const Field &) = delete;

    bool ok() const { return id_ >= 0; }
    int32_t id() const { return id_; }
    FieldOutcome key(const Key &key) { return static_cast<FieldOutcome>(qubix_field_key(id_, key)); }
    std::string_view text() const {
        size_t length = 0;
        const char *text = qubix_field_text(id_, &length);
        return {text, length};
    }
    void set_text(std::string_view text) { qubix_field_set_text(id_, text.data(), text.size()); }
    /// Whether a word is being spelled in Pinyin.
    bool composing() const { return qubix_field_composing(id_); }
    /// Drops a word being spelled, when the field loses focus.
    void leave() { qubix_field_leave(id_); }
    /// "EN" or "CN", for the title.
    std::string_view label() const {
        size_t length = 0;
        const char *label = qubix_field_label(id_, &length);
        return {label, length};
    }
    /// The hints while a word is spelled; none for the app's own.
    std::vector<Hint> hints() const {
        std::array<qubix_hint, 4> raw{};
        size_t count = qubix_field_hints(id_, raw.data(), raw.size());
        std::vector<Hint> hints;
        for (size_t index = 0; index < count; index++)
            hints.push_back({{raw[index].key, raw[index].key_length}, {raw[index].action, raw[index].action_length}});
        return hints;
    }

  private:
    int32_t id_;
};

class Canvas {
  public:
    explicit Canvas(qubix_canvas *raw) : raw_(raw) {}

    void fill(Rect rect, Color color) { qubix_fill(raw_, rect, color); }
    void stroke(Rect rect, int thickness, Color color) { qubix_stroke(raw_, rect, thickness, color); }
    void corners(Rect rect, int length, Color color) { qubix_stroke_corners(raw_, rect, length, color); }
    /// A convex polygon, given as x and y pairs.
    void polygon(std::span<const float> xy, Color color) { qubix_fill_polygon(raw_, xy.data(), xy.size() / 2, color); }
    unsigned scale() const { return qubix_canvas_scale(raw_); }
    /// The bytes of one frame in RGB565 at the current scale.
    size_t frame_size() const { return qubix_frame_size(raw_); }
    void clear(Color color) { qubix_clear(raw_, color); }
    /// Mixes color into one real pixel, not a logical one: alpha 0 leaves it, 255 replaces it.
    void blend_pixel(int x, int y, Color color, uint8_t alpha) { qubix_blend_pixel(raw_, x, y, color, alpha); }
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
    void dots() { qubix_dots(raw_); }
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
    /// A field with its text, and the candidates of a word being spelled over what is near.
    void field(const Field &field, Rect rect, std::string_view prompt) {
        qubix_field_draw(raw_, field.id(), rect, prompt.data(), prompt.size());
    }

  private:
    qubix_canvas *raw_;
};

} // namespace qubix
