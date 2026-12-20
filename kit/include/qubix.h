/* The kit's C interface, for apps in C++, Rust and OCaml.
 *
 * The kit runs the app: kit/c_app.zig is its main program. The app provides the five
 * qubix_app_ functions and draws with the qubix_ functions while it renders. Widgets use the
 * theme and device status of the frame being drawn. Text is UTF-8, given with its length.
 */
#ifndef QUBIX_H
#define QUBIX_H

#include <stdbool.h>
#include <stddef.h>
#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

typedef struct { uint8_t r, g, b; } qubix_color;
typedef struct { int32_t x, y, w, h; } qubix_rect;
typedef struct qubix_canvas qubix_canvas;

/* Colour roles. Apps never use literal colours. */
typedef struct {
    qubix_color main, text_on_main, highlight, background, tile, selected_tile, icon, name, text, wallpaper;
    bool selected_fill; /* the selected tile is filled, or else framed */
} qubix_theme;

typedef struct {
    uint8_t battery;
    bool charging;
    uint8_t wifi; /* bars, 0 to 4; 0 means off */
    uint8_t hour, minute;
    uint16_t year;
    uint8_t month, day;
    uint32_t uptime; /* minutes since the start */
    uint8_t cap;     /* 0 none, 1 LoRa, 2 CC1101 */
} qubix_status;

typedef struct {
    const qubix_theme *theme;
    qubix_status status;
} qubix_context;

/* Keys without a character, in the order of kit/event.zig. */
enum {
    QUBIX_KEY_CHARACTER = 0,
    QUBIX_KEY_ENTER = 1,
    QUBIX_KEY_ESC = 2,
    QUBIX_KEY_TAB = 3,
    QUBIX_KEY_SPACE = 4,
    QUBIX_KEY_BACKSPACE = 5,
    QUBIX_KEY_DELETE = 6,
    QUBIX_KEY_INSERT = 7,
    QUBIX_KEY_UP = 8,
    QUBIX_KEY_DOWN = 9,
    QUBIX_KEY_LEFT = 10,
    QUBIX_KEY_RIGHT = 11,
    QUBIX_KEY_HOME = 12,
    QUBIX_KEY_END = 13,
    QUBIX_KEY_PGUP = 14,
    QUBIX_KEY_PGDN = 15,
    QUBIX_KEY_HELP = 16,
    QUBIX_KEY_MUTE = 17,
    QUBIX_KEY_QUIETER = 18,
    QUBIX_KEY_LOUDER = 19,
    QUBIX_KEY_DARKER = 20,
    QUBIX_KEY_BRIGHTER = 21,
    QUBIX_KEY_SCREENSHOT = 22,
    QUBIX_KEY_PLAY = 23,
    QUBIX_KEY_PREVIOUS = 24,
    QUBIX_KEY_NEXT = 25,
    QUBIX_KEY_F1 = 26,
    QUBIX_KEY_F2 = 27,
    QUBIX_KEY_F3 = 28,
    QUBIX_KEY_F4 = 29,
    QUBIX_KEY_F5 = 30,
    QUBIX_KEY_F6 = 31,
    QUBIX_KEY_F7 = 32,
    QUBIX_KEY_F8 = 33,
    QUBIX_KEY_F9 = 34,
    QUBIX_KEY_F10 = 35,
    QUBIX_KEY_F11 = 36,
    QUBIX_KEY_F12 = 37,
};

typedef struct {
    uint32_t named;    /* QUBIX_KEY_CHARACTER for a character */
    uint8_t character; /* when named is QUBIX_KEY_CHARACTER */
    bool down, ctrl, alt;
} qubix_key;

enum { QUBIX_FONT_SMALL = 0, QUBIX_FONT_MONO = 1, QUBIX_FONT_CLOCK = 2 };

/* The kit's icons, in the order of kit/icon.zig. */
enum {
    QUBIX_ICON_SETTINGS = 0,
    QUBIX_ICON_FILES = 1,
    QUBIX_ICON_TERMINAL = 2,
    QUBIX_ICON_NETWORK = 3,
    QUBIX_ICON_SSH = 4,
    QUBIX_ICON_KEYBOARD = 5,
    QUBIX_ICON_GPS = 6,
    QUBIX_ICON_MESSAGES = 7,
    QUBIX_ICON_LISTENER = 8,
    QUBIX_ICON_NFC = 9,
    QUBIX_ICON_WIDGETS = 10,
    QUBIX_ICON_DRAWING = 11,
    QUBIX_ICON_STYLE = 12,
    QUBIX_ICON_RUNTIME = 13,
    QUBIX_ICON_RECIPES = 14,
    QUBIX_ICON_ACTIONS = 15,
    QUBIX_ICON_FIELDS = 16,
    QUBIX_ICON_NAVIGATION = 17,
    QUBIX_ICON_FEEDBACK = 18,
    QUBIX_ICON_VIEWS = 19,
    QUBIX_ICON_DATA = 20,
    QUBIX_ICON_HOME = 21,
    QUBIX_ICON_APPS = 22,
    QUBIX_ICON_SHARE = 23,
    QUBIX_ICON_SENSORS = 24,
    QUBIX_ICON_TOOLS = 25,
    QUBIX_ICON_CALCULATOR = 26,
    QUBIX_ICON_EDITOR = 27,
    QUBIX_ICON_TAILSCALE = 28,
    QUBIX_ICON_PYTHON = 29,
    QUBIX_ICON_OCAML = 30,
    QUBIX_ICON_RUST = 31,
    QUBIX_ICON_TRACE = 32,
    QUBIX_ICON_BANK_SHOT = 33,
    QUBIX_ICON_KEY_LAB = 34,
    QUBIX_ICON_INFRARED = 35,
    QUBIX_ICON_STORE = 36,
    QUBIX_ICON_RECORDER = 37,
    QUBIX_ICON_SCOPE = 38,
    QUBIX_ICON_TRACKER = 39,
    QUBIX_ICON_CAMERA = 40,
    QUBIX_ICON_NONE = -1,
};

typedef struct {
    const char *key;
    size_t key_length;
    const char *action;
    size_t action_length;
} qubix_hint;

/* What the app provides. */
void qubix_app_start(void);              /* once, before the first event */
bool qubix_app_handle_key(qubix_key key); /* true quits */
void qubix_app_render(qubix_canvas *canvas, const qubix_context *context);
int32_t qubix_app_tick_interval(void);    /* milliseconds until the next tick, or -1 for none */
void qubix_app_tick(uint32_t elapsed_ms);

/* Shapes. Coordinates are logical pixels: 320 by 170 at every render scale. */
void qubix_fill(qubix_canvas *canvas, qubix_rect rect, qubix_color color);
void qubix_stroke(qubix_canvas *canvas, qubix_rect rect, int32_t thickness, qubix_color color);
void qubix_stroke_corners(qubix_canvas *canvas, qubix_rect rect, int32_t length, qubix_color color);
/* A convex polygon of up to 16 corners, as x and y pairs. */
void qubix_fill_polygon(qubix_canvas *canvas, const float *xy, size_t corners, qubix_color color);
uint32_t qubix_canvas_scale(const qubix_canvas *canvas);
/* The size of one frame in RGB565 at the current scale, in bytes. */
size_t qubix_frame_size(const qubix_canvas *canvas);
void qubix_clear(qubix_canvas *canvas, qubix_color color);
/* Mixes color into one real pixel: alpha 0 leaves it, 255 replaces it. */
void qubix_blend_pixel(qubix_canvas *canvas, int32_t x, int32_t y, qubix_color color, uint8_t alpha);
/* An image of RGB triples, one for each logical pixel of rect, row by row. */
void qubix_image(qubix_canvas *canvas, qubix_rect rect, const uint8_t *rgb);

/* Text in one of the three fonts. Chinese characters take two cells. */
void qubix_text(qubix_canvas *canvas, uint32_t font, int32_t x, int32_t y, const char *text, size_t length, qubix_color color);
int32_t qubix_text_width(uint32_t font, size_t length); /* of length cells */
int32_t qubix_text_measure(uint32_t font, const char *text, size_t length);
int32_t qubix_text_height(uint32_t font);

/* Icons, 24 by 24. */
void qubix_icon(qubix_canvas *canvas, int32_t icon, int32_t x, int32_t y, qubix_color color);
uint32_t qubix_icon_count(void);
const char *qubix_icon_name(int32_t icon, size_t *length);

/* Themes that come with the system, and theme files. */
uint32_t qubix_theme_count(void);
const char *qubix_theme_name(uint32_t index, size_t *length);
bool qubix_theme_builtin(uint32_t index, qubix_theme *theme);
/* Reads a theme file. On a mistake it returns false and names it, such as "MissingRole". */
bool qubix_theme_parse(const char *source, size_t length, qubix_theme *theme, const char **error, size_t *error_length);

/* Dates. */
typedef struct {
    uint16_t year;
    uint8_t month, day;
} qubix_date;
qubix_date qubix_date_from_days(uint32_t days); /* days after Jan 1, 1970 */
const char *qubix_date_weekday(qubix_date date, size_t *length);
/* Writes "Dec 18, 2026" and returns its length. */
size_t qubix_date_print(qubix_date date, char buffer[12]);

/* Widgets, as the launcher draws them. */
void qubix_background(qubix_canvas *canvas); /* the background colour and its dots */
void qubix_dots(qubix_canvas *canvas);       /* the dots alone */
void qubix_wallpaper(qubix_canvas *canvas, qubix_rect area);
void qubix_title_bar(qubix_canvas *canvas, const char *title, size_t length);
void qubix_title_bar_status(qubix_canvas *canvas, const char *title, size_t length, const qubix_status *status);
void qubix_hint_bar(qubix_canvas *canvas, const qubix_hint *hints, size_t count, uint32_t pages, uint32_t page);
void qubix_tile(qubix_canvas *canvas, qubix_rect rect, int32_t icon, const char *name, size_t length, bool selected);
void qubix_list_item(qubix_canvas *canvas, qubix_rect rect, int32_t icon, const char *name, size_t length, bool selected);
void qubix_text_field(qubix_canvas *canvas, qubix_rect rect, const char *prompt, size_t prompt_length, const char *text, size_t length);

/* Text fields with English and Pinyin input, as in kit/text_field.zig. Ctrl+Space switches.
 * Up to eight are open at once; each has a number. Pass every key, releases too, and act on
 * those the field ignores. Draw it after what its candidates may cover. */
enum { QUBIX_FIELD_IGNORED = 0, QUBIX_FIELD_USED = 1, QUBIX_FIELD_CHANGED = 2 };
int32_t qubix_field_open(size_t limit, bool wrap); /* limit in bytes; -1 when eight are open */
void qubix_field_close(int32_t field);
uint32_t qubix_field_key(int32_t field, qubix_key key);
const char *qubix_field_text(int32_t field, size_t *length); /* valid until the next change */
void qubix_field_set_text(int32_t field, const char *text, size_t length);
bool qubix_field_composing(int32_t field);
void qubix_field_leave(int32_t field); /* on focus loss: drops a word being spelled */
const char *qubix_field_label(int32_t field, size_t *length); /* "EN" or "CN", for the title */
void qubix_field_draw(qubix_canvas *canvas, int32_t field, qubix_rect rect, const char *prompt, size_t prompt_length);
/* The hints while a word is spelled, or 0 for the app's own. */
size_t qubix_field_hints(int32_t field, qubix_hint *hints, size_t room);

#ifdef __cplusplus
}
#endif

#endif
