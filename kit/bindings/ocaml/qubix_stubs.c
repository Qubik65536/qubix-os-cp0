/* The OCaml side of the kit's C interface: the six qubix_app_ functions call the closures that
 * app.ml registers, and the qubix_ml_ functions are the externals of qubix.ml. Drawing, and
 * building screens with the Ui, go to the frame being rendered. */
#include <qubix.h>

#if QUBIX_INTERFACE != 5
#error "qubix_stubs.c is written for revision 5 of the kit's C interface, and qubix.h has another: take both from one kit"
#endif

#include <caml/alloc.h>
#include <caml/callback.h>
#include <caml/memory.h>
#include <caml/mlvalues.h>

static qubix_canvas *canvas;
static const qubix_context *context;

/* An OCaml integer has more bits than most fields of C. One that doesn't fit becomes the nearest that
 * does: cut to size, -1 would be the largest number and 256 would be 0. */
static int64_t nearest(value number, int64_t low, int64_t high) {
    int64_t wide = Long_val(number);
    return wide < low ? low : wide > high ? high : wide;
}

static qubix_color color_of(value color) {
    long rgb = Long_val(color);
    return (qubix_color){(uint8_t)(rgb >> 16), (uint8_t)(rgb >> 8), (uint8_t)rgb};
}

static value value_of_color(qubix_color color) { return Val_long(color.r << 16 | color.g << 8 | color.b); }

static qubix_rect rect_of(value rect) {
    return (qubix_rect){Int_val(Field(rect, 0)), Int_val(Field(rect, 1)), Int_val(Field(rect, 2)), Int_val(Field(rect, 3))};
}

static value call(const char *name, value argument) { return caml_callback(*caml_named_value(name), argument); }

/* A status record of qubix.ml, every field in the order of qubix_status. */
static qubix_status status_of(value status) {
    return (qubix_status){
        .battery = (uint8_t)Int_val(Field(status, 0)),
        .charging = Bool_val(Field(status, 1)),
        .wifi = (uint8_t)Int_val(Field(status, 2)),
        .hour = (uint8_t)Int_val(Field(status, 3)),
        .minute = (uint8_t)Int_val(Field(status, 4)),
        .year = (uint16_t)nearest(Field(status, 5), 0, UINT16_MAX),
        .month = (uint8_t)nearest(Field(status, 6), 0, UINT8_MAX),
        .day = (uint8_t)nearest(Field(status, 7), 0, UINT8_MAX),
        .uptime = (uint32_t)Long_val(Field(status, 8)),
        .cap = (uint8_t)Int_val(Field(status, 9)),
        .plugged = Bool_val(Field(status, 10)),
        .battery_unknown = Bool_val(Field(status, 11)),
    };
}

void qubix_app_start(void) {
    static char *argv[] = {"app", NULL};
    caml_startup(argv);
}

bool qubix_app_handle_key(qubix_key key) {
    CAMLparam0();
    CAMLlocal1(record);
    record = caml_alloc_tuple(9);
    Store_field(record, 0, Val_int(key.named));
    Store_field(record, 1, Val_int(key.character));
    Store_field(record, 2, Val_bool(key.down));
    Store_field(record, 3, Val_bool(key.ctrl));
    Store_field(record, 4, Val_bool(key.alt));
    Store_field(record, 5, Val_bool(key.shift));
    Store_field(record, 6, Val_bool(key.function));
    Store_field(record, 7, Val_bool(key.repeat));
    Store_field(record, 8, Val_bool(key.sym));
    bool quit = Bool_val(call("qubix_handle_key", record));
    CAMLreturnT(bool, quit);
}

void qubix_app_render(qubix_canvas *frame_canvas, const qubix_context *frame_context) {
    canvas = frame_canvas;
    context = frame_context;
    call("qubix_render", Val_unit);
    canvas = NULL;
    context = NULL;
}

int32_t qubix_app_tick_interval(void) { return Int_val(call("qubix_tick_interval", Val_unit)); }

bool qubix_app_tick(uint32_t elapsed_ms) { return Bool_val(call("qubix_tick", Val_int(elapsed_ms))); }

void qubix_app_focused(bool on) { call("qubix_focused", Val_bool(on)); }

value qubix_ml_fill(value rect, value color) {
    qubix_fill(canvas, rect_of(rect), color_of(color));
    return Val_unit;
}

value qubix_ml_stroke(value rect, value thickness, value color) {
    qubix_stroke(canvas, rect_of(rect), Int_val(thickness), color_of(color));
    return Val_unit;
}

value qubix_ml_corners(value rect, value length, value color) {
    qubix_stroke_corners(canvas, rect_of(rect), Int_val(length), color_of(color));
    return Val_unit;
}

value qubix_ml_polygon(value xy, value color) {
    float points[32];
    size_t count = Wosize_val(xy) / Double_wosize;
    if (count > 32) count = 32;
    for (size_t index = 0; index < count; index++) points[index] = (float)Double_flat_field(xy, index);
    qubix_fill_polygon(canvas, points, count / 2, color_of(color));
    return Val_unit;
}

value qubix_ml_text(value font, value x, value y, value text, value color) {
    qubix_text(canvas, (uint32_t)Int_val(font), Int_val(x), Int_val(y), String_val(text), caml_string_length(text), color_of(color));
    return Val_unit;
}

value qubix_ml_text_width(value text) {
    return Val_int(qubix_text_measure(QUBIX_FONT_MONO, String_val(text), caml_string_length(text)));
}

value qubix_ml_measure(value font, value text) {
    return Val_int(qubix_text_measure((uint32_t)Int_val(font), String_val(text), caml_string_length(text)));
}

value qubix_ml_icon(value icon, value x, value y, value color) {
    qubix_icon(canvas, Int_val(icon), Int_val(x), Int_val(y), color_of(color));
    return Val_unit;
}

value qubix_ml_background(value unit) {
    (void)unit;
    qubix_background(canvas);
    return Val_unit;
}

value qubix_ml_wallpaper(value rect) {
    qubix_wallpaper(canvas, rect_of(rect));
    return Val_unit;
}

value qubix_ml_title_bar(value title) {
    qubix_title_bar(canvas, String_val(title), caml_string_length(title));
    return Val_unit;
}

value qubix_ml_title_bar_status(value title, value status) {
    qubix_status converted = status_of(status);
    qubix_title_bar_status(canvas, String_val(title), caml_string_length(title), &converted);
    return Val_unit;
}

value qubix_ml_hint_bar(value hints, value pages, value page) {
    qubix_hint converted[QUBIX_MAX_HINTS];
    size_t count = 0;
    for (value rest = hints; rest != Val_emptylist && count < 8; rest = Field(rest, 1)) {
        value hint = Field(rest, 0);
        value key = Field(hint, 0), action = Field(hint, 1);
        converted[count++] = (qubix_hint){String_val(key), caml_string_length(key), String_val(action), caml_string_length(action)};
    }
    qubix_hint_bar(canvas, converted, count, (uint32_t)Int_val(pages), (uint32_t)Int_val(page));
    return Val_unit;
}

value qubix_ml_tile(value rect, value icon, value name, value selected) {
    qubix_tile(canvas, rect_of(rect), Int_val(icon), String_val(name), caml_string_length(name), Bool_val(selected));
    return Val_unit;
}

value qubix_ml_list_item(value rect, value icon, value name, value selected) {
    qubix_list_item(canvas, rect_of(rect), Int_val(icon), String_val(name), caml_string_length(name), Bool_val(selected));
    return Val_unit;
}

value qubix_ml_text_field(value rect, value prompt, value text) {
    qubix_text_field(canvas, rect_of(rect), String_val(prompt), caml_string_length(prompt), String_val(text), caml_string_length(text));
    return Val_unit;
}

static value value_of_theme(const qubix_theme *roles) {
    CAMLparam0();
    CAMLlocal1(theme);
    const qubix_color colors[] = {roles->main, roles->text_on_main, roles->highlight, roles->background, roles->tile,
                                  roles->selected_tile, roles->icon, roles->name, roles->text, roles->wallpaper, roles->disabled};
    theme = caml_alloc_tuple(12);
    for (int index = 0; index < 11; index++) Store_field(theme, index, value_of_color(colors[index]));
    Store_field(theme, 11, Val_bool(roles->selected_fill));
    CAMLreturn(theme);
}

value qubix_ml_theme(value unit) {
    (void)unit;
    return value_of_theme(context->theme);
}

value qubix_ml_status(value unit) {
    CAMLparam1(unit);
    CAMLlocal1(status);
    const qubix_status *device = &context->status;
    status = caml_alloc_tuple(12);
    Store_field(status, 0, Val_int(device->battery));
    Store_field(status, 1, Val_bool(device->charging));
    Store_field(status, 2, Val_int(device->wifi));
    Store_field(status, 3, Val_int(device->hour));
    Store_field(status, 4, Val_int(device->minute));
    Store_field(status, 5, Val_int(device->year));
    Store_field(status, 6, Val_int(device->month));
    Store_field(status, 7, Val_int(device->day));
    Store_field(status, 8, Val_int(device->uptime));
    Store_field(status, 9, Val_int(device->cap));
    Store_field(status, 10, Val_bool(device->plugged));
    Store_field(status, 11, Val_bool(device->battery_unknown));
    CAMLreturn(status);
}

value qubix_ml_advance(value font) { return Val_int(qubix_text_width((uint32_t)Int_val(font), 1)); }

value qubix_ml_cap_height(value font) { return Val_int(qubix_text_height((uint32_t)Int_val(font))); }

value qubix_ml_line_height(value font) { return Val_int(qubix_line_height((uint32_t)Int_val(font))); }

value qubix_ml_rect_contains(value rect, value x, value y) { return Val_bool(qubix_rect_contains(rect_of(rect), Int_val(x), Int_val(y))); }

/* The measures of qubix.h, in the order of Qubix.measures. */
value qubix_ml_measures(value unit) {
    (void)unit;
    static const int32_t measures[] = {QUBIX_SCREEN_WIDTH, QUBIX_SCREEN_HEIGHT, QUBIX_CONTENT_Y,     QUBIX_CONTENT_HEIGHT, QUBIX_ROW_HEIGHT,
                                       QUBIX_COMPACT_HEIGHT, QUBIX_DENSE_HEIGHT, QUBIX_FIELD_HEIGHT, QUBIX_SCREEN_GAP,
                                       QUBIX_TITLE_ROOM,     QUBIX_BODY_HEIGHT};
    value record = caml_alloc_tuple(sizeof measures / sizeof measures[0]);
    for (size_t index = 0; index < sizeof measures / sizeof measures[0]; index++) Store_field(record, index, Val_int(measures[index]));
    return record;
}

value qubix_ml_scale(value unit) {
    (void)unit;
    return Val_int(qubix_canvas_scale(canvas));
}

value qubix_ml_frame_size(value unit) {
    (void)unit;
    return Val_long(qubix_frame_size(canvas));
}

value qubix_ml_clear(value color) {
    qubix_clear(canvas, color_of(color));
    return Val_unit;
}

value qubix_ml_blend_pixel(value x, value y, value color, value alpha) {
    qubix_blend_pixel(canvas, Int_val(x), Int_val(y), color_of(color), (uint8_t)Int_val(alpha));
    return Val_unit;
}

/* A buffer shorter than the rectangle needs draws nothing, rather than reading past its end. */
value qubix_ml_image(value rect, value rgb) {
    qubix_rect area = rect_of(rect);
    if (area.w > 0 && area.h > 0 && caml_string_length(rgb) >= (uint64_t)area.w * (uint64_t)area.h * 3)
        qubix_image(canvas, area, (const uint8_t *)Bytes_val(rgb));
    return Val_unit;
}

value qubix_ml_icon_count(value unit) {
    (void)unit;
    return Val_int(qubix_icon_count());
}

value qubix_ml_icon_name(value icon) {
    size_t length;
    const char *name = qubix_icon_name(Int_val(icon), &length);
    return caml_alloc_initialized_string(length, name);
}

value qubix_ml_theme_count(value unit) {
    (void)unit;
    return Val_int(qubix_theme_count());
}

value qubix_ml_theme_name(value index) {
    size_t length;
    const char *name = qubix_theme_name((uint32_t)Int_val(index), &length);
    return caml_alloc_initialized_string(length, name);
}

value qubix_ml_theme_builtin(value index) {
    CAMLparam1(index);
    CAMLlocal1(theme);
    qubix_theme roles;
    if (Int_val(index) < 0 || !qubix_theme_builtin((uint32_t)Int_val(index), &roles)) CAMLreturn(Val_none);
    theme = value_of_theme(&roles);
    CAMLreturn(caml_alloc_some(theme));
}

value qubix_ml_theme_parse(value source) {
    CAMLparam1(source);
    CAMLlocal2(payload, outcome);
    qubix_theme roles;
    const char *error;
    size_t error_length;
    /* The kit keeps no pointer to the source, so the OCaml string can move afterwards. */
    if (qubix_theme_parse(String_val(source), caml_string_length(source), &roles, &error, &error_length)) {
        payload = value_of_theme(&roles);
        outcome = caml_alloc_small(1, 0);
    } else {
        payload = caml_alloc_initialized_string(error_length, error);
        outcome = caml_alloc_small(1, 1);
    }
    Field(outcome, 0) = payload;
    CAMLreturn(outcome);
}

static qubix_date date_of(value date) {
    return (qubix_date){(uint16_t)nearest(Field(date, 0), 0, UINT16_MAX), (uint8_t)nearest(Field(date, 1), 0, UINT8_MAX),
                        (uint8_t)nearest(Field(date, 2), 0, UINT8_MAX)};
}

value qubix_ml_date_from_days(value days) {
    CAMLparam1(days);
    CAMLlocal1(date);
    qubix_date converted = qubix_date_from_days((uint32_t)nearest(days, 0, UINT32_MAX));
    date = caml_alloc_tuple(3);
    Store_field(date, 0, Val_int(converted.year));
    Store_field(date, 1, Val_int(converted.month));
    Store_field(date, 2, Val_int(converted.day));
    CAMLreturn(date);
}

value qubix_ml_date_weekday(value date) {
    size_t length;
    const char *name = qubix_date_weekday(date_of(date), &length);
    return caml_alloc_initialized_string(length, name);
}

value qubix_ml_date_print(value date) {
    char buffer[12];
    size_t length = qubix_date_print(date_of(date), buffer);
    return caml_alloc_initialized_string(length, buffer);
}

value qubix_ml_local_time(value seconds) {
    CAMLparam1(seconds);
    CAMLlocal1(moment);
    qubix_date_time local = qubix_local_time((int64_t)Long_val(seconds));
    moment = caml_alloc_tuple(6);
    Store_field(moment, 0, Val_int(local.year));
    Store_field(moment, 1, Val_int(local.month));
    Store_field(moment, 2, Val_int(local.day));
    Store_field(moment, 3, Val_int(local.hour));
    Store_field(moment, 4, Val_int(local.minute));
    Store_field(moment, 5, Val_int(local.second));
    CAMLreturn(moment);
}

static value path_option(size_t (*find)(const char *, size_t, char *, size_t), value name) {
    CAMLparam1(name);
    CAMLlocal1(path);
    char buffer[4096];
    size_t length = find(String_val(name), caml_string_length(name), buffer, sizeof buffer);
    if (length == 0) CAMLreturn(Val_none);
    path = caml_alloc_initialized_string(length, buffer);
    CAMLreturn(caml_alloc_some(path));
}

value qubix_ml_config_path(value name) { return path_option(qubix_config_path, name); }
value qubix_ml_state_path(value name) { return path_option(qubix_state_path, name); }

value qubix_ml_clipboard_write(value text) {
    return Val_bool(qubix_clipboard_write(String_val(text), caml_string_length(text)));
}

/* Too large for the stack, and the runtime calls an app on one thread. */
static char clipboard[QUBIX_MAX_CLIPBOARD];

value qubix_ml_clipboard_read(value unit) {
    (void)unit;
    size_t length = qubix_clipboard_read(clipboard, sizeof clipboard);
    return caml_alloc_initialized_string(length, clipboard);
}

value qubix_ml_example_name(value unit) {
    CAMLparam1(unit);
    CAMLlocal1(name);
    size_t length = 0;
    const char *found = qubix_example_name(&length);
    if (found == NULL) CAMLreturn(Val_none);
    name = caml_alloc_initialized_string(length, found);
    CAMLreturn(caml_alloc_some(name));
}

value qubix_ml_example_done(value unit) {
    (void)unit;
    qubix_example_done();
    return Val_unit;
}

value qubix_ml_help_open(value unit) {
    (void)unit;
    qubix_help_open();
    return Val_unit;
}

value qubix_ml_spi_open(value path, value mode, value speed) {
    CAMLparam3(path, mode, speed);
    /* The kit checks the mode too, but 256 would reach it as mode 0. */
    if (nearest(mode, 0, 3) != Long_val(mode) || nearest(speed, 0, UINT32_MAX) != Long_val(speed)) CAMLreturn(Val_none);
    int32_t number = qubix_spi_open(String_val(path), caml_string_length(path), (uint8_t)Int_val(mode), (uint32_t)Long_val(speed));
    if (number < 0) CAMLreturn(Val_none);
    CAMLreturn(caml_alloc_some(Val_int(number)));
}

/* The bytes are sent and received in place; nothing is allocated meanwhile, so they stay put. */
value qubix_ml_spi_transfer(value spi, value bytes) {
    uint8_t *data = Bytes_val(bytes);
    return Val_bool(qubix_spi_transfer(Int_val(spi), data, data, caml_string_length(bytes)));
}

value qubix_ml_spi_close(value spi) {
    qubix_spi_close(Int_val(spi));
    return Val_unit;
}

static qubix_key key_of(value key) {
    return (qubix_key){(uint32_t)Int_val(Field(key, 0)), (uint8_t)Int_val(Field(key, 1)), Bool_val(Field(key, 2)), Bool_val(Field(key, 3)),
                       Bool_val(Field(key, 4)),            Bool_val(Field(key, 5)),          Bool_val(Field(key, 6)), Bool_val(Field(key, 7)),
                       Bool_val(Field(key, 8))};
}

value qubix_ml_field_open(value limit, value wrap) { return Val_int(qubix_field_open((size_t)Long_val(limit), Bool_val(wrap))); }

value qubix_ml_field_close(value field) {
    qubix_field_close(Int_val(field));
    return Val_unit;
}

/* The outcome's constructors are numbered as QUBIX_FIELD_ is. */
value qubix_ml_field_key(value field, value key) { return Val_int(qubix_field_key(Int_val(field), key_of(key))); }

value qubix_ml_field_text(value field) {
    size_t length;
    const char *text = qubix_field_text(Int_val(field), &length);
    return caml_alloc_initialized_string(length, text);
}

value qubix_ml_field_set_text(value field, value text) {
    qubix_field_set_text(Int_val(field), String_val(text), caml_string_length(text));
    return Val_unit;
}

value qubix_ml_field_composing(value field) { return Val_bool(qubix_field_composing(Int_val(field))); }

value qubix_ml_field_leave(value field) {
    qubix_field_leave(Int_val(field));
    return Val_unit;
}

value qubix_ml_field_label(value field) {
    size_t length;
    const char *label = qubix_field_label(Int_val(field), &length);
    return caml_alloc_initialized_string(length, label);
}

value qubix_ml_field_draw(value field, value rect, value prompt) {
    qubix_field_draw(canvas, Int_val(field), rect_of(rect), String_val(prompt), caml_string_length(prompt));
    return Val_unit;
}

value qubix_ml_field_hints(value field) {
    CAMLparam1(field);
    CAMLlocal4(list, cell, pair, text);
    qubix_hint hints[4];
    size_t count = qubix_field_hints(Int_val(field), hints, 4);
    list = Val_emptylist;
    while (count > 0) {
        count--;
        pair = caml_alloc_tuple(2);
        text = caml_alloc_initialized_string(hints[count].key_length, hints[count].key);
        Store_field(pair, 0, text);
        text = caml_alloc_initialized_string(hints[count].action_length, hints[count].action);
        Store_field(pair, 1, text);
        cell = caml_alloc_tuple(2);
        Store_field(cell, 0, pair);
        Store_field(cell, 1, list);
        list = cell;
    }
    CAMLreturn(list);
}

/* Movement keys, numbered as QUBIX_NAV_ is. */
value qubix_ml_nav(value key) { return Val_int(qubix_nav(key_of(key))); }

/* List and tabs states are mutable OCaml records with their fields in the order of the C
 * structs. The pages and typing of tabs come after those and go with a key. A key changes a copy, which goes back into the record. */
static qubix_list_state list_state_of(value state) {
    return (qubix_list_state){(uint32_t)Long_val(Field(state, 0)), (uint32_t)Long_val(Field(state, 1)), (uint32_t)Long_val(Field(state, 2)),
                              (uint32_t)Long_val(Field(state, 3)), Bool_val(Field(state, 4)), Bool_val(Field(state, 5))};
}

static qubix_tabs_state tabs_state_of(value state) {
    return (qubix_tabs_state){(uint32_t)Long_val(Field(state, 0)), Bool_val(Field(state, 1)), Bool_val(Field(state, 2)), Bool_val(Field(state, 3))};
}

value qubix_ml_list_key(value state, value key, value count) {
    qubix_list_state list = list_state_of(state);
    uint32_t outcome = qubix_list_key(&list, key_of(key), (size_t)Long_val(count));
    Store_field(state, 0, Val_long(list.selected));
    Store_field(state, 2, Val_long(list.top));
    return Val_int(outcome);
}

value qubix_ml_list_first(value state, value count) {
    qubix_list_state list = list_state_of(state);
    return Val_long(qubix_list_first(&list, (size_t)Long_val(count)));
}

value qubix_ml_list_clamp(value state, value count) {
    qubix_list_state list = list_state_of(state);
    qubix_list_clamp(&list, (size_t)Long_val(count));
    Store_field(state, 0, Val_long(list.selected));
    Store_field(state, 2, Val_long(list.top));
    return Val_unit;
}

value qubix_ml_list_move_by(value state, value steps, value count) {
    qubix_list_state list = list_state_of(state);
    uint32_t outcome = qubix_list_move_by(&list, (int32_t)Long_val(steps), (size_t)Long_val(count));
    Store_field(state, 0, Val_long(list.selected));
    Store_field(state, 2, Val_long(list.top));
    return Val_int(outcome);
}

value qubix_ml_tabs_key(value state, value key, value count) {
    qubix_tabs_state tabs = tabs_state_of(state);
    uint32_t outcome = qubix_tabs_key_with(&tabs, key_of(key), (size_t)Long_val(count), Bool_val(Field(state, 4)), Bool_val(Field(state, 5)));
    Store_field(state, 0, Val_long(tabs.selected));
    return Val_int(outcome);
}

value qubix_ml_tabs_next(value state, value count) {
    qubix_tabs_state tabs = tabs_state_of(state);
    uint32_t outcome = qubix_tabs_next(&tabs, (size_t)Long_val(count));
    Store_field(state, 0, Val_long(tabs.selected));
    return Val_int(outcome);
}

/* The Ui. Elements pass through as OCaml integers. Strings are read in place: the kit copies
 * them before the call returns, and nothing here allocates on the OCaml heap meanwhile, so they
 * can't move. Constructors without arguments arrive as numbers in the order of the C enums. */

static qubix_element element_of(value element) { return (qubix_element)Long_val(element); }

/* Muted comes after the ten other roles: it is the disabled role. */
static uint32_t role_of(value role) {
    long number = Long_val(role);
    return number > QUBIX_ROLE_DISABLED ? QUBIX_ROLE_DISABLED : (uint32_t)number;
}

static qubix_string string_of(value text) { return (qubix_string){String_val(text), caml_string_length(text)}; }

/* An OCaml string array as C strings; as many as fit. */
static size_t strings_of(value array, qubix_string *strings) {
    size_t count = Wosize_val(array);
    if (count > QUBIX_MAX_LABELS) count = QUBIX_MAX_LABELS;
    for (size_t index = 0; index < count; index++) strings[index] = string_of(Field(array, index));
    return count;
}

/* Calls the drawing that Qubix.Ui.paint numbered, with the canvas that the kit paints. */
static void paint_number(qubix_canvas *frame_canvas, qubix_rect rect, const qubix_theme *theme, void *data) {
    CAMLparam0();
    CAMLlocal2(area, roles);
    qubix_canvas *outer = canvas;
    canvas = frame_canvas;
    area = caml_alloc_tuple(4);
    Store_field(area, 0, Val_int(rect.x));
    Store_field(area, 1, Val_int(rect.y));
    Store_field(area, 2, Val_int(rect.w));
    Store_field(area, 3, Val_int(rect.h));
    roles = value_of_theme(theme);
    caml_callback3(*caml_named_value("qubix_paint"), Val_long((intptr_t)data), area, roles);
    canvas = outer;
    CAMLreturn0;
}

/* Only while the kit renders is there a canvas to build on; otherwise every element is none. */
value qubix_ml_ui_begin(value unit) {
    (void)unit;
    if (canvas) qubix_ui_begin(canvas);
    return Val_unit;
}

value qubix_ml_ui_end(value unit) {
    (void)unit;
    qubix_ui_end();
    return Val_unit;
}

value qubix_ml_ui_root(value unit) {
    (void)unit;
    return Val_long(qubix_ui_root());
}

value qubix_ml_ui_add(value element) {
    qubix_ui_add(element_of(element));
    return Val_unit;
}

value qubix_ml_ui_title(value title) {
    qubix_ui_title(String_val(title), caml_string_length(title));
    return Val_unit;
}

value qubix_ml_ui_status(value status) {
    qubix_status converted = status_of(status);
    qubix_ui_status(&converted);
    return Val_unit;
}

/* The view of Qubix.Ui.use_view. The kit has opened the frame; the view ends it, so that the
 * drawings it numbered are still there when the kit paints. */
static void view_frame(const qubix_context *frame_context) {
    const qubix_context *outer = context;
    context = frame_context;
    call("qubix_view", Val_unit);
    qubix_ui_end();
    context = outer;
}

value qubix_ml_use_view(value unit) {
    (void)unit;
    qubix_use_view(view_frame);
    return Val_unit;
}

value qubix_ml_ui_hint(value key, value action) {
    qubix_ui_hint(String_val(key), caml_string_length(key), String_val(action), caml_string_length(action));
    return Val_unit;
}

value qubix_ml_ui_help(value key, value action) {
    qubix_hint hint = {String_val(key), caml_string_length(key), String_val(action), caml_string_length(action)};
    qubix_ui_help(&hint, 1);
    return Val_unit;
}

value qubix_ml_ui_own_help(value unit) {
    (void)unit;
    qubix_ui_own_help();
    return Val_unit;
}

value qubix_ml_ui_pages(value count, value current) {
    qubix_ui_pages((uint32_t)Long_val(count), (uint32_t)Long_val(current));
    return Val_unit;
}

value qubix_ml_ui_notification(value message) {
    qubix_ui_notification(String_val(message), caml_string_length(message));
    return Val_unit;
}

/* Hints of OCaml, (badge, action) pairs, as the C interface takes them; as many as the bar holds. */
static size_t hints_of(value list, qubix_hint *hints) {
    size_t count = 0;
    for (; list != Val_emptylist && count < QUBIX_MAX_HINTS; list = Field(list, 1), count++) {
        value pair = Field(list, 0);
        hints[count] = (qubix_hint){String_val(Field(pair, 0)), caml_string_length(Field(pair, 0)), String_val(Field(pair, 1)),
                                    caml_string_length(Field(pair, 1))};
    }
    if (list != Val_emptylist) qubix_limit_reached(QUBIX_LIMIT_HINTS, QUBIX_MAX_HINTS);
    return count;
}

static qubix_string optional_string(value option) {
    if (option == Val_none) return (qubix_string){NULL, 0};
    return string_of(Some_val(option));
}

/* A Qubix.raw_screen, its fields in order. The kit copies its text before the call returns. */
value qubix_ml_ui_screen(value screen) {
    qubix_hint hints[QUBIX_MAX_HINTS], modal_hints[QUBIX_MAX_HINTS];
    qubix_screen raw = {
        .title = optional_string(Field(screen, 0)),
        .title_keep = Bool_val(Field(screen, 1)) ? QUBIX_KEEP_END : QUBIX_KEEP_START,
        .title_suffix = string_of(Field(screen, 2)),
        .body = element_of(Field(screen, 3)),
        .edge_to_edge = Bool_val(Field(screen, 4)),
        .hints = hints,
        .hint_count = hints_of(Field(screen, 5), hints),
        .pages = (uint32_t)Long_val(Field(screen, 6)),
        .page = (uint32_t)Long_val(Field(screen, 7)),
        .focus = (int32_t)Long_val(Field(screen, 8)),
        .modal = element_of(Field(screen, 9)),
        .modal_hints = modal_hints,
        .modal_hint_count = hints_of(Field(screen, 10), modal_hints),
        .notification = optional_string(Field(screen, 11)),
        .sheet_over = element_of(Field(screen, 12)),
        .sheet_content = element_of(Field(screen, 13)),
        .popover_beside = element_of(Field(screen, 14)),
        .popover_content = element_of(Field(screen, 15)),
        .status = NULL,
    };
    qubix_ui_screen(&raw);
    return Val_unit;
}

value qubix_ml_paint_room_full(value capacity) {
    qubix_limit_reached(QUBIX_LIMIT_PAINT_DATA, (size_t)Long_val(capacity));
    return Val_unit;
}

value qubix_ml_ui_dialog_box(value message, value answers, value focus, value disabled) {
    qubix_string strings[QUBIX_MAX_LABELS];
    size_t count = strings_of(answers, strings);
    qubix_tabs_state state = tabs_state_of(focus);
    return Val_long(qubix_ui_dialog_box(String_val(message), caml_string_length(message), strings, count, &state, (int32_t)Long_val(disabled)));
}

static qubix_range range_of(value number, value low, value high, value disabled) {
    return (qubix_range){(int32_t)Long_val(number), (int32_t)Long_val(low), (int32_t)Long_val(high), Bool_val(disabled)};
}

value qubix_ml_ui_slider_value(value number, value low, value high, value disabled) {
    qubix_range range = range_of(number, low, high, disabled);
    return Val_long(qubix_ui_slider_value(&range));
}

value qubix_ml_ui_stepper(value number, value low, value high, value disabled) {
    qubix_range range = range_of(number, low, high, disabled);
    return Val_long(qubix_ui_stepper(&range));
}

value qubix_ml_ui_choice(value labels, value chosen, value disabled) {
    qubix_string strings[QUBIX_MAX_LABELS];
    size_t count = strings_of(labels, strings);
    return Val_long(qubix_ui_choice(strings, count, (uint32_t)Long_val(chosen), Bool_val(disabled)));
}

value qubix_ml_ui_input_with(value field, value prompt, value active, value invalid, value read_only) {
    return Val_long(qubix_ui_input_with(Int_val(field), String_val(prompt), caml_string_length(prompt), Bool_val(active), Bool_val(invalid), Bool_val(read_only)));
}

value qubix_ml_ui_form_field(value label, value width, value control, value focused, value invalid) {
    return Val_long(qubix_ui_form_field(String_val(label), caml_string_length(label), Int_val(width), element_of(control), Bool_val(focused), Bool_val(invalid)));
}

value qubix_ml_ui_dialog(value message, value answers, value focus) {
    qubix_string strings[QUBIX_MAX_LABELS];
    size_t count = strings_of(answers, strings);
    qubix_tabs_state state = tabs_state_of(focus);
    qubix_ui_dialog(String_val(message), caml_string_length(message), strings, count, &state);
    return Val_unit;
}

value qubix_ml_ui_column(value unit) {
    (void)unit;
    return Val_long(qubix_ui_column());
}

value qubix_ml_ui_row(value unit) {
    (void)unit;
    return Val_long(qubix_ui_row());
}

value qubix_ml_ui_box(value unit) {
    (void)unit;
    return Val_long(qubix_ui_box());
}

value qubix_ml_ui_spacer(value unit) {
    (void)unit;
    return Val_long(qubix_ui_spacer());
}

value qubix_ml_ui_text(value text) { return Val_long(qubix_ui_text(String_val(text), caml_string_length(text))); }

value qubix_ml_ui_icon(value icon) { return Val_long(qubix_ui_icon(Int_val(icon))); }

/* A bitmap is an array of 24 rows; bit n of a row is the pixel n from the left. */
value qubix_ml_bitmap_parse(value text) {
    CAMLparam1(text);
    CAMLlocal1(rows);
    qubix_bitmap bitmap;
    if (!qubix_bitmap_parse(String_val(text), caml_string_length(text), &bitmap)) CAMLreturn(Val_none);
    rows = caml_alloc_tuple(24);
    for (int row = 0; row < 24; row++) Store_field(rows, row, Val_long(bitmap.rows[row]));
    CAMLreturn(caml_alloc_some(rows));
}

value qubix_ml_ui_bitmap(value rows) {
    qubix_bitmap bitmap = {{0}};
    size_t count = Wosize_val(rows) < 24 ? Wosize_val(rows) : 24;
    for (size_t row = 0; row < count; row++) bitmap.rows[row] = (uint32_t)Long_val(Field(rows, row));
    return Val_long(qubix_ui_bitmap(&bitmap));
}

value qubix_ml_ui_paint(value number) { return Val_long(qubix_ui_paint(paint_number, (void *)(intptr_t)Long_val(number))); }

value qubix_ml_ui_child(value child, value parent) { return Val_long(qubix_element_child(element_of(parent), element_of(child))); }

value qubix_ml_ui_gap(value space, value element) { return Val_long(qubix_element_gap(element_of(element), Int_val(space))); }

value qubix_ml_ui_padding(value top, value right, value bottom, value left, value element) {
    return Val_long(qubix_element_padding(element_of(element), Int_val(top), Int_val(right), Int_val(bottom), Int_val(left)));
}

value qubix_ml_ui_padding_x(value space, value element) { return Val_long(qubix_element_padding_x(element_of(element), Int_val(space))); }

value qubix_ml_ui_padding_y(value space, value element) { return Val_long(qubix_element_padding_y(element_of(element), Int_val(space))); }

value qubix_ml_ui_padding_top(value space, value element) { return Val_long(qubix_element_padding_top(element_of(element), Int_val(space))); }

value qubix_ml_ui_padding_right(value space, value element) {
    return Val_long(qubix_element_padding_right(element_of(element), Int_val(space)));
}

value qubix_ml_ui_padding_bottom(value space, value element) {
    return Val_long(qubix_element_padding_bottom(element_of(element), Int_val(space)));
}

value qubix_ml_ui_padding_left(value space, value element) {
    return Val_long(qubix_element_padding_left(element_of(element), Int_val(space)));
}

value qubix_ml_ui_width(value width, value element) { return Val_long(qubix_element_width(element_of(element), Int_val(width))); }

value qubix_ml_ui_height(value height, value element) { return Val_long(qubix_element_height(element_of(element), Int_val(height))); }

value qubix_ml_ui_fill_width(value element) { return Val_long(qubix_element_fill_width(element_of(element))); }

value qubix_ml_ui_fill_height(value element) { return Val_long(qubix_element_fill_height(element_of(element))); }

value qubix_ml_ui_width_percent(value percent, value element) {
    long clamped = Long_val(percent) < 0 ? 0 : Long_val(percent) > 100 ? 100 : Long_val(percent);
    return Val_long(qubix_element_width_percent(element_of(element), (uint8_t)clamped));
}

value qubix_ml_ui_grow(value element) { return Val_long(qubix_element_grow(element_of(element))); }

value qubix_ml_ui_alignment(value alignment, value element) {
    return Val_long(qubix_element_alignment(element_of(element), (uint32_t)Int_val(alignment)));
}

value qubix_ml_ui_justify(value justify, value element) { return Val_long(qubix_element_justify(element_of(element), (uint32_t)Int_val(justify))); }

value qubix_ml_ui_center(value element) { return Val_long(qubix_element_center(element_of(element))); }

value qubix_ml_ui_background(value role, value element) { return Val_long(qubix_element_background(element_of(element), role_of(role))); }

value qubix_ml_ui_border(value role, value element) { return Val_long(qubix_element_border(element_of(element), role_of(role))); }

value qubix_ml_ui_border_width(value width, value element) { return Val_long(qubix_element_border_width(element_of(element), Int_val(width))); }

value qubix_ml_ui_border_top(value role, value element) { return Val_long(qubix_element_border_top(element_of(element), role_of(role))); }

value qubix_ml_ui_border_bottom(value role, value element) { return Val_long(qubix_element_border_bottom(element_of(element), role_of(role))); }

value qubix_ml_ui_corners(value role, value element) { return Val_long(qubix_element_corners(element_of(element), role_of(role))); }

value qubix_ml_ui_color(value role, value element) { return Val_long(qubix_element_color(element_of(element), role_of(role))); }

value qubix_ml_ui_font(value font, value element) { return Val_long(qubix_element_font(element_of(element), (uint32_t)Int_val(font))); }

value qubix_ml_ui_disabled(value disabled, value element) { return Val_long(qubix_element_disabled(element_of(element), Bool_val(disabled))); }

value qubix_ml_ui_clip(value element) { return Val_long(qubix_element_clip(element_of(element))); }

value qubix_ml_ui_at(value corner, value x, value y, value element) {
    return Val_long(qubix_element_at(element_of(element), (uint32_t)Int_val(corner), Int_val(x), Int_val(y)));
}

value qubix_ml_ui_wrap(value element) { return Val_long(qubix_element_wrap(element_of(element))); }

value qubix_ml_ui_ellipsis(value element) { return Val_long(qubix_element_ellipsis(element_of(element))); }

value qubix_ml_ui_selectable(value selected, value element) { return Val_long(qubix_element_selectable(element_of(element), Bool_val(selected))); }

value qubix_ml_ui_selectable_tile(value selected, value element) {
    return Val_long(qubix_element_selectable_tile(element_of(element), Bool_val(selected)));
}

/* 1 when the part takes Text_on_main, else the role's own number. */
value qubix_ml_ui_selected_role(value selected, value role) { return Val_long(qubix_ui_selected_role(Bool_val(selected), role_of(role))); }

/* A role option: none is -1, the row's own colour. */
static int32_t role_option_of(value role) { return Is_block(role) ? (int32_t)role_of(Field(role, 0)) : -1; }

/* A bitmap of qubix.ml: 24 rows, or fewer, of which the rest are empty. */
static qubix_bitmap bitmap_of(value rows) {
    qubix_bitmap bitmap = {{0}};
    size_t count = Wosize_val(rows) < 24 ? Wosize_val(rows) : 24;
    for (size_t row = 0; row < count; row++) bitmap.rows[row] = (uint32_t)Long_val(Field(rows, row));
    return bitmap;
}

/* The rows of a list in view, and their bitmaps; only they go to the kit, so a list may be as
 * long as it likes. */
static qubix_list_entry_with entries[QUBIX_MAX_LIST_ITEMS];
static qubix_bitmap bitmaps[QUBIX_MAX_LIST_ITEMS];

/* An item is { label; value : string option; icon : int option; value_color; bitmap }. */
static qubix_list_entry entry_of(value item) {
    value text = Field(item, 1), icon = Field(item, 2);
    return (qubix_list_entry){string_of(Field(item, 0)), Is_block(text) ? string_of(Field(text, 0)) : (qubix_string){"", 0},
                              Is_block(icon) ? Int_val(Field(icon, 0)) : QUBIX_ICON_NONE};
}

static qubix_list_entry_with item_entry(value item, size_t index) {
    value bitmap = Field(item, 4);
    if (Is_block(bitmap)) bitmaps[index] = bitmap_of(Field(bitmap, 0));
    return (qubix_list_entry_with){entry_of(item), role_option_of(Field(item, 3)), Is_block(bitmap) ? &bitmaps[index] : NULL};
}

static qubix_list_entry_with name_entry(value name, size_t index) {
    (void)index;
    return (qubix_list_entry_with){{string_of(name), {"", 0}, QUBIX_ICON_NONE}, -1, NULL};
}

/* The options are { scroll_bar; compact; dense; disabled }. */
static qubix_list_options list_options_of(value options) {
    return (qubix_list_options){.scroll_bar = Bool_val(Field(options, 0)),
                                .compact = Bool_val(Field(options, 1)),
                                .dense = Bool_val(Field(options, 2)),
                                .disabled = Bool_val(Field(options, 3))};
}

/* Rows are names or items; entry makes a row of the kit of either. */
static value list_window(value state, value rows, qubix_list_entry_with (*entry)(value, size_t), value options) {
    qubix_list_state list = list_state_of(state);
    size_t total = Wosize_val(rows), first = qubix_list_first(&list, total);
    size_t shown = list.rows == 0 || first + list.rows > total ? total - first : list.rows;
    if (shown > QUBIX_MAX_LIST_ITEMS) shown = QUBIX_MAX_LIST_ITEMS;
    for (size_t index = 0; index < shown; index++) entries[index] = entry(Field(rows, first + index), index);
    return Val_long(qubix_ui_list_window_with(&list, entries, shown, total, list_options_of(options)));
}

/* A list too long to pass whole: shown has the names in view, from the first on, and total
 * counts every row. */
value qubix_ml_ui_list_window(value state, value shown_names, value total, value options) {
    qubix_list_state list = list_state_of(state);
    size_t shown = Wosize_val(shown_names);
    if (shown > QUBIX_MAX_LIST_ITEMS) shown = QUBIX_MAX_LIST_ITEMS;
    for (size_t index = 0; index < shown; index++) entries[index] = name_entry(Field(shown_names, index), index);
    return Val_long(qubix_ui_list_window_with(&list, entries, shown, (size_t)Long_val(total), list_options_of(options)));
}

value qubix_ml_ui_list(value state, value names, value options) { return list_window(state, names, name_entry, options); }

value qubix_ml_ui_list_items(value state, value items, value options) { return list_window(state, items, item_entry, options); }

/* A row with neither a colour of its own nor a bitmap is a plain row. */
value qubix_ml_ui_list_row(value item, value selected, value value_color, value bitmap) {
    if (!Is_block(value_color) && !Is_block(bitmap)) return Val_long(qubix_ui_list_row(entry_of(item), Bool_val(selected)));
    qubix_bitmap icon = Is_block(bitmap) ? bitmap_of(Field(bitmap, 0)) : (qubix_bitmap){{0}};
    return Val_long(qubix_ui_list_row_with(entry_of(item), Bool_val(selected), role_option_of(value_color), Is_block(bitmap) ? &icon : NULL));
}

/* Tabs without counts are plain tabs; counts missing at the end are 0. */
value qubix_ml_ui_tabs(value state, value labels, value counts, value style) {
    qubix_string strings[QUBIX_MAX_LABELS];
    size_t count = strings_of(labels, strings);
    qubix_tabs_state tabs = tabs_state_of(state);
    if (Wosize_val(counts) == 0) return Val_long(qubix_ui_tabs(&tabs, strings, count, (uint32_t)Int_val(style)));
    uint32_t numbers[QUBIX_MAX_LABELS] = {0};
    for (size_t index = 0; index < count && index < Wosize_val(counts); index++) {
        long number = Long_val(Field(counts, index));
        numbers[index] = number < 0 ? 0 : (uint32_t)number;
    }
    return Val_long(qubix_ui_tabs_with(&tabs, strings, numbers, count, (uint32_t)Int_val(style)));
}

value qubix_ml_ui_button(value label, value primary, value disabled) {
    return Val_long(qubix_ui_button(String_val(label), caml_string_length(label), Bool_val(primary), Bool_val(disabled)));
}

value qubix_ml_ui_checkbox(value label, value checked, value mixed, value disabled) {
    return Val_long(qubix_ui_checkbox(String_val(label), caml_string_length(label), Bool_val(checked), Bool_val(mixed), Bool_val(disabled)));
}

value qubix_ml_ui_radio(value label, value chosen, value disabled) {
    return Val_long(qubix_ui_radio(String_val(label), caml_string_length(label), Bool_val(chosen), Bool_val(disabled)));
}

value qubix_ml_ui_toggle_switch(value on, value label, value disabled) {
    return Val_long(qubix_ui_toggle_switch(Bool_val(on), String_val(label), caml_string_length(label), Bool_val(disabled)));
}

/* Percentages outside 0 to 100 are cut to it, rather than wrapping in a byte. */
static uint8_t percent_of(value percent) {
    long number = Long_val(percent);
    return (uint8_t)(number < 0 ? 0 : number > 100 ? 100 : number);
}

value qubix_ml_ui_slider(value percent, value disabled) { return Val_long(qubix_ui_slider(percent_of(percent), Bool_val(disabled))); }

value qubix_ml_ui_progress(value percent, value caption, value muted) {
    return Val_long(qubix_ui_progress(percent_of(percent), String_val(caption), caml_string_length(caption), Bool_val(muted)));
}

value qubix_ml_ui_badge(value count, value dot, value disabled) {
    long number = Long_val(count);
    return Val_long(qubix_ui_badge(number < 0 ? 0 : (uint32_t)number, Bool_val(dot), Bool_val(disabled)));
}

value qubix_ml_ui_key_badge(value key) { return Val_long(qubix_ui_key_badge(String_val(key), caml_string_length(key))); }

value qubix_ml_ui_empty_state(value message, value detail) {
    return Val_long(qubix_ui_empty_state(String_val(message), caml_string_length(message), String_val(detail), caml_string_length(detail)));
}

value qubix_ml_ui_spinner(value angle, value running) { return Val_long(qubix_ui_spinner((float)Double_val(angle), Bool_val(running))); }

value qubix_ml_ui_input(value field, value prompt) {
    return Val_long(qubix_ui_input(Int_val(field), String_val(prompt), caml_string_length(prompt)));
}

value qubix_ml_ui_scroll_bar(value first, value visible, value total) {
    return Val_long(qubix_ui_scroll_bar((uint32_t)nearest(first, 0, UINT32_MAX), (uint32_t)nearest(visible, 0, UINT32_MAX),
                                        (uint32_t)nearest(total, 0, UINT32_MAX)));
}

value qubix_ml_ui_tile(value icon, value name, value selected) {
    return Val_long(qubix_ui_tile(Int_val(icon), String_val(name), caml_string_length(name), Bool_val(selected)));
}

value qubix_ml_ui_pair(value label, value text, value label_width, value selected) {
    return Val_long(qubix_ui_pair(String_val(label), caml_string_length(label), String_val(text), caml_string_length(text), Int_val(label_width),
                                  Bool_val(selected)));
}

/* Labels and values pair up as far as the shorter array goes. */
value qubix_ml_ui_description_list(value labels, value values, value selected) {
    qubix_string label_strings[QUBIX_MAX_LABELS], value_strings[QUBIX_MAX_LABELS];
    size_t count = strings_of(labels, label_strings), value_count = strings_of(values, value_strings);
    if (value_count < count) count = value_count;
    return Val_long(qubix_ui_description_list(label_strings, value_strings, count, Int_val(selected)));
}

value qubix_ml_ui_accordion(value title, value expanded, value body, value selected, value disabled) {
    return Val_long(qubix_ui_accordion(String_val(title), caml_string_length(title), Bool_val(expanded), element_of(body), Bool_val(selected),
                                       Bool_val(disabled)));
}

value qubix_ml_ui_alert(value title, value message, value failed) {
    return Val_long(qubix_ui_alert(String_val(title), caml_string_length(title), String_val(message), caml_string_length(message), Bool_val(failed)));
}

value qubix_ml_ui_menu(value state, value labels) {
    qubix_string strings[QUBIX_MAX_LABELS];
    size_t count = strings_of(labels, strings);
    qubix_tabs_state focus = tabs_state_of(state);
    return Val_long(qubix_ui_menu(&focus, strings, count));
}

/* Counts below 0 are 0, rather than wrapping. */
static uint32_t count_of(value number) { return Long_val(number) < 0 ? 0 : (uint32_t)Long_val(number); }

value qubix_ml_ui_rating(value stars, value most, value disabled) {
    return Val_long(qubix_ui_rating(count_of(stars), count_of(most), Bool_val(disabled)));
}

/* The menu is a Tabs_state.t option: none while the select is closed. */
value qubix_ml_ui_select(value labels, value saved, value menu, value disabled) {
    qubix_string strings[QUBIX_MAX_LABELS];
    size_t count = strings_of(labels, strings);
    qubix_tabs_state focus = {0};
    if (Is_block(menu)) focus = tabs_state_of(Field(menu, 0));
    return Val_long(qubix_ui_select(strings, count, count_of(saved), Is_block(menu) ? &focus : NULL, Bool_val(disabled)));
}

value qubix_ml_ui_skeleton(value characters) { return Val_long(qubix_ui_skeleton(count_of(characters))); }

value qubix_ml_ui_steps(value names, value current, value failed, value disabled) {
    qubix_string strings[QUBIX_MAX_LABELS];
    size_t count = strings_of(names, strings);
    return Val_long(qubix_ui_steps(strings, count, count_of(current), Int_val(failed), Bool_val(disabled)));
}

/* The cells of a table go to the kit row by row; a row shorter than the columns ends in empty
 * cells, and rows past the kit's limits are left out. */
static qubix_table_column table_columns[QUBIX_MAX_TABLE_COLUMNS];
static qubix_string table_cells[QUBIX_MAX_TABLE_CELLS];

/* A column is { title; alignment : justify; color : role option }. */
value qubix_ml_ui_table(value columns, value rows, value selected, value compact, value disabled) {
    size_t width = Wosize_val(columns) < QUBIX_MAX_TABLE_COLUMNS ? Wosize_val(columns) : QUBIX_MAX_TABLE_COLUMNS;
    for (size_t index = 0; index < width; index++) {
        value column = Field(columns, index);
        table_columns[index] =
            (qubix_table_column){string_of(Field(column, 0)), (uint32_t)Int_val(Field(column, 1)), role_option_of(Field(column, 2))};
    }
    size_t height = Wosize_val(rows);
    if (height > QUBIX_MAX_TABLE_ROWS) height = QUBIX_MAX_TABLE_ROWS;
    if (width > 0 && height > QUBIX_MAX_TABLE_CELLS / width) height = QUBIX_MAX_TABLE_CELLS / width;
    for (size_t row = 0; row < height; row++) {
        value cells = Field(rows, row);
        for (size_t index = 0; index < width; index++)
            table_cells[row * width + index] = index < Wosize_val(cells) ? string_of(Field(cells, index)) : (qubix_string){"", 0};
    }
    return Val_long(qubix_ui_table(table_columns, width, table_cells, height, Int_val(selected), Bool_val(compact), Bool_val(disabled)));
}

/* The number of a missing sample stays what it is, and no other value becomes it. */
static int32_t sample_of(value number) {
    return Long_val(number) == INT32_MIN ? INT32_MIN : (int32_t)nearest(number, INT32_MIN + 1, INT32_MAX);
}

/* marks are the cursor, or -1, and the threshold, or QUBIX_CHART_MISSING for none. look is the
 * style, the gap in pixels, the role of unlit values and whether it is disabled. A guide is its
 * value and its label. */
value qubix_ml_ui_chart(value values, value range, value marks, value look, value guides) {
    int32_t numbers[QUBIX_MAX_CHART_VALUES];
    size_t count = Wosize_val(values) < QUBIX_MAX_CHART_VALUES ? Wosize_val(values) : QUBIX_MAX_CHART_VALUES;
    for (size_t index = 0; index < count; index++) numbers[index] = sample_of(Field(values, index));
    qubix_chart_guide lines[QUBIX_MAX_CHART_GUIDES];
    size_t line_count = Wosize_val(guides) < QUBIX_MAX_CHART_GUIDES ? Wosize_val(guides) : QUBIX_MAX_CHART_GUIDES;
    for (size_t index = 0; index < line_count; index++) {
        value guide = Field(guides, index);
        lines[index] = (qubix_chart_guide){sample_of(Field(guide, 0)), string_of(Field(guide, 1))};
    }
    qubix_chart_options options = {
        .low = sample_of(Field(range, 0)),
        .high = sample_of(Field(range, 1)),
        .cursor = Int_val(Field(marks, 0)),
        .style = (uint32_t)Int_val(Field(look, 0)),
        .disabled = Bool_val(Field(look, 3)),
        .threshold = sample_of(Field(marks, 1)),
        .gap = Int_val(Field(look, 1)),
        .unlit = (uint32_t)Int_val(Field(look, 2)),
        .guides = lines,
        .guide_count = line_count,
    };
    return Val_long(qubix_ui_chart_with(numbers, count, options));
}

value qubix_ml_ui_sheet(value over, value content) {
    qubix_ui_sheet(element_of(over), element_of(content));
    return Val_unit;
}

value qubix_ml_ui_popover(value beside, value content) {
    qubix_ui_popover(element_of(beside), element_of(content));
    return Val_unit;
}

value qubix_ml_ui_split_view(value first, value second, value share, value stacked, value disabled) {
    return Val_long(qubix_ui_split_view(element_of(first), element_of(second), percent_of(share), Bool_val(stacked), Bool_val(disabled)));
}
