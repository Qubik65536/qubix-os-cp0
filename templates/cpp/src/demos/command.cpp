// Command: find an action by typing part of its name.
#include "../demo.hpp"
#include "../control.hpp"

#include <format>
#include <string>
#include <string_view>

namespace command {
namespace {
using control::Control;

enum class State { normal, no_matches, disabled };
constexpr std::string_view states[] = {"Normal", "No matches", "Disabled"};
constexpr std::string_view commands[] = {"Open Editor", "Open Files", "Open Terminal"};

struct Command {
    Control<State> control{states};
    /// What was typed, in each state. The demo shows a search; the letters stay free.
    qubix::Field query{24};
    qubix::Field nothing{24};
    qubix::TabsState focus;
    /// The result line, such as "Ran Open Terminal".
    std::string printed;

    Command() {
        query.set_text("open");
        nothing.set_text("xyz");
    }

    Reply handle_key(const qubix::Key &key) {
        if (auto reply = control.handle_key(key)) return *reply;
        if (!control::acts(key) || control.refused()) return Reply::stay;
        if (control.state() == State::no_matches) {
            control.result = "Nothing to run";
            return Reply::stay;
        }
        focus.handle_key(key, std::size(commands));
        if (qubix::is(key, QUBIX_KEY_ENTER)) {
            printed = std::format("Ran {}", commands[focus.selected]);
            control.result = printed;
        } else {
            control.result = {};
        }
        return Reply::stay;
    }

    void view(qubix::Ui &ui) const {
        bool empty = control.state() == State::no_matches;
        control.view(ui, {
            {"z/c", "move"},
            {"ent", "run"},
        }, ui.column().fill_width().gap(qubix::px(qubix::screen_gap)).disabled(control.disabled()).children(
            ui.input(empty ? nothing : query, ">"),
            empty ? ui.empty_state("No command matches xyz.", {.detail = "Backspace widens the search."}) : ui.menu(focus, commands)));
    }
};

constexpr std::string_view api[] = {"TextField", "ui.input", "ui.menu", "ui.emptyState"};
constexpr std::string_view terms[] = {"command palette", "quick action", "run"};
} // namespace

extern constexpr Demo demo = Demo::of<Command>({
    .info = {
        .name = "Command",
        .category = Category::navigation,
        .kind = Kind::recipe,
        .api = api,
        .terms = terms,
        .use = "Reach any action by name, without menus.",
        .keys = "Z/C moves, Enter runs.",
        .result = "With no match, a hint says how to widen the search.",
    },
    .file = "command",
});

} // namespace command
