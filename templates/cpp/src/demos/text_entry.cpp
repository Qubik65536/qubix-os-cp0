// Text entry: a field where plain letters type, with Backspace and a line to commit.
#include "../demo.hpp"

#include <algorithm>
#include <array>
#include <string>
#include <string_view>

namespace text_entry {
namespace {
using qubix::Role;
using qubix::Space;

constexpr size_t limit = 30;

struct TextEntry {
    qubix::Field line{limit};
    /// The committed lines, newest first.
    std::array<std::string, 3> committed;
    size_t count = 0;

    void commit() {
        std::string_view text = line.text();
        if (text.empty()) return;
        for (size_t index = std::min(count, committed.size() - 1); index > 0; index--) committed[index] = committed[index - 1];
        committed[0] = text;
        count = std::min(count + 1, committed.size());
        line.set_text("");
    }

    Reply handle_key(const qubix::Key &key) {
        if (!key.down) return Reply::stay;
        if (qubix::is(key, QUBIX_KEY_ESC)) return Reply::leave;
        if (qubix::is(key, QUBIX_KEY_ENTER)) {
            commit();
        } else if (key.ctrl && qubix::is_character(key) && key.character == 'u') {
            line.set_text("");
        } else if ((qubix::is_character(key) && !key.ctrl && !key.alt) || qubix::is(key, QUBIX_KEY_SPACE) || qubix::is(key, QUBIX_KEY_BACKSPACE)) {
            // The field takes characters, Space and Backspace, and nothing else.
            line.key(key);
        }
        return Reply::stay;
    }

    void view(qubix::Ui &ui) const {
        ui.hints({
            {"ent", "commit"},
            {"bksp", "delete"},
            {"ctrl+u", "clear"},
        });
        auto lines = ui.column().gap(Space::small);
        for (size_t index = 0; index < count; index++) lines.child(ui.text(committed[index]).color(index == 0 ? Role::name : Role::text));
        ui.add(ui.input(line, "~$"),
               ui.column().padding(Space::small).gap(Space::medium).children(
                   ui.textf("{} of {} characters", line.text().size(), limit),
                   lines));
    }
};

constexpr std::string_view terms[] = {"drawTextField", "typing", "field", "input"};
} // namespace

extern constexpr Demo demo = Demo::of<TextEntry>({
    .info = {
        .name = "Text entry",
        .category = Category::input,
        .terms = terms,
        .use = "Typing into a field. Plain letters type, so they cannot move.",
        .keys = "Type fxzc: they appear as text. Backspace deletes, Ctrl+U clears, Enter commits.",
        .result = "The field stops at 30 characters. Committed lines list below, newest first.",
    },
    .file = "text_entry",
});

} // namespace text_entry
