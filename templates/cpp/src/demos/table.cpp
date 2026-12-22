// Table: rows and aligned columns, sortable without losing alignment.
#include "../demo.hpp"
#include "../control.hpp"

#include <array>
#include <cstdint>
#include <optional>
#include <span>
#include <string_view>

namespace table {
namespace {
using control::Control;
using qubix::Justify;

enum class State { normal, by_peak, disabled };
constexpr std::string_view states[] = {"Normal", "By Peak", "Disabled"};

struct Row {
    std::string_view track;
    int32_t peak, average;
};
constexpr Row by_name[] = {
    {"Bass", -8, -18},
    {"Drum", -4, -12},
    {"Lead", -6, -15},
};
constexpr Row by_peak[] = {by_name[1], by_name[2], by_name[0]};

/// Numbers line up on the right.
constexpr qubix::TableColumn columns[] = {
    {.title = "Track"},
    {.title = "Peak", .alignment = Justify::end},
    {.title = "Average", .alignment = Justify::end},
};

struct Table {
    Control<State> control{states};
    size_t selected = 0;

    Reply handle_key(const qubix::Key &key) {
        if (auto reply = control.handle_key(key)) return *reply;
        if (control::row_step(key) == 0 || control.refused()) return Reply::stay;
        selected = control::cycle_rows(selected, std::size(by_name), key);
        return Reply::stay;
    }

    void view(qubix::Ui &ui) const {
        std::span<const Row> sorted = control.state() == State::by_peak ? by_peak : by_name;
        std::array<std::string_view, std::size(by_name) * std::size(columns)> cells;
        for (size_t index = 0; index < sorted.size(); index++) {
            const Row &row = sorted[index];
            cells[index * 3] = row.track;
            cells[index * 3 + 1] = ui.print("{}", row.peak);
            cells[index * 3 + 2] = ui.print("{}", row.average);
        }
        control.view(ui, {{"F/X", "Row"}}, ui.table(columns, cells, {
            .selected = control.disabled() ? std::nullopt : std::optional(selected),
            .compact = true,
            .disabled = control.disabled(),
        }).fill_width());
    }
};

constexpr std::string_view api[] = {"ui.table", "TableColumn"};
constexpr std::string_view terms[] = {"columns", "grid", "sort", "levels"};
} // namespace

extern constexpr Demo demo = Demo::of<Table>({
    .info = {
        .name = "Table",
        .category = Category::data,
        .kind = Kind::component,
        .api = api,
        .terms = terms,
        .use = "Show rows with several values each, such as track levels.",
        .keys = "F/X selects a row.",
        .result = "Numbers align on the right in both orders.",
    },
    .file = "table",
});

} // namespace table
