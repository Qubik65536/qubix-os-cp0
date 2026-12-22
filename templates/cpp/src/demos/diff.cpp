// Diff: what changed, with old and new values together.
#include "../demo.hpp"
#include "../control.hpp"

#include <array>
#include <optional>
#include <span>
#include <string_view>

namespace diff {
namespace {
using control::Control;
using qubix::Role;

enum class State { normal, inline_, disabled };
constexpr std::string_view states[] = {"Normal", "Inline", "Disabled"};
/// Each change: the setting, its old value and its new one.
constexpr std::string_view changes[][3] = {
    {"Timeout", "2 min", "5 min"},
    {"Theme", "Default", "Orange"},
    {"Sounds", "On", "Off"},
};
constexpr qubix::TableColumn joined[] = {{}, {.color = Role::name}};
constexpr qubix::TableColumn apart[] = {{}, {.color = Role::muted}, {.color = Role::highlight}};

struct Diff {
    Control<State> control{states};
    size_t selected = 0;

    Reply handle_key(const qubix::Key &key) {
        if (auto reply = control.handle_key(key)) return *reply;
        if (control::row_step(key) == 0 || control.refused()) return Reply::stay;
        selected = control::cycle_rows(selected, std::size(changes), key);
        return Reply::stay;
    }

    void view(qubix::Ui &ui) const {
        // Inline puts both values in one column, the old one first.
        bool together = control.state() == State::inline_;
        std::array<std::string_view, std::size(changes) * 3> cells;
        size_t count = 0;
        for (const auto &change : changes) {
            cells[count++] = change[0];
            if (together) {
                cells[count++] = ui.print("{} -> {}", change[1], change[2]);
            } else {
                cells[count++] = change[1];
                cells[count++] = change[2];
            }
        }
        auto columns = together ? std::span<const qubix::TableColumn>(joined) : std::span<const qubix::TableColumn>(apart);
        control.view(ui, {{"F/X", "Line"}}, ui.table(columns, std::span(cells).first(count), {
            .selected = control.disabled() ? std::nullopt : std::optional(selected),
            .disabled = control.disabled(),
        }).fill_width());
    }
};

constexpr std::string_view api[] = {"ui.table", "TableColumn"};
constexpr std::string_view terms[] = {"changes", "compare", "before after", "review"};
} // namespace

extern constexpr Demo demo = Demo::of<Diff>({
    .info = {
        .name = "Diff",
        .category = Category::data,
        .kind = Kind::recipe,
        .api = api,
        .terms = terms,
        .use = "Review changes before applying them, such as settings.",
        .keys = "F/X selects a change.",
        .result = "Old and new values stay on the same line in both layouts.",
    },
    .file = "diff",
});

} // namespace diff
