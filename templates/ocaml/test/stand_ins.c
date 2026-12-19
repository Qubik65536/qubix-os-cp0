/* Stand-ins for the kit, so that the tests run without it. Text is 8 pixels a character. */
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
value qubix_ml_theme() { value theme = caml_alloc_tuple(11); for (int i = 0; i < 11; i++) Store_field(theme, i, Val_int(0)); return theme; }
value qubix_ml_status() { value status = caml_alloc_tuple(10); for (int i = 0; i < 10; i++) Store_field(status, i, Val_int(0)); return status; }
