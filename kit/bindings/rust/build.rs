//! Reads the numbers of the kit's C header, ../../include/qubix.h, so that the binding takes them
//! from there instead of copying them. It stops the build, before anything links, when the header
//! is another revision than this binding, or when the app's build.zig.zon names another kit than
//! the one this crate belongs to: zig build says which in QUBIX_KIT.

use std::env;
use std::fs;
use std::path::{Path, PathBuf};

/// The revision of the C interface that this binding is written for.
const INTERFACE: u32 = 3;

/// Each QUBIX_NAME = number of the header, as a constant NAME.
fn constants(header: &str) -> String {
    let mut found = String::new();
    for (at, _) in header.match_indices("QUBIX_") {
        let rest = &header[at + "QUBIX_".len()..];
        let name_end =
            rest.find(|c: char| !(c.is_ascii_uppercase() || c.is_ascii_digit() || c == '_')).unwrap_or(rest.len());
        let Some(value) = rest[name_end..].strip_prefix(" = ") else {
            continue;
        };
        let value_end = value.find(|c: char| !(c.is_ascii_digit() || c == '-')).unwrap_or(value.len());
        if let Ok(number) = value[..value_end].parse::<i32>() {
            found += &format!("pub const {}: i32 = {number};\n", &rest[..name_end]);
        }
    }
    found
}

/// The number that #define QUBIX_INTERFACE gives.
fn revision(header: &str) -> Option<u32> {
    let define = "#define QUBIX_INTERFACE ";
    let rest = &header[header.find(define)? + define.len()..];
    rest.split_whitespace().next()?.parse().ok()
}

/// A folder as the file system names it, so that two paths to it compare equal.
fn canonical(path: &Path) -> PathBuf {
    fs::canonicalize(path).unwrap_or_else(|error| panic!("{}: {error}", path.display()))
}

fn main() {
    let binding = PathBuf::from(env::var("CARGO_MANIFEST_DIR").expect("cargo names the package's folder"));
    let kit = canonical(&binding.join("../.."));
    let header = kit.join("include/qubix.h");
    let text = fs::read_to_string(&header).unwrap_or_else(|error| panic!("{}: {error}", header.display()));
    let found = revision(&text);
    if found != Some(INTERFACE) {
        panic!(
            "The Rust binding in {} is written for revision {INTERFACE} of the kit's C interface, and {} has {}. \
             Take the binding and the header from one kit. No file was changed.",
            binding.display(),
            header.display(),
            found.map_or("none".to_string(), |number| format!("revision {number}")),
        );
    }
    if let Ok(selected) = env::var("QUBIX_KIT") {
        let selected = canonical(Path::new(&selected));
        if selected != kit {
            panic!(
                "build.zig.zon selects the kit in {}, and Cargo.toml takes the qubix crate from the kit in {}. \
                 Point the qubix dependency in Cargo.toml at {}, so that the app is built with one kit. \
                 No file was changed.",
                selected.display(),
                kit.display(),
                selected.join("bindings/rust").display(),
            );
        }
    }
    let out = PathBuf::from(env::var("OUT_DIR").expect("cargo gives a folder for output"));
    fs::write(out.join("header.rs"), constants(&text)).expect("the output folder is writable");
    println!("cargo:rerun-if-env-changed=QUBIX_KIT");
    println!("cargo:rerun-if-changed={}", header.display());
}
