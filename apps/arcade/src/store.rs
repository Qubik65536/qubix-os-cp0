//! The small file in which a game keeps its choices and best scores, such as ~/.config/qubix/snake.conf. It has lines
//! with a key and a value. A line that nobody understands stays out, so a broken file never stops a game.

use std::collections::BTreeMap;
use std::fs::{self, File};
use std::io::{self, Write};
use std::path::{Path, PathBuf};

use crate::place;

#[derive(Clone, Debug, Default)]
pub struct Store {
    /// None in a test and without a home folder: then nothing is kept.
    path: Option<PathBuf>,
    /// The first line, which says what the file is.
    about: &'static str,
    values: BTreeMap<String, String>,
}

/// Writes a file in one step, so that a failure leaves the one from before.
fn replace(path: &Path, text: &str) -> io::Result<()> {
    if let Some(folder) = path.parent() {
        fs::create_dir_all(folder)?;
    }
    // Two copies of the game must not write into one temporary file.
    let temporary = path.with_extension(format!("{}.tmp", std::process::id()));
    let written = File::create(&temporary)
        .and_then(|mut file| file.write_all(text.as_bytes()).and_then(|()| file.sync_all()))
        .and_then(|()| fs::rename(&temporary, path));
    if written.is_err() {
        let _ = fs::remove_file(&temporary);
    }
    written
}

impl Store {
    /// Reads the file of a game, such as "snake.conf".
    pub fn load(name: &str, about: &'static str) -> Store {
        Store::at(place::config(place::environment, name), about)
    }

    /// As `load`, from any path. Without one it keeps nothing, for a test.
    pub fn at(path: Option<PathBuf>, about: &'static str) -> Store {
        let text = path.as_deref().and_then(|path| fs::read_to_string(path).ok()).unwrap_or_default();
        let lines = text.lines().map(str::trim).filter(|line| !line.starts_with('#'));
        let values = lines
            .filter_map(|line| line.split_once(|c: char| c.is_whitespace() || c == '='))
            .map(|(key, value)| {
                (key.to_string(), value.trim_matches(|c: char| c.is_whitespace() || c == '=').to_string())
            })
            .collect();
        Store { path, about, values }
    }

    pub fn text(&self, key: &str) -> Option<&str> {
        self.values.get(key).map(String::as_str)
    }

    /// A whole number, or 0 when there is none, as for a best score.
    pub fn number(&self, key: &str) -> u32 {
        self.text(key).and_then(|value| value.parse().ok()).unwrap_or(0)
    }

    /// "on" or "off", or else `usual`.
    pub fn switch(&self, key: &str, usual: bool) -> bool {
        match self.text(key) {
            Some("on") => true,
            Some("off") => false,
            _ => usual,
        }
    }

    /// Changes a value. It is on the disk after `save`. A key has no spaces, and a value no line breaks.
    pub fn set(&mut self, key: &str, value: impl ToString) {
        self.values.insert(key.to_string(), value.to_string().replace(['\n', '\r'], " "));
    }

    pub fn set_switch(&mut self, key: &str, on: bool) {
        self.set(key, if on { "on" } else { "off" });
    }

    /// Keeps a score when it is better than the one before. True when it is.
    pub fn set_best(&mut self, key: &str, score: u32) -> bool {
        let is_best = score > self.number(key);
        if is_best {
            self.set(key, score);
        }
        is_best
    }

    /// Writes the file. False when that failed, so that the game can say `Not Saved`.
    pub fn save(&self) -> bool {
        let Some(path) = &self.path else { return true };
        let lines: String = self.values.iter().map(|(key, value)| format!("{key} {value}\n")).collect();
        replace(path, &format!("# {}\n{lines}", self.about)).is_ok()
    }
}

#[cfg(test)]
mod tests {
    use super::Store;
    use std::fs;

    #[test]
    fn values_come_back_and_broken_lines_stay_out() {
        let folder = std::env::temp_dir().join(format!("qubix-arcade-{}", std::process::id()));
        let path = folder.join("deep/game.conf");
        let mut store = Store::at(Some(path.clone()), "The game.");
        assert_eq!((store.number("best"), store.switch("sound", true)), (0, true));
        assert!(store.set_best("best", 40) && !store.set_best("best", 30));
        store.set_switch("sound", false);
        store.set("name", "Ada\nbest 99");
        assert!(store.save());
        let again = Store::at(Some(path.clone()), "The game.");
        assert_eq!((again.number("best"), again.switch("sound", true)), (40, false));
        assert_eq!(again.text("name"), Some("Ada best 99"));
        fs::write(&path, "best = 12\nword\n\nsound maybe\n# best 7\n").unwrap();
        let broken = Store::at(Some(path), "The game.");
        assert_eq!((broken.number("best"), broken.switch("sound", true)), (12, true));
        assert_eq!(fs::read_dir(folder.join("deep")).unwrap().count(), 1, "a temporary file is left");
        fs::remove_dir_all(folder).unwrap();
    }

    #[test]
    fn a_file_that_cannot_be_written_says_so() {
        let store = Store::at(Some("/dev/null/game.conf".into()), "The game.");
        assert!(!store.save());
        assert!(Store::at(None, "").save());
    }
}
