//! Runs an app as a child process.
//!
//! Output is a framebuffer file that the app overwrites with each frame. Input is a line-based
//! text protocol on its standard input, see kit/event.zig. Both work the same on macOS, Linux
//! and Windows. The standard error of the app becomes the log.
//!
//! Apps made for the stock system find its interface too, except on Windows: the same
//! framebuffer, and a pipe with the key events of Linux. See stock_input.rs.

use std::fs::{self, File};
use std::io::{BufRead, BufReader, Read, Write};
use std::path::PathBuf;
use std::process::{Child, ChildStdin, Command, Stdio};
use std::sync::atomic::{AtomicUsize, Ordering};
use std::sync::mpsc::{Receiver, channel};
use std::thread;

use anyhow::{Context as _, Result};

use crate::keyboard::KeyState;
#[cfg(unix)]
use crate::stock_input::StockInput;

/// The resolution of the display.
pub const WIDTH: usize = 320;
pub const HEIGHT: usize = 170;
/// The largest render scale that the kit supports.
pub const MAX_SCALE: usize = 4;

/// One rendered frame in RGB565, little-endian.
#[derive(Clone, PartialEq, Eq, Debug)]
pub struct Frame {
    /// Pixels of the frame for each pixel of the display, in each direction.
    pub scale: usize,
    data: Vec<u8>,
}

impl Frame {
    const fn size(scale: usize) -> usize {
        WIDTH * HEIGHT * scale * scale * 2
    }

    /// The size of the data tells the scale. Data of any other size isn't a whole frame.
    fn from_data(data: Vec<u8>) -> Option<Self> {
        let scale = (1..=MAX_SCALE).find(|scale| Self::size(*scale) == data.len())?;
        Some(Self { scale, data })
    }

    pub fn width(&self) -> usize {
        WIDTH * self.scale
    }

    pub fn height(&self) -> usize {
        HEIGHT * self.scale
    }

    /// Red, green and blue of a pixel, expanded to 8 bits each.
    pub fn rgb(&self, x: usize, y: usize) -> [u8; 3] {
        let offset = (y * self.width() + x) * 2;
        let value = u16::from_le_bytes([self.data[offset], self.data[offset + 1]]);
        let (red, green, blue) = ((value >> 11) as u8, ((value >> 5) & 0x3F) as u8, (value & 0x1F) as u8);
        [red << 3 | red >> 2, green << 2 | green >> 4, blue << 3 | blue >> 2]
    }
}

pub struct AppProcess {
    child: Child,
    input: Option<ChildStdin>,
    framebuffer: PathBuf,
    #[cfg(unix)]
    stock_input: StockInput,
    log: Receiver<String>,
    has_exited: bool,
}

impl AppProcess {
    #[cfg(test)]
    pub fn spawn(path: &std::path::Path) -> Result<Self> {
        Self::spawn_command(Command::new(path)).with_context(|| format!("can't start {}", path.display()))
    }

    pub fn spawn_command(mut command: Command) -> Result<Self> {
        // Several emulators can run at once, and each can restart its app.
        static COUNT: AtomicUsize = AtomicUsize::new(0);
        let number = COUNT.fetch_add(1, Ordering::Relaxed);
        let framebuffer = std::env::temp_dir().join(format!("qubix-{}-{number}.framebuffer", std::process::id()));
        // Apps for the stock system expect a file that already has the size of a frame.
        File::create(&framebuffer)
            .and_then(|file| file.set_len(Frame::size(1) as u64))
            .context("can't create the framebuffer file")?;
        #[cfg(unix)]
        let stock_input = {
            let input = StockInput::create(framebuffer.with_extension("input"))?;
            command
                .env("CARDPUTER_FB", &framebuffer)
                .env("CARDPUTER_FB_SIZE", format!("{WIDTH}x{HEIGHT}"))
                .env("CARDPUTER_INPUT", input.path());
            input
        };

        let mut child = command
            .env("QUBIX_FRAMEBUFFER", &framebuffer)
            .stdin(Stdio::piped())
            .stdout(Stdio::null())
            .stderr(Stdio::piped())
            .spawn()?;

        let (sender, log) = channel();
        if let Some(stderr) = child.stderr.take() {
            thread::spawn(move || {
                for line in BufReader::new(stderr).lines().map_while(Result::ok) {
                    if sender.send(line).is_err() {
                        break;
                    }
                }
            });
        }
        let input = child.stdin.take();
        Ok(Self {
            child,
            input,
            framebuffer,
            #[cfg(unix)]
            stock_input,
            log,
            has_exited: false,
        })
    }

    /// Sends one event. Events to an app that has exited are dropped.
    pub fn send(&mut self, event: &str) {
        if let Some(input) = &mut self.input
            && writeln!(input, "{event}").is_err()
        {
            self.input = None;
        }
    }

    /// Sends a key event through both interfaces. The app reads only one of them.
    pub fn send_key(&mut self, name: &str, state: KeyState) {
        self.send(&format!("key {} {name}", state.word()));
        #[cfg(unix)]
        self.stock_input.send_key(name, state);
    }

    /// Reads the framebuffer. Returns nothing while the app is in the middle of resizing it.
    pub fn read_frame(&self) -> Option<Frame> {
        let mut data = Vec::new();
        File::open(&self.framebuffer).and_then(|mut file| file.read_to_end(&mut data)).ok()?;
        Frame::from_data(data)
    }

    /// The process ID, as long as the app runs.
    pub fn running_pid(&self) -> Option<u32> {
        (!self.has_exited).then(|| self.child.id())
    }

    /// New log lines, including one when the app exits.
    pub fn read_log(&mut self) -> Vec<String> {
        let mut lines: Vec<String> = self.log.try_iter().collect();
        if !self.has_exited
            && let Ok(Some(status)) = self.child.try_wait()
        {
            self.has_exited = true;
            lines.push(format!("The app has exited ({status})."));
        }
        lines
    }
}

impl Drop for AppProcess {
    fn drop(&mut self) {
        self.input = None;
        let _ = self.child.kill();
        let _ = self.child.wait();
        let _ = fs::remove_file(&self.framebuffer);
    }
}

/// Looks for the system next to the emulator, as in a download, and then in the build folder of
/// the current directory and its ancestors.
pub fn find_system() -> Option<PathBuf> {
    let name = format!("qubix-system{}", std::env::consts::EXE_SUFFIX);
    let beside = std::env::current_exe().ok().map(|emulator| emulator.with_file_name(&name));
    let current = std::env::current_dir().ok()?;
    let built = current.ancestors().map(|directory| directory.join("zig-out/bin").join(&name));
    beside.into_iter().chain(built).find(|path| path.is_file())
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::time::{Duration, Instant};

    const TIMEOUT: Duration = Duration::from_secs(5);

    /// Polls until `check` succeeds or the time is up.
    fn eventually(mut check: impl FnMut() -> bool) -> bool {
        let start = Instant::now();
        while start.elapsed() < TIMEOUT {
            if check() {
                return true;
            }
            thread::sleep(Duration::from_millis(10));
        }
        false
    }

    /// Waits until the app shows a frame that equals a saved snapshot.
    fn shows(app: &AppProcess, snapshot: &str) -> bool {
        let path = format!("{}/../{snapshot}.png", env!("CARGO_MANIFEST_DIR"));
        let expected = image::open(&path).expect("the saved snapshot").to_rgb8();
        eventually(|| {
            app.read_frame().is_some_and(|frame| {
                (frame.width(), frame.height()) == (expected.width() as usize, expected.height() as usize)
                    && expected.enumerate_pixels().all(|(x, y, pixel)| pixel.0 == frame.rgb(x as usize, y as usize))
            })
        })
    }

    /// Starts with no apps, settings or order of Home of the person who runs the tests.
    fn without_own_files(command: &mut Command) {
        let nowhere = std::env::temp_dir().join(format!("qubix-test-home-{}", std::process::id()));
        command.env("QUBIX_APPS", nowhere.join("apps")).env("QUBIX_HOME", nowhere);
    }

    fn spawn_system() -> AppProcess {
        let path = find_system().expect("build the system first: run `zig build` in the folder above");
        // The lock screen's snapshots name the network that the sample scan is connected to.
        let mut command = Command::new(&path);
        command.env("QUBIX_WIFI_SCAN", "../apps/network/sample/iw-scan.txt");
        without_own_files(&mut command);
        let mut app = AppProcess::spawn_command(command).expect("the system starts");
        for event in ["clock 14:07", "date 2026-12-18", "uptime 192", "battery 82", "wifi 3"] {
            app.send(event);
        }
        app
    }

    #[test]
    fn the_system_renders_the_frames_of_its_snapshot_tests() {
        let mut app = spawn_system();
        assert!(shows(&app, "system/snapshots/home"));
        app.send("theme orange");
        assert!(shows(&app, "system/snapshots/home-orange"));
        for _ in 0..3 {
            app.send("key down right");
            app.send("key up right");
        }
        assert!(shows(&app, "system/snapshots/home-second-page-orange"));
    }

    #[test]
    fn the_render_scale_changes_while_the_app_runs() {
        let mut app = spawn_system();
        app.send("scale 4"); // the scale of the images in the documents
        assert!(shows(&app, "docs/pictures/home"));
        app.send("scale 1");
        assert!(shows(&app, "system/snapshots/home"));
    }

    #[test]
    fn holding_tab_locks_in_real_time() {
        let mut app = spawn_system();
        app.send_key("tab", KeyState::Down);
        assert!(shows(&app, "system/snapshots/lock-solved"));
        app.send_key("tab", KeyState::Up);
        for key in ["tab", "enter"] {
            app.send_key(key, KeyState::Down);
            app.send_key(key, KeyState::Up);
        }
        assert!(shows(&app, "system/snapshots/home"));
    }

    /// Runs the system with the interface of the stock system only, so that the kit has to use
    /// its Linux connection.
    #[cfg(unix)]
    #[test]
    fn the_kit_works_with_the_stock_interface() {
        let path = find_system().expect("build the system first: run `zig build` in the folder above");
        // Outside the emulator the system greets a new device first, unless its state says the
        // greeting and the tour's offer were seen.
        let setup = std::env::temp_dir().join(format!("qubix-setup-{}.conf", std::process::id()));
        std::fs::write(&setup, "greeted yes\ntour-offered yes\n").expect("a state file");
        let mut command = Command::new("env");
        command.args(["-u", "QUBIX_FRAMEBUFFER"]).arg(format!("QUBIX_SETUP={}", setup.display())).arg(path);
        without_own_files(&mut command);
        let mut app = AppProcess::spawn_command(command).expect("the system starts");
        for _ in 0..3 {
            app.send_key("right", KeyState::Down);
            app.send_key("right", KeyState::Up);
        }
        // Only the tiles: the title bar shows the state of this computer.
        let snapshot = format!("{}/../system/snapshots/home-second-page.png", env!("CARGO_MANIFEST_DIR"));
        let expected = image::open(snapshot).expect("the saved snapshot").to_rgb8();
        assert!(eventually(|| {
            let Some(frame) = app.read_frame() else { return false };
            (19..HEIGHT).all(|y| (0..WIDTH).all(|x| frame.rgb(x, y) == expected.get_pixel(x as u32, y as u32).0))
        }));
        let _ = std::fs::remove_file(setup);
    }

    #[test]
    fn an_unknown_event_is_logged() {
        let mut app = spawn_system();
        app.send("dance wildly");
        assert!(eventually(|| app.read_log().iter().any(|line| line.contains("dance wildly"))));
    }

    #[test]
    fn dropping_the_process_removes_the_framebuffer() {
        let app = spawn_system();
        let framebuffer = app.framebuffer.clone();
        assert!(framebuffer.exists());
        drop(app);
        assert!(!framebuffer.exists());
    }

    #[test]
    fn a_missing_executable_is_a_clear_error() {
        let error = AppProcess::spawn(std::path::Path::new("/no/such/app")).err().expect("it can't start");
        assert!(error.to_string().contains("/no/such/app"));
    }

    #[test]
    fn incomplete_data_is_not_a_frame() {
        assert!(Frame::from_data(vec![0; Frame::size(1) - 2]).is_none());
        assert_eq!(Frame::from_data(vec![0; Frame::size(2)]).map(|frame| frame.scale), Some(2));
    }
}
