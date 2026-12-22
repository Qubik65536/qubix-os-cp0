// Split view: two panes side by side, with a divider you can move.
#include "../demo.hpp"
#include "../control.hpp"

#include <cstdint>
#include <string_view>

namespace split_view {
namespace {
using control::Control;
using qubix::Role;

enum class State { normal, stacked, disabled };
constexpr std::string_view states[] = {"Normal", "Stacked", "Disabled"};
/// The left pane's share, in tenths. Neither pane gets less than three.
constexpr int smallest = 3;
constexpr int largest = 10 - smallest;

struct SplitView {
    Control<State> control{states};
    int share = 5;

    Reply handle_key(const qubix::Key &key) {
        if (auto reply = control.handle_key(key)) return *reply;
        if (control::step(key) == 0 || control.refused()) return Reply::stay;
        share = control::adjust(share, 1, smallest, largest, key);
        control.result = share == smallest || share == largest ? "Smallest Pane Reached" : "";
        return Reply::stay;
    }

    void view(qubix::Ui &ui) const {
        control.view(ui, {{"Z/C", "Resize"}}, ui.split_view(ui.text("Files").color(Role::name), ui.text("Preview").color(Role::name), {
            .share = static_cast<uint8_t>(share * 10),
            .stacked = control.state() == State::stacked,
            .disabled = control.disabled(),
        }));
    }
};

constexpr std::string_view api[] = {"ui.splitView"};
constexpr std::string_view terms[] = {"panes", "divider", "preview", "columns"};
} // namespace

extern constexpr Demo demo = Demo::of<SplitView>({
    .info = {
        .name = "Split View",
        .category = Category::views,
        .kind = Kind::component,
        .api = api,
        .terms = terms,
        .use = "Show two things side by side, such as files and a preview.",
        .keys = "Z/C moves the divider.",
        .result = "Neither pane gets smaller than three tenths.",
    },
    .file = "split_view",
});

} // namespace split_view
