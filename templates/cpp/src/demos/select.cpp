// Select: a closed field that opens a list. Esc cancels a change not yet saved.
#include "../demo.hpp"
#include "../ui.hpp"
#include "../control.hpp"

#include <span>
#include <string>
#include <string_view>

// The namespace has a trailing underscore: Linux declares a select function in its C headers.
namespace select_ {
namespace {
constexpr std::string_view states[] = {"Normal", "Short names", "Disabled"};
constexpr std::string_view long_names[] = {"Default", "Orange"};
constexpr std::string_view short_names[] = {"Def", "Org"};

int state = 0, saved = 0, choice = 0;
bool open = false;
std::string_view result;

std::span<const std::string_view> names() { return state == 1 ? std::span<const std::string_view>(short_names) : std::span<const std::string_view>(long_names); }

Reply handle_key(const qubix::Key &key) {
    if (!key.down) return Reply::stay;
    if (open) {
        if (qubix::is(key, QUBIX_KEY_ESC)) {
            open = false;
            result = "Cancelled";
        } else if (qubix::is(key, QUBIX_KEY_ENTER)) {
            saved = choice;
            open = false;
            result = "Saved";
        } else {
            choice = control::cycle(choice, 2, key);
        }
        return Reply::stay;
    }
    if (qubix::is(key, QUBIX_KEY_ESC)) return Reply::leave;
    if (control::change_state(state, 3, key)) {
        result = {};
        return Reply::stay;
    }
    if (!qubix::is(key, QUBIX_KEY_ENTER)) return Reply::stay;
    if (state == 2) {
        result = control::disabled_result;
        return Reply::stay;
    }
    choice = saved;
    open = true;
    result = {};
    return Reply::stay;
}

void render(qubix::Canvas &canvas, const qubix::Context &context) {
    const qubix::Theme &theme = *context.theme;
    canvas.text(40, 56, "Theme", theme.name);
    control::box(canvas, theme, 50, 140, std::string(names()[saved]) + " v", false, state == 2);
    if (open)
        for (int index = 0; index < 2; index++) canvas.list_item({90, 78 + index * 22, 140, 22}, qubix::none, names()[index], index == choice);
    static constexpr qubix::Hint opened[] = {{"z/c", "move"}, {"ent", "save"}, {"esc", "cancel"}};
    static constexpr qubix::Hint closed[] = {{"ent", "open"}};
    control::frame(canvas, context, {"Select", states, state, result, open ? std::span<const qubix::Hint>(opened) : std::span<const qubix::Hint>(closed)});
}

constexpr std::string_view terms[] = {"dropdown", "combo box", "picker", "list box"};
} // namespace

extern constexpr Demo demo{
    .info = {
        .name = "Select",
        .category = Category::fields,
        .terms = terms,
        .use = "One choice from a list too long to show at once, such as a theme.",
        .keys = "Enter opens, Z/C moves, Enter saves. Esc cancels while open.",
        .result = "Cancelling keeps the saved choice. Esc leaves only when closed.",
    },
    .file = "select",
    .handle_key = handle_key,
    .render = render,
};

} // namespace select_
