/* The kit's C interface, for apps in C++, Rust and OCaml.
 *
 * The kit runs the app: kit/c_app.zig is its main program. The app provides the six
 * qubix_app_ functions and draws with the qubix_ functions while it renders, or builds its
 * screens with the Ui (see the end of this file). Widgets use the theme and device status of
 * the frame being drawn. Text is UTF-8, given with its length.
 */
#ifndef QUBIX_H
#define QUBIX_H

/* The revision of this interface. It goes up whenever an app built against the older one could
 * misread the kit: a struct passed by value or one the kit writes changes its layout, a callback
 * its signature, or an enum its numbers. The bindings in kit/bindings check it when they are
 * built, and kit/c_app.zig checks the revision that the app's build.zig names, so a mismatch
 * stops the build before linking. Revision 2 gave qubix_theme the disabled role. Revision 3 let
 * qubix_app_tick end the app and added qubix_app_focused. Revision 4 gave qubix_chart_options a
 * gap, a colour and guide lines. Revision 5 gave qubix_status battery_unknown. */
#define QUBIX_INTERFACE 5

#include <stdbool.h>
#include <stddef.h>
#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

/* The kit's limits. Past them the rest is left out; a frame with too many elements or too much
 * text shows a small square in its top right corner. */
enum {
    QUBIX_MAX_ELEMENTS = 256,     /* elements in a frame of the Ui */
    QUBIX_MAX_FRAME_TEXT = 8192,  /* bytes of text and bitmaps that a frame keeps */
    QUBIX_MAX_LIST_ITEMS = 512,   /* rows of a list, or rows in view of a list window */
    QUBIX_MAX_LABELS = 32,        /* tabs, answers, menu actions, choices, steps, description pairs */
    QUBIX_MAX_HINTS = 8,          /* hints on the hint bar */
    QUBIX_MAX_HELP_KEYS = 16,     /* keys that the help shows after the hints */
    QUBIX_MAX_FIELDS = 16,        /* text fields open at once */
    QUBIX_MAX_TABLE_COLUMNS = 16,
    QUBIX_MAX_TABLE_ROWS = 64,
    QUBIX_MAX_TABLE_CELLS = 512,
    QUBIX_MAX_CHART_VALUES = 128,
    QUBIX_MAX_CHART_GUIDES = 4,   /* guide lines of a chart */
    QUBIX_MAX_POLYGON_CORNERS = 16,
    QUBIX_MAX_SPI = 4,            /* SPI devices open at once */
    QUBIX_MAX_CLIPBOARD = 262144, /* bytes of text on the clipboard */
};

typedef struct { uint8_t r, g, b; } qubix_color;
typedef struct { int32_t x, y, w, h; } qubix_rect;
typedef struct qubix_canvas qubix_canvas;

/* Colour roles. Apps never use literal colours. */
typedef struct {
    qubix_color main, text_on_main, highlight, background, tile, selected_tile, icon, name, text, wallpaper;
    qubix_color disabled; /* text, icons and lines of a disabled control */
    bool selected_fill; /* the selected tile is filled, or else framed */
} qubix_theme;

typedef struct {
    uint8_t battery; /* percent; says nothing while battery_unknown is true */
    bool charging; /* current flows into the battery */
    uint8_t wifi; /* bars, 0 to 4; 0 means off */
    uint8_t hour, minute;
    uint16_t year;
    uint8_t month, day;
    uint32_t uptime; /* minutes since the start */
    uint8_t cap;     /* 0 none, 1 LoRa, 2 CC1101 */
    bool plugged;    /* on the charger, also when a full battery takes no current */
    bool battery_unknown; /* the battery doesn't answer, so battery is an old number, or 100 when none has come yet */
} qubix_status;

typedef struct {
    const qubix_theme *theme;
    qubix_status status;
    uint32_t scale;    /* real pixels per logical pixel, as qubix_canvas_scale */
    size_t frame_size; /* the bytes of one frame in RGB565 at that scale, as qubix_frame_size */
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

/* A key that goes down, repeats while held, or comes up. A letter typed with Shift is its
 * capital, with shift set. A repeat has down and repeat set. function is set only for a key
 * that has nothing of its own on the Fn layer, such as Fn+Tab. sym is set for a key typed with
 * Sym, which arrives as its layer gives it, such as !. It is passed by value, so a change to it
 * changes how it is passed: an app must be built with the header of the kit it runs with. */
typedef struct {
    uint32_t named;    /* QUBIX_KEY_CHARACTER for a character */
    uint8_t character; /* when named is QUBIX_KEY_CHARACTER */
    bool down, ctrl, alt;
    bool shift, function, repeat;
    bool sym;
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
    QUBIX_ICON_GO = 41,
    QUBIX_ICON_MUSIC = 42,
    QUBIX_ICON_SATELLITES = 43,
    QUBIX_ICON_AIRCRAFT = 44,
    QUBIX_ICON_RADIO = 45,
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
bool qubix_app_tick(uint32_t elapsed_ms);  /* true quits, as when the work the app waited for has ended */
/* The app left the front, or came back. Out of the front it draws nothing and gets no keys, but
 * ticks go on. The release of a key held then goes elsewhere, so end here what it started. */
void qubix_app_focused(bool on);

/* Calls end once when the app ends: after it quits, and when the device or the emulator asks it to. No
 * qubix_app_ function is called after that. End your threads and the programs you started here. After
 * it the kit stops ignoring SIGPIPE, and a thread that still writes to a program which has gone would
 * end the app with that signal. Set it in qubix_app_start. NULL is nothing to do. */
void qubix_at_end(void (*end)(void));

/* The measures of the screen and of the kit's components, as kit/ui has them, so that an app's
 * own parts line up with theirs. */
enum {
    QUBIX_SCREEN_WIDTH = 320,  /* in logical pixels, at every render scale */
    QUBIX_SCREEN_HEIGHT = 170,
    QUBIX_CONTENT_Y = 19,      /* the area between the title bar and the hint bar, full width */
    QUBIX_CONTENT_HEIGHT = 134,
    QUBIX_BODY_HEIGHT = 130,   /* the room of a screen's body inside the standard padding */
    QUBIX_ROW_HEIGHT = 26,     /* a row of a list: two line boxes */
    QUBIX_COMPACT_HEIGHT = 18, /* a compact control, such as a tab: as high as the title bar */
    QUBIX_DENSE_HEIGHT = 16,   /* a row of a dense list, which shows every row */
    QUBIX_FIELD_HEIGHT = 23,   /* a text field */
    QUBIX_SCREEN_GAP = 3,      /* between the parts of a screen, and between tiles and segments */
    QUBIX_TITLE_ROOM = 22,     /* cells of a title, a fixed share of the bar; more end in ~ */
};

/* Whether a point is inside: the left and top edges are, the right and bottom ones are not. */
bool qubix_rect_contains(qubix_rect rect, int32_t x, int32_t y);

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
int32_t qubix_text_height(uint32_t font); /* of a capital */
/* A line of text in the Ui: a capital with 2 pixels above it and 2 below the baseline. */
int32_t qubix_line_height(uint32_t font);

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

/* Dates, from Jan 1, 1970 to Dec 31, 9999. Anything outside counts as the nearest of them, and so do
 * numbers that are no day: 0, 0, 0 is Jan 1, 1970. */
typedef struct {
    uint16_t year;
    uint8_t month, day;
} qubix_date;
qubix_date qubix_date_from_days(uint32_t days); /* days after Jan 1, 1970 */
const char *qubix_date_weekday(qubix_date date, size_t *length);
/* Writes "Dec 18, 2026" and returns its length. */
size_t qubix_date_print(qubix_date date, char buffer[12]);

/* Local time: the date and time of a moment, given in seconds since 1970 in UTC, in the time
 * zone of the device (TZ, else /etc/localtime; UTC without either). */
typedef struct {
    uint16_t year;
    uint8_t month, day, hour, minute, second;
} qubix_date_time;
qubix_date_time qubix_local_time(int64_t seconds);

/* Where an app keeps a file: settings in ~/.config/qubix, state it could rebuild in
 * ~/.local/state/qubix. QUBIX_HOME, else XDG_CONFIG_HOME or XDG_STATE_HOME, move them; the
 * folder may not exist yet. Writes the path and a NUL into buffer and returns its length
 * without the NUL, or 0 when there is no home folder or the path doesn't fit. */
size_t qubix_config_path(const char *name, size_t name_length, char *buffer, size_t size);
size_t qubix_state_path(const char *name, size_t name_length, char *buffer, size_t size);

/* The clipboard that all apps share: UTF-8 text of at most QUBIX_MAX_CLIPBOARD bytes, which is gone
 * after a restart. Writing returns false and keeps the last text when the new one is too long or
 * isn't UTF-8, or can't be saved. Reading copies the text into buffer, without a NUL, and returns
 * its length: 0 when there is none, it can't be read, or it is longer than size. A buffer of
 * QUBIX_MAX_CLIPBOARD bytes always has room. */
bool qubix_clipboard_write(const char *text, size_t length);
size_t qubix_clipboard_read(char *buffer, size_t size);

/* The example of the system's tour that the app was opened for, such as "camera-zoom", or
 * NULL with length 0 when there is none. Once the app shows the result that the example asks
 * for, qubix_example_done writes "example done" on standard output, and the system counts the
 * example done instead of tried when the app leaves. A second report writes nothing, and
 * without an example nothing happens. */
const char *qubix_example_name(size_t *length);
void qubix_example_done(void);

/* Opens the help of the screen, for an app with another way to it than Fn+H. Call it for a key, in
 * qubix_app_handle_key. A screen with a help of its own may call it too. */
void qubix_help_open(void);

/* SPI through Linux's spidev, for the radios and readers of the caps, such as /dev/spidev0.1.
 * Up to QUBIX_MAX_SPI are open at once; each has a number, or -1 when it can't be opened: not
 * Linux, the emulator without QUBIX_HARDWARE=real, no such device, another app has it, or a mode
 * other than 0 to 3. A transfer sends length bytes of out
 * and receives as many into in, which may be the same bytes, with chip select held. */
int32_t qubix_spi_open(const char *path, size_t length, uint8_t mode, uint32_t speed_hz);
bool qubix_spi_transfer(int32_t spi, const uint8_t *out, uint8_t *in, size_t length);
void qubix_spi_close(int32_t spi);

/* Widgets, as the launcher draws them. */
void qubix_background(qubix_canvas *canvas); /* the plain background colour */
void qubix_wallpaper(qubix_canvas *canvas, qubix_rect area);
void qubix_title_bar(qubix_canvas *canvas, const char *title, size_t length);
void qubix_title_bar_status(qubix_canvas *canvas, const char *title, size_t length, const qubix_status *status);
void qubix_hint_bar(qubix_canvas *canvas, const qubix_hint *hints, size_t count, uint32_t pages, uint32_t page);
void qubix_tile(qubix_canvas *canvas, qubix_rect rect, int32_t icon, const char *name, size_t length, bool selected);
void qubix_list_item(qubix_canvas *canvas, qubix_rect rect, int32_t icon, const char *name, size_t length, bool selected);
void qubix_text_field(qubix_canvas *canvas, qubix_rect rect, const char *prompt, size_t prompt_length, const char *text, size_t length);

/* Text fields with English and Pinyin input, as in kit/text_field.zig. Ctrl+Space switches.
 * Up to QUBIX_MAX_FIELDS are open at once; each has a number. Pass every key, releases too,
 * and act on those the field ignores. Draw it after what its candidates may cover. */
enum { QUBIX_FIELD_IGNORED = 0, QUBIX_FIELD_USED = 1, QUBIX_FIELD_CHANGED = 2 };
int32_t qubix_field_open(size_t limit, bool wrap); /* limit in bytes; -1 when all are open */
void qubix_field_close(int32_t field); /* frees its number for another field */
uint32_t qubix_field_key(int32_t field, qubix_key key);
const char *qubix_field_text(int32_t field, size_t *length); /* valid until the next change */
void qubix_field_set_text(int32_t field, const char *text, size_t length);
bool qubix_field_composing(int32_t field);
void qubix_field_leave(int32_t field); /* on focus loss: drops a word being spelled */
const char *qubix_field_label(int32_t field, size_t *length); /* "EN" or "CN", for the title */
void qubix_field_draw(qubix_canvas *canvas, int32_t field, qubix_rect rect, const char *prompt, size_t prompt_length);
/* The hints while a word is spelled, or 0 for the app's own. */
size_t qubix_field_hints(int32_t field, qubix_hint *hints, size_t room);

/* The Ui: screens built from elements, as kit/ui/ui.zig builds them. Between qubix_ui_begin
 * and qubix_ui_end the app makes elements, styles and nests them, and adds them to the
 * screen; the kit lays them out, paints them and draws the bars, dialogs and notifications
 * on top. An element is a number that is valid until the frame ends; -1 is none, and
 * functions given none do nothing. Text is copied, so it need not outlive the call. Each
 * qubix_element_ function returns the element it was given, so calls nest:
 *
 *     qubix_ui_add(qubix_element_gap(qubix_element_child(qubix_ui_row(), label), QUBIX_SPACE_SMALL));
 */
typedef int32_t qubix_element;
typedef struct {
    const char *text;
    size_t length;
} qubix_string;

/* Colour roles, in the order of qubix_theme. */
enum {
    QUBIX_ROLE_MAIN = 0,
    QUBIX_ROLE_TEXT_ON_MAIN = 1,
    QUBIX_ROLE_HIGHLIGHT = 2,
    QUBIX_ROLE_BACKGROUND = 3,
    QUBIX_ROLE_TILE = 4,
    QUBIX_ROLE_SELECTED_TILE = 5,
    QUBIX_ROLE_ICON = 6,
    QUBIX_ROLE_NAME = 7,
    QUBIX_ROLE_TEXT = 8,
    QUBIX_ROLE_WALLPAPER = 9,
    QUBIX_ROLE_DISABLED = 10,
};

/* The spacing scale, in pixels. Gaps, padding and offsets take these, or any other number. */
enum {
    QUBIX_SPACE_NONE = 0,
    QUBIX_SPACE_TINY = 2,
    QUBIX_SPACE_SCREEN = 3, /* between the parts of a screen, as QUBIX_SCREEN_GAP */
    QUBIX_SPACE_SMALL = 4,
    QUBIX_SPACE_MEDIUM = 8,
    QUBIX_SPACE_LARGE = 12,
};

/* Where children sit across their parent's direction. */
enum { QUBIX_ALIGN_STRETCH = 0, QUBIX_ALIGN_START = 1, QUBIX_ALIGN_CENTER = 2, QUBIX_ALIGN_END = 3 };
/* How children share the free room along it. */
enum { QUBIX_JUSTIFY_START = 0, QUBIX_JUSTIFY_CENTER = 1, QUBIX_JUSTIFY_END = 2, QUBIX_JUSTIFY_BETWEEN = 3 };
enum { QUBIX_CORNER_TOP_LEFT = 0, QUBIX_CORNER_TOP_RIGHT = 1, QUBIX_CORNER_BOTTOM_LEFT = 2, QUBIX_CORNER_BOTTOM_RIGHT = 3 };
enum { QUBIX_TAB_STYLE_PLAIN = 0, QUBIX_TAB_STYLE_SEGMENTED = 1 };

/* The view: once set, the kit clears each frame with the plain background, opens the
 * Ui, calls view with the frame's context, and paints. It no longer calls
 * qubix_app_render; NULL goes back to it. A view may end the frame itself with qubix_ui_end,
 * for drawings whose data lives only until it returns. A program built for the older form,
 * whose view takes nothing, still links and runs: its view ignores the argument. */
void qubix_use_view(void (*view)(const qubix_context *context));
/* A frame of the Ui inside qubix_app_render, drawn over what the canvas has. */
void qubix_ui_begin(qubix_canvas *canvas);
void qubix_ui_end(void);

/* What every screen shares. The kit places it. */
qubix_element qubix_ui_root(void); /* the column between the bars, with the standard padding */
void qubix_ui_add(qubix_element element); /* into the root, under what is there */
void qubix_ui_title(const char *title, size_t length);
void qubix_ui_status(const qubix_status *status); /* what the title bar shows, all of it kept */
void qubix_ui_hint(const char *key, size_t key_length, const char *action, size_t action_length);
/* Keys that work here beside those of the hint bar, for the help that Fn+H opens over any screen
 * of the Ui, such as "ctrl+s" and "save". The hints are in it already. It copies the text, and may
 * be called more than once. */
void qubix_ui_help(const qubix_hint *keys, size_t count);
/* This screen handles Fn+H itself, the key QUBIX_KEY_HELP, such as to show a guide of its own.
 * Say it in each frame of the screen. */
void qubix_ui_own_help(void);
void qubix_ui_pages(uint32_t count, uint32_t current);
void qubix_ui_notification(const char *message, size_t length);

/* What a view returns, as a kit.Screen does in Zig: the title, the body, the hints and the layers
 * in one value. qubix_ui_screen takes it in place of qubix_ui_title, qubix_ui_add, qubix_ui_hint
 * and the rest. A string whose text is NULL, an element of -1 and a field of -1 are none. */
enum { QUBIX_KEEP_START = 0, QUBIX_KEEP_END = 1 };
typedef struct {
    qubix_string title;        /* NULL: no title, and the body gets the room of the title bar */
    uint32_t title_keep;       /* a long title keeps its start, or its end, as a path does */
    qubix_string title_suffix; /* stays whole when the title is cut, such as the input language */
    qubix_element body;        /* what is between the bars: one element */
    bool edge_to_edge;         /* the body fills the room between the bars, without margins */
    const qubix_hint *hints;
    size_t hint_count;
    uint32_t pages, page;      /* the page dots: pages 0 for none */
    int32_t focus;             /* the text field with the keys: its candidates and a word's hints */
    qubix_element modal;       /* a question over the screen, such as a qubix_ui_dialog_box */
    const qubix_hint *modal_hints; /* they replace the screen's while the modal is open */
    size_t modal_hint_count;
    qubix_string notification;
    qubix_element sheet_over, sheet_content;
    qubix_element popover_beside, popover_content;
    const qubix_status *status; /* what the title bar shows for this screen only, or NULL */
} qubix_screen;
void qubix_ui_screen(const qubix_screen *screen);
/* A copy of text that lasts until the frame ends, as the text of an element does, for a title or
 * a hint made in the view. NULL, with kept 0, when the frame has no room or none is open. */
const char *qubix_ui_keep(const char *text, size_t length, size_t *kept);

/* Limits of a binding's own, such as the room it formats text in. Reaching one writes a line in
 * the log of a development build, once, as the kit's own limits do. */
enum { QUBIX_LIMIT_FORMATTED_TEXT = 0, QUBIX_LIMIT_PAINT_DATA = 1, QUBIX_LIMIT_HINTS = 2 };
void qubix_limit_reached(uint32_t limit, size_t capacity);

/* Elements. */
qubix_element qubix_ui_column(void);
qubix_element qubix_ui_row(void);
qubix_element qubix_ui_box(void);
qubix_element qubix_ui_spacer(void); /* grows, and pushes what follows to the end */
qubix_element qubix_ui_text(const char *text, size_t length);
qubix_element qubix_ui_icon(int32_t icon);
/* An icon read at run time, such as that of an installed app: 24 rows of 24 pixels, where bit
 * n of a row is the pixel n from the left. The frame keeps a copy. */
typedef struct {
    uint32_t rows[24];
} qubix_bitmap;
/* Reads 24 lines of 24 characters, # for a pixel, as kit/assets/icons has them. */
bool qubix_bitmap_parse(const char *text, size_t length, qubix_bitmap *bitmap);
qubix_element qubix_ui_bitmap(const qubix_bitmap *bitmap);
/* A drawing of the app's own, in the rect that layout gives it. data is not copied. */
typedef void (*qubix_paint)(qubix_canvas *canvas, qubix_rect rect, const qubix_theme *theme, void *data);
qubix_element qubix_ui_paint(qubix_paint paint, void *data);

qubix_element qubix_element_child(qubix_element parent, qubix_element child);
qubix_element qubix_element_gap(qubix_element element, int32_t space);
qubix_element qubix_element_padding(qubix_element element, int32_t top, int32_t right, int32_t bottom, int32_t left);
/* Padding on some sides, leaving the others as they are: left and right, top and bottom, or one. */
qubix_element qubix_element_padding_x(qubix_element element, int32_t space);
qubix_element qubix_element_padding_y(qubix_element element, int32_t space);
qubix_element qubix_element_padding_top(qubix_element element, int32_t space);
qubix_element qubix_element_padding_right(qubix_element element, int32_t space);
qubix_element qubix_element_padding_bottom(qubix_element element, int32_t space);
qubix_element qubix_element_padding_left(qubix_element element, int32_t space);
qubix_element qubix_element_width(qubix_element element, int32_t width);
qubix_element qubix_element_height(qubix_element element, int32_t height);
qubix_element qubix_element_fill_width(qubix_element element);
qubix_element qubix_element_fill_height(qubix_element element);
qubix_element qubix_element_width_percent(qubix_element element, uint8_t percent);
qubix_element qubix_element_grow(qubix_element element);
qubix_element qubix_element_alignment(qubix_element element, uint32_t alignment);
qubix_element qubix_element_justify(qubix_element element, uint32_t justify);
qubix_element qubix_element_center(qubix_element element); /* children in the middle, both ways */
qubix_element qubix_element_background(qubix_element element, uint32_t role);
qubix_element qubix_element_border(qubix_element element, uint32_t role);
qubix_element qubix_element_border_width(qubix_element element, int32_t width);
/* A line of one pixel along one edge only, such as under a header. */
qubix_element qubix_element_border_top(qubix_element element, uint32_t role);
qubix_element qubix_element_border_bottom(qubix_element element, uint32_t role);
qubix_element qubix_element_corners(qubix_element element, uint32_t role);
qubix_element qubix_element_color(qubix_element element, uint32_t role);
qubix_element qubix_element_font(qubix_element element, uint32_t font);
qubix_element qubix_element_disabled(qubix_element element, bool disabled);
qubix_element qubix_element_clip(qubix_element element);
qubix_element qubix_element_at(qubix_element element, uint32_t corner, int32_t x, int32_t y);
qubix_element qubix_element_wrap(qubix_element element);
qubix_element qubix_element_ellipsis(qubix_element element);
/* The selected look of the theme on a box of the app's own, as list rows and tabs have it:
 * filled in a theme that fills, framed in one that frames. Text and icons inside follow. */
qubix_element qubix_element_selectable(qubix_element element, bool selected);
/* The same for a tile, as on Home: short corners, and a frame of 2 pixels in a theme that frames. */
qubix_element qubix_element_selectable_tile(qubix_element element, bool selected);
/* The role of a part with a colour of its own inside such a box, such as an icon:
 * QUBIX_ROLE_TEXT_ON_MAIN where the selection is filled, else role. */
uint32_t qubix_ui_selected_role(bool selected, uint32_t role);

/* Movement keys: F, X, Z and C or the arrows, Enter and Esc. */
enum { QUBIX_NAV_NONE = 0, QUBIX_NAV_UP = 1, QUBIX_NAV_DOWN = 2, QUBIX_NAV_LEFT = 3, QUBIX_NAV_RIGHT = 4, QUBIX_NAV_ENTER = 5, QUBIX_NAV_BACK = 6 };
uint32_t qubix_nav(qubix_key key);

/* The selection of a list and the rows in view. Start from qubix_list_init. */
enum { QUBIX_SCROLL_LAST_ROW = 0, QUBIX_SCROLL_AS_NEEDED = 1 };
typedef struct {
    uint32_t selected;
    uint32_t rows;   /* rows in view; 0 shows them all */
    uint32_t top;    /* the first row in view, kept for QUBIX_SCROLL_AS_NEEDED */
    uint32_t scroll;
    bool wrap;       /* past the last row comes the first */
    bool typing;     /* a text field has the letters: only the arrows move */
} qubix_list_state;
/* What a key did: nothing, moved the selection, Enter on it, or Esc. */
enum { QUBIX_LIST_NONE = 0, QUBIX_LIST_SELECT = 1, QUBIX_LIST_CONFIRM = 2, QUBIX_LIST_CANCEL = 3 };
qubix_list_state qubix_list_init(void);
uint32_t qubix_list_key(qubix_list_state *state, qubix_key key, size_t count);
uint32_t qubix_list_first(const qubix_list_state *state, size_t count);
/* Keeps the selection on a list of count rows, such as one that a filter made shorter, and in view. */
void qubix_list_clamp(qubix_list_state *state, size_t count);
/* Moves the selection by a number of rows, such as a page of them, stopping at the first and the
 * last row: QUBIX_LIST_SELECT, or QUBIX_LIST_NONE when it was there already. */
uint32_t qubix_list_move_by(qubix_list_state *state, int32_t steps, size_t count);

/* The chosen one of a few options side by side, such as tabs. Start from qubix_tabs_init. */
typedef struct {
    uint32_t selected;
    bool wrap;     /* past the last comes the first */
    bool vertical; /* F/X move instead of Z/C */
    bool disabled; /* shown muted; keys say QUBIX_TABS_DISABLED */
} qubix_tabs_state;
enum { QUBIX_TABS_NONE = 0, QUBIX_TABS_SELECT = 1, QUBIX_TABS_DISABLED = 2 };
qubix_tabs_state qubix_tabs_init(void);
uint32_t qubix_tabs_key(qubix_tabs_state *state, qubix_key key, size_t count);
/* The same, with two options. pages: they turn as on Home. L and M, or Page Up and Page Down, turn
 * them too, and a held key stops at the ends, where a new press goes round. typing: a text field
 * has the letters, so only the arrows, Page Up and Page Down move. */
uint32_t qubix_tabs_key_with(qubix_tabs_state *state, qubix_key key, size_t count, bool pages, bool typing);
uint32_t qubix_tabs_next(qubix_tabs_state *state, size_t count); /* as Ctrl+Tab */

/* Components. They only draw: the states above handle the keys. */
typedef struct {
    qubix_string label;
    qubix_string value; /* length 0 for none */
    int32_t icon;       /* QUBIX_ICON_NONE for none */
} qubix_list_entry;
/* Up to QUBIX_MAX_LIST_ITEMS rows; qubix_ui_list_window takes longer lists. */
qubix_element qubix_ui_list(const qubix_list_state *state, const qubix_list_entry *items, size_t count, bool scroll_bar);
qubix_element qubix_ui_list_row(qubix_list_entry item, bool selected);
qubix_element qubix_ui_tabs(const qubix_tabs_state *state, const qubix_string *labels, size_t count, uint32_t style);
qubix_element qubix_ui_button(const char *label, size_t length, bool primary, bool disabled);
qubix_element qubix_ui_checkbox(const char *label, size_t length, bool checked, bool mixed, bool disabled);
qubix_element qubix_ui_radio(const char *label, size_t length, bool chosen, bool disabled);
qubix_element qubix_ui_toggle_switch(bool on, const char *label, size_t length, bool disabled);
qubix_element qubix_ui_slider(uint8_t percent, bool disabled);
qubix_element qubix_ui_progress(uint8_t percent, const char *caption, size_t length, bool muted);
qubix_element qubix_ui_badge(uint32_t count, bool dot, bool disabled);
qubix_element qubix_ui_key_badge(const char *key, size_t length);
qubix_element qubix_ui_empty_state(const char *message, size_t length, const char *detail, size_t detail_length);
qubix_element qubix_ui_spinner(float angle, bool running);
qubix_element qubix_ui_input(int32_t field, const char *prompt, size_t length); /* a field of qubix_field_open */
qubix_element qubix_ui_scroll_bar(uint32_t first, uint32_t visible, uint32_t total);
qubix_element qubix_ui_tile(int32_t icon, const char *name, size_t length, bool selected);
/* A label and its value on one line; a value that doesn't fit ends in "...". label_width 0
 * makes the label as wide as its text. selected marks the label. */
qubix_element qubix_ui_pair(const char *label, size_t label_length, const char *value, size_t value_length, int32_t label_width, bool selected);
/* selected: the row whose label is marked, or -1. */
qubix_element qubix_ui_description_list(const qubix_string *labels, const qubix_string *values, size_t count, int32_t selected);
/* A question over the screen with a button for each answer; focus says which is focused. */
void qubix_ui_dialog(const char *message, size_t length, const qubix_string *answers, size_t count, const qubix_tabs_state *focus);
/* The box of such a question, for the modal of a qubix_screen. disabled: an answer that shows but
 * can't be given, kept in the disabled colour, or -1. */
qubix_element qubix_ui_dialog_box(const char *message, size_t length, const qubix_string *answers, size_t count, const qubix_tabs_state *focus, int32_t disabled);

/* The controls of a form, as kit.Form draws them. A number between two limits: */
typedef struct {
    int32_t value, min, max;
    bool disabled;
} qubix_range;
/* A slider's track with its number beside it, as wide as the widest value, so nothing moves. */
qubix_element qubix_ui_slider_value(const qubix_range *range);
/* A stepper: the number between marks that say which way it can still go. */
qubix_element qubix_ui_stepper(const qubix_range *range);
/* A choice: the options side by side, the chosen one filled. */
qubix_element qubix_ui_choice(const qubix_string *labels, size_t count, uint32_t chosen, bool disabled);
/* A text field that shows no cursor where another has the keys (active false), is framed in the
 * highlight when the screen found it wrong, or can be read but not changed. */
qubix_element qubix_ui_input_with(int32_t field, const char *prompt, size_t length, bool active, bool invalid, bool read_only);
/* A row of a form: the label as wide as label_width, the width of the widest label's text, marked
 * where the focus is and in the highlight when the field is wrong, then the control. */
qubix_element qubix_ui_form_field(const char *label, size_t length, int32_t label_width, qubix_element control, bool focused, bool invalid);
/* The components of the catalogue's controls. */
/* A header row, marked v when expanded and > when not, and the body indented under it. */
qubix_element qubix_ui_accordion(const char *title, size_t length, bool expanded, qubix_element body, bool selected, bool disabled);
/* A notice with a bar down its left side, in the highlight when something failed. */
qubix_element qubix_ui_alert(const char *title, size_t title_length, const char *message, size_t message_length, bool failed);
/* Actions one under the other; the state's selected one has the focus. */
qubix_element qubix_ui_menu(const qubix_tabs_state *state, const qubix_string *labels, size_t count);
qubix_element qubix_ui_rating(uint32_t value, uint32_t most, bool disabled);
/* A field with the saved choice. open is NULL while closed, else the menu's state. */
qubix_element qubix_ui_select(const qubix_string *labels, size_t count, uint32_t saved, const qubix_tabs_state *open, bool disabled);
/* A bar in place of text that is still loading, as wide as this many characters. */
qubix_element qubix_ui_skeleton(uint32_t characters);
/* failed: the step that failed, or -1. */
qubix_element qubix_ui_steps(const qubix_string *names, size_t count, uint32_t current, int32_t failed, bool disabled);

/* The views and data of the catalogue: table, chart, split view, sheet and popover, and lists
 * with more options. */
typedef struct {
    bool scroll_bar; /* a thin bar beside the rows that shows the part in view */
    bool compact;    /* rows as high as a compact control, for rows without icons */
    bool disabled;   /* muted, with no row marked */
    bool dense;      /* rows of 16 pixels, as qubix_ui_list_dense; it wins over compact */
} qubix_list_options;
qubix_element qubix_ui_list_with(const qubix_list_state *state, const qubix_list_entry *items, size_t count, qubix_list_options options);
/* A list of total rows of which the app gives only those in view: count rows from
 * qubix_list_first(state, total) on. For a list longer than QUBIX_MAX_LIST_ITEMS, or one that
 * is costly to convert whole. */
qubix_element qubix_ui_list_window(const qubix_list_state *state, const qubix_list_entry *shown, size_t count, size_t total, qubix_list_options options);
/* A list entry with what qubix_ui_list_row_with adds: a colour role for the value, or -1 for
 * the row's, and an icon read at run time in place of entry.icon, or NULL. */
typedef struct {
    qubix_list_entry entry;
    int32_t value_color;
    const qubix_bitmap *bitmap;
} qubix_list_entry_with;
/* As qubix_ui_list_window, with such entries. The frame keeps a copy of each bitmap. */
qubix_element qubix_ui_list_window_with(const qubix_list_state *state, const qubix_list_entry_with *shown, size_t count, size_t total, qubix_list_options options);
/* Rows of 16 pixels, for a short fixed list that must show every row, such as the eight
 * Quick Controls. Rows with icons need the full height. */
qubix_element qubix_ui_list_dense(const qubix_list_state *state, const qubix_list_entry *items, size_t count, bool scroll_bar, bool disabled);
/* A row whose value has a colour role of its own, such as a status, or -1 for the row's; and
 * an icon read at run time in place of item.icon, or NULL. The frame keeps a copy. */
qubix_element qubix_ui_list_row_with(qubix_list_entry item, bool selected, int32_t value_color, const qubix_bitmap *bitmap);
/* Tabs with a count for each, such as the updates that wait: a badge after the name when it is
 * above 0. counts has count numbers, or is NULL. */
qubix_element qubix_ui_tabs_with(const qubix_tabs_state *state, const qubix_string *labels, const uint32_t *counts, size_t count, uint32_t style);
typedef struct {
    qubix_string title; /* the header shows when any column has a title */
    uint32_t alignment; /* QUBIX_JUSTIFY_START, or QUBIX_JUSTIFY_END for numbers */
    int32_t color;      /* a QUBIX_ROLE_ for the cells, or -1 for the row's */
} qubix_table_column;
/* The first column takes the room the others leave; they are as wide as their widest cell.
 * cells has row_count rows of column_count cells; up to 16 columns, 64 rows and 512 cells.
 * selected: the marked row, or -1. */
qubix_element qubix_ui_table(const qubix_table_column *columns, size_t column_count, const qubix_string *cells, size_t row_count, int32_t selected, bool compact, bool disabled);
enum { QUBIX_CHART_STYLE_BARS = 0, QUBIX_CHART_STYLE_POINTS = 1 };
/* Up to 128 values between low and high, copied. cursor: the value in the highlight colour,
 * or -1. It grows to the room it is given. */
qubix_element qubix_ui_chart(const int32_t *values, size_t count, int32_t low, int32_t high, int32_t cursor, uint32_t style, bool disabled);
/* A sample that wasn't taken, such as a second in which a receiver didn't listen: its slot stays
 * empty, so the chart shows a gap. */
enum { QUBIX_CHART_MISSING = -2147483648 };
/* A quiet dotted line across a chart at a value, with a short label at its left, such as "-70".
 * A value outside the chart has no line. */
typedef struct {
    int32_t value;
    qubix_string label;
} qubix_chart_guide;
typedef struct {
    int32_t low, high;
    int32_t cursor;    /* the value in the highlight colour, or -1 */
    uint32_t style;
    bool disabled;
    int32_t threshold; /* values at or above it in the highlight too, or QUBIX_CHART_MISSING for none */
    int32_t gap;       /* pixels between bars, such as QUBIX_SPACE_TINY for 30 or more; 0 is QUBIX_SPACE_MEDIUM, -1 is none */
    uint32_t unlit;    /* the QUBIX_ROLE_ of the values nothing lights; 0 is QUBIX_ROLE_MAIN */
    const qubix_chart_guide *guides; /* up to QUBIX_MAX_CHART_GUIDES; the widest label takes its room from the plot */
    size_t guide_count;
} qubix_chart_options;
/* As qubix_ui_chart, with a threshold, such as the level of a trigger, another gap, guide lines
 * or another colour. What an initializer leaves out after threshold is as in qubix_ui_chart. */
qubix_element qubix_ui_chart_with(const int32_t *values, size_t count, qubix_chart_options options);
/* Layers that the kit places once the screen is laid out: a sheet over the bottom of an
 * element, leaving its first row in view, and a popover beside an element. */
void qubix_ui_sheet(qubix_element over, qubix_element content);
void qubix_ui_popover(qubix_element beside, qubix_element content);
/* Two framed panes that share the room: share is the first one's part, from 0 to 100. Beside
 * each other a handle marks the divider. It fills its parent. */
qubix_element qubix_ui_split_view(qubix_element first, qubix_element second, uint8_t share, bool stacked, bool disabled);

#ifdef __cplusplus
}
#endif

#endif
