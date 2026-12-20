// Palette: the colour roles of a theme. Apps ask for a role, never for a colour.
#include "../demo.hpp"
#include "../ui.hpp"

#include <string>
#include <string_view>

namespace palette {
namespace {
// The first two themes that come with the system: default and orange.
constexpr int themes = 2;

/// The roles: every colour of a theme, in the order of its file.
constexpr std::string_view roles[] = {"main", "text_on_main", "highlight", "background", "tile", "selected_tile", "icon", "name", "text", "wallpaper"};
constexpr qubix::Color qubix::Theme::*colors[] = {&qubix::Theme::main, &qubix::Theme::text_on_main, &qubix::Theme::highlight,
                                                   &qubix::Theme::background, &qubix::Theme::tile, &qubix::Theme::selected_tile,
                                                   &qubix::Theme::icon, &qubix::Theme::name, &qubix::Theme::text, &qubix::Theme::wallpaper};
constexpr int count = 10;

int theme_index = 0, role = 0;

Reply handle_key(const qubix::Key &key) {
    if (!key.down) return Reply::stay;
    if (qubix::is(key, QUBIX_KEY_ESC)) return Reply::leave;
    if (auto to = ui::direction(key)) switch (*to) {
        case ui::Direction::left:
        case ui::Direction::right: theme_index = (theme_index + 1) % themes; break;
        case ui::Direction::up: role = (role + count - 1) % count; break;
        case ui::Direction::down: role = (role + 1) % count; break;
        }
    return Reply::stay;
}

void render(qubix::Canvas &canvas, const qubix::Context &context) {
    const qubix::Theme &theme = *context.theme;
    qubix::Theme shown = qubix::builtin_theme(theme_index);
    for (int index = 0; index < count; index++) {
        int x = 6 + index / 5 * 158, y = 24 + index % 5 * 22;
        qubix::Rect swatch{x, y, 18, 18};
        canvas.fill(swatch, shown.*colors[index]);
        canvas.stroke(swatch, 1, index == role ? theme.highlight : theme.main);
        canvas.text(x + 24, y + 5, roles[index], index == role ? theme.highlight : theme.name);
    }
    qubix::Color color = shown.*colors[role];
    std::string_view name = qubix::theme_name(theme_index);
    std::string line = ui::format("%.*s  %.*s = #%02X%02X%02X", static_cast<int>(name.size()), name.data(), static_cast<int>(roles[role].size()),
                                  roles[role].data(), color.r, color.g, color.b);
    canvas.text(ui::left, 138, line, theme.text);
    canvas.title_bar("palette");
    static constexpr qubix::Hint hints[] = {{"f/x", "role"}, {"z/c", "theme"}, {"esc", "back"}};
    canvas.hint_bar(hints);
}

constexpr std::string_view terms[] = {"Theme", "colour role", "color", "theme.main", "highlight"};
} // namespace

extern constexpr Demo demo{
    .info = {
        .name = "Palette",
        .category = Category::style,
        .terms = terms,
        .use = "Ask for a role such as main or highlight. The theme picks the colour.",
        .keys = "F/X selects a role. Z/C switches the default and orange themes.",
        .result = "The same role has another colour in each theme. The code stays.",
    },
    .file = "palette",
    .handle_key = handle_key,
    .render = render,
};

} // namespace palette
