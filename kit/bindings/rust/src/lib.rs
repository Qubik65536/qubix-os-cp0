//! The Rust binding of the Qubix kit, which every Rust app takes from its kit: the C interface of
//! kit/include/qubix.h, a small safe layer over it, and in app.rs what an app is made of above
//! it, from key bindings to the registration of its root with app!.

mod app;
pub use app::*;

use std::cell::{Cell, UnsafeCell};
use std::ffi::c_void;
use std::fmt;
use std::marker::PhantomData;
use std::mem::MaybeUninit;
use std::ops::Deref;
use std::sync::Mutex;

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

    /// Whether a point is inside: the left and top edges are, the right and bottom ones not.
    pub fn contains(&self, x: i32, y: i32) -> bool {
        unsafe { qubix_rect_contains(*self, x, y) }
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
    pub disabled: Color,
    /// The selected tile is filled, or else framed.
    pub selected_fill: bool,
}

#[repr(C)]
#[derive(Clone, Copy)]
pub struct Status {
    /// In percent. While `battery_unknown` is true, this number says nothing.
    pub battery: u8,
    /// Current flows into the battery.
    pub charging: bool,
    pub wifi: u8,
    pub hour: u8,
    pub minute: u8,
    pub year: u16,
    pub month: u8,
    pub day: u8,
    pub uptime: u32,
    pub cap: u8,
    /// On the charger, also when a full battery takes no current.
    pub plugged: bool,
    /// The battery doesn't answer. Look at this first: `battery` is an old number then, or 100 when none has come yet.
    pub battery_unknown: bool,
}

#[repr(C)]
pub struct Context {
    theme: *const Theme,
    pub status: Status,
    /// Real pixels per logical pixel in this frame.
    pub scale: u32,
    /// The bytes of one frame in RGB565 at that scale.
    pub frame_size: usize,
}

impl Context {
    pub fn theme(&self) -> &Theme {
        // The kit keeps the theme alive while the frame is drawn.
        unsafe { &*self.theme }
    }
}

/// A key that goes down, repeats while held, or comes up. A letter typed with Shift is its
/// capital, with `shift` set. A repeat has `down` and `repeat` set. `function` is set only for
/// a key that has nothing of its own on the Fn layer, such as Fn+Tab. `sym` is set for a key
/// typed with Sym, which arrives as its layer gives it, such as '!'.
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

    /// A named key going down, as tests press it.
    pub fn named(named: u32) -> Key {
        Key {
            named,
            character: 0,
            down: true,
            ctrl: false,
            alt: false,
            shift: false,
            function: false,
            repeat: false,
            sym: false,
        }
    }

    /// A character typed, as tests press it.
    pub fn typed(character: char) -> Key {
        Key { character: character as u8, ..Key::named(key::CHARACTER) }
    }
}

/// Who a held key belongs to, as kit.HeldKeys: the screen that saw a key go down gets its
/// repeats and its release. `hand_over` at a change of screen drops them, and returns their
/// releases for the screen that had them. A fresh press always goes through.
#[derive(Default)]
pub struct HeldKeys {
    held: [Option<Held>; HeldKeys::CAPACITY],
    presses: u32,
}

#[derive(Clone, Copy)]
struct Held {
    press: Key,
    /// It went down on a screen that has gone, so its repeats and release are dropped.
    handed_over: bool,
    order: u32,
}

impl HeldKeys {
    pub const CAPACITY: usize = 8;

    /// A letter may go down with Shift and come up without it.
    fn same(a: &Key, b: &Key) -> bool {
        a.named == b.named && (a.named != key::CHARACTER || a.character.eq_ignore_ascii_case(&b.character))
    }

    fn find(&self, key: &Key) -> Option<usize> {
        self.held.iter().position(|slot| slot.is_some_and(|held| HeldKeys::same(&held.press, key)))
    }

    /// When every key seems down, releases went missing: the oldest key that was handed over
    /// makes room, or else the oldest key.
    fn free(&self) -> usize {
        if let Some(empty) = self.held.iter().position(Option::is_none) {
            return empty;
        }
        (0..HeldKeys::CAPACITY)
            .min_by_key(|&index| {
                let held = self.held[index].expect("every slot is taken");
                (!held.handed_over, held.order)
            })
            .unwrap_or(0)
    }

    /// The key, or None when it is a repeat or a release that doesn't belong here.
    pub fn filter(&mut self, key: &Key) -> Option<Key> {
        if key.down && !key.repeat {
            let slot = self.find(key).unwrap_or_else(|| self.free());
            self.presses = self.presses.wrapping_add(1);
            self.held[slot] = Some(Held { press: *key, handed_over: false, order: self.presses });
            return Some(*key);
        }
        let slot = self.find(key)?;
        let handed_over = self.held[slot]?.handed_over;
        if !key.down {
            self.held[slot] = None;
        }
        (!handed_over).then_some(*key)
    }

    /// Hands the keys that are down to the next screen, and returns their releases.
    pub fn hand_over(&mut self) -> Vec<Key> {
        let mut releases = Vec::new();
        for held in self.held.iter_mut().flatten().filter(|held| !held.handed_over) {
            held.handed_over = true;
            releases.push(Key { down: false, ..held.press });
        }
        releases
    }

    /// Forgets every key: what comes up later went down somewhere else.
    pub fn forget(&mut self) {
        self.held = [None; HeldKeys::CAPACITY];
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

/// The numbers of the kit's C header, kit/include/qubix.h, named as there without QUBIX_.
/// build.rs reads them.
pub mod header {
    include!(concat!(env!("OUT_DIR"), "/header.rs"));
}

pub const WIDTH: i32 = header::SCREEN_WIDTH;
pub const HEIGHT: i32 = header::SCREEN_HEIGHT;
/// The area between the title bar and the hint bar, the full width of the screen.
pub const CONTENT: Rect = Rect::new(0, header::CONTENT_Y, WIDTH, header::CONTENT_HEIGHT);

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

/// A date and a time of day, as local time gives them.
#[repr(C)]
#[derive(Clone, Copy, PartialEq, Eq, Debug)]
pub struct DateTime {
    pub year: u16,
    pub month: u8,
    pub day: u8,
    pub hour: u8,
    pub minute: u8,
    pub second: u8,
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
    fn qubix_line_height(font: u32) -> i32;
    fn qubix_rect_contains(rect: Rect, x: i32, y: i32) -> bool;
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
    fn qubix_local_time(seconds: i64) -> DateTime;
    fn qubix_config_path(name: *const u8, length: usize, buffer: *mut u8, size: usize) -> usize;
    fn qubix_state_path(name: *const u8, length: usize, buffer: *mut u8, size: usize) -> usize;
    fn qubix_clipboard_write(text: *const u8, length: usize) -> bool;
    fn qubix_clipboard_read(buffer: *mut u8, size: usize) -> usize;
    fn qubix_example_name(length: *mut usize) -> *const u8;
    fn qubix_example_done();
    fn qubix_help_open();
    fn qubix_spi_open(path: *const u8, length: usize, mode: u8, speed_hz: u32) -> i32;
    fn qubix_spi_transfer(spi: i32, out: *const u8, into: *mut u8, length: usize) -> bool;
    fn qubix_spi_close(spi: i32);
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

/// The height of a line box: the capitals with 2 pixels above them and 2 below the baseline,
/// as kit/font.zig has it. Wrapped lines are this far apart.
pub fn line_height(font: Font) -> i32 {
    unsafe { qubix_line_height(font as u32) }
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
    /// The day that is this many days after Jan 1, 1970. Dates go up to Dec 31, 9999. Anything
    /// outside counts as the nearest date, and so do numbers that are no day.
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

/// The local date and time of a moment, in seconds since 1970 in UTC, in the device's time zone.
pub fn local_time(seconds: i64) -> DateTime {
    unsafe { qubix_local_time(seconds) }
}

fn path_of(find: unsafe extern "C" fn(*const u8, usize, *mut u8, usize) -> usize, name: &str) -> Option<String> {
    let mut buffer = [0u8; 4096];
    let length = unsafe { find(name.as_ptr(), name.len(), buffer.as_mut_ptr(), buffer.len()) };
    (length > 0).then(|| String::from_utf8_lossy(&buffer[..length]).into_owned())
}

/// Where the app keeps a file of settings, such as "tree.conf" in ~/.config/qubix. None
/// without a home folder. The folder may not exist yet.
pub fn config_path(name: &str) -> Option<String> {
    path_of(qubix_config_path, name)
}

/// Where the app keeps state it could rebuild, such as scores, in ~/.local/state/qubix.
pub fn state_path(name: &str) -> Option<String> {
    path_of(qubix_state_path, name)
}

/// The longest text of the clipboard, in bytes.
pub const MAX_CLIPBOARD: usize = header::MAX_CLIPBOARD as usize;

/// Copies text to the clipboard that all apps share. False, and the last text stays, when it is
/// longer than MAX_CLIPBOARD bytes or can't be saved.
pub fn write_clipboard(text: &str) -> bool {
    unsafe { qubix_clipboard_write(text.as_ptr(), text.len()) }
}

/// The text on the clipboard, or "" when there is none.
pub fn read_clipboard() -> String {
    let mut buffer = vec![0u8; MAX_CLIPBOARD];
    let length = unsafe { qubix_clipboard_read(buffer.as_mut_ptr(), buffer.len()) };
    buffer.truncate(length);
    String::from_utf8(buffer).unwrap_or_default()
}

/// The example of the system's tour that the app was opened for, such as "camera-zoom".
pub fn example_name() -> Option<&'static str> {
    let mut length = 0;
    let text = unsafe { qubix_example_name(&mut length) };
    (!text.is_null()).then(|| kept(text, length))
}

/// Reports that the app shows the result its example asks for, so the system counts the
/// example done. A second report, or one without an example, does nothing.
pub fn example_done() {
    unsafe { qubix_example_done() }
}

/// Opens the help of the screen, for an app with another way to it than Fn+H. Call it for a key.
/// A screen with a help of its own may call it too.
pub fn open_help() {
    unsafe { qubix_help_open() }
}

/// An SPI device of a cap, such as /dev/spidev0.1, closed when dropped.
pub struct Spi(i32);

impl Spi {
    /// None when it can't be opened: not Linux, the emulator without
    /// QUBIX_HARDWARE=real, no such device, another app has it, or a mode other than 0 to 3.
    pub fn open(path: &str, mode: u8, speed_hz: u32) -> Option<Spi> {
        let number = unsafe { qubix_spi_open(path.as_ptr(), path.len(), mode, speed_hz) };
        (number >= 0).then_some(Spi(number))
    }

    /// Sends `out` and receives as many bytes into `into`, with chip select held.
    pub fn transfer(&mut self, out: &[u8], into: &mut [u8]) -> bool {
        out.len() == into.len() && unsafe { qubix_spi_transfer(self.0, out.as_ptr(), into.as_mut_ptr(), out.len()) }
    }
}

impl Drop for Spi {
    fn drop(&mut self) {
        unsafe { qubix_spi_close(self.0) }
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
/// every key, releases too. It closes when dropped, and its number is free again.
pub struct Field {
    id: i32,
}

impl Field {
    /// A field for at most `limit` bytes of UTF-8, wrapped over lines or on one. None when
    /// MAX_FIELDS are open.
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

    /// Drops a word being spelled and lets go of a key its input method holds, when the field
    /// loses focus.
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
        if rect.w > 0 && rect.h > 0 && rgb.len() as u64 >= rect.w as u64 * rect.h as u64 * 3 {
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
    /// Text, icons and lines of a disabled control.
    Disabled,
}

impl Role {
    /// The role of disabled parts: their text, icons and lines.
    pub const MUTED: Role = Role::Disabled;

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
            Role::Disabled => theme.disabled,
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
    /// Between the parts of a screen, as SCREEN_GAP.
    Screen,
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
            Space::Screen => header::SPACE_SCREEN,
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
#[derive(Clone, Copy, Default, PartialEq, Eq, Debug)]
pub enum Justify {
    #[default]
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

/// The chosen one of a few options side by side, such as tabs, the pages of a screen or the states
/// of a demo. It starts as qubix_tabs_state, which the kit reads through a pointer. `pages` and
/// `typing` come after it, and go to the kit with each key.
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
    /// The options are pages, which turn as on Home: L and M turn them too, with Fn or without. A
    /// held key stops at the first and the last page, and a new press goes round.
    pub pages: bool,
    /// A text field has the letters, so only the arrows, Page Up and Page Down move.
    pub typing: bool,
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

/// A row of a list with a coloured value or a bitmap, as the C interface passes it. -1 is no
/// colour of its own.
#[repr(C)]
#[derive(Clone, Copy)]
struct RawListEntryWith {
    entry: RawListEntry,
    value_color: i32,
    bitmap: *const Bitmap,
}

/// The options of a list as the C interface passes them.
#[repr(C)]
#[derive(Clone, Copy)]
struct RawListOptions {
    scroll_bar: bool,
    compact: bool,
    disabled: bool,
    dense: bool,
}

/// A column of a table as the C interface passes it. -1 is no colour of its own.
#[repr(C)]
#[derive(Clone, Copy)]
struct RawTableColumn {
    title: RawString,
    alignment: u32,
    color: i32,
}

/// An icon read at run time, such as that of an installed app: 24 rows of 24 pixels, where
/// bit n of a row is the pixel n from the left.
#[repr(C)]
#[derive(Clone, Copy, PartialEq, Eq, Debug)]
pub struct Bitmap {
    pub rows: [u32; 24],
}

impl Bitmap {
    /// Reads 24 lines of 24 characters, # for a pixel, as icon files have them.
    pub fn parse(text: &str) -> Option<Bitmap> {
        let mut bitmap = Bitmap { rows: [0; 24] };
        unsafe { qubix_bitmap_parse(text.as_ptr(), text.len(), &mut bitmap) }.then_some(bitmap)
    }
}

type PaintFunction = extern "C" fn(canvas: *mut RawCanvas, rect: Rect, theme: *const Theme, data: *mut c_void);

extern "C" {
    fn qubix_ui_begin(canvas: *mut RawCanvas);
    fn qubix_ui_end();
    fn qubix_ui_root() -> i32;
    fn qubix_ui_title(title: *const u8, length: usize);
    fn qubix_ui_status(status: *const Status);
    fn qubix_ui_hint(key: *const u8, key_length: usize, action: *const u8, action_length: usize);
    fn qubix_ui_help(keys: *const RawHint, count: usize);
    fn qubix_ui_own_help();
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
    fn qubix_bitmap_parse(text: *const u8, length: usize, bitmap: *mut Bitmap) -> bool;
    fn qubix_ui_bitmap(bitmap: *const Bitmap) -> i32;
    fn qubix_ui_paint(paint: PaintFunction, data: *mut c_void) -> i32;
    fn qubix_limit_reached(limit: u32, capacity: usize);
    fn qubix_use_view(view: Option<extern "C" fn(context: *const Context)>);
    fn qubix_at_end(end: Option<extern "C" fn()>);
    fn qubix_element_child(parent: i32, child: i32) -> i32;
    fn qubix_element_gap(element: i32, space: i32) -> i32;
    fn qubix_element_padding(element: i32, top: i32, right: i32, bottom: i32, left: i32) -> i32;
    fn qubix_element_padding_x(element: i32, space: i32) -> i32;
    fn qubix_element_padding_y(element: i32, space: i32) -> i32;
    fn qubix_element_padding_top(element: i32, space: i32) -> i32;
    fn qubix_element_padding_right(element: i32, space: i32) -> i32;
    fn qubix_element_padding_bottom(element: i32, space: i32) -> i32;
    fn qubix_element_padding_left(element: i32, space: i32) -> i32;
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
    fn qubix_element_border_top(element: i32, role: u32) -> i32;
    fn qubix_element_border_bottom(element: i32, role: u32) -> i32;
    fn qubix_element_corners(element: i32, role: u32) -> i32;
    fn qubix_element_color(element: i32, role: u32) -> i32;
    fn qubix_element_font(element: i32, font: u32) -> i32;
    fn qubix_element_disabled(element: i32, disabled: bool) -> i32;
    fn qubix_element_clip(element: i32) -> i32;
    fn qubix_element_at(element: i32, corner: u32, x: i32, y: i32) -> i32;
    fn qubix_element_wrap(element: i32) -> i32;
    fn qubix_element_ellipsis(element: i32) -> i32;
    fn qubix_element_selectable(element: i32, selected: bool) -> i32;
    fn qubix_element_selectable_tile(element: i32, selected: bool) -> i32;
    fn qubix_ui_selected_role(selected: bool, role: u32) -> u32;
    fn qubix_nav(key: Key) -> u32;
    fn qubix_list_key(state: *mut ListState, key: Key, count: usize) -> u32;
    fn qubix_list_first(state: *const ListState, count: usize) -> u32;
    fn qubix_list_clamp(state: *mut ListState, count: usize);
    fn qubix_list_move_by(state: *mut ListState, steps: i32, count: usize) -> u32;
    fn qubix_tabs_key_with(state: *mut TabsState, key: Key, count: usize, pages: bool, typing: bool) -> u32;
    fn qubix_tabs_next(state: *mut TabsState, count: usize) -> u32;
    fn qubix_ui_list_window_with(
        state: *const ListState,
        shown: *const RawListEntryWith,
        count: usize,
        total: usize,
        options: RawListOptions,
    ) -> i32;
    fn qubix_ui_list_row(item: RawListEntry, selected: bool) -> i32;
    fn qubix_ui_list_row_with(item: RawListEntry, selected: bool, value_color: i32, bitmap: *const Bitmap) -> i32;
    fn qubix_ui_tabs_with(
        state: *const TabsState,
        labels: *const RawString,
        counts: *const u32,
        count: usize,
        style: u32,
    ) -> i32;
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
    fn qubix_ui_pair(
        label: *const u8,
        label_length: usize,
        value: *const u8,
        value_length: usize,
        label_width: i32,
        selected: bool,
    ) -> i32;
    fn qubix_ui_description_list(
        labels: *const RawString,
        values: *const RawString,
        count: usize,
        selected: i32,
    ) -> i32;
    fn qubix_ui_accordion(
        title: *const u8,
        length: usize,
        expanded: bool,
        body: i32,
        selected: bool,
        disabled: bool,
    ) -> i32;
    fn qubix_ui_alert(
        title: *const u8,
        title_length: usize,
        message: *const u8,
        message_length: usize,
        failed: bool,
    ) -> i32;
    fn qubix_ui_menu(state: *const TabsState, labels: *const RawString, count: usize) -> i32;
    fn qubix_ui_rating(value: u32, most: u32, disabled: bool) -> i32;
    fn qubix_ui_select(
        labels: *const RawString,
        count: usize,
        saved: u32,
        open: *const TabsState,
        disabled: bool,
    ) -> i32;
    fn qubix_ui_skeleton(characters: u32) -> i32;
    fn qubix_ui_steps(names: *const RawString, count: usize, current: u32, failed: i32, disabled: bool) -> i32;
    fn qubix_ui_table(
        columns: *const RawTableColumn,
        column_count: usize,
        cells: *const RawString,
        row_count: usize,
        selected: i32,
        compact: bool,
        disabled: bool,
    ) -> i32;
    fn qubix_ui_chart_with(values: *const i32, count: usize, options: RawChartOptions) -> i32;
    fn qubix_ui_sheet(over: i32, content: i32);
    fn qubix_ui_popover(beside: i32, content: i32);
    fn qubix_ui_split_view(first: i32, second: i32, share: u8, stacked: bool, disabled: bool) -> i32;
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

    /// Keeps the selection on a list of this many rows, as one that got shorter.
    pub fn clamp(&mut self, count: usize) {
        unsafe { qubix_list_clamp(self, count) }
    }

    /// The first row in view, in a list of count rows.
    pub fn first(&self, count: usize) -> usize {
        unsafe { qubix_list_first(self, count) as usize }
    }

    /// Moves the selection by a number of rows, such as a page of them, stopping at the first
    /// and the last row. None when it was there already.
    pub fn move_by(&mut self, steps: i32, count: usize) -> Option<ListEvent> {
        match unsafe { qubix_list_move_by(self, steps, count) } {
            1 => Some(ListEvent::Select(self.selected as usize)),
            _ => None,
        }
    }
}

impl Default for ListState {
    fn default() -> Self {
        ListState::new()
    }
}

impl TabsState {
    pub const fn new() -> TabsState {
        TabsState { selected: 0, wrap: true, vertical: false, disabled: false, pages: false, typing: false }
    }

    fn event(code: u32, selected: u32) -> Option<TabsEvent> {
        match code {
            1 => Some(TabsEvent::Select(selected as usize)),
            2 => Some(TabsEvent::Disabled),
            _ => None,
        }
    }

    pub fn handle_key(&mut self, key: &Key, count: usize) -> Option<TabsEvent> {
        let (pages, typing) = (self.pages, self.typing);
        let code = unsafe { qubix_tabs_key_with(self, *key, count, pages, typing) };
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

    /// Padding that differs between sides. It replaces all four.
    pub fn padding_sides(self, sides: Sides) -> Self {
        unsafe { qubix_element_padding(self.id, sides.top, sides.right, sides.bottom, sides.left) };
        self
    }

    /// Left and right padding; the other sides keep theirs.
    pub fn padding_x(self, amount: Space) -> Self {
        unsafe { qubix_element_padding_x(self.id, amount.pixels()) };
        self
    }

    /// Top and bottom padding; the other sides keep theirs.
    pub fn padding_y(self, amount: Space) -> Self {
        unsafe { qubix_element_padding_y(self.id, amount.pixels()) };
        self
    }

    pub fn padding_top(self, amount: Space) -> Self {
        unsafe { qubix_element_padding_top(self.id, amount.pixels()) };
        self
    }

    pub fn padding_right(self, amount: Space) -> Self {
        unsafe { qubix_element_padding_right(self.id, amount.pixels()) };
        self
    }

    pub fn padding_bottom(self, amount: Space) -> Self {
        unsafe { qubix_element_padding_bottom(self.id, amount.pixels()) };
        self
    }

    pub fn padding_left(self, amount: Space) -> Self {
        unsafe { qubix_element_padding_left(self.id, amount.pixels()) };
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

    /// A line of one pixel along the top edge only.
    pub fn border_top(self, role: Role) -> Self {
        unsafe { qubix_element_border_top(self.id, role as u32) };
        self
    }

    /// A line of one pixel along the bottom edge only, such as under a header.
    pub fn border_bottom(self, role: Role) -> Self {
        unsafe { qubix_element_border_bottom(self.id, role as u32) };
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

    /// The selected look of the theme, as list rows and tabs have it: filled in a theme that
    /// fills, framed in one that frames. Text and icons inside follow.
    pub fn selectable(self, selected: bool) -> Self {
        unsafe { qubix_element_selectable(self.id, selected) };
        self
    }

    /// The same for a tile, as on Home: short corners, and a frame of 2 pixels in a theme that
    /// frames.
    pub fn selectable_tile(self, selected: bool) -> Self {
        unsafe { qubix_element_selectable_tile(self.id, selected) };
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
    pub fn as_str(&self) -> &str {
        self
    }

    /// The same text with A to Z in lowercase, such as to compare it.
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

impl fmt::Display for Printed {
    fn fmt(&self, formatter: &mut fmt::Formatter) -> fmt::Result {
        formatter.write_str(self)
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
    /// The colour of the value, such as a status that wants attention. It keeps it on a filled
    /// selected row too.
    pub value_color: Option<Role>,
    /// An icon read at run time, such as that of an installed app, in place of icon. The frame
    /// keeps a copy.
    pub bitmap: Option<&'a Bitmap>,
}

/// What a list shows: names, or ListItems with values and icons.
pub trait ListRow {
    fn item(&self) -> ListItem<'_>;
}

impl ListRow for &str {
    fn item(&self) -> ListItem<'_> {
        ListItem { label: self, ..ListItem::default() }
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

impl RawListEntryWith {
    fn of(item: ListItem) -> RawListEntryWith {
        RawListEntryWith {
            entry: RawListEntry::of(item),
            value_color: item.value_color.map_or(-1, |role| role as i32),
            bitmap: item.bitmap.map_or(std::ptr::null(), |bitmap| bitmap as *const Bitmap),
        }
    }
}

// The kit's limits, as qubix.h names them.
/// Elements in a frame of the Ui.
pub const MAX_ELEMENTS: usize = header::MAX_ELEMENTS as usize;
/// Bytes of text and bitmaps that a frame keeps.
pub const MAX_FRAME_TEXT: usize = header::MAX_FRAME_TEXT as usize;
/// Rows in view of a list.
pub const MAX_LIST_ITEMS: usize = header::MAX_LIST_ITEMS as usize;
/// Tabs, answers, menu actions, choices, steps and description pairs.
pub const MAX_LABELS: usize = header::MAX_LABELS as usize;
/// Hints on the hint bar.
pub const MAX_HINTS: usize = header::MAX_HINTS as usize;
/// Text fields open at once.
pub const MAX_FIELDS: usize = header::MAX_FIELDS as usize;
/// Columns, rows and cells of a table.
pub const MAX_COLUMNS: usize = header::MAX_TABLE_COLUMNS as usize;
pub const MAX_TABLE_ROWS: usize = header::MAX_TABLE_ROWS as usize;
pub const MAX_CELLS: usize = header::MAX_TABLE_CELLS as usize;
/// Values of a chart.
pub const MAX_CHART_VALUES: usize = header::MAX_CHART_VALUES as usize;
pub const MAX_CHART_GUIDES: usize = header::MAX_CHART_GUIDES as usize;

// The measures of the kit's components, as qubix.h gives them, for an app's own parts that
// line up with theirs.
/// A list row: two line boxes.
pub const ROW_HEIGHT: i32 = header::ROW_HEIGHT;
/// A compact control, such as a tab or the button of a dialog: as high as the title bar.
pub const COMPACT_HEIGHT: i32 = header::COMPACT_HEIGHT;
/// A row of a dense list, which shows every row.
pub const DENSE_HEIGHT: i32 = header::DENSE_HEIGHT;
/// A text field.
pub const FIELD_HEIGHT: i32 = header::FIELD_HEIGHT;
/// Between the parts of the standard screen, and between tiles and segments.
pub const SCREEN_GAP: i32 = header::SCREEN_GAP;
/// Characters of a title that fit before the device status. The title bar cuts a longer one,
/// ending in ~; an app that cuts its own, such as a path from the left, cuts to this.
pub const TITLE_ROOM: usize = header::TITLE_ROOM as usize;
/// A sample of a chart that wasn't taken: its slot stays empty, so the chart shows a gap.
pub const MISSING_SAMPLE: i32 = header::CHART_MISSING;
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
    /// Rows as high as a compact control, for rows without icons.
    pub compact: bool,
    /// Rows of 16 pixels, for a short fixed list that must show every row, such as the eight
    /// Quick Controls. It wins over compact; rows with icons need the full height.
    pub dense: bool,
    /// Muted, with no row marked.
    pub disabled: bool,
}

#[derive(Clone, Copy, Default)]
pub struct PairOptions {
    /// The label's width, so that values line up; None for the label's own.
    pub label_width: Option<i32>,
    /// Marks the label.
    pub selected: bool,
}

#[derive(Clone, Copy, Default)]
pub struct TabsOptions<'a> {
    pub style: TabStyle,
    /// A count for each tab, such as the updates that wait: a badge after the name when it is
    /// above 0.
    pub counts: &'a [u32],
}

/// What list_row_with adds to a row.
#[derive(Clone, Copy, Default)]
pub struct RowOptions<'a> {
    /// The colour of the value, such as a status that wants attention. It keeps it on a filled
    /// selected row too.
    pub value_color: Option<Role>,
    /// An icon read at run time, such as that of an installed app, in place of the item's icon.
    pub bitmap: Option<&'a Bitmap>,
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

#[derive(Clone, Copy, Default)]
pub struct AccordionOptions {
    pub selected: bool,
    pub disabled: bool,
}

#[derive(Clone, Copy, Default)]
pub struct AlertOptions {
    /// Something went wrong: the bar is in the highlight colour.
    pub failed: bool,
}

#[derive(Clone, Copy, Default)]
pub struct RatingOptions {
    pub disabled: bool,
}

#[derive(Clone, Copy, Default)]
pub struct SelectOptions<'a> {
    /// The menu's state while it is open, None while it is closed.
    pub open: Option<&'a TabsState>,
    pub disabled: bool,
}

#[derive(Clone, Copy, Default)]
pub struct StepsOptions {
    /// The step that failed.
    pub failed: Option<usize>,
    pub disabled: bool,
}

/// A column of a table: its title, where its cells sit, and their colour.
#[derive(Clone, Copy, Default)]
pub struct TableColumn<'a> {
    /// The header shows when any column has a title.
    pub title: &'a str,
    /// Numbers line up at the end, words at the start.
    pub alignment: Justify,
    /// The colour of the cells. None takes the row's; a filled selected row has its own.
    pub color: Option<Role>,
}

#[derive(Clone, Copy, Default)]
pub struct TableOptions {
    /// The row marked as selected, as in a list.
    pub selected: Option<usize>,
    /// Rows as high as a compact control, for more rows in less room.
    pub compact: bool,
    pub disabled: bool,
}

#[derive(Clone, Copy, Default, PartialEq, Eq, Debug)]
pub enum ChartStyle {
    #[default]
    Bars,
    Points,
}

/// A quiet dotted line across a chart at a value, with a short label at its left, such as "-70".
/// A value outside the chart has no line.
#[derive(Clone, Copy, Default)]
pub struct ChartGuide<'a> {
    pub value: i32,
    pub label: &'a str,
}

#[derive(Clone, Copy)]
pub struct ChartOptions<'a> {
    /// The values at the baseline and at the top. Values outside are drawn at the edge.
    pub low: i32,
    pub high: i32,
    /// The value marked in the highlight colour, such as the one a readout shows.
    pub cursor: Option<usize>,
    pub style: ChartStyle,
    pub disabled: bool,
    /// Values at or above it in the highlight colour too, such as levels that reach a trigger.
    pub threshold: Option<i32>,
    /// Between bars: Tiny lets 30 or more bars fit. Bars that still don't fit narrow it.
    pub gap: Space,
    /// Up to four lines. The widest label takes its room from the plot.
    pub guides: &'a [ChartGuide<'a>],
    /// The colour of the values that neither the cursor nor the threshold lights.
    pub unlit: Role,
}

impl Default for ChartOptions<'_> {
    fn default() -> Self {
        ChartOptions {
            low: 0,
            high: 0,
            cursor: None,
            style: ChartStyle::Bars,
            disabled: false,
            threshold: None,
            gap: Space::Medium,
            guides: &[],
            unlit: Role::Main,
        }
    }
}

/// A guide line as the C interface takes it.
#[repr(C)]
#[derive(Clone, Copy)]
struct RawChartGuide {
    value: i32,
    label: RawString,
}

/// A chart's options as the C interface takes them.
#[repr(C)]
struct RawChartOptions {
    low: i32,
    high: i32,
    cursor: i32,
    style: u32,
    disabled: bool,
    threshold: i32,
    gap: i32,
    unlit: u32,
    guides: *const RawChartGuide,
    guide_count: usize,
}

#[derive(Clone, Copy)]
pub struct SplitOptions {
    /// The first pane's part of the room, from 0 to 100.
    pub share: u8,
    /// The first pane over the second, instead of beside it. The handle shows only beside.
    pub stacked: bool,
    pub disabled: bool,
}

impl Default for SplitOptions {
    fn default() -> Self {
        SplitOptions { share: 50, stacked: false, disabled: false }
    }
}

/// What an app builds a screen with, in its view: elements, the bars and what goes over
/// them. The kit lays the frame out and paints it when the view returns.
pub struct Ui<'frame> {
    theme: Theme,
    scale: u32,
    frame_size: usize,
    /// What the title bar shows. A view may change it.
    pub status: Status,
    paint_room: UnsafeCell<PaintRoom>,
    paint_used: Cell<usize>,
    frame: PhantomData<fn(&'frame ()) -> &'frame ()>,
}

/// The view that use_view set, which the kit calls for each frame.
static VIEW: Mutex<Option<fn(&mut Ui)>> = Mutex::new(None);

extern "C" fn view_frame(context: *const Context) {
    let view = *VIEW.lock().unwrap_or_else(|poisoned| poisoned.into_inner());
    if let Some(view) = view {
        // The kit gives a context that lives for this call.
        Ui::build(unsafe { &*context }, view);
    }
}

/// Builds every frame with view instead of qubix_app_render: the kit clears the screen, and
/// view adds what is on it, with the frame's theme and device status in the Ui.
pub fn use_view(view: fn(&mut Ui)) {
    *VIEW.lock().unwrap_or_else(|poisoned| poisoned.into_inner()) = Some(view);
    unsafe { qubix_use_view(Some(view_frame)) }
}

/// Calls end once when the app ends, before the kit's own end. app! does this to drop the root.
#[doc(hidden)]
pub fn at_end(end: extern "C" fn()) {
    unsafe { qubix_at_end(Some(end)) }
}

impl<'frame> Ui<'frame> {
    /// Builds a frame over what the canvas has: build makes the elements, then the kit lays
    /// them out, paints them and draws the bars, dialogs and notifications on top.
    pub fn frame(canvas: &mut Canvas, context: &Context, build: impl for<'f> FnOnce(&mut Ui<'f>)) {
        unsafe { qubix_ui_begin(canvas.raw) };
        Ui::build(context, build);
    }

    /// Builds a frame that is open, and ends it while what paint copied is still here.
    fn build(context: &Context, build: impl for<'f> FnOnce(&mut Ui<'f>)) {
        let mut ui = Ui {
            theme: *context.theme(),
            scale: context.scale,
            frame_size: context.frame_size,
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

    /// The role of a part with a colour of its own, such as an icon, inside a selectable box:
    /// text on main where the selection is filled, so that it can be read, and `role` elsewhere.
    pub fn selected_role(&self, selected: bool, role: Role) -> Role {
        let given = unsafe { qubix_ui_selected_role(selected, role as u32) };
        if given == Role::TextOnMain as u32 {
            Role::TextOnMain
        } else {
            role
        }
    }

    /// Real pixels per logical pixel in this frame.
    pub fn scale(&self) -> u32 {
        self.scale
    }

    /// The bytes of one frame in RGB565 at that scale.
    pub fn frame_size(&self) -> usize {
        self.frame_size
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

    /// Hints from bindings, such as a control's, as Ui.addHints does in Zig.
    pub fn add_hints(&self, shown: &crate::Hints) {
        for item in shown.iter() {
            self.hint(&item.keys.badge(), item.action);
        }
    }

    pub fn hints(&self, all: &[Hint]) {
        for hint in all {
            self.hint(hint.key, hint.action);
        }
    }

    /// Keys that work here beside those of the hint bar, for the help that Fn+H opens, such as
    /// "ctrl+s" and "save". The hints are in it already.
    pub fn help(&self, others: &[Hint]) {
        for each in others {
            let raw = RawHint {
                key: each.key.as_ptr(),
                key_length: each.key.len(),
                action: each.action.as_ptr(),
                action_length: each.action.len(),
            };
            unsafe { qubix_ui_help(&raw, 1) }
        }
    }

    /// This screen handles Fn+H itself, key::HELP, such as to show a guide of its own.
    pub fn own_help(&self) {
        unsafe { qubix_ui_own_help() }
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
        // Text that doesn't fit is cut, which is all an error here means, and the kit is told.
        if fmt::write(&mut printed, arguments).is_err() {
            unsafe { qubix_limit_reached(header::LIMIT_FORMATTED_TEXT as u32, PRINTED_ROOM) };
        }
        printed
    }

    /// Formatted text, as an element.
    pub fn textf(&self, arguments: fmt::Arguments) -> Element<'frame> {
        self.text(&self.print(arguments))
    }

    pub fn icon(&self, icon: i32) -> Element<'frame> {
        Element::of(unsafe { qubix_ui_icon(icon) })
    }

    /// An icon read at run time, such as that of an installed app. The frame keeps a copy.
    pub fn bitmap(&self, bitmap: &Bitmap) -> Element<'frame> {
        Element::of(unsafe { qubix_ui_bitmap(bitmap) })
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
            unsafe { qubix_limit_reached(header::LIMIT_PAINT_DATA as u32, PAINT_ROOM) };
            return self.box_();
        }
        // The room is aligned to 16 and start to F, and nothing else uses these bytes. F is
        // Copy, so it needs no drop.
        let at = unsafe { (self.paint_room.get() as *mut u8).add(start) as *mut F };
        unsafe { at.write(draw) };
        self.paint_used.set(end);
        Element::of(unsafe { qubix_ui_paint(painted::<F>, at as *mut c_void) })
    }

    /// The rows in view of a list too long to pass whole, such as a log: shown has the rows from
    /// state.first(total) on, and total counts every row. Only those rows are made.
    pub fn list_window<T: ListRow>(
        &self,
        state: &ListState,
        shown: &[T],
        total: usize,
        options: ListOptions,
    ) -> Element<'frame> {
        let count = shown.len().min(MAX_LIST_ITEMS);
        let mut entries = [RawListEntryWith::of(ListItem::default()); MAX_LIST_ITEMS];
        for (entry, item) in entries.iter_mut().zip(&shown[..count]) {
            *entry = RawListEntryWith::of(item.item());
        }
        let ListOptions { scroll_bar, compact, dense, disabled } = options;
        let options = RawListOptions { scroll_bar, compact, disabled, dense };
        Element::of(unsafe { qubix_ui_list_window_with(state, entries.as_ptr(), count, total, options) })
    }

    /// The rows in view of a list: names, or ListItems with values and icons. The state says
    /// which is selected and how many rows show.
    pub fn list<T: ListRow>(&self, state: &ListState, items: &[T], options: ListOptions) -> Element<'frame> {
        let first = state.first(items.len());
        let shown = if state.rows == 0 { items.len() } else { (first + state.rows as usize).min(items.len()) } - first;
        // Only the rows in view go to the kit, so a list may be as long as it likes.
        self.list_window(state, &items[first..first + shown], items.len(), options)
    }

    /// A row as lists draw it, with the item's coloured value and bitmap when it has them.
    pub fn list_row(&self, item: ListItem, selected: bool) -> Element<'frame> {
        if item.value_color.is_some() || item.bitmap.is_some() {
            let options = RowOptions { value_color: item.value_color, bitmap: item.bitmap };
            return self.list_row_with(item, selected, options);
        }
        Element::of(unsafe { qubix_ui_list_row(RawListEntry::of(item), selected) })
    }

    /// A row with a value in a colour of its own, or an icon read at run time, as the Store
    /// shows apps. The frame keeps a copy of the bitmap.
    pub fn list_row_with(&self, item: ListItem, selected: bool, options: RowOptions) -> Element<'frame> {
        let color = options.value_color.or(item.value_color).map_or(-1, |role| role as i32);
        let bitmap = options.bitmap.or(item.bitmap).map_or(std::ptr::null(), |bitmap| bitmap as *const Bitmap);
        Element::of(unsafe { qubix_ui_list_row_with(RawListEntry::of(item), selected, color, bitmap) })
    }

    /// Several options side by side, the chosen one marked. TabsState handles their keys.
    pub fn tabs(&self, state: &TabsState, labels: &[&str], options: TabsOptions) -> Element<'frame> {
        let (raw, count) = raw_strings(labels);
        let mut counts = [0; MAX_LABELS];
        for (into, from) in counts.iter_mut().zip(options.counts) {
            *into = *from;
        }
        Element::of(unsafe { qubix_ui_tabs_with(state, raw.as_ptr(), counts.as_ptr(), count, options.style as u32) })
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

    /// A label and its value on one line. A value that doesn't fit ends in "...".
    pub fn pair(&self, label: &str, value: &str, options: PairOptions) -> Element<'frame> {
        let width = options.label_width.unwrap_or(0);
        Element::of(unsafe {
            qubix_ui_pair(label.as_ptr(), label.len(), value.as_ptr(), value.len(), width, options.selected)
        })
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

    /// A header row, marked v when open and > when not, and the body indented under it.
    pub fn accordion(
        &self,
        title: &str,
        open: bool,
        body: Element<'frame>,
        options: AccordionOptions,
    ) -> Element<'frame> {
        let AccordionOptions { selected, disabled } = options;
        Element::of(unsafe { qubix_ui_accordion(title.as_ptr(), title.len(), open, body.id, selected, disabled) })
    }

    /// A notice with a bar down its left side, in the highlight when something failed.
    pub fn alert(&self, title: &str, message: &str, options: AlertOptions) -> Element<'frame> {
        Element::of(unsafe {
            qubix_ui_alert(title.as_ptr(), title.len(), message.as_ptr(), message.len(), options.failed)
        })
    }

    /// Actions one under the other; the state's selected one has the focus.
    pub fn menu(&self, state: &TabsState, labels: &[&str]) -> Element<'frame> {
        let (raw, count) = raw_strings(labels);
        Element::of(unsafe { qubix_ui_menu(state, raw.as_ptr(), count) })
    }

    /// Stars, value of them lit, out of most.
    pub fn rating(&self, value: usize, most: usize, options: RatingOptions) -> Element<'frame> {
        Element::of(unsafe { qubix_ui_rating(value as u32, most as u32, options.disabled) })
    }

    /// A field with the saved choice, and the choices under it while it is open.
    pub fn select(&self, labels: &[&str], saved: usize, options: SelectOptions) -> Element<'frame> {
        let (raw, count) = raw_strings(labels);
        let open = options.open.map_or(std::ptr::null(), |state| state as *const TabsState);
        Element::of(unsafe { qubix_ui_select(raw.as_ptr(), count, saved as u32, open, options.disabled) })
    }

    /// A bar in place of text that is still loading, as wide as this many characters.
    pub fn skeleton(&self, characters: usize) -> Element<'frame> {
        Element::of(unsafe { qubix_ui_skeleton(characters as u32) })
    }

    /// The steps of a task, the current one marked and those before it done.
    pub fn steps(&self, names: &[&str], current: usize, options: StepsOptions) -> Element<'frame> {
        let (raw, count) = raw_strings(names);
        let failed = options.failed.map_or(-1, |step| step as i32);
        Element::of(unsafe { qubix_ui_steps(raw.as_ptr(), count, current as u32, failed, options.disabled) })
    }

    /// Rows of cells in columns that line up. The first column takes the room the others
    /// leave; they are as wide as their widest cell. A row may be an array or a slice.
    pub fn table<'t, R: AsRef<[&'t str]>>(
        &self,
        columns: &[TableColumn],
        rows: &[R],
        options: TableOptions,
    ) -> Element<'frame> {
        let width = columns.len().min(MAX_COLUMNS);
        let mut raw_columns = [RawTableColumn { title: RawString::of(""), alignment: 0, color: -1 }; MAX_COLUMNS];
        for (into, column) in raw_columns.iter_mut().zip(columns) {
            let color = column.color.map_or(-1, |role| role as i32);
            *into = RawTableColumn { title: RawString::of(column.title), alignment: column.alignment as u32, color };
        }
        // The kit takes the cells row after row, width to a row.
        let height = MAX_CELLS.checked_div(width).map_or(0, |most| rows.len().min(MAX_TABLE_ROWS).min(most));
        let mut cells = [RawString::of(""); MAX_CELLS];
        for (index, row) in rows[..height].iter().enumerate() {
            for (into, cell) in cells[index * width..(index + 1) * width].iter_mut().zip(row.as_ref()) {
                *into = RawString::of(cell);
            }
        }
        let selected = options.selected.map_or(-1, |row| row as i32);
        let TableOptions { compact, disabled, .. } = options;
        Element::of(unsafe {
            qubix_ui_table(raw_columns.as_ptr(), width, cells.as_ptr(), height, selected, compact, disabled)
        })
    }

    /// Values as bars or points over a baseline. A `MISSING_SAMPLE` leaves a gap. It grows to
    /// the room it is given.
    pub fn chart(&self, values: &[i32], options: ChartOptions) -> Element<'frame> {
        let count = values.len().min(MAX_CHART_VALUES);
        let mut guides = [RawChartGuide { value: 0, label: RawString::of("") }; MAX_CHART_GUIDES];
        for (into, guide) in guides.iter_mut().zip(options.guides) {
            *into = RawChartGuide { value: guide.value, label: RawString::of(guide.label) };
        }
        let raw = RawChartOptions {
            low: options.low,
            high: options.high,
            cursor: options.cursor.map_or(-1, |at| at as i32),
            style: options.style as u32,
            disabled: options.disabled,
            threshold: options.threshold.unwrap_or(MISSING_SAMPLE),
            // 0 is the standard gap in C.
            gap: if options.gap.pixels() == 0 { -1 } else { options.gap.pixels() },
            unlit: options.unlit as u32,
            guides: guides.as_ptr(),
            guide_count: options.guides.len().min(MAX_CHART_GUIDES),
        };
        Element::of(unsafe { qubix_ui_chart_with(values.as_ptr(), count, raw) })
    }

    /// A sheet over the bottom of an element, leaving its first row in view. The kit places
    /// it once the screen is laid out.
    pub fn sheet(&self, over: Element<'frame>, content: Element<'frame>) {
        unsafe { qubix_ui_sheet(over.id, content.id) }
    }

    /// A popover beside an element, placed as a sheet is.
    pub fn popover(&self, beside: Element<'frame>, content: Element<'frame>) {
        unsafe { qubix_ui_popover(beside.id, content.id) }
    }

    /// Two framed panes that share the room, such as files and a preview. It fills its parent.
    pub fn split_view(
        &self,
        first: Element<'frame>,
        second: Element<'frame>,
        options: SplitOptions,
    ) -> Element<'frame> {
        let SplitOptions { share, stacked, disabled } = options;
        Element::of(unsafe { qubix_ui_split_view(first.id, second.id, share.min(100), stacked, disabled) })
    }
}

/// Stand-ins for the kit, so that cargo test runs without it. Text is 8 pixels a character. An
/// app's tests get them with the crate's stand-ins feature.
#[cfg(any(test, feature = "stand-ins"))]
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
        disabled: GREY,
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
                plugged: false,
                battery_unknown: false,
            },
            scale: 1,
            frame_size: (WIDTH * HEIGHT * 2) as usize,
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
    extern "C" fn qubix_line_height(font: u32) -> i32 {
        qubix_text_height(font) + 4
    }
    #[no_mangle]
    extern "C" fn qubix_rect_contains(rect: Rect, x: i32, y: i32) -> bool {
        x >= rect.x && x < rect.x + rect.w && y >= rect.y && y < rect.y + rect.h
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
    extern "C" fn qubix_local_time(_: i64) -> DateTime {
        DateTime { year: 1970, month: 1, day: 1, hour: 0, minute: 0, second: 0 }
    }
    fn sample_path(folder: &str, name: *const u8, length: usize, buffer: *mut u8, size: usize) -> usize {
        let name = unsafe { std::slice::from_raw_parts(name, length) };
        let path = [folder.as_bytes(), name].concat();
        if path.len() >= size {
            return 0;
        }
        unsafe { std::ptr::copy_nonoverlapping(path.as_ptr(), buffer, path.len()) };
        path.len()
    }
    #[no_mangle]
    extern "C" fn qubix_config_path(name: *const u8, length: usize, buffer: *mut u8, size: usize) -> usize {
        sample_path("/home/pi/.config/qubix/", name, length, buffer, size)
    }
    #[no_mangle]
    extern "C" fn qubix_state_path(name: *const u8, length: usize, buffer: *mut u8, size: usize) -> usize {
        sample_path("/home/pi/.local/state/qubix/", name, length, buffer, size)
    }
    // The clipboard is one text of the test's thread, not the user's.
    thread_local! {
        static CLIPBOARD: RefCell<Vec<u8>> = const { RefCell::new(Vec::new()) };
    }
    #[no_mangle]
    extern "C" fn qubix_clipboard_write(text: *const u8, length: usize) -> bool {
        if length > crate::MAX_CLIPBOARD {
            return false;
        }
        CLIPBOARD.set(unsafe { std::slice::from_raw_parts(text, length) }.to_vec());
        true
    }
    #[no_mangle]
    extern "C" fn qubix_clipboard_read(buffer: *mut u8, size: usize) -> usize {
        CLIPBOARD.with_borrow(|text| {
            if text.len() > size {
                return 0;
            }
            unsafe { std::ptr::copy_nonoverlapping(text.as_ptr(), buffer, text.len()) };
            text.len()
        })
    }
    // The app was opened for the example of Camera. A report is noted as a call.
    #[no_mangle]
    extern "C" fn qubix_example_name(length: *mut usize) -> *const u8 {
        unsafe { *length = 11 };
        b"camera-zoom".as_ptr()
    }
    #[no_mangle]
    extern "C" fn qubix_example_done() {
        call("example done".into());
    }
    #[no_mangle]
    extern "C" fn qubix_help_open() {
        call("help open".into());
    }
    // No SPI device opens here.
    #[no_mangle]
    extern "C" fn qubix_spi_open(_: *const u8, _: usize, _: u8, _: u32) -> i32 {
        -1
    }
    #[no_mangle]
    extern "C" fn qubix_spi_transfer(_: i32, _: *const u8, _: *mut u8, _: usize) -> bool {
        false
    }
    #[no_mangle]
    extern "C" fn qubix_spi_close(_: i32) {}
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

    /// An open field: its text, and the most bytes it takes.
    struct OpenField {
        text: String,
        limit: usize,
    }

    thread_local! {
        /// The open fields, by number; a closed field's number is given to the next one. A key
        /// types a character or Space, or Backspace deletes the last character. There is no
        /// Pinyin.
        static FIELDS: RefCell<Vec<Option<OpenField>>> = const { RefCell::new(Vec::new()) };
    }

    fn with_field<R>(field: i32, use_field: impl FnOnce(&mut OpenField) -> R) -> Option<R> {
        FIELDS.with_borrow_mut(|fields| fields.get_mut(usize::try_from(field).ok()?)?.as_mut().map(use_field))
    }

    #[no_mangle]
    extern "C" fn qubix_field_open(limit: usize, _: bool) -> i32 {
        FIELDS.with_borrow_mut(|fields| {
            let open = Some(OpenField { text: String::new(), limit });
            match fields.iter().position(Option::is_none) {
                Some(free) => {
                    fields[free] = open;
                    free as i32
                }
                None if fields.len() < MAX_FIELDS => {
                    fields.push(open);
                    fields.len() as i32 - 1
                }
                None => -1,
            }
        })
    }
    #[no_mangle]
    extern "C" fn qubix_field_close(field: i32) {
        FIELDS
            .with_borrow_mut(|fields| usize::try_from(field).ok().and_then(|at| fields.get_mut(at)).map(Option::take));
    }
    #[no_mangle]
    extern "C" fn qubix_field_key(field: i32, key: Key) -> u32 {
        const IGNORED: u32 = 0;
        const USED: u32 = 1;
        const CHANGED: u32 = 2;
        if !key.down || key.ctrl || key.alt {
            return IGNORED;
        }
        with_field(field, |field| {
            let typed = match key.named {
                key::CHARACTER => key.character as char,
                key::SPACE => ' ',
                key::BACKSPACE => return if field.text.pop().is_some() { CHANGED } else { USED },
                _ => return IGNORED,
            };
            if field.text.len() + typed.len_utf8() > field.limit {
                return USED;
            }
            field.text.push(typed);
            CHANGED
        })
        .unwrap_or(IGNORED)
    }
    #[no_mangle]
    extern "C" fn qubix_field_text(field: i32, length: *mut usize) -> *const u8 {
        // The text stays where it is until the field changes, as in the kit.
        let (text, size) =
            with_field(field, |field| (field.text.as_ptr(), field.text.len())).unwrap_or((b"".as_ptr(), 0));
        unsafe { *length = size };
        text
    }
    #[no_mangle]
    extern "C" fn qubix_field_set_text(field: i32, text: *const u8, length: usize) {
        let new = text_of(text, length);
        with_field(field, |field| field.text = new);
    }
    // A field here has no Pinyin: it never spells a word, and it types English.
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

    // The Ui. A frame keeps what was built, so that tests can look at it.

    /// An element that a stand-in frame made: what it is, its text, its parent and its style.
    #[derive(Clone, Default, Debug)]
    pub struct Built {
        pub kind: &'static str,
        pub text: String,
        pub parent: Option<usize>,
        pub style: Vec<(&'static str, i32)>,
    }

    /// What a stand-in frame built, and the calls for the whole screen, such as "title Find".
    #[derive(Default)]
    pub struct Frame {
        pub elements: Vec<Built>,
        pub calls: Vec<String>,
        root: Option<usize>,
        paints: Vec<(PaintFunction, usize)>,
        /// Text that qubix_ui_keep copied, which lasts until the next frame.
        kept: Vec<Box<[u8]>>,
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
        call(format!("uptime {} cap {}", status.uptime, status.cap));
    }
    #[no_mangle]
    extern "C" fn qubix_ui_hint(key: *const u8, key_length: usize, action: *const u8, action_length: usize) {
        call(format!("hint {} {}", text_of(key, key_length), text_of(action, action_length)));
    }
    #[no_mangle]
    extern "C" fn qubix_ui_help(keys: *const RawHint, count: usize) {
        let all = if count == 0 { &[][..] } else { unsafe { std::slice::from_raw_parts(keys, count) } };
        for each in all {
            call(format!("help {} {}", text_of(each.key, each.key_length), text_of(each.action, each.action_length)));
        }
    }
    #[no_mangle]
    extern "C" fn qubix_ui_own_help() {
        call("own help".into());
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
    extern "C" fn qubix_ui_screen(screen: *const app::RawScreen) {
        let screen = unsafe { &*screen };
        if !screen.title.text.is_null() {
            call(format!("title {}", text_of(screen.title.text, screen.title.length)));
        }
        // As in the kit, a question's hints replace the screen's.
        let (hints, count) = if screen.modal >= 0 {
            (screen.modal_hints, screen.modal_hint_count)
        } else {
            (screen.hints, screen.hint_count)
        };
        let all = if count == 0 { &[][..] } else { unsafe { std::slice::from_raw_parts(hints, count) } };
        for hint in all {
            call(format!("hint {} {}", text_of(hint.key, hint.key_length), text_of(hint.action, hint.action_length)));
        }
        if screen.pages > 0 {
            call(format!("pages {} {}", screen.pages, screen.page));
        }
        if screen.body >= 0 {
            call(format!("body {}", screen.body));
        }
        if screen.modal >= 0 {
            let text =
                FRAME.with_borrow(|frame| frame.elements.get(screen.modal as usize).map(|found| found.text.clone()));
            call(format!("modal {}", text.unwrap_or_default()));
        }
        if !screen.notification.text.is_null() {
            call(format!("notification {}", text_of(screen.notification.text, screen.notification.length)));
        }
    }
    #[no_mangle]
    extern "C" fn qubix_ui_keep(text: *const u8, length: usize, kept: *mut usize) -> *const u8 {
        let copy: Box<[u8]> =
            if length == 0 { Box::new([]) } else { unsafe { std::slice::from_raw_parts(text, length) }.into() };
        let at = copy.as_ptr();
        FRAME.with_borrow_mut(|frame| frame.kept.push(copy));
        unsafe { *kept = length };
        at
    }
    #[no_mangle]
    extern "C" fn qubix_limit_reached(limit: u32, capacity: usize) {
        call(format!("limit {limit} {capacity}"));
    }
    #[no_mangle]
    extern "C" fn qubix_ui_dialog_box(
        message: *const u8,
        length: usize,
        answers: *const RawString,
        count: usize,
        _: *const TabsState,
        _: i32,
    ) -> i32 {
        make("dialog", format!("{} {}", text_of(message, length), strings_of(answers, count)))
    }
    #[no_mangle]
    extern "C" fn qubix_ui_slider_value(range: *const app::RawRange) -> i32 {
        make("slider value", unsafe { (*range).value }.to_string())
    }
    #[no_mangle]
    extern "C" fn qubix_ui_stepper(range: *const app::RawRange) -> i32 {
        make("stepper", unsafe { (*range).value }.to_string())
    }
    #[no_mangle]
    extern "C" fn qubix_ui_choice(labels: *const RawString, count: usize, _: u32, _: bool) -> i32 {
        make("choice", strings_of(labels, count))
    }
    #[no_mangle]
    extern "C" fn qubix_ui_input_with(_: i32, prompt: *const u8, length: usize, _: bool, _: bool, _: bool) -> i32 {
        make("input", text_of(prompt, length))
    }
    #[no_mangle]
    extern "C" fn qubix_ui_form_field(label: *const u8, length: usize, _: i32, control: i32, _: bool, _: bool) -> i32 {
        let field = make("form field", text_of(label, length));
        FRAME.with_borrow_mut(|frame| {
            if let Some(found) = frame.elements.get_mut(control as usize) {
                found.parent = Some(field as usize);
            }
        });
        field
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
    /// Takes any 24 lines of 24 characters and marks the top left pixel.
    #[no_mangle]
    extern "C" fn qubix_bitmap_parse(_: *const u8, length: usize, bitmap: *mut Bitmap) -> bool {
        unsafe { *bitmap = Bitmap { rows: [0; 24] } };
        if length != 24 * 25 {
            return false;
        }
        unsafe { (*bitmap).rows[0] = 1 };
        true
    }
    #[no_mangle]
    extern "C" fn qubix_ui_bitmap(bitmap: *const Bitmap) -> i32 {
        make("bitmap", unsafe { (*bitmap).rows[0] }.to_string())
    }

    thread_local! {
        static VIEW: Cell<Option<extern "C" fn(*const Context)>> = const { Cell::new(None) };
    }

    /// Calls the view that qubix_use_view set, as the kit does for each frame, and says
    /// whether there was one.
    pub fn render_view(context: &Context) -> bool {
        let Some(view) = VIEW.get() else { return false };
        qubix_ui_begin(std::ptr::null_mut());
        view(context);
        true
    }

    #[no_mangle]
    extern "C" fn qubix_use_view(view: Option<extern "C" fn(*const Context)>) {
        VIEW.set(view);
    }

    thread_local! {
        static END: Cell<Option<extern "C" fn()>> = const { Cell::new(None) };
    }

    /// Ends the app as the kit does, and says whether the app wanted to hear of it.
    pub fn end_app() -> bool {
        END.take().map(|end| end()).is_some()
    }

    #[no_mangle]
    extern "C" fn qubix_at_end(end: Option<extern "C" fn()>) {
        END.set(end);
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
    extern "C" fn qubix_element_padding_x(element: i32, space: i32) -> i32 {
        style(element, "padding_x", space)
    }
    #[no_mangle]
    extern "C" fn qubix_element_padding_y(element: i32, space: i32) -> i32 {
        style(element, "padding_y", space)
    }
    #[no_mangle]
    extern "C" fn qubix_element_padding_top(element: i32, space: i32) -> i32 {
        style(element, "padding_top", space)
    }
    #[no_mangle]
    extern "C" fn qubix_element_padding_right(element: i32, space: i32) -> i32 {
        style(element, "padding_right", space)
    }
    #[no_mangle]
    extern "C" fn qubix_element_padding_bottom(element: i32, space: i32) -> i32 {
        style(element, "padding_bottom", space)
    }
    #[no_mangle]
    extern "C" fn qubix_element_padding_left(element: i32, space: i32) -> i32 {
        style(element, "padding_left", space)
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
    extern "C" fn qubix_element_border_top(element: i32, role: u32) -> i32 {
        style(element, "border_top", role as i32)
    }
    #[no_mangle]
    extern "C" fn qubix_element_border_bottom(element: i32, role: u32) -> i32 {
        style(element, "border_bottom", role as i32)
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
    #[no_mangle]
    extern "C" fn qubix_element_selectable(element: i32, selected: bool) -> i32 {
        style(element, "selectable", selected.into())
    }
    #[no_mangle]
    extern "C" fn qubix_element_selectable_tile(element: i32, selected: bool) -> i32 {
        style(element, "selectable_tile", selected.into())
    }
    // The theme of these tests fills the selection.
    #[no_mangle]
    extern "C" fn qubix_ui_selected_role(selected: bool, role: u32) -> u32 {
        if selected {
            Role::TextOnMain as u32
        } else {
            role
        }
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
    #[no_mangle]
    extern "C" fn qubix_list_clamp(state: *mut ListState, count: usize) {
        let state = unsafe { &mut *state };
        state.selected = state.selected.min((count as u32).saturating_sub(1));
        // A shorter list shows as many rows as it can.
        state.top = state.top.min((count as u32).saturating_sub(state.rows));
    }
    #[no_mangle]
    extern "C" fn qubix_list_move_by(state: *mut ListState, steps: i32, count: usize) -> u32 {
        qubix_list_clamp(state, count);
        let state = unsafe { &mut *state };
        if count == 0 {
            return 0;
        }
        let target = (i64::from(state.selected) + i64::from(steps)).clamp(0, count as i64 - 1) as u32;
        if target == state.selected {
            return 0;
        }
        state.selected = target;
        1
    }
    fn tabs_move(state: &mut TabsState, forward: bool, around: bool, count: u32) -> u32 {
        if count == 0 {
            return 0;
        }
        if state.disabled {
            return 2;
        }
        state.selected = match (forward, state.selected) {
            (true, selected) if selected + 1 < count => selected + 1,
            (true, _) if around => 0,
            (false, selected) if selected > 0 => selected - 1,
            (false, _) if around => count - 1,
            _ => return 0,
        };
        1
    }
    #[no_mangle]
    extern "C" fn qubix_tabs_key_with(state: *mut TabsState, key: Key, count: usize, pages: bool, typing: bool) -> u32 {
        let state = unsafe { &mut *state };
        if !key.down {
            return 0;
        }
        state.selected = state.selected.min((count as u32).saturating_sub(1));
        let around = state.wrap && !(pages && key.repeat);
        let (back, forward) = if state.vertical { (1, 2) } else { (3, 4) };
        let is = |letter: u8, name: u32| {
            key.named == name || (!typing && key.named == key::CHARACTER && key.character == letter)
        };
        match nav_code(&key, typing) {
            code if code == back => tabs_move(state, false, around, count as u32),
            code if code == forward => tabs_move(state, true, around, count as u32),
            _ if pages && is(b'l', key::PGUP) => tabs_move(state, false, around, count as u32),
            _ if pages && is(b'm', key::PGDN) => tabs_move(state, true, around, count as u32),
            _ => 0,
        }
    }
    #[no_mangle]
    extern "C" fn qubix_tabs_next(state: *mut TabsState, count: usize) -> u32 {
        let state = unsafe { &mut *state };
        state.selected = state.selected.min((count as u32).saturating_sub(1));
        tabs_move(state, true, state.wrap, count as u32)
    }

    #[no_mangle]
    extern "C" fn qubix_ui_list_window_with(
        state: *const ListState,
        shown: *const RawListEntryWith,
        count: usize,
        total: usize,
        options: RawListOptions,
    ) -> i32 {
        let all = if count == 0 { &[][..] } else { unsafe { std::slice::from_raw_parts(shown, count) } };
        let labels = all.iter().map(|item| text_of(item.entry.label.text, item.entry.label.length)).collect::<Vec<_>>();
        let list = make("list", labels.join(","));
        style(list, "selected", unsafe { (*state).selected } as i32);
        style(list, "total", total as i32);
        style(list, "scroll_bar", options.scroll_bar.into());
        style(list, "compact", options.compact.into());
        style(list, "dense", options.dense.into());
        style(list, "disabled", options.disabled.into());
        // The first row with a colour or a bitmap, by its colour and the first row of its bitmap.
        if let Some(rich) = all.iter().find(|item| item.value_color >= 0 || !item.bitmap.is_null()) {
            style(list, "value_color", rich.value_color);
            style(list, "bitmap", if rich.bitmap.is_null() { -1 } else { unsafe { (*rich.bitmap).rows[0] as i32 } });
        }
        list
    }
    #[no_mangle]
    extern "C" fn qubix_ui_list_row(item: RawListEntry, selected: bool) -> i32 {
        let row = make("list_row", text_of(item.label.text, item.label.length));
        style(row, "selected", selected.into())
    }
    #[no_mangle]
    extern "C" fn qubix_ui_list_row_with(
        item: RawListEntry,
        selected: bool,
        value_color: i32,
        bitmap: *const Bitmap,
    ) -> i32 {
        let row = make("list_row", text_of(item.label.text, item.label.length));
        style(row, "selected", selected.into());
        style(row, "value_color", value_color);
        style(row, "bitmap", if bitmap.is_null() { -1 } else { unsafe { (*bitmap).rows[0] as i32 } })
    }
    #[no_mangle]
    extern "C" fn qubix_ui_tabs_with(
        state: *const TabsState,
        labels: *const RawString,
        counts: *const u32,
        count: usize,
        style_index: u32,
    ) -> i32 {
        let tabs = make("tabs", strings_of(labels, count));
        let counts =
            if counts.is_null() || count == 0 { &[][..] } else { unsafe { std::slice::from_raw_parts(counts, count) } };
        let counts = counts.iter().map(u32::to_string).collect::<Vec<_>>().join(",");
        FRAME.with_borrow_mut(|frame| frame.calls.push(format!("counts {counts}")));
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
    extern "C" fn qubix_ui_pair(
        label: *const u8,
        label_length: usize,
        value: *const u8,
        value_length: usize,
        label_width: i32,
        selected: bool,
    ) -> i32 {
        let pair = make("pair", format!("{} = {}", text_of(label, label_length), text_of(value, value_length)));
        style(pair, "label_width", label_width);
        style(pair, "selected", selected.into())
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
    #[no_mangle]
    extern "C" fn qubix_ui_accordion(
        title: *const u8,
        length: usize,
        expanded: bool,
        body: i32,
        selected: bool,
        disabled: bool,
    ) -> i32 {
        let accordion = make("accordion", text_of(title, length));
        qubix_element_child(accordion, body);
        style(accordion, "open", expanded.into());
        style(accordion, "selected", selected.into());
        style(accordion, "disabled", disabled.into())
    }
    #[no_mangle]
    extern "C" fn qubix_ui_alert(
        title: *const u8,
        title_length: usize,
        message: *const u8,
        message_length: usize,
        failed: bool,
    ) -> i32 {
        let alert = make("alert", format!("{}: {}", text_of(title, title_length), text_of(message, message_length)));
        style(alert, "failed", failed.into())
    }
    #[no_mangle]
    extern "C" fn qubix_ui_menu(state: *const TabsState, labels: *const RawString, count: usize) -> i32 {
        let menu = make("menu", strings_of(labels, count));
        style(menu, "selected", unsafe { (*state).selected } as i32)
    }
    #[no_mangle]
    extern "C" fn qubix_ui_rating(value: u32, most: u32, disabled: bool) -> i32 {
        let rating = make("rating", format!("{value} of {most}"));
        style(rating, "disabled", disabled.into())
    }
    #[no_mangle]
    extern "C" fn qubix_ui_select(
        labels: *const RawString,
        count: usize,
        saved: u32,
        open: *const TabsState,
        disabled: bool,
    ) -> i32 {
        let select = make("select", strings_of(labels, count));
        style(select, "saved", saved as i32);
        style(select, "open", if open.is_null() { -1 } else { unsafe { (*open).selected as i32 } });
        style(select, "disabled", disabled.into())
    }
    #[no_mangle]
    extern "C" fn qubix_ui_skeleton(characters: u32) -> i32 {
        make("skeleton", characters.to_string())
    }
    #[no_mangle]
    extern "C" fn qubix_ui_steps(
        names: *const RawString,
        count: usize,
        current: u32,
        failed: i32,
        disabled: bool,
    ) -> i32 {
        let steps = make("steps", strings_of(names, count));
        style(steps, "current", current as i32);
        style(steps, "failed", failed);
        style(steps, "disabled", disabled.into())
    }
    #[no_mangle]
    extern "C" fn qubix_ui_table(
        columns: *const RawTableColumn,
        column_count: usize,
        cells: *const RawString,
        row_count: usize,
        selected: i32,
        compact: bool,
        disabled: bool,
    ) -> i32 {
        let columns =
            if column_count == 0 { &[][..] } else { unsafe { std::slice::from_raw_parts(columns, column_count) } };
        let titles = columns.iter().map(|column| text_of(column.title.text, column.title.length)).collect::<Vec<_>>();
        let table = make("table", format!("{} | {}", titles.join(","), strings_of(cells, column_count * row_count)));
        style(table, "end", columns.iter().filter(|column| column.alignment == Justify::End as u32).count() as i32);
        style(table, "color", columns.iter().map(|column| column.color).max().unwrap_or(-1));
        style(table, "selected", selected);
        style(table, "compact", compact.into());
        style(table, "disabled", disabled.into())
    }
    #[no_mangle]
    extern "C" fn qubix_ui_chart_with(values: *const i32, count: usize, options: RawChartOptions) -> i32 {
        let values = if count == 0 { &[][..] } else { unsafe { std::slice::from_raw_parts(values, count) } };
        let chart = make("chart", values.iter().map(i32::to_string).collect::<Vec<_>>().join(","));
        style(chart, "range", options.low * 1000 + options.high);
        style(chart, "cursor", options.cursor);
        style(chart, "style", options.style as i32);
        style(chart, "disabled", options.disabled.into());
        if options.threshold != MISSING_SAMPLE {
            style(chart, "threshold", options.threshold);
        }
        style(chart, "gap", options.gap);
        style(chart, "unlit", options.unlit as i32);
        for index in 0..options.guide_count {
            let guide = unsafe { *options.guides.add(index) };
            call(format!("guide {} {}", guide.value, text_of(guide.label.text, guide.label.length)));
        }
        chart
    }
    #[no_mangle]
    extern "C" fn qubix_ui_sheet(over: i32, content: i32) {
        call(format!("sheet {over} {content}"));
    }
    #[no_mangle]
    extern "C" fn qubix_ui_popover(beside: i32, content: i32) {
        call(format!("popover {beside} {content}"));
    }
    #[no_mangle]
    extern "C" fn qubix_ui_split_view(first: i32, second: i32, share: u8, stacked: bool, disabled: bool) -> i32 {
        let split = make("split_view", String::new());
        qubix_element_child(split, first);
        qubix_element_child(split, second);
        style(split, "share", share.into());
        style(split, "stacked", stacked.into());
        style(split, "disabled", disabled.into())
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
    fn an_image_that_is_too_short_for_a_large_rect_draws_nothing() {
        let mut canvas = Canvas::new(std::ptr::null_mut());
        for (w, h) in [(32_000, 24_000), (i32::MAX, i32::MAX), (-32_000, -24_000), (2, 2)] {
            canvas.image(Rect { x: 0, y: 0, w, h }, &[1, 2, 3]);
        }
    }

    #[test]
    fn files_and_devices_reach_the_kit() {
        assert_eq!(config_path("tree.conf").as_deref(), Some("/home/pi/.config/qubix/tree.conf"));
        assert_eq!(state_path("scores").as_deref(), Some("/home/pi/.local/state/qubix/scores"));
        assert_eq!(local_time(0).year, 1970);
        assert!(Spi::open("/dev/spidev0.1", 0, 2_000_000).is_none());
    }

    #[test]
    fn the_clipboard_reaches_the_kit() {
        assert!(write_clipboard("你好"));
        assert_eq!(read_clipboard(), "你好");
        assert!(!write_clipboard(&"x".repeat(MAX_CLIPBOARD + 1)));
        assert_eq!(read_clipboard(), "你好");
        assert!(write_clipboard(""));
        assert_eq!(read_clipboard(), "");
    }

    #[test]
    fn the_tour_example_reaches_the_kit() {
        assert_eq!(example_name(), Some("camera-zoom"));
        example_done();
        assert!(built(|frame| frame.calls.iter().any(|call| call == "example done")));
    }

    #[test]
    fn the_states_are_laid_out_as_in_the_c_interface() {
        assert_eq!(std::mem::size_of::<ListState>(), 20);
        assert_eq!(std::mem::offset_of!(ListState, top), 8);
        assert_eq!(std::mem::offset_of!(ListState, scroll), 12);
        assert_eq!(std::mem::offset_of!(ListState, typing), 17);
        // The kit reads and writes the 8 bytes up to disabled. What the binding adds comes after.
        assert_eq!(std::mem::offset_of!(TabsState, disabled), 6);
        assert!(std::mem::offset_of!(TabsState, pages) > 6 && std::mem::offset_of!(TabsState, typing) > 6);
        assert_eq!(std::mem::size_of::<RawListEntry>(), 40);
        assert_eq!(std::mem::size_of::<RawListEntryWith>(), 56);
        assert_eq!(std::mem::size_of::<RawListOptions>(), 4);
        assert_eq!(std::mem::size_of::<Context>(), 40);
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
            ui.title("Find");
            ui.hint("Ent", "Open");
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
        assert_eq!(calls, ["title Find", "hint Ent Open", "status 82 3", "uptime 192 cap 0", "end"]);
    }

    #[test]
    fn the_help_gets_the_other_keys_of_a_screen() {
        let (_, calls) = build(|ui| {
            ui.help(&[Hint { key: "Ctrl+S", action: "Save" }, Hint { key: "Tab", action: "Next" }]);
            ui.own_help();
            open_help();
        });
        assert_eq!(calls[..4], ["help Ctrl+S Save", "help Tab Next", "own help", "help open"]);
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
        let options = ListOptions { scroll_bar: true, compact: true, ..ListOptions::default() };
        let (elements, _) = build(|ui| ui.add(ui.list(&state, &names, options)));
        assert_eq!(elements[0].text, "c,d,e");
        assert_eq!(style_of(&elements[0], "selected"), Some(4));
        assert_eq!(style_of(&elements[0], "total"), Some(6));
        assert_eq!(style_of(&elements[0], "scroll_bar"), Some(1));
        assert_eq!(style_of(&elements[0], "compact"), Some(1));
        let long = ["row"; 2000];
        let state = ListState { selected: 1500, rows: 4, ..ListState::new() };
        let (elements, _) = build(|ui| ui.add(ui.list(&state, &long, ListOptions::default())));
        assert_eq!(elements[0].text.split(',').count(), 4);
        assert_eq!(style_of(&elements[0], "total"), Some(2000));
    }

    #[test]
    fn sides_one_edge_a_pair_and_a_bitmap_reach_the_kit() {
        let icon = Bitmap::parse(&".".repeat(24 * 25)).expect("24 lines of 24");
        assert_eq!(Bitmap::parse("#"), None);
        let (elements, _) = build(|ui| {
            ui.add([
                ui.text("Header").padding_x(Space::Medium).padding_y(Space::Tiny).border_bottom(Role::Highlight),
                ui.column()
                    .padding_top(Space::Small)
                    .padding_right(Space::Large)
                    .padding_bottom(Space::Px(1))
                    .padding_left(Space::None)
                    .border_top(Role::Main),
                ui.pair("Wi-Fi", "3 of 4", PairOptions { label_width: Some(80), selected: true }),
                ui.bitmap(&icon),
            ]);
        });
        assert_eq!(style_of(&elements[0], "padding_x"), Some(8));
        assert_eq!(style_of(&elements[0], "padding_y"), Some(2));
        assert_eq!(style_of(&elements[0], "border_bottom"), Some(Role::Highlight as i32));
        let sides =
            ["padding_top", "padding_right", "padding_bottom", "padding_left"].map(|side| style_of(&elements[1], side));
        assert_eq!(sides, [Some(4), Some(12), Some(1), Some(0)]);
        assert_eq!(style_of(&elements[1], "border_top"), Some(Role::Main as i32));
        assert_eq!((elements[2].text.as_str(), style_of(&elements[2], "label_width")), ("Wi-Fi = 3 of 4", Some(80)));
        assert_eq!((elements[3].kind, elements[3].text.as_str()), ("bitmap", "1"));
    }

    thread_local! {
        static SEEN_UPTIME: Cell<u32> = const { Cell::new(0) };
    }

    fn view_with_status(ui: &mut Ui) {
        SEEN_UPTIME.set(ui.status.uptime);
        ui.title("View");
    }

    #[test]
    fn a_view_gets_the_context_and_ends_its_frame() {
        use_view(view_with_status);
        let mut context = context(&THEME);
        context.status.uptime = 75;
        assert!(super::stand_ins::render_view(&context));
        assert_eq!(SEEN_UPTIME.get(), 75);
        let calls = built(|frame| frame.calls.clone());
        assert_eq!(calls, ["title View", "status 82 3", "uptime 75 cap 0", "end"]);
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
    fn pages_turn_as_on_home_and_leave_the_letters_to_a_field() {
        let mut pages = TabsState { pages: true, ..TabsState::new() };
        assert_eq!(pages.handle_key(&Key::typed('l'), 3), Some(TabsEvent::Select(2)));
        assert_eq!(pages.handle_key(&Key { repeat: true, ..Key::typed('m') }, 3), None);
        assert_eq!(pages.handle_key(&Key::typed('m'), 3), Some(TabsEvent::Select(0)));
        assert_eq!(pages.handle_key(&Key { repeat: true, ..Key::typed('m') }, 3), Some(TabsEvent::Select(1)));
        pages.typing = true;
        assert_eq!(pages.handle_key(&Key::typed('m'), 3), None);
        assert_eq!(pages.handle_key(&Key::typed('c'), 3), None);
        assert_eq!(pages.handle_key(&Key::named(key::PGDN), 3), Some(TabsEvent::Select(2)));
        assert_eq!(pages.handle_key(&Key::named(key::PGUP), 3), Some(TabsEvent::Select(1)));
        assert_eq!(TabsState::new().handle_key(&Key::typed('m'), 3), None);
        assert_eq!(TabsState::new().handle_key(&Key::named(key::PGDN), 3), None);
    }

    #[test]
    fn a_row_with_a_colour_and_a_bitmap_and_tabs_with_counts_reach_the_kit() {
        let icon = Bitmap::parse(&".".repeat(24 * 25)).expect("24 lines of 24");
        let item = ListItem { label: "Pocket Timer", value: Some("Update"), ..ListItem::default() };
        let state = TabsState { selected: 2, ..TabsState::new() };
        let (elements, calls) = build(|ui| {
            ui.add([
                ui.list_row_with(item, false, RowOptions { value_color: Some(Role::Highlight), bitmap: Some(&icon) }),
                ui.list_row_with(item, true, RowOptions::default()),
                ui.tabs(
                    &state,
                    &["Browse", "Installed", "Updates"],
                    TabsOptions { counts: &[0, 0, 3], ..TabsOptions::default() },
                ),
                ui.tabs(&state, &["a", "b"], TabsOptions::default()),
            ]);
        });
        assert_eq!(style_of(&elements[0], "value_color"), Some(Role::Highlight as i32));
        assert_eq!(style_of(&elements[0], "bitmap"), Some(1));
        assert_eq!((style_of(&elements[1], "value_color"), style_of(&elements[1], "bitmap")), (Some(-1), Some(-1)));
        assert_eq!(elements[2].text, "Browse,Installed,Updates");
        assert_eq!(calls[..2], ["counts 0,0,3", "counts 0,0"]);
    }

    #[test]
    fn the_components_of_the_controls_reach_the_kit() {
        let open = TabsState { selected: 1, ..TabsState::new() };
        let (elements, calls) = build(|ui| {
            let body = ui.text("Volume 70%");
            let list = ui.column();
            ui.add([
                ui.accordion("Audio", true, body, AccordionOptions { selected: true, disabled: false }),
                ui.alert("Could not save", "Free 2 MB.", AlertOptions { failed: true }),
                ui.menu(&open, &["Copy", "Paste"]),
                ui.rating(2, 3, RatingOptions::default()),
                ui.select(&["Default", "Orange"], 0, SelectOptions { open: Some(&open), disabled: false }),
                ui.skeleton(6),
                ui.steps(&["Copy", "Check"], 1, StepsOptions { failed: Some(1), disabled: false }),
                list,
            ]);
            ui.sheet(list, ui.text("Night train"));
            ui.popover(list, ui.text("Dims"));
        });
        let kinds: Vec<_> = elements.iter().map(|element| element.kind).collect();
        assert_eq!(kinds[..3], ["text", "column", "accordion"]);
        assert_eq!(elements[0].parent, Some(2));
        assert_eq!(elements[3].text, "Could not save: Free 2 MB.");
        assert_eq!(style_of(&elements[4], "selected"), Some(1));
        assert_eq!(elements[5].text, "2 of 3");
        assert_eq!(style_of(&elements[6], "open"), Some(1));
        assert_eq!(style_of(&elements[8], "failed"), Some(1));
        assert!(calls.contains(&"sheet 1 10".to_string()) && calls.contains(&"popover 1 11".to_string()));
    }

    #[test]
    fn a_table_passes_its_cells_row_after_row_and_a_chart_its_values() {
        let columns = [
            TableColumn { title: "Track", ..TableColumn::default() },
            TableColumn { title: "Peak", alignment: Justify::End, color: Some(Role::Highlight) },
        ];
        let rows = [["Bass", "-8"], ["Drum", "-4"]];
        let (elements, _) = build(|ui| {
            ui.add([
                ui.table(&columns, &rows, TableOptions { selected: Some(1), compact: true, disabled: false }),
                // A short row leaves its last cells empty.
                ui.table(&columns, &[&["Bass"][..]], TableOptions::default()),
                ui.chart(&[-60, -50], ChartOptions { low: -80, high: -40, cursor: Some(1), ..ChartOptions::default() }),
                ui.split_view(ui.text("a"), ui.text("b"), SplitOptions { share: 200, ..SplitOptions::default() }),
            ]);
        });
        assert_eq!(elements[0].text, "Track,Peak | Bass,-8,Drum,-4");
        assert_eq!(
            (style_of(&elements[0], "end"), style_of(&elements[0], "color")),
            (Some(1), Some(Role::Highlight as i32))
        );
        assert_eq!(style_of(&elements[0], "selected"), Some(1));
        assert_eq!(elements[1].text, "Track,Peak | Bass,");
        assert_eq!((elements[2].text.as_str(), style_of(&elements[2], "cursor")), ("-60,-50", Some(1)));
        assert_eq!(style_of(&elements[5], "share"), Some(100));
        assert_eq!(elements[3].parent, Some(5));
    }

    #[test]
    fn labels_past_what_the_kit_takes_are_left_out() {
        let labels = ["tab"; MAX_LABELS + 3];
        let (elements, _) = build(|ui| ui.add(ui.tabs(&TabsState::new(), &labels, TabsOptions::default())));
        assert_eq!(elements[0].text.split(',').count(), MAX_LABELS);
    }

    #[test]
    fn a_dense_list_and_rows_with_a_colour_or_a_bitmap_reach_the_kit() {
        let icon = Bitmap::parse(&".".repeat(24 * 25)).expect("24 lines of 24");
        let items = [
            ListItem { label: "Wi-Fi", value: Some("on"), ..ListItem::default() },
            ListItem {
                label: "Store",
                value: Some("Update"),
                value_color: Some(Role::Highlight),
                bitmap: Some(&icon),
                ..ListItem::default()
            },
        ];
        let options = ListOptions { dense: true, compact: true, ..ListOptions::default() };
        let (elements, _) =
            build(|ui| ui.add([ui.list(&ListState::new(), &items, options), ui.list_row(items[1], true)]));
        assert_eq!(elements[0].text, "Wi-Fi,Store");
        assert_eq!((style_of(&elements[0], "dense"), style_of(&elements[0], "compact")), (Some(1), Some(1)));
        assert_eq!(style_of(&elements[0], "value_color"), Some(Role::Highlight as i32));
        assert_eq!(style_of(&elements[0], "bitmap"), Some(icon.rows[0] as i32));
        assert_eq!(style_of(&elements[1], "value_color"), Some(Role::Highlight as i32));
        let (elements, _) = build(|ui| ui.add(ui.list(&ListState::new(), &["a", "b"], ListOptions::default())));
        assert_eq!((style_of(&elements[0], "dense"), style_of(&elements[0], "value_color")), (Some(0), None));
    }

    #[test]
    fn a_list_clamps_a_point_is_inside_and_the_ui_knows_its_frame() {
        let mut state = ListState { selected: 7, ..ListState::new() };
        state.clamp(3);
        assert_eq!(state.selected, 2);
        // A shorter list keeps as many rows in view as it can, also when it gets longer again.
        let mut state = ListState { selected: 14, top: 12, rows: 3, scroll: Scroll::AsNeeded, ..ListState::new() };
        state.clamp(5);
        state.clamp(18);
        assert_eq!((state.selected, state.top), (4, 2));
        state.selected = 4;
        assert_eq!(state.move_by(-1, 2), Some(ListEvent::Select(0)));
        for (wrap, moved, selected) in [(true, Some(TabsEvent::Select(0)), 0), (false, None, 1)] {
            let mut tabs = TabsState { selected: 4, wrap, ..TabsState::new() };
            assert_eq!((tabs.next(2), tabs.selected), (moved, selected));
        }
        let rect = Rect::new(10, 20, 30, 40);
        assert!(rect.contains(10, 20) && !rect.contains(40, 20) && !rect.contains(10, 60));
        let mut context = context(&THEME);
        context.scale = 2;
        context.frame_size = 4 * 320 * 170 * 2;
        let seen = Cell::new((0, 0));
        Ui::frame(&mut Canvas::new(std::ptr::null_mut()), &context, |ui| seen.set((ui.scale(), ui.frame_size())));
        assert_eq!(seen.get(), (2, 435200));
        assert_eq!((CONTENT.y, CONTENT.h, ROW_HEIGHT, DENSE_HEIGHT), (19, 134, 26, 16));
    }

    // The small screen of docs/2-making-apps/12-cpp-rust-and-ocaml.md, as it is written there, so that it keeps compiling.
    static ROWS: ListState = ListState::new();
    static NAMES: [&str; 3] = ["files", "gps", "ssh"];

    fn view(ui: &mut Ui) {
        // Rust: qubix::use_view(view);
        ui.title("Find");
        ui.hint("Ent", "Open");
        ui.add([
            ui.list(&ROWS, &NAMES, ListOptions { scroll_bar: true, ..ListOptions::default() }),
            ui.text("3 apps").color(Role::Highlight).padding_x(Space::Small),
        ]);
    }

    #[test]
    fn the_small_screen_of_the_documents_builds() {
        let (elements, calls) = build(view);
        assert_eq!((elements[0].kind, elements[0].text.as_str()), ("list", "files,gps,ssh"));
        assert_eq!(style_of(&elements[0], "scroll_bar"), Some(1));
        assert_eq!(style_of(&elements[1], "color"), Some(Role::Highlight as i32));
        assert_eq!(calls[..2], ["title Find", "hint Ent Open"]);
    }

    #[test]
    fn boxes_of_the_apps_own_take_the_selected_look() {
        let (elements, _) = build(|ui| {
            ui.add([ui.row().selectable(true), ui.column().selectable_tile(false)]);
            assert_eq!(ui.selected_role(true, Role::Icon), Role::TextOnMain);
            assert_eq!(ui.selected_role(false, Role::Icon), Role::Icon);
        });
        assert_eq!(style_of(&elements[0], "selectable"), Some(1));
        assert_eq!(style_of(&elements[1], "selectable_tile"), Some(0));
        assert_eq!(TITLE_ROOM, 22);
    }

    #[test]
    fn a_chart_with_a_threshold_and_a_gap_reaches_the_kit() {
        let (elements, _) = build(|ui| {
            let options = ChartOptions { low: -80, high: -40, threshold: Some(-60), ..ChartOptions::default() };
            ui.add([ui.chart(&[-50, MISSING_SAMPLE], options), ui.chart(&[-50], ChartOptions::default())]);
        });
        assert_eq!(elements[0].text, format!("-50,{}", i32::MIN));
        assert_eq!(style_of(&elements[0], "threshold"), Some(-60));
        assert_eq!(style_of(&elements[1], "threshold"), None);
    }

    #[test]
    fn a_charts_gap_colour_and_guide_lines_reach_the_kit() {
        let guides = [-40, -50, -60, -70, -80].map(|value| ChartGuide { value, label: "dBm" });
        let (elements, calls) = build(|ui| {
            let plain = ChartOptions { low: -80, high: -40, ..ChartOptions::default() };
            let options = ChartOptions { gap: Space::Tiny, unlit: Role::Icon, guides: &guides, ..plain };
            ui.add([ui.chart(&[-50], plain), ui.chart(&[-50], options)]);
        });
        assert_eq!(style_of(&elements[0], "gap"), Some(8));
        assert_eq!(style_of(&elements[0], "unlit"), Some(Role::Main as i32));
        assert_eq!(style_of(&elements[1], "gap"), Some(2));
        assert_eq!(style_of(&elements[1], "unlit"), Some(Role::Icon as i32));
        // A chart draws four lines.
        let lines: Vec<_> = calls.iter().filter(|call| call.starts_with("guide")).collect();
        assert_eq!(lines, ["guide -40 dBm", "guide -50 dBm", "guide -60 dBm", "guide -70 dBm"]);
    }

    #[test]
    fn a_field_types_space_and_keeps_to_its_limit() {
        let mut field = Field::new(3, false).expect("a field is free");
        assert_eq!(field.key(Key::typed('a')), FieldOutcome::Changed);
        assert_eq!(field.key(Key::named(key::SPACE)), FieldOutcome::Changed);
        assert_eq!(field.key(Key::typed('b')), FieldOutcome::Changed);
        assert_eq!(field.key(Key::typed('c')), FieldOutcome::Used);
        assert_eq!(field.text(), "a b");
        assert_eq!((field.label(), field.composing()), ("EN", false));
        field.leave();
        field.set_text("");
        assert_eq!(field.key(Key::named(key::BACKSPACE)), FieldOutcome::Used);
        assert_eq!(field.key(Key { ctrl: true, ..Key::typed('x') }), FieldOutcome::Ignored);
    }
}
