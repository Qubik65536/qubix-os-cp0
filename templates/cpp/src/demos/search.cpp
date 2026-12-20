// Search: an inventory you narrow by typing, with counts and an empty state.
#include "../demo.hpp"
#include "../ui.hpp"

#include <algorithm>
#include <cctype>
#include <string>
#include <string_view>
#include <vector>

namespace search {
namespace {
struct Item {
    std::string_view name;
    unsigned count;
};
constexpr Item items[] = {{"M3 screw", 120}, {"M3 nut", 80}, {"M3 washer", 64}, {"LoRa antenna", 2}, {"USB-C cable", 3}, {"SD card", 5}};
constexpr int rows = 4;
constexpr size_t most = 20;

std::string query;
int selected = 0;

bool contains(std::string_view text, std::string_view part) {
    auto equal = [](char a, char b) { return std::tolower(static_cast<unsigned char>(a)) == std::tolower(static_cast<unsigned char>(b)); };
    return std::search(text.begin(), text.end(), part.begin(), part.end(), equal) != text.end() || part.empty();
}

std::vector<Item> matches() {
    std::vector<Item> found;
    for (const Item &item : items)
        if (contains(item.name, query)) found.push_back(item);
    return found;
}

Reply handle_key(const qubix::Key &key) {
    if (!key.down) return Reply::stay;
    auto found = matches();
    if (qubix::is_character(key)) {
        if (query.size() < most && !key.ctrl) {
            query.push_back(static_cast<char>(key.character));
            selected = 0;
        }
        return Reply::stay;
    }
    switch (key.named) {
    case QUBIX_KEY_ESC: return Reply::leave;
    case QUBIX_KEY_SPACE:
        if (query.size() < most) query.push_back(' ');
        selected = 0;
        break;
    case QUBIX_KEY_BACKSPACE:
        if (!query.empty()) query.pop_back();
        selected = 0;
        break;
    case QUBIX_KEY_UP: selected = std::max(selected - 1, 0); break;
    case QUBIX_KEY_DOWN:
        if (selected + 1 < static_cast<int>(found.size())) selected++;
        break;
    default: break;
    }
    return Reply::stay;
}

void render(qubix::Canvas &canvas, const qubix::Context &context) {
    const qubix::Theme &theme = *context.theme;
    canvas.text_field({4, 22, 312, 23}, "~$", query);
    auto found = matches();
    int first = std::max(selected + 1 - rows, 0);
    for (int position = first; position < std::min(first + rows, static_cast<int>(found.size())); position++) {
        qubix::Rect rect{4, 48 + (position - first) * 26, 312, 26};
        canvas.list_item(rect, qubix::none, found[position].name, position == selected);
        bool filled = position == selected && theme.selected_fill;
        canvas.text_right(304, rect.y + 9, ui::format("%u", found[position].count), filled ? theme.text_on_main : theme.name);
    }
    if (found.empty()) canvas.text(12, 58, "nothing in stock by that name", theme.text);
    canvas.title_bar("stock");
    static constexpr qubix::Hint hints[] = {{"fn+f/x", "move"}, {"bksp", "delete"}, {"esc", "back"}};
    canvas.hint_bar(hints);
}

constexpr std::string_view terms[] = {"filter", "inventory", "stock", "find"};
} // namespace

extern constexpr Demo demo{
    .info = {
        .name = "Search",
        .category = Category::recipes,
        .terms = terms,
        .use = "Text entry, a list and an empty state together: find a part in stock.",
        .keys = "Type m3, then lora, then zz. Fn+F/X moves through matches.",
        .result = "Counts stay aligned on the right. No match says so in plain words.",
    },
    .file = "search",
    .handle_key = handle_key,
    .render = render,
};

} // namespace search
