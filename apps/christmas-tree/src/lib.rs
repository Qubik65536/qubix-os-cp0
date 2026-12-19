// SPDX-FileCopyrightText: 2026 M5Stack Technology CO LTD
// SPDX-License-Identifier: MIT

//! Christmas Tree: a turning cloud of glowing particles spiralling up into a tree, under a
//! starry sky with falling snow. Every pixel is computed here and drawn by the kit as an image.
//! The colours come from the Qubix theme.
//!
//! Z/C spin the tree, Space stops it, Enter changes the palette, F/X make the cloud looser or
//! tighter, S changes the snow, L turns the fairy lights on or off, Esc quits.

pub mod qubix;

mod light;
mod random;
mod sky;
mod snow;
mod tree;

use std::cell::RefCell;

use light::{Light, Rgb, HEIGHT, WIDTH};
use qubix::{key, Canvas, Context, Key, RawCanvas, Rect, Theme};
use random::Random;
use sky::Sky;
use snow::Snow;
use tree::Tree;

/// Seconds; longer pauses don't make things jump.
const MAX_STEP: f32 = 0.05;
/// Radians per second, per key press.
const SPIN_STEP: f32 = 0.3;
const SPREAD_STEP: f32 = 0.25;
const HINT: &str = "Z/C spin F/X cloud S snow ENT colour";
const HINT_SECONDS: f32 = 6.0;
const MESSAGE_SECONDS: f32 = 2.0;
const GREETING: &str = "Merry Christmas";
const YEAR: &str = "2026";
/// On the right, centred on the greeting's two lines.
const TAG: &str = "0x4A0000";
const TEXT_MARGIN: i32 = 10;
const GREETING_Y: i32 = 60;
const LINE_SPACING: i32 = 18;
const CHARACTER_WIDTH: i32 = 8;

fn rgb(color: qubix::Color) -> Rgb {
    (color.r as f32, color.g as f32, color.b as f32)
}

struct App {
    random: Random,
    sky: Sky,
    tree: Tree,
    snow: Snow,
    light: Light,
    time: f32,
    /// Shown at the bottom until message_until.
    message: String,
    message_until: f32,
}

impl App {
    fn new() -> App {
        let mut random = Random::new(0x1225_2025);
        let sky = Sky::new(&mut random);
        let tree = Tree::new(&mut random);
        let snow = Snow::new(&mut random);
        App {
            random,
            sky,
            tree,
            snow,
            light: Light::new(),
            time: 0.0,
            message: HINT.to_string(),
            message_until: HINT_SECONDS,
        }
    }

    fn say(&mut self, message: String) {
        self.message = message;
        self.message_until = self.time + MESSAGE_SECONDS;
    }

    /// Returns true when the app should quit.
    fn handle_key(&mut self, key: &Key) -> bool {
        if !key.down {
            return false;
        }
        let pressed = key.character().map(|character| character.to_ascii_lowercase());
        match (pressed, key.named) {
            (Some('z'), _) | (None, key::LEFT) => {
                let spin = self.tree.change_spin(-SPIN_STEP);
                self.say(format!("Spin {spin:+.1}"));
            }
            (Some('c'), _) | (None, key::RIGHT) => {
                let spin = self.tree.change_spin(SPIN_STEP);
                self.say(format!("Spin {spin:+.1}"));
            }
            (Some('f'), _) | (None, key::UP) => {
                let spread = self.tree.change_spread(SPREAD_STEP);
                self.say(format!("Cloud {spread:.2}"));
            }
            (Some('x'), _) | (None, key::DOWN) => {
                let spread = self.tree.change_spread(-SPREAD_STEP);
                self.say(format!("Cloud {spread:.2}"));
            }
            (Some('l'), _) => {
                let on = self.tree.toggle_lights();
                self.say(format!("Lights {}", if on { "on" } else { "off" }));
            }
            (Some('s'), _) => {
                let level = self.snow.next_level();
                self.say(format!("Snow: {level}"));
            }
            (None, key::ENTER) => {
                let palette = self.tree.next_palette();
                self.say(format!("Colour: {}", PALETTE_NAMES[palette]));
            }
            (None, key::SPACE) => {
                let spinning = self.tree.toggle_spin();
                self.say(if spinning { "Spinning" } else { "Paused" }.to_string());
            }
            (None, key::ESC) => return true,
            _ => {
                self.message = HINT.to_string();
                self.message_until = self.time + HINT_SECONDS;
            }
        }
        false
    }

    fn update(&mut self, seconds: f32) {
        self.time += seconds;
        self.sky.update(seconds, &mut self.random);
        self.tree.update(seconds, &mut self.random);
        self.snow.update(seconds, self.time, &mut self.random);
    }

    /// The text colour: the tree's colour at `t` (0..1), a little whiter.
    fn text_color(&self, theme: &Theme, t: f32, strength: f32) -> qubix::Color {
        let (red, green, blue) = tree::color_at(tree::palettes(theme)[self.tree.palette()].1, t);
        let channel = |value: f32| ((value + (255.0 - value) * 0.3) * strength).clamp(0.0, 255.0) as u8;
        qubix::Color { r: channel(red), g: channel(green), b: channel(blue) }
    }

    /// Text in the palette's colours: with a gradient each letter takes the colour a step
    /// further along it, left to right.
    fn draw_text(&self, canvas: &mut Canvas, theme: &Theme, x: i32, y: i32, text: &str, strength: f32) {
        let last = (text.len().max(2) - 1) as f32;
        for (index, letter) in text.char_indices() {
            let color = self.text_color(theme, index as f32 / last, strength);
            canvas.text(x + index as i32 * CHARACTER_WIDTH, y, &letter.to_string(), color);
        }
    }

    /// "Merry Christmas" and the year on the left like a card, and the tag on the right: the
    /// same distance from the edge, centred on the two lines.
    fn draw_greeting(&self, canvas: &mut Canvas, theme: &Theme) {
        let glow = 0.85 + 0.15 * (self.time * 1.5).sin();
        self.draw_text(canvas, theme, TEXT_MARGIN, GREETING_Y, GREETING, glow);
        self.draw_text(canvas, theme, TEXT_MARGIN, GREETING_Y + LINE_SPACING, YEAR, 0.7 * glow);
        let tag_x = WIDTH as i32 - TEXT_MARGIN - TAG.len() as i32 * CHARACTER_WIDTH;
        self.draw_text(canvas, theme, tag_x, GREETING_Y + LINE_SPACING / 2, TAG, glow);
    }

    fn draw_message(&self, canvas: &mut Canvas, theme: &Theme) {
        if self.time > self.message_until {
            return;
        }
        let x = (WIDTH as i32 - self.message.len() as i32 * CHARACTER_WIDTH) / 2;
        self.draw_text(canvas, theme, x, HEIGHT as i32 - 14, &self.message, 0.9);
    }

    fn render(&mut self, canvas: &mut Canvas, context: &Context) {
        let theme = context.theme();
        let tint = tree::color_at(tree::palettes(theme)[self.tree.palette()].1, 0.5);
        self.sky.draw(&mut self.light, self.time, rgb(theme.background), rgb(theme.name), tint);
        self.tree.draw(&mut self.light, self.time, theme);
        self.snow.draw(&mut self.light, self.time, rgb(theme.name), tint);
        canvas.image(Rect::new(0, 0, WIDTH as i32, HEIGHT as i32), self.light.bytes());
        self.draw_greeting(canvas, theme);
        self.draw_message(canvas, theme);
    }
}

/// The names of tree::palettes, for the messages.
const PALETTE_NAMES: [&str; 5] = ["Dusk", "Highlight", "Icon", "Name", "Main"];

thread_local! {
    static APP: RefCell<App> = RefCell::new(App::new());
}

#[no_mangle]
pub extern "C" fn qubix_app_start() {}

#[no_mangle]
pub extern "C" fn qubix_app_handle_key(key: Key) -> bool {
    APP.with_borrow_mut(|app| app.handle_key(&key))
}

/// # Safety
///
/// The kit passes a canvas and a context that stay valid for this call.
#[no_mangle]
pub unsafe extern "C" fn qubix_app_render(canvas: *mut RawCanvas, context: *const Context) {
    let context = unsafe { &*context };
    let mut canvas = Canvas::new(canvas);
    APP.with_borrow_mut(|app| app.render(&mut canvas, context));
}

/// About 60 frames a second: the tree always moves.
#[no_mangle]
pub extern "C" fn qubix_app_tick_interval() -> i32 {
    16
}

#[no_mangle]
pub extern "C" fn qubix_app_tick(elapsed_ms: u32) {
    APP.with_borrow_mut(|app| app.update((elapsed_ms as f32 / 1000.0).min(MAX_STEP)));
}
