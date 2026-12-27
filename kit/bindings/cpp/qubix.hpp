// The C++ binding of the Qubix kit, which every C++ app takes from its kit: a thin layer over the
// C interface (string views, a canvas class, key helpers and the Ui), and what an app is made of
// above it, from key bindings to the registration of its root with QUBIX_APP.
#pragma once

#include <qubix.h>

#include <algorithm>
#include <array>
#include <concepts>
#include <cstdint>
#include <format>
#include <initializer_list>
#include <memory>
#include <new>
#include <optional>
#include <span>
#include <string>
#include <string_view>
#include <tuple>
#include <type_traits>
#include <utility>
#include <variant>
#include <vector>

// The binding and the header come from one kit; this binding is written for revision 5.
static_assert(QUBIX_INTERFACE == 5, "qubix.hpp is written for revision 5 of the kit's C interface, and qubix.h has another: take both from one kit");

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

/// days after Jan 1, 1970. Dates go up to Dec 31, 9999. Anything outside counts as the nearest date,
/// and so do numbers that are no day.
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

/// Copies UTF-8 text to the clipboard that all apps share. False, and the last text stays, when it
/// is longer than QUBIX_MAX_CLIPBOARD bytes, isn't UTF-8 or can't be saved.
inline bool write_clipboard(std::string_view text) { return qubix_clipboard_write(text.data(), text.size()); }
/// The text on the clipboard, or "" when there is none.
inline std::string read_clipboard() {
    std::string text(QUBIX_MAX_CLIPBOARD, '\0');
    text.resize(qubix_clipboard_read(text.data(), text.size()));
    return text;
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

/// Opens the help of the screen, for an app with another way to it than Fn+H. Call it for a key.
/// A screen with a help of its own may call it too.
inline void open_help() { qubix_help_open(); }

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

    /// False when it can't be opened: not Linux, the emulator without
    /// QUBIX_HARDWARE=real, no such device, another app has it, or a mode other than 0 to 3.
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
    /// A field moves with its number, as into a form; the one it left has none.
    Field(Field &&other) noexcept : id_(std::exchange(other.id_, -1)) {}
    Field &operator=(Field &&other) noexcept {
        std::swap(id_, other.id_);
        return *this;
    }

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
        if (rect.w <= 0 || rect.h <= 0) return;
        if (rgb.size() >= static_cast<uint64_t>(rect.w) * static_cast<uint64_t>(rect.h) * 3) qubix_image(raw_, rect, rgb.data());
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
    /// Between the parts of a screen, as screen_gap.
    screen = QUBIX_SPACE_SCREEN,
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

    /// Keeps the selection on a row of a list that has count rows now, and in view.
    void clamp(size_t count) {
        qubix_list_state state = raw();
        qubix_list_clamp(&state, count);
        selected = state.selected;
        top = state.top;
    }

    /// The first row in view.
    size_t first(size_t count) const {
        qubix_list_state state = raw();
        return qubix_list_first(&state, count);
    }

    /// Moves the selection by a number of rows, such as a page of them, stopping at the first
    /// and the last row. None when it was there already.
    std::optional<ListEvent> move_by(int32_t steps, size_t count) {
        qubix_list_state state = raw();
        uint32_t happened = qubix_list_move_by(&state, steps, count);
        selected = state.selected;
        top = state.top;
        if (happened == QUBIX_LIST_NONE) return std::nullopt;
        return ListEvent{ListEvent::select, selected};
    }
};

/// What a key did to tabs: chose another, or would have but they are disabled.
struct TabsEvent {
    enum Kind { select, disabled } kind;
    /// The chosen tab.
    size_t index;
};

/// The chosen one of a few options side by side, such as tabs or the pages of a screen.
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
    /// The options are pages, which turn as on Home: L and M turn them too, with Fn or without. A
    /// held key stops at the first and the last page, and a new press goes round.
    bool pages = false;
    /// A text field has the letters, so only the arrows, Page Up and Page Down move.
    bool typing = false;

    qubix_tabs_state raw() const { return {static_cast<uint32_t>(selected), wrap, vertical, disabled}; }

    std::optional<TabsEvent> handle_key(const Key &key, size_t count) {
        qubix_tabs_state state = raw();
        return answer(state, qubix_tabs_key_with(&state, key, count, pages, typing));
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
/// A quiet dotted line across a chart at a value, with a short label at its left, such as "-70".
/// A value outside the chart has no line.
struct ChartGuide {
    int32_t value;
    std::string_view label = {};
};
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
    /// Between bars: tiny lets 30 or more bars fit. Bars that still don't fit narrow it.
    Space gap = Space::medium;
    /// Up to QUBIX_MAX_CHART_GUIDES lines. The widest label takes its room from the plot.
    std::span<const ChartGuide> guides = {};
    /// The colour of the values that neither the cursor nor the threshold lights.
    Role unlit = Role::main;
};
struct SplitOptions {
    /// The first pane's part of the room, from 0 to 100.
    uint8_t share = 50;
    /// The first pane over the second, instead of beside it.
    bool stacked = false;
    bool disabled = false;
};

// What an app is made of above the C interface, as the kit has it in Zig: the action a key asks
// for, key bindings and the hints they give, the screen a view returns, controls, forms and a
// question with named answers. Screens that open from a menu and the registration of the root
// with QUBIX_APP come after the Ui.

/// What a key asks for. Screens and apps return the same actions: a parent handles back by
/// returning to its previous screen, and at the root back and quit end the app. Zig calls stay
/// .none.
enum class Action { stay, back, quit };

/// The key of a binding: a direction is its letter, F, X, Z or C, or the arrow that Fn gives
/// with it. Where letters type, as in a text field, use the arrow alone: Trigger::named(QUBIX_KEY_UP).
struct Trigger {
    enum class Kind : uint8_t { up, down, left, right, named, character };
    Kind kind = Kind::named;
    uint32_t value = 0;

    static constexpr Trigger named(uint32_t key) { return {Kind::named, key}; }
    static constexpr Trigger character(char key) { return {Kind::character, static_cast<uint8_t>(key)}; }

    constexpr bool operator==(const Trigger &) const = default;

    constexpr bool is_direction() const { return kind < Kind::named; }

    /// The arrow of a direction; other keys stay.
    constexpr Trigger arrow() const {
        constexpr uint32_t arrows[] = {QUBIX_KEY_UP, QUBIX_KEY_DOWN, QUBIX_KEY_LEFT, QUBIX_KEY_RIGHT};
        return is_direction() ? named(arrows[static_cast<int>(kind)]) : *this;
    }

    bool matches(const Key &key) const {
        static constexpr char letters[] = {'f', 'x', 'z', 'c'};
        if (is_direction())
            return (is_character(key) && key.character == letters[static_cast<int>(kind)]) || key.named == arrow().value;
        if (kind == Kind::named) return key.named == value;
        return is_character(key) && key.character == value;
    }

    /// The key as the hint bar names it, such as "Ent" or "Fn+L".
    std::string_view badge() const {
        static constexpr std::string_view letters[] = {"F", "X", "Z", "C"};
        static constexpr std::array<char, 128> ascii = [] {
            std::array<char, 128> all{};
            for (size_t index = 0; index < all.size(); index++) all[index] = static_cast<char>(index >= 'a' && index <= 'z' ? index - 'a' + 'A' : index);
            return all;
        }();
        if (is_direction()) return letters[static_cast<int>(kind)];
        if (kind == Kind::character) return value < ascii.size() ? std::string_view(&ascii[value], 1) : "?";
        switch (value) {
        case QUBIX_KEY_ENTER: return "Ent";
        case QUBIX_KEY_SPACE: return "Spc";
        case QUBIX_KEY_BACKSPACE: return "Bksp";
        case QUBIX_KEY_DELETE: return "Del";
        case QUBIX_KEY_INSERT: return "Ins";
        case QUBIX_KEY_UP: return "Fn+F";
        case QUBIX_KEY_DOWN: return "Fn+X";
        case QUBIX_KEY_LEFT: return "Fn+Z";
        case QUBIX_KEY_RIGHT: return "Fn+C";
        case QUBIX_KEY_PGUP: return "Fn+L";
        case QUBIX_KEY_PGDN: return "Fn+M";
        case QUBIX_KEY_ESC: return "Esc";
        case QUBIX_KEY_TAB: return "Tab";
        case QUBIX_KEY_HOME: return "Home";
        case QUBIX_KEY_END: return "End";
        case QUBIX_KEY_HELP: return "Help";
        case QUBIX_KEY_MUTE: return "Mute";
        case QUBIX_KEY_QUIETER: return "Quieter";
        case QUBIX_KEY_LOUDER: return "Louder";
        case QUBIX_KEY_DARKER: return "Darker";
        case QUBIX_KEY_BRIGHTER: return "Brighter";
        case QUBIX_KEY_SCREENSHOT: return "Screenshot";
        case QUBIX_KEY_PLAY: return "Play";
        case QUBIX_KEY_PREVIOUS: return "Previous";
        case QUBIX_KEY_NEXT: return "Next";
        case QUBIX_KEY_F1: return "F1";
        case QUBIX_KEY_F2: return "F2";
        case QUBIX_KEY_F3: return "F3";
        case QUBIX_KEY_F4: return "F4";
        case QUBIX_KEY_F5: return "F5";
        case QUBIX_KEY_F6: return "F6";
        case QUBIX_KEY_F7: return "F7";
        case QUBIX_KEY_F8: return "F8";
        case QUBIX_KEY_F9: return "F9";
        case QUBIX_KEY_F10: return "F10";
        case QUBIX_KEY_F11: return "F11";
        case QUBIX_KEY_F12: return "F12";
        default: return key_name(Key{value, 0, true, false, false, false, false, false, false});
        }
    }
};

namespace trigger {
inline constexpr Trigger up{Trigger::Kind::up};
inline constexpr Trigger down{Trigger::Kind::down};
inline constexpr Trigger left{Trigger::Kind::left};
inline constexpr Trigger right{Trigger::Kind::right};
inline constexpr Trigger enter = Trigger::named(QUBIX_KEY_ENTER);
inline constexpr Trigger esc = Trigger::named(QUBIX_KEY_ESC);
inline constexpr Trigger tab = Trigger::named(QUBIX_KEY_TAB);
inline constexpr Trigger space = Trigger::named(QUBIX_KEY_SPACE);
} // namespace trigger

/// A key, the action it stands for and the hint that names it, in one place.
template <class A> struct Binding {
    A action;
    Trigger key;
    /// What the hint bar says. Empty: the key works, and no hint names it.
    std::string_view label;
    /// Held, it acts again with each repeat, as moving does. Otherwise only a fresh press acts.
    bool repeats = false;

    /// A key that acts once for each press, such as Enter to open or Esc to go back.
    static constexpr Binding press(A action, Trigger key, std::string_view label) { return {action, key, label, false}; }
    /// A key that acts again while it is held, such as a direction.
    static constexpr Binding repeatable(A action, Trigger key, std::string_view label) { return {action, key, label, true}; }

    /// Going down without Ctrl, Alt, Shift, Sym or Fn, and a repeat only for a key that repeats.
    bool matches(const Key &key) const {
        if (!key.down || (key.repeat && !repeats)) return false;
        if (key.ctrl || key.alt || key.shift || key.sym || key.function) return false;
        return this->key.matches(key);
    }
};

/// A hint of the bar: text of the app's own, or the keys of a binding, one or two in a badge
/// such as "F/X", and what they do.
struct HintItem {
    enum class Keys : uint8_t { text, one, two };
    Keys keys = Keys::text;
    std::string_view text{};
    Trigger first{}, second{};
    std::string_view action{};

    /// A hint written by hand, such as "1-8".
    static constexpr HintItem written(std::string_view key, std::string_view action) { return {Keys::text, key, {}, {}, action}; }
    static constexpr HintItem one(Trigger key, std::string_view action) { return {Keys::one, {}, key, {}, action}; }
    static constexpr HintItem two(Trigger first, Trigger second, std::string_view action) { return {Keys::two, {}, first, second, action}; }

    /// The badge: two keys share what their names start with, so Page Up and Page Down give
    /// "Fn+L/M".
    std::string badge() const {
        if (keys == Keys::text) return std::string(text);
        if (keys == Keys::one) return std::string(first.badge());
        std::string_view one = first.badge(), other = second.badge();
        size_t common = 0;
        while (common < one.size() && common < other.size() && one[common] == other[common]) common++;
        size_t plus = one.substr(0, common).rfind('+');
        size_t shared = plus == std::string_view::npos ? 0 : plus + 1;
        return std::string(one) + "/" + std::string(other.substr(shared));
    }
};

/// The hints of a screen, in the order the bar shows them: a value that can be kept, combined
/// and returned from a view.
class Hints {
  public:
    void push(const HintItem &item) {
        if (count_ == items_.size()) return qubix_limit_reached(QUBIX_LIMIT_HINTS, items_.size());
        items_[count_++] = item;
    }
    /// These hints and one more, written by hand.
    Hints with(std::string_view key, std::string_view action) const {
        Hints hints = *this;
        hints.push(HintItem::written(key, action));
        return hints;
    }
    /// These hints, then those of another part, such as a control's and then the screen's.
    Hints concat(const Hints &other) const {
        Hints hints = *this;
        for (const HintItem &item : other) hints.push(item);
        return hints;
    }
    const HintItem *begin() const { return items_.data(); }
    const HintItem *end() const { return items_.data() + count_; }
    size_t size() const { return count_; }
    bool empty() const { return count_ == 0; }

  private:
    std::array<HintItem, QUBIX_MAX_HINTS> items_{};
    size_t count_ = 0;
};

/// The bindings of a screen, in order: match gives the action of the first one a key acts on,
/// and hints names them for the hint bar, so a hint can't name a key that does something else.
/// A remap changes the key and its hint together; a new label or a group, such as "F/X Select"
/// for two directions, changes only what the bar shows.
template <class A, size_t N> class Bindings {
  public:
    constexpr explicit Bindings(std::array<Binding<A>, N> table) : table_(table) { partner_.fill(-1); }

    const Binding<A> *get(A action) const {
        int at = index(action);
        return at < 0 ? nullptr : &table_[static_cast<size_t>(at)];
    }

    /// The action of the first binding the key acts on.
    std::optional<A> match(const Key &key) const {
        for (const Binding<A> &binding : table_)
            if (binding.matches(key)) return binding.action;
        return std::nullopt;
    }

    /// The same bindings, with another key for one action. Its hint names the new key.
    constexpr Bindings remap(A action, Trigger key) const {
        Bindings copy = *this;
        if (int at = index(action); at >= 0) copy.table_[static_cast<size_t>(at)].key = key;
        return copy;
    }
    /// The same bindings, with another hint for one action; an empty label hides it.
    constexpr Bindings relabel(A action, std::string_view label) const {
        Bindings copy = *this;
        if (int at = index(action); at >= 0) copy.table_[static_cast<size_t>(at)].label = label;
        return copy;
    }
    /// The same bindings, each direction on its arrow alone, for where the letters type.
    constexpr Bindings arrows_only() const {
        Bindings copy = *this;
        for (Binding<A> &binding : copy.table_) binding.key = binding.key.arrow();
        return copy;
    }
    /// The same bindings, with one hint for two actions, such as "F/X Select".
    constexpr Bindings group(A first, A second, std::string_view label) const {
        Bindings copy = relabel(first, label);
        if (int one = index(first), other = index(second); one >= 0 && other >= 0) copy.partner_[static_cast<size_t>(one)] = other;
        return copy;
    }

    /// A hint for each binding with a label, in order. A group gives one hint.
    Hints hints() const {
        Hints hints;
        for (size_t at = 0; at < N; at++) {
            const Binding<A> &binding = table_[at];
            if (binding.label.empty() || std::find(partner_.begin(), partner_.end(), static_cast<int>(at)) != partner_.end()) continue;
            if (partner_[at] >= 0) hints.push(HintItem::two(binding.key, table_[static_cast<size_t>(partner_[at])].key, binding.label));
            else hints.push(HintItem::one(binding.key, binding.label));
        }
        return hints;
    }

  private:
    constexpr int index(A action) const {
        for (size_t at = 0; at < N; at++)
            if (table_[at].action == action) return static_cast<int>(at);
        return -1;
    }

    std::array<Binding<A>, N> table_;
    std::array<int, N> partner_{};
};

/// A question over the screen, which takes the keys while it is open, and its hints, which
/// replace the screen's.
struct Modal {
    Element content{};
    Hints hints{};
};

/// How a long title is cut: keeping its end, as for a path, and a suffix that stays whole, such
/// as the input language.
struct TitleFit {
    bool keep_end = false;
    std::string_view suffix{};
};

/// What a view returns: everything on the screen for this frame, which the kit lays out and
/// paints once the view returns. Text made in the view comes from b.format, so it lasts as long
/// as the frame.
struct Screen {
    /// The title bar, with the device status on its right. None leaves its room to the body.
    std::optional<std::string_view> title{};
    TitleFit title_fit{};
    /// What is between the bars: one element. A row or a column holds several.
    Element body{};
    /// The hint bar, usually from the bindings that handle the keys.
    Hints hints{};
    /// The page dots at the right end of the hint bar: their count and the current one.
    std::optional<std::pair<uint32_t, uint32_t>> pages{};
    /// The text field that has the keys: while it spells a word its hints replace the screen's.
    const Field *focus = nullptr;
    /// A question over the screen, which takes the keys while it is open.
    std::optional<Modal> modal{};
    std::optional<std::string_view> notification{};
    /// Details over the bottom of an element, and a short explanation beside one.
    std::optional<std::pair<Element, Element>> sheet{}, popover{};
    /// The body fills the whole room between the bars, without the standard margins.
    bool edge_to_edge = false;
    /// What the title bar shows on the right, for this screen only.
    std::optional<Status> status{};
};

/// A question with two answers, such as "Reset the count?" with Keep and Reset. While it is
/// open it takes every key, so nothing reaches the screen behind it, and it says which answer
/// was given by name, so the meaning stays when the buttons change places. Z and C move, Enter
/// gives the selected answer and Esc cancels. Only a key pressed while it is open counts.
class Confirmation {
  public:
    /// An answer: the one that does the thing asked about, or the one that leaves it.
    enum class Choice { confirm, cancel };
    /// What a key did: the question stays open, or the user cancelled or confirmed.
    enum class Outcome { pending, cancelled, confirmed };
    enum class Command { previous, next, choose, cancel };
    using Keys = Bindings<Command, 4>;

    /// Z/C move, Enter chooses and Esc cancels; Esc's hint names the cancel answer,
    /// such as "Esc Keep".
    static constexpr Keys default_keys = Keys({{
        Binding<Command>::repeatable(Command::previous, trigger::left, ""),
        Binding<Command>::repeatable(Command::next, trigger::right, ""),
        Binding<Command>::press(Command::choose, trigger::enter, "Choose"),
        Binding<Command>::press(Command::cancel, trigger::esc, ""),
    }}).group(Command::previous, Command::next, "Move");

    /// The answer that starts selected. It has no default, so leaving it out of the options
    /// doesn't compile.
    struct Starting {
        Choice choice;
        constexpr Starting(Choice choice) : choice(choice) {}
    };

    struct Options {
        std::string message{};
        std::string confirm_label{};
        std::string cancel_label{};
        /// The answer that starts selected, and so what a fresh Enter gives: each caller says which.
        Starting default_choice;
        bool confirm_first = false;
        /// The confirm answer shows but can't be given, such as Apply before every choice is made.
        bool confirm_disabled = false;
        Keys keys = default_keys;
    };

    explicit Confirmation(Options options) : options_(std::move(options)), selected(options_.default_choice.choice) {}

    const std::string &message() const { return options_.message; }
    bool confirm_disabled() const { return options_.confirm_disabled; }

    /// The answers in the order they show, left to right.
    std::array<Choice, 2> answers() const {
        if (options_.confirm_first) return {Choice::confirm, Choice::cancel};
        return {Choice::cancel, Choice::confirm};
    }
    std::string_view label(Choice choice) const { return choice == Choice::confirm ? options_.confirm_label : options_.cancel_label; }
    /// Where the selected answer shows: 0 on the left, 1 on the right.
    size_t selected_index() const { return answers()[0] == selected ? 0 : 1; }

    /// Takes every key while the question is open. A key it doesn't use, or one held from
    /// before, keeps the question open and reaches nothing else.
    Outcome handle_key(const Key &key) {
        std::optional<Key> own = held_.filter(key);
        std::optional<Command> action = own ? options_.keys.match(*own) : std::nullopt;
        if (!action) return Outcome::pending;
        switch (*action) {
        case Command::previous: selected = answers()[0]; break;
        case Command::next: selected = answers()[1]; break;
        case Command::choose:
            if (selected == Choice::cancel) return Outcome::cancelled;
            if (!options_.confirm_disabled) return Outcome::confirmed;
            break;
        case Command::cancel: return Outcome::cancelled;
        }
        return Outcome::pending;
    }

    /// The hints while the question is open. They last as long as the question.
    Hints hints() const {
        Keys shown = options_.keys;
        // A disabled answer offers no Enter.
        if (options_.confirm_disabled && selected == Choice::confirm) shown = shown.relabel(Command::choose, "");
        if (shown.get(Command::cancel)->label.empty()) shown = shown.relabel(Command::cancel, label(Choice::cancel).substr(0, 16));
        return shown.hints();
    }

  private:
    Options options_;
    HeldKeys held_;

  public:
    Choice selected;
};

/// What a key did to a control: the same three answers as a text field gives.
using Outcome = FieldOutcome;

/// A number between two limits that Z and C move by a step, and that stays at a limit, as
/// kit.SliderState and kit.StepperState in Zig. A slider shows a track, a stepper its number.
struct RangeState {
    enum class Command { less, more };
    using Keys = Bindings<Command, 2>;
    /// Z or the left arrow for less, C or the right arrow for more. Both repeat while held.
    static constexpr Keys default_keys = Keys({{
        Binding<Command>::repeatable(Command::less, trigger::left, "-"),
        Binding<Command>::repeatable(Command::more, trigger::right, "+"),
    }});

    int32_t value = 0;
    int32_t min = 0;
    int32_t max = 100;
    int32_t step = 1;
    /// Shown muted. Its keys are taken and change nothing, and no hint offers them.
    bool disabled = false;
    Keys keys = default_keys;

    /// A value outside the limits starts at the nearest one.
    static RangeState of(int32_t min, int32_t max, int32_t step, int32_t value) {
        return {.value = std::clamp(value, min, max), .min = min, .max = max, .step = std::max(1, step)};
    }

    Outcome handle_key(const Key &key) {
        std::optional<Command> action = keys.match(key);
        if (!action) return Outcome::ignored;
        if (disabled) return Outcome::used;
        int64_t next = *action == Command::less ? std::max<int64_t>(min, int64_t{value} - step) : std::min<int64_t>(max, int64_t{value} + step);
        if (next == value) return Outcome::used;
        value = static_cast<int32_t>(next);
        return Outcome::changed;
    }
    Hints hints() const { return disabled ? Hints{} : keys.hints(); }
    /// How far the value is from the lower limit to the upper one, from 0 to 100.
    uint8_t percent() const {
        if (max <= min) return 100;
        return static_cast<uint8_t>((int64_t{value} - min) * 100 / (int64_t{max} - min));
    }
    qubix_range raw() const { return {value, min, max, disabled}; }
};
struct SliderState : RangeState {};
struct StepperState : RangeState {};

/// A setting that is on or off. Enter turns it over, once for each press.
struct ToggleState {
    enum class Command { toggle };
    using Keys = Bindings<Command, 1>;
    static constexpr Keys default_keys = Keys({{Binding<Command>::press(Command::toggle, trigger::enter, "Toggle")}});

    bool value = false;
    bool disabled = false;
    Keys keys = default_keys;

    Outcome handle_key(const Key &key) {
        if (!keys.match(key)) return Outcome::ignored;
        if (disabled) return Outcome::used;
        value = !value;
        return Outcome::changed;
    }
    Hints hints() const { return disabled ? Hints{} : keys.hints(); }
};
/// A setting that applies at once, such as Wi-Fi.
struct SwitchState : ToggleState {};
/// An item to include, such as a file to copy.
struct CheckboxState : ToggleState {};

/// One of a few options side by side, such as a mode. Z and C choose; past the last comes the
/// first again.
struct ChoiceState {
    enum class Command { previous, next };
    using Keys = Bindings<Command, 2>;
    static constexpr Keys default_keys = Keys({{
        Binding<Command>::repeatable(Command::previous, trigger::left, ""),
        Binding<Command>::repeatable(Command::next, trigger::right, ""),
    }}).group(Command::previous, Command::next, "Choose");

    /// The names of the options. They must last as long as the state.
    std::span<const std::string_view> labels{};
    size_t value = 0;
    bool wrap = true;
    bool disabled = false;
    Keys keys = default_keys;

    Outcome handle_key(const Key &key) {
        std::optional<Command> action = keys.match(key);
        if (!action) return Outcome::ignored;
        size_t count = labels.size();
        if (disabled || count < 2) return Outcome::used;
        // The options may be fewer since the last key. It goes on from the one that shows.
        size_t before = std::min(value, count - 1);
        if (*action == Command::previous) value = before > 0 ? before - 1 : wrap ? count - 1 : 0;
        else value = before + 1 < count ? before + 1 : wrap ? 0 : before;
        return value == before ? Outcome::used : Outcome::changed;
    }
    Hints hints() const { return disabled || labels.size() < 2 ? Hints{} : keys.hints(); }
    /// The name of the chosen option: the last one when there are fewer now, and "" when there are none.
    std::string_view label() const { return labels.empty() ? "" : labels[std::min(value, labels.size() - 1)]; }
};

/// The control of a field of a form.
using Control = std::variant<SliderState, StepperState, SwitchState, CheckboxState, ChoiceState, Field>;

/// Fields declared once, each with a name, a label and a control. The form keeps the focus,
/// gives each key to the focused control first, and moves the focus with F/X, or with the
/// arrows where a text field has the letters, and with Tab. A change says which field by name,
/// so a new label or another order changes nothing.
template <class Name> class Form {
  public:
    /// What a key did: nothing for the form, a key it took with no change, such as moving the
    /// focus, or a change of this field's value.
    struct Event {
        enum Kind { ignored, used, changed } kind;
        Name field{};
        bool operator==(const Event &) const = default;
    };
    enum class Command { previous, next, tab };
    using Keys = Bindings<Command, 3>;
    /// F/X or the arrows move to the field above or below and stop at the ends. Tab goes to the
    /// next one, and from the last to the first.
    static constexpr Keys default_keys = Keys({{
        Binding<Command>::repeatable(Command::previous, trigger::up, ""),
        Binding<Command>::repeatable(Command::next, trigger::down, ""),
        Binding<Command>::press(Command::tab, trigger::tab, ""),
    }}).group(Command::previous, Command::next, "Field");

    struct Entry {
        Name name;
        std::string_view label;
        Control control;
        bool invalid = false;
    };

    Keys keys = default_keys;

    /// Fields with a name, a label and the control with its first value.
    template <class... Controls> explicit Form(std::tuple<Name, std::string_view, Controls>... fields) {
        (fields_.push_back(Entry{std::get<0>(fields), std::get<1>(fields), Control(std::move(std::get<2>(fields)))}), ...);
    }

    const std::vector<Entry> &fields() const { return fields_; }
    size_t focus_index() const { return focus_; }
    Name focus() const { return fields_[focus_].name; }

    /// The control of a field, to read or change it, such as std::get<SliderState>(form.control(Name::volume)).value.
    Control &control(Name name) { return fields_[at(name)].control; }
    const Control &control(Name name) const { return fields_[at(name)].control; }

    /// The text field that has the keys, for the screen's focus.
    const qubix::Field *text_focus() const { return std::get_if<qubix::Field>(&fields_[focus_].control); }

    /// Moves the focus. A text field that loses it drops a word half spelled.
    void set_focus(Name name) {
        size_t to = at(name);
        if (to == focus_) return;
        if (auto *field = std::get_if<qubix::Field>(&fields_[focus_].control)) field->leave();
        focus_ = to;
    }
    /// Marks a field wrong and gives it the focus, as when a check before saving fails.
    void reject(Name name) {
        fields_[at(name)].invalid = true;
        set_focus(name);
    }

    /// Gives the key to the focused control, then moves the focus. Every key goes to the
    /// control, releases too, as a text field's input method needs.
    Event handle_key(const Key &key) {
        Entry &field = fields_[focus_];
        Outcome outcome = std::visit([&](auto &control) { return control_key(control, key); }, field.control);
        if (outcome == Outcome::changed) {
            field.invalid = false;
            return {Event::changed, field.name};
        }
        if (outcome == Outcome::used) return {Event::used};
        if (fields_.size() < 2) return {Event::ignored};
        size_t last = fields_.size() - 1;
        std::optional<Command> action = active_keys().match(key);
        if (!action) return {Event::ignored};
        size_t to = *action == Command::previous ? (focus_ > 0 ? focus_ - 1 : 0)
                    : *action == Command::next   ? std::min(focus_ + 1, last)
                    : focus_ == last             ? 0
                                                 : focus_ + 1;
        set_focus(fields_[to].name);
        return {Event::used};
    }

    /// The hints of the form's keys, then those of the focused control.
    Hints hints() const {
        Hints own = fields_.size() > 1 ? active_keys().hints() : Hints{};
        return own.concat(std::visit([](const auto &control) { return control_hints(control); }, fields_[focus_].control));
    }

  private:
    static Outcome control_key(qubix::Field &field, const Key &key) { return field.key(key); }
    template <class State> static Outcome control_key(State &state, const Key &key) { return state.handle_key(key); }
    // A text field has the letters, and its word's hints come with the screen's focus.
    static Hints control_hints(const qubix::Field &) { return {}; }
    template <class State> static Hints control_hints(const State &state) { return state.hints(); }

    size_t at(Name name) const {
        for (size_t index = 0; index < fields_.size(); index++)
            if (fields_[index].name == name) return index;
        return 0;
    }
    Keys active_keys() const { return text_focus() ? keys.arrows_only() : keys; }

    std::vector<Entry> fields_;
    size_t focus_ = 0;
};

/// A field of a form: its name, its label and its control with its first value.
template <class Name, class Control> std::tuple<Name, std::string_view, Control> field(Name name, std::string_view label, Control control) {
    return {name, label, std::move(control)};
}

/// One frame built with the Ui. It starts when the Ui is made, over what the canvas has, and
/// is laid out and painted when the Ui goes out of scope:
///
///     {
///         qubix::Ui ui(canvas, context);
///         ui.title("Find");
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
    template <class Row> Element window_of(const ListState &state, std::span<const Row> shown, size_t total, ListOptions options) {
        qubix_list_state raw = state.raw();
        std::array<qubix_list_entry_with, QUBIX_MAX_LIST_ITEMS> entries;
        size_t count = std::min(shown.size(), entries.size());
        for (size_t index = 0; index < count; index++) entries[index] = entry_with(shown[index]);
        qubix_list_options raw_options{options.scroll_bar, options.compact, options.disabled, options.dense};
        return Element(qubix_ui_list_window_with(&raw, entries.data(), count, total, raw_options));
    }
    template <class Row> Element list_of(const ListState &state, std::span<const Row> rows, ListOptions options) {
        size_t first = state.first(rows.size());
        size_t shown = state.rows == 0 ? rows.size() - first : std::min(first + state.rows, rows.size()) - first;
        return window_of(state, rows.subspan(first, shown), rows.size(), options);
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
    /// Hints from bindings, such as a control's, as Ui.addHints does in Zig.
    void add_hints(const Hints &shown) {
        for (const HintItem &item : shown) hint(item.badge(), item.action);
    }
    void hints(std::span<const Hint> all) {
        for (const Hint &each : all) hint(each.key, each.action);
    }
    void hints(std::initializer_list<Hint> all) { hints(std::span(all.begin(), all.size())); }
    /// Keys that work here beside those of the hint bar, for the help that Fn+H opens, such as
    /// "Ctrl+S" and "Save". The hints are in it already.
    void help(std::span<const Hint> others) {
        for (const Hint &each : others) {
            qubix_hint raw{each.key.data(), each.key.size(), each.action.data(), each.action.size()};
            qubix_ui_help(&raw, 1);
        }
    }
    void help(std::initializer_list<Hint> others) { help(std::span(others.begin(), others.size())); }
    /// This screen handles Fn+H itself, QUBIX_KEY_HELP, such as to show a guide of its own.
    void own_help() { qubix_ui_own_help(); }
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
        if (static_cast<size_t>(written.size) > room) qubix_limit_reached(QUBIX_LIMIT_FORMATTED_TEXT, printed_.size());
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
        if (!copy) {
            qubix_limit_reached(QUBIX_LIMIT_PAINT_DATA, kept_.size());
            return Element();
        }
        qubix_paint call = [](qubix_canvas *raw, qubix_rect rect, const qubix_theme *theme, void *pointer) {
            Canvas canvas(raw);
            draw(canvas, rect, *theme, *static_cast<const Data *>(pointer));
        };
        return Element(qubix_ui_paint(call, const_cast<Data *>(copy)));
    }

    /// The rows in view of a list of names. The state says which is selected and how many show.
    Element list(const ListState &state, std::span<const std::string_view> names, ListOptions options = {}) { return list_of(state, names, options); }
    Element list(const ListState &state, std::span<const ListItem> items, ListOptions options = {}) { return list_of(state, items, options); }
    /// The rows in view of a list too long to pass whole, such as a log: shown has the names from
    /// state.first(total) on, and total counts every row. Only those rows are made.
    Element list_window(const ListState &state, std::span<const std::string_view> shown, size_t total, ListOptions options = {}) {
        return window_of(state, shown, total, options);
    }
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
        std::array<qubix_chart_guide, QUBIX_MAX_CHART_GUIDES> guides;
        size_t count = std::min(options.guides.size(), guides.size());
        for (size_t index = 0; index < count; index++) guides[index] = {options.guides[index].value, string(options.guides[index].label)};
        qubix_chart_options raw{options.low, options.high, index_or_none(options.cursor), static_cast<uint32_t>(options.style), options.disabled,
                                options.threshold.value_or(missing_sample), options.gap == Space::none ? -1 : static_cast<int32_t>(options.gap), static_cast<uint32_t>(options.unlit), guides.data(), count};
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

/// A copy of text that lasts until the frame ends, for a title or a hint made in the view.
    /// Empty when the frame has no room.
    std::string_view keep_text(std::string_view text) {
        size_t length = 0;
        const char *kept = qubix_ui_keep(text.data(), text.size(), &length);
        return kept ? std::string_view(kept, length) : std::string_view();
    }
    /// Formatted text that lasts until the frame ends, such as a title with a count.
    template <class... Arguments> std::string_view format(std::format_string<Arguments...> pattern, Arguments &&...arguments) {
        return keep_text(std::format(pattern, std::forward<Arguments>(arguments)...));
    }

    /// A question for the screen's modal, as b.dialog(question) is in Zig: its box, with the
    /// selected answer filled, and the hints of the keys that answer it.
    Modal question(const Confirmation &question) {
        auto order = question.answers();
        std::array<qubix_string, 2> labels{string(question.label(order[0])), string(question.label(order[1]))};
        qubix_tabs_state focus = TabsState{.selected = question.selected_index()}.raw();
        int32_t disabled = !question.confirm_disabled() ? -1 : order[0] == Confirmation::Choice::confirm ? 0 : 1;
        const std::string &message = question.message();
        Element box(qubix_ui_dialog_box(message.data(), message.size(), labels.data(), labels.size(), &focus, disabled));
        Hints kept;
        for (HintItem item : question.hints()) {
            item.action = keep_text(item.action);
            kept.push(item);
        }
        return {box, kept};
    }

    /// A slider's track with its number beside it, as a form shows it.
    Element slider_value(const RangeState &state) {
        qubix_range raw = state.raw();
        return Element(qubix_ui_slider_value(&raw));
    }
    /// The number of a stepper between marks that say which way it can still go.
    Element stepper(const RangeState &state) {
        qubix_range raw = state.raw();
        return Element(qubix_ui_stepper(&raw));
    }
    /// The options of a choice side by side, the chosen one filled.
    Element choice(const ChoiceState &state) {
        Strings strings;
        size_t count = fill(strings, state.labels);
        return Element(qubix_ui_choice(strings.data(), count, static_cast<uint32_t>(state.value), state.disabled));
    }
    /// The look of a text field: without its cursor where another has the keys, framed when the
    /// screen found it wrong, or read only.
    struct InputLook {
        bool active = true;
        bool invalid = false;
        bool read_only = false;
    };
    Element input_with(const Field &field, std::string_view prompt, InputLook look) {
        return Element(qubix_ui_input_with(field.id(), prompt.data(), prompt.size(), look.active, look.invalid, look.read_only));
    }

    /// The rows of a form: each field's label, marked where the focus is, and its control.
    template <class Name> Element form(const Form<Name> &form) {
        int32_t label_width = 0;
        for (const auto &field : form.fields()) label_width = std::max(label_width, text_width(field.label));
        Element rows = column().gap(Space::screen);
        for (size_t index = 0; index < form.fields().size(); index++) {
            const auto &field = form.fields()[index];
            bool focused = index == form.focus_index();
            Element shown = std::visit([&](const auto &control) { return control_of(control, focused, field.invalid); }, field.control);
            rows.child(Element(qubix_ui_form_field(field.label.data(), field.label.size(), label_width, shown.handle(), focused, field.invalid)));
        }
        return rows;
    }

    /// Puts what a view returned on the screen.
    void show(const Screen &screen) {
        if (screen.status) status = *screen.status;
        std::vector<std::string> badges, modal_badges;
        std::vector<qubix_hint> hints = raw_hints(screen.hints, badges);
        std::vector<qubix_hint> modal_hints = screen.modal ? raw_hints(screen.modal->hints, modal_badges) : std::vector<qubix_hint>{};
        auto optional = [](std::optional<std::string_view> text) { return text ? string(*text) : qubix_string{nullptr, 0}; };
        auto [pages, page] = screen.pages.value_or(std::pair<uint32_t, uint32_t>{0, 0});
        auto handles = [](std::optional<std::pair<Element, Element>> layer) {
            return layer ? std::pair{layer->first.handle(), layer->second.handle()} : std::pair{-1, -1};
        };
        auto [sheet_over, sheet_content] = handles(screen.sheet);
        auto [popover_beside, popover_content] = handles(screen.popover);
        qubix_screen raw{
            .title = optional(screen.title),
            .title_keep = screen.title_fit.keep_end ? uint32_t{QUBIX_KEEP_END} : uint32_t{QUBIX_KEEP_START},
            .title_suffix = string(screen.title_fit.suffix),
            .body = screen.body.handle(),
            .edge_to_edge = screen.edge_to_edge,
            .hints = hints.data(),
            .hint_count = hints.size(),
            .pages = pages,
            .page = page,
            .focus = screen.focus ? screen.focus->id() : -1,
            .modal = screen.modal ? screen.modal->content.handle() : -1,
            .modal_hints = modal_hints.data(),
            .modal_hint_count = modal_hints.size(),
            .notification = optional(screen.notification),
            .sheet_over = sheet_over,
            .sheet_content = sheet_content,
            .popover_beside = popover_beside,
            .popover_content = popover_content,
            .status = nullptr,
        };
        qubix_ui_screen(&raw);
    }

  private:
    static std::vector<qubix_hint> raw_hints(const Hints &hints, std::vector<std::string> &badges) {
        badges.clear();
        for (const HintItem &item : hints) badges.push_back(item.badge());
        std::vector<qubix_hint> raw;
        size_t index = 0;
        for (const HintItem &item : hints) {
            const std::string &badge = badges[index++];
            raw.push_back({badge.data(), badge.size(), item.action.data(), item.action.size()});
        }
        return raw;
    }
    Element control_of(const SliderState &state, bool, bool) { return slider_value(state); }
    Element control_of(const StepperState &state, bool, bool) { return stepper(state); }
    Element control_of(const SwitchState &state, bool, bool) { return Element(qubix_ui_toggle_switch(state.value, "", 0, state.disabled)); }
    Element control_of(const CheckboxState &state, bool, bool) { return Element(qubix_ui_checkbox("", 0, state.value, false, state.disabled)); }
    Element control_of(const ChoiceState &state, bool, bool) { return choice(state); }
    Element control_of(const Field &field, bool focused, bool invalid) { return input_with(field, "", {.active = focused, .invalid = invalid}); }

  public:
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


// Screens that open from a menu, and the registration of the root.

/// A screen of an app, or the whole app: it handles keys and returns a Screen for each frame.
/// It may also have tick_interval, which gives std::optional<uint32_t>, and tick, which may
/// return an Action, such as quit when the work it waited for has ended, and focused(bool),
/// which hears when the app leaves the front and comes back.
template <class T>
concept Page = requires(T &page, const T &shown, const Key &key, Ui &b) {
    { page.handle_key(key) } -> std::same_as<Action>;
    { shown.view(b) } -> std::same_as<Screen>;
};

using Builder = Ui;

/// When a page wants its next tick, and its tick, for one that may have neither.
template <class T> auto tick_interval_of(const T &page) {
    if constexpr (requires { page.tick_interval(); }) return page.tick_interval();
    else return std::optional<uint32_t>{};
}
template <class T> auto tick_of(T &page, uint32_t elapsed_ms) {
    if constexpr (requires { { page.tick(elapsed_ms) } -> std::same_as<void>; }) {
        page.tick(elapsed_ms);
        return Action::stay;
    } else if constexpr (requires { page.tick(elapsed_ms); }) {
        return page.tick(elapsed_ms);
    } else {
        return Action::stay;
    }
}
/// Tells a page that has focused(bool) that the app left the front, or came back.
template <class T> void focused_of(T &page, bool on) {
    if constexpr (requires { page.focused(on); }) page.focused(on);
}

/// A page of any type, as a menu keeps it.
class AnyPage {
  public:
    virtual ~AnyPage() = default;
    virtual Action handle_key(const Key &key) = 0;
    virtual Screen view(Ui &b) const = 0;
    virtual std::optional<uint32_t> tick_interval() const = 0;
    virtual Action tick(uint32_t elapsed_ms) = 0;
    virtual void focused(bool on) = 0;
};

template <Page P> class PageOf final : public AnyPage {
  public:
    P page;
    Action handle_key(const Key &key) override { return page.handle_key(key); }
    Screen view(Ui &b) const override { return page.view(b); }
    std::optional<uint32_t> tick_interval() const override { return tick_interval_of(page); }
    Action tick(uint32_t elapsed_ms) override { return tick_of(page, elapsed_ms); }
    void focused(bool on) override { focused_of(page, on); }
};

/// A page of a menu: its name and its own state.
struct MenuPage {
    std::string_view label;
    std::unique_ptr<AnyPage> page;
};

/// A page of type P for a menu, with its own state, even when two use the same type.
template <Page P> MenuPage page(std::string_view label) { return {label, std::make_unique<PageOf<P>>()}; }

/// The screens of an app that open from one place, such as a menu, each with its own state for
/// as long as the app runs. One is open at a time: it gets the keys, the frames and the time,
/// and its back returns to where it was opened from. Work that goes on after a screen closes
/// belongs to the app.
class Navigation {
  public:
    template <class... Pages> explicit Navigation(Pages... pages) { (pages_.push_back(std::move(pages)), ...); }

    size_t size() const { return pages_.size(); }
    std::string_view label(size_t index) const { return pages_[index].label; }
    /// The open page, or none while the home has the screen.
    std::optional<size_t> current() const { return current_; }
    /// The state of a page, open or not, as the type it was declared with.
    template <Page P> P &page(size_t index) { return static_cast<PageOf<P> &>(*pages_[index].page).page; }

    /// Opens a page, and closes the one that is open first, also when it is the same one. A key
    /// that is down now, such as the Enter that opened it, gives it nothing until it is pressed again.
    void open(size_t index) {
        if (index >= pages_.size()) return;
        close();
        // Without an open page the keys that are down are the home's.
        held_.hand_over();
        current_ = index;
    }
    /// Closes the open page. It gets the releases of the keys still down, and keeps its state.
    void close() {
        if (!current_) return;
        size_t index = *current_;
        current_.reset();
        for (const Key &release : held_.hand_over()) pages_[index].page->handle_key(release);
    }
    /// Gives a key to the open page and returns what is left of its action: back closes the
    /// page. None when no page is open: the key is the home's.
    std::optional<Action> handle_key(const Key &key) {
        std::optional<Key> own = held_.filter(key);
        if (!own) return Action::stay;
        if (!current_) return std::nullopt;
        return after(pages_[*current_].page->handle_key(*own));
    }
    std::optional<Screen> view(Ui &b) const {
        if (!current_) return std::nullopt;
        return pages_[*current_].page->view(b);
    }
    /// When the open page wants time. A closed page gets none.
    std::optional<uint32_t> tick_interval() const { return current_ ? pages_[*current_].page->tick_interval() : std::nullopt; }
    /// Gives the time to the open page. Its back closes it, as a key's does.
    Action tick(uint32_t elapsed_ms) { return current_ ? after(pages_[*current_].page->tick(elapsed_ms)) : Action::stay; }
    /// The app has left the front, or is back. The open page first gets the releases of the keys
    /// still down, as those come up elsewhere, and then hears it.
    void focused(bool on) {
        auto releases = held_.hand_over();
        held_.forget();
        if (!current_) return;
        AnyPage &page = *pages_[*current_].page;
        for (const Key &release : releases) page.handle_key(release);
        page.focused(on);
    }

  private:
    /// Back from the open page closes it; any other action goes on.
    Action after(Action action) {
        if (action != Action::back) return action;
        close();
        return Action::stay;
    }

    std::vector<MenuPage> pages_;
    std::optional<size_t> current_;
    HeldKeys held_;
};

/// An app that is a menu of pages: F/X choose one, Enter opens it, and its back returns to the
/// same row. Esc on the menu goes back, which at the root ends the app.
class MenuApp {
  public:
    template <class... Pages> explicit MenuApp(std::string_view title, Pages... pages) : navigation(std::move(pages)...), title_(title) {
        menu_.rows = QUBIX_BODY_HEIGHT / QUBIX_ROW_HEIGHT;
    }

    Navigation navigation;
    /// The row the menu has selected.
    size_t selected() const { return menu_.selected; }

    Action handle_key(const Key &key) {
        if (std::optional<Action> action = navigation.handle_key(key)) return *action;
        std::optional<ListEvent> event = menu_.handle_key(key, navigation.size());
        if (event && event->kind == ListEvent::confirm) navigation.open(event->index);
        if (event && event->kind == ListEvent::cancel) return Action::back;
        return Action::stay;
    }
    std::optional<uint32_t> tick_interval() const { return navigation.tick_interval(); }
    Action tick(uint32_t elapsed_ms) { return navigation.tick(elapsed_ms); }
    void focused(bool on) { navigation.focused(on); }

    Screen view(Ui &b) const {
        if (std::optional<Screen> open = navigation.view(b)) return *open;
        std::vector<std::string_view> labels;
        for (size_t index = 0; index < navigation.size(); index++) labels.push_back(navigation.label(index));
        Hints hints;
        if (labels.size() > 1) hints.push(HintItem::two(trigger::up, trigger::down, "select"));
        if (!labels.empty()) hints.push(HintItem::one(trigger::enter, "open"));
        hints.push(HintItem::one(trigger::esc, "quit"));
        return {.title = title_, .body = b.list(menu_, labels, {.scroll_bar = true}), .hints = hints};
    }

  private:
    std::string_view title_;
    ListState menu_;
};

/// What the root's key callback gives the kit: true ends the app. A root that says it with a
/// bool, as the C callback does, may.
inline bool quits(Action action) { return action != Action::stay; }
inline bool quits(bool quit) { return quit; }

/// The root's tick interval as the kit takes it: -1 for none. A root that gives the C callback's
/// number may.
inline int32_t interval(std::optional<uint32_t> milliseconds) {
    return milliseconds ? static_cast<int32_t>(std::min<uint32_t>(*milliseconds, INT32_MAX)) : -1;
}
inline int32_t interval(int32_t milliseconds) { return milliseconds; }

/// Draws a frame of a page: the kit's plain background, then the screen its view returns.
template <Page P> void render_page(P &page, qubix_canvas *raw, const Context &context) {
    Canvas canvas(raw);
    canvas.clear(context.theme->background);
    Ui b(canvas, context);
    b.show(page.view(b));
}

/// Draws a frame of a root that renders itself, with the canvas and frames of the Ui it opens.
template <class R> void render_root(R &root, qubix_canvas *raw, const Context &context) {
    Canvas canvas(raw);
    root.render(canvas, context);
}

/// The root of the app, made when the kit starts it, so that it may read its settings then.
template <class R> R &root() {
    static R made;
    return made;
}

} // namespace qubix

/// The six functions that the kit calls, for a root type and a way to draw it.
#define QUBIX_REGISTER_(Root, draw)                                                                                         \
    extern "C" void qubix_app_start(void) { ::qubix::root<Root>(); }                                                        \
    extern "C" bool qubix_app_handle_key(qubix_key key) { return ::qubix::quits(::qubix::root<Root>().handle_key(key)); }    \
    extern "C" void qubix_app_render(qubix_canvas *canvas, const qubix_context *context) {                                   \
        draw(::qubix::root<Root>(), canvas, *context);                                                                      \
    }                                                                                                                       \
    extern "C" int32_t qubix_app_tick_interval(void) {                                                                      \
        return ::qubix::interval(::qubix::tick_interval_of(::qubix::root<Root>()));                                         \
    }                                                                                                                       \
    extern "C" bool qubix_app_tick(uint32_t elapsed_ms) {                                                                   \
        return ::qubix::quits(::qubix::tick_of(::qubix::root<Root>(), elapsed_ms));                                         \
    }                                                                                                                       \
    extern "C" void qubix_app_focused(bool on) { ::qubix::focused_of(::qubix::root<Root>(), on); }

/// Registers the root of the app, a qubix::Page, with the kit: it defines the six functions
/// the kit calls, keeps the root between them, and turns back or quit at the root into the end
/// of the app. Use it once, at the app's entry point, never in a screen another app may open.
#define QUBIX_APP(Root)                                                                                                     \
    static_assert(::qubix::Page<Root>, "QUBIX_APP needs a root with Action handle_key(const Key &) and Screen view(Ui &) const"); \
    QUBIX_REGISTER_(Root, ::qubix::render_page)

/// Registers a root that draws its frames itself, with render(Canvas &, const Context &), as
/// QUBIX_APP does.
#define QUBIX_RENDER_APP(Root) QUBIX_REGISTER_(Root, ::qubix::render_root)
