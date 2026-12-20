// Accordion: a section that opens for details and closes to a summary.
#include "../demo.hpp"
#include "../ui.hpp"
#include "../control.hpp"

#include <string_view>

namespace accordion {
namespace {
constexpr std::string_view states[] = {"Normal", "Details", "Disabled"};

int state = 0;
bool open = false;
std::string_view result;

Reply handle_key(const qubix::Key &key) {
    if (!key.down) return Reply::stay;
    if (qubix::is(key, QUBIX_KEY_ESC)) return Reply::leave;
    if (control::change_state(state, 3, key)) {
        open = state == 1;
        result = {};
        return Reply::stay;
    }
    if (!qubix::is(key, QUBIX_KEY_ENTER)) return Reply::stay;
    if (state == 2) {
        result = control::disabled_result;
        return Reply::stay;
    }
    open = !open;
    result = open ? "Expanded" : "Collapsed";
    return Reply::stay;
}

void render(qubix::Canvas &canvas, const qubix::Context &context) {
    const qubix::Theme &theme = *context.theme;
    canvas.list_item({4, 46, 312, 24}, qubix::none, open ? "v Audio" : "> Audio", state != 2);
    if (open) {
        // Below the header, which ends at row 1.
        ui::readout(canvas, theme, 2, "  Volume", "70%");
        ui::readout(canvas, theme, 3, "  Key sounds", "on");
    } else {
        canvas.text(20, 78, "Volume 70%, key sounds on", theme.text);
    }
    static constexpr qubix::Hint hints[] = {{"ent", "expand"}};
    control::frame(canvas, context, {"Accordion", states, state, result, hints});
}

constexpr std::string_view terms[] = {"expand", "collapse", "section", "show more"};
} // namespace

extern constexpr Demo demo{
    .info = {
        .name = "Accordion",
        .category = Category::navigation,
        .terms = terms,
        .use = "Details that most people skip, such as extra audio settings.",
        .keys = "Enter opens or closes. F/X: Normal, Details and Disabled.",
        .result = "Closed, a summary line still shows the values.",
    },
    .file = "accordion",
    .handle_key = handle_key,
    .render = render,
};

} // namespace accordion
