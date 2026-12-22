// Badge: a small count on something, such as unread messages.
#include "../demo.hpp"
#include "../control.hpp"

#include <algorithm>
#include <string_view>

namespace badge {
namespace {
using control::Control;
using qubix::Corner;
using qubix::Space;

enum class State { normal, compact, disabled };
constexpr std::string_view states[] = {"Normal", "Compact", "Disabled"};

struct Badge {
    Control<State> control{states};
    int count = 98;

    Reply handle_key(const qubix::Key &key) {
        if (auto reply = control.handle_key(key)) return *reply;
        int step = control::step(key);
        if (step == 0 || control.refused()) return Reply::stay;
        count = std::clamp(count + step, 0, 120);
        control.result = count > 99 ? "It shows 99+." : "";
        return Reply::stay;
    }

    void view(qubix::Ui &ui) const {
        control.view(ui, {{"Z/C", "-/+"}}, ui.tile(QUBIX_ICON_MESSAGES, "Messages", false).child(ui.badge(static_cast<uint32_t>(count), {
            .dot = control.state() == State::compact,
            .disabled = control.disabled(),
        }).at(Corner::top_right, Space::small, Space::small)));
    }
};

constexpr std::string_view api[] = {"ui.badge", "ui.tile"};
constexpr std::string_view terms[] = {"count", "unread", "dot"};
} // namespace

extern constexpr Demo demo = Demo::of<Badge>({
    .info = {
        .name = "Badge",
        .category = Category::feedback,
        .kind = Kind::component,
        .api = api,
        .terms = terms,
        .use = "Show a count that waits for you, such as unread messages.",
        .keys = "Z/C changes the count.",
        .result = "Above 99 it shows 99+. At zero it disappears.",
    },
    .file = "badge",
});

} // namespace badge
