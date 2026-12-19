/* The OCaml side of the kit's C interface: the five qubix_app_ functions call the closures that
 * app.ml registers, and the qubix_ml_ functions are the externals of qubix.ml. Drawing goes to
 * the frame being rendered. */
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

value qubix_ml_text_width(value text) { return Val_int(qubix_text_width(QUBIX_FONT_MONO, caml_string_length(text))); }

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

value qubix_ml_theme(value unit) {
    CAMLparam1(unit);
    CAMLlocal1(theme);
    const qubix_theme *roles = context->theme;
    const qubix_color colors[] = {roles->main, roles->text_on_main, roles->highlight, roles->background, roles->tile,
                                  roles->selected_tile, roles->icon, roles->name, roles->text, roles->wallpaper};
    theme = caml_alloc_tuple(11);
    for (int index = 0; index < 10; index++) Store_field(theme, index, value_of_color(colors[index]));
    Store_field(theme, 10, Val_bool(roles->selected_fill));
    CAMLreturn(theme);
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
