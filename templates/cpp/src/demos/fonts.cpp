// Fonts: the three sizes of the kit's monospaced font.
#include "../demo.hpp"
#include "../ui.hpp"

#include <string_view>

namespace fonts {
namespace {
struct Choice {
    std::string_view name;
    qubix::Font font;
};
// The names the kit gives the three sizes.
constexpr Choice fonts[] = {{"kit.small", qubix::Font::small}, {"kit.mono", qubix::Font::mono}, {"kit.clock", qubix::Font::clock}};

int chosen = 1;

Reply handle_key(const qubix::Key &key) {
    if (!key.down) return Reply::stay;
    if (qubix::is(key, QUBIX_KEY_ESC)) return Reply::leave;
    if (auto to = ui::direction(key)) switch (*to) {
        case ui::Direction::left:
        case ui::Direction::up: chosen = (chosen + 2) % 3; break;
        case ui::Direction::right:
        case ui::Direction::down: chosen = (chosen + 1) % 3; break;
        }
    return Reply::stay;
}

void render(qubix::Canvas &canvas, const qubix::Context &context) {
    const qubix::Theme &theme = *context.theme;
    const Choice &choice = fonts[chosen];
    canvas.text(ui::left, 36, "14:07 Qubix", theme.name, choice.font);
    canvas.text(ui::left, 84, choice.name, theme.highlight);
    int advance = qubix::text_width("x", choice.font);
    canvas.text(ui::left, 102, ui::format("advance %d  cap height %d", advance, qubix::text_height(choice.font)), theme.text);
    canvas.text(ui::left, 120, ui::format("%d characters a line", qubix::width / advance), theme.text);
    canvas.title_bar("fonts");
    static constexpr qubix::Hint hints[] = {{"z/c", "font"}, {"esc", "back"}};
    canvas.hint_bar(hints);
}

constexpr std::string_view terms[] = {"mono", "small", "clock", "Font", "measure", "text"};
} // namespace

extern constexpr Demo demo{
    .info = {
        .name = "Fonts",
        .category = Category::style,
        .terms = terms,
        .use = "One typeface in three sizes: small labels, body text and the big clock.",
        .keys = "Z/C switches between small, mono and clock.",
        .result = "Mono fits 40 characters on a line. Measures stay the same at every scale.",
    },
    .file = "fonts",
    .handle_key = handle_key,
    .render = render,
};

} // namespace fonts
