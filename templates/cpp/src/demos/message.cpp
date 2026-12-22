// Message: a conversation of bubbles, one selected at a time.
#include "../demo.hpp"
#include "../control.hpp"

#include <string_view>

namespace message {
namespace {
using control::Control;
using qubix::Role;
using qubix::Space;

enum class State { normal, attachment, disabled };
constexpr std::string_view states[] = {"Normal", "Attachment", "Disabled"};

struct Line {
    bool mine;
    std::string_view text;
};
constexpr Line lines[] = {
    {false, "Are you at the park?"},
    {true, "Yes, by the lake"},
    {false, "Coming now"},
};

/// A message: yours on the right in the main colour, the others on the left.
qubix::Element bubble(qubix::Ui &ui, std::string_view text, bool mine, bool selected) {
    auto box = ui.row().height(qubix::compact_height).alignment(qubix::Align::center).padding_x(Space::medium)
                   .background(mine ? Role::main : Role::tile)
                   .color(mine ? Role::text_on_main : Role::name)
                   .child(ui.text(text));
    if (selected) box.border(Role::highlight);
    return ui.row().justify(mine ? qubix::Justify::end : qubix::Justify::start).child(box);
}

struct Message {
    Control<State> control{states};
    qubix::TabsState selected{.selected = 1, .vertical = true};

    Reply handle_key(const qubix::Key &key) {
        if (auto reply = control.handle_key(key)) return *reply;
        if (control::row_step(key) == 0 || control.refused()) return Reply::stay;
        selected.handle_key(key, std::size(lines));
        return Reply::stay;
    }

    void view(qubix::Ui &ui) const {
        auto conversation = ui.column().fill_width().gap(Space::small).disabled(control.disabled());
        for (size_t index = 0; index < std::size(lines); index++) {
            bool attachment = control.state() == State::attachment && index == 1;
            conversation.child(bubble(ui, attachment ? "[photo.jpg 12 KB]" : lines[index].text, lines[index].mine, index == selected.selected));
        }
        control.view(ui, {{"F/X", "Select"}}, conversation);
    }
};

constexpr std::string_view api[] = {"TabsState"};
constexpr std::string_view terms[] = {"chat", "bubble", "conversation", "lora"};
} // namespace

extern constexpr Demo demo = Demo::of<Message>({
    .info = {
        .name = "Message",
        .category = Category::feedback,
        .kind = Kind::recipe,
        .api = api,
        .terms = terms,
        .use = "Show a conversation, as in LoRa Messages.",
        .keys = "F/X selects a message.",
        .result = "Yours sit on the right. The selection shows in context.",
    },
    .file = "message",
});

} // namespace message
