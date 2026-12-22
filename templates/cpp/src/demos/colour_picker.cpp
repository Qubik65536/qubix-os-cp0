// Colour picker: chooses a colour role, never a literal colour.
#include "../demo.hpp"
#include "../control.hpp"

#include <string_view>

namespace colour_picker {
namespace {
using control::Control;
using qubix::Role;
using qubix::Space;

enum class State { normal, contrast, disabled };
constexpr std::string_view states[] = {"Normal", "Contrast", "Disabled"};
constexpr Role roles[] = {Role::main, Role::highlight, Role::icon, Role::name};
constexpr std::string_view role_names[] = {"main", "highlight", "icon", "name"};
constexpr std::string_view sample = "Aa";

/// A role's colour, framed when it is the chosen one. Contrast shows text in the background
/// colour on it; otherwise an empty box of the same size keeps every swatch one size.
qubix::Element swatch(qubix::Ui &ui, Role role, bool contrast, bool chosen) {
    auto inside = contrast ? ui.text(sample).color(Role::background) : ui.box().size(qubix::text_width(sample), qubix::line_height());
    auto frame = ui.row().padding(Space::tiny).child(ui.row().padding_x(Space::large).padding_y(Space::medium).background(role).child(inside));
    return chosen ? frame.border(Role::name) : frame;
}

struct ColourPicker {
    Control<State> control{states};
    qubix::TabsState chosen;

    Reply handle_key(const qubix::Key &key) {
        if (auto reply = control.handle_key(key)) return *reply;
        if (control::step(key) == 0 || control.refused()) return Reply::stay;
        chosen.handle_key(key, std::size(roles));
        control.result = role_names[chosen.selected];
        return Reply::stay;
    }

    void view(qubix::Ui &ui) const {
        auto swatches = ui.row().gap(Space::small);
        for (size_t index = 0; index < std::size(roles); index++)
            swatches.child(swatch(ui, roles[index], control.state() == State::contrast, index == chosen.selected));
        control.view(ui, {{"Z/C", "Choose"}}, ui.column().gap(Space::medium).disabled(control.disabled()).children(
            swatches,
            ui.text(role_names[chosen.selected]).color(Role::name)));
    }
};

constexpr std::string_view api[] = {"Role", "TabsState"};
constexpr std::string_view terms[] = {"color picker", "colour role", "accent", "swatch"};
} // namespace

extern constexpr Demo demo = Demo::of<ColourPicker>({
    .info = {
        .name = "Colour Picker",
        .category = Category::fields,
        .kind = Kind::recipe,
        .api = api,
        .terms = terms,
        .use = "Let someone pick a theme colour by its role name.",
        .keys = "Z/C chooses a role.",
        .result = "The role name names the choice, so it survives a theme change.",
    },
    .file = "colour_picker",
});

} // namespace colour_picker
