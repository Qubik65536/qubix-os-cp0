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
    {"M3 Screw", 120},
    {"M3 Nut", 80},
    {"M3 Washer", 64},
    {"LoRa Antenna", 2},
    {"USB-C Cable", 3},
    {"SD Card", 5},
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
        ui.title("Stock");
        ui.hints({
            {"Fn+F/X", "Move"},
            {"Bksp", "Delete"},
            {"Esc", "Back"},
        });
        Matches buffer;
        auto found = matches(query.text(), buffer);
        // Counts sit at the right end of each row.
        std::array<qubix::ListItem, std::size(items)> rows;
        for (size_t index = 0; index < found.size(); index++) rows[index] = {.label = found[index].name, .value = ui.print("{}", found[index].count)};
        ui.add(ui.input(query, "~$"),
               !found.empty() ? ui.list(list, std::span(rows).first(found.size())) : ui.empty_state("Nothing in stock has that name."));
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
        .use = "Find a part in stock with text entry, a list and an empty state.",
        .keys = "Type m3, then lora, then zz. Fn+F/X moves through matches.",
        .result = "Counts stay aligned on the right. No match says so in plain words.",
    },
    .file = "search",
});

} // namespace search
