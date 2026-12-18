//! The window: the device with its screen and keys, and the side panel.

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
use image::{Frame, Rgba, RgbaImage};

use crate::keyboard::{self, Does, Held, Key};
use crate::program::{HEIGHT, PICTURE_SIZE, Program, WIDTH, color};

/// How often the picture and the log are read.
const TICK: Duration = Duration::from_millis(16);
const LOG_LINES: usize = 200;
const PANEL_WIDTH: f32 = 300.0;
const GAP: f32 = 16.0;

/// Screen sizes to choose from, for displays with one and with two or more pixels per
/// point. Each makes whole pixels there. Anything in between would blur the picture.
const SIZES: [(f32, &str); 3] = [(1.0, "1x"), (2.0, "2x"), (3.0, "3x")];
const FINE_SIZES: [(f32, &str); 3] = [(1.0, "1x"), (1.5, "1.5x"), (2.0, "2x")];
const THEMES: [&str; 2] = ["default", "orange"];
const CAPS: [&str; 3] = ["none", "lora", "cc1101"];

#[derive(Clone, Copy, PartialEq)]
enum Body {
    Black,
    Gray,
}

/// The colours of the panel: the same as the default theme of the system.
struct Colors;
impl Colors {
    const MAIN: u32 = 0x56728B;
    const PANEL: u32 = 0x141D25;
    const LINE: u32 = 0x3A4E5F;
    const LOG: u32 = 0x0B1116;
    const TITLE: u32 = 0x7490A9;
    const TEXT: u32 = 0xCFDAE2;
    const QUIET: u32 = 0x94A9BA;
    const PRESSED: u32 = 0xFF7E30;
}

fn sizes(pixels_per_point: f32) -> [(f32, &'static str); 3] {
    if pixels_per_point >= 2.0 { FINE_SIZES } else { SIZES }
}

/// The size closest to the wanted one that makes whole pixels on this display.
fn whole(size: f32, pixels_per_point: f32) -> f32 {
    (size * pixels_per_point).round().max(1.0) / pixels_per_point
}

pub struct Device {
    path: PathBuf,
    program: Option<Program>,
    log: Vec<SharedString>,
    picture: Vec<u8>,
    shown: Option<Arc<RenderImage>>,
    /// Real pixels for each pixel of the device in `shown`.
    shown_at: usize,

    body: Body,
    size: f32,
    panel_open: bool,
    theme: usize,
    battery: Entity<SliderState>,
    charging: bool,
    wifi: bool,
    cap: usize,
    clock: String,

    keys: Vec<Key>,
    held: Held,
    /// Keys that are down, by the place they were pressed: on the body or on the computer.
    down_on_body: HashMap<usize, String>,
    down_on_computer: HashMap<String, String>,

    bodies: [Arc<Image>; 2],
    focus: FocusHandle,
    _battery_changes: Subscription,
    _ticks: Task<()>,
}

impl Device {
    pub fn new(path: PathBuf, panel_open: bool, window: &mut Window, cx: &mut Context<Self>) -> Self {
        let battery = cx.new(|_| SliderState::new().min(0.0).max(100.0).step(1.0).default_value(82.0));
        let battery_changes = cx.subscribe(&battery, |device, _, event: &SliderEvent, cx| {
            if let SliderEvent::Change(value) = event {
                device.send(&format!("battery {}", value.end()));
                cx.notify();
            }
        });
        let ticks = cx.spawn_in(window, async move |device, cx| {
            loop {
                cx.background_executor().timer(TICK).await;
                if device.update_in(cx, |device, window, cx| device.tick(window, cx)).is_err() {
                    break;
                }
            }
        });
        let picture = |bytes: &'static [u8]| Arc::new(Image::from_bytes(ImageFormat::Svg, bytes.to_vec()));
        let mut device = Self {
            path,
            program: None,
            log: Vec::new(),
            picture: Vec::new(),
            shown: None,
            shown_at: 0,
            body: Body::Black,
            size: if window.scale_factor() >= 2.0 { 1.5 } else { 2.0 },
            panel_open,
            theme: 0,
            battery,
            charging: false,
            wifi: true,
            cap: 0,
            clock: String::new(),
            keys: keyboard::keys(),
            held: Held::default(),
            down_on_body: HashMap::new(),
            down_on_computer: HashMap::new(),
            bodies: [picture(include_bytes!("../assets/black.svg")), picture(include_bytes!("../assets/gray.svg"))],
            focus: cx.focus_handle(),
            _battery_changes: battery_changes,
            _ticks: ticks,
        };
        device.restart(cx);
        device
    }

    /// The size of the window for what is open now.
    pub fn window_size(&self) -> Size<Pixels> {
        let scale = self.scale();
        let panel = if self.panel_open { GAP + PANEL_WIDTH } else { 0.0 };
        size(px((keyboard::BODY.0 * scale + panel).ceil()), px((keyboard::BODY.1 * scale).ceil()))
    }

    /// Points on the desk for each unit of the body pictures.
    fn scale(&self) -> f32 {
        WIDTH as f32 * self.size / keyboard::SCREEN.2
    }

    // Talking to the app

    fn note(&mut self, line: impl Into<SharedString>) {
        self.log.push(line.into());
        let extra = self.log.len().saturating_sub(LOG_LINES);
        self.log.drain(..extra);
    }

    fn send(&mut self, message: &str) {
        if let Some(program) = &mut self.program {
            program.send(message);
        }
    }

    /// Starts the app, again if it runs already, and tells it the state of the device.
    fn restart(&mut self, cx: &mut Context<Self>) {
        self.program = None;
        match Program::start(&self.path) {
            Ok(program) => {
                self.program = Some(program);
                self.note(format!("started {}", self.path.file_name().unwrap_or_default().to_string_lossy()));
            }
            Err(error) => self.note(format!("{error:#}")),
        }
        self.clock.clear();
        let battery = self.battery.read(cx).value().end();
        for message in [
            format!("theme {}", THEMES[self.theme]),
            format!("battery {battery}"),
            format!("charging {}", if self.charging { "on" } else { "off" }),
            format!("wifi {}", if self.wifi { 3 } else { 0 }),
            format!("cap {}", CAPS[self.cap]),
        ] {
            self.send(&message);
        }
        cx.notify();
    }

    fn tick(&mut self, window: &mut Window, cx: &mut Context<Self>) {
        // The window may have moved to another display.
        let size = whole(self.size, window.scale_factor());
        if size != self.size {
            self.size = size;
            window.resize(self.window_size());
            cx.notify();
        }
        let clock = chrono::Local::now().format("%H:%M").to_string();
        if clock != self.clock {
            self.send(&format!("clock {clock}"));
            self.clock = clock;
        }
        let Some(program) = &mut self.program else {
            return;
        };
        let lines = program.read_log();
        let new_picture = program.read_picture(&mut self.picture);
        let pixels = (self.size * window.scale_factor()).round().max(1.0) as usize;
        if (new_picture || pixels != self.shown_at) && self.picture.len() == PICTURE_SIZE {
            self.show_picture(pixels, window);
            cx.notify();
        }
        if !lines.is_empty() {
            for line in lines {
                self.note(line);
            }
            cx.notify();
        }
    }

    /// Enlarges the picture to real pixels, so that nothing blurs it on the way.
    fn show_picture(&mut self, pixels: usize, window: &mut Window) {
        let picture = &self.picture;
        let image = RgbaImage::from_fn((WIDTH * pixels) as u32, (HEIGHT * pixels) as u32, |x, y| {
            let [red, green, blue] = color(picture, y as usize / pixels * WIDTH + x as usize / pixels);
            Rgba([blue, green, red, 255]) // GPUI keeps blue first
        });
        let fresh = Arc::new(RenderImage::new(vec![Frame::new(image)]));
        if let Some(old) = self.shown.replace(fresh) {
            let _ = window.drop_image(old);
        }
        self.shown_at = pixels;
    }

    fn save_picture(&mut self, cx: &mut Context<Self>) {
        if self.picture.len() != PICTURE_SIZE {
            return;
        }
        let picture = RgbaImage::from_fn(WIDTH as u32, HEIGHT as u32, |x, y| {
            let [red, green, blue] = color(&self.picture, y as usize * WIDTH + x as usize);
            Rgba([red, green, blue, 255])
        });
        let name = chrono::Local::now().format("qubix-%Y-%m-%d-%H%M%S.png").to_string();
        let folder = std::env::home_dir().unwrap_or_default().join("Pictures");
        let saved = std::fs::create_dir_all(&folder).map_err(anyhow::Error::from);
        let saved = saved.and_then(|()| Ok(picture.save(folder.join(&name))?));
        match saved {
            Ok(()) => self.note(format!("saved Pictures/{name}")),
            Err(error) => self.note(format!("can't save the picture: {error}")),
        }
        cx.notify();
    }

    // Keys

    fn press_on_body(&mut self, index: usize, cx: &mut Context<Self>) {
        match self.keys[index].does {
            Does::Modifies(modifier) => self.held.toggle(modifier),
            does => {
                if let Some(name) = keyboard::name(does, self.held) {
                    self.send(&format!("key down {name}"));
                    self.down_on_body.insert(index, name);
                }
                // As on the device, a tapped modifier counts for one key.
                self.held = Held::default();
            }
        }
        cx.notify();
    }

    /// Lets go of every key that the mouse holds, wherever the mouse is by now.
    fn release_on_body(&mut self, cx: &mut Context<Self>) {
        let names: Vec<String> = self.down_on_body.drain().map(|(_, name)| name).collect();
        for name in names {
            self.send(&format!("key up {name}"));
            cx.notify();
        }
    }

    fn key_down(&mut self, event: &KeyDownEvent, window: &mut Window, cx: &mut Context<Self>) {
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
        if let Some(name) = keyboard::from_computer(&stroke.key, typed, modifiers.control, modifiers.alt) {
            self.send(&format!("key down {name}"));
            self.down_on_computer.insert(stroke.key.clone(), name);
            cx.stop_propagation();
            cx.notify();
        }
    }

    fn key_up(&mut self, event: &KeyUpEvent, _: &mut Window, cx: &mut Context<Self>) {
        if let Some(name) = self.down_on_computer.remove(&event.keystroke.key) {
            self.send(&format!("key up {name}"));
            cx.notify();
        }
    }

    // The window

    fn toggle_panel(&mut self, window: &mut Window, cx: &mut Context<Self>) {
        self.panel_open = !self.panel_open;
        window.resize(self.window_size());
        cx.notify();
    }

    fn draw_key(&self, index: usize, pressed: bool, cx: &mut Context<Self>) -> impl IntoElement + use<> {
        let key = self.keys[index];
        let scale = self.scale();
        let waits = matches!(key.does, Does::Modifies(modifier) if self.held.has(modifier));
        let (top, bottom, edge) = match self.body {
            Body::Black => (0x1B1D20, 0x0C0D0E, 0x3A3D42),
            Body::Gray => (0x2A2B2D, 0x18191A, 0x47494C),
        };
        let sunk = if pressed { 1.5 * scale } else { 0.0 };
        div()
            .id(("key", index))
            .absolute()
            .left(px((key.x - key.width / 2.0) * scale))
            .top(px((key.y - key.height / 2.0) * scale + sunk))
            .w(px(key.width * scale))
            .h(px(key.height * scale))
            .rounded_full()
            .border_1()
            .border_color(rgb(if waits { Colors::PRESSED } else { edge }))
            .bg(linear_gradient(180.0, linear_color_stop(rgb(top), 0.0), linear_color_stop(rgb(bottom), 1.0)))
            .when(pressed, |this| this.bg(rgb(Colors::PRESSED)))
            .cursor_pointer()
            .on_mouse_down(
                MouseButton::Left,
                cx.listener(move |device, _, _, cx| {
                    cx.stop_propagation();
                    device.press_on_body(index, cx);
                }),
            )
    }

    fn draw_body(&self, cx: &mut Context<Self>) -> impl IntoElement + use<> {
        let scale = self.scale();
        let (left, top, ..) = keyboard::SCREEN;
        let pressed: HashSet<usize> = (self.down_on_body.keys().copied())
            .chain(self.down_on_computer.values().filter_map(|name| keyboard::find(&self.keys, name)))
            .collect();
        let keys: Vec<_> =
            (0..self.keys.len()).map(|index| self.draw_key(index, pressed.contains(&index), cx)).collect();
        div()
            .id("body")
            .relative()
            .flex_none()
            .w(px(keyboard::BODY.0 * scale))
            .h(px(keyboard::BODY.1 * scale))
            .child(img(self.bodies[self.body as usize].clone()).absolute().size_full())
            .children(self.shown.clone().map(|picture| {
                img(picture)
                    .absolute()
                    .left(px((left * scale).round()))
                    .top(px((top * scale).round()))
                    .w(px(WIDTH as f32 * self.size))
                    .h(px(HEIGHT as f32 * self.size))
            }))
            .children(keys)
            .on_mouse_down(MouseButton::Left, |_, window, _| window.start_window_move())
            .on_mouse_down(MouseButton::Right, cx.listener(|device, _, window, cx| device.toggle_panel(window, cx)))
    }

    fn draw_panel(&self, window: &Window, cx: &mut Context<Self>) -> impl IntoElement + use<> {
        let heading = |text: &'static str| div().mt_3().mb_1().text_xs().text_color(rgb(Colors::TITLE)).child(text);
        let row = |name: String| div().flex().items_center().justify_between().h_8().child(name);
        let battery = self.battery.read(cx).value().end();
        let app = self.path.file_name().unwrap_or_default().to_string_lossy().into_owned();

        let body = choice(["black", "gray"], self.body as usize, cx, |device, index, _| {
            device.body = if index == 0 { Body::Black } else { Body::Gray };
        });
        let theme = choice(THEMES, self.theme, cx, |device, index, _| {
            device.theme = index;
            device.send(&format!("theme {}", THEMES[index]));
        });
        let sizes = sizes(window.scale_factor());
        let now = sizes.iter().position(|(size, _)| *size == self.size).unwrap_or(0);
        let size = choice(sizes.map(|(_, name)| name), now, cx, move |device, index, window| {
            device.size = sizes[index].0;
            window.resize(device.window_size());
        });
        let cap = choice(CAPS, self.cap, cx, |device, index, _| {
            device.cap = index;
            device.send(&format!("cap {}", CAPS[index]));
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
            .border_color(rgb(Colors::LINE))
            .bg(rgb(Colors::PANEL))
            .text_color(rgb(Colors::TEXT))
            .text_sm()
            .child(heading("APP").mt_0())
            .child(
                row(app).child(
                    Button::new("restart")
                        .label("Restart")
                        .small()
                        .on_click(cx.listener(|device, _, _, cx| device.restart(cx))),
                ),
            )
            .child(heading("DEVICE"))
            .child(row("Body".into()).child(body))
            .child(row("Theme".into()).child(theme))
            .child(row("Size".into()).child(size))
            .child(heading("PRETEND"))
            .child(
                row(format!("Battery {battery}%"))
                    .child(div().w(px(130.0)).child(Slider::new(&self.battery).bg(rgb(Colors::MAIN)))),
            )
            .child(row("Charging".into()).child(
                Switch::new("charging").color(rgb(Colors::MAIN)).checked(self.charging).on_click(cx.listener(
                    |device, on: &bool, _, cx| {
                        device.charging = *on;
                        device.send(if *on { "charging on" } else { "charging off" });
                        cx.notify();
                    },
                )),
            ))
            .child(row("Wi-Fi".into()).child(Switch::new("wifi").color(rgb(Colors::MAIN)).checked(self.wifi).on_click(
                cx.listener(|device, on: &bool, _, cx| {
                    device.wifi = *on;
                    device.send(if *on { "wifi 3" } else { "wifi 0" });
                    cx.notify();
                }),
            )))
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
                    .justify_end() // the newest line stays in sight
                    .p_2()
                    .rounded_md()
                    .bg(rgb(Colors::LOG))
                    .text_xs()
                    .text_color(rgb(Colors::QUIET))
                    .children(self.log.iter().cloned().map(|line| div().flex_none().child(line))),
            )
            .child(
                div().mt_3().flex().gap_2().child(
                    Button::new("save")
                        .label("Save picture")
                        .small()
                        .on_click(cx.listener(|device, _, _, cx| device.save_picture(cx))),
                ),
            )
    }
}

/// A row of buttons of which one is chosen.
fn choice<const N: usize>(
    names: [&'static str; N],
    chosen: usize,
    cx: &mut Context<Device>,
    choose: impl Fn(&mut Device, usize, &mut Window) + Clone + 'static,
) -> Div {
    let mut row = div().flex().gap_1();
    for (index, name) in names.into_iter().enumerate() {
        let choose = choose.clone();
        let button = Button::new(name).label(name).small().on_click(cx.listener(move |device, _, window, cx| {
            choose(device, index, window);
            cx.notify();
        }));
        let button = if index == chosen { button.primary() } else { button.ghost() };
        row = row.child(div().debug_selector(move || name.into()).child(button));
    }
    row
}

impl Focusable for Device {
    fn focus_handle(&self, _: &App) -> FocusHandle {
        self.focus.clone()
    }
}

impl Render for Device {
    fn render(&mut self, window: &mut Window, cx: &mut Context<Self>) -> impl IntoElement {
        // Typing always goes to the device, also after a click in the panel.
        if !self.focus.is_focused(window) {
            self.focus.focus(window, cx);
        }
        div()
            .id("device")
            .track_focus(&self.focus)
            .size_full()
            .flex()
            .gap(px(GAP))
            .on_key_down(cx.listener(Self::key_down))
            .on_key_up(cx.listener(Self::key_up))
            .on_mouse_up(MouseButton::Left, cx.listener(|device, _, _, cx| device.release_on_body(cx)))
            .child(self.draw_body(cx))
            .when(self.panel_open, |this| this.child(self.draw_panel(window, cx)))
    }
}

#[cfg(test)]
mod tests {
    // By name and not with a star: GPUI's own `test` would hide the one of Rust.
    use super::{Body, Device, Does, keyboard};
    use crate::program::find_system;
    use gpui_kit::{
        Entity, KeyDownEvent, KeyUpEvent, Keystroke, Modifiers, MouseButton, Pixels, Point, TestAppContext,
        VisualTestContext, point, px,
    };

    /// The device in a window that only exists for the test.
    fn open(cx: &mut TestAppContext) -> (Entity<Device>, &mut VisualTestContext) {
        cx.update(gpui_kit::init);
        let path = find_system().expect("build the system first: run `zig build` in the folder above");
        cx.add_window_view(|window, cx| Device::new(path, true, window, cx))
    }

    fn middle_of(device: &Entity<Device>, name: &str, cx: &mut VisualTestContext) -> Point<Pixels> {
        device.read_with(cx, |device, _| {
            let key = device.keys[keyboard::find(&device.keys, name).expect("the key exists")];
            point(px(key.x * device.scale()), px(key.y * device.scale()))
        })
    }

    #[test]
    fn every_size_makes_whole_pixels() {
        for display in [1.0, 2.0, 3.0] {
            for (size, name) in super::sizes(display) {
                let pixels = super::whole(size, display) * display;
                assert_eq!(pixels, pixels.round(), "{name} on {display}");
            }
        }
        assert_eq!(super::whole(1.5, 1.0), 2.0);
        assert_eq!(super::whole(1.5, 2.0), 1.5);
    }

    #[gpui_kit::test]
    fn typing_moves_the_key_on_the_body(cx: &mut TestAppContext) {
        let (device, cx) = open(cx);
        let stroke = Keystroke::parse("f").expect("a key");
        cx.simulate_event(KeyDownEvent { keystroke: stroke.clone(), is_held: false, prefer_character_input: false });
        device.read_with(cx, |device, _| assert_eq!(device.down_on_computer["f"], "f"));
        cx.simulate_event(KeyUpEvent { keystroke: stroke });
        device.read_with(cx, |device, _| assert!(device.down_on_computer.is_empty()));
    }

    #[gpui_kit::test]
    fn tab_and_escape_reach_the_device(cx: &mut TestAppContext) {
        let (device, cx) = open(cx);
        for (key, name) in [("tab", "tab"), ("escape", "esc"), ("enter", "enter")] {
            let keystroke = Keystroke::parse(key).expect("a key");
            cx.simulate_event(KeyDownEvent { keystroke, is_held: false, prefer_character_input: false });
            device.read_with(cx, |device, _| assert_eq!(device.down_on_computer[key], name));
        }
    }

    #[gpui_kit::test]
    fn a_click_presses_a_key_until_the_mouse_lets_go(cx: &mut TestAppContext) {
        let (device, cx) = open(cx);
        let place = middle_of(&device, "enter", cx);
        cx.simulate_mouse_down(place, MouseButton::Left, Modifiers::default());
        device.read_with(cx, |device, _| assert_eq!(device.down_on_body.values().collect::<Vec<_>>(), ["enter"]));
        // Somewhere else by now: the key must still come up.
        cx.simulate_mouse_up(point(px(5.0), px(300.0)), MouseButton::Left, Modifiers::default());
        device.read_with(cx, |device, _| assert!(device.down_on_body.is_empty()));
    }

    #[gpui_kit::test]
    fn the_panel_changes_the_device(cx: &mut TestAppContext) {
        let (device, cx) = open(cx);
        for name in ["gray", "orange", "lora"] {
            let button = cx.debug_bounds(name).expect("the button is in the panel");
            cx.simulate_click(button.center(), Modifiers::default());
        }
        device.read_with(cx, |device, _| {
            assert!(device.body == Body::Gray);
            assert_eq!((super::THEMES[device.theme], super::CAPS[device.cap]), ("orange", "lora"));
        });
    }

    #[gpui_kit::test]
    fn fn_counts_for_one_key(cx: &mut TestAppContext) {
        let (device, cx) = open(cx);
        device.update(cx, |device, cx| {
            let function = device.keys.iter().position(|key| key.does == Does::Modifies(keyboard::Modifier::Fn));
            device.press_on_body(function.expect("the Fn key"), cx);
            let f = keyboard::find(&device.keys, "f").expect("the F key");
            device.press_on_body(f, cx);
            assert_eq!(device.down_on_body[&f], "up");
            device.release_on_body(cx);
            device.press_on_body(f, cx);
            assert_eq!(device.down_on_body[&f], "f");
        });
    }
}
