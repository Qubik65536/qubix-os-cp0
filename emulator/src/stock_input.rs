//! The key events of Linux, in a named pipe, for apps that are made for the stock system.
//!
//! The stock system tells an app the path of the pipe in CARDPUTER_INPUT. The pipe carries the
//! records that a keyboard device of Linux produces, with the key codes of a US keyboard.

use std::collections::VecDeque;
use std::ffi::CString;
use std::fs::{self, File, OpenOptions};
use std::io::Write;
use std::os::unix::ffi::OsStrExt;
use std::os::unix::fs::OpenOptionsExt;
use std::path::{Path, PathBuf};

use anyhow::{Context as _, Result};

use crate::app_process::HeldKeys;
use crate::keyboard::KeyState;

const LEFT_CTRL: u16 = 29;
const LEFT_SHIFT: u16 = 42;
const LEFT_ALT: u16 = 56;

const KEY_EVENT: u16 = 1;
const END_OF_REPORT: u16 = 0;

/// The codes of the characters, without and with Shift. See input-event-codes.h of Linux.
const CHARACTERS: [(u16, &str, &str); 5] = [
    (2, "1234567890-=", "!@#$%^&*()_+"),
    (16, "qwertyuiop[]", "QWERTYUIOP{}"),
    (30, "asdfghjkl;'`", "ASDFGHJKL:\"~"),
    (43, "\\", "|"),
    (44, "zxcvbnm,./", "ZXCVBNM<>?"),
];

fn named_code(name: &str) -> Option<u16> {
    Some(match name {
        "esc" => 1,
        "backspace" => 14,
        "tab" => 15,
        "enter" => 28,
        "space" => 57,
        "f1" => 59,
        "f2" => 60,
        "f3" => 61,
        "f4" => 62,
        "f5" => 63,
        "f6" => 64,
        "f7" => 65,
        "f8" => 66,
        "f9" => 67,
        "f10" => 68,
        "f11" => 87,
        "f12" => 88,
        "screenshot" => 99,
        "home" => 102,
        "up" => 103,
        "pgup" => 104,
        "left" => 105,
        "right" => 106,
        "end" => 107,
        "down" => 108,
        "pgdn" => 109,
        "insert" => 110,
        "delete" => 111,
        "mute" => 113,
        "quieter" => 114,
        "louder" => 115,
        "help" => 138,
        "next" => 163,
        "play" => 164,
        "previous" => 165,
        "darker" => 224,
        "brighter" => 225,
        _ => return None,
    })
}

/// The codes that produce a key of the event protocol: modifiers first, the key last.
fn codes(name: &str) -> Option<Vec<u16>> {
    let mut codes = Vec::new();
    let mut name = name;
    for (prefix, code) in [("ctrl+", LEFT_CTRL), ("alt+", LEFT_ALT), ("shift+", LEFT_SHIFT)] {
        if name.len() > prefix.len()
            && let Some(rest) = name.strip_prefix(prefix)
        {
            codes.push(code);
            name = rest;
        }
    }
    let has_shift = codes.contains(&LEFT_SHIFT);
    // The device's driver applies Fn and Sym itself: Fn+Tab reaches an app as Tab, and Sym with
    // 1 as !, which a PC keyboard types with Shift.
    for prefix in ["sym+", "fn+"] {
        if name.len() > prefix.len() {
            name = name.strip_prefix(prefix).unwrap_or(name);
        }
    }
    if let Some(code) = named_code(name) {
        codes.push(code);
        return Some(codes);
    }
    for (first, plain, shifted) in CHARACTERS {
        if let Some(index) = plain.find(name) {
            codes.push(first + index as u16);
            return Some(codes);
        }
        if let Some(index) = shifted.find(name) {
            if !has_shift {
                codes.push(LEFT_SHIFT);
            }
            codes.push(first + index as u16);
            return Some(codes);
        }
    }
    None
}

/// One `struct input_event` of 64-bit Linux. The time stays 0, because apps don't use it.
fn record(kind: u16, code: u16, value: i32) -> [u8; 24] {
    let mut record = [0; 24];
    record[16..18].copy_from_slice(&kind.to_le_bytes());
    record[18..20].copy_from_slice(&code.to_le_bytes());
    record[20..24].copy_from_slice(&value.to_le_bytes());
    record
}

pub struct StockInput {
    path: PathBuf,
    pipe: File,
    held: HeldKeys,
    /// Releases that found the pipe full. There is at most one for each key that is down.
    owed: VecDeque<Vec<u8>>,
}

impl StockInput {
    pub fn create(path: PathBuf) -> Result<Self> {
        let name = CString::new(path.as_os_str().as_bytes())?;
        // SAFETY: `name` is a valid C string that outlives the call.
        if unsafe { libc::mkfifo(name.as_ptr(), 0o600) } != 0 {
            return Err(std::io::Error::last_os_error()).context("can't create the pipe for key events");
        }
        // Open for both, so that it needs no reader. Never wait: an app that uses our own
        // protocol doesn't read the pipe, and it would fill up.
        let pipe = OpenOptions::new()
            .read(true)
            .write(true)
            .custom_flags(libc::O_NONBLOCK)
            .open(&path)
            .context("can't open the pipe for key events")?;
        Ok(Self { path, pipe, held: HeldKeys::default(), owed: VecDeque::new() })
    }

    pub fn path(&self) -> &Path {
        &self.path
    }

    /// Whether the pipe took the records. It takes all of them or none, as they are few.
    fn write(&mut self, records: &[u8]) -> bool {
        self.pipe.write(records).is_ok()
    }

    /// Writes the releases that are owed, as far as there is room.
    pub fn flush(&mut self) {
        while let Some(records) = self.owed.pop_front() {
            if !self.write(&records) {
                self.owed.push_front(records);
                return;
            }
        }
    }

    /// Sends a key event. A full pipe drops a press, but never the release of a key that an app has
    /// heard of.
    pub fn send_key(&mut self, name: &str, state: KeyState) {
        let Some(mut codes) = codes(name) else { return };
        self.flush();
        // Nothing overtakes a release.
        if !self.held.takes(name, state, self.owed.is_empty()) {
            return;
        }
        // A keyboard sends a code once, also when two keys need it, such as Shift for A and B.
        let others: Vec<u16> =
            self.held.names().filter(|held| *held != name).filter_map(|held| self::codes(held)).flatten().collect();
        if state != KeyState::Repeat {
            codes.retain(|code| !others.contains(code));
        }
        match state {
            KeyState::Down => {}
            // Linux repeats the key alone, while its modifiers stay down.
            KeyState::Repeat => codes = codes.split_off(codes.len() - 1),
            KeyState::Up => codes.reverse(),
        }
        let mut records = Vec::new();
        for code in codes {
            records.extend(record(KEY_EVENT, code, state.value()));
            records.extend(record(END_OF_REPORT, 0, 0));
        }
        let is_written = self.owed.is_empty() && self.write(&records);
        match state {
            KeyState::Up if !is_written => self.owed.push_back(records),
            // The app hears nothing of this key, so nothing of its release either.
            KeyState::Down if !is_written => _ = self.held.takes(name, KeyState::Up, true),
            _ => {}
        }
    }
}

impl Drop for StockInput {
    fn drop(&mut self) {
        let _ = fs::remove_file(&self.path);
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn keys_have_the_codes_of_linux() {
        assert_eq!(codes("a"), Some(vec![30]));
        assert_eq!(codes("A"), Some(vec![LEFT_SHIFT, 30]));
        assert_eq!(codes("?"), Some(vec![LEFT_SHIFT, 53]));
        assert_eq!(codes("`"), Some(vec![41]));
        assert_eq!(codes("ctrl+c"), Some(vec![LEFT_CTRL, 46]));
        assert_eq!(codes("shift+a"), Some(vec![LEFT_SHIFT, 30]));
        assert_eq!(codes("shift+!"), Some(vec![LEFT_SHIFT, 2]));
        assert_eq!(codes("ctrl+shift+tab"), Some(vec![LEFT_CTRL, LEFT_SHIFT, 15]));
        assert_eq!(codes("shift++"), Some(vec![LEFT_SHIFT, 13]));
        assert_eq!(codes("up"), Some(vec![103]));
        assert_eq!(codes("fn+tab"), Some(vec![15]));
        assert_eq!(codes("fn+r"), Some(vec![19]));
        assert_eq!(codes("sym+!"), Some(vec![LEFT_SHIFT, 2]));
        assert_eq!(codes("sym+f"), Some(vec![33]));
        assert_eq!(codes("warp"), None);
    }

    #[test]
    fn every_key_of_the_device_has_a_code() {
        for key in crate::keyboard::keys() {
            let crate::keyboard::KeyAction::Input(base, function, symbol) = key.action else { continue };
            for name in [base, function, symbol].into_iter().filter(|name| !name.is_empty()) {
                assert!(codes(name).is_some(), "no code for {name}");
            }
        }
    }

    #[test]
    fn a_code_that_two_keys_need_goes_down_once_and_up_with_the_last() {
        use std::io::Read;
        let path = crate::test_files::root().join("shared.input");
        let mut input = StockInput::create(path).expect("a pipe");
        for name in ["shift+a", "shift+b", "1"] {
            input.send_key(name, KeyState::Down);
        }
        // This one needs nothing that isn't down.
        input.send_key("shift+!", KeyState::Down);
        for name in ["shift+a", "1", "shift+!", "shift+b"] {
            input.send_key(name, KeyState::Up);
        }
        let mut buffer = [0; 24 * 64];
        let count = input.pipe.read(&mut buffer).expect("the events");
        let events: Vec<(u8, u8)> =
            buffer[..count].chunks(24).filter(|event| event[16] == 1).map(|event| (event[18], event[20])).collect();
        assert_eq!(events, [(42, 1), (30, 1), (48, 1), (2, 1), (30, 0), (2, 0), (48, 0), (42, 0)]);
    }

    #[test]
    fn a_full_pipe_drops_presses_and_keeps_releases() {
        use std::io::Read;
        let path = crate::test_files::root().join("owed.input");
        let mut input = StockInput::create(path).expect("a pipe");
        input.send_key("a", KeyState::Down);
        for _ in 0..5000 {
            input.send_key("a", KeyState::Repeat);
        }
        input.send_key("b", KeyState::Down);
        input.send_key("a", KeyState::Up);
        input.send_key("b", KeyState::Up);
        let mut heard = Vec::new();
        let mut buffer = [0; 24 * 128];
        while !input.owed.is_empty() || heard.is_empty() {
            let count = input.pipe.read(&mut buffer).expect("the pipe is full");
            heard.extend_from_slice(&buffer[..count]);
            input.flush();
        }
        while let Ok(count) = input.pipe.read(&mut buffer) {
            heard.extend_from_slice(&buffer[..count]);
        }
        let (press, release) = (record(KEY_EVENT, 30, 1), record(KEY_EVENT, 30, 0));
        assert_eq!(heard[..24], press);
        assert_eq!(heard[heard.len() - 48..heard.len() - 24], release);
        assert!(!heard.chunks(24).any(|event| event[18] == 48), "b was heard");
    }

    #[test]
    fn a_pipe_that_nobody_reads_never_blocks() {
        let path = crate::test_files::root().join("unread.input");
        let mut input = StockInput::create(path.clone()).expect("a pipe");
        for _ in 0..5000 {
            input.send_key("A", KeyState::Down);
        }
        drop(input);
        assert!(!path.exists());
    }
}
