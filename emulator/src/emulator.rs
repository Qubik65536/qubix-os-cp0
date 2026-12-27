//! The emulator window: the device skin with its display and keyboard, and the state behind it.
//! The side panel is in panel.rs.

use std::collections::{HashMap, HashSet, VecDeque};
use std::fs::{self, File};
use std::io;
use std::path::{Path, PathBuf};
use std::process::Command;
use std::sync::Arc;
use std::sync::atomic::{AtomicBool, Ordering};
use std::time::{Duration, Instant};

use gpui_kit::prelude::FluentBuilder as _;
use gpui_kit::*;
use image::{Rgba, RgbaImage};

use crate::app_process::{self, AppProcess, Frame, HEIGHT, MAX_SCALE, WIDTH};
use crate::apps::{self, Choice};
use crate::keyboard::{self, Key, KeyAction, KeyState, StickyModifiers};
use crate::palette::{Palette, THEMES};
use crate::panel::{self, CAPS, Entry, Source, charger_lines};

/// How often the framebuffer and the log are polled: about 60 times a second.
const POLL_INTERVAL: Duration = Duration::from_millis(16);
const MAX_ENTRIES: usize = 200;
const MAX_LATENCIES: usize = 40;
/// A frame that comes later is no answer to the last event, but an animation or a timer.
const MAX_LATENCY: Duration = Duration::from_millis(500);
const PANEL_GAP: f32 = 16.0;

/// Zoom levels for standard and for high-density monitors. Each maps a pixel of the display
/// to a whole number of monitor pixels; anything else would blur the frame.
const ZOOM_LEVELS: [(f32, &str); 3] = [(1.0, "1x"), (2.0, "2x"), (3.0, "3x")];
const HIGH_DENSITY_ZOOM_LEVELS: [(f32, &str); 3] = [(1.0, "1x"), (1.5, "1.5x"), (2.0, "2x")];

#[derive(Clone, Copy, PartialEq, Debug)]
pub enum Skin {
    Black,
    Gray,
}

pub fn zoom_levels(scale_factor: f32) -> [(f32, &'static str); 3] {
    if scale_factor >= 2.0 { HIGH_DENSITY_ZOOM_LEVELS } else { ZOOM_LEVELS }
}

/// The nearest zoom that maps a pixel of the display to whole monitor pixels.
fn snap_zoom(zoom: f32, scale_factor: f32) -> f32 {
    (zoom * scale_factor).round().max(1.0) / scale_factor
}

/// The largest render scale that can be enlarged to `pixels` by a whole number.
fn render_scale(pixels: usize) -> usize {
    (1..=MAX_SCALE).rev().find(|scale| pixels.is_multiple_of(*scale)).unwrap_or(1)
}

/// Window points for each unit of the skin images.
fn skin_scale(zoom: f32) -> f32 {
    WIDTH as f32 * zoom / keyboard::DISPLAY.2
}

pub fn window_size(zoom: f32, panel_open: bool) -> Size<Pixels> {
    let scale = skin_scale(zoom);
    let panel = if panel_open { PANEL_GAP + panel::WIDTH_OPEN } else { 0.0 };
    size(px((keyboard::SKIN.0 * scale + panel).ceil()), px((keyboard::SKIN.1 * scale).ceil()))
}

/// A file for a screenshot, with a number when another one has the name already.
fn create_screenshot(directory: &Path, name: &str) -> io::Result<(String, File)> {
    fs::create_dir_all(directory)?;
    let mut number = 1;
    loop {
        let name = if number == 1 { format!("{name}.png") } else { format!("{name}-{number}.png") };
        match File::create_new(directory.join(&name)) {
            Err(error) if error.kind() == io::ErrorKind::AlreadyExists => number += 1,
            created => return created.map(|file| (name, file)),
        }
    }
}

pub struct Emulator {
    pub path: PathBuf,
    /// An installed app that Qubix OS opens at its first start, from QUBIX_OPEN. A restart
    /// shows Home instead.
    open_at_start: Option<String>,
    /// What the panel offers to run: Qubix OS and the built apps.
    pub choices: Vec<Choice>,
    pub app: Option<AppProcess>,
    /// Whether the app before has ended. The next one starts after it, as they share files.
    ending: Option<Arc<AtomicBool>>,
    pub entries: Vec<Entry>,
    /// Name the characters that are typed in the events. Off, they stay out of the memory too.
    pub shows_characters: bool,
    pub frame: Option<Frame>,
    image: Option<Arc<RenderImage>>,
    /// Images of programs before this one, until the window releases them.
    old_images: Vec<Arc<RenderImage>>,
    /// Monitor pixels for each pixel of the display in `image`.
    image_pixels: usize,
    /// The render scale that the app was asked for last.
    requested_scale: usize,
    /// When the last event was sent, until a new frame answers it.
    sent_at: Option<Instant>,
    /// Times from an event to the next frame. They include the poll interval.
    pub latencies: VecDeque<Duration>,

    pub skin: Skin,
    pub zoom: f32,
    /// Show the pixels of the real display instead of rendering at the resolution of the monitor.
    pub device_pixels: bool,
    panel_open: bool,
    pub theme: usize,
    pub battery: u8,
    pub charging: bool,
    /// Signal strength, 0 to 4.
    pub wifi: u8,
    pub cap: usize,
    pub clock: String,
    /// The simulated device starts with the emulator.
    started_at: Instant,

    keys: Vec<Key>,
    modifiers: StickyModifiers,
    /// The modifiers held on the computer's keyboard.
    host_modifiers: StickyModifiers,
    /// The modifiers that the app was told of last.
    sent_modifiers: StickyModifiers,
    /// Keys that are down, with the names they were sent as: by index for the mouse, by key for
    /// the keyboard of the host. A key that both hold has the same name in both, so that the app
    /// hears one press and one release.
    pressed_by_mouse: HashMap<usize, String>,
    pressed_by_host: HashMap<String, String>,

    pub skin_images: [Arc<Image>; 2],
    focus: FocusHandle,
    _polling: Task<()>,
}

impl Emulator {
    pub fn new(path: PathBuf, panel_open: bool, window: &mut Window, cx: &mut Context<Self>) -> Self {
        let polling = cx.spawn_in(window, async move |emulator, cx| {
            loop {
                cx.background_executor().timer(POLL_INTERVAL).await;
                if emulator.update_in(cx, |emulator, window, cx| emulator.poll(window, cx)).is_err() {
                    break;
                }
            }
        });
        let svg = |bytes: &'static [u8]| Arc::new(Image::from_bytes(ImageFormat::Svg, bytes.to_vec()));
        let mut emulator = Self {
            path,
            open_at_start: std::env::var("QUBIX_OPEN").ok(),
            choices: Vec::new(),
            app: None,
            ending: None,
            entries: Vec::new(),
            shows_characters: false,
            frame: None,
            image: None,
            old_images: Vec::new(),
            image_pixels: 0,
            requested_scale: 1,
            sent_at: None,
            latencies: VecDeque::new(),
            skin: Skin::Black,
            device_pixels: false,
            zoom: if window.scale_factor() >= 2.0 { 1.5 } else { 2.0 },
            panel_open,
            theme: 0,
            battery: 82,
            charging: false,
            wifi: 3,
            cap: 0,
            clock: String::new(),
            started_at: Instant::now(),
            keys: keyboard::keys(),
            modifiers: StickyModifiers::default(),
            host_modifiers: StickyModifiers::default(),
            sent_modifiers: StickyModifiers::default(),
            pressed_by_mouse: HashMap::new(),
            pressed_by_host: HashMap::new(),
            skin_images: [svg(include_bytes!("../assets/black.svg")), svg(include_bytes!("../assets/gray.svg"))],
            focus: cx.focus_handle(),
            _polling: polling,
        };
        cx.on_app_quit(|emulator, _| {
            emulator.app = None;
            app_process::wait_for_ends();
            async {}
        })
        .detach();
        cx.observe_window_activation(window, |emulator, window, cx| {
            // What comes up in another window never gets here.
            if !window.is_window_active() {
                emulator.release_keys(cx);
                emulator.release_host_keys(cx);
            }
        })
        .detach();
        emulator.restart(cx);
        emulator
    }

    pub fn window_size(&self) -> Size<Pixels> {
        window_size(self.zoom, self.panel_open)
    }

    fn skin_scale(&self) -> f32 {
        skin_scale(self.zoom)
    }

    // App process

    /// Adds a line to the event stream.
    fn log(&mut self, source: Source, text: impl Into<SharedString>) {
        let time = chrono::Local::now().format("%H:%M:%S").to_string().into();
        self.entries.push(Entry { time, source, text: text.into() });
        let excess = self.entries.len().saturating_sub(MAX_ENTRIES);
        self.entries.drain(..excess);
    }

    pub fn send(&mut self, event: &str) {
        if let Some(app) = &mut self.app {
            app.send(event);
            // Restarts with every event: one that changes nothing gets no frame as an answer.
            self.sent_at = Some(Instant::now());
        }
    }

    /// Sends a change of the device state and logs it.
    pub fn send_state(&mut self, event: &str) {
        self.send(event);
        self.log(Source::State, event.to_string());
    }

    pub fn send_key(&mut self, name: &str, state: KeyState) {
        if let Some(app) = &mut self.app {
            app.send_key(name, state);
            self.sent_at = Some(Instant::now());
        }
        // Repeats would fill the log.
        let arrow = match state {
            KeyState::Down => "↓",
            KeyState::Up => "↑",
            KeyState::Repeat => return,
        };
        let name = if self.shows_characters { name } else { keyboard::without_character(name) };
        self.log(Source::Key, format!("{arrow} {name}"));
    }

    /// Names the typed characters in the events from now on, or takes them out again.
    pub fn show_characters(&mut self, on: bool) {
        self.shows_characters = on;
        if on {
            return;
        }
        for entry in self.entries.iter_mut().filter(|entry| entry.source == Source::Key) {
            if let Some((arrow, name)) = entry.text.split_once(' ') {
                entry.text = format!("{arrow} {}", keyboard::without_character(name)).into();
            }
        }
    }

    /// Tells the app which modifiers are down: those clicked and those held on the computer.
    fn send_modifiers(&mut self) {
        let down = self.modifiers.with(self.host_modifiers);
        if down == self.sent_modifiers {
            return;
        }
        self.sent_modifiers = down;
        if let Some(app) = &mut self.app {
            app.send(&keyboard::modifiers_line(down));
        }
    }

    pub fn set_battery(&mut self, percent: u8, cx: &mut Context<Self>) {
        if percent != self.battery {
            self.battery = percent;
            self.send_state(&format!("battery {percent}"));
            cx.notify();
        }
    }

    /// Runs another app instead, with the same device state.
    pub fn switch_to(&mut self, path: PathBuf, cx: &mut Context<Self>) {
        self.path = path;
        // What was typed in one app isn't for those who look at the next one.
        self.entries.clear();
        self.restart(cx);
    }

    /// Starts or restarts the app. One that runs is asked to end first, and may take a moment to
    /// save. Looks again for built apps.
    pub fn restart(&mut self, cx: &mut Context<Self>) {
        self.choices = apps::find(app_process::find_system());
        let has_exited = self.has_quit();
        // What is on the screen is of the program before. It isn't shown or saved under the name of the next one, which may
        // take a moment to start, or never does.
        self.frame = None;
        self.image_pixels = 0;
        self.old_images.extend(self.image.take());
        if let Some(app) = self.app.take() {
            self.pressed_by_mouse.clear();
            self.pressed_by_host.clear();
            if !has_exited {
                self.ending = Some(app.end_flag());
                self.log(Source::Emulator, "Asked the app to end.");
            }
        }
        if self.ending.is_none() {
            self.start(cx);
        }
        cx.notify();
    }

    /// Whether the app is being asked to end, before the next one starts.
    pub fn is_ending(&self) -> bool {
        self.ending.is_some()
    }

    /// Starts the app and sends it the state of the device.
    fn start(&mut self, cx: &mut Context<Self>) {
        let mut command = Command::new(&self.path);
        #[cfg(test)]
        app_process::without_own_files(&mut command);
        command.env_remove("QUBIX_OPEN");
        if let Some(name) = self.open_at_start.take() {
            command.env("QUBIX_OPEN", name);
        }
        match AppProcess::spawn_command(command) {
            Ok(app) => {
                self.app = Some(app);
                self.log(Source::Emulator, "Started the app.");
            }
            Err(error) => self.log(Source::Emulator, format!("{} can't start: {error:#}.", self.path.display())),
        }
        self.clock.clear();
        // The charger goes first, or a low charge would look like an empty battery for a moment.
        for event in charger_lines(self.charging) {
            self.send(event);
        }
        for event in [
            format!("theme {}", THEMES[self.theme]),
            format!("battery {}", self.battery),
            format!("wifi {}", self.wifi),
            format!("cap {}", CAPS[self.cap]),
            format!("scale {}", self.requested_scale),
        ] {
            self.send(&event);
        }
        self.sent_modifiers = StickyModifiers::default();
        self.send_modifiers();
        // This app has heard of no key. One that went down while it wasn't there has to go down again.
        self.pressed_by_mouse.clear();
        self.pressed_by_host.clear();
        cx.notify();
    }

    /// Runs at every poll: follows the monitor, sends the time, and shows new frames.
    fn poll(&mut self, window: &mut Window, cx: &mut Context<Self>) {
        for image in self.old_images.drain(..) {
            let _ = window.drop_image(image);
        }
        if self.ending.as_ref().is_some_and(|has_ended| has_ended.load(Ordering::SeqCst)) {
            self.ending = None;
            self.start(cx);
        }
        // The window may have moved to a monitor with another pixel density.
        let zoom = snap_zoom(self.zoom, window.scale_factor());
        if zoom != self.zoom {
            self.zoom = zoom;
            window.resize(self.window_size());
            cx.notify();
        }
        let now = chrono::Local::now();
        let clock = now.format("%H:%M").to_string();
        if clock != self.clock {
            self.send(&format!("clock {clock}"));
            self.send(&now.format("date %Y-%m-%d").to_string());
            self.send(&format!("uptime {}", self.started_at.elapsed().as_secs() / 60));
            self.clock = clock;
        }
        let pixels = (self.zoom * window.scale_factor()).round() as usize;
        let scale = if self.device_pixels { 1 } else { render_scale(pixels) };
        if scale != self.requested_scale {
            self.requested_scale = scale;
            self.send(&format!("scale {scale}"));
        }

        let Some(app) = &mut self.app else {
            return;
        };
        let lines = app.read_log();
        let frame = app.read_frame();
        if !lines.is_empty() {
            for line in lines {
                self.log(Source::App, line);
            }
            cx.notify();
        }
        let is_new = frame.is_some() && frame != self.frame;
        if is_new {
            self.frame = frame;
            if let Some(latency) = self.sent_at.take().map(|sent_at| sent_at.elapsed())
                && latency < MAX_LATENCY
            {
                self.latencies.push_back(latency);
                let excess = self.latencies.len().saturating_sub(MAX_LATENCIES);
                self.latencies.drain(..excess);
            }
        }
        if is_new || pixels != self.image_pixels {
            self.update_image(pixels, window);
            cx.notify();
        }
    }

    /// Enlarges the frame to monitor pixels by a whole number, so that the GPU doesn't have to
    /// scale it, which would blur it.
    fn update_image(&mut self, pixels: usize, window: &mut Window) {
        // After a change of the zoom, the first frames may still have the old scale.
        let Some(frame) = self.frame.as_ref().filter(|frame| pixels.is_multiple_of(frame.scale)) else {
            return;
        };
        let factor = (pixels / frame.scale) as u32;
        let (width, height) = ((WIDTH * pixels) as u32, (HEIGHT * pixels) as u32);
        let bitmap = RgbaImage::from_fn(width, height, |x, y| {
            let [red, green, blue] = frame.rgb((x / factor) as usize, (y / factor) as usize);
            Rgba([blue, green, red, 255]) // GPUI expects BGRA
        });
        let image = Arc::new(RenderImage::new(vec![image::Frame::new(bitmap)]));
        if let Some(previous) = self.image.replace(image) {
            let _ = window.drop_image(previous);
        }
        self.image_pixels = pixels;
    }

    pub fn save_screenshot(&mut self, cx: &mut Context<Self>) {
        let Some(frame) = &self.frame else {
            self.log(Source::Emulator, "There is no picture to save.");
            cx.notify();
            return;
        };
        let screenshot = RgbaImage::from_fn(frame.width() as u32, frame.height() as u32, |x, y| {
            let [red, green, blue] = frame.rgb(x as usize, y as usize);
            Rgba([red, green, blue, 255])
        });
        let name = chrono::Local::now().format("qubix-%Y-%m-%d-%H%M%S").to_string();
        let directory = std::env::home_dir().unwrap_or_default().join("Pictures");
        let saved = create_screenshot(&directory, &name).map_err(anyhow::Error::from).and_then(|(name, mut file)| {
            screenshot.write_to(&mut file, image::ImageFormat::Png)?;
            Ok(name)
        });
        match saved {
            Ok(name) => self.log(Source::Emulator, format!("Saved Pictures/{name}.")),
            Err(error) => self.log(Source::Emulator, format!("The screenshot isn't saved: {error}.")),
        }
        cx.notify();
    }

    // Keyboard

    /// The names of the keys that are down, whoever holds them.
    fn held_names(&self) -> impl Iterator<Item = &String> {
        self.pressed_by_mouse.values().chain(self.pressed_by_host.values())
    }

    /// Tells the app that a key goes down, unless the mouse or the other keyboard holds it already. Returns the name that
    /// the app knows it by, which can have other modifiers.
    fn hold(&mut self, name: String) -> String {
        let key = |name: &str| keyboard::without_modifiers(name).to_lowercase();
        if let Some(held) = self.held_names().find(|held| key(held) == key(&name)) {
            return held.clone();
        }
        self.send_key(&name, KeyState::Down);
        name
    }

    /// Tells the app that a key comes up, unless something else still holds it.
    fn let_go(&mut self, name: &str) {
        if !self.held_names().any(|held| held == name) {
            self.send_key(name, KeyState::Up);
        }
    }

    fn press_key(&mut self, index: usize, cx: &mut Context<Self>) {
        // The mouse holds one key at a time, so the one before has come up, even if nobody said so.
        self.release_keys(cx);
        match self.keys[index].action {
            KeyAction::Modify(modifier) => self.modifiers.toggle(modifier),
            action => {
                if let Some(name) = keyboard::key_name(action, self.modifiers.with(self.host_modifiers)) {
                    let name = self.hold(name);
                    self.pressed_by_mouse.insert(index, name);
                }
                self.modifiers = StickyModifiers::default();
            }
        }
        self.send_modifiers();
        cx.notify();
    }

    /// Releases every key that the mouse pressed, wherever the pointer is now.
    fn release_keys(&mut self, cx: &mut Context<Self>) {
        let names: Vec<String> = self.pressed_by_mouse.drain().map(|(_, name)| name).collect();
        for name in names {
            self.let_go(&name);
            cx.notify();
        }
    }

    /// Releases every key held on the computer.
    fn release_host_keys(&mut self, cx: &mut Context<Self>) {
        let names: HashSet<String> = self.pressed_by_host.drain().map(|(_, name)| name).collect();
        for name in names {
            self.let_go(&name);
        }
        self.host_modifiers = StickyModifiers::default();
        self.send_modifiers();
        cx.notify();
    }

    /// Whether the program has ended, such as an app after Esc on its first screen.
    pub fn has_quit(&self) -> bool {
        self.app.as_ref().is_some_and(|app| app.running_pid().is_none())
    }

    /// Whether the program that was chosen couldn't start.
    fn has_failed(&self) -> bool {
        self.app.is_none() && !self.is_ending()
    }

    fn on_key_down(&mut self, event: &KeyDownEvent, window: &mut Window, cx: &mut Context<Self>) {
        let stroke = &event.keystroke;
        let modifiers = stroke.modifiers;
        if modifiers.secondary(cx) && stroke.key == "." {
            self.toggle_panel(window, cx);
            return;
        }
        if modifiers.platform {
            return;
        }
        // A held key repeats under the name it went down with. The app hears no repeat of a key that it doesn't know to be
        // down, such as one that is held since the app before.
        if event.is_held {
            if let Some(name) = self.pressed_by_host.get(&stroke.key).cloned() {
                self.send_key(&name, KeyState::Repeat);
            }
            cx.stop_propagation();
            return;
        }
        if self.has_quit() || self.has_failed() {
            // The display says that a key starts the program again.
            self.restart(cx);
            cx.stop_propagation();
            return;
        }
        // A new press says that the last one of this key has ended.
        if let Some(name) = self.pressed_by_host.remove(&stroke.key) {
            self.let_go(&name);
        }
        let typed = stroke.key_char.as_deref();
        let host = StickyModifiers {
            shift: modifiers.shift,
            ctrl: modifiers.control,
            alt: modifiers.alt,
            ..StickyModifiers::default()
        };
        if let Some(name) = keyboard::from_both(&self.keys, &stroke.key, typed, host, self.modifiers) {
            let name = self.hold(name);
            self.pressed_by_host.insert(stroke.key.clone(), name);
            // A clicked modifier is for one key, whichever keyboard that is on.
            self.modifiers = StickyModifiers::default();
            self.send_modifiers();
            cx.stop_propagation();
            cx.notify();
        }
    }

    fn on_key_up(&mut self, event: &KeyUpEvent, _: &mut Window, cx: &mut Context<Self>) {
        let key = &event.keystroke.key;
        let is_character = |key: &str| key.chars().count() == 1;
        // The computer names a key after its character. When Shift comes up first, the key that went down as ! comes up as 1,
        // or as another one on another keyboard. So a character that nobody holds ends all that Shift can change.
        let released: Vec<String> = if self.pressed_by_host.contains_key(key) {
            vec![key.clone()]
        } else if is_character(key) {
            let changes = |key: &&String| is_character(key) && !key.chars().all(char::is_alphabetic);
            self.pressed_by_host.keys().filter(changes).cloned().collect()
        } else {
            vec![]
        };
        for key in released {
            if let Some(name) = self.pressed_by_host.remove(&key) {
                self.let_go(&name);
                cx.notify();
            }
        }
    }

    fn on_modifiers_changed(&mut self, event: &ModifiersChangedEvent, _: &mut Window, cx: &mut Context<Self>) {
        // macOS doesn't say which keys come up while Command is down.
        if event.modifiers.platform {
            self.release_host_keys(cx);
        }
        // Without Fn: that of a computer has other keys on its layer.
        self.host_modifiers = StickyModifiers {
            shift: event.modifiers.shift,
            ctrl: event.modifiers.control,
            alt: event.modifiers.alt,
            ..StickyModifiers::default()
        };
        self.send_modifiers();
    }

    // Rendering

    fn toggle_panel(&mut self, window: &mut Window, cx: &mut Context<Self>) {
        self.panel_open = !self.panel_open;
        window.resize(self.window_size());
        cx.notify();
    }

    fn render_key(&self, index: usize, pressed: bool, cx: &mut Context<Self>) -> impl IntoElement + use<> {
        let key = self.keys[index];
        let scale = self.skin_scale();
        let is_latched = matches!(key.action, KeyAction::Modify(modifier) if self.modifiers.has(modifier));
        let (top, bottom, edge) = match self.skin {
            Skin::Black => (0x1B1D20, 0x0C0D0E, 0x3A3D42),
            Skin::Gray => (0x2A2B2D, 0x18191A, 0x47494C),
        };
        let highlight = Palette::of_theme(0).highlight;
        let travel = if pressed { 1.5 * scale } else { 0.0 };
        div()
            .id(("key", index))
            .absolute()
            .left(px((key.x - key.width / 2.0) * scale))
            .top(px((key.y - key.height / 2.0) * scale + travel))
            .w(px(key.width * scale))
            .h(px(key.height * scale))
            .rounded_full()
            .border_1()
            .border_color(if is_latched { highlight } else { rgb(edge) })
            .bg(linear_gradient(180.0, linear_color_stop(rgb(top), 0.0), linear_color_stop(rgb(bottom), 1.0)))
            .when(pressed, |this| this.bg(highlight))
            .cursor_pointer()
            .on_mouse_down(
                MouseButton::Left,
                cx.listener(move |emulator, _, _, cx| {
                    cx.stop_propagation();
                    emulator.press_key(index, cx);
                }),
            )
    }

    /// Covers the display when no program runs: one that has quit would look frozen.
    fn render_quit(&self, left: f32, top: f32) -> impl IntoElement + use<> {
        let palette = Palette::of_theme(self.theme);
        let name = self.path.file_stem().unwrap_or_default().to_string_lossy().into_owned();
        let (what, next) = if self.has_failed() {
            (format!("{name} can't start."), "Press a key to try again.")
        } else {
            (format!("{name} has quit."), "Press a key to start it again.")
        };
        div()
            .id("quit")
            .debug_selector(|| "quit".into())
            .absolute()
            .left(px(left.round()))
            .top(px(top.round()))
            .w(px(WIDTH as f32 * self.zoom))
            .h(px(HEIGHT as f32 * self.zoom))
            .flex()
            .flex_col()
            .items_center()
            .justify_center()
            .gap_2()
            .bg(palette.background.opacity(0.85))
            .font_family(panel::FONT)
            .text_size(px(8.0 * self.zoom))
            .child(div().text_color(palette.name).child(what))
            .child(div().text_color(palette.text).child(next))
    }

    fn render_skin(&self, cx: &mut Context<Self>) -> impl IntoElement + use<> {
        let scale = self.skin_scale();
        let (left, top, ..) = keyboard::DISPLAY;
        let pressed: HashSet<usize> = (self.pressed_by_mouse.keys().copied())
            .chain(self.pressed_by_host.values().filter_map(|name| keyboard::find(&self.keys, name)))
            .collect();
        let keys: Vec<_> =
            (0..self.keys.len()).map(|index| self.render_key(index, pressed.contains(&index), cx)).collect();
        div()
            .id("skin")
            .relative()
            .flex_none()
            .w(px(keyboard::SKIN.0 * scale))
            .h(px(keyboard::SKIN.1 * scale))
            .child(img(self.skin_images[self.skin as usize].clone()).absolute().size_full())
            .children(self.image.clone().map(|image| {
                img(image)
                    .absolute()
                    .left(px((left * scale).round()))
                    .top(px((top * scale).round()))
                    .w(px(WIDTH as f32 * self.zoom))
                    .h(px(HEIGHT as f32 * self.zoom))
            }))
            .when(self.has_quit() || self.has_failed(), |this| this.child(self.render_quit(left * scale, top * scale)))
            .children(keys)
            .on_mouse_down(MouseButton::Left, |_, window, _| window.start_window_move())
            .on_mouse_down(MouseButton::Right, cx.listener(|emulator, _, window, cx| emulator.toggle_panel(window, cx)))
    }
}

impl Focusable for Emulator {
    fn focus_handle(&self, _: &App) -> FocusHandle {
        self.focus.clone()
    }
}

impl Render for Emulator {
    fn render(&mut self, window: &mut Window, cx: &mut Context<Self>) -> impl IntoElement {
        // Keystrokes always go to the device, also after a click in the panel.
        if !self.focus.is_focused(window) {
            self.focus.focus(window, cx);
        }
        div()
            .id("emulator")
            .track_focus(&self.focus)
            .size_full()
            .flex()
            .gap(px(PANEL_GAP))
            .on_key_down(cx.listener(Self::on_key_down))
            .on_key_up(cx.listener(Self::on_key_up))
            .on_modifiers_changed(cx.listener(Self::on_modifiers_changed))
            // Before anything in the window can stop the event, and also when the pointer has left the window.
            .capture_any_mouse_up(cx.listener(|emulator, event: &MouseUpEvent, _, cx| {
                if event.button == MouseButton::Left {
                    emulator.release_keys(cx);
                }
            }))
            .on_mouse_up_out(MouseButton::Left, cx.listener(|emulator, _, _, cx| emulator.release_keys(cx)))
            .child(self.render_skin(cx))
            .when(self.panel_open, |this| this.child(self.render_panel(window, cx)))
    }
}

#[cfg(test)]
mod tests {
    // No glob import: it would replace the standard `test` attribute with GPUI's.
    use super::{Emulator, KeyAction, Skin, keyboard};
    use crate::app_process::find_system;
    use crate::test_files;
    use gpui_kit::{
        Entity, KeyDownEvent, KeyUpEvent, Keystroke, Modifiers, MouseButton, Pixels, Point, TestAppContext,
        VisualTestContext, point, px,
    };

    /// The emulator in a headless window.
    fn open(cx: &mut TestAppContext) -> (Entity<Emulator>, &mut VisualTestContext) {
        cx.update(gpui_kit::init);
        let path = find_system().expect("build the system first: run `zig build` in the folder above");
        cx.add_window_view(|window, cx| Emulator::new(path, true, window, cx))
    }

    fn centre_of(emulator: &Entity<Emulator>, name: &str, cx: &mut VisualTestContext) -> Point<Pixels> {
        emulator.read_with(cx, |emulator, _| {
            let key = emulator.keys[keyboard::find(&emulator.keys, name).expect("the key exists")];
            point(px(key.x * emulator.skin_scale()), px(key.y * emulator.skin_scale()))
        })
    }

    #[test]
    fn every_zoom_level_maps_to_whole_pixels() {
        for display in [1.0, 2.0, 3.0] {
            for (size, name) in super::zoom_levels(display) {
                let pixels = super::snap_zoom(size, display) * display;
                assert_eq!(pixels, pixels.round(), "{name} on {display}");
            }
        }
        assert_eq!(super::snap_zoom(1.5, 1.0), 2.0);
        assert_eq!(super::snap_zoom(1.5, 2.0), 1.5);
    }

    #[test]
    fn the_render_scale_divides_the_pixels() {
        for (pixels, scale) in [(1, 1), (2, 2), (3, 3), (4, 4), (5, 1), (6, 3), (8, 4)] {
            assert_eq!(super::render_scale(pixels), scale);
        }
    }

    #[gpui_kit::test]
    fn host_keys_press_the_key_on_the_skin(cx: &mut TestAppContext) {
        let (emulator, cx) = open(cx);
        let stroke = Keystroke::parse("f").expect("a key");
        cx.simulate_event(KeyDownEvent { keystroke: stroke.clone(), is_held: false, prefer_character_input: false });
        emulator.read_with(cx, |emulator, _| assert_eq!(emulator.pressed_by_host["f"], "f"));
        cx.simulate_event(KeyUpEvent { keystroke: stroke });
        emulator.read_with(cx, |emulator, _| assert!(emulator.pressed_by_host.is_empty()));
    }

    #[gpui_kit::test]
    fn a_held_host_key_repeats_under_its_name(cx: &mut TestAppContext) {
        let (emulator, cx) = open(cx);
        let stroke = Keystroke::parse("shift-a").expect("a key");
        cx.simulate_event(KeyDownEvent { keystroke: stroke.clone(), is_held: false, prefer_character_input: false });
        cx.simulate_event(KeyDownEvent { keystroke: stroke.clone(), is_held: true, prefer_character_input: false });
        emulator.read_with(cx, |emulator, _| assert_eq!(emulator.pressed_by_host["a"], "shift+a"));
        cx.simulate_event(KeyUpEvent { keystroke: stroke });
        emulator.read_with(cx, |emulator, _| assert!(emulator.pressed_by_host.is_empty()));
    }

    #[gpui_kit::test]
    fn tab_and_escape_reach_the_device(cx: &mut TestAppContext) {
        let (emulator, cx) = open(cx);
        for (key, name) in [("tab", "tab"), ("escape", "esc"), ("enter", "enter")] {
            let keystroke = Keystroke::parse(key).expect("a key");
            cx.simulate_event(KeyDownEvent { keystroke, is_held: false, prefer_character_input: false });
            emulator.read_with(cx, |emulator, _| assert_eq!(emulator.pressed_by_host[key], name));
        }
    }

    #[gpui_kit::test]
    fn the_mouse_releases_a_key_anywhere(cx: &mut TestAppContext) {
        let (emulator, cx) = open(cx);
        let place = centre_of(&emulator, "enter", cx);
        cx.simulate_mouse_down(place, MouseButton::Left, Modifiers::default());
        emulator
            .read_with(cx, |emulator, _| assert_eq!(emulator.pressed_by_mouse.values().collect::<Vec<_>>(), ["enter"]));
        cx.simulate_mouse_up(point(px(5.0), px(300.0)), MouseButton::Left, Modifiers::default());
        emulator.read_with(cx, |emulator, _| assert!(emulator.pressed_by_mouse.is_empty()));
    }

    /// The emulator with a program that writes down what it hears.
    #[cfg(unix)]
    fn open_listener<'a>(
        name: &str,
        cx: &'a mut TestAppContext,
    ) -> (Entity<Emulator>, std::path::PathBuf, &'a mut VisualTestContext) {
        use std::os::unix::fs::PermissionsExt;
        cx.update(gpui_kit::init);
        let folder = test_files::folder(name);
        let program = folder.join("app.sh");
        std::fs::write(&program, "#!/bin/sh\nexec cat >> \"${0%.sh}.heard\"\n").expect("a program");
        std::fs::set_permissions(&program, std::fs::Permissions::from_mode(0o755)).expect("it can run");
        let (emulator, cx) = cx.add_window_view(|window, cx| Emulator::new(program, true, window, cx));
        cx.update(|window, _| window.activate_window());
        cx.run_until_parked();
        (emulator, folder.join("app.heard"), cx)
    }

    /// Whether the program has heard exactly these events of keys. A last line tells when it has heard all.
    #[cfg(unix)]
    fn assert_heard(emulator: &Entity<Emulator>, heard: &std::path::Path, wanted: &[&str], cx: &mut VisualTestContext) {
        use std::sync::atomic::{AtomicUsize, Ordering};
        static COUNT: AtomicUsize = AtomicUsize::new(0);
        let end = format!("end {}", COUNT.fetch_add(1, Ordering::Relaxed));
        emulator.update(cx, |emulator, _| emulator.send(&end));
        let mut text = String::new();
        for _ in 0..500 {
            text = std::fs::read_to_string(heard).unwrap_or_default();
            if text.contains(&format!("{end}\n")) {
                break;
            }
            std::thread::sleep(std::time::Duration::from_millis(10));
        }
        let keys: Vec<&str> = text.lines().filter_map(|line| line.strip_prefix("key ")).collect();
        assert_eq!(keys, wanted);
    }

    #[cfg(unix)]
    fn host_event(name: &'static str, is_held: bool, cx: &mut VisualTestContext) {
        let keystroke = Keystroke::parse(name).expect("a key");
        cx.simulate_event(KeyDownEvent { keystroke, is_held, prefer_character_input: false });
    }

    #[cfg(unix)]
    fn host_release(name: &'static str, cx: &mut VisualTestContext) {
        cx.simulate_event(KeyUpEvent { keystroke: Keystroke::parse(name).expect("a key") });
    }

    #[cfg(unix)]
    #[gpui_kit::test]
    fn the_mouse_releases_a_key_outside_the_window_and_when_the_window_loses_the_keyboard(cx: &mut TestAppContext) {
        let (emulator, heard, cx) = open_listener("mouse-release", cx);
        let place = centre_of(&emulator, "enter", cx);
        let outside = point(px(-5.0), px(-20.0));
        cx.simulate_mouse_down(place, MouseButton::Left, Modifiers::default());
        // Another button changes nothing.
        cx.simulate_mouse_up(outside, MouseButton::Right, Modifiers::default());
        assert_heard(&emulator, &heard, &["down enter"], cx);
        cx.simulate_mouse_up(outside, MouseButton::Left, Modifiers::default());
        assert_heard(&emulator, &heard, &["down enter", "up enter"], cx);
        // Over the panel too.
        let button = cx.debug_bounds("Charging").expect("the button is in the panel");
        cx.simulate_mouse_down(place, MouseButton::Left, Modifiers::default());
        cx.simulate_mouse_up(button.center(), MouseButton::Left, Modifiers::default());
        let twice = ["down enter", "up enter", "down enter", "up enter"];
        assert_heard(&emulator, &heard, &twice, cx);
        cx.simulate_mouse_down(place, MouseButton::Left, Modifiers::default());
        cx.deactivate_window();
        let thrice = [&twice[..], &twice[..2]].concat();
        assert_heard(&emulator, &heard, &thrice, cx);
        cx.simulate_mouse_up(outside, MouseButton::Left, Modifiers::default());
        assert_heard(&emulator, &heard, &thrice, cx);
    }

    #[cfg(unix)]
    #[gpui_kit::test]
    fn a_key_with_two_holders_goes_down_with_the_first_and_up_with_the_last(cx: &mut TestAppContext) {
        let (emulator, heard, cx) = open_listener("two-holders", cx);
        let place = centre_of(&emulator, "a", cx);
        host_event("a", false, cx);
        cx.simulate_mouse_down(place, MouseButton::Left, Modifiers::default());
        cx.simulate_mouse_up(place, MouseButton::Left, Modifiers::default());
        host_event("a", true, cx);
        assert_heard(&emulator, &heard, &["down a", "repeat a"], cx);
        host_release("a", cx);
        let mut wanted = vec!["down a", "repeat a", "up a"];
        assert_heard(&emulator, &heard, &wanted, cx);
        // The other way round, and with a modifier that only one of them has.
        cx.simulate_mouse_down(place, MouseButton::Left, Modifiers::default());
        host_event("shift-a", false, cx);
        host_event("shift-a", true, cx);
        cx.simulate_mouse_up(place, MouseButton::Left, Modifiers::default());
        wanted.extend(["down a", "repeat a"]);
        assert_heard(&emulator, &heard, &wanted, cx);
        host_release("a", cx);
        wanted.push("up a");
        assert_heard(&emulator, &heard, &wanted, cx);
        // Both let go at once.
        host_event("a", false, cx);
        cx.simulate_mouse_down(place, MouseButton::Left, Modifiers::default());
        cx.deactivate_window();
        wanted.extend(["down a", "up a"]);
        assert_heard(&emulator, &heard, &wanted, cx);
    }

    #[cfg(unix)]
    #[gpui_kit::test]
    fn a_host_key_comes_up_when_shift_or_command_hides_its_release(cx: &mut TestAppContext) {
        let (emulator, heard, cx) = open_listener("hidden-release", cx);
        // Shift came up before the 1. The A stays.
        host_event("a", false, cx);
        host_event("!", false, cx);
        host_release("1", cx);
        let mut wanted = vec!["down a", "down !", "up !"];
        assert_heard(&emulator, &heard, &wanted, cx);
        cx.simulate_modifiers_change(Modifiers::command());
        wanted.push("up a");
        assert_heard(&emulator, &heard, &wanted, cx);
        host_event("a", false, cx);
        host_event("a", false, cx);
        host_release("a", cx);
        wanted.extend(["down a", "up a", "down a", "up a"]);
        assert_heard(&emulator, &heard, &wanted, cx);
    }

    #[cfg(unix)]
    #[gpui_kit::test]
    fn the_next_program_hears_nothing_of_a_key_that_is_held_since_the_last_one(cx: &mut TestAppContext) {
        let (emulator, heard, cx) = open_listener("held-over", cx);
        host_event("a", false, cx);
        assert_heard(&emulator, &heard, &["down a"], cx);
        emulator.update(cx, |emulator, cx| emulator.restart(cx));
        // It goes down while no program runs too.
        host_event("b", false, cx);
        eventually(&emulator, cx, "the next one starts", |emulator| emulator.app.is_some());
        std::fs::remove_file(&heard).expect("the lines");
        emulator.update(cx, |emulator, cx| {
            emulator.app = None;
            emulator.restart(cx);
        });
        for name in ["a", "b"] {
            host_event(name, true, cx);
        }
        let place = centre_of(&emulator, "b", cx);
        cx.simulate_mouse_down(place, MouseButton::Left, Modifiers::default());
        for name in ["a", "b"] {
            host_release(name, cx);
        }
        assert_heard(&emulator, &heard, &["down b"], cx);
        cx.simulate_mouse_up(place, MouseButton::Left, Modifiers::default());
        assert_heard(&emulator, &heard, &["down b", "up b"], cx);
    }

    #[gpui_kit::test]
    fn the_panel_changes_the_state(cx: &mut TestAppContext) {
        let (emulator, cx) = open(cx);
        for name in ["Gray", "Orange", "LoRa", "battery-25"] {
            let button = cx.debug_bounds(name).expect("the button is in the panel");
            cx.simulate_click(button.center(), Modifiers::default());
        }
        emulator.read_with(cx, |emulator, _| {
            assert!(emulator.skin == Skin::Gray);
            assert_eq!((super::THEMES[emulator.theme], super::CAPS[emulator.cap]), ("orange", "lora"));
            assert_eq!(emulator.battery, 25);
        });
    }

    #[cfg(unix)]
    #[gpui_kit::test]
    fn an_app_hears_of_the_charger_and_the_current(cx: &mut TestAppContext) {
        use std::os::unix::fs::PermissionsExt;
        cx.update(gpui_kit::init);
        let folder = test_files::folder("charger");
        let program = folder.join("app.sh");
        std::fs::write(&program, "#!/bin/sh\nexec cat > \"${0%.sh}.heard\"\n").expect("a program");
        std::fs::set_permissions(&program, std::fs::Permissions::from_mode(0o755)).expect("it can run");
        // What the program has heard of the charger and the key, as soon as it is all of this.
        let hears = |wanted: &[&str]| {
            let mut heard = Vec::new();
            for _ in 0..500 {
                let text = std::fs::read_to_string(folder.join("app.heard")).unwrap_or_default();
                let is_wanted = |line: &&str| ["charging", "plugged", "key"].iter().any(|kind| line.starts_with(kind));
                heard = text.lines().filter(is_wanted).map(str::to_string).collect();
                if heard.len() >= wanted.len() {
                    break;
                }
                std::thread::sleep(std::time::Duration::from_millis(10));
            }
            assert_eq!(heard, wanted);
        };
        let (emulator, cx) = cx.add_window_view(|window, cx| Emulator::new(program.clone(), true, window, cx));
        let mut wanted = vec!["charging off", "plugged off"];
        hears(&wanted);
        for lines in [["plugged on", "charging on"], ["charging off", "plugged off"], ["plugged on", "charging on"]] {
            let button = cx.debug_bounds("Charging").expect("the button is in the panel");
            cx.simulate_click(button.center(), Modifiers::default());
            emulator.update(cx, |emulator, _| emulator.send_key("x", super::KeyState::Down));
            wanted.extend(lines);
            wanted.push("key down x");
            hears(&wanted);
        }
        // The next app starts with the same state.
        std::fs::remove_file(folder.join("app.heard")).expect("the lines");
        emulator.update(cx, |emulator, cx| {
            emulator.app = None;
            emulator.restart(cx);
        });
        hears(&["plugged on", "charging on"]);
    }

    #[cfg(unix)]
    #[gpui_kit::test]
    fn a_program_that_quits_is_covered_until_a_key(cx: &mut TestAppContext) {
        cx.update(gpui_kit::init);
        let (emulator, cx) = cx.add_window_view(|window, cx| Emulator::new("/usr/bin/true".into(), false, window, cx));
        let mut has_quit = false;
        for _ in 0..200 {
            has_quit = emulator.update(cx, |emulator, cx| {
                emulator.app.as_mut().map(|app| app.read_log());
                cx.notify();
                emulator.has_quit()
            });
            if has_quit {
                break;
            }
            std::thread::sleep(std::time::Duration::from_millis(10));
        }
        assert!(has_quit, "the program ends");
        cx.run_until_parked();
        assert!(cx.debug_bounds("quit").is_some(), "the display says that the program has quit");
        cx.simulate_keystrokes("a");
        let starts = emulator.read_with(cx, |emulator, _| {
            emulator.entries.iter().filter(|entry| entry.text.as_ref() == "Started the app.").count()
        });
        assert_eq!(starts, 2, "a key starts it again");
    }

    #[gpui_kit::test]
    fn the_app_is_told_of_clicked_and_held_modifiers(cx: &mut TestAppContext) {
        let (emulator, cx) = open(cx);
        cx.simulate_modifiers_change(Modifiers::shift());
        emulator.update(cx, |emulator, cx| {
            assert_eq!(keyboard::modifiers_line(emulator.sent_modifiers), "modifiers shift");
            let sym = emulator.keys.iter().position(|key| key.action == KeyAction::Modify(keyboard::Modifier::Sym));
            emulator.press_key(sym.expect("the Sym key"), cx);
            assert_eq!(keyboard::modifiers_line(emulator.sent_modifiers), "modifiers shift sym");
        });
        cx.simulate_modifiers_change(Modifiers::default());
        emulator.update(cx, |emulator, cx| {
            emulator.press_key(keyboard::find(&emulator.keys, "a").expect("the A key"), cx);
            assert_eq!(keyboard::modifiers_line(emulator.sent_modifiers), "modifiers none");
        });
    }

    fn click_modifier(emulator: &Entity<Emulator>, modifier: keyboard::Modifier, cx: &mut VisualTestContext) {
        emulator.update(cx, |emulator, cx| {
            let index = emulator.keys.iter().position(|key| key.action == KeyAction::Modify(modifier));
            emulator.press_key(index.expect("the modifier"), cx);
        });
    }

    fn host_key(name: &'static str, cx: &mut VisualTestContext) -> Keystroke {
        let stroke = Keystroke::parse(name).expect("a key");
        cx.simulate_event(KeyDownEvent { keystroke: stroke.clone(), is_held: false, prefer_character_input: false });
        stroke
    }

    #[gpui_kit::test]
    fn a_clicked_modifier_applies_to_one_host_key(cx: &mut TestAppContext) {
        let (emulator, cx) = open(cx);
        click_modifier(&emulator, keyboard::Modifier::Fn, cx);
        let stroke = host_key("h", cx);
        emulator.read_with(cx, |emulator, _| {
            assert_eq!(emulator.pressed_by_host["h"], "help");
            assert_eq!(keyboard::modifiers_line(emulator.sent_modifiers), "modifiers none");
        });
        // It repeats and comes up as what it went down as.
        cx.simulate_event(KeyDownEvent { keystroke: stroke.clone(), is_held: true, prefer_character_input: false });
        emulator.read_with(cx, |emulator, _| assert_eq!(emulator.pressed_by_host["h"], "help"));
        cx.simulate_event(KeyUpEvent { keystroke: stroke });
        host_key("h", cx);
        emulator.read_with(cx, |emulator, _| {
            let keys: Vec<_> = emulator.entries.iter().filter(|entry| entry.source == super::Source::Key).collect();
            let texts: Vec<&str> = keys.iter().map(|entry| entry.text.as_ref()).collect();
            assert_eq!(texts, ["↓ help", "↑ help", "↓ Character"]);
        });
    }

    #[gpui_kit::test]
    fn a_modifier_of_the_host_applies_to_a_clicked_key(cx: &mut TestAppContext) {
        let (emulator, cx) = open(cx);
        cx.simulate_modifiers_change(Modifiers::shift());
        emulator.update(cx, |emulator, cx| {
            let a = keyboard::find(&emulator.keys, "a").expect("the A key");
            emulator.press_key(a, cx);
            assert_eq!(emulator.pressed_by_mouse[&a], "shift+a");
            // It is still held there.
            assert_eq!(keyboard::modifiers_line(emulator.sent_modifiers), "modifiers shift");
        });
    }

    #[gpui_kit::test]
    fn keys_come_up_when_another_window_gets_the_keyboard(cx: &mut TestAppContext) {
        let (emulator, cx) = open(cx);
        cx.update(|window, _| window.activate_window());
        cx.run_until_parked();
        cx.simulate_modifiers_change(Modifiers::shift());
        host_key("shift-a", cx);
        cx.deactivate_window();
        emulator.read_with(cx, |emulator, _| {
            assert!(emulator.pressed_by_host.is_empty());
            assert_eq!(keyboard::modifiers_line(emulator.sent_modifiers), "modifiers none");
        });
    }

    #[gpui_kit::test]
    fn typed_characters_stay_out_of_the_events_until_they_are_wanted(cx: &mut TestAppContext) {
        let (emulator, cx) = open(cx);
        let keys = |emulator: &Emulator| -> Vec<String> {
            let of_keys = emulator.entries.iter().filter(|entry| entry.source == super::Source::Key);
            of_keys.map(|entry| entry.text.to_string()).collect()
        };
        emulator.update(cx, |emulator, cx| {
            for name in ["shift+s", "enter"] {
                emulator.send_key(name, keyboard::KeyState::Down);
            }
            assert_eq!(keys(emulator), ["↓ Character", "↓ enter"]);
            // What was typed before stays hidden.
            emulator.show_characters(true);
            emulator.send_key("x", keyboard::KeyState::Up);
            assert_eq!(keys(emulator), ["↓ Character", "↓ enter", "↑ x"]);
            emulator.show_characters(false);
            assert_eq!(keys(emulator), ["↓ Character", "↓ enter", "↑ Character"]);
            // Another app starts with an empty list.
            emulator.switch_to(emulator.path.clone(), cx);
            assert!(keys(emulator).is_empty());
        });
    }

    #[test]
    fn a_second_screenshot_of_a_second_gets_a_number() {
        let folder = test_files::folder("shots");
        let names = ["a", "a", "a", "b"].map(|name| super::create_screenshot(&folder, name).expect("a file").0);
        assert_eq!(names, ["a.png", "a-2.png", "a-3.png", "b.png"]);
    }

    /// The next app starts when the one before has saved, and the window goes on meanwhile.
    #[cfg(unix)]
    #[gpui_kit::test]
    fn an_app_ends_before_the_next_one_starts(cx: &mut TestAppContext) {
        use std::os::unix::fs::PermissionsExt;
        cx.update(gpui_kit::init);
        let folder = test_files::folder("switch");
        let script = |name: &str, text: &str| {
            let path = folder.join(name);
            std::fs::write(&path, format!("#!/bin/sh\ncd '{}'\n{text}", folder.display())).expect("a script");
            std::fs::set_permissions(&path, std::fs::Permissions::from_mode(0o700)).expect("it may run");
            path
        };
        let first = script("first", "cat > heard\nsleep 0.3\necho saved > order\n");
        let second = script("second", "echo started >> order\ncat > /dev/null\n");
        let (emulator, cx) = cx.add_window_view(|window, cx| Emulator::new(first, false, window, cx));
        let start = std::time::Instant::now();
        emulator.update(cx, |emulator, cx| {
            emulator.switch_to(second, cx);
            assert!(emulator.is_ending() && emulator.app.is_none());
        });
        assert!(start.elapsed() < std::time::Duration::from_millis(200), "the window waited");
        let mut order = String::new();
        for _ in 0..500 {
            cx.executor().advance_clock(super::POLL_INTERVAL);
            cx.run_until_parked();
            order = std::fs::read_to_string(folder.join("order")).unwrap_or_default();
            if order.contains("started") {
                break;
            }
            std::thread::sleep(std::time::Duration::from_millis(10));
        }
        assert_eq!(order, "saved\nstarted\n");
    }

    /// Polls until this holds, for a while.
    fn eventually(
        emulator: &Entity<Emulator>,
        cx: &mut VisualTestContext,
        what: &str,
        holds: impl Fn(&Emulator) -> bool,
    ) {
        for _ in 0..500 {
            cx.executor().advance_clock(super::POLL_INTERVAL);
            cx.run_until_parked();
            if emulator.read_with(cx, |emulator, _| holds(emulator)) {
                return;
            }
            std::thread::sleep(std::time::Duration::from_millis(10));
        }
        panic!("{what}");
    }

    /// The screen of one program never shows, or is saved, under the name of another.
    #[gpui_kit::test]
    fn a_program_that_cannot_start_shows_no_screen_of_the_one_before(cx: &mut TestAppContext) {
        let (emulator, cx) = open(cx);
        let shows = |emulator: &Emulator| emulator.frame.is_some() && emulator.image.is_some();
        eventually(&emulator, cx, "the system shows", shows);
        let system = emulator.read_with(cx, |emulator, _| emulator.path.clone());
        let is_empty = |emulator: &Emulator| emulator.frame.is_none() && emulator.image.is_none();
        let missing: std::path::PathBuf = "/no/such/app".into();
        emulator.update(cx, |emulator, cx| {
            emulator.switch_to(missing.clone(), cx);
            // Also while the one before still ends.
            assert!(emulator.is_ending() && is_empty(emulator));
        });
        cx.run_until_parked();
        assert!(cx.debug_bounds("quit").is_none(), "nothing has failed yet");
        eventually(&emulator, cx, "the start fails", Emulator::has_failed);
        assert!(cx.debug_bounds("quit").is_some(), "the display says that it can't start");
        emulator.update(cx, |emulator, cx| {
            assert!(is_empty(emulator) && emulator.old_images.is_empty());
            emulator.save_screenshot(cx);
            assert_eq!(emulator.entries.last().expect("an event").text.as_ref(), "There is no picture to save.");
        });
        // A key tries again, and another choice works.
        let tries =
            |emulator: &Emulator| emulator.entries.iter().filter(|entry| entry.text.contains("can't start")).count();
        host_key("a", cx);
        emulator.read_with(cx, |emulator, _| assert_eq!(tries(emulator), 2));
        emulator.update(cx, |emulator, cx| emulator.switch_to(system, cx));
        eventually(&emulator, cx, "the system shows again", shows);
        assert!(cx.debug_bounds("quit").is_none());
        emulator.update(cx, |emulator, cx| {
            emulator.restart(cx);
            assert!(is_empty(emulator));
        });
        eventually(&emulator, cx, "the system shows after a restart", shows);
    }

    #[gpui_kit::test]
    fn modifiers_apply_to_one_key(cx: &mut TestAppContext) {
        let (emulator, cx) = open(cx);
        emulator.update(cx, |emulator, cx| {
            let function = emulator.keys.iter().position(|key| key.action == KeyAction::Modify(keyboard::Modifier::Fn));
            emulator.press_key(function.expect("the Fn key"), cx);
            let f = keyboard::find(&emulator.keys, "f").expect("the F key");
            emulator.press_key(f, cx);
            assert_eq!(emulator.pressed_by_mouse[&f], "up");
            emulator.release_keys(cx);
            emulator.press_key(f, cx);
            assert_eq!(emulator.pressed_by_mouse[&f], "f");
        });
    }
}
