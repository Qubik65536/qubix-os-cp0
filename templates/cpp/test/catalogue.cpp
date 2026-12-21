// Unit tests of the catalogue, the page turning and the demo descriptions. zig build test runs them.
#include "../src/catalogue.hpp"
#include "../src/demos.hpp"
#include "../src/ui.hpp"
#include "stand_ins.hpp"

#include <algorithm>
#include <cctype>
#include <cstdint>
#include <cstdio>
#include <optional>
#include <set>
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

bool press(Catalogue &catalogue, uint32_t key) { return catalogue.handle_key(named(key)); }

/// The keyboard sending a held key again.
bool repeat(Catalogue &catalogue, uint32_t key) {
    qubix::Key held = named(key);
    held.repeat = true;
    return catalogue.handle_key(held);
}

void release(Catalogue &catalogue, uint32_t key) {
    qubix::Key up = named(key);
    up.down = false;
    catalogue.handle_key(up);
}

/// Types text as the keyboard sends it: spaces are the Space key, the rest characters.
void type(Catalogue &catalogue, std::string_view text) {
    for (char key : text) catalogue.handle_key(key == ' ' ? named(QUBIX_KEY_SPACE) : character(key));
}

int index_of(std::string_view name) {
    auto demos = all_demos();
    for (int index = 0; index < static_cast<int>(demos.size()); index++)
        if (demos[index]->info.name == name) return index;
    return -1;
}

const Demo &demo_named(std::string_view name) { return *all_demos()[index_of(name)]; }

/// A press and its release, as the keyboard sends them.
Reply tap(const Demo &demo, qubix::Key key) {
    Reply reply = demo.handle_key(key);
    key.down = false;
    demo.handle_key(key);
    return reply;
}

/// Types text into a demo as the keyboard sends it: spaces are the Space key, the rest characters.
void type(const Demo &demo, std::string_view text) {
    for (char key : text) tap(demo, key == ' ' ? named(QUBIX_KEY_SPACE) : character(key));
}

/// Draws a demo's screen into the stand-ins, which note each call.
void render(const Demo &demo) {
    qubix::Theme theme = qubix::builtin_theme(0);
    qubix::Context context{&theme, {}, 1, 0};
    // The stand-ins never look at the canvas, so it needs no pixels.
    qubix::Canvas canvas(nullptr);
    qubix::Ui ui(canvas, context);
    demo.view(ui);
}

/// The result line of a control demo, the last text its screen makes.
std::string result(const Demo &demo) {
    render(demo);
    return std::string(stand_ins::text());
}

/// The value noted with the first call of a function in the last frame, or none.
std::optional<int32_t> noted(std::string_view function) {
    for (const stand_ins::Call &call : stand_ins::calls())
        if (call.function == function) return call.value;
    return std::nullopt;
}

void typing_filters_commands_and_enter_runs_the_selected_one() {
    const char *test = "typing filters, Backspace brings the matches back, and Enter runs only the selected one";
    const Demo &command = demo_named("Command");
    command.reset();
    type(command, "fx");
    tap(command, named(QUBIX_KEY_ENTER));
    check(result(command) == "Nothing to run", test, result(command));
    check(noted("empty_state").has_value(), test, "no empty state");
    tap(command, named(QUBIX_KEY_BACKSPACE));
    tap(command, named(QUBIX_KEY_BACKSPACE));
    type(command, "open");
    tap(command, named(QUBIX_KEY_DOWN));
    tap(command, named(QUBIX_KEY_DOWN));
    tap(command, named(QUBIX_KEY_ENTER));
    check(result(command) == "Ran Open Terminal", test, result(command));
    // A new letter starts again at the first match.
    type(command, " f");
    tap(command, named(QUBIX_KEY_ENTER));
    check(result(command) == "Ran Open Files", test, result(command));
    command.reset();
}

void a_save_takes_its_time_and_a_second_enter_starts_none() {
    const char *test = "a save takes its time, a second Enter starts none, and the count says so";
    const Demo &button = demo_named("Button");
    button.reset();
    tap(button, named(QUBIX_KEY_ENTER));
    check(button.tick_interval() == 100, test, "no tick during the save");
    tap(button, named(QUBIX_KEY_ENTER));
    check(result(button) == "Busy: Enter ignored", test, result(button));
    check(noted("spinner").has_value(), test, "no spinner during the save");
    for (int ticks = 0; ticks < 15; ticks++) button.tick(100);
    check(button.tick_interval() == -1, test, "ticks after the save");
    check(result(button) == "Saved: 1 started", test, result(button));
    tap(button, named(QUBIX_KEY_ENTER));
    check(result(button) == "Save 2 started", test, result(button));
    button.reset();
}

void a_page_moves_and_stops_at_the_ends() {
    const char *test = "a page moves the selection and stops at the first and last row";
    qubix::ListState list{.selected = 999, .rows = 4};
    check(ui::move_by(list, -4, 1000) && list.selected == 995, test, "a page back");
    check(ui::move_by(list, 100, 1000) && list.selected == 999, test, "past the end");
    check(!ui::move_by(list, 1, 1000), test, "the last row moved on");
    list.selected = 2;
    check(ui::move_by(list, -4, 1000) && list.selected == 0, test, "past the start");
    check(!ui::move_by(list, 1, 0), test, "an empty list moved");
}

void a_virtual_list_makes_four_rows_of_a_thousand() {
    const char *test = "a virtual list makes four rows of its thousand, wherever it is";
    const Demo &virtual_list = demo_named("Virtual list");
    virtual_list.reset();
    for (char key : {'\n', 'z', 'f', 'c', 'x'}) {
        Reply reply = tap(virtual_list, key == '\n' ? named(QUBIX_KEY_ENTER) : character(key));
        render(virtual_list);
        check(reply == Reply::stay && noted("compact_list") == 4 * 1000 + 1000, test, std::string(1, key));
    }
    virtual_list.reset();
}

void x_moves_an_open_choice_and_esc_keeps_the_saved_one() {
    const char *test = "F/X move an open choice, and Esc closes it with the saved one kept";
    const Demo &select = demo_named("Select");
    select.reset();
    // The stand-in notes 1000 while open, 100 for each row down, 10 for each choice and the saved one.
    tap(select, named(QUBIX_KEY_ENTER));
    tap(select, character('x'));
    render(select);
    check(noted("select") == 1120, test, "X didn't move the open choice");
    check(tap(select, named(QUBIX_KEY_ESC)) == Reply::stay, test, "Esc left while open");
    render(select);
    check(noted("select") == 20, test, "Esc saved");
    tap(select, named(QUBIX_KEY_ENTER));
    tap(select, character('x'));
    tap(select, named(QUBIX_KEY_ENTER));
    render(select);
    check(noted("select") == 21, test, "Enter didn't save");
    select.reset();
}

void the_list_moves_with_x_while_the_notice_shows() {
    const char *test = "the list still moves with F/X while the notice shows";
    const Demo &notification = demo_named("Notification");
    notification.reset();
    tap(notification, character('x'));
    render(notification);
    // The stand-in notes ten for each row and the selected one.
    check(noted("menu") == 32, test, "X didn't move the focus");
    check(noted("notification").has_value(), test, "the notice went");
    notification.reset();
}

void a_search_field_takes_spaces_and_backspace_brings_matches_back() {
    const char *test = "a search field takes a space, and Backspace brings the matches back";
    for (std::string_view name : {"List", "Search"}) {
        const Demo &search = demo_named(name);
        search.reset();
        render(search);
        auto everything = noted("list");
        check(everything.has_value(), test, std::string(name) + " shows no list");
        type(search, "s ");
        tap(search, named(QUBIX_KEY_BACKSPACE));
        tap(search, named(QUBIX_KEY_BACKSPACE));
        render(search);
        check(noted("list") == everything, test, std::string(name) + ": Backspace lost matches");
        type(search, "qqq");
        render(search);
        check(noted("empty_state").has_value(), test, std::string(name) + ": qqq found something");
        for (int presses = 0; presses < 3; presses++) tap(search, named(QUBIX_KEY_BACKSPACE));
        render(search);
        check(noted("list") == everything, test, std::string(name) + ": the matches didn't come back");
        check(tap(search, named(QUBIX_KEY_ESC)) == Reply::leave, test, std::string(name) + ": Esc didn't leave");
        search.reset();
    }
}

/// "Title bar" is in title_bar.cpp: the guide shows the path, so it must be right.
std::string file_name(std::string_view name) {
    std::string file;
    for (char letter : name) file.push_back(letter == ' ' ? '_' : static_cast<char>(std::tolower(static_cast<unsigned char>(letter))));
    return file;
}

} // namespace

/// Opens the catalogue up for the tests: the screens and selections are private.
struct CatalogueTest {
    using View = Catalogue::Screen;
    static View view(const Catalogue &catalogue) { return catalogue.screen_; }
    static int category(const Catalogue &catalogue) { return catalogue.category_; }
    static int open(const Catalogue &catalogue) { return catalogue.open_; }
    static bool guide(const Catalogue &catalogue) { return catalogue.guide_; }
    static size_t row(const Catalogue &catalogue, int category) { return catalogue.lists_[category].selected; }
    static std::string_view query(const Catalogue &catalogue) { return catalogue.query_.text(); }

    static void pages_turn_at_the_side_edges() {
        const char *test = "pages turn at the side edges and stop at the outer ones";
        check(ui::turn_page(0, ui::Direction::left, 12) == 0, test);
        check(ui::turn_page(0, ui::Direction::up, 12) == 0, test);
        check(ui::turn_page(2, ui::Direction::right, 12) == 6, test);
        check(ui::turn_page(6, ui::Direction::left, 12) == 2, test);
        check(ui::turn_page(5, ui::Direction::right, 12) == 9, test);
        check(ui::turn_page(11, ui::Direction::right, 12) == 11, test);
        check(ui::turn_page(8, ui::Direction::down, 12) == 11, test);
    }

    static void a_partial_page_ends_at_its_last_tile() {
        const char *test = "a partial page ends at its last tile";
        // Ten tiles: the second page has four, so its second row has only one.
        check(ui::turn_page(5, ui::Direction::right, 10) == 9, test);
        check(ui::turn_page(8, ui::Direction::down, 10) == 8, test);
        check(ui::turn_page(7, ui::Direction::right, 10) == 8, test);
        // Eight tiles: turning from the second row lands on the last tile of the next page.
        check(ui::turn_page(5, ui::Direction::right, 8) == 7, test);
    }

    static void c_past_the_right_edge_turns_to_the_components() {
        const char *test = "C past the right edge turns to the components";
        Catalogue catalogue;
        type(catalogue, "ccc");
        check(category(catalogue) == 6, test);
        type(catalogue, "z");
        check(category(catalogue) == 2, test);
    }

    static void search_finds_kit_names_and_keeps_the_query() {
        const char *test = "search finds kit names and keeps the query after a demo";
        Catalogue catalogue;
        press(catalogue, QUBIX_KEY_SPACE);
        type(catalogue, "drawTile");
        press(catalogue, QUBIX_KEY_ENTER);
        check(view(catalogue) == View::demo, test, "no demo opened");
        check(open(catalogue) == index_of("Tiles"), test, "another demo opened");
        for (int presses = 0; view(catalogue) == View::demo && presses < 10; presses++) press(catalogue, QUBIX_KEY_ESC);
        check(view(catalogue) == View::search, test, "Esc didn't go back to the search");
        check(query(catalogue) == "drawTile", test, "the query changed");
        press(catalogue, QUBIX_KEY_ESC);
        check(view(catalogue) == View::grid, test, "Esc didn't go back to the grid");
    }

    static void other_names_find_a_control() {
        const char *test = "other names find a control";
        for (auto [query, name] : {std::pair{"Choices", "Radio"}, {"Toggle", "Button"}, {"Focus trap", "Dialog"}, {"Confirmation", "Dialog"}}) {
            Catalogue catalogue;
            press(catalogue, QUBIX_KEY_SPACE);
            type(catalogue, query);
            press(catalogue, QUBIX_KEY_ENTER);
            check(view(catalogue) == View::demo && open(catalogue) == index_of(name), test, query);
        }
    }

    static void search_finds_a_public_name_in_any_spelling() {
        const char *test = "search finds a public name in any spelling, and qualified";
        for (auto [query, name] : {std::pair{"ListState", "List"}, {"kit.ListState", "List"}, {"list_state", "List"}, {"LISTSTATE", "List"}, {"drawTile", "Tiles"}, {"draw_tile", "Tiles"},
                                   {"ui.toggleSwitch", "Switch"}, {"Canvas.blendPixel", "Blending"}, {"confirmation", "Dialog"}, {"focus trap", "Dialog"}}) {
            auto found = search(query);
            check(!found.empty() && all_demos()[found[0]]->info.name == name, test, std::string(query) + " should find " + name + " first");
        }
    }

    static void every_public_name_finds_its_demo() {
        const char *test = "every public name a demo uses finds it";
        auto demos = all_demos();
        for (int index = 0; index < static_cast<int>(demos.size()); index++) {
            for (std::string_view api : demos[index]->info.api) {
                auto found = search(api);
                check(std::find(found.begin(), found.end(), index) != found.end(), test, std::string(api));
            }
        }
    }

    static void the_guide_picks_a_controls_state() {
        const char *test = "the guide picks a control's state with Z/C, and the demo keeps F/X";
        Catalogue catalogue;
        catalogue.open_demo(index_of("Slider"), View::list);
        const Demo &slider = *all_demos()[open(catalogue)];
        slider.reset();
        press(catalogue, QUBIX_KEY_HELP);
        type(catalogue, "c");
        check(slider.state() == 1, test, "C didn't pick the next state");
        type(catalogue, "ccc");
        check(slider.state() == slider.states().size() - 1, test, "C went past the last state");
        type(catalogue, "z");
        check(slider.state() == 1, test, "Z didn't pick the state before");
        press(catalogue, QUBIX_KEY_ESC);
        check(!guide(catalogue), test, "Esc didn't close the guide");
        type(catalogue, "fxfx");
        check(slider.state() == 1, test, "F/X changed the state");
        check(view(catalogue) == View::demo, test, "the demo closed");
        slider.reset();
        check(slider.state() == 0, test, "reset kept the state");
    }

    static void an_empty_search_opens_nothing() {
        Catalogue catalogue;
        press(catalogue, QUBIX_KEY_SPACE);
        type(catalogue, "qqq");
        press(catalogue, QUBIX_KEY_ENTER);
        check(view(catalogue) == View::search, "an empty search opens nothing");
    }

    static void a_list_keeps_its_selection_across_a_demo() {
        const char *test = "a list keeps its selection across a demo";
        Catalogue catalogue;
        press(catalogue, QUBIX_KEY_ENTER);
        type(catalogue, "x");
        press(catalogue, QUBIX_KEY_ENTER);
        int opened = open(catalogue);
        press(catalogue, QUBIX_KEY_HELP);
        check(guide(catalogue), test, "Fn+H didn't open the guide");
        check(catalogue.tick_interval() == -1, test, "the guide asks for ticks");
        press(catalogue, QUBIX_KEY_ESC);
        check(!guide(catalogue), test, "Esc didn't close the guide");
        for (int presses = 0; view(catalogue) == View::demo && presses < 10; presses++) press(catalogue, QUBIX_KEY_ESC);
        check(view(catalogue) == View::list, test, "Esc didn't go back to the list");
        check(row(catalogue, 0) == 1, test, "the selection moved");
        press(catalogue, QUBIX_KEY_ENTER);
        check(open(catalogue) == opened, test, "Enter opened another demo");
    }

    static void esc_on_the_grid_quits() {
        Catalogue catalogue;
        check(press(catalogue, QUBIX_KEY_ESC), "Esc on the grid quits");
    }

    static void a_held_space_types_nothing() {
        const char *test = "the Space that opens search types nothing while it is held";
        Catalogue catalogue;
        press(catalogue, QUBIX_KEY_SPACE);
        repeat(catalogue, QUBIX_KEY_SPACE);
        check(query(catalogue).empty(), test, "the repeat typed");
        catalogue.handle_key({QUBIX_KEY_SPACE, 0, false, false, false, false, false, false, false});
        press(catalogue, QUBIX_KEY_SPACE);
        check(query(catalogue) == " ", test, "Space didn't type after its release");
    }

    static void help_ends_a_hold_that_its_demo_was_timing() {
        const char *test = "help ends a hold that its demo was timing";
        Catalogue catalogue;
        press(catalogue, QUBIX_KEY_SPACE);
        type(catalogue, "Hold key");
        press(catalogue, QUBIX_KEY_ENTER);
        repeat(catalogue, QUBIX_KEY_ENTER);
        check(catalogue.tick_interval() == -1, test, "the Enter that opened the demo started a hold");
        release(catalogue, QUBIX_KEY_ENTER);
        press(catalogue, QUBIX_KEY_ENTER);
        check(catalogue.tick_interval() != -1, test, "a fresh Enter started no hold");
        press(catalogue, QUBIX_KEY_HELP);
        release(catalogue, QUBIX_KEY_ENTER);
        release(catalogue, QUBIX_KEY_HELP);
        press(catalogue, QUBIX_KEY_HELP);
        check(!guide(catalogue), test, "Fn+H didn't close the guide");
        check(catalogue.tick_interval() == -1, test, "the hold went on after help");
    }

    static void held_keys_belong_to_the_screen_that_saw_them() {
        const char *test = "held keys belong to the screen that saw them";
        qubix::HeldKeys held;
        qubix::Key enter = named(QUBIX_KEY_ENTER), again = enter, up = enter;
        again.repeat = true;
        up.down = false;
        check(!held.filter(again) && !held.filter(up), test, "a repeat or release without a press");
        check(held.filter(enter) && held.filter(again), test, "a press and its repeat");
        check(held.hand_over().size() == 1, test, "one key to hand over");
        check(!held.filter(again) && !held.filter(up), test, "a key handed over");
        held.filter(enter);
        held.hand_over();
        check(held.filter(enter).has_value(), test, "a fresh press after a lost release");
    }

    static void each_file_is_named_after_its_demo() {
        const char *test = "each demo's file is named after it, and names are unique";
        std::set<std::string_view> names;
        for (const Demo *demo : all_demos()) {
            check(file_name(demo->info.name) == demo->file, test, std::string(demo->file));
            check(names.insert(demo->info.name).second, test, std::string(demo->info.name) + " twice");
        }
    }

    static void every_screen_renders_in_both_themes() {
        for (int index = 0; index < 2; index++) {
            qubix::Theme theme = qubix::builtin_theme(index);
            qubix::Context context{&theme, {}, 1, 0};
            // The stand-ins never look at the canvas, so it needs no pixels.
            qubix::Canvas canvas(nullptr);
            Catalogue catalogue;
            for (int category = 0; category < category_count; category++) {
                catalogue.category_ = category;
                catalogue.screen_ = View::grid;
                catalogue.render(canvas, context);
                catalogue.screen_ = View::list;
                catalogue.render(canvas, context);
            }
            catalogue.screen_ = View::search;
            catalogue.render(canvas, context);
            for (int demo = 0; demo < static_cast<int>(all_demos().size()); demo++) {
                catalogue.open_demo(demo, View::list);
                catalogue.render(canvas, context);
                catalogue.guide_ = true;
                catalogue.render(canvas, context);
            }
        }
    }
};

/// The tests of the C++ wrapper of the Ui, in test/wrapper.cpp. Returns how many checks failed.
int run_wrapper_tests();

int main() {
    CatalogueTest::pages_turn_at_the_side_edges();
    CatalogueTest::a_partial_page_ends_at_its_last_tile();
    CatalogueTest::c_past_the_right_edge_turns_to_the_components();
    CatalogueTest::search_finds_kit_names_and_keeps_the_query();
    CatalogueTest::other_names_find_a_control();
    CatalogueTest::search_finds_a_public_name_in_any_spelling();
    CatalogueTest::every_public_name_finds_its_demo();
    CatalogueTest::the_guide_picks_a_controls_state();
    CatalogueTest::an_empty_search_opens_nothing();
    CatalogueTest::a_list_keeps_its_selection_across_a_demo();
    CatalogueTest::esc_on_the_grid_quits();
    CatalogueTest::a_held_space_types_nothing();
    CatalogueTest::help_ends_a_hold_that_its_demo_was_timing();
    CatalogueTest::held_keys_belong_to_the_screen_that_saw_them();
    CatalogueTest::each_file_is_named_after_its_demo();
    CatalogueTest::every_screen_renders_in_both_themes();
    typing_filters_commands_and_enter_runs_the_selected_one();
    a_save_takes_its_time_and_a_second_enter_starts_none();
    a_page_moves_and_stops_at_the_ends();
    a_virtual_list_makes_four_rows_of_a_thousand();
    x_moves_an_open_choice_and_esc_keeps_the_saved_one();
    the_list_moves_with_x_while_the_notice_shows();
    a_search_field_takes_spaces_and_backspace_brings_matches_back();
    failures += run_wrapper_tests();
    failures += stand_ins::run_app_tests();
    if (failures > 0) std::fprintf(stderr, "%d checks failed\n", failures);
    return failures > 0 ? 1 : 0;
}
