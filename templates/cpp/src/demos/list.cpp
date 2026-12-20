// List: the full Search screen. Type to filter, move with Fn and the arrows, open with Enter.
#include "../demo.hpp"
#include "../ui.hpp"

#include <cstdio>
#include <string>
#include <string_view>
#include <vector>

namespace list {
namespace {
constexpr std::string_view names[] = {"settings", "files", "terminal", "network", "ssh", "keyboard", "gps", "messages", "listener", "nfc"};
constexpr int rows = 4;

std::string query;
int selected = 0;
std::string_view opened;

bool contains(std::string_view name, std::string_view part, bool at_start) {
    size_t at = name.find(part);
    return at_start ? at == 0 : at != std::string_view::npos;
}

/// The names that contain the query. Names that start with it come first.
std::vector<std::string_view> matches() {
    std::vector<std::string_view> found;
    for (bool first : {true, false})
        for (std::string_view name : names)
            if (first ? contains(name, query, true) : (contains(name, query, false) && !contains(name, query, true))) found.push_back(name);
    return found;
}

Reply handle_key(const qubix::Key &key) {
    if (!key.down) return Reply::stay;
    if (!opened.empty()) {
        if (qubix::is(key, QUBIX_KEY_ESC)) opened = {};
        return Reply::stay;
    }
    auto found = matches();
    if (qubix::is_character(key)) {
        if (query.size() < 24 && !key.ctrl && !key.alt) query.push_back(static_cast<char>(key.character)), selected = 0;
    } else if (qubix::is(key, QUBIX_KEY_ESC)) {
        return Reply::leave;
    } else if (qubix::is(key, QUBIX_KEY_BACKSPACE)) {
        if (!query.empty()) query.pop_back();
        selected = 0;
    } else if (qubix::is(key, QUBIX_KEY_UP)) {
        selected = selected > 0 ? selected - 1 : 0;
    } else if (qubix::is(key, QUBIX_KEY_DOWN)) {
        if (selected + 1 < static_cast<int>(found.size())) selected++;
    } else if (qubix::is(key, QUBIX_KEY_ENTER) && !found.empty()) {
        opened = found[selected];
    }
    return Reply::stay;
}

void render(qubix::Canvas &canvas, const qubix::Context &context) {
    const qubix::Theme &theme = *context.theme;
    if (!opened.empty()) {
        canvas.title_bar(opened);
        ui::paragraph(canvas, 40, "A placeholder. Esc returns with the query and the selection kept.", theme.name);
        static constexpr qubix::Hint back[] = {{"esc", "back"}};
        canvas.hint_bar(back);
        return;
    }
    canvas.text_field({4, 22, 312, 23}, "~$", query);
    auto found = matches();
    int first = selected + 1 > rows ? selected + 1 - rows : 0;
    for (int position = first; position < first + rows && position < static_cast<int>(found.size()); position++)
        canvas.list_item({4, 48 + (position - first) * 26, 312, 26}, qubix::none, found[position], position == selected);
    if (found.empty()) canvas.text(12, 58, "no app has this in its name", theme.text);
    canvas.title_bar("find");
    static constexpr qubix::Hint hints[] = {{"ent", "open"}, {"fn+f/x", "move"}, {"esc", "back"}};
    canvas.hint_bar(hints);
}

constexpr std::string_view terms[] = {"drawListItem", "drawTextField", "search", "filter"};
} // namespace

extern constexpr Demo demo{
    .info = {
        .name = "List",
        .category = Category::widgets,
        .terms = terms,
        .use = "A long list that you narrow down by typing, like Search.",
        .keys = "Type to filter. Fn+F and Fn+X move, because plain letters type. Enter opens.",
        .result = "Names that start with the text come first. The fifth match scrolls into view.",
    },
    .file = "list",
    .handle_key = handle_key,
    .render = render,
};

} // namespace list
