/* Stand-ins for the kit's C interface, for test_adapter.ml: they write down what qubix_stubs.c gives them. */
#include <stdarg.h>
#include <stdio.h>
#include <string.h>

#include <qubix.h>

#include <caml/alloc.h>
#include <caml/mlvalues.h>

static char notes[4096];
static size_t used;

static void note(const char *format, ...) {
    va_list arguments;
    va_start(arguments, format);
    int written = vsnprintf(notes + used, sizeof notes - used, format, arguments);
    va_end(arguments);
    if (written > 0 && used + (size_t)written < sizeof notes) used += (size_t)written;
}

/* What was noted since the last read. */
value adapter_notes(value unit) {
    (void)unit;
    value text = caml_alloc_initialized_string(used, notes);
    used = 0;
    return text;
}

int32_t qubix_spi_open(const char *path, size_t length, uint8_t mode, uint32_t speed_hz) {
    note("open %.*s %u %lu", (int)length, path, (unsigned)mode, (unsigned long)speed_hz);
    return 2;
}

qubix_date qubix_date_from_days(uint32_t days) {
    note("days %lu", (unsigned long)days);
    return (qubix_date){1970, 1, 1};
}

size_t qubix_date_print(qubix_date date, char buffer[12]) {
    note("date %u %u %u", (unsigned)date.year, (unsigned)date.month, (unsigned)date.day);
    memcpy(buffer, "Jan 1, 1970", 11);
    return 11;
}

const char *qubix_date_weekday(qubix_date date, size_t *length) {
    note("date %u %u %u", (unsigned)date.year, (unsigned)date.month, (unsigned)date.day);
    *length = 8;
    return "Thursday";
}

void qubix_list_clamp(qubix_list_state *state, size_t count) {
    note("clamp %lu %lu to %lu", (unsigned long)state->selected, (unsigned long)state->top, (unsigned long)count);
    state->selected = 4;
    state->top = 2;
}

qubix_element qubix_ui_scroll_bar(uint32_t first, uint32_t visible, uint32_t total) {
    note("scroll bar %lu %lu %lu", (unsigned long)first, (unsigned long)visible, (unsigned long)total);
    return 0;
}

qubix_element qubix_ui_chart_with(const int32_t *values, size_t count, qubix_chart_options options) {
    note("chart %ld to %ld at %ld:", (long)options.low, (long)options.high, (long)options.threshold);
    for (size_t index = 0; index < count; index++) note(" %ld", (long)values[index]);
    return 0;
}
