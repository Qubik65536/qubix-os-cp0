//! Renders the images of the emulator in docs/pictures, off-screen and at high resolution.
//!
//!     cargo run --example documentation_images
//!
//! It is an example and not a test, because macOS only renders on the main thread.

#[path = "../src/app_process.rs"]
mod app_process;
#[path = "../src/apps.rs"]
mod apps;
#[path = "../src/emulator.rs"]
mod emulator;
#[path = "../src/keyboard.rs"]
mod keyboard;
#[path = "../src/palette.rs"]
mod palette;
#[path = "../src/panel.rs"]
mod panel;
#[cfg(unix)]
#[path = "../src/stock_input.rs"]
mod stock_input;

use std::path::PathBuf;
use std::sync::Arc;
use std::thread;
use std::time::Duration;

use image::{Rgba, RgbaImage, imageops};

use gpui_kit::{AnyWindowHandle, HeadlessAppContext, WindowHandle, platform};

use app_process::find_system;
use emulator::{Emulator, Skin};
use keyboard::KeyState;

/// Pixels per point, as on a high-density monitor.
const SCALE_FACTOR: f32 = 2.0;

/// The images must not depend on the time of day.
const CLOCK: &str = "14:07";

fn tap_key(emulator: &mut Emulator, name: &str) {
    emulator.send_key(name, KeyState::Down);
    emulator.send_key(name, KeyState::Up);
}

/// Sends the fixed time, and keeps the emulator from sending the real one.
fn fix_clock(emulator: &mut Emulator) {
    emulator.clock = chrono::Local::now().format("%H:%M").to_string();
    for event in [&format!("clock {CLOCK}"), "date 2026-12-18", "uptime 192"] {
        emulator.send(event);
    }
}

fn fix_entry_times(emulator: &mut Emulator) {
    for (second, entry) in emulator.entries.iter_mut().enumerate() {
        entry.time = format!("{CLOCK}:{:02}", second.min(59)).into();
    }
}

/// Makes the black around the skin and the panel transparent. The off-screen renderer has no
/// transparent background.
fn clear_background(image: &mut RgbaImage) {
    let (width, height) = image.dimensions();
    let mut to_visit: Vec<(u32, u32)> = (0..width).flat_map(|x| [(x, 0), (x, height - 1)]).collect();
    while let Some((x, y)) = to_visit.pop() {
        let pixel = image.get_pixel_mut(x, y);
        if *pixel != Rgba([0, 0, 0, 255]) {
            continue;
        }
        *pixel = Rgba([0, 0, 0, 0]);
        let neighbours = [(x.wrapping_sub(1), y), (x + 1, y), (x, y.wrapping_sub(1)), (x, y + 1)];
        to_visit.extend(neighbours.into_iter().filter(|(x, y)| *x < width && *y < height));
    }
}

fn write_image(image: &RgbaImage, name: &str) {
    let path = PathBuf::from(env!("CARGO_MANIFEST_DIR")).join(format!("../docs/pictures/{name}.png"));
    image.save(&path).expect("the image is saved");
    println!("docs/pictures/{name}.png {} x {}", image.width(), image.height());
}

struct Studio {
    cx: HeadlessAppContext,
    window: WindowHandle<Emulator>,
}

impl Studio {
    fn open(panel_open: bool, zoom: f32, setup: impl FnOnce(&mut Emulator)) -> Self {
        let text_system = platform::current_platform(true).text_system();
        let assets = Arc::new(gpui_kit::assets::Assets);
        let mut cx = HeadlessAppContext::with_platform(text_system, assets, platform::current_headless_renderer);
        cx.update(|cx| {
            gpui_kit::init(cx);
            panel::load_fonts(cx);
        });
        let path = find_system().expect("build the system first: run `zig build` in the folder above");
        let window = cx
            .open_window(emulator::window_size(zoom, panel_open), |window, cx| {
                gpui_kit::AppContext::new(cx, |cx| Emulator::new(path, panel_open, window, cx))
            })
            .expect("an off-screen window");
        cx.simulate_window_scale_factor_change(window.into(), SCALE_FACTOR);
        let mut studio = Self { cx, window };
        studio.update(|emulator, window| {
            emulator.zoom = zoom;
            setup(emulator);
            window.set_background_appearance(gpui_kit::WindowBackgroundAppearance::Transparent);
        });
        studio.settle();
        studio
    }

    fn update(&mut self, change: impl FnOnce(&mut Emulator, &mut gpui_kit::Window)) {
        let window = self.window;
        self.cx
            .update(|cx| {
                window.update(cx, |emulator, window, cx| {
                    change(emulator, window);
                    cx.notify();
                })
            })
            .expect("the window is open");
    }

    fn tap_keys(&mut self, names: &[&str]) {
        for name in names {
            self.update(|emulator, _| tap_key(emulator, name));
            self.settle();
        }
    }

    /// Gives the app process real time, and the emulator simulated time, to show a new frame.
    fn settle(&mut self) {
        for _ in 0..25 {
            thread::sleep(Duration::from_millis(12));
            self.cx.advance_clock(Duration::from_millis(16));
            self.cx.run_until_parked();
        }
    }

    fn capture(&mut self) -> RgbaImage {
        // Right before the image, so that a new minute can't replace the fixed time.
        self.update(|emulator, _| {
            fix_clock(emulator);
            fix_entry_times(emulator);
        });
        self.settle();
        let window: AnyWindowHandle = self.window.into();
        self.cx.capture_screenshot(window).expect("a rendered window")
    }

    fn save(&mut self, name: &str) {
        let mut image = self.capture();
        clear_background(&mut image);
        write_image(&image, name);
    }

    /// Saves the top left corner of the display.
    fn save_display_detail(&mut self, name: &str) {
        let (x, y, width, _) = keyboard::DISPLAY;
        let scale = self.capture().width() as f32 / keyboard::SKIN.0;
        let pixels = |length: f32| (length * scale).round() as u32;
        let size = pixels(width / 2.0);
        let detail = imageops::crop_imm(&self.capture(), pixels(x), pixels(y), size, size * 9 / 16).to_image();
        write_image(&detail, name);
    }
}

fn main() {
    // No apps, settings or files of the person who runs it, and no page for the season. No other thread reads the
    // environment yet.
    let nowhere = std::env::temp_dir().join(format!("qubix-pictures-{}", std::process::id()));
    let season = "2026-07-01".into();
    for (name, value) in
        [("QUBIX_HOME", nowhere.clone()), ("QUBIX_APPS", nowhere.join("apps")), ("QUBIX_SEASONAL_DATE", season)]
    {
        // SAFETY: this is the only thread.
        unsafe { std::env::set_var(name, value) };
    }
    let mut studio = Studio::open(false, 2.0, |_| ());
    studio.save("emulator");
    studio.save_display_detail("resolution-monitor");
    studio.update(|emulator, _| emulator.device_pixels = true);
    studio.save_display_detail("resolution-device");

    let mut studio = Studio::open(false, 2.0, |emulator| emulator.skin = Skin::Gray);
    studio.save("emulator-gray");

    let mut studio = Studio::open(true, 2.0, |_| ());
    studio.tap_keys(&["right", "down", "left", "up", "right", "right"]);
    studio.save("panel");

    let mut studio = Studio::open(true, 2.0, |emulator| {
        emulator.skin = Skin::Gray;
        emulator.theme = 1;
        emulator.send_state("theme orange");
    });
    studio.tap_keys(&["right", "right", "right"]);
    studio.save("panel-orange");
}
