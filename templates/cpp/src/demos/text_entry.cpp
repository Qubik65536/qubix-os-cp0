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

    /// The field gets every key first, releases too: while a word is spelled in Pinyin, Enter
    /// and Esc are its own. The keys it leaves act once for each press.
    Reply handle_key(const qubix::Key &key) {
        if (line.key(key) != qubix::FieldOutcome::ignored || !key.down || key.repeat) return Reply::stay;
        if (qubix::is(key, QUBIX_KEY_ESC)) return Reply::leave;
        if (qubix::is(key, QUBIX_KEY_ENTER)) {
            commit();
        } else if (key.ctrl && qubix::is_character(key) && key.character == 'u') {
            line.set_text("");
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
                   ui.textf("{} of {} bytes", line.text().size(), limit),
                   lines));
    }
};

constexpr std::string_view api[] = {"ui.input", "TextField", "drawTextField"};
constexpr std::string_view terms[] = {"typing", "field"};
} // namespace

extern constexpr Demo demo = Demo::of<TextEntry>({
    .info = {
        .name = "Text entry",
        .category = Category::input,
        .kind = Kind::component,
        .api = api,
        .terms = terms,
        .use = "Typing into a field. Plain letters type, so they cannot move.",
        .keys = "Type fxzc: it is text. Ctrl+Space: Pinyin. Ctrl+U clears, Enter commits.",
        .result = "The field stops at 30 bytes: a Chinese character takes 3. Committed lines list below.",
    },
    .file = "text_entry",
});

} // namespace text_entry
