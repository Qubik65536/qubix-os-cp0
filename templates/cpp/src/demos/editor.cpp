// Editor: several lines of text with a cursor. Read only lets the cursor move but not change.
#include "../demo.hpp"
#include "../ui.hpp"
#include "../control.hpp"

#include <algorithm>
#include <string>
#include <string_view>

namespace editor {
namespace {
constexpr std::string_view states[] = {"Normal", "Read only", "Disabled"};
constexpr int width = 30;

int state = 0;
std::string padded(std::string_view words) {
    std::string row(words);
    row.resize(width, ' ');
    return row;
}

// Each line is a row of fixed width, spaces included, as on a terminal.
std::string text[3] = {padded("Buy milk"), padded("Call Ana"), padded("Fix bike")};
int line = 0, column = 8;
std::string_view result;

Reply handle_key(const qubix::Key &key) {
    if (!key.down) return Reply::stay;
    if (qubix::is(key, QUBIX_KEY_ESC)) return Reply::leave;
    if (control::change_state(state, 3, key)) {
        result = {};
        return Reply::stay;
    }
    if (!control::acts(key)) return Reply::stay;
    if (state == 2) {
        result = control::disabled_result;
        return Reply::stay;
    }
    int step = control::step(key);
    if (step < 0) {
        if (column > 0) column--;
        else if (line > 0) line--, column = width - 1;
    } else if (step > 0) {
        if (column < width - 1) column++;
        else if (line < 2) line++, column = 0;
    }
    if (qubix::is(key, QUBIX_KEY_ENTER)) {
        if (state == 1) {
            result = "Read only: nothing inserted";
        } else {
            // Insert an a at the cursor and push the rest of the line right.
            std::string &row = text[line];
            row.insert(static_cast<size_t>(column), 1, 'a');
            row.resize(width, ' ');
            column = std::min(column + 1, width - 1);
            result = "Inserted a";
        }
    }
    return Reply::stay;
}

void render(qubix::Canvas &canvas, const qubix::Context &context) {
    const qubix::Theme &theme = *context.theme;
    for (int index = 0; index < 3; index++) {
        int y = 52 + index * 18;
        canvas.text(ui::left, y, text[index], state == 2 ? theme.wallpaper : theme.name);
        if (index == line && state != 2) canvas.fill({ui::left + column * qubix::text_width("x"), y - 2, 1, qubix::text_height() + 4}, theme.highlight);
    }
    static constexpr qubix::Hint hints[] = {{"z/c", "cursor"}, {"ent", "insert"}};
    control::frame(canvas, context, {"Editor", states, state, result, hints});
}

constexpr std::string_view terms[] = {"text area", "multiline", "cursor", "notes"};
} // namespace

extern constexpr Demo demo{
    .info = {
        .name = "Editor",
        .category = Category::views,
        .terms = terms,
        .use = "Text over several lines, such as a note.",
        .keys = "Z/C moves the cursor, Enter inserts an a. F/X: Normal, Read only, Disabled.",
        .result = "Read only still moves the cursor but changes nothing.",
    },
    .file = "editor",
    .handle_key = handle_key,
    .render = render,
};

} // namespace editor
