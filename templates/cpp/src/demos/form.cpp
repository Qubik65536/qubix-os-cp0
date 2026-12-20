// Form: two fields and a save, with validation that keeps the last good value.
#include "../demo.hpp"
#include "../ui.hpp"

#include <cstdint>
#include <optional>
#include <string>
#include <string_view>

namespace form {
namespace {
enum Field { name_field, quantity_field, save_field };

std::string name = "Washers", quantity = "12";
int focus = name_field;
unsigned saved = 12;
std::string_view message;

/// Reads a whole number: an optional sign, then digits with underscores only between them.
std::optional<unsigned> whole_number(std::string_view text) {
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
    return static_cast<unsigned>(value);
}

void save() {
    auto value = whole_number(quantity);
    if (!value) {
        message = "Quantity must be a whole number. Kept the last one.";
        return;
    }
    if (name.empty()) {
        message = "A part needs a name.";
        return;
    }
    saved = *value;
    message = "Saved.";
}

void edit(std::string &text, size_t most, const qubix::Key &key) {
    if (qubix::is_character(key)) {
        if (text.size() < most && !key.ctrl) text.push_back(static_cast<char>(key.character));
    } else if (qubix::is(key, QUBIX_KEY_BACKSPACE) && !text.empty()) {
        text.pop_back();
    }
}

Reply handle_key(const qubix::Key &key) {
    if (!key.down) return Reply::stay;
    if (qubix::is(key, QUBIX_KEY_ESC)) return Reply::leave;
    if (qubix::is(key, QUBIX_KEY_TAB) || qubix::is(key, QUBIX_KEY_DOWN)) {
        focus = (focus + 1) % 3;
        return Reply::stay;
    }
    if (qubix::is(key, QUBIX_KEY_UP)) {
        focus = (focus + 2) % 3;
        return Reply::stay;
    }
    if (qubix::is(key, QUBIX_KEY_ENTER)) {
        if (focus == save_field) save();
        else focus++;
        return Reply::stay;
    }
    if (focus == name_field) edit(name, 16, key);
    if (focus == quantity_field) edit(quantity, 5, key);
    message = {};
    return Reply::stay;
}

void render(qubix::Canvas &canvas, const qubix::Context &context) {
    const qubix::Theme &theme = *context.theme;
    canvas.text(ui::left, 26, "Part", focus == name_field ? theme.highlight : theme.text);
    if (focus == name_field) canvas.text_field({70, 21, 246, 20}, ">", name);
    else canvas.text(86, 26, name, theme.name);
    canvas.text(ui::left, 52, "Quantity", focus == quantity_field ? theme.highlight : theme.text);
    if (focus == quantity_field) canvas.text_field({86, 47, 230, 20}, ">", quantity);
    else canvas.text(102, 52, quantity, theme.name);
    canvas.list_item({4, 74, 312, 24}, qubix::none, "Save", focus == save_field);
    canvas.text(ui::left, 106, ui::format("stored: %u", saved), theme.text);
    ui::paragraph(canvas, 122, message, theme.name);
    canvas.title_bar("form");
    static constexpr qubix::Hint hints[] = {{"tab", "field"}, {"ent", "next or save"}, {"esc", "back"}};
    canvas.hint_bar(hints);
}

constexpr std::string_view terms[] = {"validation", "fields", "tab", "save"};
} // namespace

extern constexpr Demo demo{
    .info = {
        .name = "Form",
        .category = Category::recipes,
        .terms = terms,
        .use = "Several fields, Tab between them, and checks before saving.",
        .keys = "Tab to Quantity, type x, then Save with Enter. Fix it and save again.",
        .result = "An invalid quantity is refused and the stored value stays.",
    },
    .file = "form",
    .handle_key = handle_key,
    .render = render,
};

} // namespace form
