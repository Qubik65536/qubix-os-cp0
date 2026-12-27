//! What the show sounds like from the other side of the water: soft and low, and later than the light.

use arcade::{Note, Sound, Wave};

use crate::patterns::Effects;

/// A rocket leaves its tube.
const THUMP: [Note; 1] = [Note::new(Wave::Triangle, 105.0, 48.0, 110, 0.4)];
/// A shell bursts far away. Sound is slower than light, so it begins with a pause. The player adds about as much again
/// until it is heard.
const FAR: Note = Note::new(Wave::Noise, 0.0, 0.0, 70, 0.0);
const BOOM: [Note; 3] =
    [FAR, Note::new(Wave::Noise, 520.0, 160.0, 90, 0.5), Note::new(Wave::Noise, 260.0, 60.0, 420, 0.42)];
const CRACKLE: [Note; 5] = [
    FAR,
    Note::new(Wave::Noise, 6200.0, 4200.0, 12, 0.16),
    Note::new(Wave::Noise, 0.0, 0.0, 26, 0.0),
    Note::new(Wave::Noise, 7400.0, 5200.0, 9, 0.12),
    Note::new(Wave::Noise, 5400.0, 3800.0, 14, 0.1),
];
/// Seconds between two of a kind. Many at once are only noise.
const GAP: f32 = 0.09;

/// Plays what the show did since the last time.
#[derive(Default)]
pub struct Ear {
    heard: (u32, u32, u32),
    /// When the last of each kind began, in seconds of the show.
    last: [f32; 3],
}

impl Ear {
    pub fn listen(&mut self, effects: &Effects, sound: &Sound, time: f32) {
        let now = (effects.launches, effects.bursts, effects.crackles);
        let is_new = [now.0 != self.heard.0, now.1 != self.heard.1, now.2 != self.heard.2];
        self.heard = now;
        for ((is_new, last), notes) in is_new.into_iter().zip(&mut self.last).zip([&THUMP[..], &BOOM, &CRACKLE]) {
            if is_new && time - *last >= GAP {
                *last = time;
                sound.play(notes);
            }
        }
    }

    /// A short answer to turning the sound on.
    pub fn sample(sound: &Sound) {
        sound.play(&THUMP);
    }
}

#[cfg(test)]
mod tests {
    use super::{Ear, BOOM, CRACKLE, THUMP};
    use crate::patterns::Effects;
    use arcade::Sound;

    #[test]
    fn the_sounds_are_short_and_soft() {
        for notes in [&THUMP[..], &BOOM, &CRACKLE] {
            assert!(notes.iter().map(|note| note.ms).sum::<u32>() < 700);
            assert!(notes.iter().all(|note| note.level <= 0.5));
        }
    }

    #[test]
    fn many_at_once_are_one_sound() {
        let (mut ear, mut effects) = (Ear::default(), Effects::new());
        effects.crackles = 1;
        ear.listen(&effects, &Sound::silent(), 1.0);
        effects.crackles = 9;
        ear.listen(&effects, &Sound::silent(), 1.01);
        assert_eq!((ear.last, ear.heard), ([0.0, 0.0, 1.0], (0, 0, 9)));
    }
}
