// Theme files: one line per colour role. A missing or repeated role is an error.
#include "../demo.hpp"

#include <algorithm>
#include <string>
#include <string_view>

namespace theme_files {
namespace {
using qubix::Role;
using qubix::Space;

constexpr std::string_view complete = "main = #56728B\n"
                                      "text-on-main = #FFFFFF\n"
                                      "highlight = #FF7E30\n"
                                      "background = #081018\n"
                                      "tile = #182029\n"
                                      "selected-tile = #56728B\n"
                                      "icon = #7490A9\n"
                                      "name = #CFDAE2\n"
                                      "text = #94A9BA\n"
                                      "wallpaper = #2F4252\n"
                                      "selected = fill";

struct Sample {
    std::string_view name;
    std::string source;
};
const Sample samples[] = {
    {"Complete", std::string(complete)},
    {"No Highlight", std::string(complete.substr(0, 38)) + std::string(complete.substr(58))},
    {"Main Twice", std::string(complete) + "\nmain = #000000"},
    {"Not a Colour", "main = blue\n" + std::string(complete.substr(15))},
};

/// The file shows in two columns of six lines.
constexpr size_t per_column = 6;
constexpr size_t shown_lines = 2 * per_column;

/// The next line of text that is not empty, taken off its front; empty at the end.
std::string_view next_line(std::string_view &text) {
    while (!text.empty() && text.front() == '\n') text.remove_prefix(1);
    size_t end = std::min(text.find('\n'), text.size());
    std::string_view line = text.substr(0, end);
    text.remove_prefix(end);
    return line;
}

struct ThemeFiles {
    size_t chosen = 0;

    Reply handle_key(const qubix::Key &key) {
        if (!key.down) return Reply::stay;
        if (qubix::is(key, QUBIX_KEY_ESC)) return Reply::leave;
        if (auto to = qubix::nav(key)) switch (*to) {
            case qubix::Nav::left:
            case qubix::Nav::up: chosen = (chosen + std::size(samples) - 1) % std::size(samples); break;
            case qubix::Nav::right:
            case qubix::Nav::down: chosen = (chosen + 1) % std::size(samples); break;
            default: break;
            }
        return Reply::stay;
    }

    void view(qubix::Ui &ui) const {
        ui.hints({
            {"Z/C", "Sample"},
            {"Esc", "Back"},
        });
        const Sample &sample = samples[chosen];
        // The file's lines in two columns, then the result of parsing it.
        auto columns = ui.row().gap(Space::large);
        qubix::Element column;
        std::string_view rest = sample.source;
        for (size_t index = 0; index < shown_lines; index++) {
            std::string_view line = next_line(rest);
            if (line.empty()) break;
            if (index % per_column == 0) {
                column = ui.column().grow().font(qubix::Font::small);
                columns.child(column);
            }
            column.child(ui.text(line));
        }
        qubix::ParsedTheme parsed = qubix::parse_theme(sample.source);
        std::string_view result = parsed.ok ? "Parse: OK" : ui.print("Parse: {}", parsed.error);
        ui.add(ui.column().grow().padding(Space::small).gap(Space::medium).children(
            ui.text(sample.name).color(Role::highlight),
            columns,
            ui.spacer(),
            ui.text(result).color(Role::name)));
    }
};

constexpr std::string_view api[] = {"Theme.parse"};
constexpr std::string_view terms[] = {"theme", ".theme", "MissingRole", "DuplicateRole"};
} // namespace

extern constexpr Demo demo = Demo::of<ThemeFiles>({
    .info = {
        .name = "Theme Files",
        .category = Category::style,
        .kind = Kind::helper,
        .api = api,
        .terms = terms,
        .use = "A theme is a text file, so a new look needs no code. Errors show early.",
        .keys = "Z/C shows a complete file, a missing role, a repeated role and a bad colour.",
        .result = "Only the complete file parses. The others name what is wrong.",
    },
    .file = "theme_files",
});

} // namespace theme_files
