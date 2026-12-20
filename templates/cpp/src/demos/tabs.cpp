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
constexpr std::string_view names[] = {"main", "notes", "log"};

struct Tabs {
    Control<State> control{states};
    qubix::TabsState documents;

    Reply handle_key(const qubix::Key &key) {
        if (auto reply = control.handle_key(key)) {
            documents.disabled = control.disabled();
            return *reply;
        }
        bool next = qubix::is(key, QUBIX_KEY_TAB) && key.ctrl;
        auto moved = next ? documents.next(std::size(names)) : documents.handle_key(key, std::size(names));
        if (moved && moved->kind == qubix::TabsEvent::disabled) control.refused();
        return Reply::stay;
    }

    void view(qubix::Ui &ui) const {
        // An asterisk marks the modified document.
        const std::string_view labels[] = {"main", control.state() == State::modified ? "notes*" : "notes", "log"};
        control.view(ui, {
            {"ctrl+tab", "next"},
            {"z/c", "move"},
        }, ui.column().fill_width().children(
            ui.tabs(documents, labels),
            ui.column().border(Role::main).padding(Space::large).child(ui.text(names[documents.selected]))));
    }
};

constexpr std::string_view terms[] = {"documents", "ctrl+tab", "pages"};
} // namespace

extern constexpr Demo demo = Demo::of<Tabs>({
    .info = {
        .name = "Tabs",
        .category = Category::navigation,
        .terms = terms,
        .use = "Several documents or views in one place, as in Editor.",
        .keys = "Ctrl+Tab or Z/C switches. F/X: Normal, Modified and Disabled.",
        .result = "An asterisk marks a modified document.",
    },
    .file = "tabs",
});

} // namespace tabs
