// Alignment: text from the left, centred, or from the right.
#include "../demo.hpp"
#include "../ui.hpp"

#include <string_view>

namespace alignment {
namespace {
enum class Alignment { left, centre, right };

constexpr std::string_view sample = "Battery 82%";

Alignment alignment = Alignment::left;

Reply handle_key(const qubix::Key &key) {
    if (!key.down) return Reply::stay;
    if (qubix::is(key, QUBIX_KEY_ESC)) return Reply::leave;
    auto to = ui::direction(key);
    if (to == ui::Direction::left) alignment = alignment == Alignment::right ? Alignment::centre : Alignment::left;
    if (to == ui::Direction::right) alignment = alignment == Alignment::left ? Alignment::centre : Alignment::right;
    return Reply::stay;
}

void render(qubix::Canvas &canvas, const qubix::Context &context) {
    const qubix::Theme &theme = *context.theme;
    qubix::Rect box{20, 40, 280, 30};
    canvas.stroke(box, 1, theme.main);
    int y = box.y + 10;
    std::string_view code;
    switch (alignment) {
    case Alignment::left:
        canvas.text(box.x + 8, y, sample, theme.name);
        code = "starts at x";
        break;
    case Alignment::centre:
        canvas.text(box.x + (box.w - qubix::text_width(sample)) / 2, y, sample, theme.name);
        code = "x + (width - text width) / 2";
        break;
    case Alignment::right:
        canvas.text_right(box.x + box.w - 8, y, sample, theme.name);
        code = "ends at the right edge";
        break;
    }
    canvas.text(20, 90, code, theme.highlight);
    canvas.title_bar("alignment");
    static constexpr qubix::Hint hints[] = {{"z/c", "align"}, {"esc", "back"}};
    canvas.hint_bar(hints);
}

constexpr std::string_view terms[] = {"drawRightAligned", "measure", "centre", "center"};
} // namespace

extern constexpr Demo demo{
    .info = {
        .name = "Alignment",
        .category = Category::style,
        .terms = terms,
        .use = "Numbers line up on the right, titles on the left, single words in the middle.",
        .keys = "Z/C moves the text left, centre and right.",
        .result = "measure gives the width, so centring is plain arithmetic.",
    },
    .file = "alignment",
    .handle_key = handle_key,
    .render = render,
};

} // namespace alignment
