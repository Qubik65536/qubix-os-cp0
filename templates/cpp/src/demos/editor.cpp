// Editor: several lines of text with a cursor. Read only lets the cursor move but not change.
#include "../demo.hpp"
#include "../control.hpp"

#include <algorithm>
#include <array>
#include <string_view>

namespace editor {
namespace {
using control::Control;
using qubix::Role;
using qubix::Space;

enum class State { normal, read_only, disabled };
constexpr std::string_view states[] = {"Normal", "Read Only", "Disabled"};
constexpr size_t width = 30;
using Line = std::array<char, width>;

/// A line of the editor: the text, padded with spaces to the width.
constexpr Line padded(std::string_view text) {
    Line line{};
    line.fill(' ');
    std::copy(text.begin(), text.end(), line.begin());
    return line;
}

struct Editor {
    Control<State> control{states};
    std::array<Line, 3> text = {padded("Buy milk"), padded("Call Ana"), padded("Fix bike")};
    size_t line = 0;
    size_t column = 8;

    void move_left() {
        if (column > 0) {
            column--;
        } else if (line > 0) {
            line--;
            column = width - 1;
        }
    }

    void move_right() {
        if (column < width - 1) {
            column++;
        } else if (line < text.size() - 1) {
            line++;
            column = 0;
        }
    }

    /// Inserts an a at the cursor and pushes the rest of the line right.
    void insert() {
        Line &row = text[line];
        std::copy_backward(row.begin() + static_cast<std::ptrdiff_t>(column), row.end() - 1, row.end());
        row[column] = 'a';
        column = std::min(column + 1, width - 1);
    }

    Reply handle_key(const qubix::Key &key) {
        if (auto reply = control.handle_key(key)) return *reply;
        if (!control::acts(key) || control.refused()) return Reply::stay;
        switch (control::step(key)) {
        case -1: move_left(); break;
        case 1: move_right(); break;
        default: break;
        }
        if (!qubix::is(key, QUBIX_KEY_ENTER)) return Reply::stay;
        if (control.state() == State::read_only) {
            control.result = "It's read only: nothing is inserted.";
        } else {
            insert();
            control.result = "An a is inserted.";
        }
        return Reply::stay;
    }

    void view(qubix::Ui &ui) const {
        auto lines = ui.column().gap(Space::small).disabled(control.disabled());
        for (size_t index = 0; index < text.size(); index++) {
            auto shown = ui.text(std::string_view(text[index].data(), width)).color(Role::name);
            // The cursor is a line one character wide in front of its column.
            if (index == line && !control.disabled()) {
                auto x = qubix::px(static_cast<int32_t>(column) * qubix::advance());
                shown.child(ui.box().size(1, qubix::line_height()).background(Role::highlight).at(qubix::Corner::top_left, x, Space::none));
            }
            lines.child(shown);
        }
        control.view(ui, {
            {"Z/C", "Cursor"},
            {"Ent", "Insert"},
        }, lines);
    }
};

constexpr std::string_view terms[] = {"text area", "multiline", "cursor", "notes"};
} // namespace

extern constexpr Demo demo = Demo::of<Editor>({
    .info = {
        .name = "Editor",
        .category = Category::views,
        .kind = Kind::simulation,
        .api = {},
        .terms = terms,
        .use = "Edit several lines of text, as notes.",
        .keys = "Z/C moves the cursor, Enter inserts an a.",
        .result = "It pretends: Enter puts an a. Read only changes nothing.",
    },
    .file = "editor",
});

} // namespace editor
