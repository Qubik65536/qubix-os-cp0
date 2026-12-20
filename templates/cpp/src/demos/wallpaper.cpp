// Wallpaper: the Qubix cube, or the plain grid of dots, behind the content.
#include "../demo.hpp"

#include <string_view>

namespace wallpaper {
namespace {
using qubix::Role;
using qubix::Space;

/// Behind the content: the wallpaper over the whole space between the bars, or the dots alone.
void draw_behind(qubix::Canvas &canvas, qubix::Rect, const qubix::Theme &theme, bool cube) {
    if (cube) return canvas.wallpaper(qubix::content);
    canvas.clear(theme.background);
    canvas.dots();
}

struct Wallpaper {
    bool cube = true;

    Reply handle_key(const qubix::Key &key) {
        if (!key.down) return Reply::stay;
        if (qubix::is(key, QUBIX_KEY_ESC)) return Reply::leave;
        if (qubix::nav(key)) cube = !cube;
        return Reply::stay;
    }

    void view(qubix::Ui &ui) const {
        ui.hints({
            {"z/c", "switch"},
            {"esc", "back"},
        });
        ui.add(ui.paint<draw_behind>(cube).grow().padding(Space::small)
                   .child(ui.text(cube ? "the wallpaper" : "the dots alone").color(Role::highlight)));
    }
};

constexpr std::string_view terms[] = {"wallpaper", "drawDots", "background", "cube"};
} // namespace

extern constexpr Demo demo = Demo::of<Wallpaper>({
    .info = {
        .name = "Wallpaper",
        .category = Category::style,
        .terms = terms,
        .use = "Fill space that has no content, such as the end of a short page.",
        .keys = "Z/C switches between the cube and the dots.",
        .result = "Both use the wallpaper role, so they change with the theme.",
    },
    .file = "wallpaper",
});

} // namespace wallpaper
