//! The start: one player or two devices, and the map.

use arcade::{Note, Picture, Random, Wave};
use qubix::{key, Canvas, Context, Hint, Key, Rect};

use crate::battle::field::{COLUMNS, ROWS};
use crate::battle::maps::MAPS;
use crate::battle::tank::Kind;
use crate::draw::{self, palette::Palette};
use crate::play::Play;
use crate::screen::{Next, Screen};
use crate::shared::Shared;
use crate::two::Two;
use crate::ui;

const CHOICES: [&str; 2] = ["One Player", "Two Devices"];
const ROW: Rect = Rect::new(8, 30, 146, 28);
const ROW_STEP: i32 = 34;
/// The preview: the side of a cell in it, and its place.
const SIDE: i32 = 4;
const PREVIEW: Rect = Rect::new(172, 30, COLUMNS as i32 * SIDE, ROWS as i32 * SIDE);
const TEXT_ROWS: [i32; 3] = [102, 118, 134];
const CLICK: [Note; 1] = [Note::new(Wave::Triangle, 700.0, 760.0, 30, 0.2)];

pub struct Menu {
    choice: usize,
    picture: Picture,
}

impl Menu {
    pub fn new(choice: usize) -> Menu {
        Menu { choice: choice.min(CHOICES.len() - 1), picture: Picture::new() }
    }

    fn start(&self, shared: &Shared) -> Next {
        Next::Open(match self.choice {
            0 => Screen::Play(Box::new(Play::new(shared.map, Random::from_clock().bits()))),
            _ => Screen::Two(Box::new(Two::new())),
        })
    }

    pub fn handle_key(&mut self, key: &Key, shared: &mut Shared) -> Next {
        if !key.down || key.ctrl || key.alt {
            return Next::Stay;
        }
        if key.is(key::ESC) && !key.repeat {
            return Next::Quit;
        }
        if key.is(key::ENTER) && !key.repeat {
            return self.start(shared);
        }
        let maps = MAPS.len() as u8;
        match arcade::Direction::of(key) {
            Some(arcade::Direction::Up | arcade::Direction::Down) if !key.repeat => {
                self.choice = 1 - self.choice;
            }
            Some(arcade::Direction::Left) => shared.choose_map(shared.map + maps - 1),
            Some(arcade::Direction::Right) => shared.choose_map(shared.map + 1),
            _ => {
                let is_sound = key.character().is_some_and(|character| character.eq_ignore_ascii_case(&'m'));
                if !is_sound || key.repeat {
                    return Next::Stay;
                }
                shared.toggle_sound();
            }
        }
        shared.play(&CLICK);
        Next::Stay
    }

    pub fn render(&mut self, canvas: &mut Canvas, context: &Context, shared: &Shared) {
        let theme = context.theme();
        let palette = Palette::new(theme);
        let picture = &mut self.picture;
        picture.clear(theme.background);
        for number in 0..CHOICES.len() as i32 {
            let (x, y) = (ROW.x, ROW.y + number * ROW_STEP);
            picture.fill(x, y, ROW.w, ROW.h, theme.tile);
            draw::draw_example(picture, Kind::Player, 0, x + 6, y + 6, &palette);
            if number == 1 {
                draw::draw_example(picture, Kind::Player, 1, x + 26, y + 6, &palette);
            }
        }
        draw::draw_preview(picture, shared.map, (PREVIEW.x, PREVIEW.y), SIDE, &palette);
        picture.show(canvas);
        canvas.title_bar("Tank Battle");
        for (number, name) in CHOICES.iter().enumerate() {
            let area = Rect { y: ROW.y + number as i32 * ROW_STEP, ..ROW };
            let is_chosen = number == self.choice;
            if is_chosen {
                canvas.stroke(area, 2, theme.highlight);
            }
            canvas.text(area.x + 50, area.y + 9, name, if is_chosen { theme.name } else { theme.text });
        }
        let frame = Rect::new(PREVIEW.x - 2, PREVIEW.y - 2, PREVIEW.w + 4, PREVIEW.h + 4);
        canvas.stroke(frame, 1, theme.main);
        let middle = PREVIEW.x + PREVIEW.w / 2;
        ui::text_in_middle(canvas, middle, TEXT_ROWS[0], MAPS[shared.map as usize].name, theme.name);
        canvas.text(PREVIEW.x, TEXT_ROWS[0], "<", theme.highlight);
        canvas.text_right(PREVIEW.x + PREVIEW.w, TEXT_ROWS[0], ">", theme.highlight);
        let number = format!("Map {} of {}", shared.map + 1, MAPS.len());
        ui::text_in_middle(canvas, middle, TEXT_ROWS[1], &number, theme.text);
        let best = match shared.best(shared.map) {
            0 => ("No Score Yet".to_string(), theme.text),
            best => (format!("Best {best}"), theme.highlight),
        };
        ui::text_in_middle(canvas, middle, TEXT_ROWS[2], &best.0, best.1);
        canvas.text(ROW.x + 2, TEXT_ROWS[2], shared.sound_label(), theme.text);
        if shared.is_unsaved {
            canvas.text(ROW.x + 2, TEXT_ROWS[1], "Not Saved", theme.highlight);
        }
        let hints = [
            Hint { key: "Ent", action: "Start" },
            Hint { key: "Z/C", action: "Map" },
            Hint { key: "M", action: "Sound" },
            Hint { key: "Fn+H", action: "Help" },
        ];
        canvas.hint_bar(&hints, 0, 0);
    }
}
