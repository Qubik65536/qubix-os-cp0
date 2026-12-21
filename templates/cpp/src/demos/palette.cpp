// Palette: the colour roles of a theme. Apps ask for a role, never for a colour.
#include "../demo.hpp"

#include <string_view>

namespace palette {
namespace {
using qubix::Role;
using qubix::Space;

/// The themes on show: default and orange, the first two that come with the system.
constexpr int themes[] = {0, 1};
/// The roles in two columns.
constexpr size_t per_column = 5;

/// The roles: every colour of a theme, in the order of its fields.
constexpr std::string_view roles[] = {"main", "text_on_main", "highlight", "background", "tile", "selected_tile", "icon", "name", "text", "wallpaper"};
constexpr qubix::Color qubix::Theme::*colors[] = {&qubix::Theme::main, &qubix::Theme::text_on_main, &qubix::Theme::highlight,
                                                   &qubix::Theme::background, &qubix::Theme::tile, &qubix::Theme::selected_tile,
                                                   &qubix::Theme::icon, &qubix::Theme::name, &qubix::Theme::text, &qubix::Theme::wallpaper};

qubix::Color color_of(const qubix::Theme &theme, size_t index) { return theme.*colors[index]; }

/// A colour of the theme on show, which need not be the theme of the screen.
void draw_swatch(qubix::Canvas &canvas, qubix::Rect rect, const qubix::Theme &, qubix::Color color) { canvas.fill(rect, color); }

struct Palette {
    size_t theme = 0;
    size_t role = 0;

    Reply handle_key(const qubix::Key &key) {
        if (!key.down) return Reply::stay;
        if (qubix::is(key, QUBIX_KEY_ESC)) return Reply::leave;
        if (auto to = qubix::nav(key)) switch (*to) {
            case qubix::Nav::left:
            case qubix::Nav::right: theme = (theme + 1) % std::size(themes); break;
            case qubix::Nav::up: role = (role + std::size(roles) - 1) % std::size(roles); break;
            case qubix::Nav::down: role = (role + 1) % std::size(roles); break;
            default: break;
            }
        return Reply::stay;
    }

    void view(qubix::Ui &ui) const {
        ui.hints({
            {"f/x", "role"},
            {"z/c", "theme"},
            {"esc", "back"},
        });
        qubix::Theme shown = qubix::builtin_theme(themes[theme]);
        auto columns = ui.row().gap(Space::large);
        qubix::Element column;
        for (size_t index = 0; index < std::size(roles); index++) {
            if (index % per_column == 0) {
                column = ui.column().grow().gap(Space::small);
                columns.child(column);
            }
            bool chosen = index == role;
            // A swatch as high as a compact control, framed in the colour of the screen.
            auto swatch = ui.box().size(qubix::compact_height, qubix::compact_height).border(chosen ? Role::highlight : Role::main).padding(qubix::px(1))
                              .child(ui.paint<draw_swatch>(color_of(shown, index)).grow());
            column.child(ui.row().alignment(qubix::Align::center).gap(Space::small).children(
                swatch,
                ui.text(roles[index]).color(chosen ? Role::highlight : Role::name)));
        }
        qubix::Color color = color_of(shown, role);
        ui.add(ui.column().grow().padding_x(Space::tiny).children(
            columns,
            ui.spacer(),
            ui.textf("{}  {} = #{:02X}{:02X}{:02X}", qubix::theme_name(themes[theme]), roles[role], color.r, color.g, color.b).padding_x(Space::small)));
    }
};

constexpr std::string_view api[] = {"Theme", "BuiltInTheme", "Role"};
constexpr std::string_view terms[] = {"colour role", "color", "theme.main", "highlight"};
} // namespace

extern constexpr Demo demo = Demo::of<Palette>({
    .info = {
        .name = "Palette",
        .category = Category::style,
        .kind = Kind::helper,
        .api = api,
        .terms = terms,
        .use = "Ask for a role such as main or highlight. The theme picks the colour.",
        .keys = "F/X selects a role. Z/C switches the default and orange themes.",
        .result = "The same role has another colour in each theme. The code stays.",
    },
    .file = "palette",
});

} // namespace palette
