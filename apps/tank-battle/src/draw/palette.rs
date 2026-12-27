//! The colours of the game, all made from the roles of the theme.

use arcade::mix;
use qubix::{Color, Theme};

/// The colours of one tank.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub struct Coat {
    pub body: Color,
    pub light: Color,
    pub dark: Color,
    pub outline: Color,
    pub gun: Color,
    pub track: Color,
    pub cleat: Color,
}

#[derive(Clone, Copy, Debug)]
pub struct Palette {
    pub ground: Color,
    pub pebble: Color,
    pub brick: Color,
    pub brick_light: Color,
    pub mortar: Color,
    pub steel: Color,
    pub steel_light: Color,
    pub steel_dark: Color,
    pub water: Color,
    pub wave: Color,
    pub ice: Color,
    pub gleam: Color,
    pub leaf: Color,
    pub leaf_light: Color,
    pub leaf_dark: Color,
    pub players: [Coat; 2],
    pub enemy: Coat,
    /// A tank with a pickup blinks in it.
    pub carrier: Coat,
    pub flash: Color,
    pub fire: Color,
    pub ember: Color,
    pub smoke: Color,
    /// The panel beside the field, and its quiet parts.
    pub panel: Color,
    pub line: Color,
    pub quiet: Color,
}

impl Coat {
    fn new(color: Color, theme: &Theme) -> Coat {
        let toward = |other: Color, part: u8| mix(color, other, part);
        Coat {
            body: color,
            light: toward(theme.name, 130),
            dark: toward(theme.background, 105),
            outline: toward(theme.background, 185),
            gun: toward(theme.name, 170),
            track: toward(theme.background, 165),
            cleat: toward(theme.background, 50),
        }
    }

    /// The coat of a tank that stands still in the frost, or that lost some of its armour.
    pub fn toward(self, color: Color, part: u8) -> Coat {
        let Coat { body, light, dark, outline, gun, track, cleat } = self;
        let [body, light, dark, outline, gun, track, cleat] =
            [body, light, dark, outline, gun, track, cleat].map(|own| mix(own, color, part));
        Coat { body, light, dark, outline, gun, track, cleat }
    }
}

impl Palette {
    pub fn new(theme: &Theme) -> Palette {
        let over = |color: Color, part: u8| mix(theme.background, color, part);
        Palette {
            ground: theme.background,
            pebble: over(theme.tile, 200),
            brick: over(theme.highlight, 118),
            brick_light: over(theme.highlight, 165),
            mortar: over(theme.highlight, 45),
            steel: over(theme.name, 130),
            steel_light: over(theme.name, 215),
            steel_dark: over(theme.name, 65),
            water: over(theme.main, 85),
            wave: over(theme.main, 200),
            ice: over(theme.name, 40),
            gleam: over(theme.name, 95),
            leaf: over(theme.text, 95),
            leaf_light: over(theme.text, 160),
            leaf_dark: over(theme.text, 45),
            players: [Coat::new(theme.highlight, theme), Coat::new(theme.name, theme)],
            enemy: Coat::new(theme.icon, theme),
            carrier: Coat::new(theme.name, theme),
            flash: theme.name,
            fire: theme.highlight,
            ember: over(theme.highlight, 130),
            smoke: over(theme.text, 110),
            panel: theme.tile,
            line: theme.main,
            quiet: over(theme.text, 60),
        }
    }
}

#[cfg(test)]
pub mod tests {
    use super::Palette;
    use qubix::{Color, Theme};

    /// The two themes that come with the system, as kit/assets/themes has them.
    pub fn themes() -> [Theme; 2] {
        let color = |value: u32| Color { r: (value >> 16) as u8, g: (value >> 8) as u8, b: value as u8 };
        let theme = |roles: [u32; 11], selected_fill| Theme {
            main: color(roles[0]),
            text_on_main: color(roles[1]),
            highlight: color(roles[2]),
            background: color(roles[3]),
            tile: color(roles[4]),
            selected_tile: color(roles[5]),
            icon: color(roles[6]),
            name: color(roles[7]),
            text: color(roles[8]),
            wallpaper: color(roles[9]),
            disabled: color(roles[10]),
            selected_fill,
        };
        let default = [
            0x56728B, 0xFFFFFF, 0xFF7E30, 0x081018, 0x182029, 0x56728B, 0x7490A9, 0xCFDAE2, 0x94A9BA, 0x2F4252,
            0x647A8E,
        ];
        let orange = [
            0xFF7E30, 0x16181A, 0x8CB4D5, 0x101010, 0x181C21, 0x292C31, 0xFF7E30, 0xE6E8EA, 0xA6ABB0, 0x3A3F44,
            0x70757A,
        ];
        [theme(default, true), theme(orange, false)]
    }

    #[test]
    fn the_two_players_and_the_computer_differ_in_brightness_too() {
        let brightness = |color: Color| (color.r as i32 * 3 + color.g as i32 * 6 + color.b as i32) / 10;
        for theme in themes() {
            let palette = Palette::new(&theme);
            let [one, two] = palette.players.map(|coat| brightness(coat.body));
            assert!((one - two).abs() > 40, "{one} {two}");
            assert_ne!(palette.players[0], palette.enemy);
        }
    }
}
