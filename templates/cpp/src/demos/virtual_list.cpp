// Virtual list: a thousand rows, of which only those in view are made, with a list window.
#include "../demo.hpp"
#include "../control.hpp"
#include "../ui.hpp"

#include <array>
#include <cstddef>
#include <span>
#include <string_view>

namespace virtual_list {
namespace {
using control::Control;

enum class State { normal, jump_100, disabled };
constexpr std::string_view states[] = {"Normal", "Jump 100", "Disabled"};
constexpr size_t total = 1000;
/// The rows in view, as compact rows under the states and above the result.
constexpr size_t rows = 4;

struct VirtualList {
    Control<State> control{states};
    qubix::ListState list{.rows = rows};

    /// F/X move a row and Z/C a page, or 100 rows in Jump 100; Enter jumps to the other end.
    Reply handle_key(const qubix::Key &key) {
        if (auto reply = control.handle_key(key)) return *reply;
        std::ptrdiff_t page = control.state() == State::jump_100 ? 100 : rows;
        std::ptrdiff_t steps = control::row_step(key) + control::step(key) * page;
        if ((steps == 0 && !qubix::is(key, QUBIX_KEY_ENTER)) || control.refused()) return Reply::stay;
        if (qubix::is(key, QUBIX_KEY_ENTER)) {
            list.selected = list.selected == total - 1 ? 0 : total - 1;
        } else {
            ui::move_by(list, steps, total);
        }
        list.clamp(total);
        return Reply::stay;
    }

    void view(qubix::Ui &ui) const {
        // Only the rows in view are made; the others never exist.
        size_t first = list.first(total);
        std::array<std::string_view, rows> labels;
        for (size_t index = 0; index < rows; index++) labels[index] = ui.print("event {:04}", first + index + 1);
        control.view(ui, {
            {"f/x", "row"},
            {"z/c", "page"},
            {"ent", "end"},
        }, ui.column().fill_width().children(
            ui.list_window(list, labels, total, {.scroll_bar = true, .compact = true, .disabled = control.disabled()}),
            ui.textf("rows {} to {} of {}", first + 1, first + rows, total).font(qubix::Font::small)));
    }
};

constexpr std::string_view api[] = {"ui.listWindow", "ListState", "ListState.moveBy"};
constexpr std::string_view terms[] = {"long list", "lazy", "thousand rows", "performance"};
} // namespace

extern constexpr Demo demo = Demo::of<VirtualList>({
    .info = {
        .name = "Virtual list",
        .category = Category::data,
        .kind = Kind::component,
        .api = api,
        .terms = terms,
        .use = "A long list, made only where shown.",
        .keys = "F/X move a row, Z/C a page. Enter jumps to the end.",
        .result = "Four rows are made at any place. The bar shows where.",
    },
    .file = "virtual_list",
});

} // namespace virtual_list
