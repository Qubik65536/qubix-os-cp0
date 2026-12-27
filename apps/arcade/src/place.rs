//! What the environment says: where files go, and whether the game may use the hardware. It follows
//! kit/paths.zig and kit/hardware.zig.

use std::path::{Path, PathBuf};

/// The value of a variable. An empty one counts as missing.
fn filled(variable: &impl Fn(&str) -> Option<String>, name: &str) -> Option<String> {
    variable(name).filter(|value| !value.is_empty())
}

fn in_base(variable: &impl Fn(&str) -> Option<String>, base: &str, fallback: &str, name: &str) -> Option<PathBuf> {
    if let Some(home) = filled(variable, "QUBIX_HOME") {
        return Some(Path::new(&home).join(fallback).join("qubix").join(name));
    }
    if let Some(folder) = filled(variable, base) {
        return Some(Path::new(&folder).join("qubix").join(name));
    }
    Some(Path::new(&filled(variable, "HOME")?).join(fallback).join("qubix").join(name))
}

/// Where the settings and the best scores of a game are. None without a home folder.
pub fn config(variable: impl Fn(&str) -> Option<String>, name: &str) -> Option<PathBuf> {
    in_base(&variable, "XDG_CONFIG_HOME", ".config", name)
}

/// Whether the game may use radios and other devices: yes on the device, and in an emulator only with
/// QUBIX_HARDWARE=real. A value that isn't known counts as none.
pub fn may_use_hardware(variable: impl Fn(&str) -> Option<String>) -> bool {
    match filled(&variable, "QUBIX_HARDWARE").as_deref() {
        None => ["QUBIX_FRAMEBUFFER", "CARDPUTER_FB", "CARDPUTER_INPUT"].iter().all(|name| variable(name).is_none()),
        Some(wanted) => wanted == "real",
    }
}

/// A variable of this program.
pub fn environment(name: &str) -> Option<String> {
    std::env::var(name).ok()
}

#[cfg(test)]
mod tests {
    use super::{config, may_use_hardware};
    use std::path::PathBuf;

    fn among<'a>(values: &'a [(&'a str, &'a str)]) -> impl Fn(&str) -> Option<String> + 'a {
        |name| values.iter().find(|(key, _)| *key == name).map(|(_, value)| value.to_string())
    }

    #[test]
    fn files_go_where_the_kit_puts_them() {
        let path = |values: &[(&str, &str)]| config(among(values), "snake.conf");
        assert_eq!(path(&[("HOME", "/home/ada")]), Some(PathBuf::from("/home/ada/.config/qubix/snake.conf")));
        assert_eq!(
            path(&[("HOME", "/home/ada"), ("XDG_CONFIG_HOME", "/c")]),
            Some(PathBuf::from("/c/qubix/snake.conf"))
        );
        let moved = [("QUBIX_HOME", "try"), ("XDG_CONFIG_HOME", "/c"), ("HOME", "/home/ada")];
        assert_eq!(path(&moved), Some(PathBuf::from("try/.config/qubix/snake.conf")));
        assert_eq!(path(&[("HOME", "")]), None);
    }

    #[test]
    fn only_the_device_uses_its_hardware_by_itself() {
        assert!(may_use_hardware(among(&[])));
        assert!(!may_use_hardware(among(&[("QUBIX_FRAMEBUFFER", "frame")])));
        assert!(may_use_hardware(among(&[("QUBIX_FRAMEBUFFER", "frame"), ("QUBIX_HARDWARE", "real")])));
        assert!(!may_use_hardware(among(&[("QUBIX_HARDWARE", "none")])));
        assert!(!may_use_hardware(among(&[("QUBIX_HARDWARE", "Real")])));
    }
}
