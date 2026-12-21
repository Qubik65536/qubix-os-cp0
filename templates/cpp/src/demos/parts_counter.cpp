// Parts counter: a small app. Count three kinds of parts and reset with a confirmation.
#include "../demo.hpp"

#include <algorithm>
#include <array>
#include <cstdint>
#include <string_view>

namespace parts_counter {
namespace {
using qubix::Space;

constexpr std::string_view parts[] = {"Screws", "Washers", "Nuts"};
/// The question has one answer; Esc keeps the counts.
constexpr std::string_view answers[] = {"Reset"};
constexpr qubix::TabsState reset_focus{};

struct PartsCounter {
    std::array<uint32_t, std::size(parts)> counts = {4, 2, 1};
    qubix::ListState list{.wrap = true};
    bool confirming = false;

    Reply handle_key(const qubix::Key &key) {
        if (!key.down) return Reply::stay;
        if (confirming) {
            if (qubix::is(key, QUBIX_KEY_ENTER)) counts.fill(0);
            if (qubix::is(key, QUBIX_KEY_ENTER) || qubix::is(key, QUBIX_KEY_ESC)) confirming = false;
            return Reply::stay;
        }
        if (qubix::is(key, QUBIX_KEY_ESC)) return Reply::leave;
        if (qubix::is(key, QUBIX_KEY_BACKSPACE)) confirming = true;
        uint32_t &count = counts[list.selected];
        if (auto to = qubix::nav(key)) switch (*to) {
            case qubix::Nav::up:
            case qubix::Nav::down: list.handle_key(key, std::size(parts)); break;
            case qubix::Nav::left: count = count > 0 ? count - 1 : 0; break;
            case qubix::Nav::right: count = std::min(count + 1, 999u); break;
            case qubix::Nav::enter:
            case qubix::Nav::back: break;
            }
        return Reply::stay;
    }

    void view(qubix::Ui &ui) const {
        ui.title("parts");
        if (confirming) {
            ui.hints({
                {"ent", "reset"},
                {"esc", "keep"},
            });
        } else {
            ui.hints({
                {"f/x", "part"},
                {"z/c", "-/+"},
                {"bksp", "reset"},
            });
        }
        std::array<qubix::ListItem, std::size(parts)> items;
        uint32_t total = 0;
        for (size_t index = 0; index < std::size(parts); index++) {
            items[index] = {.label = parts[index], .value = ui.print("{}", counts[index])};
            total += counts[index];
        }
        ui.add(ui.list(list, items), ui.textf("{} parts in total", total).padding(Space::small));
        if (confirming) ui.dialog("Reset all counts?", answers, reset_focus);
    }
};

constexpr std::string_view api[] = {"ui.list", "ListState", "ui.dialog"};
constexpr std::string_view terms[] = {"counter", "confirm", "inventory"};
} // namespace

extern constexpr Demo demo = Demo::of<PartsCounter>({
    .info = {
        .name = "Parts counter",
        .category = Category::recipes,
        .kind = Kind::recipe,
        .api = api,
        .terms = terms,
        .use = "A list, values that change in place, and a question before losing data.",
        .keys = "F/X picks a part, Z/C counts. Backspace asks to reset; Esc cancels.",
        .result = "Cancelling keeps every count. The total follows each change.",
    },
    .file = "parts_counter",
});

} // namespace parts_counter
