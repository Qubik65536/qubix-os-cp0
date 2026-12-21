// Select: a closed field that opens a list. Esc cancels a change not yet saved.
#include "../demo.hpp"
#include "../control.hpp"

#include <span>
#include <string_view>

namespace select_ {
namespace {
using control::Control;
using qubix::Role;
using qubix::Space;

enum class State { normal, short_names, disabled };
constexpr std::string_view states[] = {"Normal", "Short names", "Disabled"};
constexpr std::string_view long_names[] = {"Default", "Orange"};
constexpr std::string_view short_names[] = {"Def", "Org"};
constexpr qubix::Hint open_hints[] = {
    {"f/x", "move"},
    {"ent", "save"},
    {"esc", "cancel"},
};
constexpr qubix::Hint closed_hints[] = {{"ent", "open"}};

struct Select {
    Control<State> control{states};
    size_t saved = 0;
    bool open = false;
    /// The choice in the open list, not yet saved.
    qubix::TabsState choice{.vertical = true};

    std::span<const std::string_view> names() const {
        if (control.state() == State::short_names) return short_names;
        return long_names;
    }

    /// While open, F/X move, Enter saves and Esc cancels; Esc doesn't leave.
    void handle_open(const qubix::Key &key) {
        if (qubix::is(key, QUBIX_KEY_ESC)) {
            open = false;
            control.result = "Cancelled";
        } else if (qubix::is(key, QUBIX_KEY_ENTER)) {
            saved = choice.selected;
            open = false;
            control.result = "Saved";
        } else {
            choice.handle_key(key, std::size(long_names));
        }
    }

    Reply handle_key(const qubix::Key &key) {
        if (!key.down) return Reply::stay;
        if (open) {
            handle_open(key);
            return Reply::stay;
        }
        if (auto reply = control.handle_key(key)) return *reply;
        if (!qubix::is(key, QUBIX_KEY_ENTER) || control.refused()) return Reply::stay;
        choice.selected = saved;
        open = true;
        control.result = {};
        return Reply::stay;
    }

    void view(qubix::Ui &ui) const {
        bool disabled = control.disabled();
        auto hints = open ? std::span<const qubix::Hint>(open_hints) : std::span<const qubix::Hint>(closed_hints);
        control.view(ui, hints, ui.row().gap(Space::large).alignment(qubix::Align::center).disabled(disabled).children(
            ui.text("Theme").color(Role::name),
            ui.select(names(), saved, {.open = open ? &choice : nullptr, .disabled = disabled})));
    }
};

constexpr std::string_view api[] = {"ui.select", "TabsState"};
constexpr std::string_view terms[] = {"dropdown", "combo box", "picker", "list box"};
} // namespace

extern constexpr Demo demo = Demo::of<Select>({
    .info = {
        .name = "Select",
        .category = Category::fields,
        .kind = Kind::component,
        .api = api,
        .terms = terms,
        .use = "One of many choices, such as a theme.",
        .keys = "Enter opens, F/X moves, Enter saves. Esc cancels while open.",
        .result = "Cancelling keeps the saved choice. Esc leaves only when closed.",
    },
    .file = "select",
});

} // namespace select_
