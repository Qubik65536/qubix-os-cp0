//! Bindings to the kit's C interface (kit/include/qubix.h), and a small safe layer over them.

use std::cell::{Cell, UnsafeCell};
use std::ffi::c_void;
use std::fmt;
use std::marker::PhantomData;
use std::mem::MaybeUninit;
use std::ops::Deref;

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

// The Ui: screens built from elements, as kit/ui/ui.zig builds them. The kit keeps the elements
// of a frame and copies their text, so nothing here allocates.

/// A colour role of the theme. Elements take roles, never colours, so every screen follows the
/// theme. The order is that of Theme.
#[derive(Clone, Copy, PartialEq, Eq, Debug)]
pub enum Role {
    Main,
    TextOnMain,
    Highlight,
    Background,
    Tile,
    SelectedTile,
    Icon,
    Name,
    Text,
    Wallpaper,
}

impl Role {
    /// The role of disabled parts: their text, icons and lines.
    pub const MUTED: Role = Role::Wallpaper;

    pub fn of(self, theme: &Theme) -> Color {
        match self {
            Role::Main => theme.main,
            Role::TextOnMain => theme.text_on_main,
            Role::Highlight => theme.highlight,
            Role::Background => theme.background,
            Role::Tile => theme.tile,
            Role::SelectedTile => theme.selected_tile,
            Role::Icon => theme.icon,
            Role::Name => theme.name,
            Role::Text => theme.text,
            Role::Wallpaper => theme.wallpaper,
        }
    }
}

/// The spacing scale: gaps and padding are one of these steps, so screens line up. A drawing
/// that needs another distance says so with Px, as in .gap(Space::Px(5)).
#[derive(Clone, Copy, PartialEq, Eq, Debug)]
pub enum Space {
    None,
    /// Between a frame and what it holds.
    Tiny,
    /// Between small parts that belong together, such as a key and its action.
    Small,
    /// Inside a box, from its edge to its text; between the lines of a group.
    Medium,
    /// Between groups, and inside dialogs.
    Large,
    Px(i32),
}

impl Space {
    pub const fn pixels(self) -> i32 {
        match self {
            Space::None => 0,
            Space::Tiny => 2,
            Space::Small => 4,
            Space::Medium => 8,
            Space::Large => 12,
            Space::Px(amount) => amount,
        }
    }
}

/// Distances on the four sides, in pixels.
#[derive(Clone, Copy, Default, PartialEq, Eq, Debug)]
pub struct Sides {
    pub top: i32,
    pub right: i32,
    pub bottom: i32,
    pub left: i32,
}

impl Sides {
    pub const fn all(space: Space) -> Sides {
        let amount = space.pixels();
        Sides { top: amount, right: amount, bottom: amount, left: amount }
    }

    /// Left and right.
    pub const fn x(space: Space) -> Sides {
        Sides { top: 0, right: space.pixels(), bottom: 0, left: space.pixels() }
    }

    /// Top and bottom.
    pub const fn y(space: Space) -> Sides {
        Sides { top: space.pixels(), right: 0, bottom: space.pixels(), left: 0 }
    }
}

/// Where children sit across the direction of their parent: at its start, centre or end, or
/// stretched over the whole width of a column or height of a row.
#[derive(Clone, Copy, PartialEq, Eq, Debug)]
pub enum Align {
    Stretch,
    Start,
    Center,
    End,
}

/// How children share the free room along the direction of their parent.
#[derive(Clone, Copy, PartialEq, Eq, Debug)]
pub enum Justify {
    Start,
    Center,
    End,
    Between,
}

#[derive(Clone, Copy, PartialEq, Eq, Debug)]
pub enum Corner {
    TopLeft,
    TopRight,
    BottomLeft,
    BottomRight,
}

#[derive(Clone, Copy, Default, PartialEq, Eq, Debug)]
pub enum TabStyle {
    /// Tabs over a panel, as for documents: each as wide as its name.
    #[default]
    Plain,
    /// Equal parts across the width, the chosen one filled, as for the states of a control.
    Segmented,
}

/// The movement keys: F, X, Z and C or the arrows, Enter and Esc.
#[derive(Clone, Copy, PartialEq, Eq, Debug)]
pub enum Nav {
    Up,
    Down,
    Left,
    Right,
    Enter,
    Back,
}

/// How a list scrolls once the selection reaches the end of the rows in view.
#[repr(u32)]
#[derive(Clone, Copy, PartialEq, Eq, Debug)]
pub enum Scroll {
    /// The selection is on the last row in view, as on Home and in Search.
    LastRow = 0,
    /// The view moves only as far as it must to keep the selection in it.
    AsNeeded = 1,
}

/// The selection of a list of rows, one under the other, and the rows in view. The app passes
/// the number of rows with each key, so a list that a filter shortens never has a selection
/// past its end.
#[repr(C)]
#[derive(Clone, Copy, PartialEq, Eq, Debug)]
pub struct ListState {
    pub selected: u32,
    /// How many rows show at once; 0 shows every row.
    pub rows: u32,
    /// The first row in view, which Scroll::AsNeeded keeps between keys.
    pub top: u32,
    pub scroll: Scroll,
    /// Up at the top goes to the bottom, and down at the bottom to the top.
    pub wrap: bool,
    /// A text field takes the letters, so only the arrows move.
    pub typing: bool,
}

/// What a key did to a list.
#[derive(Clone, Copy, PartialEq, Eq, Debug)]
pub enum ListEvent {
    /// The selection moved to this row.
    Select(usize),
    /// Enter, on this row.
    Confirm(usize),
    /// Esc.
    Cancel,
}

/// The chosen one of a few options side by side, such as tabs or the states of a demo.
#[repr(C)]
#[derive(Clone, Copy, PartialEq, Eq, Debug)]
pub struct TabsState {
    pub selected: u32,
    /// Past the last comes the first again.
    pub wrap: bool,
    /// F/X and up/down move, for options one above the other. Otherwise Z/C and left/right.
    pub vertical: bool,
    /// Shown muted. Keys don't change it, but say why.
    pub disabled: bool,
}

#[derive(Clone, Copy, PartialEq, Eq, Debug)]
pub enum TabsEvent {
    Select(usize),
    /// A key would have changed the tab, but the tabs are disabled.
    Disabled,
}

/// Text as the C interface passes it.
#[repr(C)]
#[derive(Clone, Copy)]
struct RawString {
    text: *const u8,
    length: usize,
}

impl RawString {
    fn of(text: &str) -> RawString {
        RawString { text: text.as_ptr(), length: text.len() }
    }
}

/// A row of a list as the C interface passes it.
#[repr(C)]
#[derive(Clone, Copy)]
struct RawListEntry {
    label: RawString,
    value: RawString,
    icon: i32,
}

type PaintFunction = extern "C" fn(canvas: *mut RawCanvas, rect: Rect, theme: *const Theme, data: *mut c_void);

extern "C" {
    fn qubix_ui_begin(canvas: *mut RawCanvas);
    fn qubix_ui_end();
    fn qubix_ui_root() -> i32;
    fn qubix_ui_title(title: *const u8, length: usize);
    fn qubix_ui_status(status: *const Status);
    fn qubix_ui_hint(key: *const u8, key_length: usize, action: *const u8, action_length: usize);
    fn qubix_ui_pages(count: u32, current: u32);
    fn qubix_ui_notification(message: *const u8, length: usize);
    fn qubix_ui_dialog(
        message: *const u8,
        length: usize,
        answers: *const RawString,
        count: usize,
        focus: *const TabsState,
    );
    fn qubix_ui_column() -> i32;
    fn qubix_ui_row() -> i32;
    fn qubix_ui_box() -> i32;
    fn qubix_ui_spacer() -> i32;
    fn qubix_ui_text(text: *const u8, length: usize) -> i32;
    fn qubix_ui_icon(icon: i32) -> i32;
    fn qubix_ui_paint(paint: PaintFunction, data: *mut c_void) -> i32;
    fn qubix_element_child(parent: i32, child: i32) -> i32;
    fn qubix_element_gap(element: i32, space: i32) -> i32;
    fn qubix_element_padding(element: i32, top: i32, right: i32, bottom: i32, left: i32) -> i32;
    fn qubix_element_width(element: i32, width: i32) -> i32;
    fn qubix_element_height(element: i32, height: i32) -> i32;
    fn qubix_element_fill_width(element: i32) -> i32;
    fn qubix_element_fill_height(element: i32) -> i32;
    fn qubix_element_width_percent(element: i32, percent: u8) -> i32;
    fn qubix_element_grow(element: i32) -> i32;
    fn qubix_element_alignment(element: i32, alignment: u32) -> i32;
    fn qubix_element_justify(element: i32, justify: u32) -> i32;
    fn qubix_element_center(element: i32) -> i32;
    fn qubix_element_background(element: i32, role: u32) -> i32;
    fn qubix_element_border(element: i32, role: u32) -> i32;
    fn qubix_element_border_width(element: i32, width: i32) -> i32;
    fn qubix_element_corners(element: i32, role: u32) -> i32;
    fn qubix_element_color(element: i32, role: u32) -> i32;
    fn qubix_element_font(element: i32, font: u32) -> i32;
    fn qubix_element_disabled(element: i32, disabled: bool) -> i32;
    fn qubix_element_clip(element: i32) -> i32;
    fn qubix_element_at(element: i32, corner: u32, x: i32, y: i32) -> i32;
    fn qubix_element_wrap(element: i32) -> i32;
    fn qubix_element_ellipsis(element: i32) -> i32;
    fn qubix_nav(key: Key) -> u32;
    fn qubix_list_key(state: *mut ListState, key: Key, count: usize) -> u32;
    fn qubix_list_first(state: *const ListState, count: usize) -> u32;
    fn qubix_tabs_key(state: *mut TabsState, key: Key, count: usize) -> u32;
    fn qubix_tabs_next(state: *mut TabsState, count: usize) -> u32;
    fn qubix_ui_list(state: *const ListState, items: *const RawListEntry, count: usize, scroll_bar: bool) -> i32;
    fn qubix_ui_list_row(item: RawListEntry, selected: bool) -> i32;
    fn qubix_ui_tabs(state: *const TabsState, labels: *const RawString, count: usize, style: u32) -> i32;
    fn qubix_ui_button(label: *const u8, length: usize, primary: bool, disabled: bool) -> i32;
    fn qubix_ui_checkbox(label: *const u8, length: usize, checked: bool, mixed: bool, disabled: bool) -> i32;
    fn qubix_ui_radio(label: *const u8, length: usize, chosen: bool, disabled: bool) -> i32;
    fn qubix_ui_toggle_switch(on: bool, label: *const u8, length: usize, disabled: bool) -> i32;
    fn qubix_ui_slider(percent: u8, disabled: bool) -> i32;
    fn qubix_ui_progress(percent: u8, caption: *const u8, length: usize, muted: bool) -> i32;
    fn qubix_ui_badge(count: u32, dot: bool, disabled: bool) -> i32;
    fn qubix_ui_key_badge(key: *const u8, length: usize) -> i32;
    fn qubix_ui_empty_state(message: *const u8, length: usize, detail: *const u8, detail_length: usize) -> i32;
    fn qubix_ui_spinner(angle: f32, running: bool) -> i32;
    fn qubix_ui_input(field: i32, prompt: *const u8, length: usize) -> i32;
    fn qubix_ui_scroll_bar(first: u32, visible: u32, total: u32) -> i32;
    fn qubix_ui_tile(icon: i32, name: *const u8, length: usize, selected: bool) -> i32;
    fn qubix_ui_description_list(
        labels: *const RawString,
        values: *const RawString,
        count: usize,
        selected: i32,
    ) -> i32;
}

/// The movement key that a key is, if any. Modifiers are not looked at: an app that gives
/// Ctrl+C a job of its own checks for it first.
pub fn nav(key: &Key) -> Option<Nav> {
    match unsafe { qubix_nav(*key) } {
        1 => Some(Nav::Up),
        2 => Some(Nav::Down),
        3 => Some(Nav::Left),
        4 => Some(Nav::Right),
        5 => Some(Nav::Enter),
        6 => Some(Nav::Back),
        _ => None,
    }
}

impl ListState {
    pub const fn new() -> ListState {
        ListState { selected: 0, rows: 0, top: 0, scroll: Scroll::LastRow, wrap: false, typing: false }
    }

    /// Moves the selection for a key, in a list of count rows, and says what happened.
    pub fn handle_key(&mut self, key: &Key, count: usize) -> Option<ListEvent> {
        match unsafe { qubix_list_key(self, *key, count) } {
            1 => Some(ListEvent::Select(self.selected as usize)),
            2 => Some(ListEvent::Confirm(self.selected as usize)),
            3 => Some(ListEvent::Cancel),
            _ => None,
        }
    }

    /// The first row in view, in a list of count rows.
    pub fn first(&self, count: usize) -> usize {
        unsafe { qubix_list_first(self, count) as usize }
    }
}

impl Default for ListState {
    fn default() -> Self {
        ListState::new()
    }
}

impl TabsState {
    pub const fn new() -> TabsState {
        TabsState { selected: 0, wrap: true, vertical: false, disabled: false }
    }

    fn event(code: u32, selected: u32) -> Option<TabsEvent> {
        match code {
            1 => Some(TabsEvent::Select(selected as usize)),
            2 => Some(TabsEvent::Disabled),
            _ => None,
        }
    }

    pub fn handle_key(&mut self, key: &Key, count: usize) -> Option<TabsEvent> {
        let code = unsafe { qubix_tabs_key(self, *key, count) };
        TabsState::event(code, self.selected)
    }

    /// The next tab, as Ctrl+Tab gives in Editor.
    pub fn next(&mut self, count: usize) -> Option<TabsEvent> {
        let code = unsafe { qubix_tabs_next(self, count) };
        TabsState::event(code, self.selected)
    }
}

impl Default for TabsState {
    fn default() -> Self {
        TabsState::new()
    }
}

/// One element of the frame being built: a box, text, an icon or a component. The kit gives
/// it out as a number that is valid until the frame ends, and the lifetime keeps it in its
/// frame. Each method returns the element, so calls chain, as in
/// `ui.row().gap(Space::Small).background(Role::Tile).child(ui.text("Hello"))`.
#[derive(Clone, Copy, PartialEq, Eq, Debug)]
pub struct Element<'frame> {
    id: i32,
    // Invariant, so that an element of one frame never passes for one of another.
    frame: PhantomData<fn(&'frame ()) -> &'frame ()>,
}

/// What child and add take: an element, an Option of one for a child that shows only
/// sometimes, or an array of them.
pub trait Child<'frame> {
    fn attach(self, parent: Element<'frame>);
}

impl<'frame> Child<'frame> for Element<'frame> {
    fn attach(self, parent: Element<'frame>) {
        unsafe { qubix_element_child(parent.id, self.id) };
    }
}

impl<'frame, C: Child<'frame>> Child<'frame> for Option<C> {
    fn attach(self, parent: Element<'frame>) {
        if let Some(child) = self {
            child.attach(parent);
        }
    }
}

impl<'frame, C: Child<'frame>, const N: usize> Child<'frame> for [C; N] {
    fn attach(self, parent: Element<'frame>) {
        for child in self {
            child.attach(parent);
        }
    }
}

impl<'frame> Element<'frame> {
    fn of(id: i32) -> Self {
        Element { id, frame: PhantomData }
    }

    /// Adds a child, or each of an array. An element that has a parent already stays where it is.
    pub fn child(self, child: impl Child<'frame>) -> Self {
        child.attach(self);
        self
    }

    /// Adds the children of an array, as child does.
    pub fn children(self, children: impl Child<'frame>) -> Self {
        self.child(children)
    }

    pub fn gap(self, amount: Space) -> Self {
        unsafe { qubix_element_gap(self.id, amount.pixels()) };
        self
    }

    pub fn padding(self, amount: Space) -> Self {
        self.padding_sides(Sides::all(amount))
    }

    /// Padding that differs between sides. It replaces all four, as the C interface sets them
    /// together.
    pub fn padding_sides(self, sides: Sides) -> Self {
        unsafe { qubix_element_padding(self.id, sides.top, sides.right, sides.bottom, sides.left) };
        self
    }

    pub fn width(self, amount: i32) -> Self {
        unsafe { qubix_element_width(self.id, amount) };
        self
    }

    pub fn height(self, amount: i32) -> Self {
        unsafe { qubix_element_height(self.id, amount) };
        self
    }

    pub fn size(self, width: i32, height: i32) -> Self {
        self.width(width).height(height)
    }

    pub fn fill_width(self) -> Self {
        unsafe { qubix_element_fill_width(self.id) };
        self
    }

    pub fn fill_height(self) -> Self {
        unsafe { qubix_element_fill_height(self.id) };
        self
    }

    /// A part of the width its parent has inside, from 0 to 100.
    pub fn width_percent(self, percent: u8) -> Self {
        unsafe { qubix_element_width_percent(self.id, percent.min(100)) };
        self
    }

    /// Takes the free room along the parent's direction, shared with other growing children.
    pub fn grow(self) -> Self {
        unsafe { qubix_element_grow(self.id) };
        self
    }

    /// Where the children sit across this element's direction.
    pub fn alignment(self, value: Align) -> Self {
        unsafe { qubix_element_alignment(self.id, value as u32) };
        self
    }

    /// How the children share the free room along this element's direction.
    pub fn justify(self, value: Justify) -> Self {
        unsafe { qubix_element_justify(self.id, value as u32) };
        self
    }

    /// Puts the children in the middle, both ways.
    pub fn center(self) -> Self {
        unsafe { qubix_element_center(self.id) };
        self
    }

    pub fn background(self, role: Role) -> Self {
        unsafe { qubix_element_background(self.id, role as u32) };
        self
    }

    /// A line of one pixel around the inside edge.
    pub fn border(self, role: Role) -> Self {
        unsafe { qubix_element_border(self.id, role as u32) };
        self
    }

    pub fn border_width(self, amount: i32) -> Self {
        unsafe { qubix_element_border_width(self.id, amount) };
        self
    }

    /// The four short corner lines that tiles and fields have.
    pub fn corners(self, role: Role) -> Self {
        unsafe { qubix_element_corners(self.id, role as u32) };
        self
    }

    /// The colour of text and icons, here and in children that don't set their own.
    pub fn color(self, role: Role) -> Self {
        unsafe { qubix_element_color(self.id, role as u32) };
        self
    }

    pub fn font(self, font: Font) -> Self {
        unsafe { qubix_element_font(self.id, font as u32) };
        self
    }

    /// Text, icons, borders and corners in the muted role, here and in every child.
    pub fn disabled(self, disabled: bool) -> Self {
        unsafe { qubix_element_disabled(self.id, disabled) };
        self
    }

    /// Cuts what the children draw at this element's edge.
    pub fn clip(self) -> Self {
        unsafe { qubix_element_clip(self.id) };
        self
    }

    /// Takes the element out of the flow and puts it in a corner of its parent, this far in.
    pub fn at(self, corner: Corner, x: Space, y: Space) -> Self {
        unsafe { qubix_element_at(self.id, corner as u32, x.pixels(), y.pixels()) };
        self
    }

    /// Text: breaks lines at spaces to fit the width.
    pub fn wrap(self) -> Self {
        unsafe { qubix_element_wrap(self.id) };
        self
    }

    /// Text: a line that is too long ends in "...".
    pub fn ellipsis(self) -> Self {
        unsafe { qubix_element_ellipsis(self.id) };
        self
    }
}

/// The most bytes that print keeps.
const PRINTED_ROOM: usize = 128;

/// Text formatted for one frame, such as "60%", kept on the stack. Longer text is cut at a
/// character.
pub struct Printed {
    bytes: [u8; PRINTED_ROOM],
    length: usize,
}

impl Printed {
    /// The same text with A to Z in lowercase, as titles are.
    pub fn lowercase(mut self) -> Printed {
        self.bytes[..self.length].make_ascii_lowercase();
        self
    }
}

impl fmt::Write for Printed {
    fn write_str(&mut self, text: &str) -> fmt::Result {
        let mut cut = text.len().min(PRINTED_ROOM - self.length);
        while !text.is_char_boundary(cut) {
            cut -= 1;
        }
        self.bytes[self.length..self.length + cut].copy_from_slice(&text.as_bytes()[..cut]);
        self.length += cut;
        if cut < text.len() {
            Err(fmt::Error)
        } else {
            Ok(())
        }
    }
}

impl Deref for Printed {
    type Target = str;

    fn deref(&self) -> &str {
        // write_str cuts only at characters, so the bytes are always UTF-8.
        std::str::from_utf8(&self.bytes[..self.length]).unwrap_or("")
    }
}

/// One row of a list: a name, and optionally an icon before it and a value at its right end.
#[derive(Clone, Copy, Default, PartialEq, Eq, Debug)]
pub struct ListItem<'a> {
    pub label: &'a str,
    pub value: Option<&'a str>,
    pub icon: Option<i32>,
}

/// What a list shows: names, or ListItems with values and icons.
pub trait ListRow {
    fn item(&self) -> ListItem<'_>;
}

impl ListRow for &str {
    fn item(&self) -> ListItem<'_> {
        ListItem { label: self, value: None, icon: None }
    }
}

impl ListRow for ListItem<'_> {
    fn item(&self) -> ListItem<'_> {
        *self
    }
}

impl RawListEntry {
    fn of(item: ListItem) -> RawListEntry {
        RawListEntry {
            label: RawString::of(item.label),
            value: RawString::of(item.value.unwrap_or("")),
            icon: item.icon.unwrap_or(-1),
        }
    }
}

/// The most labels of tabs, a description list or a dialog that the kit takes.
const MAX_LABELS: usize = 32;
/// The most rows of a list that are drawn at once. More never fit on the screen.
const MAX_ROWS: usize = 32;
/// Room for the drawings of a frame, which paint copies.
const PAINT_ROOM: usize = 1024;

/// Texts as the C interface takes them, and how many fit.
fn raw_strings(texts: &[&str]) -> ([RawString; MAX_LABELS], usize) {
    let mut raw = [RawString::of(""); MAX_LABELS];
    for (into, text) in raw.iter_mut().zip(texts) {
        *into = RawString::of(text);
    }
    (raw, texts.len().min(MAX_LABELS))
}

/// Calls a drawing that paint copied into the frame.
extern "C" fn painted<F: Fn(&mut Canvas, Rect, &Theme)>(
    canvas: *mut RawCanvas,
    rect: Rect,
    theme: *const Theme,
    data: *mut c_void,
) {
    // data is the copy that paint made, which lives until the frame ends; the kit calls this
    // before then, with a theme that lives as long.
    let draw = unsafe { &*(data as *const F) };
    draw(&mut Canvas::new(canvas), rect, unsafe { &*theme });
}

#[repr(C, align(16))]
struct PaintRoom([MaybeUninit<u8>; PAINT_ROOM]);

#[derive(Clone, Copy, Default)]
pub struct ListOptions {
    /// A thin bar right of the rows that shows which part of a longer list is in view.
    pub scroll_bar: bool,
}

#[derive(Clone, Copy, Default)]
pub struct TabsOptions {
    pub style: TabStyle,
}

#[derive(Clone, Copy, Default)]
pub struct ButtonOptions {
    /// Filled, for the action most people take.
    pub primary: bool,
    pub disabled: bool,
}

#[derive(Clone, Copy, Default)]
pub struct CheckboxOptions {
    pub checked: bool,
    /// Only some of a group are on.
    pub mixed: bool,
    pub disabled: bool,
}

#[derive(Clone, Copy, Default)]
pub struct RadioOptions {
    pub chosen: bool,
    pub disabled: bool,
}

#[derive(Clone, Copy, Default)]
pub struct SwitchOptions<'a> {
    pub label: &'a str,
    pub disabled: bool,
}

#[derive(Clone, Copy, Default)]
pub struct SliderOptions {
    pub disabled: bool,
}

#[derive(Clone, Copy, Default)]
pub struct ProgressOptions<'a> {
    /// A line under the bar, such as "60%".
    pub caption: &'a str,
    pub muted: bool,
}

#[derive(Clone, Copy, Default)]
pub struct BadgeOptions {
    /// A dot instead of the count.
    pub dot: bool,
    pub disabled: bool,
}

#[derive(Clone, Copy, Default)]
pub struct EmptyStateOptions<'a> {
    /// What is missing and how to fix it, under the message.
    pub detail: &'a str,
}

#[derive(Clone, Copy, Default)]
pub struct DescriptionListOptions {
    /// The row whose label is marked.
    pub selected: Option<usize>,
}

/// What an app builds a screen with, in its view: elements, the bars and what goes over
/// them. The kit lays the frame out and paints it when the view returns.
pub struct Ui<'frame> {
    theme: Theme,
    /// What the title bar shows. A view may change it.
    pub status: Status,
    paint_room: UnsafeCell<PaintRoom>,
    paint_used: Cell<usize>,
    frame: PhantomData<fn(&'frame ()) -> &'frame ()>,
}

impl<'frame> Ui<'frame> {
    /// Builds a frame over what the canvas has: build makes the elements, then the kit lays
    /// them out, paints them and draws the bars, dialogs and notifications on top.
    pub fn frame(canvas: &mut Canvas, context: &Context, build: impl for<'f> FnOnce(&mut Ui<'f>)) {
        unsafe { qubix_ui_begin(canvas.raw) };
        let mut ui = Ui {
            theme: *context.theme(),
            status: context.status,
            paint_room: UnsafeCell::new(PaintRoom([MaybeUninit::uninit(); PAINT_ROOM])),
            paint_used: Cell::new(0),
            frame: PhantomData,
        };
        build(&mut ui);
        // The drawings that paint copied are called here, while ui still holds them.
        unsafe {
            qubix_ui_status(&ui.status);
            qubix_ui_end();
        }
    }

    pub fn theme(&self) -> &Theme {
        &self.theme
    }

    /// The column that fills the screen between the bars, with the standard padding and gap.
    pub fn root(&self) -> Element<'frame> {
        Element::of(unsafe { qubix_ui_root() })
    }

    /// Puts elements on the screen, from the top down: one, or an array of them.
    pub fn add(&self, items: impl Child<'frame>) {
        items.attach(self.root());
    }

    /// The title bar, with the device status on its right.
    pub fn title(&self, title: &str) {
        unsafe { qubix_ui_title(title.as_ptr(), title.len()) }
    }

    /// A key and what it does, for the hint bar. Hints that don't fit are left out from the end.
    pub fn hint(&self, key: &str, action: &str) {
        unsafe { qubix_ui_hint(key.as_ptr(), key.len(), action.as_ptr(), action.len()) }
    }

    pub fn hints(&self, all: &[Hint]) {
        for hint in all {
            self.hint(hint.key, hint.action);
        }
    }

    /// The page dots at the right end of the hint bar.
    pub fn pages(&self, count: u32, current: u32) {
        unsafe { qubix_ui_pages(count, current) }
    }

    /// A question over the screen, with a button for each answer. The focused button is the
    /// one that the state has selected; Z/C move it, as on any tabs.
    pub fn dialog(&self, message: &str, answers: &[&str], focus: &TabsState) {
        let (raw, count) = raw_strings(answers);
        unsafe { qubix_ui_dialog(message.as_ptr(), message.len(), raw.as_ptr(), count, focus) }
    }

    /// A short message over the top of the screen, such as one that just arrived.
    pub fn notification(&self, message: &str) {
        unsafe { qubix_ui_notification(message.as_ptr(), message.len()) }
    }

    /// Children one under the other.
    pub fn column(&self) -> Element<'frame> {
        Element::of(unsafe { qubix_ui_column() })
    }

    /// Children side by side.
    pub fn row(&self) -> Element<'frame> {
        Element::of(unsafe { qubix_ui_row() })
    }

    /// An empty box, for a shape or a colour.
    pub fn box_(&self) -> Element<'frame> {
        Element::of(unsafe { qubix_ui_box() })
    }

    /// An empty box that grows: it pushes what follows it to the end.
    pub fn spacer(&self) -> Element<'frame> {
        Element::of(unsafe { qubix_ui_spacer() })
    }

    /// A line of text, one line box high, or several with wrap. The kit copies the text.
    pub fn text(&self, text: &str) -> Element<'frame> {
        Element::of(unsafe { qubix_ui_text(text.as_ptr(), text.len()) })
    }

    /// Text formatted on the stack, such as ui.print(format_args!("{}%", done)).
    pub fn print(&self, arguments: fmt::Arguments) -> Printed {
        let mut printed = Printed { bytes: [0; PRINTED_ROOM], length: 0 };
        // Text that doesn't fit is cut, which is all an error here means.
        let _ = fmt::write(&mut printed, arguments);
        printed
    }

    /// Formatted text, as an element.
    pub fn textf(&self, arguments: fmt::Arguments) -> Element<'frame> {
        self.text(&self.print(arguments))
    }

    pub fn icon(&self, icon: i32) -> Element<'frame> {
        Element::of(unsafe { qubix_ui_icon(icon) })
    }

    /// A drawing of the app's own, such as a chart or a game, in the rect that layout gives
    /// it. The closure is copied into the frame, so it takes what it draws by value. Give it a
    /// size, or let it grow: on its own it has none.
    pub fn paint<F>(&self, draw: F) -> Element<'frame>
    where
        F: Fn(&mut Canvas, Rect, &Theme) + Copy + 'static,
    {
        let start = self.paint_used.get().next_multiple_of(std::mem::align_of::<F>());
        let end = start + std::mem::size_of::<F>();
        if std::mem::align_of::<F>() > 16 || end > PAINT_ROOM {
            return self.box_();
        }
        // The room is aligned to 16 and start to F, and nothing else uses these bytes. F is
        // Copy, so it needs no drop.
        let at = unsafe { (self.paint_room.get() as *mut u8).add(start) as *mut F };
        unsafe { at.write(draw) };
        self.paint_used.set(end);
        Element::of(unsafe { qubix_ui_paint(painted::<F>, at as *mut c_void) })
    }

    /// The rows in view of a list: names, or ListItems with values and icons. The state says
    /// which is selected and how many rows show.
    pub fn list<T: ListRow>(&self, state: &ListState, items: &[T], options: ListOptions) -> Element<'frame> {
        let first = state.first(items.len());
        let shown = if state.rows == 0 { items.len() } else { (first + state.rows as usize).min(items.len()) - first };
        let shown = shown.min(MAX_ROWS);
        let mut entries = [RawListEntry::of(ListItem::default()); MAX_ROWS];
        for (entry, item) in entries.iter_mut().zip(&items[first..first + shown]) {
            *entry = RawListEntry::of(item.item());
        }
        // Only the rows in view go to the kit, which draws all it gets.
        let window = ListState { selected: state.selected.saturating_sub(first as u32), rows: 0, top: 0, ..*state };
        let column = Element::of(unsafe { qubix_ui_list(&window, entries.as_ptr(), shown, false) });
        if options.scroll_bar && shown < items.len() {
            let bar = self.scroll_bar(first, shown, items.len());
            column.child(bar.at(Corner::TopRight, Space::Px(-3), Space::None).fill_height());
        }
        column
    }

    /// A row as lists draw it.
    pub fn list_row(&self, item: ListItem, selected: bool) -> Element<'frame> {
        Element::of(unsafe { qubix_ui_list_row(RawListEntry::of(item), selected) })
    }

    /// Several options side by side, the chosen one marked. TabsState handles their keys.
    pub fn tabs(&self, state: &TabsState, labels: &[&str], options: TabsOptions) -> Element<'frame> {
        let (raw, count) = raw_strings(labels);
        Element::of(unsafe { qubix_ui_tabs(state, raw.as_ptr(), count, options.style as u32) })
    }

    /// A button. The primary one is filled; a disabled one is muted.
    pub fn button(&self, label: &str, options: ButtonOptions) -> Element<'frame> {
        Element::of(unsafe { qubix_ui_button(label.as_ptr(), label.len(), options.primary, options.disabled) })
    }

    /// Marks an item for inclusion.
    pub fn checkbox(&self, label: &str, options: CheckboxOptions) -> Element<'frame> {
        let CheckboxOptions { checked, mixed, disabled } = options;
        Element::of(unsafe { qubix_ui_checkbox(label.as_ptr(), label.len(), checked, mixed, disabled) })
    }

    /// One of several choices.
    pub fn radio(&self, label: &str, options: RadioOptions) -> Element<'frame> {
        Element::of(unsafe { qubix_ui_radio(label.as_ptr(), label.len(), options.chosen, options.disabled) })
    }

    /// A setting that applies at once. The word after it repeats the position, even disabled.
    pub fn toggle_switch(&self, on: bool, options: SwitchOptions) -> Element<'frame> {
        let label = options.label;
        Element::of(unsafe { qubix_ui_toggle_switch(on, label.as_ptr(), label.len(), options.disabled) })
    }

    /// A value from 0 to 100 on a track, as wide as its parent lets it be.
    pub fn slider(&self, percent: u8, options: SliderOptions) -> Element<'frame> {
        Element::of(unsafe { qubix_ui_slider(percent, options.disabled) })
    }

    /// How much of a known amount of work is done, with an optional caption under the bar.
    pub fn progress(&self, percent: u8, options: ProgressOptions) -> Element<'frame> {
        let caption = options.caption;
        Element::of(unsafe { qubix_ui_progress(percent, caption.as_ptr(), caption.len(), options.muted) })
    }

    /// A count that waits, such as unread messages: 99+ above 99, a dot when compact, nothing at 0.
    pub fn badge(&self, count: u32, options: BadgeOptions) -> Element<'frame> {
        Element::of(unsafe { qubix_ui_badge(count, options.dot, options.disabled) })
    }

    /// A key as the hint bar shows it.
    pub fn key_badge(&self, key: &str) -> Element<'frame> {
        Element::of(unsafe { qubix_ui_key_badge(key.as_ptr(), key.len()) })
    }

    /// What a list says when nothing is in it, and how to get out of it.
    pub fn empty_state(&self, message: &str, options: EmptyStateOptions) -> Element<'frame> {
        let detail = options.detail;
        Element::of(unsafe { qubix_ui_empty_state(message.as_ptr(), message.len(), detail.as_ptr(), detail.len()) })
    }

    /// Eight diamonds in a ring; the lit one turns while work of unknown length runs.
    pub fn spinner(&self, angle: f32, running: bool) -> Element<'frame> {
        Element::of(unsafe { qubix_ui_spinner(angle, running) })
    }

    /// A text field. It has the keys, so its hints replace the app's while a word is spelled,
    /// and its candidates show over what is below it.
    pub fn input(&self, field: &Field, prompt: &str) -> Element<'frame> {
        Element::of(unsafe { qubix_ui_input(field.id, prompt.as_ptr(), prompt.len()) })
    }

    /// Which part of a long list is in view. Nothing when all of it is.
    pub fn scroll_bar(&self, first: usize, visible: usize, total: usize) -> Element<'frame> {
        Element::of(unsafe { qubix_ui_scroll_bar(first as u32, visible as u32, total as u32) })
    }

    /// A tile of Home: an icon and a name.
    pub fn tile(&self, icon: i32, name: &str, selected: bool) -> Element<'frame> {
        Element::of(unsafe { qubix_ui_tile(icon, name.as_ptr(), name.len(), selected) })
    }

    /// Labels and values in two columns, one pair to a line, the values lined up.
    pub fn description_list(
        &self,
        labels: &[&str],
        values: &[&str],
        options: DescriptionListOptions,
    ) -> Element<'frame> {
        let (labels, label_count) = raw_strings(labels);
        let (values, value_count) = raw_strings(values);
        let selected = options.selected.map_or(-1, |row| row as i32);
        Element::of(unsafe {
            qubix_ui_description_list(labels.as_ptr(), values.as_ptr(), label_count.min(value_count), selected)
        })
    }
}

/// Stand-ins for the kit, so that cargo test runs without it. Text is 8 pixels a character.
#[cfg(test)]
pub mod stand_ins {
    use super::*;
    use std::cell::RefCell;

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
    fn text_of(text: *const u8, length: usize) -> String {
        if length == 0 {
            return String::new();
        }
        String::from_utf8_lossy(unsafe { std::slice::from_raw_parts(text, length) }).into_owned()
    }

    thread_local! {
        /// The text of each open field, by number. A key types a character or deletes one.
        static FIELDS: RefCell<Vec<Option<String>>> = const { RefCell::new(Vec::new()) };
    }

    fn with_field<R>(field: i32, use_text: impl FnOnce(&mut String) -> R) -> Option<R> {
        FIELDS.with_borrow_mut(|fields| fields.get_mut(field as usize)?.as_mut().map(use_text))
    }

    #[no_mangle]
    extern "C" fn qubix_field_open(_: usize, _: bool) -> i32 {
        FIELDS.with_borrow_mut(|fields| {
            fields.push(Some(String::new()));
            fields.len() as i32 - 1
        })
    }
    #[no_mangle]
    extern "C" fn qubix_field_close(field: i32) {
        FIELDS.with_borrow_mut(|fields| fields.get_mut(field as usize).map(Option::take));
    }
    #[no_mangle]
    extern "C" fn qubix_field_key(field: i32, key: Key) -> u32 {
        if !key.down || key.ctrl || key.alt {
            return 0;
        }
        with_field(field, |text| match key.named {
            key::CHARACTER => {
                text.push(key.character as char);
                2
            }
            key::BACKSPACE => {
                text.pop();
                2
            }
            _ => 0,
        })
        .unwrap_or(0)
    }
    #[no_mangle]
    extern "C" fn qubix_field_text(field: i32, length: *mut usize) -> *const u8 {
        // The text stays where it is until the field changes, as in the kit.
        let (text, size) = with_field(field, |text| (text.as_ptr(), text.len())).unwrap_or((b"".as_ptr(), 0));
        unsafe { *length = size };
        text
    }
    #[no_mangle]
    extern "C" fn qubix_field_set_text(field: i32, text: *const u8, length: usize) {
        let new = text_of(text, length);
        with_field(field, |text| *text = new);
    }
    #[no_mangle]
    extern "C" fn qubix_field_draw(_: *mut RawCanvas, _: i32, _: Rect, _: *const u8, _: usize) {}
    #[no_mangle]
    extern "C" fn qubix_field_hints(_: i32, _: *mut RawHint, _: usize) -> usize {
        0
    }

    // The Ui. A frame keeps what was built, so that tests can look at it.

    /// An element that a stand-in frame made: what it is, its text, its parent and its style.
    #[derive(Clone, Default, Debug)]
    pub struct Built {
        pub kind: &'static str,
        pub text: String,
        pub parent: Option<usize>,
        pub style: Vec<(&'static str, i32)>,
    }

    /// What a stand-in frame built, and the calls for the whole screen, such as "title find".
    #[derive(Default)]
    pub struct Frame {
        pub elements: Vec<Built>,
        pub calls: Vec<String>,
        root: Option<usize>,
        paints: Vec<(PaintFunction, usize)>,
    }

    thread_local! {
        static FRAME: RefCell<Frame> = RefCell::new(Frame::default());
    }

    /// Reads what the last frame on this thread built.
    pub fn built<R>(read: impl FnOnce(&Frame) -> R) -> R {
        FRAME.with_borrow(read)
    }

    fn strings_of(strings: *const RawString, count: usize) -> String {
        let all = if count == 0 { &[][..] } else { unsafe { std::slice::from_raw_parts(strings, count) } };
        all.iter().map(|string| text_of(string.text, string.length)).collect::<Vec<_>>().join(",")
    }

    fn make(kind: &'static str, text: String) -> i32 {
        FRAME.with_borrow_mut(|frame| {
            frame.elements.push(Built { kind, text, ..Built::default() });
            frame.elements.len() as i32 - 1
        })
    }

    fn style(element: i32, name: &'static str, value: i32) -> i32 {
        FRAME.with_borrow_mut(|frame| {
            if let Some(found) = frame.elements.get_mut(element as usize) {
                found.style.push((name, value));
            }
        });
        element
    }

    fn call(text: String) {
        FRAME.with_borrow_mut(|frame| frame.calls.push(text));
    }

    #[no_mangle]
    extern "C" fn qubix_ui_begin(_: *mut RawCanvas) {
        FRAME.with_borrow_mut(|frame| *frame = Frame::default());
    }
    #[no_mangle]
    extern "C" fn qubix_ui_end() {
        // As in the kit, drawings run when the frame is laid out.
        let paints = FRAME.with_borrow_mut(|frame| std::mem::take(&mut frame.paints));
        for (paint, data) in paints {
            paint(std::ptr::null_mut(), Rect::new(0, 0, 20, 10), &THEME, data as *mut c_void);
        }
        call("end".to_string());
    }
    #[no_mangle]
    extern "C" fn qubix_ui_root() -> i32 {
        if let Some(root) = FRAME.with_borrow(|frame| frame.root) {
            return root as i32;
        }
        let root = make("root", String::new());
        FRAME.with_borrow_mut(|frame| frame.root = Some(root as usize));
        root
    }
    #[no_mangle]
    extern "C" fn qubix_ui_title(title: *const u8, length: usize) {
        call(format!("title {}", text_of(title, length)));
    }
    #[no_mangle]
    extern "C" fn qubix_ui_status(status: *const Status) {
        let status = unsafe { &*status };
        call(format!("status {} {}", status.battery, status.wifi));
    }
    #[no_mangle]
    extern "C" fn qubix_ui_hint(key: *const u8, key_length: usize, action: *const u8, action_length: usize) {
        call(format!("hint {} {}", text_of(key, key_length), text_of(action, action_length)));
    }
    #[no_mangle]
    extern "C" fn qubix_ui_pages(count: u32, current: u32) {
        call(format!("pages {count} {current}"));
    }
    #[no_mangle]
    extern "C" fn qubix_ui_notification(message: *const u8, length: usize) {
        call(format!("notification {}", text_of(message, length)));
    }
    #[no_mangle]
    extern "C" fn qubix_ui_dialog(
        message: *const u8,
        length: usize,
        answers: *const RawString,
        count: usize,
        _: *const TabsState,
    ) {
        call(format!("dialog {} {}", text_of(message, length), strings_of(answers, count)));
    }
    #[no_mangle]
    extern "C" fn qubix_ui_column() -> i32 {
        make("column", String::new())
    }
    #[no_mangle]
    extern "C" fn qubix_ui_row() -> i32 {
        make("row", String::new())
    }
    #[no_mangle]
    extern "C" fn qubix_ui_box() -> i32 {
        make("box", String::new())
    }
    #[no_mangle]
    extern "C" fn qubix_ui_spacer() -> i32 {
        make("spacer", String::new())
    }
    #[no_mangle]
    extern "C" fn qubix_ui_text(text: *const u8, length: usize) -> i32 {
        make("text", text_of(text, length))
    }
    #[no_mangle]
    extern "C" fn qubix_ui_icon(icon: i32) -> i32 {
        make("icon", icon.to_string())
    }
    #[no_mangle]
    extern "C" fn qubix_ui_paint(paint: PaintFunction, data: *mut c_void) -> i32 {
        FRAME.with_borrow_mut(|frame| frame.paints.push((paint, data as usize)));
        make("paint", String::new())
    }
    #[no_mangle]
    extern "C" fn qubix_element_child(parent: i32, child: i32) -> i32 {
        FRAME.with_borrow_mut(|frame| {
            let count = frame.elements.len();
            if let Some(found) = frame.elements.get_mut(child as usize) {
                if found.parent.is_none() && (parent as usize) < count && parent != child {
                    found.parent = Some(parent as usize);
                }
            }
        });
        parent
    }
    #[no_mangle]
    extern "C" fn qubix_element_gap(element: i32, space: i32) -> i32 {
        style(element, "gap", space)
    }
    #[no_mangle]
    extern "C" fn qubix_element_padding(element: i32, top: i32, right: i32, bottom: i32, left: i32) -> i32 {
        style(element, "padding", top * 1000000 + right * 10000 + bottom * 100 + left)
    }
    #[no_mangle]
    extern "C" fn qubix_element_width(element: i32, width: i32) -> i32 {
        style(element, "width", width)
    }
    #[no_mangle]
    extern "C" fn qubix_element_height(element: i32, height: i32) -> i32 {
        style(element, "height", height)
    }
    #[no_mangle]
    extern "C" fn qubix_element_fill_width(element: i32) -> i32 {
        style(element, "fill_width", 1)
    }
    #[no_mangle]
    extern "C" fn qubix_element_fill_height(element: i32) -> i32 {
        style(element, "fill_height", 1)
    }
    #[no_mangle]
    extern "C" fn qubix_element_width_percent(element: i32, percent: u8) -> i32 {
        style(element, "width_percent", percent.into())
    }
    #[no_mangle]
    extern "C" fn qubix_element_grow(element: i32) -> i32 {
        style(element, "grow", 1)
    }
    #[no_mangle]
    extern "C" fn qubix_element_alignment(element: i32, alignment: u32) -> i32 {
        style(element, "alignment", alignment as i32)
    }
    #[no_mangle]
    extern "C" fn qubix_element_justify(element: i32, justify: u32) -> i32 {
        style(element, "justify", justify as i32)
    }
    #[no_mangle]
    extern "C" fn qubix_element_center(element: i32) -> i32 {
        style(element, "center", 1)
    }
    #[no_mangle]
    extern "C" fn qubix_element_background(element: i32, role: u32) -> i32 {
        style(element, "background", role as i32)
    }
    #[no_mangle]
    extern "C" fn qubix_element_border(element: i32, role: u32) -> i32 {
        style(element, "border", role as i32)
    }
    #[no_mangle]
    extern "C" fn qubix_element_border_width(element: i32, width: i32) -> i32 {
        style(element, "border_width", width)
    }
    #[no_mangle]
    extern "C" fn qubix_element_corners(element: i32, role: u32) -> i32 {
        style(element, "corners", role as i32)
    }
    #[no_mangle]
    extern "C" fn qubix_element_color(element: i32, role: u32) -> i32 {
        style(element, "color", role as i32)
    }
    #[no_mangle]
    extern "C" fn qubix_element_font(element: i32, font: u32) -> i32 {
        style(element, "font", font as i32)
    }
    #[no_mangle]
    extern "C" fn qubix_element_disabled(element: i32, disabled: bool) -> i32 {
        style(element, "disabled", disabled.into())
    }
    #[no_mangle]
    extern "C" fn qubix_element_clip(element: i32) -> i32 {
        style(element, "clip", 1)
    }
    #[no_mangle]
    extern "C" fn qubix_element_at(element: i32, corner: u32, x: i32, y: i32) -> i32 {
        style(element, "at", corner as i32 * 10000 + x * 100 + y)
    }
    #[no_mangle]
    extern "C" fn qubix_element_wrap(element: i32) -> i32 {
        style(element, "wrap", 1)
    }
    #[no_mangle]
    extern "C" fn qubix_element_ellipsis(element: i32) -> i32 {
        style(element, "ellipsis", 1)
    }

    /// The movement keys, as kit/ui/keys.zig reads them: 1 up to 6 back, 0 for none.
    fn nav_code(key: &Key, arrows_only: bool) -> u32 {
        match key.named {
            key::UP => 1,
            key::DOWN => 2,
            key::LEFT => 3,
            key::RIGHT => 4,
            key::ENTER => 5,
            key::ESC => 6,
            key::CHARACTER if !arrows_only => match key.character {
                b'f' => 1,
                b'x' => 2,
                b'z' => 3,
                b'c' => 4,
                _ => 0,
            },
            _ => 0,
        }
    }

    #[no_mangle]
    extern "C" fn qubix_nav(key: Key) -> u32 {
        nav_code(&key, false)
    }
    #[no_mangle]
    extern "C" fn qubix_list_key(state: *mut ListState, key: Key, count: usize) -> u32 {
        let state = unsafe { &mut *state };
        let count = count as u32;
        if !key.down {
            return 0;
        }
        state.selected = state.selected.min(count.saturating_sub(1));
        match nav_code(&key, state.typing) {
            1 if state.selected > 0 => state.selected -= 1,
            1 if state.wrap && count > 1 => state.selected = count - 1,
            2 if state.selected + 1 < count => state.selected += 1,
            2 if state.wrap && count > 1 => state.selected = 0,
            5 if count > 0 => return 2,
            6 => return 3,
            _ => return 0,
        }
        1
    }
    #[no_mangle]
    extern "C" fn qubix_list_first(state: *const ListState, count: usize) -> u32 {
        let state = unsafe { &*state };
        let count = count as u32;
        if state.rows == 0 {
            return 0;
        }
        let selected = state.selected.min(count.saturating_sub(1));
        (selected + 1).saturating_sub(state.rows).min(count.saturating_sub(state.rows))
    }
    fn tabs_move(state: &mut TabsState, forward: bool, count: u32) -> u32 {
        if count == 0 {
            return 0;
        }
        if state.disabled {
            return 2;
        }
        state.selected = match (forward, state.selected) {
            (true, selected) if selected + 1 < count => selected + 1,
            (true, _) if state.wrap => 0,
            (false, selected) if selected > 0 => selected - 1,
            (false, _) if state.wrap => count - 1,
            _ => return 0,
        };
        1
    }
    #[no_mangle]
    extern "C" fn qubix_tabs_key(state: *mut TabsState, key: Key, count: usize) -> u32 {
        let state = unsafe { &mut *state };
        if !key.down {
            return 0;
        }
        state.selected = state.selected.min((count as u32).saturating_sub(1));
        let (back, forward) = if state.vertical { (1, 2) } else { (3, 4) };
        match nav_code(&key, false) {
            code if code == back => tabs_move(state, false, count as u32),
            code if code == forward => tabs_move(state, true, count as u32),
            _ => 0,
        }
    }
    #[no_mangle]
    extern "C" fn qubix_tabs_next(state: *mut TabsState, count: usize) -> u32 {
        tabs_move(unsafe { &mut *state }, true, count as u32)
    }

    #[no_mangle]
    extern "C" fn qubix_ui_list(state: *const ListState, items: *const RawListEntry, count: usize, _: bool) -> i32 {
        let all = if count == 0 { &[][..] } else { unsafe { std::slice::from_raw_parts(items, count) } };
        let labels = all.iter().map(|item| text_of(item.label.text, item.label.length)).collect::<Vec<_>>();
        let list = make("list", labels.join(","));
        style(list, "selected", unsafe { (*state).selected } as i32)
    }
    #[no_mangle]
    extern "C" fn qubix_ui_list_row(item: RawListEntry, selected: bool) -> i32 {
        let row = make("list_row", text_of(item.label.text, item.label.length));
        style(row, "selected", selected.into())
    }
    #[no_mangle]
    extern "C" fn qubix_ui_tabs(
        state: *const TabsState,
        labels: *const RawString,
        count: usize,
        style_index: u32,
    ) -> i32 {
        let tabs = make("tabs", strings_of(labels, count));
        style(tabs, "selected", unsafe { (*state).selected } as i32);
        style(tabs, "style", style_index as i32)
    }
    #[no_mangle]
    extern "C" fn qubix_ui_button(label: *const u8, length: usize, primary: bool, disabled: bool) -> i32 {
        let button = make("button", text_of(label, length));
        style(button, "primary", primary.into());
        style(button, "disabled", disabled.into())
    }
    #[no_mangle]
    extern "C" fn qubix_ui_checkbox(
        label: *const u8,
        length: usize,
        checked: bool,
        mixed: bool,
        disabled: bool,
    ) -> i32 {
        let checkbox = make("checkbox", text_of(label, length));
        style(checkbox, "checked", checked.into());
        style(checkbox, "mixed", mixed.into());
        style(checkbox, "disabled", disabled.into())
    }
    #[no_mangle]
    extern "C" fn qubix_ui_radio(label: *const u8, length: usize, chosen: bool, disabled: bool) -> i32 {
        let radio = make("radio", text_of(label, length));
        style(radio, "chosen", chosen.into());
        style(radio, "disabled", disabled.into())
    }
    #[no_mangle]
    extern "C" fn qubix_ui_toggle_switch(on: bool, label: *const u8, length: usize, disabled: bool) -> i32 {
        let switch = make("switch", text_of(label, length));
        style(switch, "on", on.into());
        style(switch, "disabled", disabled.into())
    }
    #[no_mangle]
    extern "C" fn qubix_ui_slider(percent: u8, disabled: bool) -> i32 {
        let slider = make("slider", percent.to_string());
        style(slider, "disabled", disabled.into())
    }
    #[no_mangle]
    extern "C" fn qubix_ui_progress(percent: u8, caption: *const u8, length: usize, muted: bool) -> i32 {
        let progress = make("progress", text_of(caption, length));
        style(progress, "percent", percent.into());
        style(progress, "muted", muted.into())
    }
    #[no_mangle]
    extern "C" fn qubix_ui_badge(count: u32, dot: bool, disabled: bool) -> i32 {
        let badge = make("badge", count.to_string());
        style(badge, "dot", dot.into());
        style(badge, "disabled", disabled.into())
    }
    #[no_mangle]
    extern "C" fn qubix_ui_key_badge(key: *const u8, length: usize) -> i32 {
        make("key_badge", text_of(key, length))
    }
    #[no_mangle]
    extern "C" fn qubix_ui_empty_state(
        message: *const u8,
        length: usize,
        detail: *const u8,
        detail_length: usize,
    ) -> i32 {
        make("empty_state", format!("{} {}", text_of(message, length), text_of(detail, detail_length)))
    }
    #[no_mangle]
    extern "C" fn qubix_ui_spinner(_: f32, running: bool) -> i32 {
        let spinner = make("spinner", String::new());
        style(spinner, "running", running.into())
    }
    #[no_mangle]
    extern "C" fn qubix_ui_input(field: i32, prompt: *const u8, length: usize) -> i32 {
        let input = make("input", text_of(prompt, length));
        style(input, "field", field)
    }
    #[no_mangle]
    extern "C" fn qubix_ui_scroll_bar(first: u32, visible: u32, total: u32) -> i32 {
        make("scroll_bar", format!("{first} {visible} {total}"))
    }
    #[no_mangle]
    extern "C" fn qubix_ui_tile(icon: i32, name: *const u8, length: usize, selected: bool) -> i32 {
        let tile = make("tile", text_of(name, length));
        style(tile, "icon", icon);
        style(tile, "selected", selected.into())
    }
    #[no_mangle]
    extern "C" fn qubix_ui_description_list(
        labels: *const RawString,
        values: *const RawString,
        count: usize,
        selected: i32,
    ) -> i32 {
        let list = make("description_list", format!("{} = {}", strings_of(labels, count), strings_of(values, count)));
        style(list, "selected", selected)
    }
}

#[cfg(test)]
mod tests {
    use super::stand_ins::{built, context, Built, THEME};
    use super::*;
    use std::cell::Cell;

    /// Builds a frame with the stand-ins and gives back its elements and screen calls.
    fn build(view: impl for<'f> FnOnce(&mut Ui<'f>)) -> (Vec<Built>, Vec<String>) {
        let context = context(&THEME);
        Ui::frame(&mut Canvas::new(std::ptr::null_mut()), &context, view);
        built(|frame| (frame.elements.clone(), frame.calls.clone()))
    }

    fn style_of(element: &Built, name: &str) -> Option<i32> {
        element.style.iter().rev().find(|(style, _)| *style == name).map(|(_, value)| *value)
    }

    #[test]
    fn the_states_are_laid_out_as_in_the_c_interface() {
        assert_eq!(std::mem::size_of::<ListState>(), 20);
        assert_eq!(std::mem::offset_of!(ListState, top), 8);
        assert_eq!(std::mem::offset_of!(ListState, scroll), 12);
        assert_eq!(std::mem::offset_of!(ListState, typing), 17);
        assert_eq!(std::mem::size_of::<TabsState>(), 8);
        assert_eq!(std::mem::offset_of!(TabsState, disabled), 6);
        assert_eq!(std::mem::size_of::<RawListEntry>(), 40);
    }

    #[test]
    fn the_spacing_scale_has_named_steps_and_other_distances_when_asked() {
        assert_eq!(Space::Medium.pixels(), 8);
        assert_eq!(Space::Px(5).pixels(), 5);
        assert_eq!(Sides::x(Space::Large), Sides { top: 0, right: 12, bottom: 0, left: 12 });
    }

    #[test]
    fn elements_nest_and_keep_their_style() {
        let (elements, calls) = build(|ui| {
            ui.title("find");
            ui.hint("ent", "open");
            ui.add([ui.row().gap(Space::Small).child(ui.text("Hello").color(Role::Highlight)), ui.spacer()]);
            ui.add(None::<Element>);
        });
        let kinds: Vec<_> = elements.iter().map(|element| element.kind).collect();
        assert_eq!(kinds, ["row", "text", "spacer", "root"]);
        assert_eq!(elements[1].parent, Some(0));
        assert_eq!(elements[0].parent, Some(3));
        assert_eq!(elements[2].parent, Some(3));
        assert_eq!(style_of(&elements[0], "gap"), Some(4));
        assert_eq!(style_of(&elements[1], "color"), Some(Role::Highlight as i32));
        assert_eq!(calls, ["title find", "hint ent open", "status 82 3", "end"]);
    }

    #[test]
    fn a_view_changes_what_the_title_bar_shows() {
        let (_, calls) = build(|ui| ui.status.battery = 100);
        assert!(calls.contains(&"status 100 3".to_string()));
    }

    #[test]
    fn a_list_gives_the_kit_only_the_rows_in_view() {
        let names = ["a", "b", "c", "d", "e", "f"];
        let state = ListState { selected: 4, rows: 3, ..ListState::new() };
        let (elements, _) = build(|ui| ui.add(ui.list(&state, &names, ListOptions { scroll_bar: true })));
        assert_eq!(elements[0].text, "c,d,e");
        assert_eq!(style_of(&elements[0], "selected"), Some(2));
        assert_eq!((elements[1].kind, elements[1].text.as_str()), ("scroll_bar", "2 3 6"));
        assert_eq!(elements[1].parent, Some(0));
        let items = [ListItem { label: "gps", value: Some("on"), icon: Some(icon::GPS) }];
        let (elements, _) = build(|ui| ui.add(ui.list(&ListState::new(), &items, ListOptions { scroll_bar: true })));
        assert_eq!(elements.iter().filter(|element| element.kind == "scroll_bar").count(), 0);
    }

    #[test]
    fn a_drawing_is_copied_and_runs_when_the_frame_is_laid_out() {
        thread_local! {
            static DRAWN: Cell<i32> = const { Cell::new(0) };
        }
        let level = 7;
        let (elements, _) = build(|ui| {
            ui.add(ui.paint(move |_, rect, theme| DRAWN.set(level + rect.w + i32::from(theme.selected_fill))));
            assert_eq!(DRAWN.get(), 0);
            // Too large for the frame: an empty box takes its place.
            let large = [1u8; PAINT_ROOM];
            ui.add(ui.paint(move |_, _, _| DRAWN.set(i32::from(large[0]))));
        });
        assert_eq!(DRAWN.get(), 7 + 20 + 1);
        assert_eq!(elements.iter().map(|element| element.kind).collect::<Vec<_>>(), ["paint", "root", "box"]);
    }

    #[test]
    fn printed_text_is_cut_at_a_character() {
        build(|ui| {
            assert_eq!(&*ui.print(format_args!("{}%", 60)), "60%");
            assert_eq!(&*ui.print(format_args!("Key Hints")).lowercase(), "key hints");
            let long = "é".repeat(100);
            let printed = ui.print(format_args!("{long}"));
            assert_eq!(printed.chars().count(), PRINTED_ROOM / 2);
        });
    }

    #[test]
    fn keys_move_lists_and_tabs_and_say_what_happened() {
        let mut list = ListState { rows: 2, ..ListState::new() };
        assert_eq!(list.handle_key(&Key::typed('x'), 5), Some(ListEvent::Select(1)));
        assert_eq!(list.handle_key(&Key::named(key::ENTER), 5), Some(ListEvent::Confirm(1)));
        assert_eq!(list.handle_key(&Key::named(key::ESC), 5), Some(ListEvent::Cancel));
        assert_eq!(list.handle_key(&Key::typed('q'), 5), None);
        let mut tabs = TabsState::new();
        assert_eq!(tabs.handle_key(&Key::typed('z'), 3), Some(TabsEvent::Select(2)));
        tabs.disabled = true;
        assert_eq!(tabs.next(3), Some(TabsEvent::Disabled));
        assert_eq!(nav(&Key::typed('c')), Some(Nav::Right));
        assert_eq!(nav(&Key::typed('q')), None);
    }

    #[test]
    fn labels_past_what_the_kit_takes_are_left_out() {
        let labels = ["tab"; MAX_LABELS + 3];
        let (elements, _) = build(|ui| ui.add(ui.tabs(&TabsState::new(), &labels, TabsOptions::default())));
        assert_eq!(elements[0].text.split(',').count(), MAX_LABELS);
    }
}
