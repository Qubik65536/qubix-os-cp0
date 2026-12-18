//! Runs an app and talks to it.
//!
//! The app writes its picture into a file and reads messages from its standard input, one
//! per line. Both work the same on macOS, Linux and Windows. What it writes to its error
//! output becomes the log.

use std::fs::{self, File};
use std::io::{BufRead, BufReader, Read, Write};
use std::path::{Path, PathBuf};
use std::process::{Child, ChildStdin, Command, Stdio};
use std::sync::atomic::{AtomicUsize, Ordering};
use std::sync::mpsc::{Receiver, channel};
use std::thread;

use anyhow::{Context as _, Result};

pub const WIDTH: usize = 320;
pub const HEIGHT: usize = 170;
/// Two bytes for each pixel: 5 bits red, 6 green, 5 blue.
pub const PICTURE_SIZE: usize = WIDTH * HEIGHT * 2;

pub struct Program {
    child: Child,
    input: Option<ChildStdin>,
    picture_file: PathBuf,
    log: Receiver<String>,
    ended: bool,
}

impl Program {
    pub fn start(path: &Path) -> Result<Self> {
        // Several emulators may run at once, and one may restart its app.
        static COUNT: AtomicUsize = AtomicUsize::new(0);
        let number = COUNT.fetch_add(1, Ordering::Relaxed);
        let picture_file = std::env::temp_dir().join(format!("qubix-{}-{number}.screen", std::process::id()));
        File::create(&picture_file)
            .and_then(|file| file.set_len(PICTURE_SIZE as u64))
            .context("can't make the file for the picture")?;

        let mut child = Command::new(path)
            .env("QUBIX_SCREEN", &picture_file)
            .stdin(Stdio::piped())
            .stdout(Stdio::null())
            .stderr(Stdio::piped())
            .spawn()
            .with_context(|| format!("can't start {}", path.display()))?;

        let (sender, log) = channel();
        if let Some(errors) = child.stderr.take() {
            thread::spawn(move || {
                for line in BufReader::new(errors).lines().map_while(Result::ok) {
                    if sender.send(line).is_err() {
                        break;
                    }
                }
            });
        }
        let input = child.stdin.take();
        Ok(Self { child, input, picture_file, log, ended: false })
    }

    /// Sends one message. An app that has ended doesn't mind.
    pub fn send(&mut self, message: &str) {
        if let Some(input) = &mut self.input
            && writeln!(input, "{message}").is_err()
        {
            self.input = None;
        }
    }

    /// Reads the newest picture into `picture` and tells if it changed.
    pub fn read_picture(&self, picture: &mut Vec<u8>) -> bool {
        let mut fresh = Vec::with_capacity(PICTURE_SIZE);
        let read = File::open(&self.picture_file).and_then(|mut file| file.read_to_end(&mut fresh));
        if read.is_err() || fresh.len() != PICTURE_SIZE || fresh == *picture {
            return false;
        }
        *picture = fresh;
        true
    }

    /// New lines of the log, and one more when the app has ended.
    pub fn read_log(&mut self) -> Vec<String> {
        let mut lines: Vec<String> = self.log.try_iter().collect();
        if !self.ended
            && let Ok(Some(status)) = self.child.try_wait()
        {
            self.ended = true;
            lines.push(format!("the app has ended ({status})"));
        }
        lines
    }
}

impl Drop for Program {
    fn drop(&mut self) {
        self.input = None;
        let _ = self.child.kill();
        let _ = self.child.wait();
        let _ = fs::remove_file(&self.picture_file);
    }
}

/// The red, green and blue of one pixel, 0 to 255 each.
pub fn color(picture: &[u8], index: usize) -> [u8; 3] {
    let value = u16::from_le_bytes([picture[index * 2], picture[index * 2 + 1]]);
    let (red, green, blue) = ((value >> 11) as u8, ((value >> 5) & 0x3F) as u8, (value & 0x1F) as u8);
    [red << 3 | red >> 2, green << 2 | green >> 4, blue << 3 | blue >> 2]
}

/// Looks for the system in this folder and the ones above it.
pub fn find_system() -> Option<PathBuf> {
    let name = format!("zig-out/bin/qubix-system{}", std::env::consts::EXE_SUFFIX);
    let here = std::env::current_dir().ok()?;
    here.ancestors().map(|folder| folder.join(&name)).find(|path| path.is_file())
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::time::{Duration, Instant};

    /// Waits for the picture that is saved in system/pictures.
    fn shows(program: &Program, name: &str) -> bool {
        let path = format!("{}/../system/pictures/{name}.png", env!("CARGO_MANIFEST_DIR"));
        let wanted = image::open(&path).expect("the saved picture").to_rgb8();
        let mut picture = Vec::new();
        let start = Instant::now();
        while start.elapsed() < Duration::from_secs(5) {
            program.read_picture(&mut picture);
            if picture.len() == PICTURE_SIZE
                && wanted.pixels().enumerate().all(|(index, pixel)| pixel.0 == color(&picture, index))
            {
                return true;
            }
            thread::sleep(Duration::from_millis(10));
        }
        false
    }

    fn start() -> Program {
        let path = find_system().expect("build the system first: run `zig build` in the folder above");
        let mut program = Program::start(&path).expect("the system starts");
        for message in ["clock 14:07", "battery 82", "wifi 3"] {
            program.send(message);
        }
        program
    }

    #[test]
    fn the_system_draws_what_its_own_tests_expect() {
        let mut program = start();
        assert!(shows(&program, "home"));
        program.send("theme orange");
        assert!(shows(&program, "home-orange"));
        for _ in 0..3 {
            program.send("key down right");
            program.send("key up right");
        }
        assert!(shows(&program, "home-second-page-orange"));
    }

    #[test]
    fn a_wrong_message_lands_in_the_log() {
        let mut program = start();
        program.send("dance wildly");
        let begin = Instant::now();
        let mut lines = Vec::new();
        while lines.is_empty() && begin.elapsed() < Duration::from_secs(5) {
            lines = program.read_log();
            thread::sleep(Duration::from_millis(10));
        }
        assert!(lines.iter().any(|line| line.contains("dance wildly")), "{lines:?}");
    }

    #[test]
    fn the_app_ends_and_cleans_up_with_the_emulator() {
        let program = start();
        let file = program.picture_file.clone();
        assert!(file.exists());
        drop(program);
        assert!(!file.exists());
    }

    #[test]
    fn a_missing_app_is_a_clear_error() {
        let error = Program::start(Path::new("/no/such/app")).err().expect("it can't start");
        assert!(error.to_string().contains("/no/such/app"));
    }
}
