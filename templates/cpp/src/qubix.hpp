// A thin C++ layer over the kit's C interface: string views, a canvas class, key helpers and the Ui.
#pragma once

#include <qubix.h>

#include <algorithm>
#include <array>
#include <cstdint>
#include <format>
#include <initializer_list>
#include <new>
#include <optional>
#include <span>
#include <string>
#include <string_view>
#include <type_traits>
#include <vector>

namespace qubix {

using Color = qubix_color;
using Rect = qubix_rect;
using Theme = qubix_theme;
using Context = qubix_context;
using Key = qubix_key;
using Status = qubix_status;
using Date = qubix_date;
using DateTime = qubix_date_time;

enum class Font : uint32_t { small = QUBIX_FONT_SMALL, mono = QUBIX_FONT_MONO, clock = QUBIX_FONT_CLOCK };

constexpr int width = QUBIX_SCREEN_WIDTH;
constexpr int height = QUBIX_SCREEN_HEIGHT;
/// The area between the title bar and the hint bar, the full width of the screen.
constexpr Rect content{0, QUBIX_CONTENT_Y, QUBIX_SCREEN_WIDTH, QUBIX_CONTENT_HEIGHT};
constexpr int none = QUBIX_ICON_NONE;

struct Hint {
    std::string_view key;
    std::string_view action;
};

inline bool is(const Key &key, uint32_t named) { return key.named == named; }
inline bool is_character(const Key &key) { return key.named == QUBIX_KEY_CHARACTER; }

/// Who a held key belongs to, as kit.HeldKeys: the screen that saw a key go down gets its
/// repeats and its release. hand_over() at a change of screen drops them, and returns their
/// releases for the screen that had them. A fresh press always goes through.
class HeldKeys {
  public:
    static constexpr size_t capacity = 8;

    /// The key, or nothing when it is a repeat or a release that doesn't belong here.
    std::optional<Key> filter(const Key &key) {
        if (key.down && !key.repeat) {
            Slot *slot = find(key);
            if (!slot) slot = free();
            presses_++;
            *slot = Held{key, false, presses_};
            return key;
        }
        Slot *slot = find(key);
        if (!slot) return std::nullopt;
        bool handed_over = (*slot)->handed_over;
        if (!key.down) slot->reset();
        if (handed_over) return std::nullopt;
        return key;
    }

    /// Hands the keys that are down to the next screen, and returns their releases.
    std::vector<Key> hand_over() {
        std::vector<Key> releases;
        for (Slot &slot : held_) {
            if (!slot || slot->handed_over) continue;
            slot->handed_over = true;
            Key release = slot->press;
            release.down = false;
            releases.push_back(release);
        }
        return releases;
    }

    /// Forgets every key: what comes up later went down somewhere else.
    void forget() { held_ = {}; }

  private:
    struct Held {
        Key press;
        bool handed_over;
        uint32_t order;
    };
    using Slot = std::optional<Held>;

    std::array<Slot, capacity> held_{};
    uint32_t presses_ = 0;

    /// A letter may go down with Shift and come up without it.
    static bool same(const Key &a, const Key &b) {
        if (a.named != b.named) return false;
        auto lower = [](uint8_t character) { return character >= 'A' && character <= 'Z' ? character + 32 : character; };
        return a.named != QUBIX_KEY_CHARACTER || lower(a.character) == lower(b.character);
    }

    Slot *find(const Key &key) {
        for (Slot &slot : held_)
            if (slot && same(slot->press, key)) return &slot;
        return nullptr;
    }

    /// When every key seems down, releases went missing: the oldest key that was handed over
    /// makes room, or else the oldest key.
    Slot *free() {
        for (Slot &slot : held_)
            if (!slot) return &slot;
        Slot *oldest = &held_[0];
        for (Slot &slot : held_) {
            if (slot->handed_over != (*oldest)->handed_over) {
                if (slot->handed_over) oldest = &slot;
            } else if (slot->order < (*oldest)->order) oldest = &slot;
        }
        return oldest;
    }
};

/// Chinese characters take two cells.
inline int text_width(std::string_view text, Font font = Font::mono) {
    return qubix_text_measure(static_cast<uint32_t>(font), text.data(), text.size());
}
inline int text_height(Font font = Font::mono) { return qubix_text_height(static_cast<uint32_t>(font)); }
/// The width of one character: every character of the font but a Chinese one has it.
inline int advance(Font font = Font::mono) { return qubix_text_width(static_cast<uint32_t>(font), 1); }
/// The room a line of text takes in the Ui: its cap height, and 2 pixels above and below.
inline int line_height(Font font = Font::mono) { return qubix_line_height(static_cast<uint32_t>(font)); }

/// Whether a point is inside: the left and top edges are, the right and bottom ones are not.
inline bool contains(Rect rect, int x, int y) { return qubix_rect_contains(rect, x, y); }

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

/// The local date and time of a moment, in seconds since 1970 in UTC, in the device's time zone.
inline DateTime local_time(int64_t seconds) { return qubix_local_time(seconds); }

/// Where the app keeps a file of settings, such as "tree.conf" in ~/.config/qubix. Empty
/// without a home folder. The folder may not exist yet.
inline std::string config_path(std::string_view name) {
    char buffer[4096];
    return std::string(buffer, qubix_config_path(name.data(), name.size(), buffer, sizeof buffer));
}
/// Where the app keeps state it could rebuild, such as scores, in ~/.local/state/qubix.
inline std::string state_path(std::string_view name) {
    char buffer[4096];
    return std::string(buffer, qubix_state_path(name.data(), name.size(), buffer, sizeof buffer));
}

/// The example of the system's tour that the app was opened for, such as "camera-zoom".
inline std::optional<std::string_view> example_name() {
    size_t length = 0;
    const char *name = qubix_example_name(&length);
    if (name == nullptr) return std::nullopt;
    return std::string_view(name, length);
}
/// Reports that the app shows the result its example asks for, so the system counts the
/// example done. A second report, or one without an example, does nothing.
inline void example_done() { qubix_example_done(); }

/// An SPI device of a cap, such as /dev/spidev0.1, open while the object lives.
class Spi {
  public:
    Spi(std::string_view path, uint8_t mode, uint32_t speed_hz)
        : number_(qubix_spi_open(path.data(), path.size(), mode, speed_hz)) {}
    ~Spi() {
        if (number_ >= 0) qubix_spi_close(number_);
    }
    Spi(const Spi &) = delete;
    Spi &operator=(const Spi &) = delete;

    /// False when it can't be opened: not Linux, no such device, or a mode other than 0 to 3.
    bool is_open() const { return number_ >= 0; }
    /// Sends out and receives as many bytes into in, which may be the same, with chip select held.
    bool transfer(std::span<const uint8_t> out, std::span<uint8_t> in) {
        return out.size() == in.size() && qubix_spi_transfer(number_, out.data(), in.data(), out.size());
    }

  private:
    int32_t number_;
};

/// What a text field did with a key. The app acts on the keys it ignored.
enum class FieldOutcome : uint32_t { ignored = QUBIX_FIELD_IGNORED, used = QUBIX_FIELD_USED, changed = QUBIX_FIELD_CHANGED };

/// A text field with English and Pinyin input, kept by the kit: Ctrl+Space switches. Pass it
/// every key, releases too. It closes when it goes out of scope, and its number is free again.
class Field {
  public:
    /// A field for at most limit bytes of UTF-8. ok() is false when QUBIX_MAX_FIELDS are open.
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
    /// Drops a word being spelled and lets go of a key its input method holds, when the field
    /// loses focus.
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

    qubix_canvas *raw() const { return raw_; }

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
    void wallpaper(Rect area) { qubix_wallpaper(raw_, area); }
    void title_bar(std::string_view title) { qubix_title_bar(raw_, title.data(), title.size()); }
    void title_bar(std::string_view title, const Status &status) {
        qubix_title_bar_status(raw_, title.data(), title.size(), &status);
    }
    void hint_bar(std::span<const Hint> hints, uint32_t pages = 0, uint32_t page = 0) {
        std::array<qubix_hint, QUBIX_MAX_HINTS> converted{};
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

// The Ui: screens built from elements, as kit/ui/ui.zig builds them. A view says what is on
// the screen; the kit lays it out, paints it and draws the bars and dialogs on top.

/// A colour role of the theme. Elements take roles, never colours, so every screen follows
/// the theme.
enum class Role : uint32_t {
    main = QUBIX_ROLE_MAIN,
    text_on_main = QUBIX_ROLE_TEXT_ON_MAIN,
    highlight = QUBIX_ROLE_HIGHLIGHT,
    background = QUBIX_ROLE_BACKGROUND,
    tile = QUBIX_ROLE_TILE,
    selected_tile = QUBIX_ROLE_SELECTED_TILE,
    icon = QUBIX_ROLE_ICON,
    name = QUBIX_ROLE_NAME,
    text = QUBIX_ROLE_TEXT,
    wallpaper = QUBIX_ROLE_WALLPAPER,
    /// Text, icons and lines of a disabled control.
    disabled = QUBIX_ROLE_DISABLED,
    /// The role of disabled parts: their text, icons and lines.
    muted = QUBIX_ROLE_DISABLED,
};

/// The spacing scale: gaps and padding are one of these steps, so screens line up. A drawing
/// that needs another distance says so with px, as in gap(px(5)).
enum class Space : int32_t {
    none = QUBIX_SPACE_NONE,
    /// Between a frame and what it holds.
    tiny = QUBIX_SPACE_TINY,
    /// Between small parts that belong together, such as a key and its action.
    small = QUBIX_SPACE_SMALL,
    /// Inside a box, from its edge to its text; between the lines of a group.
    medium = QUBIX_SPACE_MEDIUM,
    /// Between groups, and inside dialogs.
    large = QUBIX_SPACE_LARGE,
};
constexpr Space px(int32_t pixels) { return Space{pixels}; }
constexpr int32_t pixels(Space space) { return static_cast<int32_t>(space); }

/// The measures of the kit's components, so that rows of an app's own line up with theirs.
/// A row of a list, as on Home.
constexpr int32_t row_height = QUBIX_ROW_HEIGHT;
/// A compact control, such as a row of a compact list.
constexpr int32_t compact_height = QUBIX_COMPACT_HEIGHT;
/// A row of a dense list, which shows every row.
constexpr int32_t dense_height = QUBIX_DENSE_HEIGHT;
/// A text field.
constexpr int32_t field_height = QUBIX_FIELD_HEIGHT;
/// The gap between the parts of a screen, and between tiles and segments.
constexpr int32_t screen_gap = QUBIX_SCREEN_GAP;
/// Characters of a title that fit before the device status. The title bar cuts a longer one,
/// ending in ~; an app that cuts its own, such as a path from the left, cuts to this.
constexpr int32_t title_room = QUBIX_TITLE_ROOM;

/// Where children sit across their parent's direction.
enum class Align : uint32_t { stretch = QUBIX_ALIGN_STRETCH, start = QUBIX_ALIGN_START, center = QUBIX_ALIGN_CENTER, end = QUBIX_ALIGN_END };
/// How children share the free room along it.
enum class Justify : uint32_t { start = QUBIX_JUSTIFY_START, center = QUBIX_JUSTIFY_CENTER, end = QUBIX_JUSTIFY_END, between = QUBIX_JUSTIFY_BETWEEN };
enum class Corner : uint32_t {
    top_left = QUBIX_CORNER_TOP_LEFT,
    top_right = QUBIX_CORNER_TOP_RIGHT,
    bottom_left = QUBIX_CORNER_BOTTOM_LEFT,
    bottom_right = QUBIX_CORNER_BOTTOM_RIGHT,
};
enum class TabStyle : uint32_t {
    /// Tabs over a panel, as for documents: each as wide as its name.
    plain = QUBIX_TAB_STYLE_PLAIN,
    /// Equal parts across the width, the chosen one filled, as for the states of a control.
    segmented = QUBIX_TAB_STYLE_SEGMENTED,
};

/// Movement keys: F, X, Z and C or the arrows, Enter and Esc.
enum class Nav : uint32_t { up = QUBIX_NAV_UP, down = QUBIX_NAV_DOWN, left = QUBIX_NAV_LEFT, right = QUBIX_NAV_RIGHT, enter = QUBIX_NAV_ENTER, back = QUBIX_NAV_BACK };

/// The movement a key means, whether it goes down or up. Modifiers are not looked at.
inline std::optional<Nav> nav(const Key &key) {
    uint32_t to = qubix_nav(key);
    if (to == QUBIX_NAV_NONE) return std::nullopt;
    return static_cast<Nav>(to);
}

/// What a key did to a list: moved the selection, Enter on a row, or Esc.
struct ListEvent {
    enum Kind { select, confirm, cancel } kind;
    /// The selected row.
    size_t index;
};

/// The selection of a list and the rows in view. The app passes the number of rows with each
/// key, so a list that a filter shortens never has a selection past its end.
struct ListState {
    enum class Scroll : uint32_t {
        /// Once the list scrolls, the selection is on the last row in view, as on Home.
        last_row = QUBIX_SCROLL_LAST_ROW,
        /// The view moves only as far as it must to keep the selection in it.
        as_needed = QUBIX_SCROLL_AS_NEEDED,
    };

    size_t selected = 0;
    /// How many rows show at once; 0 shows them all.
    size_t rows = 0;
    Scroll scroll = Scroll::last_row;
    /// The first row in view, which Scroll::as_needed keeps between keys.
    size_t top = 0;
    /// Past the last row comes the first.
    bool wrap = false;
    /// A text field has the letters, so only the arrows move.
    bool typing = false;

    qubix_list_state raw() const {
        return {static_cast<uint32_t>(selected), static_cast<uint32_t>(rows), static_cast<uint32_t>(top), static_cast<uint32_t>(scroll), wrap, typing};
    }

    std::optional<ListEvent> handle_key(const Key &key, size_t count) {
        qubix_list_state state = raw();
        uint32_t happened = qubix_list_key(&state, key, count);
        selected = state.selected;
        top = state.top;
        if (happened == QUBIX_LIST_NONE) return std::nullopt;
        return ListEvent{static_cast<ListEvent::Kind>(happened - QUBIX_LIST_SELECT), selected};
    }

    /// Keeps the selection on a row of a list that has count rows now.
    void clamp(size_t count) {
        qubix_list_state state = raw();
        qubix_list_clamp(&state, count);
        selected = state.selected;
    }

    /// The first row in view.
    size_t first(size_t count) const {
        qubix_list_state state = raw();
        return qubix_list_first(&state, count);
    }
};

/// What a key did to tabs: chose another, or would have but they are disabled.
struct TabsEvent {
    enum Kind { select, disabled } kind;
    /// The chosen tab.
    size_t index;
};

/// The chosen one of a few options side by side, such as tabs.
struct TabsState {
  private:
    std::optional<TabsEvent> answer(const qubix_tabs_state &state, uint32_t happened) {
        selected = state.selected;
        if (happened == QUBIX_TABS_NONE) return std::nullopt;
        return TabsEvent{static_cast<TabsEvent::Kind>(happened - QUBIX_TABS_SELECT), selected};
    }

  public:
    size_t selected = 0;
    /// Past the last comes the first.
    bool wrap = true;
    /// F/X move instead of Z/C, for options one above the other.
    bool vertical = false;
    /// Shown muted. Keys don't change it, but say why.
    bool disabled = false;

    qubix_tabs_state raw() const { return {static_cast<uint32_t>(selected), wrap, vertical, disabled}; }

    std::optional<TabsEvent> handle_key(const Key &key, size_t count) {
        qubix_tabs_state state = raw();
        return answer(state, qubix_tabs_key(&state, key, count));
    }

    /// As Ctrl+Tab.
    std::optional<TabsEvent> next(size_t count) {
        qubix_tabs_state state = raw();
        return answer(state, qubix_tabs_next(&state, count));
    }
};

/// An element of the frame being built: a number that the kit gives out, valid until the
/// frame ends. Each method returns the element, so calls chain. A default Element is none,
/// which the kit ignores, so it stands for a child that shows only sometimes.
class Element {
  public:
    constexpr Element() = default;
    constexpr explicit Element(qubix_element handle) : handle_(handle) {}

    constexpr qubix_element handle() const { return handle_; }
    constexpr explicit operator bool() const { return handle_ >= 0; }

    /// Adds a child. An element that has a parent already stays where it is.
    Element child(Element item) const { return Element(qubix_element_child(handle_, item.handle_)); }
    Element child(std::span<const Element> items) const {
        for (Element item : items) child(item);
        return *this;
    }
    template <class... Items> Element children(Items... items) const {
        (child(items), ...);
        return *this;
    }

    Element gap(Space space) const { return Element(qubix_element_gap(handle_, pixels(space))); }
    Element padding(Space all) const { return padding(all, all, all, all); }
    Element padding(Space vertical, Space horizontal) const { return padding(vertical, horizontal, vertical, horizontal); }
    Element padding(Space top, Space right, Space bottom, Space left) const {
        return Element(qubix_element_padding(handle_, pixels(top), pixels(right), pixels(bottom), pixels(left)));
    }
    /// Padding on some sides, leaving the others as they are.
    Element padding_x(Space space) const { return Element(qubix_element_padding_x(handle_, pixels(space))); }
    Element padding_y(Space space) const { return Element(qubix_element_padding_y(handle_, pixels(space))); }
    Element padding_top(Space space) const { return Element(qubix_element_padding_top(handle_, pixels(space))); }
    Element padding_right(Space space) const { return Element(qubix_element_padding_right(handle_, pixels(space))); }
    Element padding_bottom(Space space) const { return Element(qubix_element_padding_bottom(handle_, pixels(space))); }
    Element padding_left(Space space) const { return Element(qubix_element_padding_left(handle_, pixels(space))); }
    Element width(int32_t width) const { return Element(qubix_element_width(handle_, width)); }
    Element height(int32_t height) const { return Element(qubix_element_height(handle_, height)); }
    Element size(int32_t width, int32_t height) const { return this->width(width).height(height); }
    Element fill_width() const { return Element(qubix_element_fill_width(handle_)); }
    Element fill_height() const { return Element(qubix_element_fill_height(handle_)); }
    Element width_percent(uint8_t percent) const { return Element(qubix_element_width_percent(handle_, percent)); }
    /// Takes the free room along the parent's direction, shared with other growing children.
    Element grow() const { return Element(qubix_element_grow(handle_)); }
    Element alignment(Align value) const { return Element(qubix_element_alignment(handle_, static_cast<uint32_t>(value))); }
    Element justify(Justify value) const { return Element(qubix_element_justify(handle_, static_cast<uint32_t>(value))); }
    /// Puts the children in the middle, both ways.
    Element center() const { return Element(qubix_element_center(handle_)); }
    Element background(Role role) const { return Element(qubix_element_background(handle_, static_cast<uint32_t>(role))); }
    Element border(Role role) const { return Element(qubix_element_border(handle_, static_cast<uint32_t>(role))); }
    Element border_width(int32_t width) const { return Element(qubix_element_border_width(handle_, width)); }
    /// A line of one pixel along one edge only, such as under a header.
    Element border_top(Role role) const { return Element(qubix_element_border_top(handle_, static_cast<uint32_t>(role))); }
    Element border_bottom(Role role) const { return Element(qubix_element_border_bottom(handle_, static_cast<uint32_t>(role))); }
    /// The four short corner lines that tiles and fields have.
    Element corners(Role role) const { return Element(qubix_element_corners(handle_, static_cast<uint32_t>(role))); }
    /// Of text and icons, here and in every child that sets none.
    Element color(Role role) const { return Element(qubix_element_color(handle_, static_cast<uint32_t>(role))); }
    Element font(Font font) const { return Element(qubix_element_font(handle_, static_cast<uint32_t>(font))); }
    /// Text, icons, borders and corners in the muted role, here and in every child.
    Element disabled(bool disabled = true) const { return Element(qubix_element_disabled(handle_, disabled)); }
    Element clip() const { return Element(qubix_element_clip(handle_)); }
    /// Out of the flow of the parent: a corner of it, and the distance inwards from there.
    Element at(Corner corner, Space x, Space y) const {
        return Element(qubix_element_at(handle_, static_cast<uint32_t>(corner), pixels(x), pixels(y)));
    }
    /// Text: breaks lines at spaces to fit the width.
    Element wrap() const { return Element(qubix_element_wrap(handle_)); }
    /// Text: a line that is too long ends in "...".
    Element ellipsis() const { return Element(qubix_element_ellipsis(handle_)); }
    /// The selected look of the theme, as list rows and tabs have it: filled in a theme that
    /// fills, framed in one that frames. Text and icons inside follow.
    Element selectable(bool selected) const { return Element(qubix_element_selectable(handle_, selected)); }
    /// The same for a tile, as on Home: short corners, and a frame of 2 pixels in a theme that frames.
    Element selectable_tile(bool selected) const { return Element(qubix_element_selectable_tile(handle_, selected)); }

  private:
    qubix_element handle_ = -1;
};

/// One row of a list: a name, and optionally an icon before it and a value at its right end.
struct ListItem {
    std::string_view label;
    std::string_view value = {};
    int icon = none;
    /// An icon read at run time, such as that of an installed app, in place of icon.
    const qubix_bitmap *bitmap = nullptr;
    /// The colour of the value, such as a status that wants attention.
    std::optional<Role> value_color = std::nullopt;
};

struct ListOptions {
    /// A thin bar right of the rows that shows which part of a longer list is in view.
    bool scroll_bar = false;
    /// Rows as high as a compact control, for rows without icons.
    bool compact = false;
    /// Rows of 16 pixels, for a short fixed list that must show every row. It wins over
    /// compact.
    bool dense = false;
    /// Muted, with no row marked.
    bool disabled = false;
};
struct TabsOptions {
    TabStyle style = TabStyle::plain;
    /// A count for each tab, such as the updates that wait: a badge after the name when it is
    /// above 0.
    std::span<const uint32_t> counts = {};
};
struct ButtonOptions {
    bool primary = false;
    bool disabled = false;
};
struct CheckboxOptions {
    bool checked = false;
    /// Only some of a group are on.
    bool mixed = false;
    bool disabled = false;
};
struct RadioOptions {
    bool chosen = false;
    bool disabled = false;
};
struct SwitchOptions {
    std::string_view label = {};
    bool disabled = false;
};
struct SliderOptions {
    bool disabled = false;
};
struct ProgressOptions {
    std::string_view caption = {};
    bool muted = false;
};
struct BadgeOptions {
    bool dot = false;
    bool disabled = false;
};
struct EmptyStateOptions {
    std::string_view detail = {};
};
struct PairOptions {
    /// The label's width, so that values line up; none for the label's own.
    std::optional<int32_t> label_width = std::nullopt;
    /// Marks the label.
    bool selected = false;
};
struct DescriptionListOptions {
    /// The row whose label is marked.
    std::optional<size_t> selected = std::nullopt;
};
struct AccordionOptions {
    bool selected = false;
    bool disabled = false;
};
struct AlertOptions {
    /// The bar is in the highlight, because something failed.
    bool failed = false;
};
struct RatingOptions {
    bool disabled = false;
};
struct SelectOptions {
    /// The state of the open menu, or none while it is closed.
    const TabsState *open = nullptr;
    bool disabled = false;
};
struct StepsOptions {
    /// The step that failed.
    std::optional<size_t> failed = std::nullopt;
    bool disabled = false;
};
/// A column of a table. A title shows the header; numbers line up with Justify::end.
struct TableColumn {
    std::string_view title = {};
    Justify alignment = Justify::start;
    /// The colour of its cells, or none for the row's.
    std::optional<Role> color = std::nullopt;
};
struct TableOptions {
    /// The row marked as selected, as in a list.
    std::optional<size_t> selected = std::nullopt;
    /// Rows as high as a compact control.
    bool compact = false;
    bool disabled = false;
};
enum class ChartStyle : uint32_t { bars = QUBIX_CHART_STYLE_BARS, points = QUBIX_CHART_STYLE_POINTS };
/// A sample of a chart that wasn't taken: its slot stays empty, so the chart shows a gap.
constexpr int32_t missing_sample = QUBIX_CHART_MISSING;
struct ChartOptions {
    /// The values at the baseline and at the top. Values outside are drawn at the edge.
    int32_t low;
    int32_t high;
    /// The value in the highlight colour, such as the one a readout shows.
    std::optional<size_t> cursor = std::nullopt;
    ChartStyle style = ChartStyle::bars;
    bool disabled = false;
    /// Values at or above it in the highlight colour too, such as levels that reach a trigger.
    std::optional<int32_t> threshold = std::nullopt;
};
struct SplitOptions {
    /// The first pane's part of the room, from 0 to 100.
    uint8_t share = 50;
    /// The first pane over the second, instead of beside it.
    bool stacked = false;
    bool disabled = false;
};

/// One frame built with the Ui. It starts when the Ui is made, over what the canvas has, and
/// is laid out and painted when the Ui goes out of scope:
///
///     {
///         qubix::Ui ui(canvas, context);
///         ui.title("find");
///         ui.add(ui.input(query, "~$"), ui.list(results, names));
///     }
///
/// Text is copied into the frame, so it need not outlive the call. Nothing is allocated.
class Ui {
  private:
    using Strings = std::array<qubix_string, QUBIX_MAX_LABELS>;

    static qubix_string string(std::string_view text) { return {text.data(), text.size()}; }
    static qubix_list_entry entry(const ListItem &item) { return {string(item.label), string(item.value), item.icon}; }
    static int32_t role_or_none(std::optional<Role> role) { return role ? static_cast<int32_t>(*role) : -1; }
    static qubix_list_entry_with entry_with(const ListItem &item) { return {entry(item), role_or_none(item.value_color), item.bitmap}; }
    static qubix_list_entry_with entry_with(std::string_view name) { return {{string(name), {"", 0}, none}, -1, nullptr}; }
    static size_t fill(Strings &strings, std::span<const std::string_view> texts) {
        size_t count = std::min(texts.size(), strings.size());
        for (size_t index = 0; index < count; index++) strings[index] = string(texts[index]);
        return count;
    }
    static int32_t index_or_none(std::optional<size_t> index) { return index ? static_cast<int32_t>(*index) : -1; }
    /// Only the rows in view go to the kit, so a list may be as long as it likes.
    template <class Row> Element list_of(const ListState &state, std::span<const Row> rows, ListOptions options) {
        qubix_list_state raw = state.raw();
        size_t first = state.first(rows.size());
        size_t shown = state.rows == 0 ? rows.size() - first : std::min(first + state.rows, rows.size()) - first;
        std::array<qubix_list_entry_with, QUBIX_MAX_LIST_ITEMS> entries;
        shown = std::min(shown, entries.size());
        for (size_t index = 0; index < shown; index++) entries[index] = entry_with(rows[first + index]);
        qubix_list_options raw_options{options.scroll_bar, options.compact, options.disabled, options.dense};
        return Element(qubix_ui_list_window_with(&raw, entries.data(), shown, rows.size(), raw_options));
    }

    /// Copies a value into the frame, for a drawing that runs when the frame ends. None when
    /// the room is used up.
    template <class Data> const Data *keep(const Data &data) {
        static_assert(std::is_trivially_copyable_v<Data>, "a drawing's data is copied into the frame");
        size_t at = (kept_used_ + alignof(Data) - 1) / alignof(Data) * alignof(Data);
        if (at + sizeof(Data) > kept_.size()) return nullptr;
        kept_used_ = at + sizeof(Data);
        return new (kept_.data() + at) Data(data);
    }

    const Theme *theme_;
    uint32_t scale_;
    size_t frame_size_;
    std::array<char, 1024> printed_;
    size_t used_ = 0;
    alignas(std::max_align_t) std::array<std::byte, 256> kept_;
    size_t kept_used_ = 0;

  public:
    /// What the title bar shows. A view may change it before the frame ends.
    Status status;

    Ui(Canvas &canvas, const Context &context) : Ui(context) { qubix_ui_begin(canvas.raw()); }
    /// The frame that the kit opened for a view (see use_view).
    explicit Ui(const Context &context)
        : theme_(context.theme), scale_(context.scale), frame_size_(context.frame_size), status(context.status) {}
    ~Ui() {
        qubix_ui_status(&status);
        qubix_ui_end();
    }
    Ui(const Ui &) = delete;
    Ui &operator=(const Ui &) = delete;

    const Theme &theme() const { return *theme_; }
    /// The role of a part with a colour of its own, such as an icon, inside a selectable box:
    /// text on main where the selection is filled, so that it can be read, and role elsewhere.
    Role selected_role(bool selected, Role role) const {
        return static_cast<Role>(qubix_ui_selected_role(selected, static_cast<uint32_t>(role)));
    }
    /// Real pixels per logical pixel in this frame.
    uint32_t scale() const { return scale_; }
    /// The bytes of one frame in RGB565 at that scale.
    size_t frame_size() const { return frame_size_; }

    /// The column between the bars, with the standard padding.
    Element root() { return Element(qubix_ui_root()); }
    /// Puts elements on the screen, from the top down.
    template <class... Items> void add(Items... items) { (qubix_ui_add(items.handle()), ...); }
    void title(std::string_view title) { qubix_ui_title(title.data(), title.size()); }
    /// A key and what it does. Hints that don't fit are left out from the end.
    void hint(std::string_view key, std::string_view action) { qubix_ui_hint(key.data(), key.size(), action.data(), action.size()); }
    void hints(std::span<const Hint> all) {
        for (const Hint &each : all) hint(each.key, each.action);
    }
    void hints(std::initializer_list<Hint> all) { hints(std::span(all.begin(), all.size())); }
    /// The page dots at the right end of the hint bar.
    void pages(uint32_t count, uint32_t current) { qubix_ui_pages(count, current); }
    /// A short message over the top of the screen.
    void notification(std::string_view message) { qubix_ui_notification(message.data(), message.size()); }
    /// A question over the screen with a button for each answer; focus says which is focused.
    void dialog(std::string_view message, std::span<const std::string_view> answers, const TabsState &focus) {
        Strings strings;
        qubix_tabs_state state = focus.raw();
        qubix_ui_dialog(message.data(), message.size(), strings.data(), fill(strings, answers), &state);
    }

    /// Children one under the other.
    Element column() { return Element(qubix_ui_column()); }
    /// Children side by side.
    Element row() { return Element(qubix_ui_row()); }
    /// An empty box, for a shape or a colour.
    Element box() { return Element(qubix_ui_box()); }
    /// An empty box that grows: it pushes what follows it to the end.
    Element spacer() { return Element(qubix_ui_spacer()); }
    Element text(std::string_view text) { return Element(qubix_ui_text(text.data(), text.size())); }
    Element icon(int icon) { return Element(qubix_ui_icon(icon)); }
    /// An icon read at run time, such as that of an installed app. The frame keeps a copy.
    Element bitmap(const qubix_bitmap &bitmap) { return Element(qubix_ui_bitmap(&bitmap)); }

    /// Text formatted for this frame, such as "60%". It lives as long as the Ui.
    template <class... Arguments> std::string_view print(std::format_string<Arguments...> pattern, Arguments &&...arguments) {
        auto room = printed_.size() - used_;
        auto written = std::format_to_n(printed_.data() + used_, static_cast<std::ptrdiff_t>(room), pattern, std::forward<Arguments>(arguments)...);
        std::string_view result(printed_.data() + used_, std::min(static_cast<size_t>(written.size), room));
        used_ += result.size();
        return result;
    }
    template <class... Arguments> Element textf(std::format_string<Arguments...> pattern, Arguments &&...arguments) {
        return text(print(pattern, std::forward<Arguments>(arguments)...));
    }

    /// A drawing of the app's own, in the rect that layout gives it, such as a chart: draw is
    /// called as draw(canvas, rect, theme, data) when the frame ends. data is copied into the
    /// frame, so it may be a temporary; pass a pointer for data larger than a few numbers. Give
    /// it a size, or let it grow.
    template <auto draw, class Data> Element paint(const Data &data) {
        const Data *copy = keep(data);
        if (!copy) return Element();
        qubix_paint call = [](qubix_canvas *raw, qubix_rect rect, const qubix_theme *theme, void *pointer) {
            Canvas canvas(raw);
            draw(canvas, rect, *theme, *static_cast<const Data *>(pointer));
        };
        return Element(qubix_ui_paint(call, const_cast<Data *>(copy)));
    }

    /// The rows in view of a list of names. The state says which is selected and how many show.
    Element list(const ListState &state, std::span<const std::string_view> names, ListOptions options = {}) { return list_of(state, names, options); }
    Element list(const ListState &state, std::span<const ListItem> items, ListOptions options = {}) { return list_of(state, items, options); }
    /// A row as lists draw it, with the item's bitmap and value colour when it has them.
    Element list_row(const ListItem &item, bool selected) {
        if (!item.bitmap && !item.value_color) return Element(qubix_ui_list_row(entry(item), selected));
        return Element(qubix_ui_list_row_with(entry(item), selected, role_or_none(item.value_color), item.bitmap));
    }
    /// Several options side by side, the chosen one marked. TabsState handles their keys.
    Element tabs(const TabsState &state, std::span<const std::string_view> labels, TabsOptions options = {}) {
        Strings strings;
        qubix_tabs_state raw = state.raw();
        size_t count = fill(strings, labels);
        auto style = static_cast<uint32_t>(options.style);
        if (options.counts.empty()) return Element(qubix_ui_tabs(&raw, strings.data(), count, style));
        // The kit reads a count for every label.
        std::array<uint32_t, QUBIX_MAX_LABELS> counts{};
        std::copy_n(options.counts.begin(), std::min(options.counts.size(), count), counts.begin());
        return Element(qubix_ui_tabs_with(&raw, strings.data(), counts.data(), count, style));
    }
    /// The primary one is filled; a disabled one is muted.
    Element button(std::string_view label, ButtonOptions options = {}) {
        return Element(qubix_ui_button(label.data(), label.size(), options.primary, options.disabled));
    }
    Element checkbox(std::string_view label, CheckboxOptions options = {}) {
        return Element(qubix_ui_checkbox(label.data(), label.size(), options.checked, options.mixed, options.disabled));
    }
    Element radio(std::string_view label, RadioOptions options = {}) {
        return Element(qubix_ui_radio(label.data(), label.size(), options.chosen, options.disabled));
    }
    /// A setting that applies at once. The word after it repeats the position.
    Element toggle_switch(bool on, SwitchOptions options = {}) {
        return Element(qubix_ui_toggle_switch(on, options.label.data(), options.label.size(), options.disabled));
    }
    Element slider(uint8_t percent, SliderOptions options = {}) { return Element(qubix_ui_slider(percent, options.disabled)); }
    Element progress(uint8_t percent, ProgressOptions options = {}) {
        return Element(qubix_ui_progress(percent, options.caption.data(), options.caption.size(), options.muted));
    }
    /// 99+ above 99, a dot when compact, nothing at 0.
    Element badge(uint32_t count, BadgeOptions options = {}) { return Element(qubix_ui_badge(count, options.dot, options.disabled)); }
    /// A key as the hint bar shows it.
    Element key_badge(std::string_view key) { return Element(qubix_ui_key_badge(key.data(), key.size())); }
    /// What a list says when nothing is in it, and how to get out of it.
    Element empty_state(std::string_view message, EmptyStateOptions options = {}) {
        return Element(qubix_ui_empty_state(message.data(), message.size(), options.detail.data(), options.detail.size()));
    }
    Element spinner(float angle, bool running) { return Element(qubix_ui_spinner(angle, running)); }
    /// A text field. It has the keys, so its hints replace the app's while a word is spelled.
    Element input(const Field &field, std::string_view prompt) { return Element(qubix_ui_input(field.id(), prompt.data(), prompt.size())); }
    Element scroll_bar(uint32_t first, uint32_t visible, uint32_t total) { return Element(qubix_ui_scroll_bar(first, visible, total)); }
    /// A tile of Home: an icon and a name.
    Element tile(int icon, std::string_view name, bool selected) { return Element(qubix_ui_tile(icon, name.data(), name.size(), selected)); }
    /// A label and its value on one line. A value that doesn't fit ends in "...".
    Element pair(std::string_view label, std::string_view value, PairOptions options = {}) {
        return Element(qubix_ui_pair(label.data(), label.size(), value.data(), value.size(), options.label_width.value_or(0), options.selected));
    }
    /// Labels and values in two columns; the values line up.
    Element description_list(std::span<const std::string_view> labels, std::span<const std::string_view> values, DescriptionListOptions options = {}) {
        Strings label_strings, value_strings;
        size_t count = std::min(fill(label_strings, labels), fill(value_strings, values));
        int32_t selected = options.selected ? static_cast<int32_t>(*options.selected) : -1;
        return Element(qubix_ui_description_list(label_strings.data(), value_strings.data(), count, selected));
    }

    /// A header row, marked v when open and > when not, and the body indented under it.
    Element accordion(std::string_view title, bool open, Element body, AccordionOptions options = {}) {
        return Element(qubix_ui_accordion(title.data(), title.size(), open, body.handle(), options.selected, options.disabled));
    }
    /// A notice with a bar down its left side. Add a line of what to do as a child.
    Element alert(std::string_view title, std::string_view message, AlertOptions options = {}) {
        return Element(qubix_ui_alert(title.data(), title.size(), message.data(), message.size(), options.failed));
    }
    /// Actions one under the other; the state's selected one has the focus.
    Element menu(const TabsState &state, std::span<const std::string_view> labels) {
        Strings strings;
        qubix_tabs_state raw = state.raw();
        return Element(qubix_ui_menu(&raw, strings.data(), fill(strings, labels)));
    }
    Element rating(uint32_t value, uint32_t most, RatingOptions options = {}) { return Element(qubix_ui_rating(value, most, options.disabled)); }
    /// A field with the saved choice, and the menu of choices under it while it is open.
    Element select(std::span<const std::string_view> labels, size_t saved, SelectOptions options = {}) {
        Strings strings;
        qubix_tabs_state open = options.open ? options.open->raw() : qubix_tabs_state{};
        return Element(qubix_ui_select(strings.data(), fill(strings, labels), static_cast<uint32_t>(saved), options.open ? &open : nullptr, options.disabled));
    }
    /// A bar in place of text that is still loading, as wide as this many characters.
    Element skeleton(size_t characters) { return Element(qubix_ui_skeleton(static_cast<uint32_t>(characters))); }
    /// The steps of a task in order, the current one marked.
    Element steps(std::span<const std::string_view> names, size_t current, StepsOptions options = {}) {
        Strings strings;
        return Element(qubix_ui_steps(strings.data(), fill(strings, names), static_cast<uint32_t>(current), index_or_none(options.failed), options.disabled));
    }
    /// Rows of cells under the columns, row by row: each row has a cell for every column. The
    /// first column takes the room the others leave; they are as wide as their widest cell.
    Element table(std::span<const TableColumn> columns, std::span<const std::string_view> cells, TableOptions options = {}) {
        std::array<qubix_table_column, QUBIX_MAX_TABLE_COLUMNS> raw_columns;
        size_t width = std::min(columns.size(), raw_columns.size());
        for (size_t index = 0; index < width; index++)
            raw_columns[index] = {string(columns[index].title), static_cast<uint32_t>(columns[index].alignment), role_or_none(columns[index].color)};
        std::array<qubix_string, QUBIX_MAX_TABLE_CELLS> raw_cells;
        size_t rows = width == 0 ? 0 : std::min(cells.size() / columns.size(), raw_cells.size() / width);
        // A row has as many cells as there are columns, even past the columns the kit takes.
        for (size_t row = 0; row < rows; row++)
            for (size_t column = 0; column < width; column++) raw_cells[row * width + column] = string(cells[row * columns.size() + column]);
        return Element(qubix_ui_table(raw_columns.data(), width, raw_cells.data(), rows, index_or_none(options.selected), options.compact, options.disabled));
    }
    /// Values as bars or points; the kit copies them. A missing_sample leaves a gap. It grows to
    /// the room it is given.
    Element chart(std::span<const int32_t> values, ChartOptions options) {
        auto style = static_cast<uint32_t>(options.style);
        if (!options.threshold)
            return Element(qubix_ui_chart(values.data(), values.size(), options.low, options.high, index_or_none(options.cursor), style, options.disabled));
        qubix_chart_options raw{options.low, options.high, index_or_none(options.cursor), style, options.disabled, *options.threshold};
        return Element(qubix_ui_chart_with(values.data(), values.size(), raw));
    }
    /// Two framed panes that share the room. It fills its parent.
    Element split_view(Element first, Element second, SplitOptions options = {}) {
        return Element(qubix_ui_split_view(first.handle(), second.handle(), options.share, options.stacked, options.disabled));
    }
    /// A sheet over the bottom of an element, leaving its first row in view. The kit places it
    /// once the screen is laid out.
    void sheet(Element over, Element content) { qubix_ui_sheet(over.handle(), content.handle()); }
    /// A popover beside an element, such as the focused row.
    void popover(Element beside, Element content) { qubix_ui_popover(beside.handle(), content.handle()); }

};

/// A bitmap from 24 lines of 24 characters, # for a pixel, as icon files have them.
inline std::optional<qubix_bitmap> parse_bitmap(std::string_view text) {
    qubix_bitmap bitmap{};
    if (!qubix_bitmap_parse(text.data(), text.size(), &bitmap)) return std::nullopt;
    return bitmap;
}

/// Builds every frame with view instead of qubix_app_render: the kit clears the screen, and
/// view adds what is on it, with the frame's theme and device status in ui.
template <void (*view)(Ui &)> void use_view() {
    qubix_use_view([](const qubix_context *context) {
        // The frame ends here, while what view printed is still kept.
        Ui ui(*context);
        view(ui);
    });
}

} // namespace qubix
