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
#[derive(Clone, Copy)]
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
        Key { named, character: 0, down: true, ctrl: false, alt: false }
    }

    #[cfg(test)]
    pub fn typed(character: char) -> Key {
        Key { named: key::CHARACTER, character: character as u8, down: true, ctrl: false, alt: false }
    }
}

/// Keys without a character, in the order of kit/event.zig.
pub mod key {
    /// The names that kit/event.zig gives the keys, such as "backspace".
    const NAMES: [&str; 38] = [
        "character",
        "enter",
        "esc",
        "tab",
        "space",
        "backspace",
        "delete",
        "insert",
        "up",
        "down",
        "left",
        "right",
        "home",
        "end",
        "pgup",
        "pgdn",
        "help",
        "mute",
        "quieter",
        "louder",
        "darker",
        "brighter",
        "screenshot",
        "play",
        "previous",
        "next",
        "f1",
        "f2",
        "f3",
        "f4",
        "f5",
        "f6",
        "f7",
        "f8",
        "f9",
        "f10",
        "f11",
        "f12",
    ];

    pub fn name(named: u32) -> &'static str {
        NAMES.get(named as usize).copied().unwrap_or("")
    }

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

/// A day of the calendar.
#[repr(C)]
#[derive(Clone, Copy, PartialEq, Eq, Debug)]
pub struct Date {
    pub year: u16,
    pub month: u8,
    pub day: u8,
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
    fn qubix_frame_size(canvas: *const RawCanvas) -> usize;
    fn qubix_clear(canvas: *mut RawCanvas, color: Color);
    fn qubix_blend_pixel(canvas: *mut RawCanvas, x: i32, y: i32, color: Color, alpha: u8);
    fn qubix_image(canvas: *mut RawCanvas, rect: Rect, rgb: *const u8);
    fn qubix_text(canvas: *mut RawCanvas, font: u32, x: i32, y: i32, text: *const u8, length: usize, color: Color);
    fn qubix_text_width(font: u32, length: usize) -> i32;
    fn qubix_text_measure(font: u32, text: *const u8, length: usize) -> i32;
    fn qubix_text_height(font: u32) -> i32;
    fn qubix_icon(canvas: *mut RawCanvas, icon: i32, x: i32, y: i32, color: Color);
    fn qubix_icon_count() -> u32;
    fn qubix_icon_name(icon: i32, length: *mut usize) -> *const u8;
    fn qubix_theme_count() -> u32;
    fn qubix_theme_name(index: u32, length: *mut usize) -> *const u8;
    fn qubix_theme_builtin(index: u32, theme: *mut Theme) -> bool;
    fn qubix_theme_parse(
        source: *const u8,
        length: usize,
        theme: *mut Theme,
        error: *mut *const u8,
        error_length: *mut usize,
    ) -> bool;
    fn qubix_date_from_days(days: u32) -> Date;
    fn qubix_date_weekday(date: Date, length: *mut usize) -> *const u8;
    fn qubix_date_print(date: Date, buffer: *mut u8) -> usize;
    fn qubix_background(canvas: *mut RawCanvas);
    fn qubix_dots(canvas: *mut RawCanvas);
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
    fn qubix_field_open(limit: usize, wrap: bool) -> i32;
    fn qubix_field_close(field: i32);
    fn qubix_field_key(field: i32, key: Key) -> u32;
    fn qubix_field_text(field: i32, length: *mut usize) -> *const u8;
    fn qubix_field_set_text(field: i32, text: *const u8, length: usize);
    fn qubix_field_composing(field: i32) -> bool;
    fn qubix_field_leave(field: i32);
    fn qubix_field_label(field: i32, length: *mut usize) -> *const u8;
    fn qubix_field_draw(canvas: *mut RawCanvas, field: i32, rect: Rect, prompt: *const u8, prompt_length: usize);
    fn qubix_field_hints(field: i32, hints: *mut RawHint, room: usize) -> usize;
}

/// The width of text in a font. Every character has the same advance, and a Chinese one
/// takes two.
pub fn text_width(text: &str) -> i32 {
    width_in(Font::Mono, text)
}

pub fn width_in(font: Font, text: &str) -> i32 {
    unsafe { qubix_text_measure(font as u32, text.as_ptr(), text.len()) }
}

/// The advance of one character in a font.
pub fn advance(font: Font) -> i32 {
    unsafe { qubix_text_width(font as u32, 1) }
}

/// The height of a capital letter in a font.
pub fn cap_height(font: Font) -> i32 {
    unsafe { qubix_text_height(font as u32) }
}

/// Text that the kit keeps for the life of the program, given as a pointer and a length.
fn kept(text: *const u8, length: usize) -> &'static str {
    if text.is_null() {
        return "";
    }
    // The kit's names are ASCII and live in its static memory.
    std::str::from_utf8(unsafe { std::slice::from_raw_parts(text, length) }).unwrap_or("")
}

pub fn icon_count() -> i32 {
    unsafe { qubix_icon_count() as i32 }
}

/// The name of an icon in kit/icon.zig, such as "settings".
pub fn icon_name(icon: i32) -> &'static str {
    let mut length = 0;
    let text = unsafe { qubix_icon_name(icon, &mut length) };
    kept(text, length)
}

/// The themes that come with the system, by index.
pub fn theme_count() -> u32 {
    unsafe { qubix_theme_count() }
}

pub fn theme_name(index: u32) -> &'static str {
    let mut length = 0;
    let text = unsafe { qubix_theme_name(index, &mut length) };
    kept(text, length)
}

pub fn builtin_theme(index: u32) -> Option<Theme> {
    let mut theme = std::mem::MaybeUninit::<Theme>::uninit();
    // The kit fills the whole theme when it returns true.
    unsafe { qubix_theme_builtin(index, theme.as_mut_ptr()).then(|| theme.assume_init()) }
}

/// Reads a theme file. A mistake comes back as its name, such as "MissingRole".
pub fn parse_theme(source: &str) -> Result<Theme, &'static str> {
    let mut theme = std::mem::MaybeUninit::<Theme>::uninit();
    let mut error: *const u8 = std::ptr::null();
    let mut error_length = 0;
    let parsed =
        unsafe { qubix_theme_parse(source.as_ptr(), source.len(), theme.as_mut_ptr(), &mut error, &mut error_length) };
    if parsed {
        Ok(unsafe { theme.assume_init() })
    } else {
        Err(kept(error, error_length))
    }
}

impl Date {
    /// The day that is this many days after Jan 1, 1970.
    pub fn from_days(days: u32) -> Date {
        unsafe { qubix_date_from_days(days) }
    }

    pub fn weekday(self) -> &'static str {
        let mut length = 0;
        let text = unsafe { qubix_date_weekday(self, &mut length) };
        kept(text, length)
    }

    /// The date as the system writes it, such as "Dec 18, 2026".
    pub fn print(self) -> String {
        let mut buffer = [0u8; 12];
        let length = unsafe { qubix_date_print(self, buffer.as_mut_ptr()) };
        String::from_utf8_lossy(&buffer[..length.min(12)]).into_owned()
    }
}

/// What a text field did with a key. The app acts on the keys it ignored.
#[derive(Clone, Copy, PartialEq, Eq, Debug)]
pub enum FieldOutcome {
    Ignored,
    Used,
    Changed,
}

/// A text field with English and Pinyin input, kept by the kit: Ctrl+Space switches. Pass it
/// every key, releases too. It closes when dropped.
pub struct Field {
    id: i32,
}

impl Field {
    /// A field for at most `limit` bytes of UTF-8, wrapped over lines or on one. None when
    /// eight are open.
    pub fn new(limit: usize, wrap: bool) -> Option<Field> {
        let id = unsafe { qubix_field_open(limit, wrap) };
        (id >= 0).then_some(Field { id })
    }

    pub fn key(&mut self, key: Key) -> FieldOutcome {
        match unsafe { qubix_field_key(self.id, key) } {
            2 => FieldOutcome::Changed,
            1 => FieldOutcome::Used,
            _ => FieldOutcome::Ignored,
        }
    }

    pub fn text(&self) -> &str {
        let mut length = 0;
        let text = unsafe { qubix_field_text(self.id, &mut length) };
        if text.is_null() {
            return "";
        }
        // The kit keeps the text valid UTF-8 until the field changes, which needs &mut self.
        std::str::from_utf8(unsafe { std::slice::from_raw_parts(text, length) }).unwrap_or("")
    }

    pub fn set_text(&mut self, text: &str) {
        unsafe { qubix_field_set_text(self.id, text.as_ptr(), text.len()) }
    }

    /// Whether a word is being spelled in Pinyin.
    pub fn composing(&self) -> bool {
        unsafe { qubix_field_composing(self.id) }
    }

    /// Drops a word being spelled, when the field loses focus.
    pub fn leave(&mut self) {
        unsafe { qubix_field_leave(self.id) }
    }

    /// "EN" or "CN", for the title.
    pub fn label(&self) -> &'static str {
        let mut length = 0;
        let text = unsafe { qubix_field_label(self.id, &mut length) };
        kept(text, length)
    }

    /// The hints while a word is spelled; none for the app's own.
    pub fn hints(&self) -> Vec<Hint<'static>> {
        let mut raw: [RawHint; 4] = std::array::from_fn(|_| RawHint {
            key: std::ptr::null(),
            key_length: 0,
            action: std::ptr::null(),
            action_length: 0,
        });
        let count = unsafe { qubix_field_hints(self.id, raw.as_mut_ptr(), raw.len()) };
        raw[..count.min(raw.len())]
            .iter()
            .map(|hint| Hint { key: kept(hint.key, hint.key_length), action: kept(hint.action, hint.action_length) })
            .collect()
    }
}

impl Drop for Field {
    fn drop(&mut self) {
        unsafe { qubix_field_close(self.id) }
    }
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

    /// The size of one frame in RGB565 at the current scale, in bytes.
    pub fn frame_size(&self) -> usize {
        unsafe { qubix_frame_size(self.raw) }
    }

    pub fn clear(&mut self, color: Color) {
        unsafe { qubix_clear(self.raw, color) }
    }

    /// Mixes color into one real pixel, not a logical one: alpha 0 leaves it, 255 replaces it.
    pub fn blend_pixel(&mut self, x: i32, y: i32, color: Color, alpha: u8) {
        unsafe { qubix_blend_pixel(self.raw, x, y, color, alpha) }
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

    /// The grid of dots of the background, without its colour.
    pub fn dots(&mut self) {
        unsafe { qubix_dots(self.raw) }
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

    /// A field with its text, and the candidates of a word being spelled over what is near.
    pub fn field(&mut self, field: &Field, rect: Rect, prompt: &str) {
        unsafe { qubix_field_draw(self.raw, field.id, rect, prompt.as_ptr(), prompt.len()) }
    }
}

/// Stand-ins for the kit, so that cargo test runs without it. Text is 8 pixels a character.
#[cfg(test)]
pub mod stand_ins {
    use super::*;

    const GREY: Color = Color { r: 128, g: 128, b: 128 };

    /// A theme for tests, with one colour in every role.
    pub const THEME: Theme = Theme {
        main: GREY,
        text_on_main: GREY,
        highlight: GREY,
        background: GREY,
        tile: GREY,
        selected_tile: GREY,
        icon: GREY,
        name: GREY,
        text: GREY,
        wallpaper: GREY,
        selected_fill: true,
    };

    /// A context as the kit gives it to render, for a theme.
    pub fn context(theme: &Theme) -> Context {
        Context {
            theme,
            status: Status {
                battery: 82,
                charging: false,
                wifi: 3,
                hour: 14,
                minute: 7,
                year: 2026,
                month: 12,
                day: 19,
                uptime: 192,
                cap: 0,
            },
        }
    }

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
    extern "C" fn qubix_frame_size(_: *const RawCanvas) -> usize {
        320 * 170 * 2
    }
    #[no_mangle]
    extern "C" fn qubix_clear(_: *mut RawCanvas, _: Color) {}
    #[no_mangle]
    extern "C" fn qubix_blend_pixel(_: *mut RawCanvas, _: i32, _: i32, _: Color, _: u8) {}
    #[no_mangle]
    extern "C" fn qubix_text_height(_: u32) -> i32 {
        10
    }
    #[no_mangle]
    extern "C" fn qubix_icon(_: *mut RawCanvas, _: i32, _: i32, _: i32, _: Color) {}
    #[no_mangle]
    extern "C" fn qubix_icon_count() -> u32 {
        26
    }
    #[no_mangle]
    extern "C" fn qubix_icon_name(_: i32, length: *mut usize) -> *const u8 {
        unsafe { *length = 4 };
        b"icon".as_ptr()
    }
    #[no_mangle]
    extern "C" fn qubix_theme_count() -> u32 {
        2
    }
    #[no_mangle]
    extern "C" fn qubix_theme_name(_: u32, length: *mut usize) -> *const u8 {
        unsafe { *length = 5 };
        b"theme".as_ptr()
    }
    #[no_mangle]
    extern "C" fn qubix_theme_builtin(index: u32, theme: *mut Theme) -> bool {
        if index >= 2 {
            return false;
        }
        unsafe { *theme = THEME };
        true
    }
    #[no_mangle]
    extern "C" fn qubix_theme_parse(
        _: *const u8,
        _: usize,
        theme: *mut Theme,
        _: *mut *const u8,
        _: *mut usize,
    ) -> bool {
        unsafe { *theme = THEME };
        true
    }
    #[no_mangle]
    extern "C" fn qubix_date_from_days(_: u32) -> Date {
        Date { year: 1970, month: 1, day: 1 }
    }
    #[no_mangle]
    extern "C" fn qubix_date_weekday(_: Date, length: *mut usize) -> *const u8 {
        unsafe { *length = 8 };
        b"Thursday".as_ptr()
    }
    #[no_mangle]
    extern "C" fn qubix_date_print(_: Date, buffer: *mut u8) -> usize {
        let text = b"Jan 1, 1970";
        unsafe { std::ptr::copy_nonoverlapping(text.as_ptr(), buffer, text.len()) };
        text.len()
    }
    #[no_mangle]
    extern "C" fn qubix_background(_: *mut RawCanvas) {}
    #[no_mangle]
    extern "C" fn qubix_dots(_: *mut RawCanvas) {}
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
    #[no_mangle]
    extern "C" fn qubix_text_measure(_: u32, _: *const u8, length: usize) -> i32 {
        length as i32 * 8
    }
    #[no_mangle]
    extern "C" fn qubix_field_open(_: usize, _: bool) -> i32 {
        -1
    }
    #[no_mangle]
    extern "C" fn qubix_field_close(_: i32) {}
    #[no_mangle]
    extern "C" fn qubix_field_key(_: i32, _: Key) -> u32 {
        0
    }
    #[no_mangle]
    extern "C" fn qubix_field_text(_: i32, length: *mut usize) -> *const u8 {
        unsafe { *length = 0 };
        b"".as_ptr()
    }
    #[no_mangle]
    extern "C" fn qubix_field_set_text(_: i32, _: *const u8, _: usize) {}
    #[no_mangle]
    extern "C" fn qubix_field_composing(_: i32) -> bool {
        false
    }
    #[no_mangle]
    extern "C" fn qubix_field_leave(_: i32) {}
    #[no_mangle]
    extern "C" fn qubix_field_label(_: i32, length: *mut usize) -> *const u8 {
        unsafe { *length = 2 };
        b"EN".as_ptr()
    }
    #[no_mangle]
    extern "C" fn qubix_field_draw(_: *mut RawCanvas, _: i32, _: Rect, _: *const u8, _: usize) {}
    #[no_mangle]
    extern "C" fn qubix_field_hints(_: i32, _: *mut RawHint, _: usize) -> usize {
        0
    }
}
