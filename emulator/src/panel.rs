//! The side panel: the app to run, appearance, simulated device state, the event stream and the
//! latency.

use std::borrow::Cow;
use std::time::Duration;

use gpui_kit::prelude::FluentBuilder as _;
use gpui_kit::*;

use crate::app_process::{HEIGHT, WIDTH};
use crate::emulator::{Emulator, Skin};
use crate::palette::{Palette, THEME_LABELS, THEMES};

pub const WIDTH_OPEN: f32 = 348.0;
pub const FONT: &str = "Monaspace Krypton";

/// The caps as the event protocol names them, and as the panel shows them.
pub const CAPS: [&str; 3] = ["none", "lora", "cc1101"];
/// What the caps in the panel do and don't do, unless QUBIX_HARDWARE is real. See kit/hardware.zig.
const CAP_NOTE: &str = "Apps only read its name. They use no hardware.";
const REAL_CAP_NOTE: &str = "QUBIX_HARDWARE is real: apps use this computer's hardware.";
const CAP_LABELS: [&str; 3] = ["None", "LoRa", "CC1101"];
const CAP_FUNCTIONS: [&str; 3] = ["No Cap", "LoRa + GPS", "Radio + NFC"];
const BATTERY_SEGMENTS: u8 = 20;
const LOW_BATTERY: u8 = 20;

const FONTS: [&[u8]; 2] = [
    include_bytes!("../assets/fonts/MonaspaceKrypton-Regular.otf"),
    include_bytes!("../assets/fonts/MonaspaceKrypton-Bold.otf"),
];

/// The lines that connect or disconnect the charger. As on the device, a battery that takes current is on the charger. The charger comes
/// first and goes last, so that no moment has the current without it.
pub fn charger_lines(is_charging: bool) -> [&'static str; 2] {
    if is_charging { ["plugged on", "charging on"] } else { ["charging off", "plugged off"] }
}

pub fn load_fonts(cx: &App) {
    if let Err(error) = cx.text_system().add_fonts(FONTS.map(Cow::Borrowed).to_vec()) {
        eprintln!("The fonts of the panel can't load: {error:#}.");
    }
}

/// Who wrote a line of the event stream.
#[derive(Clone, Copy, PartialEq, Eq, Debug)]
pub enum Source {
    Key,
    State,
    App,
    Emulator,
}

#[derive(Clone, Debug)]
pub struct Entry {
    pub time: SharedString,
    pub source: Source,
    pub text: SharedString,
}

// Building blocks

/// Marks the corners of an element, like the tiles of the system.
fn brackets(color: Rgba) -> impl IntoIterator<Item = Div> {
    let corner = move || div().absolute().size(px(6.0)).border_color(color);
    [
        corner().top_0().left_0().border_t_1().border_l_1(),
        corner().top_0().right_0().border_t_1().border_r_1(),
        corner().bottom_0().left_0().border_b_1().border_l_1(),
        corner().bottom_0().right_0().border_b_1().border_r_1(),
    ]
}

fn heading(palette: Palette, title: &'static str) -> Div {
    div()
        .flex()
        .items_center()
        .gap_2()
        .mt_3()
        .mb_2()
        .text_color(palette.highlight)
        .text_size(px(11.0))
        .font_weight(FontWeight::BOLD)
        .child(title)
        .child(div().flex_1().h(px(1.0)).bg(palette.line))
}

fn row(palette: Palette, label: impl Into<SharedString>) -> Div {
    let label: SharedString = label.into();
    div().flex().items_center().justify_between().h(px(28.0)).child(div().text_color(palette.text).child(label))
}

/// A small button. It is filled when it is selected.
fn chip(palette: Palette, id: &'static str, is_selected: bool) -> Stateful<Div> {
    div()
        .id(id)
        .debug_selector(move || id.into())
        .px_2()
        .h(px(22.0))
        .flex()
        .items_center()
        .cursor_pointer()
        .map(|this| {
            if is_selected {
                this.bg(palette.main).text_color(palette.text_on_main)
            } else {
                this.bg(palette.tile).text_color(palette.text).hover(move |style| style.text_color(palette.name))
            }
        })
        .child(id)
}

/// A card with brackets. They are in the highlight colour when it is selected.
fn card(palette: Palette, id: &'static str, is_selected: bool) -> Stateful<Div> {
    div()
        .id(id)
        .debug_selector(move || id.into())
        .relative()
        .flex_1()
        .flex()
        .flex_col()
        .items_center()
        .gap_1()
        .px_1()
        .py_2()
        .cursor_pointer()
        .bg(palette.tile)
        .text_color(if is_selected { palette.name } else { palette.text })
        .hover(move |style| style.text_color(palette.name))
        .children(brackets(if is_selected { palette.highlight } else { palette.line }))
}

/// A tiny home screen in the colours of a theme.
fn theme_preview(theme: usize) -> impl IntoElement {
    let colors = Palette::of_theme(theme);
    let tile = move |is_selected: bool| {
        let color = if is_selected { colors.selected_tile } else { colors.tile };
        div().flex_1().h(px(10.0)).border_1().border_color(if is_selected { colors.main } else { color }).bg(color)
    };
    div()
        .w(px(60.0))
        .h(px(39.0))
        .flex()
        .flex_col()
        .justify_between()
        .bg(colors.background)
        .border_1()
        .border_color(colors.line)
        .p(px(3.0))
        .child(div().w(px(22.0)).h(px(2.0)).bg(colors.highlight))
        .child(div().h(px(1.0)).bg(colors.main))
        .child(div().flex().gap(px(2.0)).child(tile(true)).child(tile(false)).child(tile(false)))
        .child(div().flex().gap(px(2.0)).child(tile(false)).child(tile(false)).child(tile(false)))
        .child(div().flex().gap(px(2.0)).children((0..2).map(|_| div().w(px(8.0)).h(px(2.0)).bg(colors.main))))
}

/// The dot grid of the system, behind the whole panel.
fn dot_grid(color: Rgba) -> impl IntoElement {
    let paint = move |bounds: Bounds<Pixels>, (), window: &mut Window, _: &mut App| {
        let spacing = 14.0;
        let columns = (f32::from(bounds.size.width) / spacing) as usize;
        let rows = (f32::from(bounds.size.height) / spacing) as usize;
        for row in 1..=rows {
            for column in 1..=columns {
                let offset = point(px(column as f32 * spacing), px(row as f32 * spacing));
                window.paint_quad(fill(Bounds::new(bounds.origin + offset, size(px(1.0), px(1.0))), color));
            }
        }
    };
    canvas(|_, _, _| (), paint).absolute().size_full()
}

impl Emulator {
    fn render_header(&self, palette: Palette, cx: &mut Context<Self>) -> impl IntoElement + use<> {
        let name = self.path.file_name().unwrap_or_default().to_string_lossy().into_owned();
        let pid = self.app.as_ref().and_then(|app| app.running_pid());
        let shortcut = if cfg!(target_os = "macos") { "Cmd ." } else { "Ctrl ." };
        div()
            .flex()
            .flex_col()
            .child(
                div()
                    .flex()
                    .items_center()
                    .justify_between()
                    .child(div().text_size(px(17.0)).font_weight(FontWeight::BOLD).child("Qubix Emulator"))
                    .child(div().text_color(palette.text).child(shortcut)),
            )
            .child(
                div()
                    .mt_2()
                    .flex()
                    .items_center()
                    .justify_between()
                    .child(
                        div()
                            .flex()
                            .items_center()
                            .gap_2()
                            .child(div().size(px(7.0)).bg(if pid.is_some() { palette.highlight } else { palette.line }))
                            .child(name)
                            .child(div().text_color(palette.text).child(match pid {
                                Some(pid) => format!("PID {pid}"),
                                None if self.is_ending() => "Ending".into(),
                                None => "Exited".into(),
                            })),
                    )
                    .child(
                        chip(palette, "Restart", false)
                            .on_click(cx.listener(|emulator, _, _, cx| emulator.restart(cx))),
                    ),
            )
    }

    /// Qubix OS and the apps. Choosing one restarts the emulator with it.
    fn render_apps(&self, palette: Palette, cx: &mut Context<Self>) -> impl IntoElement + use<> {
        // Three rows, and the others behind them: the state and the events stay in view.
        let mut choices = div().id("apps").flex().flex_wrap().gap_1().max_h(px(74.0)).overflow_y_scroll();
        for choice in &self.choices {
            let name: SharedString = choice.name.clone().into();
            let path = choice.path.clone();
            let is_selected = self.path == choice.path;
            let select =
                cx.listener(move |emulator: &mut Self, _: &ClickEvent, _, cx| emulator.switch_to(path.clone(), cx));
            choices = choices.child(
                div()
                    .id(name.clone())
                    .px_2()
                    .h(px(22.0))
                    .flex()
                    .items_center()
                    .cursor_pointer()
                    .map(|this| {
                        if is_selected {
                            this.bg(palette.main).text_color(palette.text_on_main)
                        } else {
                            this.bg(palette.tile)
                                .text_color(palette.text)
                                .hover(move |style| style.text_color(palette.name))
                        }
                    })
                    .child(name)
                    .on_click(select),
            );
        }
        div().child(choices).child(
            div()
                .mt_1()
                .text_size(px(11.0))
                .text_color(palette.text)
                .child("Home's apps, then those built alone. Scroll."),
        )
    }

    fn render_appearance(&self, palette: Palette, window: &Window, cx: &mut Context<Self>) -> impl IntoElement + use<> {
        let mut skins = div().flex_1().flex().gap_2();
        for (skin, name) in [(Skin::Black, "Black"), (Skin::Gray, "Gray")] {
            let image = img(self.skin_images[skin as usize].clone()).w(px(60.0)).h(px(39.0));
            let select = cx.listener(move |emulator: &mut Self, _: &ClickEvent, _, cx| {
                emulator.skin = skin;
                cx.notify();
            });
            skins = skins.child(card(palette, name, self.skin == skin).child(image).child(name).on_click(select));
        }
        let mut themes = div().flex_1().flex().gap_2();
        for (theme, name) in THEMES.into_iter().enumerate() {
            let select = cx.listener(move |emulator: &mut Self, _: &ClickEvent, _, cx| {
                emulator.theme = theme;
                emulator.send_state(&format!("theme {name}"));
                cx.notify();
            });
            let preview = theme_preview(theme);
            let label = THEME_LABELS[theme];
            themes =
                themes.child(card(palette, label, self.theme == theme).child(preview).child(label).on_click(select));
        }
        let mut zoom = div().flex().gap_1();
        for (level, name) in crate::emulator::zoom_levels(window.scale_factor()) {
            zoom = zoom.child(chip(palette, name, self.zoom == level).on_click(cx.listener(
                move |emulator, _, window, cx| {
                    emulator.zoom = level;
                    window.resize(emulator.window_size());
                    cx.notify();
                },
            )));
        }
        let mut resolution = div().flex().gap_1();
        for (name, device_pixels) in [("Monitor", false), ("Device", true)] {
            resolution = resolution.child(chip(palette, name, self.device_pixels == device_pixels).on_click(
                cx.listener(move |emulator, _, _, cx| {
                    emulator.device_pixels = device_pixels;
                    cx.notify();
                }),
            ));
        }
        div()
            .child(div().flex().gap_2().child(skins).child(themes))
            .child(row(palette, "Zoom").mt_2().child(zoom))
            .child(row(palette, "Resolution").child(resolution))
    }

    fn render_battery(&self, palette: Palette, cx: &mut Context<Self>) -> impl IntoElement + use<> {
        let percent_per_segment = 100 / BATTERY_SEGMENTS;
        let is_low = self.battery <= LOW_BATTERY && !self.charging;
        let mut segments = div().flex().gap(px(2.0)).h(px(20.0)).p(px(3.0)).relative().bg(palette.tile);
        for index in 0..BATTERY_SEGMENTS {
            let level = (index + 1) * percent_per_segment;
            let is_filled = self.battery > index * percent_per_segment;
            let color = match (is_filled, is_low) {
                (true, true) => palette.highlight,
                (true, false) => palette.main,
                (false, _) => palette.background,
            };
            segments = segments.child(
                div()
                    .id(("battery", index as usize))
                    .when(index == 4, |this| this.debug_selector(|| "battery-25".into()))
                    .flex_1()
                    .h_full()
                    .cursor_pointer()
                    .bg(color)
                    .on_mouse_down(
                        MouseButton::Left,
                        cx.listener(move |emulator, _, _, cx| {
                            // A click on the only segment that is left empties the battery.
                            let is_last = index == 0 && emulator.battery <= level;
                            emulator.set_battery(if is_last { 0 } else { level }, cx);
                        }),
                    )
                    .on_mouse_move(cx.listener(move |emulator, event: &MouseMoveEvent, _, cx| {
                        if event.pressed_button == Some(MouseButton::Left) {
                            emulator.set_battery(level, cx);
                        }
                    })),
            );
        }
        let charging = chip(palette, "Charging", self.charging).on_click(cx.listener(|emulator, _, _, cx| {
            emulator.charging = !emulator.charging;
            for event in charger_lines(emulator.charging) {
                emulator.send_state(event);
            }
            cx.notify();
        }));
        div()
            .child(
                row(palette, "Battery").child(
                    div()
                        .flex()
                        .items_center()
                        .gap_3()
                        .child(div().text_color(palette.name).child(format!("{}%", self.battery)))
                        .child(charging),
                ),
            )
            .child(segments.children(brackets(palette.line)))
    }

    fn render_wifi(&self, palette: Palette, cx: &mut Context<Self>) -> impl IntoElement + use<> {
        let mut bars = div().flex().items_end().gap(px(3.0)).h(px(20.0));
        for strength in 1..=4u8 {
            let color = if strength <= self.wifi { palette.main } else { palette.line };
            bars = bars.child(
                // The whole height is clickable, not only the bar.
                div()
                    .id(("wifi", strength as usize))
                    .h_full()
                    .flex()
                    .items_end()
                    .cursor_pointer()
                    .child(div().w(px(12.0)).h(px(2.0 + 4.5 * f32::from(strength))).bg(color))
                    .on_click(cx.listener(move |emulator, _, _, cx| {
                        // A click on the current strength turns Wi-Fi off.
                        emulator.wifi = if emulator.wifi == strength { 0 } else { strength };
                        emulator.send_state(&format!("wifi {}", emulator.wifi));
                        cx.notify();
                    })),
            );
        }
        let label = if self.wifi == 0 { "Off".to_string() } else { format!("{} of 4", self.wifi) };
        row(palette, "Wi-Fi")
            .mt_1()
            .child(div().flex().items_center().gap_3().child(div().text_color(palette.name).child(label)).child(bars))
    }

    fn render_caps(&self, palette: Palette, cx: &mut Context<Self>) -> impl IntoElement + use<> {
        let mut caps = div().flex().gap_2();
        for (index, name) in CAPS.into_iter().enumerate() {
            let select = cx.listener(move |emulator: &mut Self, _: &ClickEvent, _, cx| {
                emulator.cap = index;
                emulator.send_state(&format!("cap {name}"));
                cx.notify();
            });
            let function = div().text_size(px(10.0)).text_color(palette.text).child(CAP_FUNCTIONS[index]);
            let label = CAP_LABELS[index];
            caps = caps.child(card(palette, label, self.cap == index).child(label).child(function).on_click(select));
        }
        let is_real = std::env::var("QUBIX_HARDWARE").is_ok_and(|value| value == "real");
        let note = if is_real { REAL_CAP_NOTE } else { CAP_NOTE };
        div()
            .child(row(palette, "Reported Cap"))
            .child(caps)
            .child(div().mt_1().text_size(px(11.0)).text_color(palette.text).child(note))
    }

    /// The switch that names the characters that are typed.
    fn render_characters(&self, palette: Palette, cx: &mut Context<Self>) -> impl IntoElement + use<> {
        let is_on = self.shows_characters;
        row(palette, "Typed Characters").child(chip(palette, if is_on { "Shown" } else { "Hidden" }, is_on).on_click(
            cx.listener(|emulator, _, _, cx| {
                emulator.show_characters(!emulator.shows_characters);
                cx.notify();
            }),
        ))
    }

    fn render_events(&self, palette: Palette) -> impl IntoElement + use<> {
        let lines = self.entries.iter().map(move |entry| {
            let color = match entry.source {
                Source::Key => palette.highlight,
                Source::State => palette.main,
                Source::App => palette.name,
                Source::Emulator => palette.text,
            };
            div()
                .flex()
                .flex_none()
                .gap_2()
                .child(div().flex_none().text_color(palette.text).opacity(0.6).child(entry.time.clone()))
                .child(div().min_w_0().text_color(color).child(entry.text.clone()))
        });
        div().relative().flex_1().min_h(px(96.0)).bg(palette.background).children(brackets(palette.line)).child(
            div()
                .size_full()
                .p_2()
                .overflow_hidden()
                .flex()
                .flex_col()
                .justify_end() // keeps the newest line visible
                .text_size(px(11.0))
                .children(lines),
        )
    }

    /// The time from an event to the new frame, as a number and as a graph.
    fn render_latency(&self, palette: Palette, cx: &mut Context<Self>) -> impl IntoElement + use<> {
        let slowest = self.latencies.iter().max().copied().unwrap_or_default().max(Duration::from_millis(20));
        let graph = div().flex().items_end().gap(px(1.0)).h(px(26.0)).children(self.latencies.iter().map(|latency| {
            let height = 26.0 * latency.as_secs_f32() / slowest.as_secs_f32();
            div().w(px(2.0)).h(px(height.max(1.0))).bg(palette.main)
        }));
        let latest = self.latencies.back().map_or("-".into(), |latency| format!("{} ms", latency.as_millis()));
        let frame = self.frame.as_ref().map_or((WIDTH, HEIGHT), |frame| (frame.width(), frame.height()));
        div()
            .mt_3()
            .flex()
            .items_end()
            .justify_between()
            .child(
                div()
                    .text_size(px(11.0))
                    .text_color(palette.text)
                    .child(format!("Frame {} x {}", frame.0, frame.1))
                    .child(div().flex().gap_1().child("Latency").child(div().text_color(palette.name).child(latest))),
            )
            .child(graph)
            .child(
                chip(palette, "Screenshot", false)
                    .on_click(cx.listener(|emulator, _, _, cx| emulator.save_screenshot(cx))),
            )
    }

    pub fn render_panel(&self, window: &Window, cx: &mut Context<Self>) -> impl IntoElement + use<> {
        let palette = Palette::of_theme(self.theme);
        div()
            .id("panel")
            .relative()
            .flex_none()
            .w(px(WIDTH_OPEN))
            .h_full()
            .bg(palette.background)
            .border_1()
            .border_color(palette.main)
            .font_family(FONT)
            .text_size(px(12.0))
            .text_color(palette.name)
            .child(dot_grid(palette.tile))
            .child(
                // Scrolls when the window is lower than the content, at small zoom levels.
                div()
                    .id("panel-content")
                    .size_full()
                    .p_3()
                    .flex()
                    .flex_col()
                    .overflow_y_scroll()
                    .child(self.render_header(palette, cx))
                    .child(heading(palette, "App"))
                    .child(self.render_apps(palette, cx))
                    .child(heading(palette, "Appearance"))
                    .child(self.render_appearance(palette, window, cx))
                    .child(heading(palette, "Device State"))
                    .child(self.render_battery(palette, cx))
                    .child(self.render_wifi(palette, cx))
                    .child(self.render_caps(palette, cx))
                    .child(heading(palette, "Events"))
                    .child(self.render_characters(palette, cx))
                    .child(self.render_events(palette))
                    .child(self.render_latency(palette, cx)),
            )
    }
}
