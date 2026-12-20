// Tiles: a full Home grid, six tiles a page, with the same movement as Home.
#include "../demo.hpp"
#include "../ui.hpp"

#include <cstdio>
#include <string_view>

namespace tiles {
namespace {
struct App {
    int icon;
    std::string_view name;
};

constexpr App apps[] = {
    {QUBIX_ICON_SETTINGS, "settings"}, {QUBIX_ICON_FILES, "files"},       {QUBIX_ICON_TERMINAL, "terminal"},
    {QUBIX_ICON_NETWORK, "network"},   {QUBIX_ICON_SSH, "ssh"},           {QUBIX_ICON_KEYBOARD, "keyboard"},
    {QUBIX_ICON_GPS, "gps"},           {QUBIX_ICON_MESSAGES, "messages"}, {QUBIX_ICON_LISTENER, "listener"},
    {QUBIX_ICON_NFC, "nfc"},
};
constexpr int count = 10;

int selected = 0;
bool opened = false;

Reply handle_key(const qubix::Key &key) {
    if (!key.down) return Reply::stay;
    if (opened) {
        if (qubix::is(key, QUBIX_KEY_ESC)) opened = false;
        return Reply::stay;
    }
    if (qubix::is(key, QUBIX_KEY_ESC)) return Reply::leave;
    if (qubix::is(key, QUBIX_KEY_ENTER)) opened = true;
    if (auto to = ui::direction(key)) selected = ui::turn_page(selected, *to, count);
    return Reply::stay;
}

void render(qubix::Canvas &canvas, const qubix::Context &context) {
    const qubix::Theme &theme = *context.theme;
    if (opened) {
        canvas.title_bar(apps[selected].name);
        ui::paragraph(canvas, 40, "A placeholder for the app. Esc returns to the same tile.", theme.name);
        static constexpr qubix::Hint back[] = {{"esc", "back"}};
        canvas.hint_bar(back);
        return;
    }
    int page = selected / ui::per_page, first = page * ui::per_page;
    for (int index = first; index < first + ui::per_page && index < count; index++)
        canvas.tile(ui::tile_rect(index - first), apps[index].icon, apps[index].name, index == selected);
    canvas.title_bar("qubix@cp0:~$");
    static constexpr qubix::Hint hints[] = {{"ent", "open"}, {"fxzc", "move"}, {"esc", "back"}};
    canvas.hint_bar(hints, (count + ui::per_page - 1) / ui::per_page, static_cast<uint32_t>(page));
}

constexpr std::string_view terms[] = {"drawTile", "grid", "home"};
} // namespace

extern constexpr Demo demo{
    .info = {
        .name = "Tiles",
        .category = Category::widgets,
        .terms = terms,
        .use = "A launcher-style grid: big targets that four keys reach.",
        .keys = "F/X/Z/C move, also across the page edge. Enter opens a placeholder, Esc returns.",
        .result = "A short last row ends at its last tile. The selection survives the placeholder.",
    },
    .file = "tiles",
    .handle_key = handle_key,
    .render = render,
};

} // namespace tiles
