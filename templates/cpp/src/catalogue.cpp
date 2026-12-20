// The catalogue's screens and keys.
#include "catalogue.hpp"

#include "demos.hpp"
#include "ui.hpp"

#include <algorithm>
#include <array>
#include <cctype>
#include <cstdio>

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

constexpr int list_rows = 5;
constexpr int search_rows = 4;
constexpr int row_height = 26;

std::vector<int> in_category(int category) {
    std::vector<int> found;
    auto demos = all_demos();
    for (int index = 0; index < static_cast<int>(demos.size()); index++)
        if (static_cast<int>(demos[index]->info.category) == category) found.push_back(index);
    return found;
}

bool contains(std::string_view text, std::string_view part, bool at_start) {
    auto equal = [](char a, char b) { return std::tolower(static_cast<unsigned char>(a)) == std::tolower(static_cast<unsigned char>(b)); };
    auto at = std::search(text.begin(), text.end(), part.begin(), part.end(), equal);
    return at_start ? at == text.begin() : at != text.end();
}

/// Demos for a query, as on Home: names that start with it come first, then other matches.
std::vector<int> search(std::string_view query) {
    std::vector<int> found;
    auto demos = all_demos();
    for (bool first : {true, false}) {
        for (int index = 0; index < static_cast<int>(demos.size()); index++) {
            const Info &info = demos[index]->info;
            bool starts = contains(info.name, query, true);
            bool other = contains(info.name, query, false) ||
                         std::any_of(info.terms.begin(), info.terms.end(), [&](std::string_view term) { return contains(term, query, false); });
            if (first ? starts : (!starts && other)) found.push_back(index);
        }
    }
    return found;
}

/// Draws a demo: by hand, or from its view under its name in lowercase, as titles are.
void draw_demo(qubix::Canvas &canvas, const qubix::Context &context, const Demo &demo) {
    if (!demo.view) return demo.render(canvas, context);
    qubix::Ui frame(canvas, context);
    std::array<char, 32> title;
    size_t length = std::min(demo.info.name.size(), title.size());
    std::transform(demo.info.name.begin(), demo.info.name.begin() + static_cast<std::ptrdiff_t>(length), title.begin(),
                   [](char letter) { return static_cast<char>(std::tolower(static_cast<unsigned char>(letter))); });
    frame.title({title.data(), length});
    demo.view(frame);
}

void draw_rows(qubix::Canvas &canvas, int top, int rows, const std::vector<int> &indexes, int selected) {
    int first = std::max(0, selected + 1 - rows);
    for (int position = first; position < std::min(first + rows, static_cast<int>(indexes.size())); position++) {
        qubix::Rect rect{4, top + (position - first) * row_height, 312, row_height};
        canvas.list_item(rect, qubix::none, all_demos()[indexes[position]]->info.name, position == selected);
    }
}

} // namespace

void Catalogue::open_demo(int index, View from) {
    open_ = index;
    open_from_ = from;
    guide_ = false;
    view_ = View::demo;
}

void Catalogue::start_search() {
    search_from_ = view_;
    query_.clear();
    found_ = 0;
    view_ = View::search;
}

bool Catalogue::grid_key(const qubix::Key &key) {
    if (auto to = ui::direction(key)) category_ = ui::turn_page(category_, *to, category_count);
    else if (qubix::is(key, QUBIX_KEY_ENTER)) view_ = View::list;
    else if (qubix::is(key, QUBIX_KEY_SPACE)) start_search();
    else if (qubix::is(key, QUBIX_KEY_ESC)) return true;
    return false;
}

void Catalogue::list_key(const qubix::Key &key) {
    auto listed = in_category(category_);
    int &selected = rows_[category_];
    if (auto to = ui::direction(key)) {
        if (*to == ui::Direction::up) selected = std::max(0, selected - 1);
        if (*to == ui::Direction::down && selected + 1 < static_cast<int>(listed.size())) selected++;
    } else if (qubix::is(key, QUBIX_KEY_ENTER)) {
        if (!listed.empty()) open_demo(listed[selected], View::list);
    } else if (qubix::is(key, QUBIX_KEY_SPACE)) {
        start_search();
    } else if (qubix::is(key, QUBIX_KEY_ESC)) {
        view_ = View::grid;
    }
}

void Catalogue::search_key(const qubix::Key &key) {
    auto found = search(query_);
    if (qubix::is_character(key)) {
        if (!key.ctrl && !key.alt && query_.size() < 24) query_.push_back(static_cast<char>(key.character)), found_ = 0;
    } else if (qubix::is(key, QUBIX_KEY_SPACE)) {
        if (query_.size() < 24) query_.push_back(' ');
    } else if (qubix::is(key, QUBIX_KEY_BACKSPACE)) {
        if (!query_.empty()) query_.pop_back();
        found_ = 0;
    } else if (qubix::is(key, QUBIX_KEY_UP)) {
        found_ = std::max(0, found_ - 1);
    } else if (qubix::is(key, QUBIX_KEY_DOWN)) {
        if (found_ + 1 < static_cast<int>(found.size())) found_++;
    } else if (qubix::is(key, QUBIX_KEY_ENTER)) {
        if (!found.empty()) open_demo(found[found_], View::search);
    } else if (qubix::is(key, QUBIX_KEY_ESC)) {
        view_ = search_from_;
    }
}

void Catalogue::demo_key(const qubix::Key &key) {
    const Demo &demo = *all_demos()[open_];
    if (key.down && qubix::is(key, QUBIX_KEY_HELP)) guide_ = !guide_;
    else if (guide_) {
        if (key.down && qubix::is(key, QUBIX_KEY_ESC)) guide_ = false;
    } else if (demo.handle_key(key) == Reply::leave) {
        view_ = open_from_;
    }
}

bool Catalogue::handle_key(const qubix::Key &key) {
    // A demo sees releases too, for keys that are held.
    if (view_ == View::demo) {
        demo_key(key);
        return false;
    }
    if (!key.down) return false;
    switch (view_) {
    case View::grid: return grid_key(key);
    case View::list: list_key(key); break;
    case View::search: search_key(key); break;
    case View::demo: break;
    }
    return false;
}

int32_t Catalogue::tick_interval() const {
    // Only an open demo that is animating asks for time. A closed or paused one never does.
    if (view_ != View::demo || guide_) return -1;
    const Demo &demo = *all_demos()[open_];
    return demo.tick_interval ? demo.tick_interval() : -1;
}

void Catalogue::tick(uint32_t elapsed_ms) {
    const Demo &demo = *all_demos()[open_];
    if (demo.tick) demo.tick(elapsed_ms);
}

void Catalogue::render_grid(qubix::Canvas &canvas, const qubix::Context &context) const {
    (void)context;
    int page = category_ / ui::per_page;
    for (int slot = 0; slot < ui::per_page; slot++) {
        auto category = static_cast<Category>(page * ui::per_page + slot);
        canvas.tile(ui::tile_rect(slot), icon(category), title(category), page * ui::per_page + slot == category_);
    }
    canvas.title_bar(page == 0 ? "catalogue" : "components");
    static constexpr qubix::Hint hints[] = {{"ent", "open"}, {"fxzc", "move"}, {"spc", "find"}};
    canvas.hint_bar(hints, category_count / ui::per_page, page);
}

void Catalogue::render_list(qubix::Canvas &canvas, const qubix::Context &context) const {
    auto listed = in_category(category_);
    draw_rows(canvas, 22, list_rows, listed, rows_[category_]);
    if (listed.empty()) ui::paragraph(canvas, 30, "No examples here yet. Add one in src/demos and list it in src/demos.cpp.", context.theme->text);
    canvas.title_bar(ui::lower(title(static_cast<Category>(category_))));
    static constexpr qubix::Hint hints[] = {{"f/x", "move"}, {"ent", "open"}, {"spc", "find"}, {"esc", "back"}};
    canvas.hint_bar(hints);
}

void Catalogue::render_search(qubix::Canvas &canvas, const qubix::Context &context) const {
    canvas.text_field({4, 22, 312, 23}, "~$", query_);
    auto found = search(query_);
    draw_rows(canvas, 48, search_rows, found, found_);
    if (found.empty()) canvas.text(12, 58, "no example has this in its name", context.theme->text);
    canvas.title_bar("find");
    static constexpr qubix::Hint hints[] = {{"ent", "open"}, {"esc", "back"}};
    canvas.hint_bar(hints);
}

void Catalogue::render_guide(qubix::Canvas &canvas, const qubix::Context &context) const {
    const Demo &demo = *all_demos()[open_];
    const qubix::Theme &theme = *context.theme;
    int y = ui::paragraph(canvas, 26, demo.info.use, theme.name);
    y = ui::paragraph(canvas, y + 4, demo.info.keys, theme.text);
    ui::paragraph(canvas, y + 4, demo.info.result, theme.text);
    char source[64];
    int length = std::snprintf(source, sizeof source, "src/demos/%.*s.cpp", static_cast<int>(demo.file.size()), demo.file.data());
    canvas.text(ui::left, 138, std::string_view(source, static_cast<size_t>(length)), theme.highlight);
    canvas.title_bar(ui::lower(demo.info.name));
    static constexpr qubix::Hint hints[] = {{"fn+h", "demo"}, {"esc", "back"}};
    canvas.hint_bar(hints);
}

void Catalogue::render(qubix::Canvas &canvas, const qubix::Context &context) const {
    canvas.background();
    switch (view_) {
    case View::grid: render_grid(canvas, context); break;
    case View::list: render_list(canvas, context); break;
    case View::search: render_search(canvas, context); break;
    case View::demo:
        if (guide_) render_guide(canvas, context);
        else draw_demo(canvas, context, *all_demos()[open_]);
        break;
    }
}
