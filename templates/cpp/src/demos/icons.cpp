// Icons: the kit's 24 by 24 icons, one at a time at its real size.
#include "../demo.hpp"
#include "../ui.hpp"

#include <string>
#include <string_view>

namespace icons {
namespace {
int shown = 0;

Reply handle_key(const qubix::Key &key) {
    if (!key.down) return Reply::stay;
    if (qubix::is(key, QUBIX_KEY_ESC)) return Reply::leave;
    int count = qubix::icon_count();
    if (auto to = ui::direction(key)) switch (*to) {
        case ui::Direction::left:
        case ui::Direction::up: shown = (shown + count - 1) % count; break;
        case ui::Direction::right:
        case ui::Direction::down: shown = (shown + 1) % count; break;
        }
    return Reply::stay;
}

void render(qubix::Canvas &canvas, const qubix::Context &context) {
    const qubix::Theme &theme = *context.theme;
    // Centred on the screen, not scaled: icons are drawn pixel for pixel.
    canvas.icon(shown, 148, 73, theme.icon);
    std::string_view name = qubix::icon_name(shown);
    canvas.text(160 - qubix::text_width(name) / 2, 108, name, theme.name);
    std::string position = ui::format("%d of %d", shown + 1, qubix::icon_count());
    canvas.text(160 - qubix::text_width(position) / 2, 126, position, theme.text);
    canvas.title_bar("icons");
    static constexpr qubix::Hint hints[] = {{"z/c", "browse"}, {"esc", "back"}};
    canvas.hint_bar(hints);
}

constexpr std::string_view terms[] = {"Icon", "icon.draw", "kit/assets/icons", "icon.txt"};
} // namespace

extern constexpr Demo demo{
    .info = {
        .name = "Icons",
        .category = Category::style,
        .terms = terms,
        .use = "Icons are text files where # is a pixel, like your app's icon.txt. The kit's are in kit/assets/icons.",
        .keys = "Z/C browses every icon.",
        .result = "Each icon is centred at 24 by 24 and drawn in the icon role.",
    },
    .file = "icons",
    .handle_key = handle_key,
    .render = render,
};

} // namespace icons
