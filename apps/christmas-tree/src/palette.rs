// SPDX-FileCopyrightText: 2026 Qian Qian "Qubik"
// SPDX-License-Identifier: MIT

//! The palettes of the scene: the colours of the tree, its fairy lights, the sky, the stars and
//! the snow, all in this one table.
//!
//! The scene is artwork, like the pixels of a photo, so a palette may have fixed colours: they
//! were chosen together for a dark night sky, and a theme's roles can't make the same picture.
//! The interface over the scene (messages, the keys card) uses the theme's colour roles only.
//! The last palette, Theme, takes every colour from the theme.

use std::borrow::Cow;

use crate::light::Rgb;
use qubix::{Color, Theme};

/// How a palette colours the tree's particles (they whiten where they overlap).
#[derive(Clone, Copy, PartialEq, Debug)]
pub enum Paint {
    Solid(Rgb),
    /// From the first colour at the ground to the second at the top.
    Gradient(Rgb, Rgb),
}

#[derive(Clone, PartialEq, Debug)]
pub struct Palette {
    pub name: &'static str,
    pub tree: Paint,
    /// The fairy lights take turns through these.
    pub lights: Cow<'static, [Rgb]>,
    pub sky: Rgb,
    /// Stars and shooting stars, before they take a little of the tree's colour.
    pub star: Rgb,
    /// Snowflakes, before they take a little of the tree's colour.
    pub snow: Rgb,
    /// How brightly the tree glows: dark colours need more light to read as well as bright ones.
    pub glow: f32,
}

/// A colour written as in a theme file: 0x56728B is #56728B.
const fn hex(value: u32) -> Rgb {
    (((value >> 16) & 0xFF) as f32, ((value >> 8) & 0xFF) as f32, (value & 0xFF) as f32)
}

const NIGHT: Rgb = hex(0x000000);
const STARLIGHT: Rgb = hex(0xFFFFFF);
const SNOW: Rgb = hex(0xE1EBFF);
const RED: Rgb = hex(0xFF4646);
const GOLD: Rgb = hex(0xFFC850);
const GREEN: Rgb = hex(0x5AE66E);
const BLUE: Rgb = hex(0x5A96FF);
const WARM_WHITE: Rgb = hex(0xFFEBC8);

/// Lights in Christmas colours. A tree of nearly the same colour as a light would hide it, so
/// such a tree leaves that light out (a test checks this).
const ALL_LIGHTS: &[Rgb] = &[RED, GOLD, GREEN, BLUE, WARM_WHITE];

const fn fixed(name: &'static str, tree: Paint, lights: &'static [Rgb], glow: f32) -> Palette {
    Palette { name, tree, lights: Cow::Borrowed(lights), sky: NIGHT, star: STARLIGHT, snow: SNOW, glow }
}

const FIXED_COUNT: usize = 6;

/// The palettes with fixed colours, in the order Enter goes through them. Each has the names of the two colours that you see
/// most: first that of the tree, then its other end or the white of the snow. Firework names its palettes in the same way.
pub static FIXED: [Palette; FIXED_COUNT] = [
    // The slate blue of the ground fading into the orange of the evening sky.
    fixed("Slate-Orange", Paint::Gradient(hex(0x56728B), hex(0xFF7E30)), ALL_LIGHTS, 1.15),
    fixed("Lavender-White", Paint::Solid(hex(0xC496FF)), ALL_LIGHTS, 1.0),
    fixed("Gold-White", Paint::Solid(hex(0xFFC464)), &[RED, GREEN, BLUE, WARM_WHITE], 0.95),
    fixed("Blue-White", Paint::Solid(hex(0x82C4FF)), &[RED, GOLD, GREEN, WARM_WHITE], 1.0),
    fixed("Pink-White", Paint::Solid(hex(0xFF82BE)), ALL_LIGHTS, 1.0),
    fixed("Mint-White", Paint::Solid(hex(0x78F0B4)), &[RED, GOLD, BLUE, WARM_WHITE], 0.9),
];

/// How many palettes there are: the fixed ones and Theme.
pub const COUNT: usize = FIXED_COUNT + 1;

/// What the fixed palettes were called up to 0.1.1, in the same order. A saved choice with such a name still counts.
const OLD_NAMES: [&str; FIXED_COUNT] = ["Dusk", "Lavender", "Gold", "Ice", "Rose", "Mint"];

fn rgb(color: Color) -> Rgb {
    (color.r as f32, color.g as f32, color.b as f32)
}

/// The palette made of the theme's roles: main at the ground to highlight at the top, on the
/// theme's background.
fn from_theme(theme: &Theme) -> Palette {
    let lights = vec![rgb(theme.highlight), rgb(theme.icon), rgb(theme.name), rgb(theme.main)];
    Palette {
        name: "Theme",
        tree: Paint::Gradient(rgb(theme.main), rgb(theme.highlight)),
        lights: Cow::Owned(lights),
        sky: rgb(theme.background),
        star: rgb(theme.name),
        snow: rgb(theme.name),
        glow: 1.0,
    }
}

/// Palette number `index` (0 is Slate-Orange, the last is Theme).
pub fn palette(index: usize, theme: &Theme) -> Palette {
    FIXED.get(index).cloned().unwrap_or_else(|| from_theme(theme))
}

/// The name of palette `index`, without making it.
pub fn name_of(index: usize) -> &'static str {
    FIXED.get(index).map_or("Theme", |palette| palette.name)
}

/// The palette whose name is `name`, or was up to 0.1.1, in any case.
pub fn find(name: &str) -> Option<usize> {
    (0..COUNT)
        .find(|&index| name_of(index).eq_ignore_ascii_case(name))
        .or_else(|| OLD_NAMES.iter().position(|old| old.eq_ignore_ascii_case(name)))
}

pub fn mix(from: Rgb, to: Rgb, amount: f32) -> Rgb {
    (from.0 + (to.0 - from.0) * amount, from.1 + (to.1 - from.1) * amount, from.2 + (to.2 - from.2) * amount)
}

/// A paint's colour at height `t` (0 ground .. 1 top; a gradient changes along it).
pub fn color_at(paint: Paint, t: f32) -> Rgb {
    match paint {
        Paint::Solid(color) => color,
        Paint::Gradient(bottom, top) => mix(bottom, top, t.clamp(0.0, 1.0)),
    }
}

#[cfg(test)]
pub mod tests {
    use super::{color_at, find, hex, name_of, palette, Paint, Rgb, COUNT, FIXED, OLD_NAMES};
    use qubix::{Color, Theme};

    /// The two built-in themes, as kit/assets/themes has them.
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
    fn slate_orange_runs_from_56728b_at_the_ground_to_ff7e30_at_the_top_in_every_theme() {
        for theme in &themes() {
            let first = palette(0, theme);
            assert_eq!(first.name, "Slate-Orange");
            assert_eq!(color_at(first.tree, 0.0), (86.0, 114.0, 139.0)); // #56728B
            assert_eq!(color_at(first.tree, 1.0), (255.0, 126.0, 48.0)); // #FF7E30
            assert_eq!(color_at(first.tree, 2.0), color_at(first.tree, 1.0)); // above the top: still the top colour
        }
    }

    #[test]
    fn fixed_palettes_ignore_the_theme_and_theme_follows_it() {
        let [blue, orange] = themes();
        for index in 0..FIXED.len() {
            assert_eq!(palette(index, &blue), palette(index, &orange));
        }
        let theme = palette(COUNT - 1, &orange);
        assert_eq!(theme.name, "Theme");
        assert_eq!(color_at(theme.tree, 0.0), (255.0, 126.0, 48.0)); // the orange theme's main
        assert_eq!(theme.sky, (16.0, 16.0, 16.0)); // its background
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
        // Written out, so that two names that swap places show. Dusk is another palette in Firework.
        let renamed = [
            ("Dusk", "Slate-Orange"),
            ("Lavender", "Lavender-White"),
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
        let distance = |a: Rgb, b: Rgb| ((a.0 - b.0).powi(2) + (a.1 - b.1).powi(2) + (a.2 - b.2).powi(2)).sqrt();
        for palette in &FIXED {
            let (first, second) = palette.name.split_once('-').expect("two colours");
            // A tree of one colour has the snow and the stars for its second one.
            let seen = match palette.tree {
                Paint::Solid(tree) => [tree, palette.snow],
                Paint::Gradient(bottom, top) => [bottom, top],
            };
            for (word, seen) in [first, second].into_iter().zip(seen) {
                let named = match word {
                    "Slate" => 0x56728B,
                    "Orange" => 0xFF7E30,
                    "Lavender" => 0xC496FF,
                    "Gold" => 0xFFC464,
                    "Blue" => 0x82C4FF,
                    "Pink" => 0xFF82BE,
                    "Mint" => 0x78F0B4,
                    "White" => 0xFFFFFF,
                    _ => panic!("{word} is no colour"),
                };
                assert!(distance(hex(named), seen) < 40.0, "{}: {word}", palette.name);
            }
        }
    }

    #[test]
    fn fairy_lights_stand_out_from_one_colour_trees() {
        for palette in &FIXED {
            let Paint::Solid(tree) = palette.tree else { continue };
            for light in palette.lights.iter() {
                let distance =
                    ((tree.0 - light.0).powi(2) + (tree.1 - light.1).powi(2) + (tree.2 - light.2).powi(2)).sqrt();
                assert!(distance >= 100.0, "{}: a light {light:?} is too close to the tree", palette.name);
            }
        }
    }
}
