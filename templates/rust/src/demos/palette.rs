//! Palette: the colour roles of a theme. Apps ask for a role, never for a colour.

use crate::demo::{Category, Demo, Info, Reply};
use crate::qubix::{builtin_theme, key, theme_name, Canvas, Color, Context, Hint, Key, Rect, Theme};
use crate::ui::{self, Direction};

static INFO: Info = Info {
    name: "Palette",
    category: Category::Style,
    file: "palette",
    terms: &["Theme", "colour role", "color", "theme.main", "highlight"],
    use_case: "Ask for a role such as main or highlight. The theme picks the colour.",
    keys: "F/X selects a role. Z/C switches the default and orange themes.",
    result: "The same role has another colour in each theme. The code stays.",
};

/// The themes to compare, as indexes of the system's themes: default and orange.
const THEMES: u32 = 2;

/// The roles: every colour of a theme, by the names of kit/theme.zig.
const ROLES: [&str; 10] =
    ["main", "text_on_main", "highlight", "background", "tile", "selected_tile", "icon", "name", "text", "wallpaper"];

fn color_of(theme: &Theme, index: usize) -> Color {
    [
        theme.main,
        theme.text_on_main,
        theme.highlight,
        theme.background,
        theme.tile,
        theme.selected_tile,
        theme.icon,
        theme.name,
        theme.text,
        theme.wallpaper,
    ][index]
}

#[derive(Default)]
pub struct Palette {
    theme: u32,
    role: usize,
}

impl Demo for Palette {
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
        match ui::direction(key) {
            Some(Direction::Left | Direction::Right) => self.theme = (self.theme + 1) % THEMES,
            Some(Direction::Up) => self.role = (self.role + ROLES.len() - 1) % ROLES.len(),
            Some(Direction::Down) => self.role = (self.role + 1) % ROLES.len(),
            None => {}
        }
        Reply::Stay
    }

    fn render(&self, canvas: &mut Canvas, context: &Context) {
        let theme = context.theme();
        let Some(shown) = builtin_theme(self.theme) else { return };
        for (index, name) in ROLES.iter().enumerate() {
            let x = 6 + (index / 5) as i32 * 158;
            let y = 24 + (index % 5) as i32 * 22;
            let swatch = Rect::new(x, y, 18, 18);
            let chosen = index == self.role;
            canvas.fill(swatch, color_of(&shown, index));
            canvas.stroke(swatch, 1, if chosen { theme.highlight } else { theme.main });
            canvas.text(x + 24, y + 5, name, if chosen { theme.highlight } else { theme.name });
        }
        let color = color_of(&shown, self.role);
        let line = format!(
            "{}  {} = #{:02X}{:02X}{:02X}",
            theme_name(self.theme),
            ROLES[self.role],
            color.r,
            color.g,
            color.b
        );
        canvas.text(ui::LEFT, 138, &line, theme.text);
        canvas.title_bar("palette");
        let hints = [
            Hint { key: "f/x", action: "role" },
            Hint { key: "z/c", action: "theme" },
            Hint { key: "esc", action: "back" },
        ];
        canvas.hint_bar(&hints, 0, 0);
    }
}
