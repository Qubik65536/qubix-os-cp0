//! The small file in which a game keeps its choices and best scores, such as ~/.config/qubix/snake.conf. It has lines
//! with a key and a value. A line that nobody understands stays out, so a broken file never stops a game. A file that
//! can't be read stays as it is, as it may hold scores that nobody could bring back.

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
    /// There is a file, but it couldn't be read. Nothing may replace it.
    is_locked: bool,
}

/// Makes an empty file beside another one, under a name that nothing has yet.
fn create_beside(path: &Path) -> io::Result<(PathBuf, File)> {
    for number in 0..100 {
        let new = path.with_extension(format!("{}-{number}.tmp", std::process::id()));
        match File::create_new(&new) {
            Err(error) if error.kind() == io::ErrorKind::AlreadyExists => {}
            created => return created.map(|file| (new, file)),
        }
    }
    Err(io::ErrorKind::AlreadyExists.into())
}

/// Writes a file in one step, so that a failure leaves the one from before.
fn replace(path: &Path, text: &str) -> io::Result<()> {
    if let Some(folder) = path.parent() {
        fs::create_dir_all(folder)?;
    }
    let (temporary, mut file) = create_beside(path)?;
    let written =
        file.write_all(text.as_bytes()).and_then(|()| file.sync_all()).and_then(|()| fs::rename(&temporary, path));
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
        let read = match path.as_deref().map(fs::read) {
            None => Ok(Vec::new()),
            // The first start.
            Some(Err(error)) if error.kind() == io::ErrorKind::NotFound => Ok(Vec::new()),
            Some(read) => read,
        };
        let is_locked = !read.as_ref().is_ok_and(|bytes| std::str::from_utf8(bytes).is_ok());
        // What can still be read of a broken file is shown.
        let text = String::from_utf8_lossy(&read.unwrap_or_default()).into_owned();
        let lines = text.lines().map(str::trim).filter(|line| !line.starts_with('#'));
        let values = lines
            .filter_map(|line| line.split_once(|c: char| c.is_whitespace() || c == '='))
            .map(|(key, value)| {
                (key.to_string(), value.trim_matches(|c: char| c.is_whitespace() || c == '=').to_string())
            })
            .collect();
        Store { path, about, values, is_locked }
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

    /// Writes the file. False when that failed, so that the game can say `Not Saved` and try again later. A file that
    /// couldn't be read is never replaced.
    pub fn save(&self) -> bool {
        if self.is_locked {
            return false;
        }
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
    fn a_temporary_file_of_someone_else_stays() {
        let folder = std::env::temp_dir().join(format!("qubix-arcade-beside-{}", std::process::id()));
        fs::create_dir_all(&folder).unwrap();
        let other = folder.join(format!("game.{}-0.tmp", std::process::id()));
        fs::write(&other, "mine").unwrap();
        assert!(Store::at(Some(folder.join("game.conf")), "The game.").save());
        assert_eq!(fs::read_to_string(other).unwrap(), "mine");
        assert_eq!(fs::read_dir(&folder).unwrap().count(), 2);
        fs::remove_dir_all(folder).unwrap();
    }

    #[cfg(unix)]
    #[test]
    fn a_file_that_cannot_be_read_stays_as_it_is() {
        use std::os::unix::fs::PermissionsExt;
        let folder = std::env::temp_dir().join(format!("qubix-arcade-kept-{}", std::process::id()));
        fs::create_dir_all(&folder).unwrap();
        let path = folder.join("game.conf");
        // One byte of the comment is no UTF-8.
        for (bytes, mode) in [(&b"# Caf\xE9\nbest 12345\n"[..], 0o600), (b"best 12345\n", 0o200)] {
            fs::write(&path, bytes).unwrap();
            fs::set_permissions(&path, fs::Permissions::from_mode(mode)).unwrap();
            let mut store = Store::at(Some(path.clone()), "The game.");
            store.set_switch("sound", false);
            assert!(!store.save() && !store.save());
            fs::set_permissions(&path, fs::Permissions::from_mode(0o600)).unwrap();
            assert_eq!(fs::read(&path).unwrap(), bytes);
            fs::remove_file(&path).unwrap();
        }
        fs::remove_dir_all(folder).unwrap();
    }

    #[test]
    fn a_file_that_cannot_be_written_says_so() {
        let store = Store::at(Some("/dev/null/game.conf".into()), "The game.");
        assert!(!store.save());
        assert!(Store::at(None, "").save());
    }
}
