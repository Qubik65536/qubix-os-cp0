//! Reads the numbers of the kit's C header, kit/include/qubix.h, so that src/qubix.rs takes
//! them from there instead of copying them. The kit is where build.zig.zon says, as for Zig.

use std::env;
use std::fs;
use std::path::PathBuf;

/// The path that build.zig.zon gives the kit, such as "../../kit".
fn kit_path(manifest: &str) -> Option<&str> {
    let kit = &manifest[manifest.find(".kit")?..];
    let path = &kit[kit.find(".path")?..];
    let start = path.find('"')? + 1;
    let end = start + path[start..].find('"')?;
    Some(&path[start..end])
}

/// Each QUBIX_NAME = number of the header, as a constant NAME.
fn constants(header: &str) -> String {
    let mut found = String::new();
    for (at, _) in header.match_indices("QUBIX_") {
        let rest = &header[at + "QUBIX_".len()..];
        let name_end =
            rest.find(|c: char| !(c.is_ascii_uppercase() || c.is_ascii_digit() || c == '_')).unwrap_or(rest.len());
        let Some(value) = rest[name_end..].strip_prefix(" = ") else { continue };
        let value_end = value.find(|c: char| !(c.is_ascii_digit() || c == '-')).unwrap_or(value.len());
        if let Ok(number) = value[..value_end].parse::<i32>() {
            found += &format!("pub const {}: i32 = {number};\n", &rest[..name_end]);
        }
    }
    found
}

fn main() {
    let folder = PathBuf::from(env::var("CARGO_MANIFEST_DIR").expect("cargo names the package's folder"));
    let manifest = fs::read_to_string(folder.join("build.zig.zon")).expect("build.zig.zon is readable");
    let header = folder.join(kit_path(&manifest).expect("build.zig.zon gives the kit's path")).join("include/qubix.h");
    let text = fs::read_to_string(&header).unwrap_or_else(|error| panic!("{}: {error}", header.display()));
    let out = PathBuf::from(env::var("OUT_DIR").expect("cargo gives a folder for output"));
    fs::write(out.join("header.rs"), constants(&text)).expect("the output folder is writable");
    println!("cargo:rerun-if-changed=build.zig.zon");
    println!("cargo:rerun-if-changed={}", header.display());
}
