// Search: an inventory you narrow by typing, with counts and an empty state.
#include "../demo.hpp"
#include "../ui.hpp"

#include <array>
#include <cstdint>
#include <span>
#include <string_view>

namespace search {
namespace {
struct Item {
    std::string_view name;
    uint32_t count;
};
constexpr Item items[] = {
    {"M3 screw", 120},
    {"M3 nut", 80},
    {"M3 washer", 64},
    {"LoRa antenna", 2},
    {"USB-C cable", 3},
    {"SD card", 5},
};
using Matches = std::array<Item, std::size(items)>;

std::span<const Item> matches(std::string_view query, Matches &buffer) {
    size_t count = 0;
    for (const Item &item : items) {
        if (ui::find_ignore_case(item.name, query) == std::string_view::npos) continue;
        buffer[count++] = item;
    }
    return std::span(buffer).first(count);
}

struct Search {
    qubix::Field query{20};
    /// Four rows show. Letters type, so only the arrows move.
    qubix::ListState list{.rows = 4, .typing = true};

    /// The field gets every key first, releases too, as in the catalogue's search. A new query
    /// starts at the first match, and the keys the field leaves move through the matches.
    Reply handle_key(const qubix::Key &key) {
        switch (query.key(key)) {
        case qubix::FieldOutcome::changed: list.selected = 0; return Reply::stay;
        case qubix::FieldOutcome::used: return Reply::stay;
        case qubix::FieldOutcome::ignored: break;
        }
        Matches buffer;
        auto found = matches(query.text(), buffer);
        auto outcome = list.handle_key(key, found.size());
        if (outcome && outcome->kind == qubix::ListEvent::cancel) return Reply::leave;
        return Reply::stay;
    }

    void view(qubix::Ui &ui) const {
        ui.title("stock");
        ui.hints({
            {"fn+f/x", "move"},
            {"bksp", "delete"},
            {"esc", "back"},
        });
        Matches buffer;
        auto found = matches(query.text(), buffer);
        // Counts sit at the right end of each row.
        std::array<qubix::ListItem, std::size(items)> rows;
        for (size_t index = 0; index < found.size(); index++) rows[index] = {.label = found[index].name, .value = ui.print("{}", found[index].count)};
        ui.add(ui.input(query, "~$"),
               !found.empty() ? ui.list(list, std::span(rows).first(found.size())) : ui.empty_state("nothing in stock by that name"));
    }
};

constexpr std::string_view api[] = {"TextField", "ui.input", "ui.list", "ListState", "ui.emptyState"};
constexpr std::string_view terms[] = {"filter", "inventory", "stock", "find"};
} // namespace

extern constexpr Demo demo = Demo::of<Search>({
    .info = {
        .name = "Search",
        .category = Category::recipes,
        .kind = Kind::recipe,
        .api = api,
        .terms = terms,
        .use = "Text entry, a list and an empty state together: find a part in stock.",
        .keys = "Type m3, then lora, then zz. Fn+F/X moves through matches.",
        .result = "Counts stay aligned on the right. No match says so in plain words.",
    },
    .file = "search",
});

} // namespace search
