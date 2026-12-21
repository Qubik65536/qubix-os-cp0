// Popover: a short explanation next to what has the focus.
#include "../demo.hpp"
#include "../control.hpp"

#include <string_view>

namespace popover {
namespace {
using control::Control;
using qubix::Role;

enum class State { normal, extended, disabled };
constexpr std::string_view states[] = {"Normal", "Extended", "Disabled"};
constexpr std::string_view rows[] = {"Screen timeout", "Key sounds", "Theme"};
/// Short enough for the popover: 16 characters of the small font.
constexpr std::string_view help[] = {"Dims the screen", "Click per key", "Screen colours"};

struct Popover {
    Control<State> control{states};
    size_t focus = 0;
    bool open = false;

    Reply handle_key(const qubix::Key &key) {
        if (!key.down) return Reply::stay;
        if (qubix::is(key, QUBIX_KEY_ESC)) {
            // Close the hint before leaving the page.
            if (!open) return Reply::leave;
            open = false;
            return Reply::stay;
        }
        if (auto reply = control.handle_key(key)) return *reply;
        if (!control::acts_on_rows(key) || control.refused()) return Reply::stay;
        focus = control::cycle_rows(focus, std::size(rows), key);
        if (qubix::is(key, QUBIX_KEY_ENTER)) open = !open;
        return Reply::stay;
    }

    void view(qubix::Ui &ui) const {
        auto list = ui.column().grow().disabled(control.disabled());
        auto focused = list;
        for (size_t index = 0; index < std::size(rows); index++) {
            auto shown = ui.list_row({.label = rows[index]}, index == focus);
            if (index == focus) focused = shown;
            list.child(shown);
        }
        // The rows take half the width, so the popover has room beside them.
        control.view(ui, {
            {"f/x", "move"},
            {"ent", "explain"},
        }, ui.row().fill_width().children(list, ui.spacer()));
        if (open) ui.popover(focused, ui.column().font(qubix::Font::small).children(
            ui.text(help[focus]),
            control.state() == State::extended ? ui.text("Fn+H for more").color(Role::text) : qubix::Element()));
    }
};

constexpr std::string_view api[] = {"ui.popover", "ui.listRow"};
constexpr std::string_view terms[] = {"tooltip", "hint", "explain", "help"};
} // namespace

extern constexpr Demo demo = Demo::of<Popover>({
    .info = {
        .name = "Popover",
        .category = Category::views,
        .kind = Kind::component,
        .api = api,
        .terms = terms,
        .use = "A short explanation of one setting, next to it.",
        .keys = "F/X moves, Enter shows or hides the hint.",
        .result = "Esc closes the hint, then leaves.",
    },
    .file = "popover",
});

} // namespace popover
