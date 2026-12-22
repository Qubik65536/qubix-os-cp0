// Menu: the actions for one item. F/X moves, Enter picks.
#include "../demo.hpp"
#include "../control.hpp"

#include <format>
#include <span>
#include <string>
#include <string_view>

namespace menu {
namespace {
using control::Control;
using qubix::Role;
using qubix::Space;

enum class State { normal, compact, disabled };
constexpr std::string_view states[] = {"Normal", "Compact", "Disabled"};
constexpr std::string_view long_names[] = {"Open File", "Edit Label", "Move File"};
constexpr std::string_view short_names[] = {"View", "Edit", "Move"};

struct Menu {
    Control<State> control{states};
    qubix::TabsState focus{.vertical = true};
    /// The result line, such as "Picked Edit Label".
    std::string printed;

    std::span<const std::string_view> actions() const {
        if (control.state() == State::compact) return short_names;
        return long_names;
    }

    Reply handle_key(const qubix::Key &key) {
        if (auto reply = control.handle_key(key)) return *reply;
        if (!control::acts_on_rows(key) || control.refused()) return Reply::stay;
        focus.handle_key(key, std::size(long_names));
        if (qubix::is(key, QUBIX_KEY_ENTER)) {
            printed = std::format("Picked {}", actions()[focus.selected]);
            control.result = printed;
        } else {
            control.result = {};
        }
        return Reply::stay;
    }

    void view(qubix::Ui &ui) const {
        control.view(ui, {
            {"F/X", "Move"},
            {"Ent", "Pick"},
        }, ui.row().fill_width().gap(Space::large).alignment(qubix::Align::start).children(
            // The item the actions apply to, level with the first of them.
            ui.row().height(qubix::compact_height).alignment(qubix::Align::center).child(ui.text("notes.txt").color(Role::name)),
            ui.menu(focus, actions()).grow().disabled(control.disabled())));
    }
};

constexpr std::string_view api[] = {"ui.menu", "TabsState"};
constexpr std::string_view terms[] = {"actions", "context menu", "app menu"};
} // namespace

extern constexpr Demo demo = Demo::of<Menu>({
    .info = {
        .name = "Menu",
        .category = Category::navigation,
        .kind = Kind::component,
        .api = api,
        .terms = terms,
        .use = "Show the actions for one item, such as a file.",
        .keys = "F/X moves, Enter picks.",
        .result = "The action applies to the item named beside the menu.",
    },
    .file = "menu",
});

} // namespace menu
