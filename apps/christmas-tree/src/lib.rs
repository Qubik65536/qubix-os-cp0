// SPDX-FileCopyrightText: 2026 Qian Qian "Qubik"
// SPDX-License-Identifier: MIT

//! Christmas Tree: a turning cloud of glowing particles spiralling up into a tree, under a
//! starry sky with falling snow. Every pixel of the scene is computed here and drawn by the kit
//! as an image; the scene's colours come from a palette (palette.rs), the interface's from the
//! theme.
//!
//! Enter or 1 to 7 change the palette, Z/C spin the tree, Space pauses it, F/X make the cloud
//! looser or tighter, S changes the snow, L turns the fairy lights on or off, Fn+H shows every
//! key with its value, Esc quits. The choices are kept between runs (settings.rs).

mod light;
mod palette;
mod random;
#[path = "../../arcade/src/replace.rs"]
mod replace;
#[path = "../../arcade/src/season.rs"]
mod season;
mod settings;
mod sky;
mod snow;
mod tree;

use std::path::PathBuf;

use light::{Light, Rgb, HEIGHT, WIDTH};
use palette::{color_at, Palette};
use qubix::{
    cap_height, key, text_width, Action, Canvas, Color, Context, Font, Hint, Key, Rect, Render, Status, Theme,
};
use random::Random;
use season::Date;
use settings::{Settings, SNOW_LEVELS};
use sky::Sky;
use snow::Snow;
use tree::Tree;

/// Seconds; longer pauses don't make things jump.
const MAX_STEP: f32 = 0.05;
/// Radians per second, per key press.
const SPIN_STEP: f32 = 0.3;
const CLOUD_STEP: f32 = 0.25;
/// How long a notice stays, and how long it then takes to fade.
const NOTICE_SECONDS: f32 = 1.8;
const HINT_SECONDS: f32 = 5.0;
const FADE_SECONDS: f32 = 0.5;
/// The keys a first look needs; the keys card has the rest.
const HINTS: [Hint; 2] = [Hint { key: "Ent", action: "Colour" }, Hint { key: "Fn+H", action: "Keys" }];
const GREETING: &str = "Merry Christmas";
/// Until this day of January it is still the Christmas of the year before.
const LAST_DAY: u8 = 5;
/// On the right, centred on the greeting's two lines.
const TAG: &str = "0x4A0000";
const TEXT_MARGIN: i32 = 10;
const GREETING_Y: i32 = 60;
const LINE_SPACING: i32 = 18;
const CHARACTER_WIDTH: i32 = 8;
/// The notice sits where the hint bar would be.
const NOTICE_Y: i32 = 153;
const NOTICE_HEIGHT: i32 = 17;
/// How much the scene darkens behind text, towards the theme's background.
const NOTICE_SHADE: f32 = 0.75;
const CARD_SHADE: f32 = 0.82;
const CARD_TOP: i32 = 27;
const CARD_ROW: i32 = 20;
const CARD_MARGIN: i32 = 12;
/// The same for every key, so that what they change lines up.
const BADGE_WIDTH: i32 = 48;

/// The year of the Christmas that is closest to a day.
fn christmas_year(today: Date) -> u16 {
    if today.month == 1 && today.day <= LAST_DAY {
        today.year - 1
    } else {
        today.year
    }
}

fn rgb(color: Color) -> Rgb {
    (color.r as f32, color.g as f32, color.b as f32)
}

/// A theme role faded towards the background by `opacity` (1 is the role itself), so that
/// fading text stays within the theme's colours.
fn faded(role: Color, background: Color, opacity: f32) -> Color {
    let channel = |to: u8, from: u8| (from as f32 + (to as f32 - from as f32) * opacity).round() as u8;
    Color { r: channel(role.r, background.r), g: channel(role.g, background.g), b: channel(role.b, background.b) }
}

/// A key in a badge, as the hint bar draws it. Returns the x after it.
fn draw_badge(canvas: &mut Canvas, x: i32, y: i32, width: i32, key: &str, fill: Color, text: Color) -> i32 {
    canvas.fill(Rect::new(x, y, width, cap_height(Font::Mono) + 5), fill);
    canvas.text(x + (width - text_width(key)) / 2, y + 2, key, text);
    x + width
}

/// What the bottom of the screen says for a moment.
#[derive(Clone, PartialEq, Debug)]
enum Notice {
    /// What changed and its new value, such as "Snow" and "Heavy".
    Changed(&'static str, String),
    /// The first keys to try.
    Hints,
}

impl Notice {
    /// The widths of its parts, and of the whole.
    fn width(&self) -> i32 {
        match self {
            Notice::Changed(what, value) => text_width(what) + 8 + text_width(value),
            Notice::Hints => {
                HINTS.iter().map(|hint| text_width(hint.key) + 8 + 5 + text_width(hint.action)).sum::<i32>() + 10
            }
        }
    }

    fn draw(&self, canvas: &mut Canvas, theme: &Theme, x: i32, opacity: f32) {
        let fade = |role: Color| faded(role, theme.background, opacity);
        let y = NOTICE_Y + (NOTICE_HEIGHT - cap_height(Font::Mono)) / 2;
        match self {
            Notice::Changed(what, value) => {
                canvas.text(x, y, what, fade(theme.text));
                canvas.text(x + text_width(what) + 8, y, value, fade(theme.highlight));
            }
            Notice::Hints => {
                let mut left = x;
                for hint in HINTS {
                    let width = text_width(hint.key) + 8;
                    left = draw_badge(canvas, left, y - 2, width, hint.key, fade(theme.main), fade(theme.text_on_main))
                        + 5;
                    canvas.text(left, y, hint.action, fade(theme.text));
                    left += text_width(hint.action) + 10;
                }
            }
        }
    }
}

struct App {
    random: Random,
    sky: Sky,
    tree: Tree,
    snow: Snow,
    light: Light,
    time: f32,
    settings: Settings,
    /// Where the settings are saved; None in tests.
    store: Option<PathBuf>,
    /// The file is there and can't be read, so it stays as it is.
    is_locked: bool,
    /// The last change isn't in the file.
    is_lost: bool,
    /// Space stops the spin for the moment; it isn't saved.
    paused: bool,
    /// The keys card that Fn+H opens.
    card: bool,
    notice: Notice,
    notice_until: f32,
    /// A date instead of that of the device.
    stand_in: Option<Date>,
}

impl App {
    fn new(settings: Settings, store: Option<PathBuf>) -> App {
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
            settings,
            store,
            is_locked: false,
            is_lost: false,
            paused: false,
            card: false,
            notice: Notice::Hints,
            notice_until: HINT_SECONDS,
            stand_in: None,
        }
    }

    /// The app as the user left it, from the settings file.
    fn load() -> App {
        let store = settings::path(|name| std::env::var(name).ok());
        App { stand_in: season::stand_in(), ..App::from_file(store) }
    }

    fn from_file(store: Option<PathBuf>) -> App {
        let read = store.as_deref().map_or(Ok(Settings::default()), settings::load);
        let is_locked = read.is_err();
        App { is_locked, ..App::new(read.unwrap_or_default(), store) }
    }

    fn save(&mut self) {
        let store = self.store.as_ref();
        self.is_lost = self.is_locked || store.is_some_and(|store| settings::save(store, &self.settings).is_err());
    }

    fn show(&mut self, notice: Notice, seconds: f32) {
        self.notice = notice;
        self.notice_until = self.time + seconds;
    }

    /// The notice and how visible it is now (0..1), while it shows.
    fn visible_notice(&self) -> Option<(&Notice, f32)> {
        let opacity = ((self.notice_until - self.time) / FADE_SECONDS).min(1.0);
        (opacity > 0.0).then_some((&self.notice, opacity))
    }

    fn palette_label(&self) -> String {
        format!("{} {}/{}", palette::name_of(self.settings.palette), self.settings.palette + 1, palette::COUNT)
    }

    fn spin_label(&self) -> String {
        format!("{:+.1}", self.settings.spin)
    }

    fn on_off(on: bool) -> String {
        if on { "On" } else { "Off" }.to_string()
    }

    /// Keeps a changed setting, and says what changed. With a file that can't be written the
    /// choice is forgotten next time, so the notice says that too.
    fn changed(&mut self, what: &'static str, value: String) {
        self.save();
        let value = if self.is_lost { format!("{value}, Not Saved") } else { value };
        self.show(Notice::Changed(what, value), NOTICE_SECONDS);
    }

    /// Returns true when the app should quit.
    fn handle_key(&mut self, key: &Key) -> bool {
        // Keys with Ctrl or Alt belong to nothing here; a release does nothing.
        if !key.down || key.ctrl || key.alt {
            return false;
        }
        let pressed = key.character().map(|character| character.to_ascii_lowercase());
        // The spin and the cloud go on while their key is held. All others act once for each press.
        let is_held_on = matches!(
            (pressed, key.named),
            (Some('z' | 'c' | 'f' | 'x'), _) | (None, key::LEFT | key::RIGHT | key::UP | key::DOWN)
        );
        if key.repeat && !is_held_on {
            return false;
        }
        match (pressed, key.named) {
            (None, key::ESC) if self.card => self.card = false,
            (None, key::ESC) => return true,
            (Some('h'), _) | (None, key::HELP) => self.card = !self.card,
            (None, key::ENTER) => {
                self.settings.next_palette();
                self.changed("Colour", self.palette_label());
            }
            (Some(digit @ '1'..='9'), _) if (digit as usize - '1' as usize) < palette::COUNT => {
                self.settings.palette = digit as usize - '1' as usize;
                self.changed("Colour", self.palette_label());
            }
            (Some('z'), _) | (None, key::LEFT) => {
                self.settings.change_spin(-SPIN_STEP);
                self.paused = false;
                self.changed("Spin", self.spin_label());
            }
            (Some('c'), _) | (None, key::RIGHT) => {
                self.settings.change_spin(SPIN_STEP);
                self.paused = false;
                self.changed("Spin", self.spin_label());
            }
            (None, key::SPACE) => {
                self.paused = !self.paused;
                self.show(Notice::Changed("Pause", App::on_off(self.paused)), NOTICE_SECONDS);
            }
            (Some('f'), _) | (None, key::UP) => {
                self.settings.change_cloud(CLOUD_STEP);
                self.changed("Cloud", format!("{:.2}", self.settings.cloud));
            }
            (Some('x'), _) | (None, key::DOWN) => {
                self.settings.change_cloud(-CLOUD_STEP);
                self.changed("Cloud", format!("{:.2}", self.settings.cloud));
            }
            (Some('s'), _) => {
                self.settings.next_snow();
                self.changed("Snow", SNOW_LEVELS[self.settings.snow].to_string());
            }
            (Some('l'), _) => {
                self.settings.lights = !self.settings.lights;
                self.changed("Lights", App::on_off(self.settings.lights));
            }
            _ if !self.card => self.show(Notice::Hints, HINT_SECONDS),
            _ => {}
        }
        false
    }

    fn update(&mut self, seconds: f32) {
        self.time += seconds;
        let spin = if self.paused { 0.0 } else { self.settings.spin };
        self.sky.update(seconds, &mut self.random);
        self.tree.update(seconds, spin, self.settings.cloud, &mut self.random);
        self.snow.update(seconds, self.time, self.settings.snow, &mut self.random);
    }

    /// The greeting's colour: the tree's colour at `t` (0..1), a little whiter. The greeting
    /// is part of the picture, like a card's printing, so it takes the palette's colours.
    fn greeting_color(palette: &Palette, t: f32, strength: f32) -> Color {
        let (red, green, blue) = color_at(palette.tree, t);
        let channel = |value: f32| ((value + (255.0 - value) * 0.3) * strength).clamp(0.0, 255.0) as u8;
        Color { r: channel(red), g: channel(green), b: channel(blue) }
    }

    /// Text in the palette's colours: with a gradient each letter takes the colour a step
    /// further along it, left to right.
    fn draw_greeting_text(canvas: &mut Canvas, palette: &Palette, x: i32, y: i32, text: &str, strength: f32) {
        let last = (text.len().max(2) - 1) as f32;
        for (index, letter) in text.char_indices() {
            let color = App::greeting_color(palette, index as f32 / last, strength);
            canvas.text(x + index as i32 * CHARACTER_WIDTH, y, &letter.to_string(), color);
        }
    }

    /// The year under the greeting, or None while the device doesn't know the date.
    fn year(&self, status: &Status) -> Option<u16> {
        let device = Date { year: status.year, month: status.month, day: status.day };
        season::today(self.stand_in, device).map(christmas_year)
    }

    /// "Merry Christmas" and the year on the left like a card, and the tag on the right: the
    /// same distance from the edge, centred on the two lines.
    fn draw_greeting(&self, canvas: &mut Canvas, palette: &Palette, year: Option<u16>) {
        let glow = 0.85 + 0.15 * (self.time * 1.5).sin();
        App::draw_greeting_text(canvas, palette, TEXT_MARGIN, GREETING_Y, GREETING, glow);
        if let Some(year) = year {
            let text = year.to_string();
            App::draw_greeting_text(canvas, palette, TEXT_MARGIN, GREETING_Y + LINE_SPACING, &text, 0.7 * glow);
        }
        let tag_x = WIDTH as i32 - TEXT_MARGIN - TAG.len() as i32 * CHARACTER_WIDTH;
        App::draw_greeting_text(canvas, palette, tag_x, GREETING_Y + LINE_SPACING / 2, TAG, glow);
    }

    /// Each key, what it changes and its value now.
    fn card_rows(&self) -> [(&'static str, &'static str, String); 6] {
        [
            ("Ent", "Colour", self.palette_label()),
            ("Z/C", "Spin", self.spin_label()),
            ("Spc", "Pause", App::on_off(self.paused)),
            ("F/X", "Cloud", format!("{:.2}", self.settings.cloud)),
            ("S", "Snow", SNOW_LEVELS[self.settings.snow].to_string()),
            ("L", "Lights", App::on_off(self.settings.lights)),
        ]
    }

    /// The title of the keys card. No notice shows over the card, so this says that a change isn't in the file.
    fn card_title(&self) -> &'static str {
        if self.is_lost {
            "Not Saved"
        } else {
            "Christmas Tree"
        }
    }

    /// The keys card, over the darkened scene, with the system's title and hint bars.
    fn draw_card(&self, canvas: &mut Canvas, theme: &Theme) {
        canvas.title_bar(self.card_title());
        for (row, (key, action, value)) in self.card_rows().iter().enumerate() {
            let y = CARD_TOP + row as i32 * CARD_ROW;
            let text_y = y + 2;
            let after = draw_badge(canvas, CARD_MARGIN, y, BADGE_WIDTH, key, theme.main, theme.text_on_main);
            canvas.text(after + 10, text_y, action, theme.text);
            canvas.text_right(WIDTH as i32 - CARD_MARGIN, text_y, value, theme.highlight);
        }
        let digits = format!("1-{}", palette::COUNT);
        canvas.hint_bar(&[Hint { key: "Esc", action: "Back" }, Hint { key: &digits, action: "Colour" }], 0, 0);
    }

    fn render(&mut self, canvas: &mut Canvas, context: &Context) {
        let theme = context.theme();
        let palette = palette::palette(self.settings.palette, theme);
        let tint = color_at(palette.tree, 0.5);
        self.sky.draw(&mut self.light, self.time, palette.sky, palette.star, tint);
        self.tree.draw(&mut self.light, self.time, &palette, self.settings.cloud, self.settings.lights);
        self.snow.draw(&mut self.light, self.time, self.settings.snow, palette.snow, tint);
        let background = rgb(theme.background);
        let notice =
            if self.card { None } else { self.visible_notice().map(|(notice, opacity)| (notice.clone(), opacity)) };
        if self.card {
            self.light.shade(Rect::new(0, 0, WIDTH as i32, HEIGHT as i32), background, CARD_SHADE, 0);
        } else if let Some((notice, opacity)) = &notice {
            let width = notice.width() + 24;
            let x = (WIDTH as i32 - width) / 2;
            self.light.shade(
                Rect::new(x, NOTICE_Y - 2, width, NOTICE_HEIGHT + 4),
                background,
                NOTICE_SHADE * *opacity,
                6,
            );
        }
        canvas.image(Rect::new(0, 0, WIDTH as i32, HEIGHT as i32), self.light.bytes());
        if self.card {
            self.draw_card(canvas, theme);
            return;
        }
        self.draw_greeting(canvas, &palette, self.year(&context.status));
        if let Some((notice, opacity)) = notice {
            notice.draw(canvas, theme, (WIDTH as i32 - notice.width()) / 2, opacity);
        }
    }
}

impl Default for App {
    /// Reads the settings file, which the kit does before the first frame.
    fn default() -> App {
        App::load()
    }
}

impl Render for App {
    fn handle_key(&mut self, key: &Key) -> Action {
        if App::handle_key(self, key) {
            // The last chance for what couldn't be saved.
            if self.is_lost {
                self.save();
            }
            Action::Quit
        } else {
            Action::Stay
        }
    }

    fn render(&mut self, canvas: &mut Canvas, context: &Context) {
        App::render(self, canvas, context);
    }

    /// About 60 frames a second, as the tree always moves. Behind the card it stands still, and a key draws it anew.
    fn tick_interval(&self) -> Option<u32> {
        (!self.card).then_some(16)
    }

    fn tick(&mut self, elapsed_ms: u32) -> Action {
        self.update((elapsed_ms as f32 / 1000.0).min(MAX_STEP));
        Action::Stay
    }
}

qubix::render_app!(App);

#[cfg(test)]
mod tests {
    use super::{App, Date, Notice, HINT_SECONDS, NOTICE_SECONDS, TEXT_MARGIN, WIDTH};
    use crate::palette::{self, tests::themes};
    use crate::settings::{self, Settings};
    use qubix::{key, Canvas, Key};

    fn app() -> App {
        App::new(Settings::default(), None)
    }

    fn press(app: &mut App, key: Key) -> bool {
        app.handle_key(&key)
    }

    #[test]
    fn enter_and_digits_change_the_palette_and_say_so() {
        let mut app = app();
        press(&mut app, Key::named(key::ENTER));
        assert_eq!(app.settings.palette, 1);
        assert_eq!(app.notice, Notice::Changed("Colour", format!("Lavender-White 2/{}", palette::COUNT)));
        press(&mut app, Key::typed('7'));
        assert_eq!(app.notice, Notice::Changed("Colour", "Theme 7/7".to_string()));
        press(&mut app, Key::named(key::ENTER));
        assert_eq!(app.settings.palette, 0); // back to Slate-Orange
        press(&mut app, Key::typed('8')); // no eighth palette: only the hints
        assert_eq!((app.settings.palette, &app.notice), (0, &Notice::Hints));
    }

    #[test]
    fn letters_change_the_scene_in_either_case() {
        let mut app = app();
        press(&mut app, Key::typed('S'));
        assert_eq!(app.notice, Notice::Changed("Snow", "Heavy".to_string()));
        press(&mut app, Key::typed('l'));
        assert!(!app.settings.lights);
        press(&mut app, Key::typed('c'));
        assert_eq!(app.notice, Notice::Changed("Spin", "+0.8".to_string()));
        press(&mut app, Key::named(key::DOWN));
        assert_eq!(app.settings.cloud, 0.75);
        press(&mut app, Key::named(key::SPACE));
        assert!(app.paused);
        press(&mut app, Key::typed('z')); // spinning again, slower
        assert!(!app.paused && app.settings.spin == 0.5);
    }

    #[test]
    fn modified_keys_and_releases_do_nothing() {
        let mut app = app();
        let before = app.settings;
        press(&mut app, Key { ctrl: true, ..Key::typed('s') });
        press(&mut app, Key { down: false, ..Key::named(key::ENTER) });
        assert_eq!(app.settings, before);
    }

    #[test]
    fn a_held_key_goes_on_only_for_the_spin_and_the_cloud() {
        let held = |key: Key| Key { repeat: true, ..key };
        let file = std::env::temp_dir().join(format!("christmas-tree-held-{}.conf", std::process::id()));
        let mut app = App::new(Settings::default(), Some(file.clone()));
        let before = app.settings;
        for key in [key::ENTER, key::SPACE, key::HELP, key::ESC].map(Key::named) {
            assert!(!press(&mut app, held(key)));
        }
        for letter in "137slhq".chars() {
            press(&mut app, held(Key::typed(letter)));
        }
        assert!(app.settings == before && !app.paused && !app.card && !file.exists());
        for key in [Key::typed('c'), Key::named(key::RIGHT), Key::typed('f'), Key::named(key::UP)] {
            press(&mut app, held(key));
        }
        let _ = std::fs::remove_file(&file);
        assert_eq!((app.settings.spin, app.settings.cloud), (before.spin + 0.6, before.cloud + 0.5));
    }

    #[test]
    fn nothing_ticks_behind_the_card() {
        let mut app = app();
        assert_eq!(qubix::Render::tick_interval(&app), Some(16));
        press(&mut app, Key::named(key::HELP));
        assert_eq!(qubix::Render::tick_interval(&app), None);
        press(&mut app, Key::named(key::ESC));
        assert_eq!(qubix::Render::tick_interval(&app), Some(16));
    }

    #[test]
    fn fn_h_opens_the_keys_card_and_esc_closes_it_before_quitting() {
        let mut app = app();
        assert!(!press(&mut app, Key::named(key::HELP)));
        assert!(app.card);
        press(&mut app, Key::typed('s')); // keys still work, and the card shows the value
        assert_eq!((app.card_rows()[4].2.as_str(), app.card_title()), ("Heavy", "Christmas Tree"));
        assert!(!press(&mut app, Key::named(key::ESC)));
        assert!(!app.card);
        assert!(press(&mut app, Key::named(key::ESC)));
    }

    #[test]
    fn notices_fade_and_an_unknown_key_brings_back_the_hints() {
        let mut app = app();
        assert!(app.visible_notice().is_some());
        app.update(0.05);
        for _ in 0..((HINT_SECONDS + 1.0) / 0.05) as usize {
            app.update(0.05);
        }
        assert!(app.visible_notice().is_none());
        press(&mut app, Key::typed('q'));
        assert_eq!(app.visible_notice().map(|(notice, _)| notice), Some(&Notice::Hints));
        press(&mut app, Key::typed('s'));
        for _ in 0..((NOTICE_SECONDS - 0.25) / 0.05) as usize {
            app.update(0.05);
        }
        let (_, opacity) = app.visible_notice().unwrap();
        assert!(opacity > 0.0 && opacity < 1.0, "{opacity}: half way through fading");
    }

    #[test]
    fn a_change_is_saved_at_once() {
        let file = std::env::temp_dir().join(format!("christmas-tree-app-{}.conf", std::process::id()));
        let mut app = App::new(Settings::default(), Some(file.clone()));
        press(&mut app, Key::typed('3'));
        press(&mut app, Key::named(key::SPACE)); // a pause is for now only
        let saved = settings::load(&file).unwrap();
        let _ = std::fs::remove_file(&file);
        assert_eq!(saved.palette, 2);
        assert_eq!(saved, app.settings);
    }

    #[cfg(unix)]
    #[test]
    fn a_file_that_cannot_be_read_stays_as_it_is() {
        use std::os::unix::fs::PermissionsExt;
        let file = std::env::temp_dir().join(format!("christmas-tree-kept-{}.conf", std::process::id()));
        for (bytes, mode) in [(&b"# Caf\xE9\npalette gold\n"[..], 0o600), (b"palette gold\n", 0o200)] {
            std::fs::write(&file, bytes).unwrap();
            std::fs::set_permissions(&file, std::fs::Permissions::from_mode(mode)).unwrap();
            let mut app = App::from_file(Some(file.clone()));
            press(&mut app, Key::typed('2'));
            assert_eq!(
                app.notice,
                Notice::Changed("Colour", format!("Lavender-White 2/{}, Not Saved", palette::COUNT))
            );
            assert!(matches!(qubix::Render::handle_key(&mut app, &Key::named(key::ESC)), qubix::Action::Quit));
            std::fs::set_permissions(&file, std::fs::Permissions::from_mode(0o600)).unwrap();
            assert_eq!(std::fs::read(&file).unwrap(), bytes);
            std::fs::remove_file(&file).unwrap();
        }
    }

    #[test]
    fn a_change_that_cannot_be_saved_says_so() {
        // A file stands where the folder of the settings would be.
        let blocked = std::env::temp_dir().join(format!("christmas-tree-blocked-{}", std::process::id()));
        std::fs::write(&blocked, "mine").unwrap();
        let mut app = App::new(Settings::default(), Some(blocked.join("christmas-tree.conf")));
        press(&mut app, Key::named(key::ENTER));
        assert_eq!(app.settings.palette, 1);
        assert_eq!(app.notice, Notice::Changed("Colour", format!("Lavender-White 2/{}, Not Saved", palette::COUNT)));
        assert!(app.notice.width() < WIDTH as i32 - 2 * TEXT_MARGIN);
        press(&mut app, Key::named(key::SPACE)); // a pause is never saved, and says nothing of it
        assert_eq!(app.notice, Notice::Changed("Pause", "On".to_string()));
        assert_eq!(app.card_title(), "Not Saved"); // for as long as it is so
        assert_eq!(std::fs::read_to_string(&blocked).unwrap(), "mine");
        let _ = std::fs::remove_file(&blocked);
    }

    #[test]
    fn the_greeting_names_the_christmas_that_is_closest() {
        let mut app = app();
        let mut status = qubix::stand_ins::context(&themes()[0]).status;
        // As the date goes on while the app is open, or while it is behind another one.
        for (year, month, day, expected) in [
            (1970, 1, 1, None),
            (2026, 12, 10, Some(2026)),
            (2026, 12, 31, Some(2026)),
            (2027, 1, 1, Some(2026)),
            (2027, 1, 5, Some(2026)),
            (2027, 1, 6, Some(2027)),
            (2027, 6, 1, Some(2027)),
            (2028, 12, 24, Some(2028)),
        ] {
            (status.year, status.month, status.day) = (year, month, day);
            assert_eq!(app.year(&status), expected, "{year}-{month}-{day}");
        }
        app.stand_in = Some(Date { year: 2031, month: 1, day: 2 });
        assert_eq!(app.year(&status), Some(2030));
    }

    #[test]
    fn every_palette_renders_with_and_without_the_card() {
        for theme in &themes() {
            let context = qubix::stand_ins::context(theme);
            let mut app = app();
            for _ in 0..palette::COUNT {
                app.update(0.016);
                app.render(&mut Canvas::new(std::ptr::null_mut()), &context);
                press(&mut app, Key::named(key::HELP));
                app.render(&mut Canvas::new(std::ptr::null_mut()), &context);
                press(&mut app, Key::named(key::HELP));
                press(&mut app, Key::named(key::ENTER));
            }
        }
    }
}
