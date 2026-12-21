// Scroll view: text longer than the screen, with a bar that shows where you are.
#include "../demo.hpp"
#include "../control.hpp"

#include <algorithm>
#include <cstdint>
#include <string_view>

namespace scroll_view {
namespace {
using control::Control;
using qubix::Role;
using qubix::Space;

enum class State { normal, disabled };
constexpr std::string_view states[] = {"Normal", "Disabled"};
constexpr std::string_view lines[] = {
    "Qubix keeps every key in reach.", "Home shows six tiles a page.",     "F X Z C move the selection.",    "Enter opens, Space searches.",
    "Hold Tab to lock the device.",    "Hold Esc to go Home.",             "Fn+H shows help anywhere.",      "Themes give colours to roles.",
    "Apps draw into a framebuffer.",   "Events arrive on standard input.", "The kit does the rest for you.", "That is all for now.",
};
constexpr size_t visible = 5;
/// The first line of the last complete view, where scrolling stops.
constexpr size_t last = std::size(lines) - visible;

struct ScrollView {
    Control<State> control{states};
    size_t first = 0;

    /// F/X scroll a line and Z/C a page, as in a list.
    Reply handle_key(const qubix::Key &key) {
        if (auto reply = control.handle_key(key)) return *reply;
        int amount = control::row_step(key) + control::step(key) * static_cast<int>(visible);
        if (amount == 0 || control.refused()) return Reply::stay;
        first = static_cast<size_t>(std::clamp(static_cast<int>(first) + amount, 0, static_cast<int>(last)));
        control.result = first == last ? "The end" : "";
        return Reply::stay;
    }

    void view(qubix::Ui &ui) const {
        auto text = ui.column().grow().gap(Space::tiny);
        for (size_t index = first; index < first + visible; index++) text.child(ui.text(lines[index]).color(Role::name));
        control.view(ui, {
            {"f/x", "line"},
            {"z/c", "page"},
        }, ui.row().fill_width().gap(Space::medium).disabled(control.disabled()).children(
            text,
            ui.scroll_bar(static_cast<uint32_t>(first), visible, std::size(lines)).background(Role::tile)));
    }
};

constexpr std::string_view api[] = {"ui.scrollBar"};
constexpr std::string_view terms[] = {"scroll", "long text", "pager"};
} // namespace

extern constexpr Demo demo = Demo::of<ScrollView>({
    .info = {
        .name = "Scroll view",
        .category = Category::navigation,
        .kind = Kind::recipe,
        .api = api,
        .terms = terms,
        .use = "Read text longer than the screen, such as help.",
        .keys = "F/X scroll a line, Z/C a page.",
        .result = "It stops at the last full view. The bar shows the position.",
    },
    .file = "scroll_view",
});

} // namespace scroll_view
