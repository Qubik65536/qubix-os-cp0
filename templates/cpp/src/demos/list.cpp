// List: the full Search screen. Type to filter, move with Fn and the arrows, open with Enter.
#include "../demo.hpp"
#include "../ui.hpp"

#include <array>
#include <optional>
#include <span>
#include <string_view>

namespace list {
namespace {
using qubix::Role;
using qubix::Space;

constexpr std::string_view names[] = {"Settings", "Files", "Terminal", "Network", "SSH", "Keyboard", "GPS", "Messages", "Listener", "NFC"};
using Matches = std::array<std::string_view, std::size(names)>;

/// The names that contain the query. Names that start with it come first.
std::span<const std::string_view> matches(std::string_view query, Matches &buffer) {
    size_t count = 0;
    for (bool at_start : {true, false}) {
        for (std::string_view name : names) {
            size_t at = ui::find_ignore_case(name, query);
            if (at == std::string_view::npos || (at == 0) != at_start) continue;
            buffer[count++] = name;
        }
    }
    return std::span(buffer).first(count);
}

struct List {
    qubix::Field query{24};
    /// Four rows show. Letters type, so only the arrows move.
    qubix::ListState list{.rows = 4, .typing = true};
    std::optional<std::string_view> opened;

    /// The field gets every key first, releases too, as in the catalogue's search. The keys it
    /// leaves move through what it found.
    Reply handle_key(const qubix::Key &key) {
        if (opened) {
            if (key.down && !key.repeat && qubix::is(key, QUBIX_KEY_ESC)) opened.reset();
            return Reply::stay;
        }
        switch (query.key(key)) {
        case qubix::FieldOutcome::changed: list.selected = 0; return Reply::stay;
        case qubix::FieldOutcome::used: return Reply::stay;
        case qubix::FieldOutcome::ignored: break;
        }
        Matches buffer;
        auto found = matches(query.text(), buffer);
        auto happened = list.handle_key(key, found.size());
        if (!happened) return Reply::stay;
        switch (happened->kind) {
        case qubix::ListEvent::select: break;
        case qubix::ListEvent::confirm: opened = found[happened->index]; break;
        case qubix::ListEvent::cancel: return Reply::leave;
        }
        return Reply::stay;
    }

    void view(qubix::Ui &ui) const {
        if (opened) {
            ui.title(*opened);
            ui.hint("Esc", "Back");
            ui.add(ui.text("This is a placeholder. Esc returns with the query and the selection kept.").wrap().color(Role::name).padding(Space::medium));
            return;
        }
        Matches buffer;
        auto found = matches(query.text(), buffer);
        ui.title("Find");
        ui.hints({
            {"Ent", "Open"},
            {"Fn+F/X", "Move"},
            {"Esc", "Back"},
        });
        ui.add(ui.input(query, "~$"), !found.empty() ? ui.list(list, found) : ui.empty_state("No app has this in its name."));
    }
};

constexpr std::string_view api[] = {"ui.list", "ListState", "ui.input", "TextField"};
constexpr std::string_view terms[] = {"drawListItem", "drawTextField", "search", "filter"};
} // namespace

extern constexpr Demo demo = Demo::of<List>({
    .info = {
        .name = "List",
        .category = Category::widgets,
        .kind = Kind::component,
        .api = api,
        .terms = terms,
        .use = "Narrow down a long list by typing, as in Search.",
        .keys = "Type to filter; letters type, so Fn+F/X move. Enter opens.",
        .result = "Names that start with the text come first. The fifth match scrolls into view.",
    },
    .file = "list",
});

} // namespace list
