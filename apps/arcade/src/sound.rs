//! Short sounds, made as they play. A program of the system plays them, as in kit/audio.zig: pacat or else aplay on
//! Linux, and play of SoX on macOS. QUBIX_AUDIO_OUT chooses one of them, and none or off is silence.
//!
//! The player starts with the first sound and ends after a short silence, so a quiet game costs nothing. A game never
//! waits for it. When the game ends, the player ends too, also one that hangs.

use std::io::{self, Write};
use std::process::{Child, ChildStdin, Command, Stdio};
use std::sync::mpsc::{channel, Receiver, RecvTimeoutError, Sender, TryRecvError};
use std::sync::{Arc, Mutex, MutexGuard, PoisonError};
use std::thread::{self, JoinHandle};
use std::time::{Duration, Instant};

use crate::place;

/// Samples a second.
const RATE: u32 = 22_050;
/// What goes to the player at once: 20 ms.
const CHUNK: usize = (RATE / 50) as usize;
/// The player ends after so many chunks of silence, a second and a half.
const QUIET_CHUNKS: u32 = 75;
/// A player that was killed is gone after a moment, and so is the thread that wrote to it. Nobody waits longer for each.
const LONGEST_STOP: Duration = Duration::from_millis(200);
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

#[derive(Default)]
struct Running {
    /// The game has ended, so no player starts any more.
    is_over: bool,
    child: Option<Child>,
}

/// The program that plays. The thread that makes the sounds may hang while it writes to it, so the game can end the
/// program without that thread.
#[derive(Clone, Default)]
struct Player(Arc<Mutex<Running>>);

impl Player {
    fn lock(&self) -> MutexGuard<'_, Running> {
        self.0.lock().unwrap_or_else(PoisonError::into_inner)
    }

    /// Starts the first program that is there, and returns its input.
    fn start(&self, players: &[Vec<String>]) -> Option<ChildStdin> {
        let mut running = self.lock();
        if running.is_over {
            return None;
        }
        let mut child = players.iter().find_map(|words| {
            Command::new(&words[0])
                .args(&words[1..])
                .stdin(Stdio::piped())
                .stdout(Stdio::null())
                .stderr(Stdio::null())
                .spawn()
                .ok()
        })?;
        let input = child.stdin.take();
        running.child = Some(child);
        input
    }

    /// Whether the program has ended. Then nothing is left of it.
    fn has_ended(&self) -> bool {
        let mut running = self.lock();
        let has_ended = running.child.as_mut().is_none_or(|child| !matches!(child.try_wait(), Ok(None)));
        if has_ended {
            running.child = None;
        }
        has_ended
    }

    fn kill(&self) {
        if let Some(child) = &mut self.lock().child {
            let _ = child.kill();
        }
        let start = Instant::now();
        while !self.has_ended() && start.elapsed() < LONGEST_STOP {
            thread::sleep(Duration::from_millis(2));
        }
    }

    /// Lets the program finish what it has, or ends it when it doesn't.
    fn finish(&self, input: Option<ChildStdin>) {
        drop(input);
        for _ in 0..20 {
            if self.has_ended() {
                return;
            }
            thread::sleep(Duration::from_millis(25));
        }
        self.kill();
    }

    /// Ends the program at once, for good.
    fn stop(&self) {
        self.lock().is_over = true;
        self.kill();
    }
}

fn hand_over(input: &mut ChildStdin, chunk: &[i16]) -> io::Result<()> {
    let bytes: Vec<u8> = chunk.iter().flat_map(|sample| sample.to_le_bytes()).collect();
    input.write_all(&bytes)
}

/// Plays what the game sends, until the game ends.
fn play_all(sounds: Receiver<Vec<Note>>, players: Vec<Vec<String>>, player: Player) {
    let mut voices: Vec<Voice> = Vec::new();
    let mut chunk = [0i16; CHUNK];
    let mut input: Option<ChildStdin> = None;
    let mut quiet = 0;
    loop {
        if input.is_none() && voices.is_empty() {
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
                Err(TryRecvError::Disconnected) => return player.finish(input),
            }
        }
        if input.is_none() {
            input = player.start(&players);
            quiet = 0;
            if input.is_none() {
                // There is no player, and there won't be one: swallow what comes.
                while sounds.recv().is_ok() {}
                return;
            }
        }
        quiet = if voices.is_empty() { quiet + 1 } else { 0 };
        mix(&mut voices, &mut chunk);
        // The player takes samples as fast as it plays them, once its buffer is full. That paces this loop.
        let is_lost = input.as_mut().is_some_and(|input| hand_over(input, &chunk).is_err());
        if is_lost || quiet >= QUIET_CHUNKS {
            player.finish(input.take());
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
    player: Player,
    thread: Option<JoinHandle<()>>,
}

impl Sound {
    /// Sounds through the player of this system.
    pub fn open(is_on: bool) -> Sound {
        Sound::through(players(place::environment("QUBIX_AUDIO_OUT").as_deref(), std::env::consts::OS), is_on)
    }

    fn through(players: Vec<Vec<String>>, is_on: bool) -> Sound {
        let player = Player::default();
        if players.is_empty() {
            return Sound { is_on, sender: None, player, thread: None };
        }
        let (sender, receiver) = channel();
        let own = player.clone();
        let thread = thread::Builder::new().name("sound".into()).spawn(move || play_all(receiver, players, own)).ok();
        Sound { is_on, sender: thread.is_some().then_some(sender), player, thread }
    }

    /// No sound at all, for a test.
    pub fn silent() -> Sound {
        Sound { is_on: true, sender: None, player: Player::default(), thread: None }
    }

    /// Starts a sound beside those that play already.
    pub fn play(&self, notes: &[Note]) {
        if let (true, Some(sender)) = (self.is_on, &self.sender) {
            let _ = sender.send(notes.to_vec());
        }
    }

    /// Ends the player at once, and then the thread that writes to it. A game calls this before it quits. When something
    /// else ends the game, the kit drops the game, and this happens too. A thread that still wrote after that would end
    /// the game with SIGPIPE.
    pub fn stop(&mut self) {
        self.sender = None;
        self.player.stop();
        let Some(thread) = self.thread.take() else { return };
        let start = Instant::now();
        while !thread.is_finished() && start.elapsed() < LONGEST_STOP {
            thread::sleep(Duration::from_millis(2));
        }
        // It can hang only when the player has left its input to another program. That one reads it, so there is no signal.
        if thread.is_finished() {
            let _ = thread.join();
        }
    }
}

impl Drop for Sound {
    fn drop(&mut self) {
        self.stop();
    }
}

#[cfg(test)]
mod tests {
    use super::{mix, play_all, players, Note, Player, Sound, Voice, Wave, CHUNK, LOUDEST};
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
            let thread = std::thread::spawn(move || play_all(receiver, vec![words], Player::default()));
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

    #[cfg(unix)]
    #[test]
    fn the_end_of_the_game_ends_the_player_at_once_also_one_that_hangs() {
        let folder = std::env::temp_dir().join(format!("qubix-arcade-sound-{}", std::process::id()));
        std::fs::create_dir_all(&folder).unwrap();
        // One takes the sound and then doesn't end, one never reads, one has ended already, and one leaves its input to
        // a program that never reads.
        let players = [
            ("takes", "exec cat"),
            ("hangs", "exec sleep 60"),
            ("ended", "exit 0"),
            // Some shells give a program behind them an empty input, so this one has it under another number.
            ("leaves", "exec 3<&0; sleep 3 >/dev/null 2>&1 & exec sleep 60"),
        ];
        for (name, last) in players {
            let file = folder.join(name);
            let script = format!("echo $$ > {0}.new; mv {0}.new {0}; {last}", file.display());
            let mut sound = Sound::through(vec![vec!["/bin/sh".into(), "-c".into(), script]], true);
            // Long enough to fill the pipe, so that the thread hangs in its write.
            sound.play(&[Note { ms: 20_000, ..BEEP }]);
            let start = Instant::now();
            while !file.exists() || start.elapsed() < Duration::from_millis(400) {
                assert!(start.elapsed() < Duration::from_secs(10), "{name} didn't start");
                std::thread::sleep(Duration::from_millis(5));
            }
            let process = std::fs::read_to_string(&file).unwrap();
            let stopping = Instant::now();
            sound.stop();
            assert!(stopping.elapsed() < Duration::from_millis(500), "{name}: {:?}", stopping.elapsed());
            // The thread had the other one.
            let is_alone = std::sync::Arc::strong_count(&sound.player.0) == 1;
            assert_eq!(is_alone, name != "leaves", "{name}");
            let is_there = std::process::Command::new("/bin/kill").args(["-0", process.trim()]).output().unwrap();
            assert!(!is_there.status.success(), "{name} is still there");
            sound.play(&[BEEP]);
        }
        std::fs::remove_dir_all(folder).unwrap();
    }
}
