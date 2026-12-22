// Toolbar: a row of actions. Z/C moves, Enter applies, and active styles stay marked.
#include "../demo.hpp"
#include "../control.hpp"

#include <array>
#include <string_view>

namespace toolbar {
namespace {
using control::Control;
using qubix::Role;
using qubix::Space;

enum class State { normal, compact, disabled };
constexpr std::string_view states[] = {"Normal", "Compact", "Disabled"};
constexpr std::string_view tools[] = {"Bold", "Italic", "Code"};

/// A tool: filled while its style applies, framed while it has the focus, so both show at once.
/// Disabled, it is filled as none applies, as a disabled switch is.
qubix::Element tool(qubix::Ui &ui, std::string_view label, bool active, bool focused, bool disabled) {
    auto box = ui.row().height(qubix::row_height).alignment(qubix::Align::center).padding_x(Space::large).disabled(disabled)
                   .background(active && !disabled ? Role::main : Role::tile)
                   .color(active ? Role::text_on_main : Role::name)
                   .child(ui.text(label));
    return focused ? box.border(Role::highlight) : box;
}

struct Toolbar {
    Control<State> control{states};
    qubix::TabsState focus;
    std::array<bool, std::size(tools)> active{};

    Reply handle_key(const qubix::Key &key) {
        if (auto reply = control.handle_key(key)) return *reply;
        if (!control::acts(key) || control.refused()) return Reply::stay;
        focus.handle_key(key, std::size(tools));
        if (qubix::is(key, QUBIX_KEY_ENTER)) {
            bool &on = active[focus.selected];
            on = !on;
            control.result = on ? "Style Applied" : "Style Removed";
        }
        return Reply::stay;
    }

    void view(qubix::Ui &ui) const {
        auto row = ui.row().gap(Space::small);
        for (size_t index = 0; index < std::size(tools); index++) {
            std::string_view label = control.state() == State::compact ? tools[index].substr(0, 1) : tools[index];
            row.child(tool(ui, label, active[index], index == focus.selected, control.disabled()));
        }
        control.view(ui, {
            {"Z/C", "Move"},
            {"Ent", "Apply"},
        }, row);
    }
};

constexpr std::string_view api[] = {"TabsState"};
constexpr std::string_view terms[] = {"formatting", "tools", "bold"};
} // namespace

extern constexpr Demo demo = Demo::of<Toolbar>({
    .info = {
        .name = "Toolbar",
        .category = Category::actions,
        .kind = Kind::recipe,
        .api = api,
        .terms = terms,
        .use = "Offer several actions side by side, such as text styles in Editor.",
        .keys = "Z/C moves, Enter applies or removes.",
        .result = "Applied styles stay filled while the focus moves on.",
    },
    .file = "toolbar",
});

} // namespace toolbar
