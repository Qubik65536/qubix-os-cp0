// Form: two fields and a save, with validation that keeps the last good value.
#include "../demo.hpp"

#include <cstdint>
#include <optional>
#include <string_view>

namespace form {
namespace {
using qubix::Role;
using qubix::Space;

enum class Field { name, quantity, save };

/// The focus moved forward by some fields, past the last to the first.
Field moved(Field focus, int by) { return static_cast<Field>((static_cast<int>(focus) + by) % 3); }

/// A label and its field: a text field with the focus, its text without.
qubix::Element line(qubix::Ui &ui, std::string_view label, int32_t width, const qubix::Field &field, bool focused) {
    return ui.row().height(qubix::field_height).alignment(qubix::Align::center).gap(Space::large).padding_left(Space::small).children(
        ui.text(label).width(width).color(focused ? Role::highlight : Role::text),
        focused ? ui.input(field, ">") : ui.text(field.text()).color(Role::name).padding_left(Space::medium));
}

/// Reads a whole number as the Zig template does: an optional sign, then digits with
/// underscores only between them.
std::optional<uint32_t> whole_number(std::string_view text) {
    bool negative = !text.empty() && text.front() == '-';
    if (!text.empty() && (text.front() == '+' || negative)) text.remove_prefix(1);
    if (text.empty() || text.front() == '_' || text.back() == '_') return std::nullopt;
    uint64_t value = 0;
    for (char digit : text) {
        if (digit == '_') continue;
        if (digit < '0' || digit > '9') return std::nullopt;
        value = value * 10 + static_cast<uint64_t>(digit - '0');
        if (value > UINT32_MAX) return std::nullopt;
    }
    // Only zero has a minus sign that an unsigned number can keep.
    if (negative && value != 0) return std::nullopt;
    return static_cast<uint32_t>(value);
}

struct Form {
    qubix::Field name{16};
    qubix::Field quantity{5};
    Field focus = Field::name;
    uint32_t saved = 12;
    std::string_view message;

    Form() {
        name.set_text("Washers");
        quantity.set_text("12");
    }

    /// The text field with the focus, if the focus is on one.
    qubix::Field *field() { return focus == Field::name ? &name : focus == Field::quantity ? &quantity : nullptr; }

    /// A field that loses the focus drops a word being spelled, so it can't reach the next.
    void move_focus(int by) {
        if (qubix::Field *left = field()) left->leave();
        focus = moved(focus, by);
    }

    void save() {
        auto value = whole_number(quantity.text());
        if (!value) {
            message = "Quantity must be a whole number. The last one is kept.";
            return;
        }
        if (name.text().empty()) {
            message = "A part needs a name.";
            return;
        }
        saved = *value;
        message = "Saved.";
    }

    /// The focused field gets every key first, releases too, as in the catalogue's search: it
    /// types Space, and Ctrl+Space switches it to Pinyin. Moving the focus repeats while a key
    /// is held; Enter and Esc act once for each press.
    Reply handle_key(const qubix::Key &key) {
        if (qubix::Field *typing = field()) {
            switch (typing->key(key)) {
            case qubix::FieldOutcome::changed: message = {}; return Reply::stay;
            case qubix::FieldOutcome::used: return Reply::stay;
            case qubix::FieldOutcome::ignored: break;
            }
        }
        if (!key.down) return Reply::stay;
        if (qubix::is(key, QUBIX_KEY_TAB) || qubix::is(key, QUBIX_KEY_DOWN)) move_focus(1);
        else if (qubix::is(key, QUBIX_KEY_UP)) move_focus(2);
        else if (key.repeat) return Reply::stay;
        else if (qubix::is(key, QUBIX_KEY_ESC)) return Reply::leave;
        else if (qubix::is(key, QUBIX_KEY_ENTER)) {
            if (focus == Field::save) save();
            else move_focus(1);
        }
        return Reply::stay;
    }

    void view(qubix::Ui &ui) const {
        ui.hints({
            {"Tab", "Field"},
            {"Ent", "Next or Save"},
            {"Esc", "Back"},
        });
        int32_t width = qubix::text_width("Quantity");
        ui.add(line(ui, "Part", width, name, focus == Field::name),
               line(ui, "Quantity", width, quantity, focus == Field::quantity),
               ui.list_row({.label = "Save"}, focus == Field::save),
               ui.column().padding_x(Space::small).gap(Space::small).children(
                   ui.textf("Stored: {}", saved),
                   ui.text(message).wrap().color(Role::name)));
    }
};

constexpr std::string_view api[] = {"TextField", "ui.input", "ui.listRow"};
constexpr std::string_view terms[] = {"validation", "fields", "tab", "save"};
} // namespace

extern constexpr Demo demo = Demo::of<Form>({
    .info = {
        .name = "Form",
        .category = Category::recipes,
        .kind = Kind::recipe,
        .api = api,
        .terms = terms,
        .use = "Fill several fields, with Tab between them and checks before saving.",
        .keys = "Tab to Quantity, type x, then Save with Enter. Fix it and save again. Ctrl+Space types Pinyin.",
        .result = "An invalid quantity is refused and the stored value stays.",
    },
    .file = "form",
});

} // namespace form
