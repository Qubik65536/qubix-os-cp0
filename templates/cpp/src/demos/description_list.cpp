// Description list: labels and values aligned, with long values shortened.
#include "../demo.hpp"
#include "../ui.hpp"
#include "../control.hpp"

#include <string>
#include <string_view>

namespace description_list {
namespace {
constexpr std::string_view states[] = {"Normal", "Long value", "Disabled"};
constexpr std::string_view labels[] = {"Title", "Album", "Length"};

int state = 0, selected = 0;
std::string_view result;

std::string_view value(int index) {
    if (index == 0) return state == 1 ? "A very long title that does not fit on this line" : "Night train";
    return index == 1 ? "Platforms" : "3:18";
}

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
    result = value(selected).size() > 24 ? value(selected).substr(0, 24) : "";
    return Reply::stay;
}

void render(qubix::Canvas &canvas, const qubix::Context &context) {
    const qubix::Theme &theme = *context.theme;
    for (int index = 0; index < 3; index++) {
        int y = 50 + index * 22;
        bool chosen = index == selected && state != 2;
        canvas.text(12, y, labels[index], chosen ? theme.highlight : theme.text);
        std::string_view text = value(index);
        // Labels keep their column. A value that does not fit ends in an ellipsis.
        canvas.text(100, y, text.size() > 24 ? std::string(text.substr(0, 21)) + "..." : std::string(text), theme.name);
    }
    static constexpr qubix::Hint hints[] = {{"z/c", "select"}};
    control::frame(canvas, context, {"Description list", states, state, result, hints});
}

constexpr std::string_view terms[] = {"properties", "details", "key value", "info"};
} // namespace

extern constexpr Demo demo{
    .info = {
        .name = "Description list",
        .category = Category::data,
        .terms = terms,
        .use = "Named properties of one thing, such as a track.",
        .keys = "Z/C selects a property. F/X: Normal, Long value and Disabled.",
        .result = "Long values end in ... and the labels stay aligned.",
    },
    .file = "description_list",
    .handle_key = handle_key,
    .render = render,
};

} // namespace description_list
