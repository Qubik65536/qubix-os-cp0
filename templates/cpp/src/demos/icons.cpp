// Icons: the kit's 24 by 24 icons, one at a time at its real size.
#include "../demo.hpp"

#include <string_view>

namespace icons {
namespace {
using qubix::Role;
using qubix::Space;

struct Icons {
    int shown = 0;

    Reply handle_key(const qubix::Key &key) {
        if (!key.down) return Reply::stay;
        if (qubix::is(key, QUBIX_KEY_ESC)) return Reply::leave;
        int count = qubix::icon_count();
        if (auto to = qubix::nav(key)) switch (*to) {
            case qubix::Nav::left:
            case qubix::Nav::up: shown = (shown + count - 1) % count; break;
            case qubix::Nav::right:
            case qubix::Nav::down: shown = (shown + 1) % count; break;
            default: break;
            }
        return Reply::stay;
    }

    void view(qubix::Ui &ui) const {
        ui.hints({
            {"z/c", "browse"},
            {"esc", "back"},
        });
        // Centred on the screen, not scaled: icons are drawn pixel for pixel. The space above
        // and the names below share the room, so the icon stays in the middle.
        ui.add(ui.column().grow().alignment(qubix::Align::center).children(
            ui.spacer(),
            ui.icon(shown).color(Role::icon),
            ui.column().grow().alignment(qubix::Align::center).padding_top(Space::medium).gap(Space::small).children(
                ui.text(qubix::icon_name(shown)).color(Role::name),
                ui.textf("{} of {}", shown + 1, qubix::icon_count()))));
    }
};

constexpr std::string_view api[] = {"ui.icon", "Icon"};
constexpr std::string_view terms[] = {"icon.draw", "kit/assets/icons", "icon.txt"};
} // namespace

extern constexpr Demo demo = Demo::of<Icons>({
    .info = {
        .name = "Icons",
        .category = Category::style,
        .kind = Kind::component,
        .api = api,
        .terms = terms,
        .use = "Icons are text files where # is a pixel, like your app's icon.txt. The kit's are in kit/assets/icons.",
        .keys = "Z/C browses every icon.",
        .result = "Each icon is centred at 24 by 24 and drawn in the icon role.",
    },
    .file = "icons",
});

} // namespace icons
