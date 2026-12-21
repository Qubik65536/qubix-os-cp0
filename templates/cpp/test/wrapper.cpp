// Unit tests of the C++ wrapper of the Ui in the kit's qubix.hpp and of the control frame, with the
// stand-ins in place of the kit. test/catalogue.cpp runs them.
#include "../src/control.hpp"
#include "../src/demo.hpp"
#include "stand_ins.hpp"

#include <array>
#include <cstdio>
#include <optional>
#include <string>
#include <string_view>

namespace {

int failures = 0;

void check(bool ok, const char *test, const std::string &detail = "") {
    if (ok) return;
    failures++;
    std::fprintf(stderr, "failed: %s%s%s\n", test, detail.empty() ? "" : ": ", detail.c_str());
}

qubix::Key named(uint32_t key) { return {key, 0, true, false, false, false, false, false, false}; }
qubix::Key character(char key) {
    return {QUBIX_KEY_CHARACTER, static_cast<uint8_t>(key), true, false, false, false, false, false, false};
}

/// Whether a call was noted, with this element and value.
bool called(std::string_view function, qubix_element element, int32_t value = 0) {
    for (const stand_ins::Call &call : stand_ins::calls())
        if (call.function == function && call.element == element && call.value == value) return true;
    return false;
}

struct Frame {
    qubix::Theme theme = qubix::builtin_theme(0);
    qubix::Context context{&theme, {}, 1, 0};
    // The stand-ins never look at the canvas.
    qubix::Canvas canvas{nullptr};
};

void styles_chain_on_one_element() {
    const char *test = "styles chain on one element and reach the kit";
    Frame frame;
    qubix::Ui ui(frame.canvas, frame.context);
    using qubix::Space;
    auto row = ui.row().gap(Space::small).padding(qubix::px(5)).color(qubix::Role::highlight).at(qubix::Corner::top_right, Space::tiny, qubix::px(-3));
    check(row.handle() == 0, test, "the chain lost its element");
    check(called("gap", 0, 4), test, "gap");
    check(called("padding", 0, 505), test, "padding");
    check(called("color", 0, QUBIX_ROLE_HIGHLIGHT), test, "color");
    check(called("at", 0, QUBIX_CORNER_TOP_RIGHT * 10000 + 2 * 100 - 3), test, "at");
    auto column = ui.column().padding(Space::none, Space::large);
    check(called("padding", column.handle(), 12), test, "padding across");
    auto tile = ui.box().selectable_tile(true);
    auto row_of_mine = ui.row().selectable(false);
    check(called("selectable_tile", tile.handle(), 1) && called("selectable", row_of_mine.handle(), 0), test, "selectable");
    check(ui.selected_role(true, qubix::Role::icon) == qubix::Role::text_on_main && ui.selected_role(false, qubix::Role::icon) == qubix::Role::icon, test,
          "selected role");
    check(qubix::title_room == 22, test, "title room");
}

void children_come_in_order_and_none_is_skipped_by_the_kit() {
    const char *test = "children come in order, and a missing one is none";
    Frame frame;
    qubix::Ui ui(frame.canvas, frame.context);
    stand_ins::forget();
    qubix::Element missing;
    check(!missing && missing.handle() == -1, test, "a default element is not none");
    auto column = ui.column().children(ui.text("a"), missing, ui.text("b"));
    std::string order;
    for (const stand_ins::Call &call : stand_ins::calls())
        if (call.function == "child") order += std::to_string(call.value) + " ";
    // The texts are made before the column or after it, as C++ chooses: only their order counts.
    check(order.size() == 7 && order.find("-1") == 2, test, order);
    ui.add(column, ui.spacer());
    check(called("add", column.handle()), test, "add");
}

void the_frame_ends_with_the_status_it_shows() {
    const char *test = "the frame sends the status a view changed, then ends";
    Frame frame;
    frame.context.status.wifi = 3;
    {
        qubix::Ui ui(frame.canvas, frame.context);
        ui.title("find");
        ui.status.wifi = 1;
        stand_ins::forget();
    }
    auto calls = stand_ins::calls();
    check(calls.size() == 2 && calls[0].function == "status" && calls[1].function == "end", test, "the frame didn't end");
    check(stand_ins::status().wifi == 1, test, "the status was not sent");
}

void print_keeps_text_for_the_frame() {
    const char *test = "print keeps text for the frame, and cuts what doesn't fit";
    Frame frame;
    qubix::Ui ui(frame.canvas, frame.context);
    std::string_view first = ui.print("{} of 4 bars", 3);
    std::string_view second = ui.print("{}%{}", 60, "  paused");
    check(first == "3 of 4 bars" && second == "60%  paused", test, std::string(first) + "|" + std::string(second));
    ui.textf("{}  {} of {}", "Home", 1, 3);
    check(stand_ins::text() == "Home  1 of 3", test, std::string(stand_ins::text()));
    std::string_view long_text = ui.print("{:1100}", "x");
    check(!long_text.empty() && long_text.size() < 1100 && ui.print("more").empty(), test, "the buffer overflowed");
}

struct Chart {
    int bars;
};

template <class Data> void draw_nothing(qubix::Canvas &, qubix::Rect, const qubix::Theme &, const Data &) {}

/// What the last drawing got: its rect, with the data's bars as its height.
qubix::Rect drawn{};

void draw_chart(qubix::Canvas &, qubix::Rect rect, const qubix::Theme &, const Chart &chart) { drawn = {rect.x, rect.y, rect.w, chart.bars}; }

void a_drawing_gets_its_rect_and_a_copy_of_its_data() {
    const char *test = "a drawing of the app's own gets its rect and a copy of its data";
    Frame frame;
    qubix::Ui ui(frame.canvas, frame.context);
    // A temporary: the frame keeps a copy until it is painted.
    auto drawing = ui.paint<draw_chart>(Chart{7}).grow();
    check(called("paint", drawing.handle()) && called("grow", drawing.handle()), test, "no element");
    check(drawn.x == 1 && drawn.w == 3 && drawn.h == 7, test, "the drawing got another rect or data");
    // The room for copies runs out, and then a drawing is none instead of a broken one.
    struct Large {
        std::array<char, 200> bytes;
    };
    auto first = ui.paint<draw_nothing<Large>>(Large{});
    auto second = ui.paint<draw_nothing<Large>>(Large{});
    check(first && !second, test, "a copy past the room");
}

void lists_say_what_a_key_did() {
    const char *test = "a list says what a key did and keeps the selection";
    qubix::ListState list{.rows = 4};
    auto moved = list.handle_key(named(QUBIX_KEY_DOWN), 3);
    check(moved && moved->kind == qubix::ListEvent::select && moved->index == 1 && list.selected == 1, test, "down");
    auto opened = list.handle_key(named(QUBIX_KEY_ENTER), 3);
    check(opened && opened->kind == qubix::ListEvent::confirm && opened->index == 1, test, "enter");
    list.handle_key(named(QUBIX_KEY_DOWN), 3);
    check(!list.handle_key(named(QUBIX_KEY_DOWN), 3) && list.selected == 2, test, "down at the end");
    auto left = list.handle_key(named(QUBIX_KEY_ESC), 3);
    check(left && left->kind == qubix::ListEvent::cancel, test, "esc");
    check(list.raw().rows == 4 && list.raw().scroll == QUBIX_SCROLL_LAST_ROW, test, "the state changed on its way to the kit");
    list.selected = 7;
    list.clamp(3);
    check(list.selected == 2, test, "clamp");
    check(qubix::contains({10, 20, 30, 40}, 10, 20) && !qubix::contains({10, 20, 30, 40}, 40, 20), test, "contains");
}

void tabs_say_what_a_key_did() {
    const char *test = "tabs say what a key did, and refuse while disabled";
    qubix::TabsState tabs;
    check(tabs.wrap && !tabs.vertical, test, "the defaults are not the kit's");
    auto moved = tabs.handle_key(character('c'), 3);
    check(moved && moved->kind == qubix::TabsEvent::select && moved->index == 1, test, "c");
    tabs.next(3);
    check(tabs.next(3) && tabs.selected == 0, test, "next wraps");
    tabs.disabled = true;
    auto refused = tabs.handle_key(character('c'), 3);
    check(refused && refused->kind == qubix::TabsEvent::disabled && tabs.selected == 0, test, "disabled");
    check(!tabs.handle_key(character('a'), 3), test, "another key");
}

void nav_names_the_movement_keys() {
    const char *test = "nav names the movement keys";
    check(qubix::nav(character('f')) == qubix::Nav::up, test, "f");
    check(qubix::nav(named(QUBIX_KEY_ESC)) == qubix::Nav::back, test, "esc");
    check(!qubix::nav(character('a')), test, "a");
}

void components_get_their_items() {
    const char *test = "components get their items";
    Frame frame;
    qubix::Ui ui(frame.canvas, frame.context);
    stand_ins::forget();
    constexpr std::string_view names[] = {"files", "gps", "ssh"};
    constexpr qubix::ListItem items[] = {{"files", "", QUBIX_ICON_FILES}, {"gps", "on"}};
    qubix::ListState list;
    qubix::TabsState tabs;
    auto plain = ui.list(list, names);
    auto rich = ui.list(list, items, {.scroll_bar = true});
    check(called("list", plain.handle(), 3003) && called("list", rich.handle(), -2002), test, "list");
    auto labels = ui.tabs(tabs, names, {.style = qubix::TabStyle::segmented});
    check(called("tabs", labels.handle(), 3), test, "tabs");
    auto described = ui.description_list(names, names, {.selected = 1});
    auto plain_described = ui.description_list(names, std::span(names).first(2));
    check(called("description_list", described.handle(), 301) && called("description_list", plain_described.handle(), 199), test,
          "description list");
    ui.dialog("Discard your edits?", names, tabs);
    check(called("dialog", -1, 3), test, "dialog");
}

void sides_and_one_edge_reach_the_kit() {
    const char *test = "padding on some sides and a border on one edge reach the kit";
    Frame frame;
    qubix::Ui ui(frame.canvas, frame.context);
    using qubix::Space;
    auto header = ui.text("Header").padding_x(Space::medium).padding_y(Space::tiny).border_bottom(qubix::Role::highlight);
    auto body = ui.column().padding_top(Space::small).padding_right(Space::large).padding_bottom(qubix::px(1)).padding_left(Space::none).border_top(qubix::Role::main);
    check(called("padding_x", header.handle(), 8) && called("padding_y", header.handle(), 2), test, "x and y");
    check(called("border_bottom", header.handle(), QUBIX_ROLE_HIGHLIGHT) && called("border_top", body.handle(), QUBIX_ROLE_MAIN), test, "borders");
    check(called("padding_top", body.handle(), 4) && called("padding_right", body.handle(), 12) && called("padding_bottom", body.handle(), 1) &&
              called("padding_left", body.handle(), 0),
          test, "each side");
}

void a_long_list_sends_only_the_rows_in_view() {
    const char *test = "a long list sends only the rows in view, and a pair and a bitmap reach the kit";
    Frame frame;
    qubix::Ui ui(frame.canvas, frame.context);
    std::array<std::string_view, 900> names;
    names.fill("row");
    qubix::ListState list{.rows = 4};
    auto rows = ui.list(list, names, {.compact = true});
    check(called("compact_list", rows.handle(), 4900), test, "list");
    auto pair = ui.pair("Wi-Fi", "3 of 4", {.label_width = 80, .selected = true});
    check(called("pair", pair.handle(), 801), test, "pair");
    std::string icon(24 * 25, '.');
    auto bitmap = qubix::parse_bitmap(icon);
    check(bitmap && !qubix::parse_bitmap("#"), test, "parse");
    auto drawn = ui.bitmap(*bitmap);
    check(called("bitmap", drawn.handle(), static_cast<int32_t>(1u | 1u << 23)), test, "bitmap");
}

// The small screen of docs/how-it-works.md, as it is written there, so that it keeps compiling.
qubix::ListState rows;
constexpr std::string_view names[] = {"files", "gps", "ssh"};

void view(qubix::Ui &ui) {  // C++: qubix::use_view<view>();
    ui.title("find");
    ui.hint("ent", "open");
    ui.add(ui.list(rows, names, {.scroll_bar = true}),
           ui.text("3 apps").color(qubix::Role::highlight).padding_x(qubix::Space::small));
}

void the_small_screen_of_the_documents_builds() {
    const char *test = "the small screen of the documents builds its list and text";
    qubix::use_view<view>();
    Frame frame;
    check(stand_ins::render_view(frame.context), test, "no view was set");
    check(called("list", 0, 3003) && called("color", 1, QUBIX_ROLE_HIGHLIGHT) && called("padding_x", 1, 4), test, "the elements");
    check(called("add", 0) && called("add", 1) && stand_ins::text() == "3 apps", test, "the screen");
}

qubix::Status seen_status{};

void view_with_status(qubix::Ui &ui) {
    seen_status = ui.status;
    ui.title("view");
}

void a_whole_list_carries_coloured_values_and_bitmaps() {
    const char *test = "a whole list carries each row's coloured value and bitmap, and dense rows";
    Frame frame;
    qubix::Ui ui(frame.canvas, frame.context);
    auto bitmap = qubix::parse_bitmap(std::string(24 * 25, '.'));
    const qubix::ListItem coloured[] = {{.label = "Pocket Timer", .value = "Update", .value_color = qubix::Role::highlight}, {.label = "Files"}};
    const qubix::ListItem pictured[] = {{.label = "Files", .bitmap = &*bitmap}};
    qubix::ListState list;
    check(called("list", ui.list(list, coloured).handle(), -20020), test, "a coloured value");
    check(called("list", ui.list(list, pictured).handle(), 10010), test, "a bitmap");
    check(called("dense_list", ui.list(list, coloured, {.dense = true}).handle(), -20020), test, "dense rows");
}

void the_ui_knows_the_scale_and_size_of_its_frame() {
    const char *test = "the Ui knows the scale and the size of its frame";
    Frame frame;
    frame.context.scale = 2;
    frame.context.frame_size = 4 * 320 * 170 * 2;
    qubix::Ui ui(frame.canvas, frame.context);
    check(ui.scale() == 2 && ui.frame_size() == 435200, test, std::to_string(ui.scale()) + " " + std::to_string(ui.frame_size()));
}

void a_row_and_tabs_with_more_reach_the_kit() {
    const char *test = "a row with a bitmap and a coloured value, and tabs with counts, reach the kit";
    Frame frame;
    qubix::Ui ui(frame.canvas, frame.context);
    auto bitmap = qubix::parse_bitmap(std::string(24 * 25, '.'));
    auto plain = ui.list_row({.label = "Files", .value = "1.2"}, false);
    auto coloured = ui.list_row({.label = "Files", .value = "update", .value_color = qubix::Role::highlight}, true);
    auto pictured = ui.list_row({.label = "Files", .bitmap = &*bitmap}, false);
    check(called("list_row", plain.handle()), test, "a plain row");
    check(called("list_row_with", coloured.handle(), QUBIX_ROLE_HIGHLIGHT * 10), test, "the value's colour");
    check(called("list_row_with", pictured.handle(), -10 + 1), test, "the bitmap");
    constexpr std::string_view labels[] = {"Installed", "Updates", "All"};
    constexpr uint32_t counts[] = {0, 3};
    qubix::TabsState tabs;
    auto counted = ui.tabs(tabs, labels, {.counts = counts});
    auto uncounted = ui.tabs(tabs, labels);
    // A count for every label: those not given are 0.
    check(called("tabs_with", counted.handle(), 3003), test, "counts");
    check(called("tabs", uncounted.handle(), 3), test, "no counts");
}

void the_catalogues_components_reach_the_kit() {
    const char *test = "the components of the catalogue's controls reach the kit";
    Frame frame;
    qubix::Ui ui(frame.canvas, frame.context);
    constexpr std::string_view names[] = {"Account", "Network", "Done"};
    qubix::TabsState focus{.selected = 2};
    auto body = ui.text("Volume 70%");
    auto open = ui.accordion("Audio", true, body);
    check(called("accordion", open.handle(), body.handle() * 10 + 1), test, "accordion");
    check(called("alert", ui.alert("Could not save", "Free 2 MB", {.failed = true}).handle(), 1), test, "alert");
    check(called("menu", ui.menu(focus, names).handle(), 32), test, "menu");
    check(called("rating", ui.rating(3, 5).handle(), 35), test, "rating");
    check(called("select", ui.select(names, 1).handle(), 31), test, "closed select");
    check(called("select", ui.select(names, 1, {.open = &focus}).handle(), 1231), test, "open select");
    check(called("skeleton", ui.skeleton(12).handle(), 12), test, "skeleton");
    check(called("steps", ui.steps(names, 1, {.failed = 1}).handle(), 312), test, "steps");
    check(called("steps", ui.steps(names, 1).handle(), 310), test, "steps without a failure");
    constexpr int32_t values[] = {-62, -58, -71};
    auto plain_chart = ui.chart(values, {.low = -80, .high = -40, .cursor = 2, .style = qubix::ChartStyle::points});
    check(called("chart_with", plain_chart.handle(), 331) && called("chart_look", plain_chart.handle(), 8000 + QUBIX_ROLE_MAIN), test, "chart");
    constexpr qubix::ChartGuide guides[] = {{-50, "-50"}, {-70}, {-60, "-60"}};
    auto guided = ui.chart(values, {.low = -80, .high = -40, .gap = qubix::Space::tiny, .guides = guides, .unlit = qubix::Role::icon});
    check(called("chart_look", guided.handle(), 2000 + 300 + QUBIX_ROLE_ICON) && stand_ins::text() == "-50||-60", test, "guide lines");
    constexpr int32_t gapped[] = {-62, qubix::missing_sample, -71};
    check(called("chart_with", ui.chart(gapped, {.low = -80, .high = -40, .threshold = -60}).handle(), 300 - 60000), test, "chart with a threshold");
    auto split = ui.split_view(ui.text("Files"), ui.text("Preview"), {.share = 30, .stacked = true});
    check(called("split_view", split.handle(), 301), test, "split view");
    ui.sheet(split, body);
    ui.popover(open, body);
    check(called("sheet", split.handle(), body.handle()) && called("popover", open.handle(), body.handle()), test, "layers");
    qubix::ListState list;
    check(called("dense_list", ui.list(list, names, {.compact = true, .dense = true}).handle(), 3003), test, "dense list");
}

void a_table_sends_its_cells_row_by_row() {
    const char *test = "a table sends its columns, and its cells row by row";
    Frame frame;
    qubix::Ui ui(frame.canvas, frame.context);
    stand_ins::forget();
    constexpr qubix::TableColumn columns[] = {{.title = "Track"}, {.title = "Peak", .alignment = qubix::Justify::end, .color = qubix::Role::muted}};
    constexpr std::string_view cells[] = {"Bass", "-8", "Drum", "-4", "Lead"};
    auto table = ui.table(columns, cells, {.selected = 1});
    // The last cell has no row of its own, so it is left out.
    check(called("table", table.handle(), 20000 + 200 + 2), test, "the table");
    check(stand_ins::text() == "Bass|-8|Drum|-4", test, std::string(stand_ins::text()));
    check(called("table_column", -1, QUBIX_JUSTIFY_START * 100 - 1) && called("table_column", -1, QUBIX_JUSTIFY_END * 100 + QUBIX_ROLE_DISABLED), test, "columns");
}

void a_view_gets_the_context_and_ends_its_frame() {
    const char *test = "a view gets the frame's context and ends the frame itself";
    qubix::use_view<view_with_status>();
    Frame frame;
    frame.context.status.uptime = 75;
    frame.context.status.cap = 2;
    check(stand_ins::render_view(frame.context), test, "no view was set");
    check(seen_status.uptime == 75 && seen_status.cap == 2, test, "the status didn't reach the view");
    auto calls = stand_ins::calls();
    check(!calls.empty() && calls.back().function == "end" && stand_ins::status().uptime == 75, test, "the frame didn't end with its status");
}

enum class State { normal, mixed, disabled };
constexpr std::string_view states[] = {"Normal", "Mixed", "Disabled"};

void a_control_leaves_its_keys_to_the_demo_and_refuses_when_disabled() {
    const char *test = "a control leaves F/X to the demo, the guide picks its state, and Disabled refuses";
    control::Control<State> control{states};
    qubix::Key held_x = character('x'), held_enter = named(QUBIX_KEY_ENTER);
    held_x.repeat = held_enter.repeat = true;
    check(!control.handle_key(character('x')) && !control.handle_key(held_x) && control.index() == 0, test, "x is the demo's own");
    check(!control.handle_key(named(QUBIX_KEY_ENTER)), test, "enter is the control's own");
    check(control.handle_key(held_enter) == Reply::stay, test, "a held Enter acted again");
    control.result = "Labels included";
    control.select(1);
    check(control.state() == State::mixed && control.result.empty(), test, "select");
    check(!control.refused(), test, "Mixed refused");
    control.select(9);
    check(control.disabled() && control.refused() && control.result == control::disabled_result, test, "Disabled");
    check(control.handle_key(named(QUBIX_KEY_ESC)) == Reply::leave, test, "esc");
    check(control.handle_key({QUBIX_KEY_CHARACTER, 'x', false, false, false, false, false, false, false}) == Reply::stay && control.disabled(), test, "a release");
}

struct Still {
    Reply handle_key(const qubix::Key &) { return Reply::stay; }
    void view(qubix::Ui &) const {}
};
struct Turning : Still {
    uint32_t elapsed = 0;
    std::optional<uint32_t> tick_interval() const { return 40; }
    void tick(uint32_t elapsed_ms) { elapsed += elapsed_ms; }
};
struct Picked : Still {
    control::Control<State> control{states};
    bool mixed = false;
    void state_changed() { mixed = control.state() == State::mixed; }
};

void a_demo_of_a_struct_ticks_only_if_it_animates() {
    const char *test = "a demo written as a struct ticks only if it animates";
    constexpr Info info{.name = "Turning", .category = Category::views, .kind = Kind::component, .api = {}, .terms = {}, .use = "", .keys = "", .result = ""};
    constexpr Demo still = Demo::of<Still>({.info = info, .file = "still"});
    constexpr Demo turning = Demo::of<Turning>({.info = info, .file = "turning"});
    check(still.view && !still.tick && !still.tick_interval && !still.states && !still.pick, test, "still");
    check(turning.tick && turning.tick_interval && turning.tick_interval() == 40, test, "turning");
    turning.tick(25);
    turning.tick(25);
    check(Instance<Turning>::state().elapsed == 50, test, "the state was not kept");
    turning.reset();
    check(Instance<Turning>::state().elapsed == 0, test, "reset kept the state");
}

void a_control_demo_lets_its_guide_pick_the_state() {
    const char *test = "a control demo gives its guide the states, and a pick tells the demo";
    constexpr Info info{.name = "Picked", .category = Category::actions, .kind = Kind::component, .api = {}, .terms = {}, .use = "", .keys = "", .result = ""};
    constexpr Demo picked = Demo::of<Picked>({.info = info, .file = "picked"});
    check(picked.states && picked.states().size() == std::size(states) && picked.state() == 0, test, "the states");
    picked.pick(1);
    check(picked.state() == 1 && Instance<Picked>::state().mixed, test, "state_changed wasn't called");
    picked.reset();
    check(picked.state() == 0 && !Instance<Picked>::state().mixed, test, "reset");
}

void files_and_devices_reach_the_kit() {
    const char *test = "the paths of files and SPI devices reach the kit";
    check(qubix::config_path("tree.conf") == "/home/pi/.config/qubix/tree.conf", test, qubix::config_path("tree.conf"));
    check(qubix::state_path("scores") == "/home/pi/.local/state/qubix/scores", test, qubix::state_path("scores"));
    check(qubix::local_time(0).year == 1970, test, "local time");
    qubix::Spi radio("/dev/spidev0.1", 0, 2'000'000);
    std::array<uint8_t, 2> bytes{0xC0, 0};
    check(!radio.is_open() && !radio.transfer(bytes, bytes), test, "a device opened");
}

void the_clipboard_reaches_the_kit() {
    const char *test = "a text goes to the clipboard and back, and one that is too long doesn't";
    check(qubix::write_clipboard("你好") && qubix::read_clipboard() == "你好", test, qubix::read_clipboard());
    check(!qubix::write_clipboard(std::string(QUBIX_MAX_CLIPBOARD + 1, 'x')) && qubix::read_clipboard() == "你好", test, "too long");
    check(qubix::write_clipboard("") && qubix::read_clipboard().empty(), test, "empty");
}

void the_tour_example_reaches_the_kit() {
    const char *test = "the name of the tour example and its report reach the kit";
    check(qubix::example_name() == "camera-zoom", test, "the name");
    stand_ins::forget();
    qubix::example_done();
    check(stand_ins::calls().size() == 1 && stand_ins::calls()[0].function == "qubix_example_done", test, "the report");
}

void the_help_gets_the_other_keys_of_a_screen() {
    const char *test = "the help gets the other keys of a screen";
    Frame frame;
    qubix::Ui ui(frame.canvas, frame.context);
    stand_ins::forget();
    ui.help({{"ctrl+s", "save"}, {"tab", "next"}});
    ui.own_help();
    qubix::open_help();
    size_t keys = 0, own = 0, opened = 0;
    for (const stand_ins::Call &call : stand_ins::calls()) {
        keys += call.function == "help";
        own += call.function == "own_help";
        opened += call.function == "qubix_help_open";
    }
    check(keys == 2 && stand_ins::text() == "next", test, "the keys");
    check(own == 1 && opened == 1, test, "a help of its own, and one that a key opens");
}

} // namespace

int run_wrapper_tests() {
    styles_chain_on_one_element();
    children_come_in_order_and_none_is_skipped_by_the_kit();
    the_frame_ends_with_the_status_it_shows();
    print_keeps_text_for_the_frame();
    a_drawing_gets_its_rect_and_a_copy_of_its_data();
    lists_say_what_a_key_did();
    tabs_say_what_a_key_did();
    nav_names_the_movement_keys();
    components_get_their_items();
    sides_and_one_edge_reach_the_kit();
    a_long_list_sends_only_the_rows_in_view();
    a_row_and_tabs_with_more_reach_the_kit();
    a_whole_list_carries_coloured_values_and_bitmaps();
    the_ui_knows_the_scale_and_size_of_its_frame();
    files_and_devices_reach_the_kit();
    the_clipboard_reaches_the_kit();
    the_tour_example_reaches_the_kit();
    the_help_gets_the_other_keys_of_a_screen();
    the_catalogues_components_reach_the_kit();
    a_table_sends_its_cells_row_by_row();
    a_view_gets_the_context_and_ends_its_frame();
    the_small_screen_of_the_documents_builds();
    a_control_leaves_its_keys_to_the_demo_and_refuses_when_disabled();
    a_demo_of_a_struct_ticks_only_if_it_animates();
    a_control_demo_lets_its_guide_pick_the_state();
    return failures;
}
