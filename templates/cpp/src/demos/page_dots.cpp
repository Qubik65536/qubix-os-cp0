// Page dots: which page of several is showing, at the right of the hint bar.
#include "../demo.hpp"

#include <algorithm>
#include <cstdint>
#include <string_view>

namespace page_dots {
namespace {
using qubix::Role;
using qubix::Space;

constexpr std::string_view labels[] = {"Page  z/c", "Pages  f/x"};
constexpr uint32_t most = 6;

struct PageDots {
    uint32_t count = 3;
    uint32_t current = 0;

    Reply handle_key(const qubix::Key &key) {
        if (!key.down) return Reply::stay;
        auto to = qubix::nav(key);
        if (!to) return Reply::stay;
        switch (*to) {
        case qubix::Nav::left: current = current > 0 ? current - 1 : 0; break;
        case qubix::Nav::right: current = std::min(current + 1, count - 1); break;
        case qubix::Nav::up: count = std::min(count + 1, most); break;
        case qubix::Nav::down:
            count = std::max(count - 1, 1u);
            current = std::min(current, count - 1);
            break;
        case qubix::Nav::enter: break;
        case qubix::Nav::back: return Reply::leave;
        }
        return Reply::stay;
    }

    void view(qubix::Ui &ui) const {
        ui.hints({
            {"z/c", "page"},
            {"f/x", "pages"},
        });
        ui.pages(count, current);
        const std::string_view values[] = {
            ui.print("{} of {}", current + 1, count),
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

constexpr std::string_view api[] = {"ui.pages", "PageIndicator"};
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
        .keys = "Z/C changes the page. F/X adds or removes pages, from one to six.",
        .result = "The highlighted dot follows the page. One page still shows one dot.",
    },
    .file = "page_dots",
});

} // namespace page_dots
