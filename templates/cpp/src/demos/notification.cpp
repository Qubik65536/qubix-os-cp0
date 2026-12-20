// Notification: a brief banner over what you are doing, without taking the focus.
#include "../demo.hpp"
#include "../control.hpp"

#include <string_view>

namespace notification {
namespace {
using control::Control;

enum class State { normal, long_text, disabled };
constexpr std::string_view states[] = {"Normal", "Long text", "Disabled"};
constexpr std::string_view chats[] = {"Chat with Ana", "Chat with Ben", "Chat with Cai"};

struct Notification {
    Control<State> control{states};
    qubix::TabsState focus{.selected = 1};
    bool shown = true;

    Reply handle_key(const qubix::Key &key) {
        if (auto reply = control.handle_key(key)) {
            if (control.changed) shown = true;
            return *reply;
        }
        if (!control::acts(key) || control.refused()) return Reply::stay;
        // The list keeps its focus while the banner shows.
        focus.handle_key(key, std::size(chats));
        if (qubix::is(key, QUBIX_KEY_ENTER)) {
            shown = !shown;
            control.result = shown ? "" : "Dismissed";
        }
        return Reply::stay;
    }

    void view(qubix::Ui &ui) const {
        // The kit shortens a message that is too long for the banner.
        if (shown) ui.notification(control.state() == State::long_text ? "Ben: are you coming to the party tonight?" : "Ben: on my way");
        control.view(ui, {
            {"z/c", "move"},
            {"ent", "dismiss"},
        }, ui.menu(focus, chats).fill_width().disabled(control.disabled()));
    }
};

constexpr std::string_view terms[] = {"banner", "toast", "incoming", "notice"};
} // namespace

extern constexpr Demo demo = Demo::of<Notification>({
    .info = {
        .name = "Notification",
        .category = Category::feedback,
        .terms = terms,
        .use = "Something arrived, such as a message, while you do something else.",
        .keys = "Z/C still moves the list. Enter dismisses. F/X: Normal, Long text, Disabled.",
        .result = "The focus stays where it was. Long text is shortened.",
    },
    .file = "notification",
});

} // namespace notification
