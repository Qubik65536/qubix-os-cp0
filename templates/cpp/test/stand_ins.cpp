// Stand-ins for the kit's drawing functions, so that the unit tests run without the kit.
//
// They draw nothing. The few that answer give simple values: every character is 8 pixels
// wide, there are two themes, every date is Jan 1, 1970, and no text field opens.
#include <qubix.h>

#include <cstring>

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
}
