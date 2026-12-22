// Tiles: a full Home grid, six tiles a page, with the same movement as Home.
#include "../demo.hpp"
#include "../ui.hpp"

#include <algorithm>
#include <string_view>

namespace tiles {
namespace {
using qubix::Role;
using qubix::Space;
// The view's Ui is called ui, so the catalogue's page turning goes by another name.
namespace paging = ui;

struct App {
    int icon;
    std::string_view name;
};
constexpr App apps[] = {
    {QUBIX_ICON_SETTINGS, "Settings"},
    {QUBIX_ICON_FILES, "Files"},
    {QUBIX_ICON_TERMINAL, "Terminal"},
    {QUBIX_ICON_NETWORK, "Network"},
    {QUBIX_ICON_SSH, "SSH"},
    {QUBIX_ICON_KEYBOARD, "Keyboard"},
    {QUBIX_ICON_GPS, "GPS"},
    {QUBIX_ICON_MESSAGES, "Messages"},
    {QUBIX_ICON_LISTENER, "Listener"},
    {QUBIX_ICON_NFC, "NFC"},
};
constexpr int count = std::size(apps);

struct Tiles {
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
        if (auto to = paging::direction(key)) selected = paging::turn_page(selected, *to, count);
        return Reply::stay;
    }

    /// Two rows of three, spaced as on Home.
    qubix::Element grid(qubix::Ui &ui) const {
        int first = selected / paging::per_page * paging::per_page;
        auto rows = ui.column().gap(Space::small);
        qubix::Element row;
        for (int index = first; index < std::min(first + paging::per_page, count); index++) {
            if (index % paging::columns == 0) {
                row = ui.row().gap(qubix::px(qubix::screen_gap));
                rows.child(row);
            }
            row.child(ui.tile(apps[index].icon, apps[index].name, index == selected));
        }
        return rows;
    }

    void view(qubix::Ui &ui) const {
        if (opened) {
            ui.title(apps[selected].name);
            ui.hint("Esc", "Back");
            ui.add(ui.text("This is a placeholder for the app. Esc returns to the same tile.").wrap().color(Role::name).padding(Space::medium));
            return;
        }
        ui.title("qubix@cp0:~$");
        ui.hints({
            {"Ent", "Open"},
            {"FXZC", "Move"},
            {"Esc", "Back"},
        });
        ui.pages((count + paging::per_page - 1) / paging::per_page, selected / paging::per_page);
        ui.add(grid(ui));
    }
};

constexpr std::string_view api[] = {"ui.tile", "drawTile", "ui.pages"};
constexpr std::string_view terms[] = {"grid", "home"};
} // namespace

extern constexpr Demo demo = Demo::of<Tiles>({
    .info = {
        .name = "Tiles",
        .category = Category::widgets,
        .kind = Kind::component,
        .api = api,
        .terms = terms,
        .use = "Show a launcher-style grid: big targets that four keys reach.",
        .keys = "F/X/Z/C move, across the page edge too. Enter opens, Esc returns.",
        .result = "A short last row ends at its last tile. The selection survives the placeholder.",
    },
    .file = "tiles",
});

} // namespace tiles
