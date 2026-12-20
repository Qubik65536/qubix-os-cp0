// Wallpaper: the Qubix cube, or the plain grid of dots, behind the content.
#include "../demo.hpp"
#include "../ui.hpp"

#include <string_view>

namespace wallpaper {
namespace {
/// The space between the title bar and the hint bar.
constexpr qubix::Rect content{0, 19, qubix::width, 134};

bool cube = true;

Reply handle_key(const qubix::Key &key) {
    if (!key.down) return Reply::stay;
    if (qubix::is(key, QUBIX_KEY_ESC)) return Reply::leave;
    if (ui::direction(key) || qubix::is(key, QUBIX_KEY_ENTER)) cube = !cube;
    return Reply::stay;
}

void render(qubix::Canvas &canvas, const qubix::Context &context) {
    const qubix::Theme &theme = *context.theme;
    if (cube) {
        canvas.wallpaper(content);
    } else {
        canvas.clear(theme.background);
        canvas.dots();
    }
    canvas.text(ui::left, 30, cube ? "the wallpaper" : "the dots alone", theme.highlight);
    canvas.title_bar("wallpaper");
    static constexpr qubix::Hint hints[] = {{"z/c", "switch"}, {"esc", "back"}};
    canvas.hint_bar(hints);
}

constexpr std::string_view terms[] = {"wallpaper", "drawDots", "background", "cube"};
} // namespace

extern constexpr Demo demo{
    .info = {
        .name = "Wallpaper",
        .category = Category::style,
        .terms = terms,
        .use = "Fill space that has no content, such as the end of a short page.",
        .keys = "Z/C switches between the cube and the dots.",
        .result = "Both use the wallpaper role, so they change with the theme.",
    },
    .file = "wallpaper",
    .handle_key = handle_key,
    .render = render,
};

} // namespace wallpaper
