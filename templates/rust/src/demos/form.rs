//! Form: two fields and a save, with validation that keeps the last good value.

use crate::demo::{Category, Demo, Info, Reply};
use crate::qubix::{key, Canvas, Context, Hint, Key, Rect};
use crate::ui;

static INFO: Info = Info {
    name: "Form",
    category: Category::Recipes,
    file: "form",
    terms: &["validation", "fields", "tab", "save"],
    use_case: "Several fields, Tab between them, and checks before saving.",
    keys: "Tab to Quantity, type x, then Save with Enter. Fix it and save again.",
    result: "An invalid quantity is refused and the stored value stays.",
};

const NAME_LENGTH: usize = 16;
const QUANTITY_LENGTH: usize = 5;

#[derive(Clone, Copy, PartialEq, Eq)]
enum Field {
    Name,
    Quantity,
    Save,
}

impl Field {
    const ALL: [Field; 3] = [Field::Name, Field::Quantity, Field::Save];

    fn after(self, steps: usize) -> Field {
        Field::ALL[(self as usize + steps) % Field::ALL.len()]
    }
}

/// A whole number as the kit's parser reads it: an optional sign, and digits that underscores
/// may separate. A minus sign allows only zero.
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
    for character in digits.chars().filter(|character| *character != '_') {
        let digit = character.to_digit(10)?;
        if negative && digit != 0 {
            return None;
        }
        value = value.checked_mul(10)?.checked_add(digit)?;
    }
    Some(value)
}

/// Types a character into a field, or deletes one with Backspace.
fn edit(text: &mut String, most: usize, key: &Key) {
    match key.character() {
        Some(character) if text.len() < most && !key.ctrl => text.push(character),
        Some(_) => {}
        None if key.is(key::BACKSPACE) => {
            text.pop();
        }
        None => {}
    }
}

pub struct Form {
    name: String,
    quantity: String,
    focus: Field,
    saved: u32,
    message: &'static str,
}

impl Default for Form {
    fn default() -> Self {
        Form { name: "Washers".to_string(), quantity: "12".to_string(), focus: Field::Name, saved: 12, message: "" }
    }
}

impl Form {
    fn save(&mut self) {
        let Some(value) = whole_number(&self.quantity) else {
            self.message = "Quantity must be a whole number. Kept the last one.";
            return;
        };
        if self.name.is_empty() {
            self.message = "A part needs a name.";
            return;
        }
        self.saved = value;
        self.message = "Saved.";
    }
}

impl Demo for Form {
    fn info(&self) -> &'static Info {
        &INFO
    }

    fn handle_key(&mut self, key: &Key) -> Reply {
        if !key.down {
            return Reply::Stay;
        }
        if key.is(key::ESC) {
            return Reply::Leave;
        }
        if key.is(key::TAB) || key.is(key::DOWN) {
            self.focus = self.focus.after(1);
            return Reply::Stay;
        }
        if key.is(key::UP) {
            self.focus = self.focus.after(2);
            return Reply::Stay;
        }
        if key.is(key::ENTER) {
            if self.focus == Field::Save {
                self.save();
            } else {
                self.focus = self.focus.after(1);
            }
            return Reply::Stay;
        }
        match self.focus {
            Field::Name => edit(&mut self.name, NAME_LENGTH, key),
            Field::Quantity => edit(&mut self.quantity, QUANTITY_LENGTH, key),
            Field::Save => {}
        }
        self.message = "";
        Reply::Stay
    }

    fn render(&self, canvas: &mut Canvas, context: &Context) {
        let theme = context.theme();
        let on_name = self.focus == Field::Name;
        canvas.text(ui::LEFT, 26, "Part", if on_name { theme.highlight } else { theme.text });
        if on_name {
            canvas.text_field(Rect::new(70, 21, 246, 20), ">", &self.name);
        } else {
            canvas.text(86, 26, &self.name, theme.name);
        }
        let on_quantity = self.focus == Field::Quantity;
        canvas.text(ui::LEFT, 52, "Quantity", if on_quantity { theme.highlight } else { theme.text });
        if on_quantity {
            canvas.text_field(Rect::new(86, 47, 230, 20), ">", &self.quantity);
        } else {
            canvas.text(102, 52, &self.quantity, theme.name);
        }
        canvas.list_item(Rect::new(4, 74, 312, 24), None, "Save", self.focus == Field::Save);
        canvas.text(ui::LEFT, 106, &format!("stored: {}", self.saved), theme.text);
        ui::paragraph(canvas, 122, self.message, theme.name);
        canvas.title_bar("form");
        let hints = [
            Hint { key: "tab", action: "field" },
            Hint { key: "ent", action: "next or save" },
            Hint { key: "esc", action: "back" },
        ];
        canvas.hint_bar(&hints, 0, 0);
    }
}
