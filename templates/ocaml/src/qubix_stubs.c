/* The OCaml side of the kit's C interface: the five qubix_app_ functions call the closures that
 * app.ml registers, and the qubix_ml_ functions are the externals of qubix.ml. Drawing, and
 * building screens with the Ui, go to the frame being rendered. */
#include <qubix.h>

#include <caml/alloc.h>
#include <caml/callback.h>
#include <caml/memory.h>
#include <caml/mlvalues.h>

static qubix_canvas *canvas;
static const qubix_context *context;

static qubix_color color_of(value color) {
    long rgb = Long_val(color);
    return (qubix_color){(uint8_t)(rgb >> 16), (uint8_t)(rgb >> 8), (uint8_t)rgb};
}

static value value_of_color(qubix_color color) { return Val_long(color.r << 16 | color.g << 8 | color.b); }

static qubix_rect rect_of(value rect) {
    return (qubix_rect){Int_val(Field(rect, 0)), Int_val(Field(rect, 1)), Int_val(Field(rect, 2)), Int_val(Field(rect, 3))};
}

static value call(const char *name, value argument) { return caml_callback(*caml_named_value(name), argument); }

void qubix_app_start(void) {
    static char *argv[] = {"app", NULL};
    caml_startup(argv);
}

bool qubix_app_handle_key(qubix_key key) {
    CAMLparam0();
    CAMLlocal1(record);
    record = caml_alloc_tuple(5);
    Store_field(record, 0, Val_int(key.named));
    Store_field(record, 1, Val_int(key.character));
    Store_field(record, 2, Val_bool(key.down));
    Store_field(record, 3, Val_bool(key.ctrl));
    Store_field(record, 4, Val_bool(key.alt));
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

void qubix_app_tick(uint32_t elapsed_ms) { call("qubix_tick", Val_int(elapsed_ms)); }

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
    qubix_status converted = context->status;
    converted.battery = (uint8_t)Int_val(Field(status, 0));
    converted.charging = Bool_val(Field(status, 1));
    converted.wifi = (uint8_t)Int_val(Field(status, 2));
    converted.hour = (uint8_t)Int_val(Field(status, 3));
    converted.minute = (uint8_t)Int_val(Field(status, 4));
    qubix_title_bar_status(canvas, String_val(title), caml_string_length(title), &converted);
    return Val_unit;
}

value qubix_ml_hint_bar(value hints, value pages, value page) {
    qubix_hint converted[8];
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
                                  roles->selected_tile, roles->icon, roles->name, roles->text, roles->wallpaper};
    theme = caml_alloc_tuple(11);
    for (int index = 0; index < 10; index++) Store_field(theme, index, value_of_color(colors[index]));
    Store_field(theme, 10, Val_bool(roles->selected_fill));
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
    status = caml_alloc_tuple(10);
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
    CAMLreturn(status);
}

value qubix_ml_advance(value font) { return Val_int(qubix_text_width((uint32_t)Int_val(font), 1)); }

value qubix_ml_cap_height(value font) { return Val_int(qubix_text_height((uint32_t)Int_val(font))); }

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
    if (area.w > 0 && area.h > 0 && caml_string_length(rgb) >= (size_t)area.w * (size_t)area.h * 3)
        qubix_image(canvas, area, (const uint8_t *)Bytes_val(rgb));
    return Val_unit;
}

value qubix_ml_dots(value unit) {
    (void)unit;
    qubix_dots(canvas);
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
    return (qubix_date){(uint16_t)Int_val(Field(date, 0)), (uint8_t)Int_val(Field(date, 1)), (uint8_t)Int_val(Field(date, 2))};
}

value qubix_ml_date_from_days(value days) {
    CAMLparam1(days);
    CAMLlocal1(date);
    qubix_date converted = qubix_date_from_days((uint32_t)Long_val(days));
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

static qubix_key key_of(value key) {
    return (qubix_key){(uint32_t)Int_val(Field(key, 0)), (uint8_t)Int_val(Field(key, 1)), Bool_val(Field(key, 2)), Bool_val(Field(key, 3)),
                       Bool_val(Field(key, 4))};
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
 * structs. A key changes a copy, which goes back into the record. */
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

value qubix_ml_tabs_key(value state, value key, value count) {
    qubix_tabs_state tabs = tabs_state_of(state);
    uint32_t outcome = qubix_tabs_key(&tabs, key_of(key), (size_t)Long_val(count));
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
#define MAX_LABELS 32
#define MAX_ITEMS 512

static qubix_element element_of(value element) { return (qubix_element)Long_val(element); }

/* Muted comes after the ten roles: it is the wallpaper's colour. */
static uint32_t role_of(value role) {
    long number = Long_val(role);
    return number > QUBIX_ROLE_WALLPAPER ? QUBIX_ROLE_WALLPAPER : (uint32_t)number;
}

static qubix_string string_of(value text) { return (qubix_string){String_val(text), caml_string_length(text)}; }

/* An OCaml string array as C strings; as many as fit. */
static size_t strings_of(value array, qubix_string *strings) {
    size_t count = Wosize_val(array);
    if (count > MAX_LABELS) count = MAX_LABELS;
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
    qubix_status converted = {0};
    if (context) converted = context->status;
    converted.battery = (uint8_t)Int_val(Field(status, 0));
    converted.charging = Bool_val(Field(status, 1));
    converted.wifi = (uint8_t)Int_val(Field(status, 2));
    converted.hour = (uint8_t)Int_val(Field(status, 3));
    converted.minute = (uint8_t)Int_val(Field(status, 4));
    qubix_ui_status(&converted);
    return Val_unit;
}

value qubix_ml_ui_hint(value key, value action) {
    qubix_ui_hint(String_val(key), caml_string_length(key), String_val(action), caml_string_length(action));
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

value qubix_ml_ui_dialog(value message, value answers, value focus) {
    qubix_string strings[MAX_LABELS];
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

value qubix_ml_ui_paint(value number) { return Val_long(qubix_ui_paint(paint_number, (void *)(intptr_t)Long_val(number))); }

value qubix_ml_ui_child(value child, value parent) { return Val_long(qubix_element_child(element_of(parent), element_of(child))); }

value qubix_ml_ui_gap(value space, value element) { return Val_long(qubix_element_gap(element_of(element), Int_val(space))); }

value qubix_ml_ui_padding(value top, value right, value bottom, value left, value element) {
    return Val_long(qubix_element_padding(element_of(element), Int_val(top), Int_val(right), Int_val(bottom), Int_val(left)));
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

/* The rows of a list. The kit copies only those in view. */
static qubix_list_entry entries[MAX_ITEMS];

value qubix_ml_ui_list(value state, value names, value scroll_bar) {
    size_t count = Wosize_val(names);
    if (count > MAX_ITEMS) count = MAX_ITEMS;
    for (size_t index = 0; index < count; index++) entries[index] = (qubix_list_entry){string_of(Field(names, index)), {"", 0}, QUBIX_ICON_NONE};
    qubix_list_state list = list_state_of(state);
    return Val_long(qubix_ui_list(&list, entries, count, Bool_val(scroll_bar)));
}

/* An item is { label; value : string option; icon : int option }. */
static qubix_list_entry entry_of(value item) {
    value text = Field(item, 1), icon = Field(item, 2);
    return (qubix_list_entry){string_of(Field(item, 0)), Is_block(text) ? string_of(Field(text, 0)) : (qubix_string){"", 0},
                              Is_block(icon) ? Int_val(Field(icon, 0)) : QUBIX_ICON_NONE};
}

value qubix_ml_ui_list_items(value state, value items, value scroll_bar) {
    size_t count = Wosize_val(items);
    if (count > MAX_ITEMS) count = MAX_ITEMS;
    for (size_t index = 0; index < count; index++) entries[index] = entry_of(Field(items, index));
    qubix_list_state list = list_state_of(state);
    return Val_long(qubix_ui_list(&list, entries, count, Bool_val(scroll_bar)));
}

value qubix_ml_ui_list_row(value item, value selected) { return Val_long(qubix_ui_list_row(entry_of(item), Bool_val(selected))); }

value qubix_ml_ui_tabs(value state, value labels, value style) {
    qubix_string strings[MAX_LABELS];
    size_t count = strings_of(labels, strings);
    qubix_tabs_state tabs = tabs_state_of(state);
    return Val_long(qubix_ui_tabs(&tabs, strings, count, (uint32_t)Int_val(style)));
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
    return Val_long(qubix_ui_scroll_bar((uint32_t)Long_val(first), (uint32_t)Long_val(visible), (uint32_t)Long_val(total)));
}

value qubix_ml_ui_tile(value icon, value name, value selected) {
    return Val_long(qubix_ui_tile(Int_val(icon), String_val(name), caml_string_length(name), Bool_val(selected)));
}

/* Labels and values pair up as far as the shorter array goes. */
value qubix_ml_ui_description_list(value labels, value values, value selected) {
    qubix_string label_strings[MAX_LABELS], value_strings[MAX_LABELS];
    size_t count = strings_of(labels, label_strings), value_count = strings_of(values, value_strings);
    if (value_count < count) count = value_count;
    return Val_long(qubix_ui_description_list(label_strings, value_strings, count, Int_val(selected)));
}
