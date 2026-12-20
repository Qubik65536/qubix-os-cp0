// Theme files: one line per colour role. A missing or repeated role is an error.
#include "../demo.hpp"
#include "../ui.hpp"

#include <algorithm>
#include <string>
#include <string_view>

namespace theme_files {
namespace {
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
    {"complete", std::string(complete)},
    {"no highlight", std::string(complete.substr(0, 38)) + std::string(complete.substr(58))},
    {"main twice", std::string(complete) + "\nmain = #000000"},
    {"not a colour", "main = blue\n" + std::string(complete.substr(15))},
};
constexpr int count = 4;

int chosen = 0;

Reply handle_key(const qubix::Key &key) {
    if (!key.down) return Reply::stay;
    if (qubix::is(key, QUBIX_KEY_ESC)) return Reply::leave;
    if (auto to = ui::direction(key)) switch (*to) {
        case ui::Direction::left:
        case ui::Direction::up: chosen = (chosen + count - 1) % count; break;
        case ui::Direction::right:
        case ui::Direction::down: chosen = (chosen + 1) % count; break;
        }
    return Reply::stay;
}

void render(qubix::Canvas &canvas, const qubix::Context &context) {
    const qubix::Theme &theme = *context.theme;
    const Sample &sample = samples[chosen];
    canvas.text(ui::left, 28, sample.name, theme.highlight);
    // Two columns of the file's lines, then the result of parsing it.
    std::string_view rest = sample.source;
    for (int index = 0; index < 12 && !rest.empty();) {
        size_t end = std::min(rest.find('\n'), rest.size());
        if (end > 0) {
            canvas.text(ui::left + index / 6 * 164, 44 + index % 6 * 13, rest.substr(0, end), theme.text, qubix::Font::small);
            index++;
        }
        rest.remove_prefix(std::min(end + 1, rest.size()));
    }
    qubix::ParsedTheme parsed = qubix::parse_theme(sample.source);
    std::string result = parsed.ok ? "parse: ok" : "parse: " + std::string(parsed.error);
    canvas.text(ui::left, 130, result, theme.name);
    canvas.title_bar("theme files");
    static constexpr qubix::Hint hints[] = {{"z/c", "sample"}, {"esc", "back"}};
    canvas.hint_bar(hints);
}

constexpr std::string_view terms[] = {"Theme.parse", "theme", ".theme", "MissingRole", "DuplicateRole"};
} // namespace

extern constexpr Demo demo{
    .info = {
        .name = "Theme files",
        .category = Category::style,
        .terms = terms,
        .use = "A theme is a text file, so a new look needs no code. Errors show early.",
        .keys = "Z/C shows a complete file, a missing role, a repeated role and a bad colour.",
        .result = "Only the complete file parses. The others name what is wrong.",
    },
    .file = "theme_files",
    .handle_key = handle_key,
    .render = render,
};

} // namespace theme_files
