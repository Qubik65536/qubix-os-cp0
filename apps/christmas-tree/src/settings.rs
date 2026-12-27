// SPDX-FileCopyrightText: 2026 Qian Qian "Qubik"
// SPDX-License-Identifier: MIT

//! What the user chose (palette, spin, cloud, snow and lights), and the small file that keeps
//! it between runs: .config/qubix/christmas-tree.conf in QUBIX_HOME, or else in HOME.
//!
//! The file has "key value" lines, as the system's settings.conf has:
//!
//! ```text
//! palette dusk
//! spin 0.5
//! cloud 1
//! snow light
//! lights on
//! ```
//!
//! Reading is tolerant: a line it doesn't understand, or a value out of range, leaves that
//! setting as it was, so an old or hand-edited file never stops the tree.

use std::fs::{self, File};
use std::io::{self, Write};
use std::path::{Path, PathBuf};

use crate::palette;

pub const DEFAULT_SPIN: f32 = 0.5; // radians per second
pub const MAX_SPIN: f32 = 3.0;
pub const MIN_CLOUD: f32 = 0.25;
pub const MAX_CLOUD: f32 = 2.5;
/// How much snow falls: a name and how many flakes are in the air at most.
pub const SNOW_LEVELS: [&str; 3] = ["Off", "Light", "Heavy"];
const DEFAULT_SNOW: usize = 1;

#[derive(Clone, Copy, PartialEq, Debug)]
pub struct Settings {
    /// An index of palette::palette.
    pub palette: usize,
    /// Radians per second; negative turns the other way.
    pub spin: f32,
    /// How far the cloud spreads around the ribbon: 1 as designed.
    pub cloud: f32,
    /// An index of SNOW_LEVELS.
    pub snow: usize,
    pub lights: bool,
}

impl Default for Settings {
    fn default() -> Settings {
        Settings { palette: 0, spin: DEFAULT_SPIN, cloud: 1.0, snow: DEFAULT_SNOW, lights: true }
    }
}

impl Settings {
    pub fn next_palette(&mut self) {
        self.palette = (self.palette + 1) % palette::COUNT;
    }

    pub fn change_spin(&mut self, step: f32) {
        self.spin = round(self.spin + step).clamp(-MAX_SPIN, MAX_SPIN);
    }

    pub fn change_cloud(&mut self, step: f32) {
        self.cloud = round(self.cloud + step).clamp(MIN_CLOUD, MAX_CLOUD);
    }

    pub fn next_snow(&mut self) {
        self.snow = (self.snow + 1) % SNOW_LEVELS.len();
    }

    /// The file's text.
    pub fn format(&self) -> String {
        format!(
            "# The Christmas tree's last choices. Lines it doesn't know are skipped.\npalette {}\nspin {}\ncloud {}\nsnow {}\nlights {}\n",
            palette::name_of(self.palette).to_lowercase(),
            self.spin,
            self.cloud,
            SNOW_LEVELS[self.snow].to_lowercase(),
            if self.lights { "on" } else { "off" },
        )
    }

    /// Reads the file's text over the defaults.
    pub fn parse(text: &str) -> Settings {
        let mut settings = Settings::default();
        for line in text.lines() {
            let line = line.trim();
            if line.is_empty() || line.starts_with('#') {
                continue;
            }
            // "key value", and "key = value" as people often write it.
            let (key, value) = line.split_once(|c: char| c.is_whitespace() || c == '=').unwrap_or((line, ""));
            settings.read(&key.to_ascii_lowercase(), value.trim_start_matches(|c: char| c.is_whitespace() || c == '='));
        }
        settings
    }

    fn read(&mut self, key: &str, value: &str) {
        let number = || value.parse::<f32>().ok().filter(|number| number.is_finite());
        let switch = || match value.to_ascii_lowercase().as_str() {
            "on" | "yes" | "true" => Some(true),
            "off" | "no" | "false" => Some(false),
            _ => None,
        };
        match key {
            "palette" => self.palette = palette::find(value).unwrap_or(self.palette),
            "spin" => self.spin = number().map_or(self.spin, |spin| spin.clamp(-MAX_SPIN, MAX_SPIN)),
            "cloud" => self.cloud = number().map_or(self.cloud, |cloud| cloud.clamp(MIN_CLOUD, MAX_CLOUD)),
            "snow" => {
                self.snow = SNOW_LEVELS.iter().position(|level| level.eq_ignore_ascii_case(value)).unwrap_or(self.snow)
            }
            "lights" => self.lights = switch().unwrap_or(self.lights),
            _ => {}
        }
    }
}

/// Steps of 0.1 or 0.25 add up to 0.30000001 in floating point; keep two decimals.
fn round(value: f32) -> f32 {
    (value * 100.0).round() / 100.0
}

/// Where the file is, given a way to read environment variables. None without a home folder.
pub fn path(variable: impl Fn(&str) -> Option<String>) -> Option<PathBuf> {
    let home = ["QUBIX_HOME", "HOME"].into_iter().filter_map(&variable).find(|home| !home.is_empty())?;
    Some(Path::new(&home).join(".config/qubix/christmas-tree.conf"))
}

/// The settings in the file, or the defaults when there is none. An error says that there is one that can't be read, and
/// then nothing may replace it.
pub fn load(path: &Path) -> io::Result<Settings> {
    match fs::read_to_string(path) {
        Err(error) if error.kind() == io::ErrorKind::NotFound => Ok(Settings::default()),
        read => read.map(|text| Settings::parse(&text)),
    }
}

/// Makes an empty file beside another one, under a name that nothing has yet.
fn create_beside(path: &Path) -> io::Result<(PathBuf, File)> {
    for number in 0..100 {
        let new = path.with_extension(format!("{}-{number}.new", std::process::id()));
        match File::create_new(&new) {
            Err(error) if error.kind() == io::ErrorKind::AlreadyExists => {}
            created => return created.map(|file| (new, file)),
        }
    }
    Err(io::ErrorKind::AlreadyExists.into())
}

/// Writes a new file and gives it the real name, so that a crash never leaves half a file, and no
/// other file is touched.
pub fn save(path: &Path, settings: &Settings) -> io::Result<()> {
    if let Some(folder) = path.parent() {
        fs::create_dir_all(folder)?;
    }
    let (new, mut file) = create_beside(path)?;
    let saved = file.write_all(settings.format().as_bytes()).and_then(|()| fs::rename(&new, path));
    if saved.is_err() {
        let _ = fs::remove_file(&new);
    }
    saved
}

#[cfg(test)]
mod tests {
    use super::{load, path, save, Settings, MAX_CLOUD, MAX_SPIN, MIN_CLOUD};
    use std::path::Path;

    #[test]
    fn a_saved_file_reads_back_the_same() {
        let folder = std::env::temp_dir().join(format!("christmas-tree-test-{}", std::process::id()));
        let file = folder.join(".config/qubix/christmas-tree.conf");
        let chosen = Settings { palette: 6, spin: -1.3, cloud: 1.75, snow: 2, lights: false };
        save(&file, &chosen).unwrap();
        assert_eq!(load(&file).unwrap(), chosen);
        let _ = std::fs::remove_dir_all(&folder);
        assert_eq!(load(&file).unwrap(), Settings::default()); // no file: the defaults
    }

    #[test]
    fn a_save_leaves_other_files_alone() {
        let folder = std::env::temp_dir().join(format!("christmas-tree-beside-{}", std::process::id()));
        std::fs::create_dir_all(&folder).unwrap();
        let file = folder.join("tree.conf");
        // A draft of the user's, and what a crash of another program with this number left.
        let others = [folder.join("tree.conf.new"), folder.join(format!("tree.{}-0.new", std::process::id()))];
        for other in &others {
            std::fs::write(other, "mine").unwrap();
        }
        let chosen = Settings { palette: 6, ..Settings::default() };
        save(&file, &chosen).unwrap();
        let kept = others.iter().all(|other| std::fs::read_to_string(other).is_ok_and(|text| text == "mine"));
        let saved = load(&file).unwrap();
        let count = std::fs::read_dir(&folder).unwrap().count();
        let _ = std::fs::remove_dir_all(&folder);
        assert!(kept);
        assert_eq!((saved, count), (chosen, 3));
    }

    #[test]
    fn reading_skips_what_it_does_not_understand() {
        let text =
            "# a comment\r\n\nPALETTE = Gold\r\nspin fast\ncloud 9\nsnow Blizzard\nlights off\nsparkles 3\nnonsense\n";
        let settings = Settings::parse(text);
        assert_eq!(settings.palette, 2); // Gold, in any case and with "="
        assert_eq!(settings.spin, Settings::default().spin); // not a number
        assert_eq!(settings.cloud, MAX_CLOUD); // out of range: the nearest allowed
        assert_eq!(settings.snow, Settings::default().snow); // no such level
        assert!(!settings.lights);
        assert_eq!(Settings::parse("spin -99\ncloud 0\nspin nan").spin, -MAX_SPIN);
        assert_eq!(Settings::parse("cloud 0").cloud, MIN_CLOUD);
        assert_eq!(Settings::parse(""), Settings::default());
    }

    #[test]
    fn the_file_is_in_qubix_home_or_else_home() {
        let both = |name: &str| match name {
            "QUBIX_HOME" => Some("/sample".to_string()),
            "HOME" => Some("/home/pi".to_string()),
            _ => None,
        };
        assert_eq!(path(both).unwrap(), Path::new("/sample/.config/qubix/christmas-tree.conf"));
        let empty_qubix_home = |name: &str| Some(if name == "HOME" { "/home/pi" } else { "" }.to_string());
        assert_eq!(path(empty_qubix_home).unwrap(), Path::new("/home/pi/.config/qubix/christmas-tree.conf"));
        assert_eq!(path(|_| None), None);
    }

    #[test]
    fn steps_stay_round_and_in_range() {
        let mut settings = Settings::default();
        for _ in 0..3 {
            settings.change_spin(0.1);
        }
        assert_eq!(settings.spin, 0.8);
        settings.change_cloud(100.0);
        assert_eq!(settings.cloud, MAX_CLOUD);
        settings.change_spin(-100.0);
        assert_eq!(settings.spin, -MAX_SPIN);
    }
}
