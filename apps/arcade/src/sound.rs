//! Short sounds, made as they play. A program of the system plays them, as in kit/audio.zig: pacat or else aplay on
//! Linux, and play of SoX on macOS. QUBIX_AUDIO_OUT chooses one of them, and none or off is silence.
//!
//! The player starts with the first sound and ends after a short silence, so a quiet game costs nothing. A game never
//! waits for it.

use std::io::{self, Write};
use std::process::{Child, Command, Stdio};
use std::sync::mpsc::{channel, Receiver, RecvTimeoutError, Sender, TryRecvError};
use std::thread;
use std::time::Duration;

use crate::place;

/// Samples a second.
const RATE: u32 = 22_050;
/// What goes to the player at once: 20 ms.
const CHUNK: usize = (RATE / 50) as usize;
/// The player ends after so many chunks of silence, a second and a half.
const QUIET_CHUNKS: u32 = 75;
/// How loud all sounds are at most, of 1. They go along with a game and don't startle.
const LOUDEST: f32 = 0.22;
/// More sounds at once than these are left out.
const MAX_VOICES: usize = 6;

#[derive(Clone, Copy, Debug, PartialEq)]
pub enum Wave {
    Square,
    Triangle,
    Noise,
}

/// A tone that slides from one frequency to another while it fades.
#[derive(Clone, Copy, Debug, PartialEq)]
pub struct Note {
    pub wave: Wave,
    /// In hertz. The same twice is a steady tone.
    pub from: f32,
    pub to: f32,
    pub ms: u32,
    /// From 0 to 1. 0 is a pause.
    pub level: f32,
}

impl Note {
    pub const fn new(wave: Wave, from: f32, to: f32, ms: u32, level: f32) -> Note {
        Note { wave, from, to, ms, level }
    }
}

/// A sound that plays: notes one after the other.
struct Voice {
    notes: Vec<Note>,
    at: usize,
    /// Samples made of this note.
    made: u32,
    phase: f32,
    noise: u32,
    held: f32,
}

impl Voice {
    fn new(notes: Vec<Note>) -> Voice {
        Voice { notes, at: 0, made: 0, phase: 0.0, noise: 0x1234_5678, held: 0.0 }
    }

    /// The next sample, or None at the end.
    fn sample(&mut self) -> Option<f32> {
        loop {
            let note = *self.notes.get(self.at)?;
            let length = note.ms * RATE / 1000;
            if self.made >= length {
                self.at += 1;
                self.made = 0;
                continue;
            }
            let part = self.made as f32 / length as f32;
            self.made += 1;
            self.phase += (note.from + (note.to - note.from) * part) / RATE as f32;
            if self.phase >= 1.0 {
                self.phase -= self.phase.floor();
                // Noise takes a new value each period, so that its frequency makes it dull or bright.
                self.noise ^= self.noise << 13;
                self.noise ^= self.noise >> 17;
                self.noise ^= self.noise << 5;
                self.held = (self.noise >> 16) as f32 / 32768.0 - 1.0;
            }
            let value = match note.wave {
                Wave::Square => [1.0, -1.0][(self.phase >= 0.5) as usize],
                Wave::Triangle => 4.0 * (self.phase - 0.5).abs() - 1.0,
                Wave::Noise => self.held,
            };
            // A short rise and a long fall, so that nothing clicks.
            return Some(value * note.level * (part * 20.0).min(1.0) * (1.0 - part));
        }
    }
}

/// Mixes the next chunk of all voices, and drops those that have ended.
fn mix(voices: &mut Vec<Voice>, chunk: &mut [i16]) {
    let mut sums = vec![0.0f32; chunk.len()];
    voices.retain_mut(|voice| {
        for sum in &mut sums {
            match voice.sample() {
                Some(value) => *sum += value,
                None => return false,
            }
        }
        true
    });
    for (sample, sum) in chunk.iter_mut().zip(sums) {
        *sample = (sum.clamp(-1.0, 1.0) * LOUDEST * 32767.0) as i16;
    }
}

/// The programs to try, each with what it needs to play samples from its standard input.
fn players(wanted: Option<&str>, system: &str) -> Vec<Vec<String>> {
    let command = |name: &str| -> Vec<String> {
        let rate = RATE.to_string();
        let words: Vec<&str> = match name {
            "pacat" => vec![
                "pacat",
                "--playback",
                "--raw",
                "--format=s16le",
                "--channels=1",
                "--rate=22050",
                "--latency-msec=50",
            ],
            "aplay" => {
                vec!["aplay", "-q", "-t", "raw", "-f", "S16_LE", "-r", &rate, "-c", "1", "--buffer-time=50000", "-"]
            }
            _ => vec![
                "play",
                "-q",
                "--buffer",
                "2048",
                "-t",
                "raw",
                "-r",
                &rate,
                "-e",
                "signed-integer",
                "-b",
                "16",
                "-c",
                "1",
                "-L",
                "-",
            ],
        };
        words.into_iter().map(String::from).collect()
    };
    match wanted {
        Some("none" | "off") => vec![],
        Some(name @ ("pacat" | "aplay" | "play")) => vec![command(name)],
        // These two play only files, or start too late for a game.
        Some("afplay" | "ffmpeg") => vec![],
        _ if system == "linux" => vec![command("pacat"), command("aplay")],
        _ if system == "macos" => vec![command("play")],
        _ => vec![],
    }
}

/// Starts the first player that is there.
fn start(players: &[Vec<String>]) -> Option<Child> {
    players.iter().find_map(|words| {
        Command::new(&words[0])
            .args(&words[1..])
            .stdin(Stdio::piped())
            .stdout(Stdio::null())
            .stderr(Stdio::null())
            .spawn()
            .ok()
    })
}

fn hand_over(child: &mut Child, chunk: &[i16]) -> io::Result<()> {
    let bytes: Vec<u8> = chunk.iter().flat_map(|sample| sample.to_le_bytes()).collect();
    child.stdin.as_mut().ok_or(io::ErrorKind::BrokenPipe)?.write_all(&bytes)
}

/// Lets the player finish what it has, or ends it when it doesn't.
fn finish(child: Option<Child>) {
    let Some(mut child) = child else { return };
    drop(child.stdin.take());
    for _ in 0..20 {
        if !matches!(child.try_wait(), Ok(None)) {
            return;
        }
        thread::sleep(Duration::from_millis(25));
    }
    let _ = child.kill();
    let _ = child.wait();
}

/// Plays what the game sends, until the game ends.
fn play_all(sounds: Receiver<Vec<Note>>, players: Vec<Vec<String>>) {
    let mut voices: Vec<Voice> = Vec::new();
    let mut chunk = [0i16; CHUNK];
    let mut child: Option<Child> = None;
    let mut quiet = 0;
    loop {
        if child.is_none() && voices.is_empty() {
            match sounds.recv() {
                Ok(notes) => voices.push(Voice::new(notes)),
                Err(_) => return,
            }
        }
        loop {
            match sounds.try_recv() {
                Ok(notes) if voices.len() < MAX_VOICES => voices.push(Voice::new(notes)),
                Ok(_) => {}
                Err(TryRecvError::Empty) => break,
                Err(TryRecvError::Disconnected) => return finish(child),
            }
        }
        if child.is_none() {
            child = start(&players);
            quiet = 0;
            if child.is_none() {
                // There is no player, and there won't be one: swallow what comes.
                while sounds.recv().is_ok() {}
                return;
            }
        }
        quiet = if voices.is_empty() { quiet + 1 } else { 0 };
        mix(&mut voices, &mut chunk);
        // The player takes samples as fast as it plays them, once its buffer is full. That paces this loop.
        let is_lost = child.as_mut().is_some_and(|child| hand_over(child, &chunk).is_err());
        if is_lost || quiet >= QUIET_CHUNKS {
            finish(child.take());
            voices.clear();
        }
        // A player that ends at once must not be started again without a pause.
        if is_lost {
            match sounds.recv_timeout(Duration::from_secs(5)) {
                Err(RecvTimeoutError::Disconnected) => return,
                Ok(_) | Err(RecvTimeoutError::Timeout) => {}
            }
        }
    }
}

/// The sounds of a game. Turned off, it plays nothing.
pub struct Sound {
    pub is_on: bool,
    sender: Option<Sender<Vec<Note>>>,
}

impl Sound {
    /// Sounds through the player of this system.
    pub fn open(is_on: bool) -> Sound {
        let players = players(place::environment("QUBIX_AUDIO_OUT").as_deref(), std::env::consts::OS);
        if players.is_empty() {
            return Sound { is_on, sender: None };
        }
        let (sender, receiver) = channel();
        let thread = thread::Builder::new().name("sound".into()).spawn(move || play_all(receiver, players));
        Sound { is_on, sender: thread.is_ok().then_some(sender) }
    }

    /// No sound at all, for a test.
    pub fn silent() -> Sound {
        Sound { is_on: true, sender: None }
    }

    /// Starts a sound beside those that play already.
    pub fn play(&self, notes: &[Note]) {
        if let (true, Some(sender)) = (self.is_on, &self.sender) {
            let _ = sender.send(notes.to_vec());
        }
    }
}

#[cfg(test)]
mod tests {
    use super::{mix, play_all, players, Note, Sound, Voice, Wave, CHUNK, LOUDEST};
    use std::sync::mpsc::channel;
    use std::time::{Duration, Instant};

    const BEEP: Note = Note::new(Wave::Square, 440.0, 880.0, 40, 1.0);

    #[test]
    fn a_sound_ends_and_never_gets_too_loud() {
        let mut voices: Vec<Voice> =
            [Wave::Square, Wave::Triangle, Wave::Noise].map(|wave| Voice::new(vec![Note { wave, ..BEEP }; 2])).into();
        let mut chunk = [0i16; CHUNK];
        let mut loudest = 0;
        let mut chunks = 0;
        while !voices.is_empty() {
            mix(&mut voices, &mut chunk);
            loudest = chunk.iter().map(|sample| sample.unsigned_abs()).max().unwrap().max(loudest);
            chunks += 1;
            assert!(chunks < 10);
        }
        assert!(loudest > 1000 && loudest as f32 <= LOUDEST * 32767.0, "{loudest}");
    }

    #[test]
    fn the_environment_chooses_the_player() {
        let names = |wanted, system| -> Vec<String> {
            players(wanted, system).into_iter().map(|words| words[0].clone()).collect()
        };
        assert_eq!(names(None, "linux"), ["pacat", "aplay"]);
        assert_eq!(names(None, "macos"), ["play"]);
        assert_eq!(names(Some("aplay"), "linux"), ["aplay"]);
        assert!(names(Some("none"), "linux").is_empty() && names(Some("off"), "macos").is_empty());
        assert!(names(None, "windows").is_empty());
    }

    #[test]
    fn a_player_that_ends_or_is_missing_stops_nothing() {
        for words in [vec!["true".to_string()], vec!["/no/such/player".to_string()]] {
            let (sender, receiver) = channel();
            let thread = std::thread::spawn(move || play_all(receiver, vec![words]));
            for _ in 0..3 {
                sender.send(vec![BEEP]).unwrap();
                std::thread::sleep(Duration::from_millis(30));
            }
            let start = Instant::now();
            drop(sender);
            thread.join().unwrap();
            assert!(start.elapsed() < Duration::from_secs(3));
        }
        Sound::silent().play(&[BEEP]);
    }
}
