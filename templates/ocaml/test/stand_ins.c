/* Stand-ins for the kit, so that the tests run without it. Text is 8 pixels a character, and
 * every date is Jan 1, 1970. */
#include <stdarg.h>
#include <stdio.h>

#include <caml/alloc.h>
#include <caml/callback.h>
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

/* The Ui. Elements are numbered from 0 in each frame, and each call is noted as a line, which
 * the tests read with stand_in_notes. Lists, tabs and movement keys answer as simply as they
 * can: x and c move forward, f and z back. */

static char notes[8192];
static size_t noted;
static long made;
static long painted[8];
static int paint_count;

static void note(const char *format, ...) {
    va_list arguments;
    va_start(arguments, format);
    int length = vsnprintf(notes + noted, sizeof notes - noted, format, arguments);
    va_end(arguments);
    /* A full buffer keeps what it has; the tests read it before it fills. */
    if (length > 0 && noted + (size_t)length + 1 < sizeof notes) {
        noted += (size_t)length;
        notes[noted++] = '\n';
    } else notes[noted] = 0;
}

value stand_in_notes(value unit) {
    (void)unit;
    value text = caml_alloc_initialized_string(noted, notes);
    noted = 0;
    return text;
}

static value made_as(const char *what) {
    note("%s %ld", what, made);
    return Val_long(made++);
}

static int forward(value key) { return Int_val(Field(key, 1)) == 'x' || Int_val(Field(key, 1)) == 'c'; }
static int back(value key) { return Int_val(Field(key, 1)) == 'f' || Int_val(Field(key, 1)) == 'z'; }

value qubix_ml_nav(value key) {
    switch (Int_val(Field(key, 1))) {
    case 'f': return Val_int(1);
    case 'x': return Val_int(2);
    case 'z': return Val_int(3);
    case 'c': return Val_int(4);
    }
    return Val_int(Int_val(Field(key, 0)) == 1 ? 5 : Int_val(Field(key, 0)) == 2 ? 6 : 0);
}

/* Enter confirms the last row and Esc cancels; other keys move as above. */
value qubix_ml_list_key(value state, value key, value count) {
    long selected = Long_val(Field(state, 0));
    if (Int_val(Field(key, 0)) == 1) {
        Store_field(state, 0, Val_long(Long_val(count) - 1));
        return Val_int(2);
    }
    if (Int_val(Field(key, 0)) == 2) return Val_int(3);
    if (forward(key) && selected + 1 < Long_val(count)) selected++;
    else if (back(key) && selected > 0) selected--;
    else return Val_int(0);
    Store_field(state, 0, Val_long(selected));
    return Val_int(1);
}

value qubix_ml_list_first(value state, value count) {
    long first = Long_val(Field(state, 0)) + 1 - Long_val(Field(state, 1));
    (void)count;
    return Val_long(first > 0 && Long_val(Field(state, 1)) > 0 ? first : 0);
}

static value tabs_move(value state, int by, long count) {
    if (Bool_val(Field(state, 3))) return Val_int(2);
    Store_field(state, 0, Val_long((Long_val(Field(state, 0)) + by + count) % count));
    return Val_int(1);
}

value qubix_ml_tabs_key(value state, value key, value count) {
    if (!Bool_val(Field(key, 2)) || Long_val(count) == 0) return Val_int(0);
    if (forward(key)) return tabs_move(state, 1, Long_val(count));
    if (back(key)) return tabs_move(state, -1, Long_val(count));
    return Val_int(0);
}

value qubix_ml_tabs_next(value state, value count) { return tabs_move(state, 1, Long_val(count)); }

value qubix_ml_ui_begin() { made = 0; paint_count = 0; note("begin"); return Val_unit; }

/* Calls each drawing back, as the kit does while it paints, with the rectangle 1, 2, 3, 4. */
value qubix_ml_ui_end() {
    CAMLparam0();
    CAMLlocal2(area, theme);
    for (int index = 0; index < paint_count; index++) {
        area = caml_alloc_tuple(4);
        for (int field = 0; field < 4; field++) Store_field(area, field, Val_int(field + 1));
        theme = qubix_ml_theme();
        caml_callback3(*caml_named_value("qubix_paint"), Val_long(painted[index]), area, theme);
    }
    note("end");
    CAMLreturn(Val_unit);
}

value qubix_ml_ui_root() { return made_as("root"); }
value qubix_ml_ui_add(value element) { note("add %ld", Long_val(element)); return Val_unit; }
value qubix_ml_ui_title(value title) { note("title %s", String_val(title)); return Val_unit; }
value qubix_ml_ui_status(value status) { note("status wifi %d", Int_val(Field(status, 2))); return Val_unit; }
value qubix_ml_ui_hint(value key, value action) { note("hint %s %s", String_val(key), String_val(action)); return Val_unit; }
value qubix_ml_ui_pages(value count, value current) { note("pages %ld %ld", Long_val(count), Long_val(current)); return Val_unit; }
value qubix_ml_ui_notification(value message) { note("notification %s", String_val(message)); return Val_unit; }
value qubix_ml_ui_dialog(value message) { note("dialog %s", String_val(message)); return Val_unit; }
value qubix_ml_ui_column() { return made_as("column"); }
value qubix_ml_ui_row() { return made_as("row"); }
value qubix_ml_ui_box() { return made_as("box"); }
value qubix_ml_ui_spacer() { return made_as("spacer"); }
value qubix_ml_ui_text(value text) { note("text %ld %s", made, String_val(text)); return Val_long(made++); }
value qubix_ml_ui_icon() { return made_as("icon"); }

value qubix_ml_ui_paint(value number) {
    if (paint_count < 8) painted[paint_count++] = Long_val(number);
    return made_as("paint");
}

value qubix_ml_ui_child(value child, value parent) { note("child %ld %ld", Long_val(parent), Long_val(child)); return parent; }

/* Builders note their name, element and numbers, and give the element back. */
#define BUILDER(name) \
    value qubix_ml_ui_##name(value element) { note(#name " %ld", Long_val(element)); return element; }
#define BUILDER1(name) \
    value qubix_ml_ui_##name(value amount, value element) { note(#name " %ld %ld", Long_val(element), Long_val(amount)); return element; }
BUILDER(fill_width)
BUILDER(fill_height)
BUILDER(grow)
BUILDER(center)
BUILDER(clip)
BUILDER(wrap)
BUILDER(ellipsis)
BUILDER1(gap)
BUILDER1(width)
BUILDER1(height)
BUILDER1(width_percent)
BUILDER1(alignment)
BUILDER1(justify)
BUILDER1(background)
BUILDER1(border)
BUILDER1(border_width)
BUILDER1(corners)
BUILDER1(color)
BUILDER1(font)
BUILDER1(disabled)

value qubix_ml_ui_padding(value top, value right, value bottom, value left, value element) {
    note("padding %ld %ld %ld %ld %ld", Long_val(element), Long_val(top), Long_val(right), Long_val(bottom), Long_val(left));
    return element;
}

value qubix_ml_ui_at(value corner, value x, value y, value element) {
    note("at %ld %ld %ld %ld", Long_val(element), Long_val(corner), Long_val(x), Long_val(y));
    return element;
}

value qubix_ml_ui_list(value state, value names) { note("list %ld of %ld", Long_val(Field(state, 0)), (long)Wosize_val(names)); return Val_long(made++); }
value qubix_ml_ui_list_items(value state, value items) { note("list %ld of %ld", Long_val(Field(state, 0)), (long)Wosize_val(items)); return Val_long(made++); }
value qubix_ml_ui_list_row() { return made_as("list row"); }

value qubix_ml_ui_tabs(value state, value labels, value style) {
    note("tabs %ld of %ld style %d", Long_val(Field(state, 0)), (long)Wosize_val(labels), Int_val(style));
    return Val_long(made++);
}

value qubix_ml_ui_button(value label, value primary, value disabled) {
    note("button %s %d %d", String_val(label), Bool_val(primary), Bool_val(disabled));
    return Val_long(made++);
}

value qubix_ml_ui_checkbox(value label, value checked, value mixed, value disabled) {
    note("checkbox %s %d %d %d", String_val(label), Bool_val(checked), Bool_val(mixed), Bool_val(disabled));
    return Val_long(made++);
}

value qubix_ml_ui_radio() { return made_as("radio"); }

value qubix_ml_ui_toggle_switch(value on, value label, value disabled) {
    note("switch %d '%s' %d", Bool_val(on), String_val(label), Bool_val(disabled));
    return Val_long(made++);
}

value qubix_ml_ui_slider() { return made_as("slider"); }

value qubix_ml_ui_progress(value percent, value caption, value muted) {
    note("progress %ld '%s' %d", Long_val(percent), String_val(caption), Bool_val(muted));
    return Val_long(made++);
}

value qubix_ml_ui_badge(value count, value dot, value disabled) {
    note("badge %ld %d %d", Long_val(count), Bool_val(dot), Bool_val(disabled));
    return Val_long(made++);
}

value qubix_ml_ui_key_badge() { return made_as("key badge"); }
value qubix_ml_ui_empty_state(value message) { note("empty state %s", String_val(message)); return Val_long(made++); }
value qubix_ml_ui_spinner() { return made_as("spinner"); }
value qubix_ml_ui_input() { return made_as("input"); }
value qubix_ml_ui_scroll_bar() { return made_as("scroll bar"); }
value qubix_ml_ui_tile(value icon, value name) { note("tile %d %s", Int_val(icon), String_val(name)); return Val_long(made++); }

value qubix_ml_ui_description_list(value labels, value values, value selected) {
    note("description list %ld %ld %ld", (long)Wosize_val(labels), (long)Wosize_val(values), Long_val(selected));
    return Val_long(made++);
}
