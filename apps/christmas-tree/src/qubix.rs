//! Bindings to the kit's C interface (kit/include/qubix.h), and a small safe layer over them.

use std::marker::PhantomData;

#[repr(C)]
#[derive(Clone, Copy, PartialEq, Eq, Debug)]
pub struct Color {
    pub r: u8,
    pub g: u8,
    pub b: u8,
}

#[repr(C)]
#[derive(Clone, Copy, PartialEq, Eq, Debug)]
pub struct Rect {
    pub x: i32,
    pub y: i32,
    pub w: i32,
    pub h: i32,
}

impl Rect {
    pub const fn new(x: i32, y: i32, w: i32, h: i32) -> Rect {
        Rect { x, y, w, h }
    }
}

/// Colour roles. Apps never use literal colours.
#[repr(C)]
pub struct Theme {
    pub main: Color,
    pub text_on_main: Color,
    pub highlight: Color,
    pub background: Color,
    pub tile: Color,
    pub selected_tile: Color,
    pub icon: Color,
    pub name: Color,
    pub text: Color,
    pub wallpaper: Color,
    pub disabled: Color,
    /// The selected tile is filled, or else framed.
    pub selected_fill: bool,
}

#[repr(C)]
#[derive(Clone, Copy)]
pub struct Status {
    pub battery: u8,
    pub charging: bool,
    pub wifi: u8,
    pub hour: u8,
    pub minute: u8,
    pub year: u16,
    pub month: u8,
    pub day: u8,
    pub uptime: u32,
    pub cap: u8,
}

#[repr(C)]
pub struct Context {
    theme: *const Theme,
    pub status: Status,
}

impl Context {
    #[cfg(test)]
    pub fn new(theme: &Theme) -> Context {
        Context {
            theme,
            status: Status {
                battery: 100,
                charging: false,
                wifi: 0,
                hour: 0,
                minute: 0,
                year: 2026,
                month: 12,
                day: 24,
                uptime: 0,
                cap: 0,
            },
        }
    }

    pub fn theme(&self) -> &Theme {
        // The kit keeps the theme alive while the frame is drawn.
        unsafe { &*self.theme }
    }
}

#[repr(C)]
#[derive(Clone, Copy, Debug)]
pub struct Key {
    pub named: u32,
    pub character: u8,
    pub down: bool,
    pub ctrl: bool,
    pub alt: bool,
    pub shift: bool,
    pub function: bool,
    pub repeat: bool,
    pub sym: bool,
}

impl Key {
    pub fn is(&self, named: u32) -> bool {
        self.named == named
    }

    /// The character of a plain key, such as 'f'. Named keys have none.
    pub fn character(&self) -> Option<char> {
        (self.named == key::CHARACTER).then_some(self.character as char)
    }

    #[cfg(test)]
    pub fn named(named: u32) -> Key {
        Key { named, character: 0, down: true, ctrl: false, alt: false, shift: false, function: false, repeat: false, sym: false }
    }

    #[cfg(test)]
    pub fn typed(character: char) -> Key {
        Key { named: key::CHARACTER, character: character as u8, down: true, ctrl: false, alt: false, shift: false, function: false, repeat: false, sym: false }
    }
}

/// Keys without a character, in the order of kit/event.zig.
pub mod key {
    pub const CHARACTER: u32 = 0;
    pub const ENTER: u32 = 1;
    pub const ESC: u32 = 2;
    pub const TAB: u32 = 3;
    pub const SPACE: u32 = 4;
    pub const BACKSPACE: u32 = 5;
    pub const DELETE: u32 = 6;
    pub const INSERT: u32 = 7;
    pub const UP: u32 = 8;
    pub const DOWN: u32 = 9;
    pub const LEFT: u32 = 10;
    pub const RIGHT: u32 = 11;
    pub const HOME: u32 = 12;
    pub const END: u32 = 13;
    pub const PGUP: u32 = 14;
    pub const PGDN: u32 = 15;
    pub const HELP: u32 = 16;
    pub const MUTE: u32 = 17;
    pub const QUIETER: u32 = 18;
    pub const LOUDER: u32 = 19;
    pub const DARKER: u32 = 20;
    pub const BRIGHTER: u32 = 21;
    pub const SCREENSHOT: u32 = 22;
    pub const PLAY: u32 = 23;
    pub const PREVIOUS: u32 = 24;
    pub const NEXT: u32 = 25;
    pub const F1: u32 = 26;
    pub const F2: u32 = 27;
    pub const F3: u32 = 28;
    pub const F4: u32 = 29;
    pub const F5: u32 = 30;
    pub const F6: u32 = 31;
    pub const F7: u32 = 32;
    pub const F8: u32 = 33;
    pub const F9: u32 = 34;
    pub const F10: u32 = 35;
    pub const F11: u32 = 36;
    pub const F12: u32 = 37;
}

/// The kit's icons, in the order of kit/icon.zig.
pub mod icon {
    pub const SETTINGS: i32 = 0;
    pub const FILES: i32 = 1;
    pub const TERMINAL: i32 = 2;
    pub const NETWORK: i32 = 3;
    pub const SSH: i32 = 4;
    pub const KEYBOARD: i32 = 5;
    pub const GPS: i32 = 6;
    pub const MESSAGES: i32 = 7;
    pub const LISTENER: i32 = 8;
    pub const NFC: i32 = 9;
    pub const WIDGETS: i32 = 10;
    pub const DRAWING: i32 = 11;
    pub const STYLE: i32 = 12;
    pub const RUNTIME: i32 = 13;
    pub const RECIPES: i32 = 14;
    pub const ACTIONS: i32 = 15;
    pub const FIELDS: i32 = 16;
    pub const NAVIGATION: i32 = 17;
    pub const FEEDBACK: i32 = 18;
    pub const VIEWS: i32 = 19;
    pub const DATA: i32 = 20;
    pub const HOME: i32 = 21;
    pub const APPS: i32 = 22;
    pub const SHARE: i32 = 23;
    pub const SENSORS: i32 = 24;
    pub const TOOLS: i32 = 25;
}

pub const WIDTH: i32 = 320;
pub const HEIGHT: i32 = 170;

#[derive(Clone, Copy)]
pub enum Font {
    Small = 0,
    Mono = 1,
    Clock = 2,
}

/// A key and its action, for the hint bar.
#[derive(Clone, Copy)]
pub struct Hint<'a> {
    pub key: &'a str,
    pub action: &'a str,
}

#[repr(C)]
struct RawHint {
    key: *const u8,
    key_length: usize,
    action: *const u8,
    action_length: usize,
}

/// The kit's canvas. Only the kit creates one.
#[repr(C)]
pub struct RawCanvas {
    _private: [u8; 0],
}

extern "C" {
    fn qubix_fill(canvas: *mut RawCanvas, rect: Rect, color: Color);
    fn qubix_stroke(canvas: *mut RawCanvas, rect: Rect, thickness: i32, color: Color);
    fn qubix_stroke_corners(canvas: *mut RawCanvas, rect: Rect, length: i32, color: Color);
    fn qubix_fill_polygon(canvas: *mut RawCanvas, xy: *const f32, corners: usize, color: Color);
    fn qubix_canvas_scale(canvas: *const RawCanvas) -> u32;
    fn qubix_image(canvas: *mut RawCanvas, rect: Rect, rgb: *const u8);
    fn qubix_text(canvas: *mut RawCanvas, font: u32, x: i32, y: i32, text: *const u8, length: usize, color: Color);
    fn qubix_text_width(font: u32, length: usize) -> i32;
    fn qubix_text_height(font: u32) -> i32;
    fn qubix_icon(canvas: *mut RawCanvas, icon: i32, x: i32, y: i32, color: Color);
    fn qubix_background(canvas: *mut RawCanvas);
    fn qubix_wallpaper(canvas: *mut RawCanvas, area: Rect);
    fn qubix_title_bar(canvas: *mut RawCanvas, title: *const u8, length: usize);
    fn qubix_title_bar_status(canvas: *mut RawCanvas, title: *const u8, length: usize, status: *const Status);
    fn qubix_hint_bar(canvas: *mut RawCanvas, hints: *const RawHint, count: usize, pages: u32, page: u32);
    fn qubix_tile(canvas: *mut RawCanvas, rect: Rect, icon: i32, name: *const u8, length: usize, selected: bool);
    fn qubix_list_item(canvas: *mut RawCanvas, rect: Rect, icon: i32, name: *const u8, length: usize, selected: bool);
    fn qubix_text_field(
        canvas: *mut RawCanvas,
        rect: Rect,
        prompt: *const u8,
        prompt_length: usize,
        text: *const u8,
        length: usize,
    );
}

/// The width of text in a font. Every character has the same advance.
pub fn text_width(text: &str) -> i32 {
    unsafe { qubix_text_width(Font::Mono as u32, text.len()) }
}

/// The height of a capital letter in the mono font: text drawn at y covers y to y + this.
pub fn text_height() -> i32 {
    unsafe { qubix_text_height(Font::Mono as u32) }
}

/// Draws into the frame that the kit is rendering. It lives only during qubix_app_render.
pub struct Canvas<'frame> {
    raw: *mut RawCanvas,
    _frame: PhantomData<&'frame mut RawCanvas>,
}

impl Canvas<'_> {
    pub fn new(raw: *mut RawCanvas) -> Self {
        Canvas { raw, _frame: PhantomData }
    }

    pub fn fill(&mut self, rect: Rect, color: Color) {
        unsafe { qubix_fill(self.raw, rect, color) }
    }

    pub fn stroke(&mut self, rect: Rect, thickness: i32, color: Color) {
        unsafe { qubix_stroke(self.raw, rect, thickness, color) }
    }

    pub fn corners(&mut self, rect: Rect, length: i32, color: Color) {
        unsafe { qubix_stroke_corners(self.raw, rect, length, color) }
    }

    /// A convex polygon, given as x and y pairs.
    pub fn polygon(&mut self, xy: &[f32], color: Color) {
        unsafe { qubix_fill_polygon(self.raw, xy.as_ptr(), xy.len() / 2, color) }
    }

    /// An image of RGB triples, one for each logical pixel of rect, row by row.
    pub fn image(&mut self, rect: Rect, rgb: &[u8]) {
        if rect.w > 0 && rect.h > 0 && rgb.len() >= (rect.w * rect.h * 3) as usize {
            unsafe { qubix_image(self.raw, rect, rgb.as_ptr()) }
        }
    }

    pub fn scale(&self) -> u32 {
        unsafe { qubix_canvas_scale(self.raw) }
    }

    pub fn text(&mut self, x: i32, y: i32, text: &str, color: Color) {
        self.text_in(Font::Mono, x, y, text, color);
    }

    pub fn text_in(&mut self, font: Font, x: i32, y: i32, text: &str, color: Color) {
        unsafe { qubix_text(self.raw, font as u32, x, y, text.as_ptr(), text.len(), color) }
    }

    pub fn text_right(&mut self, right: i32, y: i32, text: &str, color: Color) {
        self.text(right - text_width(text), y, text, color);
    }

    pub fn icon(&mut self, icon: i32, x: i32, y: i32, color: Color) {
        unsafe { qubix_icon(self.raw, icon, x, y, color) }
    }

    pub fn background(&mut self) {
        unsafe { qubix_background(self.raw) }
    }

    pub fn wallpaper(&mut self, area: Rect) {
        unsafe { qubix_wallpaper(self.raw, area) }
    }

    pub fn title_bar(&mut self, title: &str) {
        unsafe { qubix_title_bar(self.raw, title.as_ptr(), title.len()) }
    }

    pub fn title_bar_status(&mut self, title: &str, status: &Status) {
        unsafe { qubix_title_bar_status(self.raw, title.as_ptr(), title.len(), status) }
    }

    pub fn hint_bar(&mut self, hints: &[Hint], pages: u32, page: u32) {
        let raw: Vec<RawHint> = hints
            .iter()
            .map(|hint| RawHint {
                key: hint.key.as_ptr(),
                key_length: hint.key.len(),
                action: hint.action.as_ptr(),
                action_length: hint.action.len(),
            })
            .collect();
        unsafe { qubix_hint_bar(self.raw, raw.as_ptr(), raw.len(), pages, page) }
    }

    pub fn tile(&mut self, rect: Rect, icon: i32, name: &str, selected: bool) {
        unsafe { qubix_tile(self.raw, rect, icon, name.as_ptr(), name.len(), selected) }
    }

    /// A list row. Without an icon the name moves left.
    pub fn list_item(&mut self, rect: Rect, icon: Option<i32>, name: &str, selected: bool) {
        unsafe { qubix_list_item(self.raw, rect, icon.unwrap_or(-1), name.as_ptr(), name.len(), selected) }
    }

    pub fn text_field(&mut self, rect: Rect, prompt: &str, text: &str) {
        unsafe { qubix_text_field(self.raw, rect, prompt.as_ptr(), prompt.len(), text.as_ptr(), text.len()) }
    }
}

/// Stand-ins for the kit, so that cargo test runs without it. Text is 8 pixels a character.
#[cfg(test)]
mod stand_ins {
    use super::*;

    #[no_mangle]
    extern "C" fn qubix_fill(_: *mut RawCanvas, _: Rect, _: Color) {}
    #[no_mangle]
    extern "C" fn qubix_stroke(_: *mut RawCanvas, _: Rect, _: i32, _: Color) {}
    #[no_mangle]
    extern "C" fn qubix_stroke_corners(_: *mut RawCanvas, _: Rect, _: i32, _: Color) {}
    #[no_mangle]
    extern "C" fn qubix_fill_polygon(_: *mut RawCanvas, _: *const f32, _: usize, _: Color) {}
    #[no_mangle]
    extern "C" fn qubix_image(_: *mut RawCanvas, _: Rect, _: *const u8) {}
    #[no_mangle]
    extern "C" fn qubix_canvas_scale(_: *const RawCanvas) -> u32 {
        1
    }
    #[no_mangle]
    extern "C" fn qubix_text(_: *mut RawCanvas, _: u32, _: i32, _: i32, _: *const u8, _: usize, _: Color) {}
    #[no_mangle]
    extern "C" fn qubix_text_width(_: u32, length: usize) -> i32 {
        length as i32 * 8
    }
    #[no_mangle]
    extern "C" fn qubix_text_height(_: u32) -> i32 {
        10
    }
    #[no_mangle]
    extern "C" fn qubix_icon(_: *mut RawCanvas, _: i32, _: i32, _: i32, _: Color) {}
    #[no_mangle]
    extern "C" fn qubix_background(_: *mut RawCanvas) {}
    #[no_mangle]
    extern "C" fn qubix_wallpaper(_: *mut RawCanvas, _: Rect) {}
    #[no_mangle]
    extern "C" fn qubix_title_bar(_: *mut RawCanvas, _: *const u8, _: usize) {}
    #[no_mangle]
    extern "C" fn qubix_title_bar_status(_: *mut RawCanvas, _: *const u8, _: usize, _: *const Status) {}
    #[no_mangle]
    extern "C" fn qubix_hint_bar(_: *mut RawCanvas, _: *const RawHint, _: usize, _: u32, _: u32) {}
    #[no_mangle]
    extern "C" fn qubix_tile(_: *mut RawCanvas, _: Rect, _: i32, _: *const u8, _: usize, _: bool) {}
    #[no_mangle]
    extern "C" fn qubix_list_item(_: *mut RawCanvas, _: Rect, _: i32, _: *const u8, _: usize, _: bool) {}
    #[no_mangle]
    extern "C" fn qubix_text_field(_: *mut RawCanvas, _: Rect, _: *const u8, _: usize, _: *const u8, _: usize) {}
}
