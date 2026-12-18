//! The emulator window: the device skin with its display and keyboard, and the side panel.

use std::collections::{HashMap, HashSet};
use std::path::PathBuf;
use std::sync::Arc;
use std::time::Duration;

use gpui_kit::component::Sizable as _;
use gpui_kit::component::button::{Button, ButtonVariants as _};
use gpui_kit::component::slider::{Slider, SliderEvent, SliderState};
use gpui_kit::component::switch::Switch;
use gpui_kit::prelude::FluentBuilder as _;
use gpui_kit::*;
use image::{Rgba, RgbaImage};

use crate::app_process::{AppProcess, Frame, HEIGHT, MAX_SCALE, WIDTH};
use crate::keyboard::{self, Key, KeyAction, StickyModifiers};

/// How often the framebuffer and the log are polled: about 60 times a second.
const POLL_INTERVAL: Duration = Duration::from_millis(16);
const MAX_LOG_LINES: usize = 200;
const PANEL_WIDTH: f32 = 300.0;
const PANEL_GAP: f32 = 16.0;

/// Zoom levels for standard and for high-density monitors. Each maps a pixel of the display
/// to a whole number of monitor pixels; anything else would blur the frame.
const ZOOM_LEVELS: [(f32, &str); 3] = [(1.0, "1x"), (2.0, "2x"), (3.0, "3x")];
const HIGH_DENSITY_ZOOM_LEVELS: [(f32, &str); 3] = [(1.0, "1x"), (1.5, "1.5x"), (2.0, "2x")];
const THEMES: [&str; 2] = ["default", "orange"];
const CAPS: [&str; 3] = ["none", "lora", "cc1101"];

#[derive(Clone, Copy, PartialEq)]
enum Skin {
    Black,
    Gray,
}

/// The colours of the panel, taken from the default theme of the system.
struct Palette;
impl Palette {
    const MAIN: u32 = 0x56728B;
    const PANEL: u32 = 0x141D25;
    const LINE: u32 = 0x3A4E5F;
    const LOG: u32 = 0x0B1116;
    const TITLE: u32 = 0x7490A9;
    const TEXT: u32 = 0xCFDAE2;
    const QUIET: u32 = 0x94A9BA;
    const PRESSED: u32 = 0xFF7E30;
}

fn zoom_levels(scale_factor: f32) -> [(f32, &'static str); 3] {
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

pub struct Emulator {
    path: PathBuf,
    app: Option<AppProcess>,
    log_lines: Vec<SharedString>,
    frame: Option<Frame>,
    image: Option<Arc<RenderImage>>,
    /// Monitor pixels for each pixel of the display in `image`.
    image_pixels: usize,
    /// The render scale that the app was asked for last.
    requested_scale: usize,

    skin: Skin,
    zoom: f32,
    /// Show the pixels of the real display instead of rendering at the resolution of the monitor.
    device_pixels: bool,
    panel_open: bool,
    theme: usize,
    battery: Entity<SliderState>,
    charging: bool,
    wifi: bool,
    cap: usize,
    clock: String,

    keys: Vec<Key>,
    modifiers: StickyModifiers,
    /// Keys that are down, with the names they were sent as: by index for the mouse, by key for
    /// the keyboard of the host.
    pressed_by_mouse: HashMap<usize, String>,
    pressed_by_host: HashMap<String, String>,

    skin_images: [Arc<Image>; 2],
    focus: FocusHandle,
    _battery_subscription: Subscription,
    _polling: Task<()>,
}

impl Emulator {
    pub fn new(path: PathBuf, panel_open: bool, window: &mut Window, cx: &mut Context<Self>) -> Self {
        let battery = cx.new(|_| SliderState::new().min(0.0).max(100.0).step(1.0).default_value(82.0));
        let battery_subscription = cx.subscribe(&battery, |emulator, _, event: &SliderEvent, cx| {
            if let SliderEvent::Change(value) = event {
                emulator.send(&format!("battery {}", value.end()));
                cx.notify();
            }
        });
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
            app: None,
            log_lines: Vec::new(),
            frame: None,
            image: None,
            image_pixels: 0,
            requested_scale: 1,
            skin: Skin::Black,
            device_pixels: false,
            zoom: if window.scale_factor() >= 2.0 { 1.5 } else { 2.0 },
            panel_open,
            theme: 0,
            battery,
            charging: false,
            wifi: true,
            cap: 0,
            clock: String::new(),
            keys: keyboard::keys(),
            modifiers: StickyModifiers::default(),
            pressed_by_mouse: HashMap::new(),
            pressed_by_host: HashMap::new(),
            skin_images: [svg(include_bytes!("../assets/black.svg")), svg(include_bytes!("../assets/gray.svg"))],
            focus: cx.focus_handle(),
            _battery_subscription: battery_subscription,
            _polling: polling,
        };
        emulator.restart(cx);
        emulator
    }

    /// The window size for the current zoom and panel state.
    pub fn window_size(&self) -> Size<Pixels> {
        let scale = self.skin_scale();
        let panel = if self.panel_open { PANEL_GAP + PANEL_WIDTH } else { 0.0 };
        size(px((keyboard::SKIN.0 * scale + panel).ceil()), px((keyboard::SKIN.1 * scale).ceil()))
    }

    /// Window points for each unit of the skin images.
    fn skin_scale(&self) -> f32 {
        WIDTH as f32 * self.zoom / keyboard::DISPLAY.2
    }

    // App process

    fn log(&mut self, line: impl Into<SharedString>) {
        self.log_lines.push(line.into());
        let excess = self.log_lines.len().saturating_sub(MAX_LOG_LINES);
        self.log_lines.drain(..excess);
    }

    fn send(&mut self, event: &str) {
        if let Some(app) = &mut self.app {
            app.send(event);
        }
    }

    /// Starts or restarts the app and sends it the state of the device.
    fn restart(&mut self, cx: &mut Context<Self>) {
        self.app = None;
        match AppProcess::spawn(&self.path) {
            Ok(app) => {
                self.app = Some(app);
                self.log(format!("started {}", self.path.file_name().unwrap_or_default().to_string_lossy()));
            }
            Err(error) => self.log(format!("{error:#}")),
        }
        self.clock.clear();
        let battery = self.battery.read(cx).value().end();
        for event in [
            format!("theme {}", THEMES[self.theme]),
            format!("battery {battery}"),
            format!("charging {}", if self.charging { "on" } else { "off" }),
            format!("wifi {}", if self.wifi { 3 } else { 0 }),
            format!("cap {}", CAPS[self.cap]),
            format!("scale {}", self.requested_scale),
        ] {
            self.send(&event);
        }
        cx.notify();
    }

    /// Runs at every poll: follows the monitor, sends the time, and shows new frames.
    fn poll(&mut self, window: &mut Window, cx: &mut Context<Self>) {
        // The window may have moved to a monitor with another pixel density.
        let zoom = snap_zoom(self.zoom, window.scale_factor());
        if zoom != self.zoom {
            self.zoom = zoom;
            window.resize(self.window_size());
            cx.notify();
        }
        let clock = chrono::Local::now().format("%H:%M").to_string();
        if clock != self.clock {
            self.send(&format!("clock {clock}"));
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
                self.log(line);
            }
            cx.notify();
        }
        let is_new = frame.is_some() && frame != self.frame;
        if is_new {
            self.frame = frame;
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

    fn save_screenshot(&mut self, cx: &mut Context<Self>) {
        let Some(frame) = &self.frame else {
            return;
        };
        let screenshot = RgbaImage::from_fn(frame.width() as u32, frame.height() as u32, |x, y| {
            let [red, green, blue] = frame.rgb(x as usize, y as usize);
            Rgba([red, green, blue, 255])
        });
        let name = chrono::Local::now().format("qubix-%Y-%m-%d-%H%M%S.png").to_string();
        let directory = std::env::home_dir().unwrap_or_default().join("Pictures");
        let saved = std::fs::create_dir_all(&directory)
            .map_err(anyhow::Error::from)
            .and_then(|()| Ok(screenshot.save(directory.join(&name))?));
        match saved {
            Ok(()) => self.log(format!("saved Pictures/{name}")),
            Err(error) => self.log(format!("can't save the screenshot: {error}")),
        }
        cx.notify();
    }

    // Keyboard

    fn press_key(&mut self, index: usize, cx: &mut Context<Self>) {
        match self.keys[index].action {
            KeyAction::Modify(modifier) => self.modifiers.toggle(modifier),
            action => {
                if let Some(name) = keyboard::key_name(action, self.modifiers) {
                    self.send(&format!("key down {name}"));
                    self.pressed_by_mouse.insert(index, name);
                }
                self.modifiers = StickyModifiers::default();
            }
        }
        cx.notify();
    }

    /// Releases every key that the mouse pressed, wherever the pointer is now.
    fn release_keys(&mut self, cx: &mut Context<Self>) {
        let names: Vec<String> = self.pressed_by_mouse.drain().map(|(_, name)| name).collect();
        for name in names {
            self.send(&format!("key up {name}"));
            cx.notify();
        }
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
        let typed = stroke.key_char.as_deref();
        if let Some(name) = keyboard::from_host_key(&stroke.key, typed, modifiers.control, modifiers.alt) {
            self.send(&format!("key down {name}"));
            self.pressed_by_host.insert(stroke.key.clone(), name);
            cx.stop_propagation();
            cx.notify();
        }
    }

    fn on_key_up(&mut self, event: &KeyUpEvent, _: &mut Window, cx: &mut Context<Self>) {
        if let Some(name) = self.pressed_by_host.remove(&event.keystroke.key) {
            self.send(&format!("key up {name}"));
            cx.notify();
        }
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
            .border_color(rgb(if is_latched { Palette::PRESSED } else { edge }))
            .bg(linear_gradient(180.0, linear_color_stop(rgb(top), 0.0), linear_color_stop(rgb(bottom), 1.0)))
            .when(pressed, |this| this.bg(rgb(Palette::PRESSED)))
            .cursor_pointer()
            .on_mouse_down(
                MouseButton::Left,
                cx.listener(move |emulator, _, _, cx| {
                    cx.stop_propagation();
                    emulator.press_key(index, cx);
                }),
            )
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
            .children(keys)
            .on_mouse_down(MouseButton::Left, |_, window, _| window.start_window_move())
            .on_mouse_down(MouseButton::Right, cx.listener(|emulator, _, window, cx| emulator.toggle_panel(window, cx)))
    }

    fn render_panel(&self, window: &Window, cx: &mut Context<Self>) -> impl IntoElement + use<> {
        let heading = |text: &'static str| div().mt_3().mb_1().text_xs().text_color(rgb(Palette::TITLE)).child(text);
        let row = |name: String| div().flex().items_center().justify_between().h_8().child(name);
        let battery = self.battery.read(cx).value().end();
        let app = self.path.file_name().unwrap_or_default().to_string_lossy().into_owned();

        let skin = segmented(["black", "gray"], self.skin as usize, cx, |emulator, index, _| {
            emulator.skin = if index == 0 { Skin::Black } else { Skin::Gray };
        });
        let theme = segmented(THEMES, self.theme, cx, |emulator, index, _| {
            emulator.theme = index;
            emulator.send(&format!("theme {}", THEMES[index]));
        });
        let levels = zoom_levels(window.scale_factor());
        let level = levels.iter().position(|(zoom, _)| *zoom == self.zoom).unwrap_or(0);
        let zoom = segmented(levels.map(|(_, name)| name), level, cx, move |emulator, index, window| {
            emulator.zoom = levels[index].0;
            window.resize(emulator.window_size());
        });
        let cap = segmented(CAPS, self.cap, cx, |emulator, index, _| {
            emulator.cap = index;
            emulator.send(&format!("cap {}", CAPS[index]));
        });

        div()
            .id("panel")
            .flex()
            .flex_col()
            .flex_none()
            .w(px(PANEL_WIDTH))
            .h_full()
            .p_4()
            .rounded_xl()
            .border_1()
            .border_color(rgb(Palette::LINE))
            .bg(rgb(Palette::PANEL))
            .text_color(rgb(Palette::TEXT))
            .text_sm()
            .child(heading("APP").mt_0())
            .child(
                row(app).child(
                    Button::new("restart")
                        .label("Restart")
                        .small()
                        .on_click(cx.listener(|emulator, _, _, cx| emulator.restart(cx))),
                ),
            )
            .child(heading("DEVICE"))
            .child(row("Skin".into()).child(skin))
            .child(row("Theme".into()).child(theme))
            .child(row("Zoom".into()).child(zoom))
            .child(row("Device pixels".into()).child(
                Switch::new("device-pixels").color(rgb(Palette::MAIN)).checked(self.device_pixels).on_click(
                    cx.listener(|emulator, on: &bool, _, cx| {
                        emulator.device_pixels = *on;
                        cx.notify();
                    }),
                ),
            ))
            .child(heading("SIMULATED STATE"))
            .child(
                row(format!("Battery {battery}%"))
                    .child(div().w(px(130.0)).child(Slider::new(&self.battery).bg(rgb(Palette::MAIN)))),
            )
            .child(row("Charging".into()).child(
                Switch::new("charging").color(rgb(Palette::MAIN)).checked(self.charging).on_click(cx.listener(
                    |emulator, on: &bool, _, cx| {
                        emulator.charging = *on;
                        emulator.send(if *on { "charging on" } else { "charging off" });
                        cx.notify();
                    },
                )),
            ))
            .child(row("Wi-Fi".into()).child(
                Switch::new("wifi").color(rgb(Palette::MAIN)).checked(self.wifi).on_click(cx.listener(
                    |emulator, on: &bool, _, cx| {
                        emulator.wifi = *on;
                        emulator.send(if *on { "wifi 3" } else { "wifi 0" });
                        cx.notify();
                    },
                )),
            ))
            .child(row("Cap".into()).child(cap))
            .child(heading("LOG"))
            .child(
                div()
                    .id("log")
                    .flex_1()
                    .min_h_0()
                    .overflow_hidden()
                    .flex()
                    .flex_col()
                    .justify_end() // keeps the newest line visible
                    .p_2()
                    .rounded_md()
                    .bg(rgb(Palette::LOG))
                    .text_xs()
                    .text_color(rgb(Palette::QUIET))
                    .children(self.log_lines.iter().cloned().map(|line| div().flex_none().child(line))),
            )
            .child(
                div().mt_3().flex().gap_2().child(
                    Button::new("screenshot")
                        .label("Screenshot")
                        .small()
                        .on_click(cx.listener(|emulator, _, _, cx| emulator.save_screenshot(cx))),
                ),
            )
    }
}

/// A segmented control: a row of buttons of which one is selected.
fn segmented<const N: usize>(
    names: [&'static str; N],
    selected: usize,
    cx: &mut Context<Emulator>,
    on_select: impl Fn(&mut Emulator, usize, &mut Window) + Clone + 'static,
) -> Div {
    let mut row = div().flex().gap_1();
    for (index, name) in names.into_iter().enumerate() {
        let on_select = on_select.clone();
        let button = Button::new(name).label(name).small().on_click(cx.listener(move |emulator, _, window, cx| {
            on_select(emulator, index, window);
            cx.notify();
        }));
        let button = if index == selected { button.primary() } else { button.ghost() };
        row = row.child(div().debug_selector(move || name.into()).child(button));
    }
    row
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
            .on_mouse_up(MouseButton::Left, cx.listener(|emulator, _, _, cx| emulator.release_keys(cx)))
            .child(self.render_skin(cx))
            .when(self.panel_open, |this| this.child(self.render_panel(window, cx)))
    }
}

#[cfg(test)]
mod tests {
    // No glob import: it would replace the standard `test` attribute with GPUI's.
    use super::{Emulator, KeyAction, Skin, keyboard};
    use crate::app_process::find_system;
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

    #[gpui_kit::test]
    fn the_panel_changes_the_state(cx: &mut TestAppContext) {
        let (emulator, cx) = open(cx);
        for name in ["gray", "orange", "lora"] {
            let button = cx.debug_bounds(name).expect("the button is in the panel");
            cx.simulate_click(button.center(), Modifiers::default());
        }
        emulator.read_with(cx, |emulator, _| {
            assert!(emulator.skin == Skin::Gray);
            assert_eq!((super::THEMES[emulator.theme], super::CAPS[emulator.cap]), ("orange", "lora"));
        });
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
