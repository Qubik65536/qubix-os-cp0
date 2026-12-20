// Unit tests of the C++ wrapper of the Ui in src/qubix.hpp and of the control frame, with the
// stand-ins in place of the kit. test/catalogue.cpp runs them.
#include "../src/control.hpp"
#include "../src/demo.hpp"
#include "stand_ins.hpp"

#include <cstdio>
#include <string>
#include <string_view>

namespace {

int failures = 0;

void check(bool ok, const char *test, const std::string &detail = "") {
    if (ok) return;
    failures++;
    std::fprintf(stderr, "failed: %s%s%s\n", test, detail.empty() ? "" : ": ", detail.c_str());
}

qubix::Key named(uint32_t key) { return {key, 0, true, false, false}; }
qubix::Key character(char key) { return {QUBIX_KEY_CHARACTER, static_cast<uint8_t>(key), true, false, false}; }

/// Whether a call was noted, with this element and value.
bool called(std::string_view function, qubix_element element, int32_t value = 0) {
    for (const stand_ins::Call &call : stand_ins::calls())
        if (call.function == function && call.element == element && call.value == value) return true;
    return false;
}

struct Frame {
    qubix::Theme theme = qubix::builtin_theme(0);
    qubix::Context context{&theme, {}};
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
    std::string_view long_text = ui.print("{:600}", "x");
    check(!long_text.empty() && long_text.size() < 600 && ui.print("more").empty(), test, "the buffer overflowed");
}

struct Chart {
    int bars;
    mutable qubix::Rect drawn{};
};

void draw_chart(qubix::Canvas &, qubix::Rect rect, const qubix::Theme &, const Chart &chart) { chart.drawn = {rect.x, rect.y, rect.w, chart.bars}; }

void a_drawing_gets_its_rect_and_data() {
    const char *test = "a drawing of the app's own gets its rect and its data";
    Frame frame;
    qubix::Ui ui(frame.canvas, frame.context);
    Chart chart{7};
    auto drawing = ui.paint<draw_chart>(chart).grow();
    check(called("paint", drawing.handle()) && called("grow", drawing.handle()), test, "no element");
    check(chart.drawn.x == 1 && chart.drawn.w == 3 && chart.drawn.h == 7, test, "the drawing got another rect or data");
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
    check(called("list", plain.handle(), 3) && called("list", rich.handle(), -2), test, "list");
    auto labels = ui.tabs(tabs, names, {.style = qubix::TabStyle::segmented});
    check(called("tabs", labels.handle(), 3), test, "tabs");
    auto described = ui.description_list(names, names, {.selected = 1});
    auto plain_described = ui.description_list(names, std::span(names).first(2));
    check(called("description_list", described.handle(), 301) && called("description_list", plain_described.handle(), 199), test,
          "description list");
    ui.dialog("Discard your edits?", names, tabs);
    check(called("dialog", -1, 3), test, "dialog");
}

enum class State { normal, mixed, disabled };
constexpr std::string_view states[] = {"Normal", "Mixed", "Disabled"};

void a_control_changes_state_and_refuses_when_disabled() {
    const char *test = "a control's F/X change its state, and Disabled refuses";
    control::Control<State> control{states};
    control.result = "Labels included";
    check(control.handle_key(character('x')) == Reply::stay && control.state() == State::mixed, test, "x");
    check(control.result.empty(), test, "the result stayed");
    check(!control.handle_key(named(QUBIX_KEY_ENTER)), test, "enter is the control's own");
    check(!control.refused(), test, "Mixed refused");
    control.handle_key(character('x'));
    check(control.disabled() && control.refused() && control.result == control::disabled_result, test, "Disabled");
    check(control.handle_key(named(QUBIX_KEY_ESC)) == Reply::leave, test, "esc");
    check(control.handle_key({QUBIX_KEY_CHARACTER, 'x', false, false, false}) == Reply::stay && control.disabled(), test, "a release");
}

struct Still {
    Reply handle_key(const qubix::Key &) { return Reply::stay; }
    void view(qubix::Ui &) const {}
};
struct Turning : Still {
    uint32_t elapsed = 0;
    int32_t tick_interval() const { return 40; }
    void tick(uint32_t elapsed_ms) { elapsed += elapsed_ms; }
};

void a_demo_of_a_struct_ticks_only_if_it_animates() {
    const char *test = "a demo written as a struct ticks only if it animates";
    constexpr Info info{.name = "Turning", .category = Category::views, .terms = {}, .use = "", .keys = "", .result = ""};
    constexpr Demo still = Demo::of<Still>({.info = info, .file = "still"});
    constexpr Demo turning = Demo::of<Turning>({.info = info, .file = "turning"});
    check(still.view && !still.render && !still.tick && !still.tick_interval, test, "still");
    check(turning.tick && turning.tick_interval && turning.tick_interval() == 40, test, "turning");
    turning.tick(25);
    turning.tick(25);
    check(Instance<Turning>::state().elapsed == 50, test, "the state was not kept");
}

} // namespace

int run_wrapper_tests() {
    styles_chain_on_one_element();
    children_come_in_order_and_none_is_skipped_by_the_kit();
    the_frame_ends_with_the_status_it_shows();
    print_keeps_text_for_the_frame();
    a_drawing_gets_its_rect_and_data();
    lists_say_what_a_key_did();
    tabs_say_what_a_key_did();
    nav_names_the_movement_keys();
    components_get_their_items();
    a_control_changes_state_and_refuses_when_disabled();
    a_demo_of_a_struct_ticks_only_if_it_animates();
    return failures;
}
