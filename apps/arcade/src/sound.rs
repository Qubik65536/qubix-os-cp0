//! Short sounds, made as they play. A program of the system plays them, as in kit/audio.zig: pacat or else aplay on
//! Linux, and play of SoX on macOS. QUBIX_AUDIO_OUT chooses one of them, and none or off is silence.
//!
//! What has been handed over can't be changed any more, so a new sound has to wait until it has played. That is why the
//! player never gets more than a moment ahead. It starts with the first key or sound, goes on through short pauses, and
//! ends after a longer one, so a game that nobody plays costs nothing. A game never waits for it. When the game ends, the
//! player ends too, also one that hangs.

use std::io::{self, PipeReader, PipeWriter, Write};
use std::process::{Child, Command, Stdio};
use std::sync::atomic::{AtomicBool, Ordering};
use std::sync::mpsc::{sync_channel, Receiver, RecvTimeoutError, SyncSender, TryRecvError};
use std::sync::{Arc, Mutex, MutexGuard, PoisonError};
use std::thread::{self, JoinHandle};
use std::time::{Duration, Instant};

use crate::place;

/// Samples a second.
const RATE: u32 = 22_050;
/// What goes to the player at once: 10 ms.
const CHUNK: usize = (RATE / 100) as usize;
/// The next chunk goes out when the player has left no more than this many bytes: one chunk.
const LEFT: usize = CHUNK * 2;
/// How often to look whether the player has read on.
const LOOK: Duration = Duration::from_millis(5);
/// The player ends after so many chunks of silence, 20 s. Starting it takes long enough to hear, so it stays while
/// somebody plays.
const QUIET_CHUNKS: u32 = 2000;
/// A player that reads nothing for so many looks, 2 s, is stuck. Looks and no clock, as the time that a game spends behind
/// another app doesn't count.
const STUCK_LOOKS: u32 = 400;
/// A player that ended sooner than this is not started again before it.
const RETRY: Duration = Duration::from_secs(5);
/// A player that was killed is gone after a moment, and so is the thread that wrote to it. Nobody waits longer for each.
const LONGEST_STOP: Duration = Duration::from_millis(200);
/// How loud all sounds are at most, of 1. They go along with a game and don't startle.
const LOUDEST: f32 = 0.22;
/// One more sound than these takes the place of the one that is nearest to its end.
const MAX_VOICES: usize = 6;
/// So many requests wait at most for the thread, which takes them every few milliseconds: all sounds that can play at once,
/// and one to wake the player. When it is stuck, more of them are left out, as they would come too late.
const MAX_REQUESTS: usize = MAX_VOICES + 1;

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

    /// How many samples are still to come.
    fn left(&self) -> u32 {
        let all: u32 = self.notes[self.at..].iter().map(|note| note.ms * RATE / 1000).sum();
        all.saturating_sub(self.made)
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

/// Adds a sound to those that play. A new one says what happens now, so it never waits and is never left out.
fn add(voices: &mut Vec<Voice>, notes: Vec<Note>) {
    if notes.is_empty() {
        return;
    }
    if voices.len() >= MAX_VOICES {
        if let Some((last, _)) = voices.iter().enumerate().min_by_key(|(_, voice)| voice.left()) {
            voices.remove(last);
        }
    }
    voices.push(Voice::new(notes));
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

#[cfg(unix)]
extern "C" {
    fn ioctl(file: std::ffi::c_int, request: std::ffi::c_ulong, ...) -> std::ffi::c_int;
}

/// The input of a player, and its other end too: only that one tells on every system how much is still unread. As this
/// program holds both, a write after the end of the player isn't an error, so `feed` asks whether it still runs.
struct Feed {
    input: PipeWriter,
    other_end: PipeReader,
}

impl Feed {
    /// How many bytes the player hasn't taken yet.
    #[cfg(unix)]
    fn unread(&self) -> usize {
        use std::os::fd::AsRawFd;
        const FIONREAD: std::ffi::c_ulong = if cfg!(target_os = "linux") { 0x541b } else { 0x4004_667f };
        let mut count: std::ffi::c_int = 0;
        // SAFETY: The file is open as long as self, and this request writes one int.
        let result = unsafe { ioctl(self.other_end.as_raw_fd(), FIONREAD, &mut count) };
        if result == 0 {
            count.max(0) as usize
        } else {
            0
        }
    }

    /// No program plays there.
    #[cfg(not(unix))]
    fn unread(&self) -> usize {
        let _ = &self.other_end;
        0
    }

    fn give(&mut self, chunk: &[i16]) -> io::Result<()> {
        let bytes: Vec<u8> = chunk.iter().flat_map(|sample| sample.to_le_bytes()).collect();
        self.input.write_all(&bytes)
    }
}

/// It exists while a request to wake the player waits, so that there is only one of them at a time.
struct Waking(Arc<AtomicBool>);

impl Waking {
    /// None if one waits already.
    fn begin(is_waking: &Arc<AtomicBool>) -> Option<Waking> {
        (!is_waking.swap(true, Ordering::Relaxed)).then(|| Waking(is_waking.clone()))
    }
}

impl Drop for Waking {
    fn drop(&mut self) {
        self.0.store(false, Ordering::Relaxed);
    }
}

/// What a game asks of the thread that makes the sounds.
enum Request {
    Play(Vec<Note>),
    /// Get the player ready.
    Wake(Waking),
}

impl Request {
    /// The notes to play. None of them only wakes the player.
    fn notes(self) -> Vec<Note> {
        match self {
            Request::Play(notes) => notes,
            Request::Wake(waking) => {
                drop(waking);
                Vec::new()
            }
        }
    }
}

#[derive(Default)]
struct Running {
    /// The game has ended, so no player starts any more.
    is_over: bool,
    child: Option<Child>,
}

/// The program that plays. The game can end it without the thread that makes the sounds.
#[derive(Clone, Default)]
struct Player(Arc<Mutex<Running>>);

impl Player {
    fn lock(&self) -> MutexGuard<'_, Running> {
        self.0.lock().unwrap_or_else(PoisonError::into_inner)
    }

    /// Starts the first program that is there, and returns its input.
    fn start(&self, players: &[Vec<String>]) -> Option<Feed> {
        let mut running = self.lock();
        if running.is_over {
            return None;
        }
        let (other_end, input) = io::pipe().ok()?;
        let child = players.iter().find_map(|words| {
            Command::new(&words[0])
                .args(&words[1..])
                .stdin(other_end.try_clone().ok()?)
                .stdout(Stdio::null())
                .stderr(Stdio::null())
                .spawn()
                .ok()
        })?;
        running.child = Some(child);
        Some(Feed { input, other_end })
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
    fn finish(&self, feed: Feed) {
        drop(feed);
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

/// Why the player gets nothing more.
#[derive(Debug, PartialEq, Eq)]
enum End {
    /// Nobody has heard anything for a while.
    Quiet,
    /// The player ended or is stuck.
    Lost,
    /// The game ended.
    Over,
}

/// Hands the sounds to a player as it plays them. A sound that comes meanwhile is in the next chunk.
fn give_all(
    requests: &Receiver<Request>,
    voices: &mut Vec<Voice>,
    feed: &mut Feed,
    has_ended: impl Fn() -> bool,
) -> End {
    let mut chunk = [0i16; CHUNK];
    let (mut quiet, mut looks) = (0, 0);
    loop {
        loop {
            match requests.try_recv() {
                Ok(request) => {
                    add(voices, request.notes());
                    quiet = 0;
                }
                Err(TryRecvError::Empty) => break,
                Err(TryRecvError::Disconnected) => return End::Over,
            }
        }
        if feed.unread() > LEFT {
            looks += 1;
            if looks > STUCK_LOOKS || has_ended() {
                return End::Lost;
            }
            thread::sleep(LOOK);
            continue;
        }
        looks = 0;
        quiet = if voices.is_empty() { quiet + 1 } else { 0 };
        if quiet > QUIET_CHUNKS {
            return End::Quiet;
        }
        mix(voices, &mut chunk);
        if feed.give(&chunk).is_err() {
            return End::Lost;
        }
    }
}

/// Plays what the game sends, until the game ends.
fn play_all(requests: Receiver<Request>, players: Vec<Vec<String>>, player: Player) {
    let mut voices: Vec<Voice> = Vec::new();
    loop {
        if voices.is_empty() {
            match requests.recv() {
                Ok(request) => add(&mut voices, request.notes()),
                Err(_) => return,
            }
        }
        let start = Instant::now();
        let Some(mut feed) = player.start(&players) else {
            // There is no player, and there won't be one: swallow what comes.
            while requests.recv().is_ok() {}
            return;
        };
        match give_all(&requests, &mut voices, &mut feed, || player.has_ended()) {
            End::Over => return player.finish(feed),
            // Only silence is left in it.
            End::Quiet => player.kill(),
            End::Lost => {
                player.kill();
                // One that ends at once must not be started again without a pause. What happens meanwhile stays silent, as
                // it would come too late.
                while let Some(rest) = RETRY.checked_sub(start.elapsed()) {
                    voices.clear();
                    if matches!(requests.recv_timeout(rest), Err(RecvTimeoutError::Disconnected)) {
                        return;
                    }
                }
            }
        }
    }
}

/// The sounds of a game. Turned off, it plays nothing.
pub struct Sound {
    pub is_on: bool,
    sender: Option<SyncSender<Request>>,
    is_waking: Arc<AtomicBool>,
    player: Player,
    thread: Option<JoinHandle<()>>,
}

impl Sound {
    /// Sounds through the player of this system.
    pub fn open(is_on: bool) -> Sound {
        Sound::through(players(place::environment("QUBIX_AUDIO_OUT").as_deref(), std::env::consts::OS), is_on)
    }

    fn through(players: Vec<Vec<String>>, is_on: bool) -> Sound {
        let mut sound = Sound::silent();
        sound.is_on = is_on;
        if players.is_empty() {
            return sound;
        }
        let (sender, receiver) = sync_channel(MAX_REQUESTS);
        let own = sound.player.clone();
        sound.thread = thread::Builder::new().name("sound".into()).spawn(move || play_all(receiver, players, own)).ok();
        sound.sender = sound.thread.is_some().then_some(sender);
        sound
    }

    /// No sound at all, for a test.
    pub fn silent() -> Sound {
        Sound { is_on: true, sender: None, is_waking: Arc::default(), player: Player::default(), thread: None }
    }

    /// Starts a sound beside those that play already.
    pub fn play(&self, notes: &[Note]) {
        if let (true, Some(sender)) = (self.is_on, &self.sender) {
            // It never waits, so a thread that is stuck holds no game up.
            let _ = sender.try_send(Request::Play(notes.to_vec()));
        }
    }

    /// Gets the player ready, or keeps it ready, for a sound that may come soon. A game calls this with each key.
    pub fn wake(&self) {
        if let (true, Some(sender)) = (self.is_on, &self.sender) {
            if let Some(waking) = Waking::begin(&self.is_waking) {
                let _ = sender.try_send(Request::Wake(waking));
            }
        }
    }

    /// Ends the player at once, and then the thread that writes to it. A game calls this before it quits. When something
    /// else ends the game, the kit drops the game, and this happens too.
    pub fn stop(&mut self) {
        self.sender = None;
        self.player.stop();
        let Some(thread) = self.thread.take() else { return };
        let start = Instant::now();
        while !thread.is_finished() && start.elapsed() < LONGEST_STOP {
            thread::sleep(Duration::from_millis(2));
        }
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
    use super::{add, give_all, mix, play_all, players, End, Feed, Note, Player, Request, Sound, Voice, Wave};
    use super::{CHUNK, LEFT, LOUDEST, MAX_REQUESTS, MAX_VOICES, RATE};
    use std::io::Read;
    use std::sync::mpsc::{channel, sync_channel};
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
    fn a_new_sound_plays_at_once_also_beside_as_many_as_there_can_be() {
        let mut voices = Vec::new();
        for number in 0..MAX_VOICES as u32 {
            add(&mut voices, vec![Note { ms: 500 - 50 * number, ..BEEP }; 2]);
        }
        // The first of the short ones has only a little left, so it goes.
        let mut chunk = [0i16; CHUNK];
        mix(&mut voices, &mut chunk);
        add(&mut voices, vec![Note { ms: 77, ..BEEP }]);
        assert_eq!(voices.len(), MAX_VOICES);
        assert_eq!(voices.last().unwrap().left(), 77 * RATE / 1000);
        assert!(voices.iter().all(|voice| voice.left() != 2 * 250 * RATE / 1000 - CHUNK as u32));
        // To wake the player is no sound, and takes no place.
        add(&mut voices, vec![]);
        assert_eq!((voices.len(), voices.last().unwrap().left()), (MAX_VOICES, 77 * RATE / 1000));
    }

    /// Reads as many samples as the player would play in this time.
    #[cfg(unix)]
    fn hear(player: &mut std::io::PipeReader, samples: usize) -> Vec<i16> {
        let mut bytes = vec![0; samples * 2];
        player.read_exact(&mut bytes).unwrap();
        bytes.chunks(2).map(|pair| i16::from_le_bytes([pair[0], pair[1]])).collect()
    }

    #[cfg(unix)]
    #[test]
    fn a_sound_waits_for_no_silence_and_for_no_other_sound() {
        // How much there may be before a new sound: what the player hasn't taken yet, and the chunk that is being made.
        let most = LEFT / 2 + 2 * CHUNK;
        let (sender, receiver) = channel();
        let (other_end, input) = std::io::pipe().unwrap();
        let mut player = other_end.try_clone().unwrap();
        let mut feed = Feed { input, other_end };
        let thread = std::thread::spawn(move || give_all(&receiver, &mut Vec::new(), &mut feed, || false));
        // Silence goes on for as long as the player takes it, and there is never much of it.
        for _ in 0..3 {
            assert!(hear(&mut player, RATE as usize / 2).iter().all(|sample| *sample == 0));
            sender.send(Request::Play(vec![Note { ms: 1000, ..BEEP }])).unwrap();
            let heard = hear(&mut player, RATE as usize);
            let onset = heard.iter().position(|sample| *sample != 0).unwrap();
            assert!(onset <= most, "{onset} samples of silence");
            hear(&mut player, 2 * most);
        }
        // The same beside a sound that plays: a much louder one is heard at once.
        sender.send(Request::Play(vec![Note { ms: 4000, level: 0.05, ..BEEP }])).unwrap();
        hear(&mut player, RATE as usize / 2);
        sender.send(Request::Play(vec![Note { ms: 1000, ..BEEP }])).unwrap();
        let heard = hear(&mut player, RATE as usize / 2);
        let limit = (LOUDEST * 32767.0 * 0.06) as u16;
        let onset = heard.iter().position(|sample| sample.unsigned_abs() > limit).unwrap();
        assert!(onset <= most + CHUNK, "{onset} samples until the second sound");
        drop(sender);
        assert_eq!(thread.join().unwrap(), End::Over);
    }

    #[cfg(unix)]
    #[test]
    fn a_player_that_is_stuck_or_gone_is_noticed() {
        for is_gone in [true, false] {
            let (_sender, receiver) = channel();
            let (other_end, input) = std::io::pipe().unwrap();
            let start = Instant::now();
            let end = give_all(&receiver, &mut Vec::new(), &mut Feed { input, other_end }, || is_gone);
            assert_eq!(end, End::Lost);
            assert_eq!(start.elapsed() < Duration::from_secs(1), is_gone);
        }
    }

    #[test]
    fn a_thread_that_is_stuck_gets_only_a_few_requests_and_holds_nothing_up() {
        // Nobody takes the requests out of it.
        let (sender, receiver) = sync_channel(MAX_REQUESTS);
        let mut sound = Sound::silent();
        sound.sender = Some(sender);
        let start = Instant::now();
        (0..1000).for_each(|_| sound.wake());
        assert_eq!(receiver.try_iter().count(), 1);
        for round in 0..2 {
            for _ in 0..1000 {
                sound.wake();
                sound.play(&[BEEP]);
            }
            let requests: Vec<Request> = receiver.try_iter().collect();
            let wakes = requests.iter().filter(|request| matches!(request, Request::Wake(_))).count();
            assert_eq!((wakes, requests.len()), (1, MAX_REQUESTS), "{round}");
        }
        // One that found no room is forgotten, and doesn't stand in the way of the next one.
        (0..1000).for_each(|_| sound.play(&[BEEP]));
        sound.wake();
        assert_eq!(receiver.try_iter().count(), MAX_REQUESTS);
        sound.wake();
        assert_eq!(receiver.try_iter().count(), 1);
        assert!(start.elapsed() < Duration::from_secs(1));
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
                sender.send(Request::Play(vec![BEEP])).unwrap();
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
            // The thread had the other one, and is gone too.
            assert_eq!(std::sync::Arc::strong_count(&sound.player.0), 1, "{name}");
            let is_there = std::process::Command::new("/bin/kill").args(["-0", process.trim()]).output().unwrap();
            assert!(!is_there.status.success(), "{name} is still there");
            sound.play(&[BEEP]);
        }
        std::fs::remove_dir_all(folder).unwrap();
    }
}
