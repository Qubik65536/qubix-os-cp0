// Fonts: the three sizes of the kit's monospaced font.
#include "../demo.hpp"

#include <string_view>

namespace fonts {
namespace {
using qubix::Role;
using qubix::Space;

/// A font, a sample that it can draw whole, and the characters it has.
struct Choice {
    std::string_view name;
    qubix::Font font;
    std::string_view sample;
    std::string_view has;
};
constexpr Choice fonts[] = {
    {"kit.small", qubix::Font::small, "14:07 Qubix", "has ASCII and Chinese."},
    {"kit.mono", qubix::Font::mono, "14:07 Qubix", "has ASCII and Chinese."},
    {"kit.clock", qubix::Font::clock, "14:07", "has 0 to 9 and : only."},
};

struct Fonts {
    size_t chosen = 1;

    Reply handle_key(const qubix::Key &key) {
        if (!key.down) return Reply::stay;
        if (qubix::is(key, QUBIX_KEY_ESC)) return Reply::leave;
        if (auto to = qubix::nav(key)) switch (*to) {
            case qubix::Nav::left:
            case qubix::Nav::up: chosen = (chosen + std::size(fonts) - 1) % std::size(fonts); break;
            case qubix::Nav::right:
            case qubix::Nav::down: chosen = (chosen + 1) % std::size(fonts); break;
            default: break;
            }
        return Reply::stay;
    }

    void view(qubix::Ui &ui) const {
        ui.hints({
            {"Z/C", "Font"},
            {"Esc", "Back"},
        });
        const Choice &choice = fonts[chosen];
        int advance = qubix::advance(choice.font);
        ui.add(ui.column().padding(Space::small).gap(Space::large).children(
            ui.text(choice.sample).font(choice.font).color(Role::name),
            ui.column().gap(Space::small).children(
                ui.textf("{}, {}", choice.name, choice.has).color(Role::highlight),
                ui.textf("Advance {}  Cap Height {}", advance, qubix::text_height(choice.font)),
                ui.textf("{} Characters a Line", qubix::width / advance))));
    }
};

constexpr std::string_view api[] = {"mono", "small", "clock", "Font"};
constexpr std::string_view terms[] = {"measure", "text"};
} // namespace

extern constexpr Demo demo = Demo::of<Fonts>({
    .info = {
        .name = "Fonts",
        .category = Category::style,
        .kind = Kind::helper,
        .api = api,
        .terms = terms,
        .use = "Write with one typeface in three sizes: small labels, body text and the big clock.",
        .keys = "Z/C switches between small, mono and clock.",
        .result = "Mono fits 40 characters a line. Clock has digits and : only.",
    },
    .file = "fonts",
});

} // namespace fonts
