// The catalogue's screens and keys.
#include "catalogue.hpp"

#include "demos.hpp"
#include "ui.hpp"

#include <algorithm>
#include <cctype>
#include <optional>
#include <string>
#include <vector>

std::string_view title(Category category) {
    static constexpr std::string_view titles[] = {"Widgets", "Input", "Drawing", "Style", "Runtime", "Recipes",
                                                  "Actions", "Fields", "Navigation", "Feedback", "Views", "Data"};
    return titles[static_cast<int>(category)];
}

int icon(Category category) {
    static constexpr int icons[] = {QUBIX_ICON_WIDGETS, QUBIX_ICON_KEYBOARD, QUBIX_ICON_DRAWING, QUBIX_ICON_STYLE,
                                    QUBIX_ICON_RUNTIME, QUBIX_ICON_RECIPES, QUBIX_ICON_ACTIONS, QUBIX_ICON_FIELDS,
                                    QUBIX_ICON_NAVIGATION, QUBIX_ICON_FEEDBACK, QUBIX_ICON_VIEWS, QUBIX_ICON_DATA};
    return icons[static_cast<int>(category)];
}

namespace {
using qubix::Role;
using qubix::Space;

/// Rows that fill the screen: a list alone, and a list under the search field.
constexpr size_t list_rows = 5;
constexpr size_t search_rows = 4;
/// The longest search in bytes: 24 letters, or 8 Chinese characters.
constexpr size_t max_query = 24;

/// Text for the title bar, which shows names in lowercase.
std::string lower(std::string_view text) {
    std::string result(text);
    for (char &character : result) character = static_cast<char>(std::tolower(static_cast<unsigned char>(character)));
    return result;
}

std::vector<int> in_category(int category) {
    std::vector<int> found;
    auto demos = all_demos();
    for (int index = 0; index < static_cast<int>(demos.size()); index++)
        if (static_cast<int>(demos[index]->info.category) == category) found.push_back(index);
    return found;
}

/// A name as search compares it: in lowercase, without the underscores, spaces and dashes that
/// part words, so list_window, listWindow and "list window" are the same.
std::string normalize(std::string_view text) {
    std::string result;
    for (char character : text) {
        if (character == '_' || character == ' ' || character == '-') continue;
        result.push_back(static_cast<char>(std::tolower(static_cast<unsigned char>(character))));
    }
    return result;
}

/// The last part of a qualified name: ListState in kit.ListState.
std::string_view last_part(std::string_view name) {
    size_t dot = name.rfind('.');
    return dot == std::string_view::npos ? name : name.substr(dot + 1);
}

/// Whether a demo matches, best first: 0 when its name starts with the query, 1 when its name
/// contains it, 2 when the query is one of its public names, 3 when a public name or another
/// term contains it, and none otherwise. A qualified query such as kit.ListState also matches
/// by its last part.
std::optional<int> rank(const Info &info, std::string_view query) {
    std::string wanted = normalize(query), short_name = normalize(last_part(query));
    if (wanted.empty()) return 0;
    std::string name = normalize(info.name);
    if (name.starts_with(wanted)) return 0;
    if (name.find(wanted) != std::string::npos) return 1;
    auto has = [](std::span<const std::string_view> names, auto matches) { return std::any_of(names.begin(), names.end(), matches); };
    if (has(info.api, [&](std::string_view api) { return normalize(last_part(api)) == short_name; })) return 2;
    if (has(info.api, [&](std::string_view api) {
            std::string public_name = normalize(api);
            return public_name.find(wanted) != std::string::npos || public_name.find(short_name) != std::string::npos;
        }))
        return 3;
    if (has(info.terms, [&](std::string_view term) { return normalize(term).find(wanted) != std::string::npos; })) return 3;
    return std::nullopt;
}

/// The names of demos, for a list.
std::vector<std::string_view> names(const std::vector<int> &indexes) {
    std::vector<std::string_view> found;
    for (int index : indexes) found.push_back(all_demos()[index]->info.name);
    return found;
}

/// The six categories of the page that has selected, as tiles in two rows of three, spaced
/// as on Home, with page dots for the two pages.
void grid_screen(qubix::Ui &ui, int selected) {
    int page = selected / ui::per_page;
    ui.title(page == 0 ? "catalogue" : "components");
    ui.hints({{"ent", "open"}, {"fxzc", "move"}, {"spc", "find"}});
    ui.pages(category_count / ui::per_page, page);
    auto rows = ui.column().gap(Space::small);
    for (int line = 0; line < ui::per_page / ui::columns; line++) {
        auto row = ui.row().gap(qubix::px(qubix::screen_gap));
        for (int column = 0; column < ui::columns; column++) {
            int index = page * ui::per_page + line * ui::columns + column;
            auto category = static_cast<Category>(index);
            row.child(ui.tile(icon(category), title(category), index == selected));
        }
        rows.child(row);
    }
    ui.add(rows);
}

/// The demos of a category by name. Their icons are left out, because an icon in Qubix stands
/// for an app.
void list_screen(qubix::Ui &ui, Category category, const qubix::ListState &state, const std::vector<std::string_view> &names) {
    ui.title(lower(title(category)));
    ui.hints({{"f/x", "move"}, {"ent", "open"}, {"spc", "find"}, {"esc", "back"}});
    if (names.empty()) return ui.add(ui.empty_state("No examples here yet.", {.detail = "Add one in src/demos and list it in src/demos.cpp."}));
    ui.add(ui.list(state, names));
}

/// Search across all categories: the field, and the demos found. The title shows the input
/// language, as on Home.
void search_screen(qubix::Ui &ui, const qubix::Field &field, const qubix::ListState &state, const std::vector<std::string_view> &names) {
    ui.title(ui.print("find {}", field.label()));
    ui.hints({{"ent", "open"}, {"fn+f/x", "move"}, {"esc", "back"}});
    ui.add(ui.input(field, "~$"), names.empty() ? ui.empty_state("no example has this in its name") : ui.list(state, names));
}

/// The guide of a demo: its states, if it has some, at the place the demo shows them; when to
/// use it, which keys to try and what to check; and at the bottom what kind of demo it is and
/// its source.
void guide_screen(qubix::Ui &ui, const Demo &demo) {
    ui.title(lower(demo.info.name));
    if (demo.states) ui.hint("z/c", "state");
    ui.hints({{"fn+h", "demo"}, {"esc", "back"}});
    if (demo.states) ui.add(ui.tabs({.selected = demo.state()}, demo.states(), {.style = qubix::TabStyle::segmented}));
    ui.add(ui.column().grow().padding_x(Space::medium).padding_y(Space::tiny).children(
        ui.column().gap(Space::small).children(ui.text(demo.info.use).wrap().color(Role::name), ui.text(demo.info.keys).wrap(), ui.text(demo.info.result).wrap()),
        ui.spacer(), ui.text(label(demo.info.kind)), ui.textf("src/demos/{}.cpp", demo.file).color(Role::highlight)));
}

std::array<qubix::ListState, category_count> category_lists() {
    std::array<qubix::ListState, category_count> lists;
    for (auto &list : lists) list.rows = list_rows;
    return lists;
}

} // namespace

std::vector<int> search(std::string_view query) {
    std::vector<int> found;
    auto demos = all_demos();
    for (int wanted = 0; wanted < 4; wanted++)
        for (int index = 0; index < static_cast<int>(demos.size()); index++)
            if (rank(demos[index]->info, query) == wanted) found.push_back(index);
    return found;
}

Catalogue::Catalogue() : lists_(category_lists()), query_(max_query), found_{.rows = search_rows, .typing = true} {}

void Catalogue::open_demo(int index, Screen from) {
    open_ = index;
    open_from_ = from;
    guide_ = false;
    screen_ = Screen::demo;
}

void Catalogue::start_search() {
    search_from_ = screen_;
    query_.set_text("");
    found_.selected = 0;
    screen_ = Screen::search;
}

bool Catalogue::grid_key(const qubix::Key &key) {
    if (auto to = ui::direction(key)) category_ = ui::turn_page(category_, *to, category_count);
    else if (qubix::is(key, QUBIX_KEY_ENTER)) screen_ = Screen::list;
    else if (qubix::is(key, QUBIX_KEY_SPACE)) start_search();
    else if (qubix::is(key, QUBIX_KEY_ESC)) return true;
    return false;
}

void Catalogue::list_key(const qubix::Key &key) {
    if (qubix::is(key, QUBIX_KEY_SPACE)) return start_search();
    auto listed = in_category(category_);
    auto happened = lists_[category_].handle_key(key, listed.size());
    if (!happened) return;
    switch (happened->kind) {
    case qubix::ListEvent::select: break;
    case qubix::ListEvent::confirm: open_demo(listed[happened->index], Screen::list); break;
    case qubix::ListEvent::cancel: screen_ = Screen::grid; break;
    }
}

void Catalogue::search_key(const qubix::Key &key) {
    // The field gets every key first, releases too, so that a word being spelled in Pinyin
    // keeps them. The keys it ignores move through what it found.
    switch (query_.key(key)) {
    case qubix::FieldOutcome::changed: found_.selected = 0; return;
    case qubix::FieldOutcome::used: return;
    case qubix::FieldOutcome::ignored: break;
    }
    auto found = search(query_.text());
    auto happened = found_.handle_key(key, found.size());
    if (!happened) return;
    switch (happened->kind) {
    case qubix::ListEvent::select: break;
    case qubix::ListEvent::confirm: open_demo(found[happened->index], Screen::search); break;
    case qubix::ListEvent::cancel: screen_ = search_from_; break;
    }
}

void Catalogue::guide_key(const qubix::Key &key) {
    // In the guide of a control demo, Z/C picks its state, as the strip on top shows.
    if (!key.down) return;
    if (qubix::is(key, QUBIX_KEY_ESC) && !key.repeat) guide_ = false;
    const Demo &demo = *all_demos()[open_];
    auto to = ui::direction(key);
    if (!demo.pick || !to) return;
    size_t now = demo.state();
    if (*to == ui::Direction::left && now > 0) demo.pick(now - 1);
    if (*to == ui::Direction::right && now + 1 < demo.states().size()) demo.pick(now + 1);
}

void Catalogue::demo_key(const qubix::Key &key) {
    const Demo &demo = *all_demos()[open_];
    if (key.down && qubix::is(key, QUBIX_KEY_HELP)) guide_ = !guide_;
    else if (guide_) {
        guide_key(key);
    } else if (demo.handle_key(key) == Reply::leave) {
        screen_ = open_from_;
    }
}

bool Catalogue::route_key(const qubix::Key &key) {
    // A demo and the search field see releases too, for keys that are held.
    switch (screen_) {
    case Screen::demo: demo_key(key); break;
    case Screen::search: search_key(key); break;
    case Screen::grid: return key.down && grid_key(key);
    case Screen::list:
        if (key.down) list_key(key);
        break;
    }
    return false;
}

bool Catalogue::handle_key(const qubix::Key &key) {
    // A key held across a change of screen acts no more: the Enter that opened a demo can't
    // also press its button, and the Space that opened search types nothing.
    auto owned = held_.filter(key);
    if (!owned) return false;
    Screen before = screen_;
    bool guide_before = screen_ == Screen::demo && guide_;
    bool quit = route_key(*owned);
    bool guide_after = screen_ == Screen::demo && guide_;
    if (before == screen_ && guide_before == guide_after) return quit;
    auto releases = held_.hand_over();
    // A demo under its guide ends what its held keys started, as their release would.
    if (before == Screen::demo && !guide_before && guide_after)
        for (const qubix::Key &release : releases)
            if (release.named != key.named || release.character != key.character) all_demos()[open_]->handle_key(release);
    return quit;
}

int32_t Catalogue::tick_interval() const {
    // Only an open demo that is animating asks for time. A closed or paused one never does.
    if (screen_ != Screen::demo || guide_) return -1;
    const Demo &demo = *all_demos()[open_];
    return demo.tick_interval ? demo.tick_interval() : -1;
}

void Catalogue::tick(uint32_t elapsed_ms) {
    const Demo &demo = *all_demos()[open_];
    if (demo.tick) demo.tick(elapsed_ms);
}

void Catalogue::view(qubix::Ui &ui) const {
    switch (screen_) {
    case Screen::grid: grid_screen(ui, category_); break;
    case Screen::list: list_screen(ui, static_cast<Category>(category_), lists_[category_], names(in_category(category_))); break;
    case Screen::search: search_screen(ui, query_, found_, names(search(query_.text()))); break;
    case Screen::demo: {
        const Demo &demo = *all_demos()[open_];
        // Fn+H opens the guide here, not the help of the kit.
        ui.own_help();
        if (guide_) return guide_screen(ui, demo);
        // A demo is under its name in lowercase, as titles are, unless its view sets another.
        ui.title(lower(demo.info.name));
        demo.view(ui);
        break;
    }
    }
}

void Catalogue::render(qubix::Canvas &canvas, const qubix::Context &context) const {
    canvas.background();
    qubix::Ui ui(canvas, context);
    view(ui);
}
