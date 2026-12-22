// Page dots: which page of several is showing, at the right of the hint bar. The pages turn with L
// and M and go round, as on Home.
#include "../demo.hpp"

#include <algorithm>
#include <cstdint>
#include <string_view>

namespace page_dots {
namespace {
using qubix::Role;
using qubix::Space;

constexpr std::string_view labels[] = {"Page  l/m", "Pages  f/x"};
constexpr uint32_t most = 6;

struct PageDots {
    qubix::TabsState pages{.pages = true};
    uint32_t count = 3;

    Reply handle_key(const qubix::Key &key) {
        if (pages.handle_key(key, count)) return Reply::stay;
        if (!key.down) return Reply::stay;
        auto to = qubix::nav(key);
        if (!to) return Reply::stay;
        switch (*to) {
        case qubix::Nav::up: count = std::min(count + 1, most); break;
        case qubix::Nav::down:
            count = std::max(count - 1, 1u);
            pages.selected = std::min<size_t>(pages.selected, count - 1);
            break;
        case qubix::Nav::left:
        case qubix::Nav::right:
        case qubix::Nav::enter: break;
        case qubix::Nav::back: return Reply::leave;
        }
        return Reply::stay;
    }

    void view(qubix::Ui &ui) const {
        ui.hints({
            {"l/m", "page"},
            {"f/x", "pages"},
        });
        ui.pages(count, static_cast<uint32_t>(pages.selected));
        const std::string_view values[] = {
            ui.print("{} of {}", pages.selected + 1, count),
            ui.print("{}", count),
        };
        ui.add(ui.column().padding(Space::small).gap(Space::large).children(
                   ui.text("pages: a count and the current one").color(Role::highlight),
                   ui.description_list(labels, values)),
               ui.spacer(),
               // Over the dots, at the right end of the hint bar.
               ui.row().justify(qubix::Justify::end).padding(Space::small).child(ui.text("live demo  v").color(Role::highlight)));
    }
};

constexpr std::string_view api[] = {"ui.pages", "PageIndicator", "TabsState.pages"};
constexpr std::string_view terms[] = {"drawHintBar"};
} // namespace

extern constexpr Demo demo = Demo::of<PageDots>({
    .info = {
        .name = "Page dots",
        .category = Category::widgets,
        .kind = Kind::component,
        .api = api,
        .terms = terms,
        .use = "Shows that a screen has more pages, and which one you are on.",
        .keys = "L/M or Z/C turns the pages, which go round. F/X adds or removes one, up to six.",
        .result = "The highlighted dot follows the page. A held key stops at the last one.",
    },
    .file = "page_dots",
});

} // namespace page_dots
