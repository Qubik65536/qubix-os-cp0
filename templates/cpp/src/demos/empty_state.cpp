// Empty state: what a list says when nothing is in it, and how to get out of it.
#include "../demo.hpp"
#include "../ui.hpp"

#include <array>
#include <span>
#include <string_view>

namespace empty_state {
namespace {
constexpr std::string_view names[] = {"Settings", "Files", "Terminal", "Network"};
using Matches = std::array<std::string_view, std::size(names)>;
/// The first match is always the selected one here.
constexpr qubix::ListState first_match;

std::span<const std::string_view> filter(std::string_view query, Matches &buffer) {
    size_t count = 0;
    for (std::string_view name : names) {
        if (ui::find_ignore_case(name, query) == std::string_view::npos) continue;
        buffer[count++] = name;
    }
    return std::span(buffer).first(count);
}

struct EmptyState {
    qubix::Field query{24};

    EmptyState() { query.set_text("zz"); }

    Reply handle_key(const qubix::Key &key) {
        if (!key.down) return Reply::stay;
        if (qubix::is(key, QUBIX_KEY_ESC)) return Reply::leave;
        // As in the other templates, the field takes letters, even with Alt, and Backspace.
        qubix::Key plain = key;
        plain.alt = false;
        if ((qubix::is_character(key) && !key.ctrl) || qubix::is(key, QUBIX_KEY_BACKSPACE)) query.key(plain);
        return Reply::stay;
    }

    void view(qubix::Ui &ui) const {
        Matches buffer;
        auto found = filter(query.text(), buffer);
        ui.title("Find");
        ui.hints({
            {"Bksp", "Clear"},
            {"Esc", "Back"},
        });
        ui.add(ui.input(query, "~$"), !found.empty() ? ui.list(first_match, found) : ui.empty_state("No app has this in its name.", {
            .detail = "Say what is missing and how to fix it: Backspace clears the filter.",
        }));
    }
};

constexpr std::string_view api[] = {"ui.emptyState", "ui.list", "ListState"};
constexpr std::string_view terms[] = {"empty", "no results", "nothing found"};
} // namespace

extern constexpr Demo demo = Demo::of<EmptyState>({
    .info = {
        .name = "Empty State",
        .category = Category::widgets,
        .kind = Kind::component,
        .api = api,
        .terms = terms,
        .use = "A list with nothing to show still explains itself and offers the way back.",
        .keys = "Backspace clears the filter and the list returns. Type to empty it again.",
        .result = "The message replaces the rows. The text field keeps what you typed.",
    },
    .file = "empty_state",
});

} // namespace empty_state
