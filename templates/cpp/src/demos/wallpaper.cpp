// Wallpaper: the Qubix cube, or a plain background, behind the content.
#include "../demo.hpp"

#include <string_view>

namespace wallpaper {
namespace {
using qubix::Role;
using qubix::Space;

/// Behind the content: the wallpaper over the whole space between the bars, or the background alone.
void draw_behind(qubix::Canvas &canvas, qubix::Rect, const qubix::Theme &theme, bool cube) {
    if (cube) return canvas.wallpaper(qubix::content);
    canvas.clear(theme.background);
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
            {"Z/C", "Switch"},
            {"Esc", "Back"},
        });
        ui.add(ui.paint<draw_behind>(cube).grow().padding(Space::small)
                   .child(ui.text(cube ? "The Wallpaper" : "The Plain Background").color(Role::highlight)));
    }
};

constexpr std::string_view api[] = {"wallpaper.draw", "ui.paint"};
constexpr std::string_view terms[] = {"wallpaper", "background", "cube"};
} // namespace

extern constexpr Demo demo = Demo::of<Wallpaper>({
    .info = {
        .name = "Wallpaper",
        .category = Category::style,
        .kind = Kind::helper,
        .api = api,
        .terms = terms,
        .use = "Fill space that has no content, such as the end of a short page.",
        .keys = "Z/C switches between the cube and a plain background.",
        .result = "Both use roles of the theme, so they change with it.",
    },
    .file = "wallpaper",
});

} // namespace wallpaper
