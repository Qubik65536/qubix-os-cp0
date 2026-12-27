// Stand-ins for the kit's drawing functions, so that the unit tests run without the kit.
//
// They draw nothing. The few that answer give simple values: every character is 8 pixels
// wide, there are two themes, every date is Jan 1, 1970, the home folder is /home/pi, the app
// was opened for the example camera-zoom, and no SPI device opens. A text field types characters and Space, and Backspace removes the last;
// it has no Pinyin. The Ui's
// functions number elements from 0 in each frame and note each call, for the tests of the
// binding and of apps.
#include "stand_ins.hpp"

#include <algorithm>
#include <cstdint>
#include <cstring>
#include <deque>
#include <vector>
#include <optional>
#include <string>

namespace stand_ins {
namespace {
std::array<Call, 64> noted;
size_t noted_count = 0;
qubix_element next_element = 0;
qubix_status sent_status{};
std::string kept_text;
std::vector<std::string> shown_hints;
// Text that qubix_ui_keep copied. A deque keeps each where it is as more come.
std::deque<std::string> kept_texts;
void (*view)(const qubix_context *) = nullptr;
} // namespace

void note(std::string_view function, qubix_element element, int32_t value) {
    if (noted_count < noted.size()) noted[noted_count++] = {function, element, value};
}
std::span<const Call> calls() { return std::span(noted.data(), noted_count); }
void forget() { noted_count = 0; }
const qubix_status &status() { return sent_status; }
std::string_view text() { return kept_text; }
std::span<const std::string> hints() { return shown_hints; }
bool render_view(const qubix_context &context) {
    if (!view) return false;
    next_element = 0;
    forget();
    view(&context);
    return true;
}

namespace {
qubix_element made(std::string_view function, int32_t value = 0) {
    note(function, next_element, value);
    return next_element++;
}

/// Changes an element: notes the call and gives the element back, as the kit does.
qubix_element changed(std::string_view function, qubix_element element, int32_t value = 0) {
    note(function, element, value);
    return element;
}

bool is_character(qubix_key key, char character) { return key.named == QUBIX_KEY_CHARACTER && key.character == character; }
} // namespace
} // namespace stand_ins

using stand_ins::changed;
using stand_ins::made;
using stand_ins::note;

extern "C" {

void qubix_fill(qubix_canvas *, qubix_rect, qubix_color) {}
void qubix_stroke(qubix_canvas *, qubix_rect, int32_t, qubix_color) {}
void qubix_stroke_corners(qubix_canvas *, qubix_rect, int32_t, qubix_color) {}
void qubix_fill_polygon(qubix_canvas *, const float *, size_t, qubix_color) {}
uint32_t qubix_canvas_scale(const qubix_canvas *) { return 1; }
size_t qubix_frame_size(const qubix_canvas *) { return 320 * 170 * 2; }
void qubix_clear(qubix_canvas *, qubix_color) {}
void qubix_blend_pixel(qubix_canvas *, int32_t, int32_t, qubix_color, uint8_t) {}
void qubix_image(qubix_canvas *, qubix_rect, const uint8_t *) {}

void qubix_text(qubix_canvas *, uint32_t, int32_t, int32_t, const char *, size_t, qubix_color) {}
int32_t qubix_text_width(uint32_t, size_t length) { return static_cast<int32_t>(length) * 8; }
int32_t qubix_text_measure(uint32_t, const char *, size_t length) { return static_cast<int32_t>(length) * 8; }
int32_t qubix_text_height(uint32_t) { return 9; }
int32_t qubix_line_height(uint32_t) { return 13; }
bool qubix_rect_contains(qubix_rect rect, int32_t x, int32_t y) { return x >= rect.x && y >= rect.y && x < rect.x + rect.w && y < rect.y + rect.h; }

void qubix_icon(qubix_canvas *, int32_t, int32_t, int32_t, qubix_color) {}
uint32_t qubix_icon_count(void) { return 26; }
const char *qubix_icon_name(int32_t, size_t *length) {
    *length = 4;
    return "icon";
}

uint32_t qubix_theme_count(void) { return 2; }
const char *qubix_theme_name(uint32_t index, size_t *length) {
    const char *name = index == 0 ? "default" : "orange";
    *length = std::strlen(name);
    return name;
}
bool qubix_theme_builtin(uint32_t index, qubix_theme *theme) {
    *theme = {};
    theme->selected_fill = index == 0;
    return index < 2;
}
bool qubix_theme_parse(const char *, size_t, qubix_theme *theme, const char **error, size_t *error_length) {
    *theme = {};
    *error = "Untested";
    *error_length = 8;
    return false;
}

qubix_date qubix_date_from_days(uint32_t) { return {1970, 1, 1}; }
const char *qubix_date_weekday(qubix_date, size_t *length) {
    *length = 8;
    return "Thursday";
}
size_t qubix_date_print(qubix_date, char buffer[12]) {
    std::memcpy(buffer, "Jan 1, 1970", 11);
    return 11;
}
qubix_date_time qubix_local_time(int64_t) { return {1970, 1, 1, 0, 0, 0}; }
namespace {
size_t sample_path(std::string_view folder, const char *name, size_t length, char *buffer, size_t size) {
    const std::string path = std::string(folder) + std::string(name, length);
    if (path.size() >= size) return 0;
    std::memcpy(buffer, path.c_str(), path.size() + 1);
    return path.size();
}
} // namespace
size_t qubix_config_path(const char *name, size_t length, char *buffer, size_t size) {
    return sample_path("/home/pi/.config/qubix/", name, length, buffer, size);
}
size_t qubix_state_path(const char *name, size_t length, char *buffer, size_t size) {
    return sample_path("/home/pi/.local/state/qubix/", name, length, buffer, size);
}
// The clipboard is one text of the test, not the user's.
namespace {
std::string clipboard;
} // namespace
bool qubix_clipboard_write(const char *text, size_t length) {
    if (length > QUBIX_MAX_CLIPBOARD) return false;
    clipboard.assign(text, length);
    return true;
}
size_t qubix_clipboard_read(char *buffer, size_t size) {
    if (clipboard.size() > size) return 0;
    std::memcpy(buffer, clipboard.data(), clipboard.size());
    return clipboard.size();
}
// The app was opened for the example of Camera. A report is noted as a call.
const char *qubix_example_name(size_t *length) {
    *length = 11;
    return "camera-zoom";
}
void qubix_example_done() { note("qubix_example_done"); }
void qubix_help_open() { note("qubix_help_open"); }
// No SPI device opens here.
int32_t qubix_spi_open(const char *, size_t, uint8_t, uint32_t) { return -1; }
bool qubix_spi_transfer(int32_t, const uint8_t *, uint8_t *, size_t) { return false; }
void qubix_spi_close(int32_t) {}

void qubix_background(qubix_canvas *) {}
void qubix_wallpaper(qubix_canvas *, qubix_rect) {}
void qubix_title_bar(qubix_canvas *, const char *, size_t) {}
void qubix_title_bar_status(qubix_canvas *, const char *, size_t, const qubix_status *) {}
void qubix_hint_bar(qubix_canvas *, const qubix_hint *, size_t, uint32_t, uint32_t) {}
void qubix_tile(qubix_canvas *, qubix_rect, int32_t, const char *, size_t, bool) {}
void qubix_list_item(qubix_canvas *, qubix_rect, int32_t, const char *, size_t, bool) {}
void qubix_text_field(qubix_canvas *, qubix_rect, const char *, size_t, const char *, size_t) {}

namespace {
/// The text of each open field, as the kit keeps up to QUBIX_MAX_FIELDS.
std::array<std::optional<std::string>, QUBIX_MAX_FIELDS> fields;
std::array<size_t, QUBIX_MAX_FIELDS> limits;
} // namespace

int32_t qubix_field_open(size_t limit, bool) {
    for (size_t index = 0; index < fields.size(); index++) {
        if (fields[index]) continue;
        fields[index] = std::string();
        limits[index] = limit;
        return static_cast<int32_t>(index);
    }
    return -1;
}
void qubix_field_close(int32_t field) {
    if (field >= 0) fields[static_cast<size_t>(field)].reset();
}
uint32_t qubix_field_key(int32_t field, qubix_key key) {
    if (field < 0 || !key.down || key.ctrl || key.alt) return QUBIX_FIELD_IGNORED;
    std::string &text = *fields[static_cast<size_t>(field)];
    if (key.named == QUBIX_KEY_BACKSPACE) {
        if (text.empty()) return QUBIX_FIELD_USED;
        text.pop_back();
        return QUBIX_FIELD_CHANGED;
    }
    if (key.named != QUBIX_KEY_CHARACTER && key.named != QUBIX_KEY_SPACE) return QUBIX_FIELD_IGNORED;
    if (text.size() == limits[static_cast<size_t>(field)]) return QUBIX_FIELD_USED;
    text.push_back(key.named == QUBIX_KEY_SPACE ? ' ' : static_cast<char>(key.character));
    return QUBIX_FIELD_CHANGED;
}
const char *qubix_field_text(int32_t field, size_t *length) {
    if (field < 0) {
        *length = 0;
        return "";
    }
    const std::string &text = *fields[static_cast<size_t>(field)];
    *length = text.size();
    return text.data();
}
void qubix_field_set_text(int32_t field, const char *text, size_t length) {
    if (field >= 0) fields[static_cast<size_t>(field)] = std::string(text, length);
}
bool qubix_field_composing(int32_t) { return false; }
void qubix_field_leave(int32_t) {}
const char *qubix_field_label(int32_t, size_t *length) {
    *length = 2;
    return "EN";
}
void qubix_field_draw(qubix_canvas *, int32_t, qubix_rect, const char *, size_t) {}
size_t qubix_field_hints(int32_t, qubix_hint *, size_t) { return 0; }

void qubix_use_view(void (*view)(const qubix_context *)) { stand_ins::view = view; }
void qubix_at_end(void (*)(void)) {}
void qubix_ui_begin(qubix_canvas *) {
    stand_ins::next_element = 0;
    stand_ins::forget();
    note("begin");
}
void qubix_ui_end(void) { note("end"); }
qubix_element qubix_ui_root(void) { return made("root"); }
void qubix_ui_add(qubix_element element) { note("add", element); }
void qubix_ui_title(const char *title, size_t length) {
    stand_ins::kept_text.assign(title, length);
    note("title");
}
void qubix_ui_status(const qubix_status *status) {
    stand_ins::sent_status = *status;
    note("status");
}
void qubix_ui_hint(const char *, size_t, const char *, size_t) { note("hint"); }
void qubix_ui_help(const qubix_hint *keys, size_t count) {
    for (size_t index = 0; index < count; index++) {
        stand_ins::kept_text.assign(keys[index].action, keys[index].action_length);
        note("help");
    }
}
void qubix_ui_own_help() { note("own_help"); }
void qubix_ui_pages(uint32_t count, uint32_t) { note("pages", -1, static_cast<int32_t>(count)); }
void qubix_ui_notification(const char *, size_t) { note("notification"); }
// Notes the title in text(), and each hint the bar would show in hints(): a question's replace
// the screen's, as in the kit.
void qubix_ui_screen(const qubix_screen *screen) {
    if (screen->title.text) stand_ins::kept_text.assign(screen->title.text, screen->title.length);
    bool modal = screen->modal >= 0;
    const qubix_hint *hints = modal ? screen->modal_hints : screen->hints;
    size_t count = modal ? screen->modal_hint_count : screen->hint_count;
    stand_ins::shown_hints.clear();
    for (size_t index = 0; index < count; index++)
        stand_ins::shown_hints.push_back(std::string(hints[index].key, hints[index].key_length) + " " + std::string(hints[index].action, hints[index].action_length));
    note("screen", screen->body, modal ? screen->modal : -1);
}
const char *qubix_ui_keep(const char *text, size_t length, size_t *kept) {
    stand_ins::kept_texts.emplace_back(text, length);
    *kept = length;
    return stand_ins::kept_texts.back().data();
}
void qubix_limit_reached(uint32_t limit, size_t) { note("limit", -1, static_cast<int32_t>(limit)); }

qubix_element qubix_ui_column(void) { return made("column"); }
qubix_element qubix_ui_row(void) { return made("row"); }
qubix_element qubix_ui_box(void) { return made("box"); }
qubix_element qubix_ui_spacer(void) { return made("spacer"); }
qubix_element qubix_ui_text(const char *text, size_t length) {
    stand_ins::kept_text.assign(text, length);
    return made("text");
}
qubix_element qubix_ui_icon(int32_t icon) { return made("icon", icon); }
// A pixel in each corner and nothing else; the value is the first row.
bool qubix_bitmap_parse(const char *, size_t length, qubix_bitmap *bitmap) {
    *bitmap = {};
    if (length != 24 * 25) return false;
    bitmap->rows[0] = bitmap->rows[23] = 1u | 1u << 23;
    return true;
}
qubix_element qubix_ui_bitmap(const qubix_bitmap *bitmap) { return made("bitmap", static_cast<int32_t>(bitmap->rows[0])); }
// Paints at once, in a rect of 1, 2, 3 by 4, so that the tests see what the drawing got.
qubix_element qubix_ui_paint(qubix_paint paint, void *data) {
    qubix_theme theme{};
    paint(nullptr, {1, 2, 3, 4}, &theme, data);
    return made("paint");
}

qubix_element qubix_element_child(qubix_element parent, qubix_element child) { return changed("child", parent, child); }
qubix_element qubix_element_gap(qubix_element element, int32_t space) { return changed("gap", element, space); }
qubix_element qubix_element_padding(qubix_element element, int32_t top, int32_t, int32_t, int32_t left) {
    return changed("padding", element, top * 100 + left);
}
qubix_element qubix_element_padding_x(qubix_element element, int32_t space) { return changed("padding_x", element, space); }
qubix_element qubix_element_padding_y(qubix_element element, int32_t space) { return changed("padding_y", element, space); }
qubix_element qubix_element_padding_top(qubix_element element, int32_t space) { return changed("padding_top", element, space); }
qubix_element qubix_element_padding_right(qubix_element element, int32_t space) { return changed("padding_right", element, space); }
qubix_element qubix_element_padding_bottom(qubix_element element, int32_t space) { return changed("padding_bottom", element, space); }
qubix_element qubix_element_padding_left(qubix_element element, int32_t space) { return changed("padding_left", element, space); }
qubix_element qubix_element_width(qubix_element element, int32_t width) { return changed("width", element, width); }
qubix_element qubix_element_height(qubix_element element, int32_t height) { return changed("height", element, height); }
qubix_element qubix_element_fill_width(qubix_element element) { return changed("fill_width", element); }
qubix_element qubix_element_fill_height(qubix_element element) { return changed("fill_height", element); }
qubix_element qubix_element_width_percent(qubix_element element, uint8_t percent) { return changed("width_percent", element, percent); }
qubix_element qubix_element_grow(qubix_element element) { return changed("grow", element); }
qubix_element qubix_element_alignment(qubix_element element, uint32_t alignment) {
    return changed("alignment", element, static_cast<int32_t>(alignment));
}
qubix_element qubix_element_justify(qubix_element element, uint32_t justify) { return changed("justify", element, static_cast<int32_t>(justify)); }
qubix_element qubix_element_center(qubix_element element) { return changed("center", element); }
qubix_element qubix_element_background(qubix_element element, uint32_t role) { return changed("background", element, static_cast<int32_t>(role)); }
qubix_element qubix_element_border(qubix_element element, uint32_t role) { return changed("border", element, static_cast<int32_t>(role)); }
qubix_element qubix_element_border_width(qubix_element element, int32_t width) { return changed("border_width", element, width); }
qubix_element qubix_element_border_top(qubix_element element, uint32_t role) { return changed("border_top", element, static_cast<int32_t>(role)); }
qubix_element qubix_element_border_bottom(qubix_element element, uint32_t role) { return changed("border_bottom", element, static_cast<int32_t>(role)); }
qubix_element qubix_element_corners(qubix_element element, uint32_t role) { return changed("corners", element, static_cast<int32_t>(role)); }
qubix_element qubix_element_color(qubix_element element, uint32_t role) { return changed("color", element, static_cast<int32_t>(role)); }
qubix_element qubix_element_font(qubix_element element, uint32_t font) { return changed("font", element, static_cast<int32_t>(font)); }
qubix_element qubix_element_disabled(qubix_element element, bool disabled) { return changed("disabled", element, disabled); }
qubix_element qubix_element_clip(qubix_element element) { return changed("clip", element); }
qubix_element qubix_element_at(qubix_element element, uint32_t corner, int32_t x, int32_t y) {
    return changed("at", element, static_cast<int32_t>(corner) * 10000 + x * 100 + y);
}
qubix_element qubix_element_wrap(qubix_element element) { return changed("wrap", element); }
qubix_element qubix_element_ellipsis(qubix_element element) { return changed("ellipsis", element); }
qubix_element qubix_element_selectable(qubix_element element, bool selected) { return changed("selectable", element, selected); }
qubix_element qubix_element_selectable_tile(qubix_element element, bool selected) { return changed("selectable_tile", element, selected); }
// The stand-in themes fill the selection.
uint32_t qubix_ui_selected_role(bool selected, uint32_t role) { return selected ? QUBIX_ROLE_TEXT_ON_MAIN : role; }

uint32_t qubix_nav(qubix_key key) {
    switch (key.named) {
    case QUBIX_KEY_UP: return QUBIX_NAV_UP;
    case QUBIX_KEY_DOWN: return QUBIX_NAV_DOWN;
    case QUBIX_KEY_LEFT: return QUBIX_NAV_LEFT;
    case QUBIX_KEY_RIGHT: return QUBIX_NAV_RIGHT;
    case QUBIX_KEY_ENTER: return QUBIX_NAV_ENTER;
    case QUBIX_KEY_ESC: return QUBIX_NAV_BACK;
    case QUBIX_KEY_CHARACTER:
        for (auto [character, to] : {std::pair{'f', QUBIX_NAV_UP}, {'x', QUBIX_NAV_DOWN}, {'z', QUBIX_NAV_LEFT}, {'c', QUBIX_NAV_RIGHT}})
            if (key.character == character) return to;
        return QUBIX_NAV_NONE;
    default: return QUBIX_NAV_NONE;
    }
}

qubix_list_state qubix_list_init(void) { return {0, 0, 0, QUBIX_SCROLL_LAST_ROW, false, false}; }
// F and X or the arrows move, only the arrows while a field types; Enter confirms and Esc
// cancels. Nothing scrolls.
uint32_t qubix_list_key(qubix_list_state *state, qubix_key key, size_t count) {
    if (!key.down) return QUBIX_LIST_NONE;
    uint32_t to = state->typing && key.named == QUBIX_KEY_CHARACTER ? QUBIX_NAV_NONE : qubix_nav(key);
    if (to == QUBIX_NAV_BACK) return QUBIX_LIST_CANCEL;
    qubix_list_clamp(state, count);
    if (to == QUBIX_NAV_ENTER) return count > 0 ? QUBIX_LIST_CONFIRM : QUBIX_LIST_NONE;
    if (to == QUBIX_NAV_UP && state->selected > 0) state->selected--;
    else if (to == QUBIX_NAV_DOWN && state->selected + 1 < count) state->selected++;
    else return QUBIX_LIST_NONE;
    return QUBIX_LIST_SELECT;
}
uint32_t qubix_list_first(const qubix_list_state *, size_t) { return 0; }
void qubix_list_clamp(qubix_list_state *state, size_t count) {
    if (state->selected >= count) state->selected = count > 0 ? static_cast<uint32_t>(count - 1) : 0;
    // A shorter list shows as many rows as it can.
    if (state->top + size_t{state->rows} > count) state->top = count > state->rows ? static_cast<uint32_t>(count - state->rows) : 0;
}
uint32_t qubix_list_move_by(qubix_list_state *state, int32_t steps, size_t count) {
    qubix_list_clamp(state, count);
    if (count == 0) return QUBIX_LIST_NONE;
    auto target = static_cast<uint32_t>(std::clamp<int64_t>(int64_t{state->selected} + steps, 0, static_cast<int64_t>(count) - 1));
    if (target == state->selected) return QUBIX_LIST_NONE;
    state->selected = target;
    return QUBIX_LIST_SELECT;
}

qubix_tabs_state qubix_tabs_init(void) { return {0, true, false, false}; }
uint32_t qubix_tabs_next(qubix_tabs_state *state, size_t count) {
    if (count == 0) return QUBIX_TABS_NONE;
    if (state->disabled) return QUBIX_TABS_DISABLED;
    if (state->selected >= count) state->selected = static_cast<uint32_t>(count - 1);
    if (state->selected + 1 < count) state->selected++;
    else if (state->wrap) state->selected = 0;
    else return QUBIX_TABS_NONE;
    return QUBIX_TABS_SELECT;
}
// Only forwards: C, or X when the tabs are one above the other.
uint32_t qubix_tabs_key(qubix_tabs_state *state, qubix_key key, size_t count) {
    if (!key.down || !stand_ins::is_character(key, state->vertical ? 'x' : 'c')) return QUBIX_TABS_NONE;
    return qubix_tabs_next(state, count);
}
// M and Page Down turn pages forwards too, and a held key stops at the last one.
uint32_t qubix_tabs_key_with(qubix_tabs_state *state, qubix_key key, size_t count, bool pages, bool typing) {
    if (typing && key.named == QUBIX_KEY_CHARACTER) return QUBIX_TABS_NONE;
    if (!pages) return qubix_tabs_key(state, key, count);
    if (key.repeat && state->selected + 1 >= count) return QUBIX_TABS_NONE;
    if (key.down && (key.named == QUBIX_KEY_PGDN || stand_ins::is_character(key, 'm'))) return qubix_tabs_next(state, count);
    return qubix_tabs_key(state, key, count);
}

// The function says whether the rows are compact or dense. The value says how many rows came
// of how many, whether the first has an icon or a value (negative), and whether it has a
// coloured value or a bitmap (times 10).
qubix_element qubix_ui_list_window_with(const qubix_list_state *, const qubix_list_entry_with *shown, size_t count, size_t total,
                                        qubix_list_options options) {
    bool plain = count == 0 || (shown[0].entry.icon == QUBIX_ICON_NONE && shown[0].entry.value.length == 0);
    bool more = count > 0 && (shown[0].value_color >= 0 || shown[0].bitmap);
    int32_t rows = static_cast<int32_t>(count * 1000 + total) * (plain ? 1 : -1) * (more ? 10 : 1);
    return made(options.dense ? "dense_list" : options.compact ? "compact_list" : "list", rows);
}
qubix_element qubix_ui_list_row(qubix_list_entry, bool) { return made("list_row"); }
qubix_element qubix_ui_tabs(const qubix_tabs_state *, const qubix_string *, size_t count, uint32_t) {
    return made("tabs", static_cast<int32_t>(count));
}
qubix_element qubix_ui_button(const char *, size_t, bool, bool) { return made("button"); }
qubix_element qubix_ui_checkbox(const char *, size_t, bool, bool, bool) { return made("checkbox"); }
qubix_element qubix_ui_radio(const char *, size_t, bool, bool) { return made("radio"); }
qubix_element qubix_ui_toggle_switch(bool, const char *, size_t, bool) { return made("toggle_switch"); }
qubix_element qubix_ui_slider(uint8_t percent, bool) { return made("slider", percent); }
qubix_element qubix_ui_progress(uint8_t percent, const char *, size_t, bool) { return made("progress", percent); }
qubix_element qubix_ui_badge(uint32_t count, bool, bool) { return made("badge", static_cast<int32_t>(count)); }
qubix_element qubix_ui_key_badge(const char *, size_t) { return made("key_badge"); }
qubix_element qubix_ui_empty_state(const char *, size_t, const char *, size_t) { return made("empty_state"); }
qubix_element qubix_ui_spinner(float, bool) { return made("spinner"); }
qubix_element qubix_ui_input(int32_t field, const char *, size_t) { return made("input", field); }
qubix_element qubix_ui_scroll_bar(uint32_t, uint32_t, uint32_t) { return made("scroll_bar"); }
qubix_element qubix_ui_tile(int32_t icon, const char *, size_t, bool) { return made("tile", icon); }
qubix_element qubix_ui_pair(const char *, size_t, const char *, size_t, int32_t label_width, bool selected) {
    return made("pair", label_width * 10 + selected);
}
qubix_element qubix_ui_description_list(const qubix_string *, const qubix_string *, size_t count, int32_t selected) {
    return made("description_list", static_cast<int32_t>(count) * 100 + selected);
}
void qubix_ui_dialog(const char *, size_t, const qubix_string *, size_t count, const qubix_tabs_state *) {
    note("dialog", -1, static_cast<int32_t>(count));
}
qubix_element qubix_ui_dialog_box(const char *message, size_t length, const qubix_string *, size_t count, const qubix_tabs_state *, int32_t disabled) {
    stand_ins::kept_text.assign(message, length);
    return made("dialog_box", static_cast<int32_t>(count) * 10 + disabled);
}
qubix_element qubix_ui_slider_value(const qubix_range *range) { return made("slider_value", range->value); }
qubix_element qubix_ui_stepper(const qubix_range *range) { return made("stepper", range->value); }
qubix_element qubix_ui_choice(const qubix_string *, size_t, uint32_t chosen, bool) { return made("choice", static_cast<int32_t>(chosen)); }
qubix_element qubix_ui_input_with(int32_t field, const char *, size_t, bool, bool, bool) { return made("input_with", field); }
qubix_element qubix_ui_form_field(const char *label, size_t length, int32_t, qubix_element control, bool focused, bool) {
    stand_ins::kept_text.assign(label, length);
    note("form_field", control, focused);
    return stand_ins::next_element++;
}

// The values say what the tests look for: a few numbers of each call, packed into one.
qubix_element qubix_ui_list_row_with(qubix_list_entry, bool, int32_t value_color, const qubix_bitmap *bitmap) {
    return made("list_row_with", value_color * 10 + (bitmap ? 1 : 0));
}
qubix_element qubix_ui_tabs_with(const qubix_tabs_state *, const qubix_string *, const uint32_t *counts, size_t count, uint32_t) {
    uint32_t sum = 0;
    for (size_t index = 0; index < count; index++) sum += counts[index];
    return made("tabs_with", static_cast<int32_t>(count * 1000 + sum));
}
qubix_element qubix_ui_accordion(const char *, size_t, bool expanded, qubix_element body, bool, bool) {
    return made("accordion", body * 10 + expanded);
}
qubix_element qubix_ui_alert(const char *, size_t, const char *, size_t, bool failed) { return made("alert", failed); }
qubix_element qubix_ui_menu(const qubix_tabs_state *state, const qubix_string *, size_t count) {
    return made("menu", static_cast<int32_t>(count * 10 + state->selected));
}
qubix_element qubix_ui_rating(uint32_t value, uint32_t most, bool) { return made("rating", static_cast<int32_t>(value * 10 + most)); }
qubix_element qubix_ui_select(const qubix_string *, size_t count, uint32_t saved, const qubix_tabs_state *open, bool) {
    int32_t opened = open ? 1000 + static_cast<int32_t>(open->selected) * 100 : 0;
    return made("select", opened + static_cast<int32_t>(count * 10 + saved));
}
qubix_element qubix_ui_skeleton(uint32_t characters) { return made("skeleton", static_cast<int32_t>(characters)); }
qubix_element qubix_ui_steps(const qubix_string *, size_t count, uint32_t current, int32_t failed, bool) {
    return made("steps", static_cast<int32_t>(count * 100 + current * 10) + failed + 1);
}
// Keeps the cells as one text, joined by |, and notes each column.
qubix_element qubix_ui_table(const qubix_table_column *columns, size_t column_count, const qubix_string *cells, size_t row_count, int32_t selected,
                             bool, bool) {
    stand_ins::kept_text.clear();
    for (size_t index = 0; index < column_count * row_count; index++) {
        if (index > 0) stand_ins::kept_text += "|";
        stand_ins::kept_text.append(cells[index].text, cells[index].length);
    }
    for (size_t index = 0; index < column_count; index++) note("table_column", -1, static_cast<int32_t>(columns[index].alignment) * 100 + columns[index].color);
    return made("table", static_cast<int32_t>(column_count * 10000 + row_count * 100) + selected + 1);
}
qubix_element qubix_ui_chart(const int32_t *, size_t count, int32_t, int32_t, int32_t cursor, uint32_t style, bool) {
    return made("chart", static_cast<int32_t>(count * 100) + (cursor + 1) * 10 + static_cast<int32_t>(style));
}
qubix_element qubix_ui_chart_with(const int32_t *, size_t count, qubix_chart_options options) {
    // The labels of the guide lines go to text(), joined by |, and the rest of the look into a call.
    if (options.guide_count > 0) stand_ins::kept_text.clear();
    for (size_t index = 0; index < options.guide_count; index++) {
        if (index > 0) stand_ins::kept_text += "|";
        stand_ins::kept_text.append(options.guides[index].label.text, options.guides[index].label.length);
    }
    note("chart_look", stand_ins::next_element, options.gap * 1000 + static_cast<int32_t>(options.guide_count * 100 + options.unlit));
    int32_t threshold = options.threshold == QUBIX_CHART_MISSING ? 0 : options.threshold;
    return made("chart_with", static_cast<int32_t>(count * 100) + (options.cursor + 1) * 10 + static_cast<int32_t>(options.style) + threshold * 1000);
}
void qubix_ui_sheet(qubix_element over, qubix_element content) { note("sheet", over, content); }
void qubix_ui_popover(qubix_element beside, qubix_element content) { note("popover", beside, content); }
qubix_element qubix_ui_split_view(qubix_element, qubix_element, uint8_t share, bool stacked, bool) { return made("split_view", share * 10 + stacked); }
}
