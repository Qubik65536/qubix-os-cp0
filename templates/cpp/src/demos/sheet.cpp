// Sheet: details that slide over a list, leaving a strip of it visible.
#include "../demo.hpp"
#include "../control.hpp"

#include <string_view>

namespace sheet {
namespace {
using control::Control;
using qubix::Role;
using qubix::Space;

enum class State { normal, expanded, disabled };
constexpr std::string_view states[] = {"Normal", "Expanded", "Disabled"};
constexpr std::string_view tracks[] = {"Night Train", "Harbour Lights", "Slow River"};
/// The details are those of the first track, which stays selected.
constexpr qubix::ListState first_track{};

struct Sheet {
    Control<State> control{states};
    bool open = false;

    Reply handle_key(const qubix::Key &key) {
        if (!key.down) return Reply::stay;
        if (qubix::is(key, QUBIX_KEY_ESC)) {
            if (!open) return Reply::leave;
            open = false;
            control.result = "Closed";
            return Reply::stay;
        }
        if (auto reply = control.handle_key(key)) return *reply;
        if (!qubix::is(key, QUBIX_KEY_ENTER) || control.refused()) return Reply::stay;
        open = !open;
        control.result = open ? "Details Open" : "Closed";
        return Reply::stay;
    }

    void view(qubix::Ui &ui) const {
        auto list = ui.list(first_track, tracks, {.disabled = control.disabled()}).fill_width();
        control.view(ui, {{"Ent", open ? "Close" : "Details"}}, list);
        // Expanded shows more, so it covers more of the list.
        if (open) ui.sheet(list, ui.column().gap(Space::medium).children(
            ui.text("Night Train  3:18  FLAC"),
            control.state() == State::expanded ? ui.text("Album: Platforms, 2024").color(Role::text) : qubix::Element()));
    }
};

constexpr std::string_view api[] = {"ui.sheet", "ui.list"};
constexpr std::string_view terms[] = {"bottom sheet", "details", "drawer", "panel"};
} // namespace

extern constexpr Demo demo = Demo::of<Sheet>({
    .info = {
        .name = "Sheet",
        .category = Category::views,
        .kind = Kind::component,
        .api = api,
        .terms = terms,
        .use = "Show details of one item, such as a track, without leaving the list.",
        .keys = "Enter opens or closes; Esc closes.",
        .result = "A strip of the list always stays visible above it.",
    },
    .file = "sheet",
});

} // namespace sheet
