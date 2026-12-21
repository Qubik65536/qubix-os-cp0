// Virtual list: a thousand rows, of which only the visible ones are drawn.
#include "../demo.hpp"
#include "../control.hpp"

#include <string_view>

namespace virtual_list {
namespace {
using control::Control;

enum class State { normal, jump_100, disabled };
constexpr std::string_view states[] = {"Normal", "Jump 100", "Disabled"};
constexpr size_t total = 1000;

struct VirtualList {
    Control<State> control{states};
    qubix::ListState list{.rows = 4};

    Reply handle_key(const qubix::Key &key) {
        if (auto reply = control.handle_key(key)) return *reply;
        if (control::step(key) == 0 || control.refused()) return Reply::stay;
        int amount = control.state() == State::jump_100 ? 100 : 1;
        list.selected = static_cast<size_t>(control::adjust(static_cast<int>(list.selected), amount, 0, total - 1, key));
        return Reply::stay;
    }

    void view(qubix::Ui &ui) const {
        // Only the rows in view are made; the others never exist.
        size_t first = list.first(total);
        auto rows = ui.column();
        for (size_t index = first; index < first + list.rows; index++) {
            auto label = ui.print("event {:04}", index + 1);
            rows.child(ui.list_row({.label = label}, index == list.selected && !control.disabled()).height(qubix::compact_height));
        }
        control.view(ui, {{"z/c", "row"}}, ui.column().fill_width().disabled(control.disabled()).children(
            rows,
            ui.textf("drew {} of {} rows", list.rows, total).font(qubix::Font::small)));
    }
};

constexpr std::string_view api[] = {"ListState", "ui.listRow"};
constexpr std::string_view terms[] = {"long list", "lazy", "thousand rows", "performance"};
} // namespace

extern constexpr Demo demo = Demo::of<VirtualList>({
    .info = {
        .name = "Virtual list",
        .category = Category::data,
        .kind = Kind::recipe,
        .api = api,
        .terms = terms,
        .use = "A very long list, such as a log, drawn only where it shows.",
        .keys = "Z/C moves a row.",
        .result = "Four rows are drawn at any position, from the first to 1000.",
    },
    .file = "virtual_list",
});

} // namespace virtual_list
