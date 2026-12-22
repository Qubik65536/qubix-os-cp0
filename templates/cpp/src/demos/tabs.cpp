// Tabs: several documents in one place. Ctrl+Tab moves to the next.
#include "../demo.hpp"
#include "../control.hpp"

#include <string_view>

namespace tabs {
namespace {
using control::Control;
using qubix::Role;
using qubix::Space;

enum class State { normal, modified, disabled };
constexpr std::string_view states[] = {"Normal", "Modified", "Disabled"};
constexpr std::string_view names[] = {"Main", "Notes", "Log"};

struct Tabs {
    Control<State> control{states};
    qubix::TabsState documents;

    /// The guide picked another state.
    void state_changed() {
        documents.disabled = control.disabled();
    }

    Reply handle_key(const qubix::Key &key) {
        if (auto reply = control.handle_key(key)) return *reply;
        bool next = qubix::is(key, QUBIX_KEY_TAB) && key.ctrl;
        auto moved = next ? documents.next(std::size(names)) : documents.handle_key(key, std::size(names));
        if (moved && moved->kind == qubix::TabsEvent::disabled) control.refused();
        return Reply::stay;
    }

    void view(qubix::Ui &ui) const {
        // An asterisk marks the modified document.
        const std::string_view labels[] = {"Main", control.state() == State::modified ? "Notes*" : "Notes", "Log"};
        control.view(ui, {
            {"Ctrl+Tab", "Next"},
            {"Z/C", "Move"},
        }, ui.column().fill_width().children(
            ui.tabs(documents, labels),
            ui.column().border(Role::main).padding(Space::large).child(ui.text(names[documents.selected]))));
    }
};

constexpr std::string_view api[] = {"ui.tabs", "TabsState", "TabsState.next"};
constexpr std::string_view terms[] = {"documents", "ctrl+tab", "pages"};
} // namespace

extern constexpr Demo demo = Demo::of<Tabs>({
    .info = {
        .name = "Tabs",
        .category = Category::navigation,
        .kind = Kind::component,
        .api = api,
        .terms = terms,
        .use = "Keep several documents or views in one place, as in Editor.",
        .keys = "Ctrl+Tab or Z/C switches.",
        .result = "An asterisk marks a modified document.",
    },
    .file = "tabs",
});

} // namespace tabs
