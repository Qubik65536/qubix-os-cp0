//! Runs an app as a child process.
//!
//! Output is a framebuffer file that the app overwrites with each frame. Input is a line-based
//! text protocol on its standard input, see kit/event.zig. Both work the same on macOS, Linux
//! and Windows. The standard error of the app becomes the log.
//!
//! Apps made for the stock system find its interface too, except on Windows: the same
//! framebuffer, and a pipe with the key events of Linux. See stock_input.rs.
//!
//! An app ends as on the device: it hears that it leaves the front, its input ends, and it is
//! stopped only when it takes too long. A thread waits for that, so that the window doesn't.

use std::fs::{self, File};
use std::io::{BufRead, BufReader, Read, Write};
use std::path::PathBuf;
use std::process::{Child, ChildStdin, Command, Stdio};
use std::sync::Arc;
use std::sync::atomic::{AtomicBool, AtomicUsize, Ordering};
use std::sync::mpsc::{Receiver, channel};
use std::thread;
use std::time::{Duration, Instant};

use anyhow::{Context as _, Result};

use crate::keyboard::KeyState;
#[cfg(unix)]
use crate::stock_input::StockInput;

/// The resolution of the display.
pub const WIDTH: usize = 320;
pub const HEIGHT: usize = 170;
/// The largest render scale that the kit supports.
pub const MAX_SCALE: usize = 4;

/// How long an app may take to end. Qubix OS gives its own open apps 5 seconds: see quit_all_ms in
/// kit/child.zig.
const GRACE: Duration = Duration::from_secs(if cfg!(test) { 1 } else { 6 });
/// How often to look whether it has ended.
const END_POLL: Duration = Duration::from_millis(10);

/// The apps that were asked to end and haven't yet.
static ENDING: AtomicUsize = AtomicUsize::new(0);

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

/// What an app has until it ends.
struct Running {
    child: Child,
    framebuffer: PathBuf,
    #[cfg(unix)]
    stock_input: StockInput,
}

impl Running {
    /// Waits until the app has ended, and stops it when the time is up. What it kept paused ends
    /// too: Linux and macOS end the stopped programs of one that is gone.
    fn finish(mut self) {
        let start = Instant::now();
        while matches!(self.child.try_wait(), Ok(None)) {
            if start.elapsed() >= GRACE {
                let _ = self.child.kill();
                let _ = self.child.wait();
                break;
            }
            thread::sleep(END_POLL);
        }
        let _ = fs::remove_file(&self.framebuffer);
    }
}

pub struct AppProcess {
    /// Always there, until the app is dropped.
    running: Option<Running>,
    input: Option<ChildStdin>,
    log: Receiver<String>,
    has_exited: bool,
    has_ended: Arc<AtomicBool>,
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
                // Read to the end also when nobody listens: an app that ends may still write.
                for line in BufReader::new(stderr).lines().map_while(Result::ok) {
                    let _ = sender.send(line);
                }
            });
        }
        let input = child.stdin.take();
        let running = Running {
            child,
            framebuffer,
            #[cfg(unix)]
            stock_input,
        };
        Ok(Self { running: Some(running), input, log, has_exited: false, has_ended: Arc::default() })
    }

    fn running(&self) -> &Running {
        self.running.as_ref().expect("it runs until it is dropped")
    }

    /// Becomes true when the app has ended after it was dropped.
    pub fn end_flag(&self) -> Arc<AtomicBool> {
        self.has_ended.clone()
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
        if let Some(running) = &mut self.running {
            running.stock_input.send_key(name, state);
        }
    }

    /// Reads the framebuffer. Returns nothing while the app is in the middle of resizing it.
    pub fn read_frame(&self) -> Option<Frame> {
        let mut data = Vec::new();
        File::open(&self.running().framebuffer).and_then(|mut file| file.read_to_end(&mut data)).ok()?;
        Frame::from_data(data)
    }

    /// The process ID, as long as the app runs.
    pub fn running_pid(&self) -> Option<u32> {
        (!self.has_exited).then(|| self.running().child.id())
    }

    /// New log lines, including one when the app exits.
    pub fn read_log(&mut self) -> Vec<String> {
        let mut lines: Vec<String> = self.log.try_iter().collect();
        if !self.has_exited
            && let Some(running) = &mut self.running
            && let Ok(Some(status)) = running.child.try_wait()
        {
            self.has_exited = true;
            lines.push(format!("The app has exited ({status})."));
        }
        lines
    }
}

impl Drop for AppProcess {
    /// Asks the app to end, and leaves the waiting to a thread.
    fn drop(&mut self) {
        // Editor writes its draft when it leaves the front.
        self.send("focus off");
        self.input = None;
        let Some(running) = self.running.take() else { return };
        let has_ended = self.has_ended.clone();
        ENDING.fetch_add(1, Ordering::SeqCst);
        thread::spawn(move || {
            running.finish();
            has_ended.store(true, Ordering::SeqCst);
            ENDING.fetch_sub(1, Ordering::SeqCst);
        });
    }
}

/// Waits until every app that was dropped has ended, before the emulator itself ends.
pub fn wait_for_ends() {
    let start = Instant::now();
    while ENDING.load(Ordering::SeqCst) > 0 && start.elapsed() < GRACE + Duration::from_secs(1) {
        thread::sleep(END_POLL);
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

    /// Starts with no apps, settings or order of Home of the person who runs the tests, and outside the seasons: Home has
    /// one more page around New Year.
    fn without_own_files(command: &mut Command) {
        let nowhere = std::env::temp_dir().join(format!("qubix-test-home-{}", std::process::id()));
        command.env("QUBIX_APPS", nowhere.join("apps")).env("QUBIX_HOME", nowhere);
        command.env("QUBIX_SEASONAL_DATE", "2026-07-01");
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
        let framebuffer = app.running().framebuffer.clone();
        assert!(framebuffer.exists());
        drop(app);
        assert!(eventually(|| !framebuffer.exists()));
    }

    /// A script in place of an app, in a folder of its own.
    #[cfg(unix)]
    fn spawn_script(name: &str, script: &str) -> (AppProcess, PathBuf) {
        let folder = std::env::temp_dir().join(format!("qubix-{name}-{}", std::process::id()));
        fs::create_dir_all(&folder).expect("a folder");
        let mut command = Command::new("/bin/sh");
        command.args(["-c", script]).current_dir(&folder);
        (AppProcess::spawn_command(command).expect("the script starts"), folder)
    }

    #[cfg(unix)]
    #[test]
    fn an_app_gets_the_end_of_its_input_and_time_to_save() {
        let (mut app, folder) = spawn_script("saving", "cat > heard; sleep 0.3; echo done >> heard; echo late >&2");
        app.send("clock 14:07");
        let has_ended = app.end_flag();
        let start = Instant::now();
        drop(app);
        assert!(start.elapsed() < Duration::from_millis(200), "the window waited");
        assert!(eventually(|| has_ended.load(Ordering::SeqCst)));
        let heard = fs::read_to_string(folder.join("heard")).expect("what it heard");
        fs::remove_dir_all(folder).expect("the folder goes");
        assert_eq!(heard, "clock 14:07\nfocus off\ndone\n");
    }

    /// Waits until the app shows another frame than this one, for a moment.
    #[cfg(unix)]
    fn next_frame(app: &AppProcess, last: &Option<Frame>) -> Option<Frame> {
        let mut shown = (last.clone(), Instant::now());
        eventually(|| {
            let frame = app.read_frame();
            if frame != shown.0 {
                shown = (frame, Instant::now());
            }
            shown.0 != *last && shown.1.elapsed() > Duration::from_millis(400)
        });
        shown.0
    }

    /// Editor keeps what isn't saved, in front and while it is paused behind Home.
    #[cfg(unix)]
    #[test]
    fn editor_keeps_its_draft_when_the_emulator_ends() {
        for is_paused in [false, true] {
            let home = std::env::temp_dir().join(format!("qubix-draft-{is_paused}-{}", std::process::id()));
            fs::create_dir_all(&home).expect("a home folder");
            fs::write(home.join("notes.md"), "").expect("a file");
            let mut command = Command::new(find_system().expect("build the system first"));
            command.env("QUBIX_HOME", &home).env("HOME", &home).env("QUBIX_APPS", home.join("apps"));
            // Nothing outside its own folder decides where the draft goes.
            command.env_remove("XDG_STATE_HOME").env_remove("XDG_CONFIG_HOME").env("QUBIX_AUDIO_OUT", "none");
            let mut app = AppProcess::spawn_command(command).expect("the system starts");
            let press = |app: &mut AppProcess, name: &str| {
                app.send(&format!("key down {name}"));
                app.send(&format!("key up {name}"));
            };
            let start = next_frame(&app, &None);
            for name in ["space", "e", "d", "i"] {
                press(&mut app, name);
            }
            let found = next_frame(&app, &start);
            press(&mut app, "enter");
            let opened = next_frame(&app, &found);
            press(&mut app, "enter");
            let editing = next_frame(&app, &opened);
            let has_draft =
                || fs::read_dir(home.join(".local/state/qubix/editor")).is_ok_and(|mut files| files.next().is_some());
            press(&mut app, "a");
            if is_paused {
                app.send("key down esc");
                thread::sleep(Duration::from_millis(3500));
                app.send("key up esc");
                next_frame(&app, &editing);
            }
            let has_ended = app.end_flag();
            drop(app);
            assert!(eventually(|| has_ended.load(Ordering::SeqCst)));
            let kept = has_draft();
            fs::remove_dir_all(&home).expect("the folder goes");
            assert!(kept, "no draft, paused: {is_paused}");
        }
    }

    #[cfg(unix)]
    #[test]
    fn an_app_that_goes_on_is_stopped_after_a_while() {
        let (app, folder) = spawn_script("stubborn", "exec sleep 60");
        let has_ended = app.end_flag();
        let start = Instant::now();
        drop(app);
        assert!(eventually(|| has_ended.load(Ordering::SeqCst)));
        assert!(start.elapsed() >= GRACE);
        fs::remove_dir_all(folder).expect("the folder goes");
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
