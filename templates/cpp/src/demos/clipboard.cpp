// Clipboard: copies the selection. An empty selection copies nothing.
#include "../demo.hpp"
#include "../ui.hpp"
#include "../control.hpp"

#include <string>
#include <string_view>

namespace clipboard {
namespace {
constexpr std::string_view states[] = {"Normal", "No text", "Disabled"};
constexpr std::string_view sample = "Hello Qubix";

int state = 0;
size_t copied = 0;
std::string result;

Reply handle_key(const qubix::Key &key) {
    if (!key.down) return Reply::stay;
    if (qubix::is(key, QUBIX_KEY_ESC)) return Reply::leave;
    if (control::change_state(state, 3, key)) {
        result = {};
        return Reply::stay;
    }
    if (!qubix::is(key, QUBIX_KEY_ENTER)) return Reply::stay;
    if (state == 0) {
        copied = sample.size();
        result = ui::format("Copied %zu characters", copied);
    } else {
        result = state == 1 ? "Nothing selected: nothing copied" : control::disabled_result;
    }
    return Reply::stay;
}

void render(qubix::Canvas &canvas, const qubix::Context &context) {
    const qubix::Theme &theme = *context.theme;
    canvas.text(30, 70, "Say Hello Qubix to your friends", theme.text);
    // The selection: the sample, highlighted, unless the state has none.
    int advance = qubix::text_width("x");
    if (state != 1) {
        canvas.fill({30 + 4 * advance - 1, 66, qubix::text_width(sample) + 2, 17}, theme.main);
        canvas.text(30 + 4 * advance, 70, sample, theme.text_on_main);
    }
    canvas.text(30, 96, "clipboard: " + std::string(copied > 0 ? sample : "empty"), theme.name);
    static constexpr qubix::Hint hints[] = {{"ent", "copy"}};
    control::frame(canvas, context, {"Clipboard", states, state, result, hints});
}

constexpr std::string_view terms[] = {"copy", "paste", "selection"};
} // namespace

extern constexpr Demo demo{
    .info = {
        .name = "Clipboard",
        .category = Category::actions,
        .terms = terms,
        .use = "Copy what is selected, for pasting elsewhere.",
        .keys = "Enter copies. F/X: Normal, No text and Disabled.",
        .result = "With nothing selected, the clipboard keeps what it had.",
    },
    .file = "clipboard",
    .handle_key = handle_key,
    .render = render,
};

} // namespace clipboard
