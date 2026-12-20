// Page dots: which page of several is showing, at the right of the hint bar.
#include "../demo.hpp"
#include "../ui.hpp"

#include <cstdio>
#include <string_view>

namespace page_dots {
namespace {
int count = 3, current = 0;

Reply handle_key(const qubix::Key &key) {
    if (!key.down) return Reply::stay;
    if (qubix::is(key, QUBIX_KEY_ESC)) return Reply::leave;
    if (auto to = ui::direction(key)) switch (*to) {
        case ui::Direction::left: current = current > 0 ? current - 1 : 0; break;
        case ui::Direction::right: current = current + 1 < count ? current + 1 : current; break;
        case ui::Direction::up: count = count < 6 ? count + 1 : 6; break;
        case ui::Direction::down:
            count = count > 1 ? count - 1 : 1;
            current = current < count ? current : count - 1;
            break;
        }
    return Reply::stay;
}

void render(qubix::Canvas &canvas, const qubix::Context &context) {
    const qubix::Theme &theme = *context.theme;
    canvas.title_bar("page dots");
    char page[16], pages[8];
    std::snprintf(page, sizeof page, "%d of %d", current + 1, count);
    std::snprintf(pages, sizeof pages, "%d", count);
    ui::readout(canvas, theme, 0, "Page  z/c", page);
    ui::readout(canvas, theme, 1, "Pages  f/x", pages);
    canvas.text(ui::left, 26, "pages: a count and the current one", theme.highlight);
    canvas.text(220, 138, "live demo  v", theme.highlight);
    static constexpr qubix::Hint hints[] = {{"z/c", "page"}, {"f/x", "pages"}};
    canvas.hint_bar(hints, static_cast<uint32_t>(count), static_cast<uint32_t>(current));
}

constexpr std::string_view terms[] = {"PageIndicator", "pages", "drawHintBar"};
} // namespace

extern constexpr Demo demo{
    .info = {
        .name = "Page dots",
        .category = Category::widgets,
        .terms = terms,
        .use = "Shows that a screen has more pages, and which one you are on.",
        .keys = "Z/C changes the page. F/X adds or removes pages, from one to six.",
        .result = "The highlighted dot follows the page. One page still shows one dot.",
    },
    .file = "page_dots",
    .handle_key = handle_key,
    .render = render,
};

} // namespace page_dots
