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
//! Another thread writes the input, as an app that is busy or hangs reads none of it.

use std::collections::{HashSet, VecDeque};
use std::fs::{self, DirBuilder, File, OpenOptions};
use std::io::{self, BufRead, BufReader, Read, Write};
use std::path::PathBuf;
use std::process::{Child, ChildStdin, Command, Stdio};
use std::sync::atomic::{AtomicBool, AtomicUsize, Ordering};
use std::sync::{Arc, Condvar, Mutex, MutexGuard, PoisonError};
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

/// The lines that wait for an app that doesn't read. Beyond this many, only what an app can't do
/// without is added.
const MAX_WAITING: usize = 256;

/// The keys that an app was told are down. An app that hears of a press has to hear of its release
/// too, or the key would stay down for it.
#[derive(Default)]
pub struct HeldKeys(HashSet<String>);

impl HeldKeys {
    /// Whether the event goes to the app. When there is no room, only a release does, and one whose
    /// press didn't go through never does.
    pub fn takes(&mut self, name: &str, state: KeyState, has_room: bool) -> bool {
        match state {
            KeyState::Down if has_room => {
                self.0.insert(name.to_string());
                true
            }
            KeyState::Down => false,
            KeyState::Repeat => has_room && self.0.contains(name),
            KeyState::Up => self.0.remove(name),
        }
    }

    /// The names of the keys that are down for the app.
    #[cfg(unix)]
    pub fn names(&self) -> impl Iterator<Item = &String> {
        self.0.iter()
    }
}

/// The lines for an app that aren't written yet.
#[derive(Default)]
struct Waiting {
    lines: VecDeque<String>,
    held: HeldKeys,
    /// No more lines come, or the app takes no more.
    is_closed: bool,
}

impl Waiting {
    fn add_key(&mut self, name: &str, state: KeyState) {
        let line = format!("key {} {name}", state.word());
        // An app that is slow would go on repeating long after the release.
        if state == KeyState::Repeat && self.lines.back() == Some(&line) {
            return;
        }
        if self.held.takes(name, state, self.lines.len() < MAX_WAITING) {
            self.lines.push_back(line);
        }
    }

    /// Adds a line about the state of the device. When there is no room, it takes the place of an
    /// older one of its kind, so the app hears the last state of everything.
    fn add_state(&mut self, line: &str) {
        if self.lines.len() >= MAX_WAITING {
            let kind = |line: &str| line.split(' ').next().map(str::to_string);
            self.lines.retain(|older| kind(older) != kind(line));
        }
        self.lines.push_back(line.to_string());
    }
}

/// The standard input of an app. A thread writes it, so nothing here waits for the app.
struct Input {
    shared: Arc<(Mutex<Waiting>, Condvar)>,
}

impl Input {
    fn new(mut pipe: ChildStdin) -> Self {
        let shared: Arc<(Mutex<Waiting>, Condvar)> = Arc::default();
        let queue = shared.clone();
        thread::spawn(move || {
            let (waiting, has_news) = &*queue;
            loop {
                let next = {
                    let mut waiting = Self::lock(waiting);
                    while waiting.lines.is_empty() && !waiting.is_closed {
                        waiting = has_news.wait(waiting).unwrap_or_else(PoisonError::into_inner);
                    }
                    waiting.lines.pop_front()
                };
                // The pipe closes at the end of this thread, which ends the app's input.
                let Some(line) = next else { return };
                if writeln!(pipe, "{line}").is_err() {
                    let mut waiting = Self::lock(waiting);
                    waiting.is_closed = true;
                    waiting.lines.clear();
                    return;
                }
            }
        });
        Self { shared }
    }

    fn lock(waiting: &Mutex<Waiting>) -> MutexGuard<'_, Waiting> {
        waiting.lock().unwrap_or_else(PoisonError::into_inner)
    }

    fn change(&self, change: impl FnOnce(&mut Waiting)) {
        let mut waiting = Self::lock(&self.shared.0);
        if !waiting.is_closed {
            change(&mut waiting);
        }
        self.shared.1.notify_one();
    }
}

impl Drop for Input {
    /// The input ends after the lines that wait.
    fn drop(&mut self) {
        self.change(|waiting| waiting.is_closed = true);
    }
}

/// The lines of its log that wait for the window. The oldest go when an app writes faster than the window takes them. The
/// panel keeps more, so that it still shows the line that says so.
const MAX_LOG_LINES: usize = 100;
/// The bytes of a line of the log that are kept.
const MAX_LOG_LINE: usize = 1000;

/// The standard error of an app, as far as the window hasn't taken it.
#[derive(Default)]
struct Log {
    lines: VecDeque<String>,
    left_out: usize,
}

impl Log {
    fn add(&mut self, line: String) {
        if self.lines.len() >= MAX_LOG_LINES {
            self.lines.pop_front();
            self.left_out += 1;
        }
        self.lines.push_back(line);
    }

    fn take(&mut self) -> Vec<String> {
        let left_out = std::mem::take(&mut self.left_out);
        let notice = (left_out > 0).then(|| format!("The app writes too fast. Lines left out here: {left_out}."));
        notice.into_iter().chain(self.lines.drain(..)).collect()
    }
}

/// Reads one line, and nothing at the end. Of a long one it keeps the start and reads the rest too, as an app waits when
/// nobody reads.
fn read_log_line(reader: &mut impl BufRead) -> Option<String> {
    let mut line = Vec::new();
    let mut has_begun = false;
    let mut is_cut = false;
    loop {
        let part = match reader.fill_buf() {
            Ok(part) => part,
            Err(error) if error.kind() == io::ErrorKind::Interrupted => continue,
            Err(_) => &[],
        };
        if part.is_empty() && !has_begun {
            return None;
        }
        has_begun = true;
        let end = part.iter().position(|byte| *byte == b'\n');
        let text = &part[..end.unwrap_or(part.len())];
        let kept = text.len().min(MAX_LOG_LINE - line.len());
        line.extend_from_slice(&text[..kept]);
        is_cut |= kept < text.len();
        let is_done = part.is_empty() || end.is_some();
        let used = end.map_or(part.len(), |end| end + 1);
        reader.consume(used);
        if is_done {
            let text = String::from_utf8_lossy(&line);
            let text = text.trim_end_matches('\r');
            return Some(if is_cut { format!("{}…", text.trim_end_matches('\u{FFFD}')) } else { text.to_string() });
        }
    }
}

/// Where the folders of the apps go.
fn temporary_folder() -> PathBuf {
    #[cfg(test)]
    return crate::test_files::root();
    #[cfg(not(test))]
    std::env::temp_dir()
}

/// The files of one start of an app, in a new folder that only this user can open. They show what is
/// on the screen, which can be personal. They go with this.
struct Files {
    folder: PathBuf,
}

impl Files {
    fn create() -> io::Result<Self> {
        // Several emulators can run at once, and each can restart its app.
        static COUNT: AtomicUsize = AtomicUsize::new(0);
        #[cfg_attr(not(unix), expect(unused_mut))]
        let mut builder = DirBuilder::new();
        #[cfg(unix)]
        std::os::unix::fs::DirBuilderExt::mode(&mut builder, 0o700);
        loop {
            let number = COUNT.fetch_add(1, Ordering::Relaxed);
            let folder = temporary_folder().join(format!("qubix-{}-{number}", std::process::id()));
            match builder.create(&folder) {
                // It may be left from a crash, or be somebody else's.
                Err(error) if error.kind() == io::ErrorKind::AlreadyExists => {}
                created => return created.map(|()| Self { folder }),
            }
        }
    }

    fn path(&self, name: &str) -> PathBuf {
        self.folder.join(name)
    }

    /// Makes the framebuffer. Apps for the stock system expect a file that already has the size of a
    /// frame.
    fn create_framebuffer(&self) -> io::Result<PathBuf> {
        let path = self.path("framebuffer");
        let mut options = OpenOptions::new();
        options.write(true).create_new(true);
        #[cfg(unix)]
        std::os::unix::fs::OpenOptionsExt::mode(&mut options, 0o600);
        options.open(&path)?.set_len(Frame::size(1) as u64)?;
        Ok(path)
    }
}

impl Drop for Files {
    fn drop(&mut self) {
        let _ = fs::remove_dir_all(&self.folder);
    }
}

/// What an app has until it ends.
struct Running {
    child: Child,
    framebuffer: PathBuf,
    #[cfg(unix)]
    stock_input: StockInput,
    /// Last, so that the folder goes after what is in it.
    _files: Files,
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
    }
}

pub struct AppProcess {
    /// Always there, until the app is dropped.
    running: Option<Running>,
    input: Option<Input>,
    log: Arc<Mutex<Log>>,
    has_exited: bool,
    has_ended: Arc<AtomicBool>,
}

impl AppProcess {
    #[cfg(test)]
    pub fn spawn(path: &std::path::Path) -> Result<Self> {
        Self::spawn_command(Command::new(path)).with_context(|| format!("can't start {}", path.display()))
    }

    pub fn spawn_command(command: Command) -> Result<Self> {
        let files = Files::create().context("can't create a folder for the framebuffer")?;
        Self::spawn_with(command, files)
    }

    fn spawn_with(mut command: Command, files: Files) -> Result<Self> {
        let framebuffer = files.create_framebuffer().context("can't create the framebuffer file")?;
        #[cfg(unix)]
        let stock_input = {
            let input = StockInput::create(files.path("input"))?;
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

        let log: Arc<Mutex<Log>> = Arc::default();
        if let Some(stderr) = child.stderr.take() {
            let log = log.clone();
            thread::spawn(move || {
                // Read to the end also when nobody listens: an app that ends may still write.
                let mut reader = BufReader::new(stderr);
                while let Some(line) = read_log_line(&mut reader) {
                    log.lock().unwrap_or_else(PoisonError::into_inner).add(line);
                }
            });
        }
        let input = child.stdin.take().map(Input::new);
        let running = Running {
            child,
            framebuffer,
            #[cfg(unix)]
            stock_input,
            _files: files,
        };
        let app = Self { running: Some(running), input, log, has_exited: false, has_ended: Arc::default() };
        #[cfg(test)]
        crate::test_files::wait_for(app.end_flag());
        Ok(app)
    }

    fn running(&self) -> &Running {
        self.running.as_ref().expect("it runs until it is dropped")
    }

    /// Becomes true when the app has ended after it was dropped.
    pub fn end_flag(&self) -> Arc<AtomicBool> {
        self.has_ended.clone()
    }

    /// Sends one event about the state of the device, without waiting for the app. Events to an app that
    /// has exited are dropped.
    pub fn send(&mut self, event: &str) {
        if let Some(input) = &self.input {
            input.change(|waiting| waiting.add_state(event));
        }
    }

    /// Sends a key event through both interfaces. The app reads only one of them.
    pub fn send_key(&mut self, name: &str, state: KeyState) {
        if let Some(input) = &self.input {
            input.change(|waiting| waiting.add_key(name, state));
        }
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
        // The emulator asks for these all the time, so a release that found no room goes out here.
        #[cfg(unix)]
        if let Some(running) = &mut self.running {
            running.stock_input.flush();
        }
        let mut lines = self.log.lock().unwrap_or_else(PoisonError::into_inner).take();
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
        // Editor writes its draft when it leaves the front. The time for that starts now, also when the
        // app reads nothing.
        self.send("focus off");
        self.input = None;
        let Some(running) = self.running.take() else { return };
        let has_ended = self.has_ended.clone();
        ENDING.fetch_add(1, Ordering::SeqCst);
        let finish = move || {
            running.finish();
            has_ended.store(true, Ordering::SeqCst);
            ENDING.fetch_sub(1, Ordering::SeqCst);
        };
        // The tests on Windows wait here, while their thread still runs. See test_files.rs.
        if cfg!(all(test, windows)) {
            finish();
        } else {
            thread::spawn(finish);
        }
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

/// Starts with no apps, settings or order of Home of the person who runs the tests, and outside the seasons: Home has
/// one more page around New Year.
#[cfg(test)]
pub fn without_own_files(command: &mut Command) {
    let nowhere = crate::test_files::folder("home");
    command.env("QUBIX_APPS", nowhere.join("apps")).env("QUBIX_HOME", nowhere);
    command.env("QUBIX_SEASONAL_DATE", "2026-07-01");
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::test_files;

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

    /// The system, with every page of Home. A build without the apps in Rust, as on Windows, has no page of arcade games, and the
    /// snapshots have its dot. There a copy of the system lies beside empty files with the names of such a game and of Catalogue, which
    /// has the last page, as Home only looks whether they are there.
    fn system_with_every_page() -> PathBuf {
        let built = find_system().expect("build the system first: run `zig build` in the folder above");
        let program = |name: &str| format!("qubix-{name}{}", std::env::consts::EXE_SUFFIX);
        if built.with_file_name(program("starwave")).is_file() {
            return built;
        }
        let folder = test_files::folder("programs");
        let copy = folder.join(built.file_name().expect("the name of the system"));
        std::fs::copy(&built, &copy).expect("a copy of the system");
        for name in ["starwave", "catalogue"] {
            std::fs::write(folder.join(program(name)), "").expect("a stand-in for an app");
        }
        copy
    }

    fn spawn_system() -> AppProcess {
        let path = system_with_every_page();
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
        let path = system_with_every_page();
        // Outside the emulator the system greets a new device first, unless its state says the
        // greeting and the tour's offer were seen.
        let setup = test_files::root().join("setup.conf");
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
    }

    /// Settings on its own. Here the switches that Linux keeps have invented values, and none says that it is still being read.
    #[test]
    fn settings_shows_the_switches_that_linux_keeps() {
        let system = find_system().expect("build the system first: run `zig build` in the folder above");
        let path = system.with_file_name(format!("qubix-settings{}", std::env::consts::EXE_SUFFIX));
        for (snapshot, group, row) in [("settings-wired", 3, 1), ("settings-date", 6, 0), ("settings-launcher", 9, 0)] {
            let mut command = Command::new(&path);
            command.env_remove("QUBIX_SETTINGS").env_remove("QUBIX_HARDWARE").env("QUBIX_AUDIO_OUT", "none");
            without_own_files(&mut command);
            let mut app = AppProcess::spawn_command(command).expect("Settings starts");
            for event in ["clock 14:07", "date 2026-12-18", "uptime 192", "battery 82", "wifi 3"] {
                app.send(event);
            }
            for key in std::iter::repeat_n("x", group).chain(["enter"]).chain(std::iter::repeat_n("x", row)) {
                app.send_key(key, KeyState::Down);
                app.send_key(key, KeyState::Up);
            }
            assert!(shows(&app, &format!("system/snapshots/{snapshot}")), "{snapshot}");
        }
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
        assert!(eventually(|| !framebuffer.parent().expect("a folder").exists()));
    }

    #[test]
    fn each_start_has_files_of_its_own_and_leaves_none() {
        let first = Files::create().expect("a folder");
        let second = Files::create().expect("a folder");
        assert_ne!(first.folder, second.folder);
        let framebuffer = first.create_framebuffer().expect("a framebuffer");
        assert_eq!(fs::metadata(&framebuffer).expect("a file").len(), Frame::size(1) as u64);
        // It never takes a file that is there.
        assert!(first.create_framebuffer().is_err());
        #[cfg(unix)]
        for (path, mode) in [(&first.folder, 0o700), (&framebuffer, 0o600)] {
            use std::os::unix::fs::PermissionsExt;
            assert_eq!(fs::metadata(path).expect("it is there").permissions().mode() & 0o777, mode);
        }
        let folders = [first.folder.clone(), second.folder.clone()];
        drop((first, second));
        assert!(folders.iter().all(|folder| !folder.exists()));
    }

    #[test]
    fn a_start_that_fails_leaves_no_files() {
        let files = Files::create().expect("a folder");
        let folder = files.folder.clone();
        assert!(AppProcess::spawn_with(Command::new("/no/such/app"), files).is_err());
        assert!(!folder.exists());
    }

    #[test]
    fn a_full_queue_keeps_every_release_and_the_last_state() {
        let mut waiting = Waiting::default();
        waiting.add_key("a", KeyState::Down);
        for _ in 0..5000 {
            waiting.add_key("a", KeyState::Repeat);
        }
        assert_eq!(waiting.lines, ["key down a", "key repeat a"]);
        for number in 0..MAX_WAITING {
            waiting.add_key("b", if number % 2 == 0 { KeyState::Down } else { KeyState::Up });
        }
        waiting.add_key("c", KeyState::Down);
        waiting.add_key("c", KeyState::Up);
        waiting.add_key("a", KeyState::Repeat);
        waiting.add_key("a", KeyState::Up);
        for percent in 0..100 {
            waiting.add_state(&format!("battery {percent}"));
            waiting.add_state(&format!("clock 14:{percent}"));
        }
        assert!(waiting.lines.len() < MAX_WAITING + 10);
        assert!(!waiting.lines.iter().any(|line| line.ends_with(" c")));
        let end: Vec<&String> = waiting.lines.iter().rev().take(3).collect();
        assert_eq!(end, ["clock 14:99", "battery 99", "key up a"]);
        assert_eq!(waiting.lines.iter().filter(|line| line.starts_with("battery")).count(), 1);
    }

    /// A script in place of an app, in a folder of its own.
    #[cfg(unix)]
    fn spawn_script(name: &str, script: &str) -> (AppProcess, PathBuf) {
        let folder = test_files::folder(name);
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
            let home = test_files::folder(if is_paused { "draft-paused" } else { "draft" });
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
            assert!(has_draft(), "no draft, paused: {is_paused}");
        }
    }

    /// Changes the state so often that no pipe holds it all, and gives the longest time that one took.
    #[cfg(unix)]
    fn flood(app: &mut AppProcess) -> Duration {
        let mut longest = Duration::ZERO;
        app.send_key("a", KeyState::Down);
        for number in 0..20_000 {
            let start = Instant::now();
            app.send_key("a", KeyState::Repeat);
            app.send(&format!("uptime {number}"));
            longest = longest.max(start.elapsed());
        }
        app.send_key("a", KeyState::Up);
        longest
    }

    #[cfg(unix)]
    #[test]
    fn an_app_that_reads_late_holds_up_nothing_and_hears_the_release() {
        let (mut app, folder) = spawn_script("late", "sleep 1; cat > heard");
        let has_ended = app.end_flag();
        assert!(flood(&mut app) < Duration::from_millis(500), "the window waited");
        thread::sleep(Duration::from_millis(1200));
        drop(app);
        assert!(eventually(|| has_ended.load(Ordering::SeqCst)));
        let heard = fs::read_to_string(folder.join("heard")).expect("what it heard");
        let end: Vec<&str> = heard.lines().rev().take(3).collect();
        assert_eq!(end, ["focus off", "key up a", "uptime 19999"]);
        assert!(heard.starts_with("key down a\n"));
    }

    #[cfg(unix)]
    #[test]
    fn an_app_that_never_reads_is_stopped_in_time() {
        let (mut app, _) = spawn_script("deaf", "exec sleep 60");
        assert!(flood(&mut app) < Duration::from_millis(500), "the window waited");
        let has_ended = app.end_flag();
        let start = Instant::now();
        drop(app);
        assert!(start.elapsed() < Duration::from_millis(200), "the window waited");
        assert!(eventually(|| has_ended.load(Ordering::SeqCst)));
        assert!(start.elapsed() >= GRACE && start.elapsed() < GRACE * 2);
    }

    #[cfg(unix)]
    #[test]
    fn an_app_that_goes_on_is_stopped_after_a_while() {
        let (app, _) = spawn_script("stubborn", "exec sleep 60");
        let has_ended = app.end_flag();
        let start = Instant::now();
        drop(app);
        assert!(eventually(|| has_ended.load(Ordering::SeqCst)));
        assert!(start.elapsed() >= GRACE);
    }

    #[cfg(unix)]
    #[test]
    fn a_burst_of_log_lines_keeps_the_last_ones() {
        let (mut app, folder) =
            spawn_script("talker", "seq 0 79999 >&2; printf '%s\\nend' xxx >&2; : >written; cat >/dev/null");
        // It waits for nobody, although nobody has read yet.
        assert!(eventually(|| folder.join("written").exists()));
        thread::sleep(Duration::from_millis(50));
        let lines = app.read_log();
        assert_eq!(lines.len(), MAX_LOG_LINES + 1);
        assert_eq!(lines[0], "The app writes too fast. Lines left out here: 79901.");
        assert_eq!(lines[MAX_LOG_LINES - 1..], ["79999", "xxx"]);
        assert!(app.read_log().is_empty(), "the line without an end waits for it");
        app.input = None;
        // The end is told by itself, also after a burst.
        let mut last = Vec::new();
        assert!(eventually(|| {
            last.extend(app.read_log());
            last.len() == 2
        }));
        assert!(last.contains(&"end".to_string()) && last.iter().any(|line| line.starts_with("The app has exited")));
    }

    #[test]
    fn a_long_line_of_the_log_is_cut_and_the_next_one_is_whole() {
        let text = ["ä".repeat(MAX_LOG_LINE * 20).as_bytes(), b"\nnext\r\n\n\xFFodd\nlast"].concat();
        let mut reader = BufReader::with_capacity(7, text.as_slice());
        let lines: Vec<String> = std::iter::from_fn(|| read_log_line(&mut reader)).collect();
        assert_eq!(lines[0], "ä".repeat(MAX_LOG_LINE / 2) + "…");
        assert_eq!(lines[1..], ["next", "", "\u{FFFD}odd", "last"]);
    }

    /// This test program runs one test of its own again, which fails on purpose while its app still runs.
    #[cfg(unix)]
    #[test]
    fn a_test_that_fails_leaves_nothing_behind() {
        const WANTED: &str = "QUBIX_TEST_FAILS";
        if std::env::var_os(WANTED).is_some() {
            let (_app, _) = spawn_script("failing", "cat >/dev/null; sleep 0.3");
            panic!("on purpose");
        }
        let empty = test_files::folder("empty");
        let name = "app_process::tests::a_test_that_fails_leaves_nothing_behind";
        let program = std::env::current_exe().expect("this program");
        let ran = Command::new(program).args(["--exact", name]).env(WANTED, "1").env("TMPDIR", &empty).output();
        assert!(String::from_utf8_lossy(&ran.expect("it runs").stdout).contains("on purpose"));
        let left: Vec<_> =
            fs::read_dir(&empty).expect("the folder").map(|entry| entry.expect("an entry").path()).collect();
        assert!(left.is_empty(), "{left:?}");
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
