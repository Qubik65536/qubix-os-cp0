// Message: a conversation of bubbles, one selected at a time.
#include "../demo.hpp"
#include "../ui.hpp"
#include "../control.hpp"

#include <string_view>

namespace message {
namespace {
constexpr std::string_view states[] = {"Normal", "Attachment", "Disabled"};
struct Line {
    bool mine;
    std::string_view text;
};
constexpr Line lines[] = {{false, "Are you at the park?"}, {true, "Yes, by the lake"}, {false, "Coming now"}};

int state = 0, selected = 1;
std::string_view result;

Reply handle_key(const qubix::Key &key) {
    if (!key.down) return Reply::stay;
    if (qubix::is(key, QUBIX_KEY_ESC)) return Reply::leave;
    if (control::change_state(state, 3, key)) {
        result = {};
        return Reply::stay;
    }
    if (control::step(key) == 0) return Reply::stay;
    if (state == 2) {
        result = control::disabled_result;
        return Reply::stay;
    }
    selected = control::cycle(selected, 3, key);
    return Reply::stay;
}

void render(qubix::Canvas &canvas, const qubix::Context &context) {
    const qubix::Theme &theme = *context.theme;
    for (int index = 0; index < 3; index++) {
        const Line &line = lines[index];
        bool attachment = state == 1 && index == 1;
        std::string_view text = attachment ? "[photo.jpg 12 KB]" : line.text;
        int width = qubix::text_width(text) + 12;
        qubix::Rect rect{line.mine ? 316 - width - 4 : 8, 46 + index * 26, width, 22};
        canvas.fill(rect, line.mine ? theme.main : theme.tile);
        if (index == selected && state != 2) canvas.stroke(rect, 1, theme.highlight);
        canvas.text(rect.x + 6, rect.y + 6, text, line.mine ? theme.text_on_main : theme.name);
    }
    static constexpr qubix::Hint hints[] = {{"z/c", "select"}};
    control::frame(canvas, context, {"Message", states, state, result, hints});
}

constexpr std::string_view terms[] = {"chat", "bubble", "conversation", "lora"};
} // namespace

extern constexpr Demo demo{
    .info = {
        .name = "Message",
        .category = Category::feedback,
        .terms = terms,
        .use = "A conversation, such as LoRa Messages.",
        .keys = "Z/C selects a message. F/X: Normal, Attachment and Disabled.",
        .result = "Yours sit on the right. The selection shows in context.",
    },
    .file = "message",
    .handle_key = handle_key,
    .render = render,
};

} // namespace message
