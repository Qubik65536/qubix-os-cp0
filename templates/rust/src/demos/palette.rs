//! Palette: the colour roles of a theme. Apps ask for a role, never for a colour.

use crate::demo::{Category, Demo, Info, Kind, Reply};
use qubix::{builtin_theme, key, nav, theme_name, Align, Hint, Key, Nav, Role, Space, Ui, COMPACT_HEIGHT};

pub static INFO: Info = Info {
    name: "Palette",
    category: Category::Style,
    kind: Kind::Helper,
    api: &["Theme", "BuiltInTheme", "Role"],
    terms: &["colour role", "color", "theme.main", "highlight"],
    use_case: "Ask for a role such as main or highlight. The theme picks the colour.",
    keys: "F/X selects a role. Z/C switches the default and orange themes.",
    result: "The same role has another colour in each theme. The code stays.",
};

/// The themes to compare, the system's first two: default and orange.
const THEMES: u32 = 2;
/// The roles, by the names of kit/theme.zig.
const ROLES: [(&str, Role); 10] = [
    ("main", Role::Main),
    ("text_on_main", Role::TextOnMain),
    ("highlight", Role::Highlight),
    ("background", Role::Background),
    ("tile", Role::Tile),
    ("selected_tile", Role::SelectedTile),
    ("icon", Role::Icon),
    ("name", Role::Name),
    ("text", Role::Text),
    ("wallpaper", Role::Wallpaper),
];
/// The roles in two columns.
const PER_COLUMN: usize = 5;

#[derive(Default)]
pub struct Palette {
    theme: u32,
    role: usize,
}

impl Demo for Palette {
    fn handle_key(&mut self, key: &Key) -> Reply {
        if !key.down {
            return Reply::Stay;
        }
        if key.is(key::ESC) {
            return Reply::Leave;
        }
        match nav(key) {
            Some(Nav::Left | Nav::Right) => self.theme = (self.theme + 1) % THEMES,
            Some(Nav::Up) => self.role = (self.role + ROLES.len() - 1) % ROLES.len(),
            Some(Nav::Down) => self.role = (self.role + 1) % ROLES.len(),
            _ => {}
        }
        Reply::Stay
    }

    fn view(&self, ui: &mut Ui) {
        ui.hints(&[
            Hint { key: "f/x", action: "role" },
            Hint { key: "z/c", action: "theme" },
            Hint { key: "esc", action: "back" },
        ]);
        let shown = builtin_theme(self.theme).unwrap_or(*ui.theme());
        let columns = ui.row().gap(Space::Large);
        for (first, roles) in ROLES.chunks(PER_COLUMN).enumerate() {
            let column = ui.column().grow().gap(Space::Small);
            for (offset, (name, role)) in roles.iter().enumerate() {
                let chosen = first * PER_COLUMN + offset == self.role;
                // A colour of the theme on show, which need not be the theme of the screen.
                let color = role.of(&shown);
                // A swatch as high as a compact control, framed in the colour of the screen.
                let swatch = ui
                    .box_()
                    .size(COMPACT_HEIGHT, COMPACT_HEIGHT)
                    .border(if chosen { Role::Highlight } else { Role::Main })
                    .padding(Space::Px(1))
                    .child(ui.paint(move |canvas, rect, _| canvas.fill(rect, color)).grow());
                column.child(
                    ui.row()
                        .alignment(Align::Center)
                        .gap(Space::Small)
                        .children([swatch, ui.text(name).color(if chosen { Role::Highlight } else { Role::Name })]),
                );
            }
            columns.child(column);
        }
        let (name, role) = ROLES[self.role];
        let color = role.of(&shown);
        let line = ui.textf(format_args!(
            "{}  {} = #{:02X}{:02X}{:02X}",
            theme_name(self.theme),
            name,
            color.r,
            color.g,
            color.b
        ));
        ui.add(ui.column().grow().padding_x(Space::Tiny).children([
            columns,
            ui.spacer(),
            line.padding_x(Space::Small),
        ]));
    }
}
