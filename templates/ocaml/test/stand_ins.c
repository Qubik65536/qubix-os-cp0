/* Stand-ins for the kit, so that the tests run without it. Text is 8 pixels a character, and
 * every date is Jan 1, 1970. */
#include <caml/alloc.h>
#include <caml/memory.h>
#include <caml/mlvalues.h>

value qubix_ml_fill() { return Val_unit; }
value qubix_ml_stroke() { return Val_unit; }
value qubix_ml_corners() { return Val_unit; }
value qubix_ml_icon() { return Val_unit; }
value qubix_ml_background() { return Val_unit; }
value qubix_ml_wallpaper() { return Val_unit; }
value qubix_ml_title_bar() { return Val_unit; }
value qubix_ml_title_bar_status() { return Val_unit; }
value qubix_ml_hint_bar() { return Val_unit; }
value qubix_ml_tile() { return Val_unit; }
value qubix_ml_list_item() { return Val_unit; }
value qubix_ml_text_field() { return Val_unit; }
value qubix_ml_text() { return Val_unit; }
value qubix_ml_polygon() { return Val_unit; }
value qubix_ml_text_width(value text) { return Val_int(8 * caml_string_length(text)); }
value qubix_ml_measure(value font, value text) { (void)font; return Val_int(8 * caml_string_length(text)); }
value qubix_ml_theme() { value theme = caml_alloc_tuple(11); for (int i = 0; i < 11; i++) Store_field(theme, i, Val_int(0)); return theme; }
value qubix_ml_theme_builtin() { CAMLparam0(); CAMLlocal1(theme); theme = qubix_ml_theme(); CAMLreturn(caml_alloc_some(theme)); }
value qubix_ml_theme_parse() { CAMLparam0(); CAMLlocal2(theme, outcome); theme = qubix_ml_theme(); outcome = caml_alloc_small(1, 0); Field(outcome, 0) = theme; CAMLreturn(outcome); }
value qubix_ml_theme_count() { return Val_int(2); }
value qubix_ml_theme_name() { return caml_copy_string("default"); }
value qubix_ml_advance() { return Val_int(8); }
value qubix_ml_cap_height() { return Val_int(10); }
value qubix_ml_scale() { return Val_int(1); }
value qubix_ml_frame_size() { return Val_long(320 * 170 * 2); }
value qubix_ml_clear() { return Val_unit; }
value qubix_ml_blend_pixel() { return Val_unit; }
value qubix_ml_image() { return Val_unit; }
value qubix_ml_dots() { return Val_unit; }
value qubix_ml_icon_count() { return Val_int(26); }
value qubix_ml_icon_name() { return caml_copy_string("icon"); }
value qubix_ml_date_from_days() { value date = caml_alloc_tuple(3); Store_field(date, 0, Val_int(1970)); Store_field(date, 1, Val_int(1)); Store_field(date, 2, Val_int(1)); return date; }
value qubix_ml_date_weekday() { return caml_copy_string("Thursday"); }
value qubix_ml_date_print() { return caml_copy_string("Jan 1, 1970"); }
value qubix_ml_status() { value status = caml_alloc_tuple(10); for (int i = 0; i < 10; i++) Store_field(status, i, Val_int(0)); return status; }
value qubix_ml_field_open() { return Val_int(-1); }
value qubix_ml_field_close() { return Val_unit; }
value qubix_ml_field_key() { return Val_int(0); }
value qubix_ml_field_text() { return caml_copy_string(""); }
value qubix_ml_field_set_text() { return Val_unit; }
value qubix_ml_field_composing() { return Val_false; }
value qubix_ml_field_leave() { return Val_unit; }
value qubix_ml_field_label() { return caml_copy_string("EN"); }
value qubix_ml_field_draw() { return Val_unit; }
value qubix_ml_field_hints() { return Val_emptylist; }
