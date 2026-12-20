// Tree: folders that open in place, with empty folders shown as empty.
#include "../demo.hpp"
#include "../ui.hpp"
#include "../control.hpp"

#include <algorithm>
#include <string_view>
#include <vector>

namespace tree {
namespace {
constexpr std::string_view states[] = {"Normal", "Empty folder", "Disabled"};

int state = 0, selected = 0;
bool open[2] = {true, false};
std::string_view result;

/// The visible rows: folders, and the files of open ones.
std::vector<std::string_view> rows() {
    std::vector<std::string_view> shown;
    shown.push_back("src");
    if (open[0]) shown.insert(shown.end(), {"  main.zig", "  ui.zig"});
    shown.push_back("docs");
    if (open[1]) shown.push_back(state == 1 ? "  (empty)" : "  guide.md");
    return shown;
}

Reply handle_key(const qubix::Key &key) {
    if (!key.down) return Reply::stay;
    if (qubix::is(key, QUBIX_KEY_ESC)) return Reply::leave;
    if (control::change_state(state, 3, key)) {
        result = {};
        return Reply::stay;
    }
    if (!control::acts(key)) return Reply::stay;
    if (state == 2) {
        result = control::disabled_result;
        return Reply::stay;
    }
    auto shown = rows();
    selected = control::cycle(selected, static_cast<int>(shown.size()), key);
    if (qubix::is(key, QUBIX_KEY_ENTER) && shown[selected][0] != ' ') {
        int folder = shown[selected] == "src" ? 0 : 1;
        open[folder] = !open[folder];
        selected = std::min(selected, static_cast<int>(rows().size()) - 1);
    }
    return Reply::stay;
}

void render(qubix::Canvas &canvas, const qubix::Context &context) {
    auto shown = rows();
    for (int index = 0; index < static_cast<int>(shown.size()); index++)
        canvas.list_item({4, 44 + index * 17, 312, 17}, qubix::none, shown[index], index == selected && state != 2);
    static constexpr qubix::Hint hints[] = {{"z/c", "move"}, {"ent", "open"}};
    control::frame(canvas, context, {"Tree", states, state, result, hints});
}

constexpr std::string_view terms[] = {"folders", "hierarchy", "outline", "files"};
} // namespace

extern constexpr Demo demo{
    .info = {
        .name = "Tree",
        .category = Category::data,
        .terms = terms,
        .use = "Things inside things, such as folders.",
        .keys = "Z/C moves, Enter opens or closes a folder. F/X: Normal, Empty folder.",
        .result = "An empty folder says so instead of showing nothing.",
    },
    .file = "tree",
    .handle_key = handle_key,
    .render = render,
};

} // namespace tree
