// Accordion: a section that opens for details and closes to a summary.
#include "../demo.hpp"
#include "../control.hpp"

#include <string_view>

namespace accordion {
namespace {
using control::Control;

enum class State { normal, details, disabled };
constexpr std::string_view states[] = {"Normal", "Details", "Disabled"};
constexpr std::string_view labels[] = {"Volume", "Key Sounds"};
constexpr std::string_view values[] = {"70%", "On"};

struct Accordion {
    Control<State> control{states};
    bool open = false;

    /// The guide picked another state.
    void state_changed() {
        open = control.state() == State::details;
    }

    Reply handle_key(const qubix::Key &key) {
        if (auto reply = control.handle_key(key)) return *reply;
        if (!qubix::is(key, QUBIX_KEY_ENTER) || control.refused()) return Reply::stay;
        open = !open;
        control.result = open ? "Expanded" : "Collapsed";
        return Reply::stay;
    }

    void view(qubix::Ui &ui) const {
        bool disabled = control.disabled();
        // Closed, a summary line still shows the values.
        auto body = open ? ui.description_list(labels, values) : ui.text("Volume 70%, Key Sounds On");
        control.view(ui, {{"Ent", open ? "Collapse" : "Expand"}}, ui.accordion("Audio", open, body, {
            .selected = !disabled,
            .disabled = disabled,
        }).fill_width());
    }
};

constexpr std::string_view api[] = {"ui.accordion", "ui.descriptionList"};
constexpr std::string_view terms[] = {"expand", "collapse", "section", "show more"};
} // namespace

extern constexpr Demo demo = Demo::of<Accordion>({
    .info = {
        .name = "Accordion",
        .category = Category::navigation,
        .kind = Kind::component,
        .api = api,
        .terms = terms,
        .use = "Show details that most people skip, such as extra audio settings.",
        .keys = "Enter opens or closes it.",
        .result = "Closed, a summary line still shows the values.",
    },
    .file = "accordion",
});

} // namespace accordion
