// Stand-ins for the kit's drawing functions, so that the unit tests run without the kit.
//
// They draw nothing. The few that answer give simple values: every character is 8 pixels
// wide, there are two themes, every date is Jan 1, 1970, and no text field opens. The Ui's
// functions number elements from 0 in each frame and note each call, for test/wrapper.cpp.
#include "stand_ins.hpp"

#include <cstring>
#include <string>

namespace stand_ins {
namespace {
std::array<Call, 64> noted;
size_t noted_count = 0;
qubix_element next_element = 0;
qubix_status sent_status{};
std::string kept_text;
} // namespace

void note(std::string_view function, qubix_element element, int32_t value) {
    if (noted_count < noted.size()) noted[noted_count++] = {function, element, value};
}
std::span<const Call> calls() { return std::span(noted.data(), noted_count); }
void forget() { noted_count = 0; }
const qubix_status &status() { return sent_status; }
std::string_view text() { return kept_text; }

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

void qubix_background(qubix_canvas *) {}
void qubix_dots(qubix_canvas *) {}
void qubix_wallpaper(qubix_canvas *, qubix_rect) {}
void qubix_title_bar(qubix_canvas *, const char *, size_t) {}
void qubix_title_bar_status(qubix_canvas *, const char *, size_t, const qubix_status *) {}
void qubix_hint_bar(qubix_canvas *, const qubix_hint *, size_t, uint32_t, uint32_t) {}
void qubix_tile(qubix_canvas *, qubix_rect, int32_t, const char *, size_t, bool) {}
void qubix_list_item(qubix_canvas *, qubix_rect, int32_t, const char *, size_t, bool) {}
void qubix_text_field(qubix_canvas *, qubix_rect, const char *, size_t, const char *, size_t) {}

int32_t qubix_field_open(size_t, bool) { return -1; }
void qubix_field_close(int32_t) {}
uint32_t qubix_field_key(int32_t, qubix_key) { return QUBIX_FIELD_IGNORED; }
const char *qubix_field_text(int32_t, size_t *length) {
    *length = 0;
    return "";
}
void qubix_field_set_text(int32_t, const char *, size_t) {}
bool qubix_field_composing(int32_t) { return false; }
void qubix_field_leave(int32_t) {}
const char *qubix_field_label(int32_t, size_t *length) {
    *length = 2;
    return "EN";
}
void qubix_field_draw(qubix_canvas *, int32_t, qubix_rect, const char *, size_t) {}
size_t qubix_field_hints(int32_t, qubix_hint *, size_t) { return 0; }

void qubix_use_view(void (*)(void)) {}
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
void qubix_ui_pages(uint32_t count, uint32_t) { note("pages", -1, static_cast<int32_t>(count)); }
void qubix_ui_notification(const char *, size_t) { note("notification"); }

qubix_element qubix_ui_column(void) { return made("column"); }
qubix_element qubix_ui_row(void) { return made("row"); }
qubix_element qubix_ui_box(void) { return made("box"); }
qubix_element qubix_ui_spacer(void) { return made("spacer"); }
qubix_element qubix_ui_text(const char *text, size_t length) {
    stand_ins::kept_text.assign(text, length);
    return made("text");
}
qubix_element qubix_ui_icon(int32_t icon) { return made("icon", icon); }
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
// Down moves, Enter confirms and Esc cancels; nothing scrolls.
uint32_t qubix_list_key(qubix_list_state *state, qubix_key key, size_t count) {
    if (!key.down) return QUBIX_LIST_NONE;
    if (key.named == QUBIX_KEY_ESC) return QUBIX_LIST_CANCEL;
    if (key.named == QUBIX_KEY_ENTER) return count > 0 ? QUBIX_LIST_CONFIRM : QUBIX_LIST_NONE;
    if (key.named != QUBIX_KEY_DOWN || state->selected + 1 >= count) return QUBIX_LIST_NONE;
    state->selected++;
    return QUBIX_LIST_SELECT;
}
uint32_t qubix_list_first(const qubix_list_state *, size_t) { return 0; }

qubix_tabs_state qubix_tabs_init(void) { return {0, true, false, false}; }
uint32_t qubix_tabs_next(qubix_tabs_state *state, size_t count) {
    if (count == 0) return QUBIX_TABS_NONE;
    if (state->disabled) return QUBIX_TABS_DISABLED;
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

qubix_element qubix_ui_list(const qubix_list_state *, const qubix_list_entry *items, size_t count, bool) {
    // The value says how many rows came, and whether the first has an icon or a value.
    bool plain = count == 0 || (items[0].icon == QUBIX_ICON_NONE && items[0].value.length == 0);
    return made("list", static_cast<int32_t>(count) * (plain ? 1 : -1));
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
qubix_element qubix_ui_description_list(const qubix_string *, const qubix_string *, size_t count, int32_t selected) {
    return made("description_list", static_cast<int32_t>(count) * 100 + selected);
}
void qubix_ui_dialog(const char *, size_t, const qubix_string *, size_t count, const qubix_tabs_state *) {
    note("dialog", -1, static_cast<int32_t>(count));
}
}
