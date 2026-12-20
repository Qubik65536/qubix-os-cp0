// Skeleton: grey rows in the shape of the content, while it loads.
#include "../demo.hpp"
#include "../ui.hpp"
#include "../control.hpp"

#include <string_view>

namespace skeleton {
namespace {
constexpr std::string_view states[] = {"Normal", "No results", "Disabled"};
constexpr std::string_view files[] = {"notes.txt", "photo.jpg", "track.mp3"};

int state = 0;
bool loaded = false;
std::string_view result;

Reply handle_key(const qubix::Key &key) {
    if (!key.down) return Reply::stay;
    if (qubix::is(key, QUBIX_KEY_ESC)) return Reply::leave;
    if (control::change_state(state, 3, key)) {
        loaded = false;
        result = {};
        return Reply::stay;
    }
    if (!qubix::is(key, QUBIX_KEY_ENTER)) return Reply::stay;
    if (state == 2) {
        result = control::disabled_result;
        return Reply::stay;
    }
    loaded = !loaded;
    result = loaded ? "Loaded" : "Loading";
    return Reply::stay;
}

void render(qubix::Canvas &canvas, const qubix::Context &context) {
    const qubix::Theme &theme = *context.theme;
    for (int index = 0; index < 3; index++) {
        int y = 50 + index * 24;
        // The same rows in both states, so nothing jumps when the content arrives.
        if (!loaded) {
            canvas.fill({ui::left, y + 4, 120 - index * 20, 10}, theme.tile);
            canvas.fill({250, y + 4, 50, 10}, theme.tile);
        } else if (state != 1) {
            canvas.text(ui::left, y + 4, files[index], theme.name);
            canvas.text(250, y + 4, "2 KB", theme.text);
        }
    }
    if (loaded && state == 1) canvas.text(ui::left, 54, "This folder is empty.", theme.text);
    static constexpr qubix::Hint hints[] = {{"ent", "load"}};
    control::frame(canvas, context, {"Skeleton", states, state, result, hints});
}

constexpr std::string_view terms[] = {"loading", "placeholder", "shimmer", "empty"};
} // namespace

extern constexpr Demo demo{
    .info = {
        .name = "Skeleton",
        .category = Category::feedback,
        .terms = terms,
        .use = "Rows that are on their way, such as a folder being read.",
        .keys = "Enter loads or unloads. F/X: Normal, No results and Disabled.",
        .result = "Rows keep their places when content arrives. Empty says so.",
    },
    .file = "skeleton",
    .handle_key = handle_key,
    .render = render,
};

} // namespace skeleton
