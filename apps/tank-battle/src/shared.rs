//! What all screens share: the kept choices and best scores, and the sound.

use arcade::{Guide, Note, Sound, Store};

use crate::battle::maps::MAPS;

pub struct Shared {
    store: Store,
    pub sound: Sound,
    /// The last change couldn't be written.
    pub is_unsaved: bool,
    pub map: u8,
}

/// The name of a map as a word in the file, such as frozen-lake.
fn word(map: u8) -> String {
    MAPS[map as usize % MAPS.len()].name.to_lowercase().replace(' ', "-")
}

fn best_key(map: u8) -> String {
    format!("best-{}", word(map))
}

impl Shared {
    pub fn new(store: Store, mut sound: Sound) -> Shared {
        sound.is_on = store.switch("sound", true);
        let map = store.text("map").and_then(|text| (0..MAPS.len() as u8).find(|map| word(*map) == text));
        Shared { store, sound, is_unsaved: false, map: map.unwrap_or(0) }
    }

    fn save(&mut self) {
        self.is_unsaved = !self.store.save();
    }

    pub fn play(&self, notes: &[Note]) {
        self.sound.play(notes);
    }

    pub fn toggle_sound(&mut self) {
        self.sound.is_on = !self.sound.is_on;
        self.store.set_switch("sound", self.sound.is_on);
        self.save();
    }

    /// Whether the guide has to open by itself.
    pub fn is_guide_new(&self) -> bool {
        Guide::is_new(&self.store)
    }

    pub fn keep_guide(&mut self) {
        if self.is_guide_new() {
            Guide::keep(&mut self.store);
            self.save();
        }
    }

    pub fn sound_label(&self) -> &'static str {
        if self.sound.is_on {
            "Sound On"
        } else {
            "Sound Off"
        }
    }

    pub fn choose_map(&mut self, map: u8) {
        self.map = map % MAPS.len() as u8;
        self.store.set("map", word(self.map));
        self.save();
    }

    /// The host whose address was typed last.
    pub fn address(&self) -> String {
        self.store.text("host").unwrap_or("").to_string()
    }

    pub fn keep_address(&mut self, address: &str) {
        self.store.set("host", address.to_string());
        self.save();
    }

    /// The best score of one player on a map.
    pub fn best(&self, map: u8) -> u32 {
        self.store.number(&best_key(map))
    }

    /// Keeps a score if it is the best on its map. True when it is.
    pub fn keep_score(&mut self, map: u8, score: u32) -> bool {
        let is_best = self.store.set_best(&best_key(map), score);
        // What couldn't be saved before is tried again too.
        if is_best || self.is_unsaved {
            self.save();
        }
        is_best
    }

    /// Before the game ends.
    pub fn finish(&mut self) {
        if self.is_unsaved {
            self.save();
        }
        self.sound.stop();
    }
}

#[cfg(test)]
pub mod tests {
    use super::{best_key, Shared};
    use arcade::{Sound, Store};
    use std::fs;

    /// One that keeps nothing and plays nothing.
    pub fn quiet() -> Shared {
        let mut shared = Shared::new(Store::at(None, ""), Sound::silent());
        // Its guide was there already, as on every day but the first one.
        shared.keep_guide();
        shared
    }

    #[test]
    fn choices_and_best_scores_come_back() {
        let folder = std::env::temp_dir().join(format!("qubix-tank-battle-{}", std::process::id()));
        let path = folder.join("tank-battle.conf");
        let load = || Shared::new(Store::at(Some(path.clone()), "The choices."), Sound::silent());
        let mut shared = load();
        assert_eq!((shared.map, shared.best(4), shared.sound_label()), (0, 0, "Sound On"));
        shared.choose_map(4);
        shared.toggle_sound();
        assert!(shared.keep_score(4, 700) && !shared.keep_score(4, 600) && shared.keep_score(1, 50));
        assert!(!shared.is_unsaved);
        let again = load();
        assert_eq!((again.map, again.best(4), again.best(1), again.best(0)), (4, 700, 50, 0));
        assert_eq!(again.sound_label(), "Sound Off");
        // The largest score is kept as well, and a file of the first version of the game has the same lines.
        fs::write(&path, "# The choices.\nbest-river 4294967290\nmap river\nsound off\n").unwrap();
        let mut old = load();
        let river = old.map;
        assert_eq!((old.best(river), old.sound_label()), (4_294_967_290, "Sound Off"));
        assert!(old.keep_score(river, u32::MAX) && !old.keep_score(river, u32::MAX));
        assert_eq!(load().best(river), u32::MAX);
        fs::write(&path, "map nowhere\nbest-river many\nsound\n").unwrap();
        let broken = load();
        assert_eq!((broken.map, broken.best(1), broken.sound_label()), (0, 0, "Sound On"));
        fs::remove_dir_all(folder).unwrap();
    }

    #[test]
    fn a_failed_save_is_tried_again() {
        let folder = std::env::temp_dir().join(format!("qubix-tank-battle-later-{}", std::process::id()));
        let path = folder.join("tank-battle.conf");
        let mut shared = Shared::new(Store::at(Some(path.clone()), ""), Sound::silent());
        // A file stands where the folder has to be.
        fs::write(&folder, "").unwrap();
        assert!(shared.keep_score(4, 700) && shared.is_unsaved);
        fs::remove_file(&folder).unwrap();
        // The same score is no new best one.
        assert!(!shared.keep_score(4, 700) && !shared.is_unsaved);
        assert_eq!(Store::at(Some(path), "").number(&best_key(4)), 700);
        fs::remove_dir_all(folder).unwrap();
    }

    #[test]
    fn a_failed_save_is_known() {
        let mut shared = Shared::new(Store::at(Some("/dev/null/x.conf".into()), ""), Sound::silent());
        shared.choose_map(2);
        assert!(shared.is_unsaved && shared.map == 2);
    }
}
