//! Arithmetic: a tiny calculator. Type an expression, Enter evaluates it.

use crate::demo::{Category, Demo, Info, Kind, Reply};
use qubix::{key, Field, Hint, Key, Role, Space, Ui};

pub static INFO: Info = Info {
    name: "Arithmetic",
    category: Category::Recipes,
    kind: Kind::Recipe,
    api: &["TextField", "ui.input"],
    terms: &["calculator", "parser", "expression", "repl"],
    use_case: "A line editor and a small parser: a starting point for a calculator.",
    keys: "Type (1 + 2) * 3 / 4 and press Enter. Then try 1 / 0.",
    result: "Precedence and brackets work. Invalid input is refused, not guessed.",
};

/// Reads an expression from left to right. None means it is not one.
struct Parser<'a> {
    text: &'a [u8],
    at: usize,
}

impl Parser<'_> {
    fn peek(&mut self) -> Option<u8> {
        while self.text.get(self.at) == Some(&b' ') {
            self.at += 1;
        }
        self.text.get(self.at).copied()
    }

    /// sum = product (("+" | "-") product)*
    fn sum(&mut self) -> Option<f64> {
        let mut value = self.product()?;
        while let Some(next @ (b'+' | b'-')) = self.peek() {
            self.at += 1;
            let right = self.product()?;
            value = if next == b'+' { value + right } else { value - right };
        }
        Some(value)
    }

    /// product = factor (("*" | "/") factor)*
    fn product(&mut self) -> Option<f64> {
        let mut value = self.factor()?;
        while let Some(next @ (b'*' | b'/')) = self.peek() {
            self.at += 1;
            let right = self.factor()?;
            if next == b'/' && right == 0.0 {
                return None;
            }
            value = if next == b'*' { value * right } else { value / right };
        }
        Some(value)
    }

    /// factor = number | "-" factor | "(" sum ")"
    fn factor(&mut self) -> Option<f64> {
        match self.peek()? {
            b'-' => {
                self.at += 1;
                Some(-self.factor()?)
            }
            b'(' => {
                self.at += 1;
                let value = self.sum()?;
                if self.peek() != Some(b')') {
                    return None;
                }
                self.at += 1;
                Some(value)
            }
            _ => {
                let start = self.at;
                while self.text.get(self.at).is_some_and(|c| c.is_ascii_digit() || *c == b'.') {
                    self.at += 1;
                }
                std::str::from_utf8(&self.text[start..self.at]).ok()?.parse().ok()
            }
        }
    }
}

fn evaluate(text: &str) -> Option<f64> {
    let mut parser = Parser { text: text.as_bytes(), at: 0 };
    let value = parser.sum()?;
    parser.peek().is_none().then_some(value)
}

pub struct Arithmetic {
    line: Field,
    answer: String,
}

impl Default for Arithmetic {
    fn default() -> Self {
        Arithmetic { line: Field::new(28, false).expect("a free text field"), answer: String::new() }
    }
}

impl Demo for Arithmetic {
    fn handle_key(&mut self, key: &Key) -> Reply {
        if !key.down {
            return Reply::Stay;
        }
        if key.is(key::ESC) {
            return Reply::Leave;
        }
        if key.is(key::ENTER) {
            self.answer = match evaluate(self.line.text()) {
                Some(value) => format!("= {value}"),
                None => "? not an expression".to_string(),
            };
            return Reply::Stay;
        }
        // The line takes characters, even with Alt, Space and Backspace, and nothing else.
        if (key.is(key::CHARACTER) && !key.ctrl) || key.is(key::SPACE) || key.is(key::BACKSPACE) {
            self.line.key(Key { alt: false, ..*key });
        }
        Reply::Stay
    }

    fn view(&self, ui: &mut Ui) {
        ui.hints(&[
            Hint { key: "ent", action: "evaluate" },
            Hint { key: "bksp", action: "delete" },
            Hint { key: "esc", action: "back" },
        ]);
        ui.add([
            ui.input(&self.line, ">"),
            ui.column().padding(Space::Small).gap(Space::Large).children([
                ui.text(&self.answer).color(Role::Highlight),
                ui.text("Try (1 + 2) * 3 / 4, then 1 / 0.").wrap(),
            ]),
        ]);
    }
}

#[cfg(test)]
mod tests {
    use super::evaluate;

    #[test]
    fn the_calculator_follows_precedence_and_refuses_nonsense() {
        assert_eq!(evaluate("(1 + 2) * 3 / 4"), Some(2.25));
        assert_eq!(evaluate("-(1+2)"), Some(-3.0));
        for text in ["", "1 +", "1 / 0", "(2", "2)", "abc"] {
            assert_eq!(evaluate(text), None, "{text}");
        }
    }
}
