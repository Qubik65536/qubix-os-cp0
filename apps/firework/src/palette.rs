//! The palettes of the scene: the colours of the shells, the night, the city and the water, all in this one table.
//!
//! The scene is artwork, like the pixels of a photo, so a palette may have fixed colours. They were chosen together,
//! and the roles of a theme can't make the same picture. All that lies over the scene, such as messages and the keys
//! card, has the colour roles of the theme. The last palette, Theme, takes every colour from the theme.

use qubix::{Color, Theme};

use crate::patterns::{BLUE, EMBER, GOLD, HOT_BLUE, HOT_ORANGE, LIGHT_BLUE, ORANGE, SHELL_TONES, TONES, WHITE};
use crate::show::Preferred;

/// Red, green and blue, from 0 to 255.
pub type Rgb = [f32; 3];

#[derive(Clone, Copy, PartialEq, Debug)]
pub struct Palette {
    pub name: &'static str,
    /// Six colours of shells, then gold, white, the ember of a rocket and the colours of Qubix.
    pub tones: [Rgb; TONES],
    /// The night, above and at the horizon.
    pub night: Rgb,
    pub horizon: Rgb,
    pub star: Rgb,
    /// The hills behind the city, and the houses in front of them.
    pub hills: Rgb,
    pub city: Rgb,
    pub window: Rgb,
    pub water: Rgb,
    /// The greeting, from its first letter to its last.
    pub greeting: (Rgb, Rgb),
}

/// A colour written as in a theme file: 0x56728B is #56728B.
const fn hex(value: u32) -> Rgb {
    [((value >> 16) & 0xFF) as f32, ((value >> 8) & 0xFF) as f32, (value & 0xFF) as f32]
}

pub fn mix(from: Rgb, to: Rgb, part: f32) -> Rgb {
    std::array::from_fn(|channel| from[channel] + (to[channel] - from[channel]) * part)
}

pub fn rgb(color: Color) -> Rgb {
    [color.r as f32, color.g as f32, color.b as f32]
}

pub fn color(rgb: Rgb) -> Color {
    let [r, g, b] = rgb.map(|value| value.round().clamp(0.0, 255.0) as u8);
    Color { r, g, b }
}

/// The colours that a night over the city has in every fixed palette, but for the tints.
const WARM_WHITE: u32 = 0xFFF2DC;
const WARM_GOLD: u32 = 0xFFB648;
const GLOWING: u32 = 0xFF9A50;
/// The two colours of Qubix OS. They are fixed here, as the default palette shows them in every theme, and the roles of
/// a theme may have others.
const SLATE_BLUE: u32 = 0x56728B;
const WARM_ORANGE: u32 = 0xFF7E30;
/// The same slate blue as bright as it gets, for the greeting. For a star it is too near to white.
const BRIGHT_BLUE: u32 = 0x9ED1FF;
/// The slate blue of a star. The blue itself is too dark for one, so this is a brighter and stronger one of its hue.
const GLOWING_BLUE: u32 = 0x6BA6DB;
/// The two colours in the heat of a burst.
const HEATED_BLUE: u32 = 0xA9D2F7;
const HEATED_ORANGE: u32 = 0xFFB27E;

/// The night, the horizon, the hills, the city and the water, from above to below.
const fn fixed(name: &'static str, shells: [u32; 6], greeting: (u32, u32), scene: [u32; 5]) -> Palette {
    let [a, b, c, d, e, f] = shells;
    let [night, horizon, hills, city, water] = scene;
    let mut tones = [hex(a); TONES];
    [tones[1], tones[2], tones[3], tones[4], tones[5]] = [hex(b), hex(c), hex(d), hex(e), hex(f)];
    (tones[GOLD as usize], tones[WHITE as usize], tones[EMBER as usize]) =
        (hex(WARM_GOLD), hex(WARM_WHITE), hex(GLOWING));
    (tones[BLUE as usize], tones[LIGHT_BLUE as usize]) = (hex(SLATE_BLUE), hex(GLOWING_BLUE));
    (tones[HOT_BLUE as usize], tones[HOT_ORANGE as usize]) = (hex(HEATED_BLUE), hex(HEATED_ORANGE));
    tones[ORANGE as usize] = hex(WARM_ORANGE);
    Palette {
        name,
        tones,
        night: hex(night),
        horizon: hex(horizon),
        star: hex(0xDDE6FF),
        hills: hex(hills),
        city: hex(city),
        window: hex(0xFFC878),
        water: hex(water),
        greeting: (hex(greeting.0), hex(greeting.1)),
    }
}

/// The name of the palette that the app starts with. It has the two colours of Qubix OS.
const QUBIX: &str = "Slate-Orange";
/// The one palette whose other four shells are far from the two colours of its name.
const RED_GOLD: &str = "Red-Gold";

/// The palettes with fixed colours, in the order in which P goes through them. Each has the names of
/// the two colours that you see most, the first one first. Christmas Tree names its palettes in the same way.
const FIXED: [Palette; 7] = [
    // Most of its shells have the two colours of Qubix (see show.rs), and these are for the others.
    fixed(
        QUBIX,
        [0xFF4848, 0xFFC040, 0x4CE874, 0x40D8E0, 0xC070FF, 0xFF74B8],
        (BRIGHT_BLUE, WARM_ORANGE),
        [0x000408, 0x101828, 0x081018, 0x000408, 0x000810],
    ),
    // Most of its shells are red, or red and gold, and the rest has all six colours.
    fixed(
        RED_GOLD,
        [0xFF4848, 0xFFC040, 0x4CE874, 0x4C9CFF, 0xC070FF, 0xFF74B8],
        (0xFFD070, 0xFF7EA8),
        [0x000008, 0x101430, 0x080C18, 0x000408, 0x000410],
    ),
    // The orange of the system first, and lighter steps of its blue.
    fixed(
        "Orange-Blue",
        [WARM_ORANGE, 0x7EA8CC, 0xFFB070, SLATE_BLUE, 0xFFD8B0, 0x9CC4E8],
        (0x9CC4E8, 0xFF9A58),
        [0x000408, 0x201820, 0x101418, 0x000408, 0x000810],
    ),
    fixed(
        "Gold-White",
        [0xFFC050, 0xFFE0A0, 0xFF9030, 0xFFF4D8, 0xFFB028, 0xFF7040],
        (0xFFE8B0, 0xFFA838),
        [0x000000, 0x181008, 0x100C08, 0x080400, 0x080400],
    ),
    fixed(
        "Blue-White",
        [0x60B0FF, 0xD0F0FF, 0x50E0F0, 0x8088FF, 0xFFFFFF, 0x40D0C0],
        (0xD8F4FF, 0x70B4FF),
        [0x000008, 0x001828, 0x000C18, 0x000408, 0x000810],
    ),
    fixed(
        "Pink-White",
        [0xFF5888, 0xFFB0D0, 0xE060E0, 0xFF8060, 0xFFD8E8, 0xB070FF],
        (0xFFD0E0, 0xFF6CA0),
        [0x080008, 0x200C20, 0x100818, 0x080008, 0x080410],
    ),
    fixed(
        "Mint-White",
        [0x50F0A0, 0xD8FFC0, 0x40D8E0, 0xA0F050, 0xF0FFE8, 0xFFE070],
        (0xD8FFE0, 0x58E0A0),
        [0x000408, 0x001C20, 0x000C10, 0x000408, 0x000808],
    ),
];

/// How many palettes there are: the fixed ones and Theme.
pub const COUNT: usize = FIXED.len() + 1;

/// What the fixed palettes were called up to 0.1.1, in the same order. A saved choice with such a name still counts.
const OLD_NAMES: [&str; FIXED.len()] = ["Qubix", "Festival", "Dusk", "Gold", "Ice", "Rose", "Mint"];

/// The palette made of the roles of the theme, on its background.
fn from_theme(theme: &Theme) -> Palette {
    let (main, highlight) = (rgb(theme.main), rgb(theme.highlight));
    let (icon, name, background) = (rgb(theme.icon), rgb(theme.name), rgb(theme.background));
    let mut tones = [name; TONES];
    tones[..SHELL_TONES as usize].copy_from_slice(&[
        highlight,
        mix(main, name, 0.25),
        name,
        icon,
        mix(highlight, name, 0.5),
        mix(icon, name, 0.5),
    ]);
    // The orange of one theme and the blue of the other stand in for gold.
    tones[GOLD as usize] = mix(highlight, name, 0.2);
    tones[WHITE as usize] = name;
    tones[EMBER as usize] = highlight;
    Palette {
        name: "Theme",
        tones,
        night: background,
        horizon: mix(background, rgb(theme.wallpaper), 0.35),
        star: name,
        hills: mix(background, rgb(theme.tile), 0.6),
        city: mix(background, hex(0), 0.5),
        window: highlight,
        water: background,
        greeting: (name, highlight),
    }
}

/// The colours that most shells of palette `index` have.
pub fn preferred(index: usize) -> Preferred {
    match name_of(index) {
        QUBIX => Preferred::Qubix,
        RED_GOLD => Preferred::FirstTwo,
        _ => Preferred::None,
    }
}

/// Palette number `index`: 0 is Slate-Orange, and the last one is Theme.
pub fn palette(index: usize, theme: &Theme) -> Palette {
    FIXED.get(index).copied().unwrap_or_else(|| from_theme(theme))
}

/// The name of palette `index`, without making it.
pub fn name_of(index: usize) -> &'static str {
    FIXED.get(index).map_or("Theme", |palette| palette.name)
}

/// The palette with a name, or with one from before 0.1.2, in any case.
pub fn find(name: &str) -> Option<usize> {
    (0..COUNT)
        .find(|index| name_of(*index).eq_ignore_ascii_case(name))
        .or_else(|| OLD_NAMES.iter().position(|old| old.eq_ignore_ascii_case(name)))
}

#[cfg(test)]
pub mod tests {
    use super::{color, find, hex, name_of, palette, preferred, rgb, Rgb, COUNT, FIXED, OLD_NAMES};
    use crate::patterns::{BLUE, ORANGE, SHELL_TONES};
    use crate::show::Preferred;
    use qubix::Theme;

    /// The two themes that come with the system, as kit/assets/themes has them.
    pub fn themes() -> [Theme; 2] {
        let theme = |roles: [u32; 11], selected_fill| {
            let [main, text_on_main, highlight, background, tile, selected_tile, icon, name, text, wallpaper, disabled] =
                roles.map(|value| color(hex(value)));
            Theme {
                main,
                text_on_main,
                highlight,
                background,
                tile,
                selected_tile,
                icon,
                name,
                text,
                wallpaper,
                disabled,
                selected_fill,
            }
        };
        [
            theme(
                [
                    0x56728B, 0xFFFFFF, 0xFF7E30, 0x081018, 0x182029, 0x56728B, 0x7490A9, 0xCFDAE2, 0x94A9BA, 0x2F4252,
                    0x647A8E,
                ],
                true,
            ),
            theme(
                [
                    0xFF7E30, 0x16181A, 0x8CB4D5, 0x101010, 0x181C21, 0x292C31, 0xFF7E30, 0xE6E8EA, 0xA6ABB0, 0x3A3F44,
                    0x70757A,
                ],
                false,
            ),
        ]
    }

    #[test]
    fn names_are_unique_and_found_in_any_case() {
        for index in 0..COUNT {
            assert_eq!(find(name_of(index)), Some(index));
            assert_eq!(find(&name_of(index).to_uppercase()), Some(index));
        }
        assert_eq!(find("Plaid"), None);
    }

    #[test]
    fn a_choice_saved_under_an_old_name_still_counts() {
        // Written out, so that two names that swap places show. Dusk is another palette in Christmas Tree.
        let renamed = [
            ("Qubix", "Slate-Orange"),
            ("Festival", "Red-Gold"),
            ("Dusk", "Orange-Blue"),
            ("Gold", "Gold-White"),
            ("Ice", "Blue-White"),
            ("Rose", "Pink-White"),
            ("Mint", "Mint-White"),
        ];
        assert_eq!(renamed.len(), OLD_NAMES.len());
        for (old, new) in renamed {
            for name in [old.to_string(), old.to_lowercase()] {
                assert_eq!(find(&name).map(name_of), Some(new), "{name}");
            }
        }
    }

    #[test]
    fn a_palette_is_named_after_its_two_colours() {
        let distance = |a: Rgb, b: Rgb| (0..3).map(|at| (a[at] - b[at]).powi(2)).sum::<f32>().sqrt();
        for (index, palette) in FIXED.iter().enumerate() {
            let shells = &palette.tones[..SHELL_TONES as usize];
            let (first, second) = palette.name.split_once('-').expect("two colours");
            for (word, is_first) in [(first, true), (second, false)] {
                let named = hex(match word {
                    "Slate" => 0x56728B,
                    "Orange" => 0xFF7E30,
                    "Red" => 0xFF4646,
                    "Gold" => 0xFFC464,
                    "Blue" => 0x82C4FF,
                    "Pink" => 0xFF82BE,
                    "Mint" => 0x78F0B4,
                    "White" => 0xFFFFFF,
                    _ => panic!("{word} is no colour"),
                });
                // Most shells of the first palette have the two colours of the system, whatever its own shells are.
                let is_there = match (preferred(index) == Preferred::Qubix, is_first) {
                    (true, true) => palette.tones[BLUE as usize] == named,
                    (true, false) => palette.tones[ORANGE as usize] == named,
                    (false, true) => distance(shells[0], named) < 75.0,
                    (false, false) => shells[1..].iter().any(|shell| distance(*shell, named) < 75.0),
                };
                assert!(is_there, "{}: {word}", palette.name);
            }
        }
    }

    #[test]
    fn only_the_last_palette_follows_the_theme() {
        let [blue, orange] = themes();
        for index in 0..FIXED.len() {
            assert_eq!(palette(index, &blue), palette(index, &orange));
        }
        let (first, second) = (palette(COUNT - 1, &blue), palette(COUNT - 1, &orange));
        assert_eq!((first.name, first.night), ("Theme", rgb(blue.background)));
        assert_ne!(first.tones, second.tones);
    }

    #[test]
    fn shells_differ_and_shine_against_the_night() {
        for theme in &themes() {
            for index in 0..COUNT {
                let palette = palette(index, theme);
                let shells = &palette.tones[..SHELL_TONES as usize];
                for (at, shell) in shells.iter().enumerate() {
                    let light = shell.iter().fold(0.0f32, |most, value| most.max(*value));
                    let night = palette.horizon.iter().fold(0.0f32, |most, value| most.max(*value));
                    assert!(light > 120.0 && light > 2.0 * night, "{} {at}", palette.name);
                    assert!(shells[..at].iter().all(|other| other != shell), "{} {at}", palette.name);
                }
            }
        }
    }
}
