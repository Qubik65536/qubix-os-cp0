// Tree: folders that open in place, with empty folders shown as empty.
#include "../demo.hpp"
#include "../control.hpp"

#include <array>
#include <span>
#include <string_view>

namespace tree {
namespace {
using control::Control;

enum class State { normal, empty_folder, disabled };
constexpr std::string_view states[] = {"Normal", "Empty Folder", "Disabled"};
constexpr std::string_view folders[] = {"src", "docs"};
using Rows = std::array<std::string_view, 8>;

/// The visible rows: folders, and the files of open ones, indented.
std::span<const std::string_view> rows(State state, const std::array<bool, 2> &open, Rows &buffer) {
    static constexpr std::string_view sources[] = {"  main.zig", "  ui.zig"};
    static constexpr std::string_view guide[] = {"  guide.md"};
    static constexpr std::string_view empty[] = {"  (Empty)"};
    const std::span<const std::string_view> files[] = {sources, state == State::empty_folder ? empty : guide};
    size_t count = 0;
    for (size_t folder = 0; folder < std::size(folders); folder++) {
        buffer[count++] = folders[folder];
        if (!open[folder]) continue;
        for (std::string_view name : files[folder]) buffer[count++] = name;
    }
    return std::span(buffer).first(count);
}

struct Tree {
    Control<State> control{states};
    std::array<bool, 2> open = {true, false};
    /// Four rows show; the list scrolls to the others.
    qubix::ListState list{.rows = 4};

    Reply handle_key(const qubix::Key &key) {
        if (auto reply = control.handle_key(key)) return *reply;
        if (!control::acts_on_rows(key) || control.refused()) return Reply::stay;
        Rows buffer;
        auto shown = rows(control.state(), open, buffer);
        list.selected = control::cycle_rows(list.selected, shown.size(), key);
        if (qubix::is(key, QUBIX_KEY_ENTER) && shown[list.selected][0] != ' ') {
            size_t folder = shown[list.selected] == folders[0] ? 0 : 1;
            open[folder] = !open[folder];
            list.clamp(rows(control.state(), open, buffer).size());
        }
        return Reply::stay;
    }

    void view(qubix::Ui &ui) const {
        Rows buffer;
        control.view(ui, {
            {"F/X", "Move"},
            {"Ent", "Open"},
        }, ui.list(list, rows(control.state(), open, buffer), {
            .compact = true,
            .disabled = control.disabled(),
        }).fill_width());
    }
};

constexpr std::string_view api[] = {"ui.list", "ListState"};
constexpr std::string_view terms[] = {"folders", "hierarchy", "outline", "files"};
} // namespace

extern constexpr Demo demo = Demo::of<Tree>({
    .info = {
        .name = "Tree",
        .category = Category::data,
        .kind = Kind::recipe,
        .api = api,
        .terms = terms,
        .use = "Show things in things, as folders.",
        .keys = "F/X moves, Enter opens or closes a folder.",
        .result = "An empty folder says so instead of showing nothing.",
    },
    .file = "tree",
});

} // namespace tree
