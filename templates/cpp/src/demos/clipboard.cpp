// Clipboard: copies the selection. An empty selection copies nothing.
#include "../demo.hpp"
#include "../control.hpp"

#include <format>
#include <string>
#include <string_view>

namespace clipboard {
namespace {
using control::Control;
using qubix::Role;
using qubix::Space;

enum class State { normal, no_text, disabled };
constexpr std::string_view states[] = {"Normal", "No text", "Disabled"};
constexpr std::string_view sample = "Hello Qubix";

struct Clipboard {
    Control<State> control{states};
    bool copied = false;
    /// The result line, which says how much was copied.
    std::string printed;

    Reply handle_key(const qubix::Key &key) {
        if (auto reply = control.handle_key(key)) return *reply;
        if (!qubix::is(key, QUBIX_KEY_ENTER) || control.refused()) return Reply::stay;
        if (control.state() == State::no_text) {
            control.result = "Nothing selected: nothing copied";
            return Reply::stay;
        }
        copied = true;
        printed = std::format("Copied {} characters", sample.size());
        control.result = printed;
        return Reply::stay;
    }

    void view(qubix::Ui &ui) const {
        // The sample is the selection, unless the state has none. It keeps its height either way.
        auto selection = ui.text(sample).padding_y(Space::tiny);
        if (control.state() != State::no_text) selection.background(Role::main).color(Role::text_on_main);
        control.view(ui, {{"ent", "copy"}}, ui.column().gap(Space::medium).disabled(control.disabled()).children(
            ui.row().alignment(qubix::Align::center).children(ui.text("Say "), selection, ui.text(" to your friends")),
            ui.textf("clipboard: {}", copied ? sample : "empty").color(Role::name)));
    }
};

constexpr std::string_view terms[] = {"copy", "paste", "selection"};
} // namespace

extern constexpr Demo demo = Demo::of<Clipboard>({
    .info = {
        .name = "Clipboard",
        .category = Category::actions,
        .kind = Kind::simulation,
        .api = {},
        .terms = terms,
        .use = "Copy what is selected, for pasting elsewhere.",
        .keys = "Enter copies.",
        .result = "With nothing selected, the clipboard keeps what it had.",
    },
    .file = "clipboard",
});

} // namespace clipboard
