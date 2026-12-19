//! Arithmetic: a tiny calculator. Type an expression, Enter evaluates it.

use crate::demo::{Category, Demo, Info, Reply};
use crate::qubix::{key, Canvas, Context, Hint, Key, Rect};
use crate::ui;

static INFO: Info = Info {
    name: "Arithmetic",
    category: Category::Recipes,
    file: "arithmetic",
    terms: &["calculator", "parser", "expression", "repl"],
    use_case: "A line editor and a small parser: a starting point for a calculator.",
    keys: "Type (1 + 2) * 3 / 4 and press Enter. Then try 1 / 0.",
    result: "Precedence and brackets work. Invalid input is refused, not guessed.",
};

/// A recursive descent parser: sums of products of factors.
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

    fn sum(&mut self) -> Option<f64> {
        let mut value = self.product()?;
        while let Some(next @ (b'+' | b'-')) = self.peek() {
            self.at += 1;
            let right = self.product()?;
            value = if next == b'+' { value + right } else { value - right };
        }
        Some(value)
    }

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

    fn factor(&mut self) -> Option<f64> {
        match self.peek()? {
            b'-' => {
                self.at += 1;
                Some(-self.factor()?)
            }
            b'(' => {
                self.at += 1;
                let value = self.sum()?;
                (self.peek() == Some(b')')).then(|| self.at += 1)?;
                Some(value)
            }
            _ => {
                let start = self.at;
                while self.text.get(self.at).is_some_and(|byte| byte.is_ascii_digit() || *byte == b'.') {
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

#[derive(Default)]
pub struct Arithmetic {
    line: String,
    answer: String,
}

impl Demo for Arithmetic {
    fn info(&self) -> &'static Info {
        &INFO
    }

    fn handle_key(&mut self, key: &Key) -> Reply {
        if !key.down {
            return Reply::Stay;
        }
        match key.character() {
            Some(character) if !key.ctrl && self.line.len() < 28 => self.line.push(character),
            Some(_) => {}
            None => match key.named {
                key::ESC => return Reply::Leave,
                key::SPACE if self.line.len() < 28 => self.line.push(' '),
                key::BACKSPACE => {
                    self.line.pop();
                }
                key::ENTER => {
                    self.answer =
                        evaluate(&self.line).map_or("? not an expression".to_string(), |value| format!("= {value}"));
                }
                _ => {}
            },
        }
        Reply::Stay
    }

    fn render(&self, canvas: &mut Canvas, context: &Context) {
        let theme = context.theme();
        canvas.text_field(Rect::new(4, 22, 312, 23), ">", &self.line);
        canvas.text(ui::LEFT, 56, &self.answer, theme.highlight);
        ui::paragraph(canvas, 80, "Try (1 + 2) * 3 / 4, then 1 / 0.", theme.text);
        canvas.title_bar("arithmetic");
        let hints = [
            Hint { key: "ent", action: "evaluate" },
            Hint { key: "bksp", action: "delete" },
            Hint { key: "esc", action: "back" },
        ];
        canvas.hint_bar(&hints, 0, 0);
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
