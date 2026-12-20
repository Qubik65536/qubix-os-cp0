// Key hints: the keys of a screen and what they do, at the bottom.
#include "../demo.hpp"
#include "../ui.hpp"

#include <cstdio>
#include <string_view>

namespace key_hints {
namespace {
struct Screen {
    std::string_view name;
    std::span<const qubix::Hint> hints;
    uint32_t pages;
};

constexpr qubix::Hint home[] = {{"ent", "open"}, {"fxzc", "move"}, {"spc", "find"}};
constexpr qubix::Hint find[] = {{"ent", "open"}, {"esc", "back"}};
constexpr qubix::Hint app[] = {{"ent", "act"}, {"f/x", "state"}, {"fn+h", "help"}};
constexpr Screen screens[] = {{"Home", home, 2}, {"Search", find, 0}, {"An app", app, 0}};
constexpr int count = 3;

int shown = 0;

Reply handle_key(const qubix::Key &key) {
    if (!key.down) return Reply::stay;
    if (qubix::is(key, QUBIX_KEY_ESC)) return Reply::leave;
    if (auto to = ui::direction(key)) {
        if (*to == ui::Direction::left) shown = (shown + count - 1) % count;
        if (*to == ui::Direction::right) shown = (shown + 1) % count;
    }
    return Reply::stay;
}

void render(qubix::Canvas &canvas, const qubix::Context &context) {
    const qubix::Theme &theme = *context.theme;
    const Screen &screen = screens[shown];
    canvas.title_bar("key hints");
    char line[32];
    int length = std::snprintf(line, sizeof line, "%.*s  %d of %d", static_cast<int>(screen.name.size()), screen.name.data(), shown + 1, count);
    canvas.text(ui::left, 30, std::string_view(line, static_cast<size_t>(length)), theme.highlight);
    ui::paragraph(canvas, 52, "Z/C compares screens. Each bar is a hint bar with its own keys. Esc goes back.", theme.name);
    canvas.text(ui::left, 138, "live demo: hint bar  v", theme.highlight);
    canvas.hint_bar(screen.hints, screen.pages, 0);
}

constexpr std::string_view terms[] = {"drawHintBar", "hint bar", "Hint"};
} // namespace

extern constexpr Demo demo{
    .info = {
        .name = "Key hints",
        .category = Category::widgets,
        .terms = terms,
        .use = "The keys a screen answers to, so nobody has to remember them.",
        .keys = "Z/C switches between Home, Search and an app.",
        .result = "Short key names in badges, actions beside them, page dots at the right end.",
    },
    .file = "key_hints",
    .handle_key = handle_key,
    .render = render,
};

} // namespace key_hints
