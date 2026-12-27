// Tests of what the C++ binding gives an app above the C interface: bindings and their hints,
// a question, controls, a form, a menu of two counters and the screen they return. An app's
// unit tests run them with the stand-ins in place of the kit.
#include "stand_ins.hpp"

#include <qubix.hpp>

#include <algorithm>
#include <cstdio>
#include <string>
#include <vector>

namespace {

int failures = 0;

void check(bool ok, const char *test, const std::string &detail = "") {
    if (ok) return;
    failures++;
    std::fprintf(stderr, "failed: %s%s%s\n", test, detail.empty() ? "" : ": ", detail.c_str());
}

qubix::Key named(uint32_t key) { return {key, 0, true, false, false, false, false, false, false}; }
qubix::Key typed(char key) { return {QUBIX_KEY_CHARACTER, static_cast<uint8_t>(key), true, false, false, false, false, false, false}; }
qubix::Key held(qubix::Key key) {
    key.repeat = true;
    return key;
}

std::vector<std::string> badges(const qubix::Hints &hints) {
    std::vector<std::string> all;
    for (const qubix::HintItem &item : hints) all.push_back(item.badge() + " " + std::string(item.action));
    return all;
}

enum class Command { less, more, reset, leave };
using qubix::Binding;
constexpr qubix::Bindings<Command, 4> keys({{
    Binding<Command>::repeatable(Command::less, qubix::trigger::left, "-"),
    Binding<Command>::repeatable(Command::more, qubix::trigger::right, "+"),
    Binding<Command>::press(Command::reset, qubix::trigger::enter, "Reset"),
    Binding<Command>::press(Command::leave, qubix::trigger::esc, "Back"),
}});

void bindings_act_and_name_their_keys() {
    const char *test = "a binding acts on a fresh press, and its hint follows a remap and a group";
    check(keys.match(named(QUBIX_KEY_ENTER)) == Command::reset, test, "enter");
    check(!keys.match(held(named(QUBIX_KEY_ENTER))), test, "a held enter");
    check(keys.match(held(typed('c'))) == Command::more, test, "a held c");
    qubix::Key shortcut = typed('c');
    shortcut.ctrl = true;
    check(!keys.match(shortcut), test, "ctrl+c");
    check(badges(keys.hints()) == std::vector<std::string>{"Z -", "C +", "Ent Reset", "Esc Back"}, test, "hints");
    auto moved = keys.remap(Command::reset, qubix::trigger::space).group(Command::less, Command::more, "Count");
    check(badges(moved.hints()) == std::vector<std::string>{"Z/C Count", "Spc Reset", "Esc Back"}, test, "remapped");
}

void pages_turn_as_on_home() {
    const char *test = "pages turn with M, go round, stop while a key is held and leave the letters to a field";
    qubix::TabsState pages{.pages = true};
    for (int time = 0; time < 5; time++) pages.handle_key(held(typed('m')), 3);
    check(pages.selected == 2, test, "a held m");
    auto turned = pages.handle_key(typed('m'), 3);
    check(turned && turned->kind == qubix::TabsEvent::select && turned->index == 0, test, "a new press");
    pages.typing = true;
    check(!pages.handle_key(typed('m'), 3) && !pages.handle_key(typed('c'), 3), test, "a field has the letters");
    check(pages.handle_key(named(QUBIX_KEY_PGDN), 3) && pages.selected == 1, test, "page down");
    qubix::TabsState tabs;
    check(!tabs.handle_key(typed('m'), 3) && !tabs.handle_key(named(QUBIX_KEY_PGDN), 3), test, "tabs that aren't pages");
}

struct Counter {
    int count = 0;
    std::optional<qubix::Confirmation> question;

    qubix::Action handle_key(const qubix::Key &key) {
        using Outcome = qubix::Confirmation::Outcome;
        if (question) {
            Outcome outcome = question->handle_key(key);
            if (outcome == Outcome::pending) return qubix::Action::stay;
            if (outcome == Outcome::confirmed) count = 0;
            question.reset();
            return qubix::Action::stay;
        }
        switch (keys.match(key).value_or(Command::leave)) {
        case Command::less: count--; break;
        case Command::more: count++; break;
        case Command::reset:
            question.emplace(qubix::Confirmation::Options{.message = "Reset?", .confirm_label = "Reset", .cancel_label = "Keep", .default_choice = qubix::Confirmation::Choice::cancel});
            break;
        case Command::leave:
            if (keys.match(key)) return qubix::Action::back;
            break;
        }
        return qubix::Action::stay;
    }

    qubix::Screen view(qubix::Builder &b) const {
        return {
            .title = b.format("Count {}", count),
            .body = b.text("parts"),
            .hints = keys.hints(),
            .modal = question ? std::optional(b.question(*question)) : std::nullopt,
        };
    }
};

void a_question_takes_every_key_and_names_its_answer() {
    const char *test = "a question starts on the answer named, and takes every key";
    using qubix::Confirmation;
    Confirmation question({.message = "Reset the count?", .confirm_label = "Reset", .cancel_label = "Keep", .default_choice = Confirmation::Choice::cancel});
    check(question.handle_key(held(named(QUBIX_KEY_ENTER))) == Confirmation::Outcome::pending, test, "held enter");
    check(question.handle_key(typed('c')) == Confirmation::Outcome::pending && question.selected == Confirmation::Choice::confirm, test, "c");
    check(badges(question.hints()) == std::vector<std::string>{"Z/C Move", "Ent Choose", "Esc Keep"}, test, "hints");
    check(question.handle_key(named(QUBIX_KEY_ENTER)) == Confirmation::Outcome::confirmed, test, "enter");
    Confirmation apply({.message = "Apply?", .confirm_label = "Apply", .cancel_label = "Review", .default_choice = Confirmation::Choice::confirm, .confirm_disabled = true});
    check(apply.handle_key(named(QUBIX_KEY_ENTER)) == Confirmation::Outcome::pending, test, "disabled answer");
    check(badges(apply.hints()) == std::vector<std::string>{"Z/C Move", "Esc Review"}, test, "no enter");
}

void a_page_moves_a_list_and_stops_at_its_ends() {
    const char *test = "a page moves the selection and stops at the first and last row";
    qubix::ListState list{.selected = 999, .rows = 4};
    check(list.move_by(-4, 1000) && list.selected == 995, test, "a page back");
    check(list.move_by(100, 1000) && list.selected == 999, test, "past the end");
    check(!list.move_by(1, 1000), test, "the last row moved on");
    list.selected = 2;
    check(list.move_by(-4, 1000) && list.selected == 0, test, "past the start");
    check(!list.move_by(1, 0), test, "an empty list moved");
}

void a_shorter_list_keeps_its_selection_and_its_view() {
    const char *test = "a list or tabs that got shorter go on from the last row or tab there is";
    qubix::ListState list{.selected = 14, .rows = 3, .scroll = qubix::ListState::Scroll::as_needed, .top = 12};
    list.clamp(5);
    check(list.selected == 4 && list.top == 2, test, "selection " + std::to_string(list.selected) + ", first row " + std::to_string(list.top));
    list.clamp(18);
    check(list.selected == 4 && list.top == 2, test, "longer again");
    list.selected = 4;
    check(list.move_by(-1, 2) && list.selected == 0, test, "a step back from the last of two");
    qubix::TabsState tabs{.selected = 4, .wrap = false};
    check(!tabs.next(2) && tabs.selected == 1, test, "the last tab");
    tabs.selected = 4;
    tabs.wrap = true;
    check(tabs.next(2) && tabs.selected == 0, test, "around to the first tab");
}

void controls_stay_in_their_limits() {
    const char *test = "controls stay in their limits and say what changed";
    auto volume = qubix::RangeState::of(0, 100, 10, 95);
    check(volume.handle_key(typed('c')) == qubix::Outcome::changed && volume.value == 100, test, "to the limit");
    check(volume.handle_key(typed('c')) == qubix::Outcome::used, test, "at the limit");
    check(volume.handle_key(named(QUBIX_KEY_ESC)) == qubix::Outcome::ignored, test, "esc");
    qubix::SwitchState wifi;
    check(wifi.handle_key(named(QUBIX_KEY_ENTER)) == qubix::Outcome::changed && wifi.value, test, "switch");
    check(wifi.handle_key(held(named(QUBIX_KEY_ENTER))) == qubix::Outcome::ignored, test, "held enter");
    constexpr std::string_view modes[] = {"Type", "Mouse", "Media"};
    qubix::ChoiceState mode{.labels = modes};
    check(mode.handle_key(typed('z')) == qubix::Outcome::changed && mode.label() == "Media", test, "choice goes round");
    check(badges(mode.hints()) == std::vector<std::string>{"Z/C Choose"}, test, "choice hints");
}

void a_choice_with_fewer_options_goes_on_from_the_one_that_shows() {
    const char *test = "a choice whose options get fewer goes on from the one that shows";
    constexpr std::string_view all[] = {"A", "B", "C", "D", "E"};
    const std::span<const std::string_view> names = all;
    for (bool wrap : {true, false}) {
        qubix::ChoiceState mode{.labels = names.first(2), .value = 4, .wrap = wrap};
        check(mode.label() == "B" && mode.handle_key(typed('z')) == qubix::Outcome::changed && mode.label() == "A", test, "z");
        mode.value = 4;
        check(mode.handle_key(typed('c')) == (wrap ? qubix::Outcome::changed : qubix::Outcome::used) && mode.label() == (wrap ? "A" : "B"), test, "c");
        for (size_t count : {size_t{1}, size_t{0}}) {
            mode.value = 4;
            mode.labels = names.first(count);
            check(mode.label() == (count > 0 ? "A" : "") && mode.handle_key(typed('c')) == qubix::Outcome::used, test, "nothing to choose");
        }
        mode.labels = names;
        check(mode.label() == "E", test, "all options are back");
        mode.labels = names.first(2);
        mode.disabled = true;
        check(mode.handle_key(typed('z')) == qubix::Outcome::used && mode.label() == "B", test, "disabled");
    }
}

enum class Setting { volume, brightness };

void a_form_names_the_field_that_changed() {
    const char *test = "a form moves the focus and names the field that changed";
    qubix::Form<Setting> form(qubix::field(Setting::volume, "Volume", qubix::SliderState{qubix::RangeState::of(0, 100, 10, 70)}),
                              qubix::field(Setting::brightness, "Brightness", qubix::SliderState{qubix::RangeState::of(0, 100, 5, 40)}));
    using Event = qubix::Form<Setting>::Event;
    check(form.handle_key(typed('c')) == Event{Event::changed, Setting::volume}, test, "volume");
    check(form.handle_key(typed('x')) == Event{Event::used}, test, "x");
    check(form.handle_key(typed('c')) == Event{Event::changed, Setting::brightness}, test, "brightness");
    int volume = std::get<qubix::SliderState>(form.control(Setting::volume)).value;
    int brightness = std::get<qubix::SliderState>(form.control(Setting::brightness)).value;
    check(volume == 80 && brightness == 45, test, std::to_string(volume) + " " + std::to_string(brightness));
    check(form.handle_key(named(QUBIX_KEY_TAB)) == Event{Event::used} && form.focus() == Setting::volume, test, "tab goes round");
    check(badges(form.hints()) == std::vector<std::string>{"F/X Field", "Z -", "C +"}, test, "hints");
}

struct Frame {
    qubix_theme theme{};
    qubix_context context{&theme, {}, 1, 320 * 170 * 2};
    qubix::Canvas canvas{nullptr};
};

void a_menu_keeps_two_counters_apart() {
    const char *test = "a menu keeps two counters apart, and back returns to it";
    qubix::MenuApp tools("Tools", qubix::page<Counter>("Counter"), qubix::page<Counter>("Counter 2"));
    for (qubix::Key key : {named(QUBIX_KEY_ENTER), typed('c'), held(typed('c')), named(QUBIX_KEY_ESC)})
        check(tools.handle_key(key) == qubix::Action::stay, test, "stays");
    for (qubix::Key key : {typed('x'), named(QUBIX_KEY_ENTER), typed('z')}) tools.handle_key(key);
    check(tools.navigation.page<Counter>(0).count == 2 && tools.navigation.page<Counter>(1).count == -1, test, "counts");
    tools.handle_key(named(QUBIX_KEY_ESC));
    check(tools.selected() == 1 && tools.handle_key(named(QUBIX_KEY_ESC)) == qubix::Action::back, test, "back");
}

/// A screen that sounds while Space is down.
struct Tone {
    bool sounds = false;
    int left = 0;
    int heard = 0;

    qubix::Action handle_key(const qubix::Key &key) {
        ++heard;
        if (qubix::is(key, QUBIX_KEY_SPACE)) sounds = key.down;
        return qubix::Action::stay;
    }
    qubix::Screen view(qubix::Builder &b) const { return {.title = "Tone", .body = b.text(sounds ? "On" : "Off")}; }
    void focused(bool on) { left += on ? 0 : 1; }
};

void a_menu_tells_its_page_that_the_app_left_the_front() {
    const char *test = "a menu tells its open page that the app left the front, after the releases of its keys";
    qubix::MenuApp tools("Tools", qubix::page<Tone>("Tone"), qubix::page<Tone>("Tone 2"));
    Tone &open = tools.navigation.page<Tone>(0);
    qubix::focused_of(tools, false);
    qubix::focused_of(tools, true);
    check(open.left == 0, test, "a closed page hears nothing");
    tools.handle_key(named(QUBIX_KEY_ENTER));
    tools.handle_key(named(QUBIX_KEY_SPACE));
    check(open.sounds, test, "space");
    qubix::focused_of(tools, false);
    check(!open.sounds && open.left == 1 && tools.navigation.page<Tone>(1).left == 0, test, "out of the front");
    qubix::focused_of(tools, true);
    check(!open.sounds && open.left == 1, test, "back in front");
}

void a_page_opened_over_another_releases_its_keys() {
    const char *test = "a page opened over another gives it its releases, and gets no key that is down";
    qubix::Key release = named(QUBIX_KEY_SPACE);
    release.down = false;
    // The other page, and the open one again.
    for (size_t next : {size_t{1}, size_t{0}}) {
        qubix::Navigation pages(qubix::page<Tone>("Tone"), qubix::page<Tone>("Tone 2"));
        Tone &first = pages.page<Tone>(0);
        pages.open(0);
        pages.handle_key(named(QUBIX_KEY_SPACE));
        pages.open(next);
        check(pages.current() == next && !first.sounds && first.heard == 2, test, "the release");
        pages.handle_key(held(named(QUBIX_KEY_SPACE)));
        pages.handle_key(release);
        pages.close();
        check(first.heard == 2 && pages.page<Tone>(1).heard == 0, test, "once");
        pages.open(next);
        pages.handle_key(named(QUBIX_KEY_SPACE));
        check(pages.page<Tone>(next).sounds, test, "a new press");
    }
}

void a_screen_reaches_the_kit_with_its_hints() {
    const char *test = "a screen reaches the kit with its title, and a question's hints replace its own";
    Counter counter;
    {
        Frame frame;
        qubix::render_page(counter, nullptr, frame.context);
    }
    check(stand_ins::text() == "Count 0", test, std::string(stand_ins::text()));
    check(std::vector<std::string>(stand_ins::hints().begin(), stand_ins::hints().end()) == std::vector<std::string>{"Z -", "C +", "Ent Reset", "Esc Back"}, test, "hints");
    counter.handle_key(named(QUBIX_KEY_ENTER));
    {
        Frame frame;
        qubix::render_page(counter, nullptr, frame.context);
    }
    check(std::vector<std::string>(stand_ins::hints().begin(), stand_ins::hints().end()) == std::vector<std::string>{"Z/C Move", "Ent Choose", "Esc Keep"}, test, "question");
    check(qubix::quits(qubix::Action::back) && !qubix::quits(qubix::Action::stay) && qubix::interval(std::nullopt) == -1, test, "the kit's answers");
}

/// Counter with a timer that Space starts and that ends the app when it runs out. It waits while
/// the app is out of the front.
struct Timed {
    Counter counter;
    uint32_t left_ms = 0;
    bool away = false;

    qubix::Action handle_key(const qubix::Key &key) {
        if (key.down && qubix::is(key, QUBIX_KEY_SPACE)) {
            left_ms = 300;
            return qubix::Action::stay;
        }
        return counter.handle_key(key);
    }
    qubix::Screen view(qubix::Builder &b) const { return counter.view(b); }
    std::optional<uint32_t> tick_interval() const { return left_ms > 0 && !away ? std::optional<uint32_t>(100) : std::nullopt; }
    qubix::Action tick(uint32_t elapsed_ms) {
        left_ms -= std::min(left_ms, elapsed_ms);
        return left_ms == 0 ? qubix::Action::quit : qubix::Action::stay;
    }
    void focused(bool on) { away = !on; }
};

} // namespace

// The registration of a root, as an app's main.cpp has it.
QUBIX_APP(Timed)

namespace {

void the_root_keeps_its_state_between_calls() {
    const char *test = "the registered root keeps its state between calls, and back ends the app";
    qubix_app_start();
    check(!qubix_app_handle_key(typed('c')) && !qubix_app_handle_key(typed('c')), test, "c");
    check(qubix_app_tick_interval() == -1, test, "no ticks");
    Frame frame;
    qubix_app_render(nullptr, &frame.context);
    check(stand_ins::text() == "Count 2", test, std::string(stand_ins::text()));
    check(qubix_app_handle_key(named(QUBIX_KEY_ESC)), test, "esc");
}

void the_root_hears_about_focus_and_a_tick_can_end_it() {
    const char *test = "the registered root hears when the app leaves the front, and a tick can end the app";
    check(!qubix_app_handle_key(named(QUBIX_KEY_SPACE)) && qubix_app_tick_interval() == 100, test, "space starts the timer");
    qubix_app_focused(false);
    check(qubix_app_tick_interval() == -1, test, "out of the front");
    qubix_app_focused(true);
    check(!qubix_app_tick(100), test, "time left");
    check(qubix_app_tick(200), test, "time is up");
}

} // namespace

int stand_ins::run_app_tests() {
    bindings_act_and_name_their_keys();
    a_question_takes_every_key_and_names_its_answer();
    a_page_moves_a_list_and_stops_at_its_ends();
    a_shorter_list_keeps_its_selection_and_its_view();
    pages_turn_as_on_home();
    controls_stay_in_their_limits();
    a_choice_with_fewer_options_goes_on_from_the_one_that_shows();
    a_form_names_the_field_that_changed();
    a_menu_keeps_two_counters_apart();
    a_menu_tells_its_page_that_the_app_left_the_front();
    a_page_opened_over_another_releases_its_keys();
    a_screen_reaches_the_kit_with_its_hints();
    the_root_keeps_its_state_between_calls();
    the_root_hears_about_focus_and_a_tick_can_end_it();
    return failures;
}
