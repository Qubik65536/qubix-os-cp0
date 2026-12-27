/* Stand-ins for the kit, so that the tests run without it. Text is 8 pixels a character, and
 * every date is Jan 1, 1970. A text field types characters and Space, and Backspace removes
 * the last; it has no Pinyin. */
#include <stdarg.h>
#include <stdio.h>
#include <string.h>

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
value qubix_ml_theme() { value theme = caml_alloc_tuple(12); for (int i = 0; i < 12; i++) Store_field(theme, i, Val_int(0)); return theme; }
value qubix_ml_theme_builtin() { CAMLparam0(); CAMLlocal1(theme); theme = qubix_ml_theme(); CAMLreturn(caml_alloc_some(theme)); }
value qubix_ml_theme_parse() { CAMLparam0(); CAMLlocal2(theme, outcome); theme = qubix_ml_theme(); outcome = caml_alloc_small(1, 0); Field(outcome, 0) = theme; CAMLreturn(outcome); }
value qubix_ml_theme_count() { return Val_int(2); }
value qubix_ml_theme_name() { return caml_copy_string("default"); }
value qubix_ml_advance() { return Val_int(8); }
value qubix_ml_cap_height() { return Val_int(10); }
value qubix_ml_line_height() { return Val_int(14); }
value qubix_ml_rect_contains(value rect, value x, value y) {
    long left = Long_val(Field(rect, 0)), top = Long_val(Field(rect, 1)), across = Long_val(x), down = Long_val(y);
    return Val_bool(across >= left && across < left + Long_val(Field(rect, 2)) && down >= top && down < top + Long_val(Field(rect, 3)));
}
/* The kit's measures, in the order of Qubix.measures. */
value qubix_ml_measures() {
    static const long measures[] = {320, 170, 19, 134, 26, 18, 16, 23, 3, 22, 130};
    value record = caml_alloc_tuple(11);
    for (int i = 0; i < 11; i++) Store_field(record, i, Val_long(measures[i]));
    return record;
}
value qubix_ml_scale() { return Val_int(1); }
value qubix_ml_frame_size() { return Val_long(320 * 170 * 2); }
value qubix_ml_clear() { return Val_unit; }
value qubix_ml_blend_pixel() { return Val_unit; }
value qubix_ml_image() { return Val_unit; }
value qubix_ml_icon_count() { return Val_int(26); }
value qubix_ml_icon_name() { return caml_copy_string("icon"); }
value qubix_ml_date_from_days() { value date = caml_alloc_tuple(3); Store_field(date, 0, Val_int(1970)); Store_field(date, 1, Val_int(1)); Store_field(date, 2, Val_int(1)); return date; }
value qubix_ml_date_weekday() { return caml_copy_string("Thursday"); }
value qubix_ml_date_print() { return caml_copy_string("Jan 1, 1970"); }
value qubix_ml_local_time() {
    value moment = caml_alloc_tuple(6);
    Store_field(moment, 0, Val_int(1970));
    Store_field(moment, 1, Val_int(1));
    Store_field(moment, 2, Val_int(1));
    for (int field = 3; field < 6; field++) Store_field(moment, field, Val_int(0));
    return moment;
}
/* The home folder is /home/pi, and no SPI device opens. */
static value sample_path(const char *folder, value name) {
    CAMLparam1(name);
    CAMLlocal1(path);
    char buffer[256];
    snprintf(buffer, sizeof buffer, "%s%s", folder, String_val(name));
    path = caml_copy_string(buffer);
    CAMLreturn(caml_alloc_some(path));
}
value qubix_ml_config_path(value name) { return sample_path("/home/pi/.config/qubix/", name); }
value qubix_ml_state_path(value name) { return sample_path("/home/pi/.local/state/qubix/", name); }
value qubix_ml_spi_open() { return Val_none; }
value qubix_ml_spi_transfer() { return Val_false; }
value qubix_ml_spi_close() { return Val_unit; }
value qubix_ml_status() { value status = caml_alloc_tuple(10); for (int i = 0; i < 10; i++) Store_field(status, i, Val_int(0)); return status; }
/* The text of each open field, as the kit keeps up to 16. */
static char field_texts[16][257];
static size_t field_lengths[16], field_limits[16];
static int field_open[16];

value qubix_ml_field_open(value limit, value wrap) {
    (void)wrap;
    for (int field = 0; field < 16; field++) {
        if (field_open[field]) continue;
        field_open[field] = 1;
        field_lengths[field] = 0;
        field_limits[field] = Long_val(limit) < 256 ? (size_t)Long_val(limit) : 256;
        return Val_int(field);
    }
    return Val_int(-1);
}
value qubix_ml_field_close(value field) {
    if (Int_val(field) >= 0) field_open[Int_val(field)] = 0;
    return Val_unit;
}
/* Ignored 0, used 1, changed 2, as Qubix.field_outcome. */
value qubix_ml_field_key(value field, value key) {
    int at = Int_val(field), named = Int_val(Field(key, 0));
    if (at < 0 || !Bool_val(Field(key, 2)) || Bool_val(Field(key, 3)) || Bool_val(Field(key, 4))) return Val_int(0);
    if (named == 5) {
        if (field_lengths[at] == 0) return Val_int(1);
        field_lengths[at]--;
        return Val_int(2);
    }
    if (named != 0 && named != 4) return Val_int(0);
    if (field_lengths[at] == field_limits[at]) return Val_int(1);
    field_texts[at][field_lengths[at]++] = named == 4 ? ' ' : (char)Int_val(Field(key, 1));
    return Val_int(2);
}
value qubix_ml_field_text(value field) {
    int at = Int_val(field);
    return caml_alloc_initialized_string(at < 0 ? 0 : field_lengths[at], at < 0 ? "" : field_texts[at]);
}
value qubix_ml_field_set_text(value field, value text) {
    int at = Int_val(field);
    if (at < 0) return Val_unit;
    size_t length = caml_string_length(text);
    if (length > field_limits[at]) length = field_limits[at];
    memcpy(field_texts[at], String_val(text), length);
    field_lengths[at] = length;
    return Val_unit;
}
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

/* Calls what Qubix.App.mount registered for a key, as the kit's stubs do, and says whether it ends the app. */
value stand_in_press(value key) { return caml_callback(*caml_named_value("qubix_handle_key"), key); }
value stand_in_tick_interval(value unit) { return caml_callback(*caml_named_value("qubix_tick_interval"), unit); }
value stand_in_tick(value elapsed_ms) { return caml_callback(*caml_named_value("qubix_tick"), elapsed_ms); }
value stand_in_focused(value on) { return caml_callback(*caml_named_value("qubix_focused"), on); }
value stand_in_render(value unit) { return caml_callback(*caml_named_value("qubix_render"), unit); }

value stand_in_notes(value unit) {
    (void)unit;
    value text = caml_alloc_initialized_string(noted, notes);
    noted = 0;
    return text;
}

/* The clipboard is one text of the test, not the user's, of at most QUBIX_MAX_CLIPBOARD bytes. */
static char clipboard[262144];
static size_t copied;
value qubix_ml_clipboard_write(value text) {
    size_t length = caml_string_length(text);
    if (length > sizeof clipboard) return Val_false;
    memcpy(clipboard, String_val(text), length);
    copied = length;
    return Val_true;
}
value qubix_ml_clipboard_read(value unit) {
    (void)unit;
    return caml_alloc_initialized_string(copied, clipboard);
}

/* The app was opened for the example of Camera. A report is noted. */
value qubix_ml_example_name(value unit) {
    CAMLparam1(unit);
    CAMLlocal1(name);
    name = caml_copy_string("camera-zoom");
    CAMLreturn(caml_alloc_some(name));
}
value qubix_ml_example_done() {
    note("example done");
    return Val_unit;
}
value qubix_ml_help_open() { note("help open"); return Val_unit; }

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

/* The selection stays on the list, and a shorter list shows as many rows as it can. */
value qubix_ml_list_clamp(value state, value count) {
    long hidden = Long_val(count) - Long_val(Field(state, 1));
    if (Long_val(Field(state, 0)) >= Long_val(count)) Store_field(state, 0, Val_long(Long_val(count) > 0 ? Long_val(count) - 1 : 0));
    if (Long_val(Field(state, 2)) > hidden) Store_field(state, 2, Val_long(hidden > 0 ? hidden : 0));
    return Val_unit;
}

/* Enter confirms the selected row and Esc cancels; other keys move as above, the letters only
 * while no field types. */
value qubix_ml_list_key(value state, value key, value count) {
    qubix_ml_list_clamp(state, count);
    long selected = Long_val(Field(state, 0));
    int named = Int_val(Field(key, 0)), typing = Bool_val(Field(state, 5));
    if (!Bool_val(Field(key, 2))) return Val_int(0);
    if (named == 1) return Long_val(count) > 0 ? Val_int(2) : Val_int(0);
    if (named == 2) return Val_int(3);
    if ((named == 9 || (!typing && forward(key))) && selected + 1 < Long_val(count)) selected++;
    else if ((named == 8 || (!typing && back(key))) && selected > 0) selected--;
    else return Val_int(0);
    Store_field(state, 0, Val_long(selected));
    return Val_int(1);
}

value qubix_ml_list_move_by(value state, value steps, value count) {
    qubix_ml_list_clamp(state, count);
    long selected = Long_val(Field(state, 0)), last = Long_val(count) - 1;
    long target = selected + Long_val(steps);
    if (Long_val(count) == 0) return Val_int(0);
    target = target < 0 ? 0 : target > last ? last : target;
    if (target == selected) return Val_int(0);
    Store_field(state, 0, Val_long(target));
    return Val_int(1);
}

value qubix_ml_list_first(value state, value count) {
    long first = Long_val(Field(state, 0)) + 1 - Long_val(Field(state, 1));
    (void)count;
    return Val_long(first > 0 && Long_val(Field(state, 1)) > 0 ? first : 0);
}

static value tabs_move(value state, int by, long count) {
    long selected = Long_val(Field(state, 0)), to;
    if (count == 0) return Val_int(0);
    if (selected >= count) selected = count - 1;
    Store_field(state, 0, Val_long(selected));
    if (Bool_val(Field(state, 3))) return Val_int(2);
    to = selected + by;
    if ((to < 0 || to >= count) && !Bool_val(Field(state, 1))) return Val_int(0);
    Store_field(state, 0, Val_long((to + count) % count));
    return Val_int(1);
}

/* Pages also turn with m and l or their names on the Fn layer, and stop at the ends while a key is
 * held. Where a field types, only the names turn. */
value qubix_ml_tabs_key(value state, value key, value count) {
    int named = Int_val(Field(key, 0)), character = Int_val(Field(key, 1)), by = 0;
    int pages = Bool_val(Field(state, 4)), typing = Bool_val(Field(state, 5));
    long to = Long_val(Field(state, 0)) < Long_val(count) ? Long_val(Field(state, 0)) : Long_val(count) - 1;
    if (!Bool_val(Field(key, 2)) || Long_val(count) == 0) return Val_int(0);
    if (!typing && (forward(key) || (pages && character == 'm'))) by = 1;
    if (!typing && (back(key) || (pages && character == 'l'))) by = -1;
    if (pages && named == 15) by = 1;
    if (pages && named == 14) by = -1;
    to += by;
    if (by == 0 || (pages && Bool_val(Field(key, 7)) && (to < 0 || to >= Long_val(count)))) return Val_int(0);
    return tabs_move(state, by, Long_val(count));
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
value qubix_ml_ui_status(value status) { note("status wifi %d uptime %ld", Int_val(Field(status, 2)), Long_val(Field(status, 8))); return Val_unit; }

value qubix_ml_use_view() { note("use view"); return Val_unit; }

/* Calls the view that Qubix.Ui.use_view registered, as the kit does for a frame. */
value stand_in_render_view(value unit) {
    made = 0;
    paint_count = 0;
    note("begin");
    caml_callback(*caml_named_value("qubix_view"), unit);
    note("end");
    return Val_unit;
}
value qubix_ml_ui_hint(value key, value action) { note("hint %s %s", String_val(key), String_val(action)); return Val_unit; }
value qubix_ml_ui_help(value key, value action) { note("help %s %s", String_val(key), String_val(action)); return Val_unit; }
value qubix_ml_ui_own_help() { note("own help"); return Val_unit; }
value qubix_ml_ui_pages(value count, value current) { note("pages %ld %ld", Long_val(count), Long_val(current)); return Val_unit; }
value qubix_ml_ui_notification(value message) { note("notification %s", String_val(message)); return Val_unit; }
value qubix_ml_ui_dialog(value message) { note("dialog %s", String_val(message)); return Val_unit; }
/* A screen notes its title, then each hint the bar would show: a question's replace the
 * screen's, as in the kit. */
value qubix_ml_ui_screen(value screen) {
    if (Field(screen, 0) != Val_none) note("title %s", String_val(Some_val(Field(screen, 0))));
    int modal = Long_val(Field(screen, 9)) >= 0;
    for (value hints = Field(screen, modal ? 10 : 5); hints != Val_emptylist; hints = Field(hints, 1))
        note("hint %s %s", String_val(Field(Field(hints, 0), 0)), String_val(Field(Field(hints, 0), 1)));
    if (modal) note("modal %ld", Long_val(Field(screen, 9)));
    return Val_unit;
}
value qubix_ml_paint_room_full(value capacity) { note("paint room full %ld", Long_val(capacity)); return Val_unit; }
value qubix_ml_ui_dialog_box(value message) { note("dialog box %ld %s", made, String_val(message)); return Val_long(made++); }
value qubix_ml_ui_slider_value(value number) { note("slider value %ld %ld", made, Long_val(number)); return Val_long(made++); }
value qubix_ml_ui_stepper(value number) { note("stepper %ld %ld", made, Long_val(number)); return Val_long(made++); }
value qubix_ml_ui_choice() { return made_as("choice"); }
value qubix_ml_ui_input_with() { return made_as("input with"); }
value qubix_ml_ui_form_field(value label) { note("form field %ld %s", made, String_val(label)); return Val_long(made++); }
value qubix_ml_ui_column() { return made_as("column"); }
value qubix_ml_ui_row() { return made_as("row"); }
value qubix_ml_ui_box() { return made_as("box"); }
value qubix_ml_ui_spacer() { return made_as("spacer"); }
value qubix_ml_ui_text(value text) { note("text %ld %s", made, String_val(text)); return Val_long(made++); }
value qubix_ml_ui_icon() { return made_as("icon"); }

/* Any 24 lines of 24 characters give a bitmap with its top left pixel set. */
value qubix_ml_bitmap_parse(value text) {
    CAMLparam1(text);
    CAMLlocal1(rows);
    if (caml_string_length(text) != 24 * 25) CAMLreturn(Val_none);
    rows = caml_alloc_tuple(24);
    for (int row = 0; row < 24; row++) Store_field(rows, row, Val_long(row == 0));
    CAMLreturn(caml_alloc_some(rows));
}

value qubix_ml_ui_bitmap(value rows) { note("bitmap %ld %ld", made, Long_val(Field(rows, 0))); return Val_long(made++); }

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
BUILDER1(selectable)
BUILDER1(selectable_tile)
/* The stand-in theme fills the selection: a selected part takes Text_on_main, 1. */
value qubix_ml_ui_selected_role(value selected, value role) { return Bool_val(selected) ? Val_long(1) : role; }
BUILDER1(gap)
BUILDER1(width)
BUILDER1(height)
BUILDER1(width_percent)
BUILDER1(alignment)
BUILDER1(justify)
BUILDER1(background)
BUILDER1(border)
BUILDER1(border_width)
BUILDER1(border_top)
BUILDER1(border_bottom)
BUILDER1(padding_x)
BUILDER1(padding_y)
BUILDER1(padding_top)
BUILDER1(padding_right)
BUILDER1(padding_bottom)
BUILDER1(padding_left)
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

/* Options arrive as -1 for none, or the number of their constructor. */
static long option_number(value option) { return Is_block(option) ? Long_val(Field(option, 0)) : -1; }

/* A list is noted by its selection, its size and its options: scroll bar, compact, dense and
 * disabled. */
static void note_list(value state, value rows, value options) {
    note("list %ld of %ld %d %d %d %d", Long_val(Field(state, 0)), (long)Wosize_val(rows), Bool_val(Field(options, 0)), Bool_val(Field(options, 1)),
         Bool_val(Field(options, 2)), Bool_val(Field(options, 3)));
}
value qubix_ml_ui_list(value state, value names, value options) {
    note_list(state, names, options);
    return Val_long(made++);
}
/* A window of a longer list is noted by its selection, the rows it shows and the total. */
value qubix_ml_ui_list_window(value state, value shown, value total, value options) {
    note("list window %ld %ld of %ld %d", Long_val(Field(state, 0)), (long)Wosize_val(shown), Long_val(total), Bool_val(Field(options, 0)));
    return Val_long(made++);
}
/* Items also note the colour of the first and the first row of its bitmap. */
value qubix_ml_ui_list_items(value state, value items, value options) {
    note_list(state, items, options);
    if (Wosize_val(items) > 0) {
        value first = Field(items, 0);
        note("first item %s %ld %ld", String_val(Field(first, 0)), option_number(Field(first, 3)),
             Is_block(Field(first, 4)) ? Long_val(Field(Field(Field(first, 4), 0), 0)) : -1);
    }
    return Val_long(made++);
}

/* A bitmap is noted by its first row. */
value qubix_ml_ui_list_row(value item, value selected, value value_color, value bitmap) {
    note("list row %s %d %ld %ld", String_val(Field(item, 0)), Bool_val(selected), option_number(value_color),
         Is_block(bitmap) ? Long_val(Field(Field(bitmap, 0), 0)) : -1);
    return Val_long(made++);
}

/* Counts, when there are any, are noted by the last. */
value qubix_ml_ui_tabs(value state, value labels, value counts, value style) {
    if (Wosize_val(counts) == 0) note("tabs %ld of %ld style %d", Long_val(Field(state, 0)), (long)Wosize_val(labels), Int_val(style));
    else
        note("tabs %ld of %ld style %d counts to %ld", Long_val(Field(state, 0)), (long)Wosize_val(labels), Int_val(style),
             Long_val(Field(counts, Wosize_val(counts) - 1)));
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

value qubix_ml_ui_pair(value label, value text, value label_width, value selected) {
    note("pair %s %s %ld %d", String_val(label), String_val(text), Long_val(label_width), Bool_val(selected));
    return Val_long(made++);
}

value qubix_ml_ui_description_list(value labels, value values, value selected) {
    note("description list %ld %ld %ld", (long)Wosize_val(labels), (long)Wosize_val(values), Long_val(selected));
    return Val_long(made++);
}

value qubix_ml_ui_accordion(value title, value expanded, value body, value selected, value disabled) {
    note("accordion %s %d %ld %d %d", String_val(title), Bool_val(expanded), Long_val(body), Bool_val(selected), Bool_val(disabled));
    return Val_long(made++);
}

value qubix_ml_ui_alert(value title, value message, value failed) {
    note("alert %s %s %d", String_val(title), String_val(message), Bool_val(failed));
    return Val_long(made++);
}

value qubix_ml_ui_menu(value state, value labels) {
    note("menu %ld of %ld", Long_val(Field(state, 0)), (long)Wosize_val(labels));
    return Val_long(made++);
}

value qubix_ml_ui_rating(value stars, value most, value disabled) {
    note("rating %ld %ld %d", Long_val(stars), Long_val(most), Bool_val(disabled));
    return Val_long(made++);
}

value qubix_ml_ui_select(value labels, value saved, value menu, value disabled) {
    note("select %ld of %ld open %ld %d", Long_val(saved), (long)Wosize_val(labels), Is_block(menu) ? Long_val(Field(Field(menu, 0), 0)) : -1,
         Bool_val(disabled));
    return Val_long(made++);
}

value qubix_ml_ui_skeleton(value characters) {
    note("skeleton %ld", Long_val(characters));
    return Val_long(made++);
}

value qubix_ml_ui_steps(value names, value current, value failed, value disabled) {
    note("steps %ld of %ld failed %ld %d", Long_val(current), (long)Wosize_val(names), Long_val(failed), Bool_val(disabled));
    return Val_long(made++);
}

/* A table is noted by its size, the last column's alignment and colour, and the first cell. */
value qubix_ml_ui_table(value columns, value rows, value selected, value compact, value disabled) {
    value last = Field(columns, Wosize_val(columns) - 1);
    const char *first = Wosize_val(rows) > 0 ? String_val(Field(Field(rows, 0), 0)) : "";
    note("table %ld by %ld %ld %ld %s %ld %d %d", (long)Wosize_val(columns), (long)Wosize_val(rows), Long_val(Field(last, 1)),
         option_number(Field(last, 2)), first, Long_val(selected), Bool_val(compact), Bool_val(disabled));
    return Val_long(made++);
}

/* A threshold, unless it is the missing sample's number, is noted after the chart, then a gap or a
 * colour that isn't the default, then each guide line. */
value qubix_ml_ui_chart(value values, value range, value marks, value look, value guides) {
    note("chart %ld from %ld to %ld %ld %ld %d", (long)Wosize_val(values), Long_val(Field(range, 0)), Long_val(Field(range, 1)), Long_val(Field(marks, 0)),
         Long_val(Field(look, 0)), Bool_val(Field(look, 3)));
    if (Long_val(Field(marks, 1)) != -2147483648L) note("threshold %ld", Long_val(Field(marks, 1)));
    if (Long_val(Field(look, 1)) != 8 || Long_val(Field(look, 2)) != 0) note("chart gap %ld unlit %ld", Long_val(Field(look, 1)), Long_val(Field(look, 2)));
    for (size_t index = 0; index < Wosize_val(guides); index++)
        note("guide %ld %s", Long_val(Field(Field(guides, index), 0)), String_val(Field(Field(guides, index), 1)));
    return Val_long(made++);
}

value qubix_ml_ui_sheet(value over, value content) {
    note("sheet %ld %ld", Long_val(over), Long_val(content));
    return Val_unit;
}

value qubix_ml_ui_popover(value beside, value content) {
    note("popover %ld %ld", Long_val(beside), Long_val(content));
    return Val_unit;
}

value qubix_ml_ui_split_view(value first, value second, value share, value stacked, value disabled) {
    note("split view %ld %ld %ld %d %d", Long_val(first), Long_val(second), Long_val(share), Bool_val(stacked), Bool_val(disabled));
    return Val_long(made++);
}
