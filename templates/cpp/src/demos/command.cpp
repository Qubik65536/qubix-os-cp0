// Command: find an action by typing part of its name, and run the one selected.
#include "../demo.hpp"
#include "../control.hpp"
#include "../ui.hpp"

#include <algorithm>
#include <array>
#include <format>
#include <span>
#include <string>
#include <string_view>

namespace command {
namespace {
using control::Control;

enum class State { normal, disabled };
constexpr std::string_view states[] = {"Normal", "Disabled"};
constexpr std::string_view commands[] = {"Open Editor", "Open Files", "Open Terminal"};
using Matches = std::array<std::string_view, std::size(commands)>;

/// The commands whose name contains the query, whatever the case of its letters.
std::span<const std::string_view> matching(std::string_view query, Matches &found) {
    size_t count = 0;
    for (std::string_view command : commands) {
        if (ui::find_ignore_case(command, query) == std::string_view::npos) continue;
        found[count++] = command;
    }
    return std::span(found).first(count);
}

struct Command {
    Control<State> control{states};
    /// Letters type here, so only the arrows move through the matches.
    qubix::Field query{24};
    qubix::TabsState focus{.vertical = true};
    /// The result line, such as "Ran Open Terminal".
    std::string printed;

    /// The field gets every key first, releases too, as Pinyin needs. A changed query starts
    /// again at the first match.
    Reply handle_key(const qubix::Key &key) {
        if (!control.disabled()) switch (query.key(key)) {
            case qubix::FieldOutcome::changed:
                focus.selected = 0;
                control.result = {};
                return Reply::stay;
            case qubix::FieldOutcome::used: return Reply::stay;
            case qubix::FieldOutcome::ignored: break;
            }
        if (auto reply = control.handle_key(key)) return *reply;
        auto to = ui::arrow(key);
        if (!qubix::is(key, QUBIX_KEY_ENTER) && !to) return Reply::stay;
        if (control.refused()) return Reply::stay;
        Matches buffer;
        auto found = matching(query.text(), buffer);
        if (found.empty()) {
            control.result = "Nothing to Run";
            return Reply::stay;
        }
        if (to == ui::Direction::up && focus.selected > 0) focus.selected--;
        if (to == ui::Direction::down) focus.selected = std::min(focus.selected + 1, found.size() - 1);
        if (qubix::is(key, QUBIX_KEY_ENTER)) {
            printed = std::format("Ran {}", found[focus.selected]);
            control.result = printed;
        } else {
            control.result = {};
        }
        return Reply::stay;
    }

    void view(qubix::Ui &ui) const {
        static constexpr qubix::Hint hints[] = {
            {"Fn+F/X", "Move"},
            {"Ent", "Run"},
        };
        Matches buffer;
        auto found = matching(query.text(), buffer);
        control.view(ui, found.empty() ? std::span<const qubix::Hint>() : std::span<const qubix::Hint>(hints),
                     ui.column().fill_width().gap(qubix::px(qubix::screen_gap)).disabled(control.disabled()).children(
                         ui.input(query, ">"),
                         found.empty() ? ui.empty_state("No command matches.", {.detail = "Backspace widens the search."}) : ui.menu(focus, found)));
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
        .use = "Reach any action by its name.",
        .keys = "Type to filter. Fn+F/X moves, Enter runs.",
        .result = "Type xyz for none; Backspace brings matches back.",
    },
    .file = "command",
});

} // namespace command
