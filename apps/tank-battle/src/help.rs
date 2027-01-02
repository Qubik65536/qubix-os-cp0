//! The cards that Fn+H opens: the keys, the pickups and the tanks.

use arcade::{guide, Direction, Picture};
use qubix::{key, Canvas, Context, Hint, Key};

use crate::battle::pickup::PickupKind;
use crate::battle::tank::Kind;
use crate::draw::{self, palette::Palette};
use crate::shared::Shared;
use crate::ui;

const TITLES: [&str; 4] = ["Keys", "Rounds", "Pickups", "Tanks"];
const TOP: i32 = 26;
const ROW: i32 = 21;
const LEFT: i32 = 10;
const NAME: i32 = 38;
const BADGE_WIDTH: i32 = 44;

const KEYS: [(&str, &str); 5] = [
    ("FXZC", "Hold to drive, or use W A S D."),
    ("Spc", "Hold to fire, or Enter, L, K."),
    ("Esc", "Pause, or go on. So does P."),
    ("Ent", "Start a game."),
    ("M", "Turn the sound on or off."),
];
/// Of a game for two over the radio or infrared.
const ROUND_KEYS: [(&str, &str); 5] = [
    ("FXZC", "Add up to six. W A S D do too."),
    ("Spc", "Fire with the last order."),
    ("E", "Add a moment to stand still."),
    ("Bksp", "Take the last order back."),
    ("Ent", "Send the plan."),
];
const PICKUPS: [(PickupKind, &str, &str); 5] = [
    (PickupKind::Shield, "Shield", "No shell hurts you."),
    (PickupKind::Shells, "Shells", "Your shells get better."),
    (PickupKind::Repair, "Repair", "It mends tank and base."),
    (PickupKind::Freeze, "Freeze", "The others stand still."),
    (PickupKind::Bomb, "Bomb", "It hits all enemies."),
];
const TANKS: [(Kind, &str, &str); 4] = [
    (Kind::Patrol, "Patrol", "It comes most often."),
    (Kind::Scout, "Scout", "It is fast."),
    (Kind::Heavy, "Heavy", "It takes three hits."),
    (Kind::Sharpshooter, "Sharpshooter", "It aims at you."),
];
const TANK_NOTES: [&str; 2] = ["A blinking tank leaves a pickup.", "Three hits, and the base falls."];

pub struct Help {
    page: usize,
    /// Enter opens the guide. Between two devices it doesn't, as the other player waits.
    pub has_guide: bool,
    picture: Picture,
}

impl Help {
    pub fn new(has_guide: bool) -> Help {
        Help { page: 0, has_guide, picture: Picture::new() }
    }

    /// Takes a key that went down. False when the card closes.
    pub fn handle_key(&mut self, key: &Key) -> bool {
        if key.ctrl || key.alt {
            return true;
        }
        let count = TITLES.len();
        match Direction::of(key) {
            Some(Direction::Right | Direction::Down) => self.page = (self.page + 1) % count,
            Some(Direction::Left | Direction::Up) => self.page = (self.page + count - 1) % count,
            None => {}
        }
        key.repeat || !(key.is(key::ESC) || key.is(key::HELP))
    }

    pub fn render(&mut self, canvas: &mut Canvas, context: &Context, shared: &Shared) {
        let theme = context.theme();
        let palette = Palette::new(theme);
        self.picture.clear(theme.background);
        let line = |row: usize| TOP + row as i32 * ROW;
        match self.page {
            0 | 1 => {}
            2 => {
                for (row, (kind, ..)) in PICKUPS.iter().enumerate() {
                    draw::draw_pickup(&mut self.picture, *kind, LEFT, line(row), &palette);
                }
            }
            _ => {
                for (row, (kind, ..)) in TANKS.iter().enumerate() {
                    draw::draw_example(&mut self.picture, *kind, 0, LEFT, line(row), &palette);
                }
            }
        }
        self.picture.show(canvas);
        canvas.title_bar(TITLES[self.page]);
        match self.page {
            0 | 1 => {
                let keys: &[(&str, &str)] = if self.page == 0 { &KEYS } else { &ROUND_KEYS };
                for (row, (key, action)) in keys.iter().enumerate() {
                    ui::badge(canvas, LEFT, line(row), BADGE_WIDTH, key, theme);
                    canvas.text(LEFT + BADGE_WIDTH + 10, line(row) + 2, action, theme.text);
                }
            }
            2 => {
                for (row, (_, name, effect)) in PICKUPS.iter().enumerate() {
                    canvas.text(NAME, line(row) + 3, name, theme.name);
                    canvas.text(NAME + 64, line(row) + 3, effect, theme.text);
                }
            }
            _ => {
                for (row, (_, name, trait_)) in TANKS.iter().enumerate() {
                    canvas.text(NAME, line(row) + 3, name, theme.name);
                    canvas.text(NAME + 112, line(row) + 3, trait_, theme.text);
                }
                for (row, note) in TANK_NOTES.iter().enumerate() {
                    canvas.text(LEFT, line(TANKS.len()) + 4 + row as i32 * 17, note, theme.text);
                }
            }
        }
        let hints = [
            Hint { key: "Z/C", action: "Page" },
            if self.has_guide { guide::OPEN_HINT } else { Hint { key: "M", action: shared.sound_label() } },
            Hint { key: "Esc", action: "Back" },
        ];
        canvas.hint_bar(&hints, TITLES.len() as u32, self.page as u32);
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn every_line_fits_on_the_screen() {
        let ends = |left: i32, text: &str| left + text.len() as i32 * 8;
        for (key, action) in KEYS.into_iter().chain(ROUND_KEYS) {
            assert!(key.len() as i32 * 8 <= BADGE_WIDTH - 4);
            assert!(ends(LEFT + BADGE_WIDTH + 10, action) <= 312, "{action}");
        }
        for (_, name, effect) in PICKUPS {
            assert!(ends(NAME, name) < NAME + 64 && ends(NAME + 64, effect) <= 312, "{effect}");
        }
        for (_, name, text) in TANKS {
            assert!(ends(NAME, name) < NAME + 112 && ends(NAME + 112, text) <= 312, "{text}");
        }
        assert!(TANK_NOTES.iter().all(|note| ends(LEFT, note) <= 312));
    }
}
