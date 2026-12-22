// Key hints: the keys of a screen and what they do, at the bottom, and the help that lists them all.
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
    /// The keys without a hint, which only the help lists.
    std::span<const qubix::Hint> others;
    std::optional<Pages> pages = std::nullopt;
};

constexpr qubix::Hint home[] = {
    {"Ent", "Open"},
    {"FXZC", "Move"},
    {"Spc", "Find"},
};
constexpr qubix::Hint home_others[] = {
    {"1-6", "Open a Tile"},
    {"D", "Quick Controls"},
};
constexpr qubix::Hint search[] = {
    {"Ent", "Open"},
    {"Esc", "Back"},
};
constexpr qubix::Hint search_others[] = {
    {"Ctrl+Spc", "Input Language"},
};
constexpr qubix::Hint app[] = {
    {"Ent", "Act"},
    {"F/X", "State"},
    {"Fn+H", "Help"},
};
constexpr qubix::Hint app_others[] = {
    {"Ctrl+S", "Save"},
    {"Ctrl+Z", "Undo"},
};
/// The keys of three screens, to compare.
constexpr Screen screens[] = {{"Home", home, home_others, Pages{2, 0}}, {"Search", search, search_others}, {"An App", app, app_others}};

struct KeyHints {
    qubix::TabsState shown;

    Reply handle_key(const qubix::Key &key) {
        if (key.down && qubix::is(key, QUBIX_KEY_ESC)) return Reply::leave;
        if (key.down && !key.repeat && qubix::is(key, QUBIX_KEY_ENTER)) qubix::open_help();
        shown.handle_key(key, std::size(screens));
        return Reply::stay;
    }

    void view(qubix::Ui &ui) const {
        const Screen &screen = screens[shown.selected];
        ui.hints(screen.hints);
        ui.help(screen.others);
        if (screen.pages) ui.pages(screen.pages->count, screen.pages->current);
        ui.add(ui.column().padding(Space::small).gap(Space::medium).children(
                   ui.textf("{}  {} of {}", screen.name, shown.selected + 1, std::size(screens)).color(Role::highlight),
                   ui.text("Z/C compares screens. Each bar is a hint bar with its own keys. Enter opens the screen's help, as Fn+H does in an app.").wrap().color(Role::name)),
               ui.spacer(),
               ui.text("Live Demo: Hint Bar  v").color(Role::highlight).padding(Space::small));
    }
};

constexpr std::string_view api[] = {"ui.hints", "ui.help", "help.open", "drawHintBar", "Hint"};
constexpr std::string_view terms[] = {"hint bar"};
} // namespace

extern constexpr Demo demo = Demo::of<KeyHints>({
    .info = {
        .name = "Key Hints",
        .category = Category::widgets,
        .kind = Kind::component,
        .api = api,
        .terms = terms,
        .use = "Show the keys a screen answers to, so nobody has to remember them.",
        .keys = "Z/C compares Home, Search and an app. Enter opens their help.",
        .result = "Badges show the keys, with actions beside them and page dots at the right. The help lists all.",
    },
    .file = "key_hints",
});

} // namespace key_hints
