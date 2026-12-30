//! What the user chose, and how it is kept in ~/.config/qubix/firework.conf:
//!
//! ```text
//! automatic on
//! palette slate-orange
//! show lively
//! sound off
//! ```
//!
//! A line that makes no sense leaves that choice as it usually is, so a broken file never stops the show.

use arcade::Store;

use crate::palette;
use crate::show::PACES;

#[derive(Clone, Copy, PartialEq, Debug)]
pub struct Settings {
    pub palette: usize,
    /// How lively the show is, as a number of PACES.
    pub pace: usize,
    /// The show goes on by itself.
    pub automatic: bool,
    pub sound: bool,
}

impl Default for Settings {
    /// The show starts by itself, so it starts without a sound: nobody has asked for one yet.
    fn default() -> Settings {
        Settings { palette: 0, pace: 1, automatic: true, sound: false }
    }
}

impl Settings {
    pub fn read(store: &Store) -> Settings {
        let usual = Settings::default();
        let pace = store.text("show").and_then(|name| PACES.iter().position(|pace| pace.eq_ignore_ascii_case(name)));
        Settings {
            palette: store.text("palette").and_then(palette::find).unwrap_or(usual.palette),
            pace: pace.unwrap_or(usual.pace),
            automatic: store.switch("automatic", usual.automatic),
            sound: store.switch("sound", usual.sound),
        }
    }

    /// Writes the choices. False when that failed.
    pub fn save(&self, store: &mut Store) -> bool {
        store.set("palette", palette::name_of(self.palette).to_lowercase());
        store.set("show", PACES[self.pace].to_lowercase());
        store.set_switch("automatic", self.automatic);
        store.set_switch("sound", self.sound);
        store.save()
    }
}

#[cfg(test)]
mod tests {
    use super::Settings;
    use crate::{palette, show::PACES};
    use arcade::Store;

    fn read(name: &str, bytes: &[u8]) -> Settings {
        let path = std::env::temp_dir().join(format!("qubix-firework-{name}-{}.conf", std::process::id()));
        std::fs::write(&path, bytes).unwrap();
        let settings = Settings::read(&Store::at(Some(path.clone()), ""));
        std::fs::remove_file(path).unwrap();
        settings
    }

    #[test]
    fn every_choice_comes_back() {
        let path = std::env::temp_dir().join(format!("qubix-firework-choices-{}.conf", std::process::id()));
        let mut store = Store::at(Some(path.clone()), "What Firework keeps.");
        for palette in 0..palette::COUNT {
            for pace in 0..PACES.len() {
                let settings = Settings { palette, pace, automatic: pace % 2 == 0, sound: palette % 2 == 0 };
                assert!(settings.save(&mut store));
                assert_eq!(Settings::read(&Store::at(Some(path.clone()), "")), settings);
            }
        }
        std::fs::remove_file(path).unwrap();
    }

    #[test]
    fn a_broken_file_leaves_the_usual_choices() {
        let usual = Settings::default();
        assert_eq!(read("empty", b""), usual);
        assert_eq!(read("words", b"palette plaid\nshow 99\nautomatic perhaps\nsound\n\n= = =\n"), usual);
        assert_eq!(read("bytes", &[0xFF, 0xFE, 0, b'\n', 0x80]), usual);
        let half = read("half", b"# mine\r\npalette = ICE\r\nshow WILD\nsound on\nsound\nautomatic off");
        assert_eq!(half, Settings { palette: 4, pace: 4, automatic: false, sound: true });
    }

    #[test]
    fn the_first_start_has_the_colours_of_qubix_and_a_saved_choice_stays() {
        assert_eq!(palette::name_of(Settings::default().palette), "Slate-Orange");
        for name in ["Red-Gold", "Orange-Blue", "Gold-White", "Blue-White", "Pink-White", "Mint-White", "Theme"] {
            let saved = read(name, format!("palette {}\n", name.to_lowercase()).as_bytes());
            assert_eq!(palette::name_of(saved.palette), name);
        }
    }
}
