// Key hints: the keys of a screen and what they do, at the bottom.
#include "../demo.hpp"

#include <optional>
#include <span>
#include <string_view>

namespace key_hints {
namespace {
using qubix::Role;
using qubix::Space;

struct Pages {
    uint32_t count, current;
};
struct Screen {
    std::string_view name;
    std::span<const qubix::Hint> hints;
    std::optional<Pages> pages = std::nullopt;
};

constexpr qubix::Hint home[] = {
    {"ent", "open"},
    {"fxzc", "move"},
    {"spc", "find"},
};
constexpr qubix::Hint search[] = {
    {"ent", "open"},
    {"esc", "back"},
};
constexpr qubix::Hint app[] = {
    {"ent", "act"},
    {"f/x", "state"},
    {"fn+h", "help"},
};
/// The hint bars of three screens, to compare.
constexpr Screen screens[] = {{"Home", home, Pages{2, 0}}, {"Search", search}, {"An app", app}};

struct KeyHints {
    qubix::TabsState shown;

    Reply handle_key(const qubix::Key &key) {
        if (key.down && qubix::is(key, QUBIX_KEY_ESC)) return Reply::leave;
        shown.handle_key(key, std::size(screens));
        return Reply::stay;
    }

    void view(qubix::Ui &ui) const {
        const Screen &screen = screens[shown.selected];
        ui.hints(screen.hints);
        if (screen.pages) ui.pages(screen.pages->count, screen.pages->current);
        ui.add(ui.column().padding(Space::small).gap(Space::medium).children(
                   ui.textf("{}  {} of {}", screen.name, shown.selected + 1, std::size(screens)).color(Role::highlight),
                   ui.text("Z/C compares screens. Each bar is a hint bar with its own keys. Esc goes back.").wrap().color(Role::name)),
               ui.spacer(),
               ui.text("live demo: hint bar  v").color(Role::highlight).padding(Space::small));
    }
};

constexpr std::string_view api[] = {"ui.hints", "drawHintBar", "Hint"};
constexpr std::string_view terms[] = {"hint bar"};
} // namespace

extern constexpr Demo demo = Demo::of<KeyHints>({
    .info = {
        .name = "Key hints",
        .category = Category::widgets,
        .kind = Kind::component,
        .api = api,
        .terms = terms,
        .use = "The keys a screen answers to, so nobody has to remember them.",
        .keys = "Z/C switches between Home, Search and an app.",
        .result = "Short key names in badges, actions beside them, page dots at the right end.",
    },
    .file = "key_hints",
});

} // namespace key_hints
