//! The colours of the panel. They come from the theme files of the kit, so the panel always
//! matches the theme that is selected.

use gpui_kit::{Rgba, rgb};

/// The themes as the event protocol names them, and as the panel shows them.
pub const THEMES: [&str; 2] = ["default", "orange"];
pub const THEME_LABELS: [&str; 2] = ["Default", "Orange"];
const SOURCES: [&str; 2] =
    [include_str!("../../kit/assets/themes/default.theme"), include_str!("../../kit/assets/themes/orange.theme")];

/// The colour roles that the panel uses. docs/3-changing-qubix-os/2-design-principles.md describes them.
#[derive(Clone, Copy, Debug)]
pub struct Palette {
    pub main: Rgba,
    pub text_on_main: Rgba,
    pub highlight: Rgba,
    pub background: Rgba,
    pub tile: Rgba,
    pub selected_tile: Rgba,
    pub name: Rgba,
    pub text: Rgba,
    pub line: Rgba,
}

/// Reads one role from a theme file. The kit's tests make sure that every role is there.
fn role(source: &str, name: &str) -> Option<Rgba> {
    let value = source.lines().find_map(|line| {
        let (role, value) = line.split_once('=')?;
        (role.trim() == name).then(|| value.trim())
    })?;
    u32::from_str_radix(value.strip_prefix('#')?, 16).ok().map(rgb)
}

impl Palette {
    pub fn of_theme(index: usize) -> Self {
        let color = |name| role(SOURCES[index], name).unwrap_or(rgb(0xFF00FF));
        Self {
            main: color("main"),
            text_on_main: color("text-on-main"),
            highlight: color("highlight"),
            background: color("background"),
            tile: color("tile"),
            selected_tile: color("selected-tile"),
            name: color("name"),
            text: color("text"),
            line: color("wallpaper"),
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn every_role_is_in_both_theme_files() {
        let roles =
            ["main", "text-on-main", "highlight", "background", "tile", "selected-tile", "name", "text", "wallpaper"];
        for source in SOURCES {
            for name in roles {
                assert!(role(source, name).is_some(), "{name} is missing");
            }
        }
        assert_eq!(Palette::of_theme(1).main, rgb(0xFF7E30));
    }
}
