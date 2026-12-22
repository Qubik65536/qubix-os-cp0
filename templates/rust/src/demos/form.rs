//! Form: two fields and a save, with validation that keeps the last good value.

use crate::demo::{Category, Demo, Info, Kind, Reply};
use qubix::{key, text_width, Align, Element, Field, FieldOutcome, Hint, Key, ListItem, Role, Space, Ui, FIELD_HEIGHT};

pub static INFO: Info = Info {
    name: "Form",
    category: Category::Recipes,
    kind: Kind::Recipe,
    api: &["TextField", "ui.input", "ui.listRow"],
    terms: &["validation", "fields", "tab", "save"],
    use_case: "Fill several fields, with Tab between them and checks before saving.",
    keys: "Tab to Quantity, type x, then Save with Enter. Fix it and save again. Ctrl+Space types Pinyin.",
    result: "An invalid quantity is refused and the stored value stays.",
};

#[derive(Clone, Copy, PartialEq, Eq)]
enum Focus {
    Name,
    Quantity,
    Save,
}

const ORDER: [Focus; 3] = [Focus::Name, Focus::Quantity, Focus::Save];

/// The focus moved forward by some fields, past the last to the first.
fn moved(focus: Focus, by: usize) -> Focus {
    ORDER[(focus as usize + by) % ORDER.len()]
}

fn filled(limit: usize, text: &str) -> Field {
    let mut field = Field::new(limit, false).expect("a free text field");
    field.set_text(text);
    field
}

/// A label and its field: a text field with the focus, its text without.
fn line<'frame>(ui: &Ui<'frame>, label: &str, width: i32, field: &Field, focused: bool) -> Element<'frame> {
    ui.row().height(FIELD_HEIGHT).alignment(Align::Center).gap(Space::Large).padding_left(Space::Small).children([
        ui.text(label).width(width).color(if focused { Role::Highlight } else { Role::Text }),
        if focused {
            ui.input(field, ">")
        } else {
            ui.text(field.text()).color(Role::Name).padding_left(Space::Medium)
        },
    ])
}

pub struct Form {
    name: Field,
    quantity: Field,
    focus: Focus,
    saved: u32,
    message: &'static str,
}

impl Default for Form {
    fn default() -> Self {
        Form { name: filled(16, "Washers"), quantity: filled(5, "12"), focus: Focus::Name, saved: 12, message: "" }
    }
}

/// Reads a whole number as the Zig template does: an optional sign, then digits with
/// underscores between them, any number of them in a row but none at either end.
fn whole_number(text: &str) -> Option<u32> {
    let (negative, digits) = match text.as_bytes().first() {
        Some(b'-') => (true, &text[1..]),
        Some(b'+') => (false, &text[1..]),
        _ => (false, text),
    };
    if digits.is_empty() || digits.starts_with('_') || digits.ends_with('_') {
        return None;
    }
    let mut value: u32 = 0;
    for byte in digits.bytes().filter(|&byte| byte != b'_') {
        let digit = char::from(byte).to_digit(10)?;
        value = value.checked_mul(10)?.checked_add(digit)?;
    }
    // Only zero has a minus sign that an unsigned number can keep.
    (!negative || value == 0).then_some(value)
}

impl Form {
    /// The text field with the focus, if the focus is on one.
    fn field(&mut self) -> Option<&mut Field> {
        match self.focus {
            Focus::Name => Some(&mut self.name),
            Focus::Quantity => Some(&mut self.quantity),
            Focus::Save => None,
        }
    }

    /// A field that loses the focus drops a word being spelled, so it can't reach the next.
    fn move_focus(&mut self, by: usize) {
        if let Some(left) = self.field() {
            left.leave();
        }
        self.focus = moved(self.focus, by);
    }

    fn save(&mut self) {
        let Some(value) = whole_number(self.quantity.text()) else {
            self.message = "Quantity must be a whole number. The last one is kept.";
            return;
        };
        if self.name.text().is_empty() {
            self.message = "A part needs a name.";
            return;
        }
        self.saved = value;
        self.message = "Saved.";
    }
}

impl Demo for Form {
    /// The focused field gets every key first, releases too, as in the catalogue's search: it
    /// types Space, and Ctrl+Space switches it to Pinyin. Moving the focus repeats while a key
    /// is held; Enter and Esc act once for each press.
    fn handle_key(&mut self, key: &Key) -> Reply {
        if let Some(typing) = self.field() {
            match typing.key(*key) {
                FieldOutcome::Changed => {
                    self.message = "";
                    return Reply::Stay;
                }
                FieldOutcome::Used => return Reply::Stay,
                FieldOutcome::Ignored => {}
            }
        }
        if !key.down {
            return Reply::Stay;
        }
        if key.is(key::TAB) || key.is(key::DOWN) {
            self.move_focus(1);
        } else if key.is(key::UP) {
            self.move_focus(2);
        } else if key.repeat {
            return Reply::Stay;
        } else if key.is(key::ESC) {
            return Reply::Leave;
        } else if key.is(key::ENTER) {
            if self.focus == Focus::Save {
                self.save();
            } else {
                self.move_focus(1);
            }
        }
        Reply::Stay
    }

    fn view(&self, ui: &mut Ui) {
        ui.hints(&[
            Hint { key: "Tab", action: "Field" },
            Hint { key: "Ent", action: "Next or Save" },
            Hint { key: "Esc", action: "Back" },
        ]);
        let width = text_width("Quantity");
        ui.add([
            line(ui, "Part", width, &self.name, self.focus == Focus::Name),
            line(ui, "Quantity", width, &self.quantity, self.focus == Focus::Quantity),
            ui.list_row(ListItem { label: "Save", ..ListItem::default() }, self.focus == Focus::Save),
            ui.column().padding_x(Space::Small).gap(Space::Small).children([
                ui.textf(format_args!("Stored: {}", self.saved)),
                ui.text(self.message).wrap().color(Role::Name),
            ]),
        ]);
    }
}

#[cfg(test)]
mod tests {
    use super::whole_number;

    #[test]
    fn a_quantity_is_read_as_the_zig_template_reads_it() {
        // Inputs that the fuzzing of ./qubix compare found, and the edges around them.
        let accepted = [
            ("12", 12),
            ("+7", 7),
            ("-0", 0),
            ("-00", 0),
            ("-0_0", 0),
            ("1_0", 10),
            ("1__0", 10),
            ("+1_2", 12),
            ("007", 7),
        ];
        for (text, value) in accepted {
            assert_eq!(whole_number(text), Some(value), "{text}");
        }
        for text in
            ["", "+", "-", "x", "_1", "1_", "+_1", "-_0", "-1", "-0_1", "1 2", "1x", "0x10", "４", "99999999999"]
        {
            assert_eq!(whole_number(text), None, "{text}");
        }
    }
}
