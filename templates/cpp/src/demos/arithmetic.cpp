// Arithmetic: a tiny calculator. Type an expression, Enter evaluates it.
#include "../demo.hpp"
#include "../ui.hpp"

#include <cstdlib>
#include <string>

#include <cmath>
#include <cstdio>
#include <string_view>

namespace arithmetic {
namespace {
/// A recursive descent parser: sum of products of factors.
class Parser {
  public:
    explicit Parser(std::string_view text) : text_(text) {}

    bool evaluate(double &value) {
        if (!sum(value)) return false;
        return peek() == 0;
    }

  private:
    std::string_view text_;
    size_t at_ = 0;

    char peek() {
        while (at_ < text_.size() && text_[at_] == ' ') at_++;
        return at_ < text_.size() ? text_[at_] : 0;
    }

    bool sum(double &value) {
        if (!product(value)) return false;
        for (char next = peek(); next == '+' || next == '-'; next = peek()) {
            at_++;
            double right;
            if (!product(right)) return false;
            value = next == '+' ? value + right : value - right;
        }
        return true;
    }

    bool product(double &value) {
        if (!factor(value)) return false;
        for (char next = peek(); next == '*' || next == '/'; next = peek()) {
            at_++;
            double right;
            if (!factor(right) || (next == '/' && right == 0)) return false;
            value = next == '*' ? value * right : value / right;
        }
        return true;
    }

    bool factor(double &value) {
        char next = peek();
        if (next == '-') {
            at_++;
            if (!factor(value)) return false;
            value = -value;
            return true;
        }
        if (next == '(') {
            at_++;
            if (!sum(value) || peek() != ')') return false;
            at_++;
            return true;
        }
        size_t start = at_;
        while (at_ < text_.size() && ((text_[at_] >= '0' && text_[at_] <= '9') || text_[at_] == '.')) at_++;
        if (start == at_) return false;
        std::string number(text_.substr(start, at_ - start));
        char *end = nullptr;
        value = std::strtod(number.c_str(), &end);
        return end && *end == 0;
    }
};

std::string line, answer;

Reply handle_key(const qubix::Key &key) {
    if (!key.down) return Reply::stay;
    if (qubix::is_character(key) && !key.ctrl && line.size() < 28) line.push_back(static_cast<char>(key.character));
    if (qubix::is(key, QUBIX_KEY_SPACE) && line.size() < 28) line.push_back(' ');
    if (qubix::is(key, QUBIX_KEY_BACKSPACE) && !line.empty()) line.pop_back();
    if (qubix::is(key, QUBIX_KEY_ESC)) return Reply::leave;
    if (qubix::is(key, QUBIX_KEY_ENTER)) {
        double value = 0;
        char buffer[40];
        if (Parser(line).evaluate(value)) {
            std::snprintf(buffer, sizeof buffer, "= %g", value);
            answer = buffer;
        } else answer = "? not an expression";
    }
    return Reply::stay;
}

void render(qubix::Canvas &canvas, const qubix::Context &context) {
    const qubix::Theme &theme = *context.theme;
    canvas.text_field({4, 22, 312, 23}, ">", line);
    canvas.text(ui::left, 56, answer, theme.highlight);
    ui::paragraph(canvas, 80, "Try (1 + 2) * 3 / 4, then 1 / 0.", theme.text);
    canvas.title_bar("arithmetic");
    static constexpr qubix::Hint hints[] = {{"ent", "evaluate"}, {"bksp", "delete"}, {"esc", "back"}};
    canvas.hint_bar(hints);
}

constexpr std::string_view terms[] = {"calculator", "parser", "expression", "repl"};
} // namespace

extern constexpr Demo demo{
    .info = {
        .name = "Arithmetic",
        .category = Category::recipes,
        .terms = terms,
        .use = "A line editor and a small parser: a starting point for a calculator.",
        .keys = "Type (1 + 2) * 3 / 4 and press Enter. Then try 1 / 0.",
        .result = "Precedence and brackets work. Invalid input is refused, not guessed.",
    },
    .file = "arithmetic",
    .handle_key = handle_key,
    .render = render,
};

} // namespace arithmetic
