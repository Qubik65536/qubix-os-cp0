// Arithmetic: a tiny calculator. Type an expression, Enter evaluates it.
#include "../demo.hpp"

#include <charconv>
#include <cstdlib>
#include <optional>
#include <string>
#include <string_view>

namespace arithmetic {
namespace {
using qubix::Role;
using qubix::Space;

class Parser {
  public:
    explicit Parser(std::string_view text) : text_(text) {}

    /// The value of the whole text, or none when it is not an expression.
    std::optional<double> evaluate() {
        auto value = sum();
        if (!value || peek()) return std::nullopt;
        return value;
    }

  private:
    std::string_view text_;
    size_t at_ = 0;

    /// The next character that is not a space, or 0 at the end.
    char peek() {
        while (at_ < text_.size() && text_[at_] == ' ') at_++;
        return at_ < text_.size() ? text_[at_] : 0;
    }

    /// sum = product (("+" | "-") product)*
    std::optional<double> sum() {
        auto value = product();
        for (char next = peek(); value && (next == '+' || next == '-'); next = peek()) {
            at_++;
            auto right = product();
            if (!right) return std::nullopt;
            *value = next == '+' ? *value + *right : *value - *right;
        }
        return value;
    }

    /// product = factor (("*" | "/") factor)*
    std::optional<double> product() {
        auto value = factor();
        for (char next = peek(); value && (next == '*' || next == '/'); next = peek()) {
            at_++;
            auto right = factor();
            if (!right || (next == '/' && *right == 0)) return std::nullopt;
            *value = next == '*' ? *value * *right : *value / *right;
        }
        return value;
    }

    /// factor = number | "-" factor | "(" sum ")"
    std::optional<double> factor() {
        char next = peek();
        if (next == '-') {
            at_++;
            auto value = factor();
            if (!value) return std::nullopt;
            return -*value;
        }
        if (next == '(') {
            at_++;
            auto value = sum();
            if (!value || peek() != ')') return std::nullopt;
            at_++;
            return value;
        }
        size_t start = at_;
        while (at_ < text_.size() && ((text_[at_] >= '0' && text_[at_] <= '9') || text_[at_] == '.')) at_++;
        if (start == at_) return std::nullopt;
        std::string number(text_.substr(start, at_ - start));
        char *end = nullptr;
        double value = std::strtod(number.c_str(), &end);
        if (*end != 0) return std::nullopt;
        return value;
    }
};

std::optional<double> evaluate(std::string_view text) { return Parser(text).evaluate(); }

/// A number in plain digits, never with an exponent: the fewest digits that read back as the
/// same number, then zeros up to the decimal point.
std::string decimal(double value) {
    char buffer[32];
    char *end = std::to_chars(buffer, buffer + sizeof buffer - 1, value, std::chars_format::scientific).ptr;
    *end = 0;
    // As "-1.25e+03": a sign, the digits with a point after the first, and the exponent.
    std::string_view text(buffer, end);
    size_t exponent_at = text.find('e');
    std::string sign = text[0] == '-' ? "-" : "";
    std::string digits;
    for (char character : text.substr(sign.size(), exponent_at - sign.size()))
        if (character != '.') digits.push_back(character);
    int point = std::atoi(buffer + exponent_at + 1) + 1;
    if (point <= 0) return sign + "0." + std::string(static_cast<size_t>(-point), '0') + digits;
    auto whole = static_cast<size_t>(point);
    if (whole >= digits.size()) return sign + digits + std::string(whole - digits.size(), '0');
    return sign + digits.substr(0, whole) + "." + digits.substr(whole);
}

struct Arithmetic {
    qubix::Field line{28};
    std::string answer;

    Reply handle_key(const qubix::Key &key) {
        if (!key.down) return Reply::stay;
        if (qubix::is(key, QUBIX_KEY_ESC)) return Reply::leave;
        if (qubix::is(key, QUBIX_KEY_ENTER)) {
            auto value = evaluate(line.text());
            answer = value ? "= " + decimal(*value) : "? not an expression";
            return Reply::stay;
        }
        // The line takes characters, even with Alt, Space and Backspace, and nothing else.
        if ((qubix::is_character(key) && !key.ctrl) || qubix::is(key, QUBIX_KEY_SPACE) || qubix::is(key, QUBIX_KEY_BACKSPACE)) {
            qubix::Key plain = key;
            plain.alt = false;
            line.key(plain);
        }
        return Reply::stay;
    }

    void view(qubix::Ui &ui) const {
        ui.hints({
            {"ent", "evaluate"},
            {"bksp", "delete"},
            {"esc", "back"},
        });
        ui.add(ui.input(line, ">"),
               ui.column().padding(Space::small).gap(Space::large).children(
                   ui.text(answer).color(Role::highlight),
                   ui.text("Try (1 + 2) * 3 / 4, then 1 / 0.").wrap()));
    }
};

constexpr std::string_view api[] = {"TextField", "ui.input"};
constexpr std::string_view terms[] = {"calculator", "parser", "expression", "repl"};
} // namespace

extern constexpr Demo demo = Demo::of<Arithmetic>({
    .info = {
        .name = "Arithmetic",
        .category = Category::recipes,
        .kind = Kind::recipe,
        .api = api,
        .terms = terms,
        .use = "A line editor and a small parser: a starting point for a calculator.",
        .keys = "Type (1 + 2) * 3 / 4 and press Enter. Then try 1 / 0.",
        .result = "Precedence and brackets work. Invalid input is refused, not guessed.",
    },
    .file = "arithmetic",
});

} // namespace arithmetic
