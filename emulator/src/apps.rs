//! The apps that the side panel offers: Qubix OS, and every app in apps/ that has been built.
//!
//! An app is a folder with an app.conf. `./qubix run` and `zig build` put its program in
//! zig-out/bin, named after the app with hyphens as underscores.

use std::fs;
use std::path::{Path, PathBuf};

#[derive(Clone, PartialEq, Eq, Debug)]
pub struct Choice {
    pub name: String,
    pub path: PathBuf,
}

/// The value of `name = ...` in an app.conf.
pub fn name_in(conf: &str) -> Option<String> {
    conf.lines().map(str::trim).filter(|line| !line.starts_with('#')).find_map(|line| {
        let (key, value) = line.split_once('=')?;
        (key.trim() == "name").then(|| value.trim().to_string()).filter(|name| !name.is_empty())
    })
}

/// The built programs of the apps in a folder, by name.
pub fn built_in(apps: &Path) -> Vec<Choice> {
    let Ok(entries) = fs::read_dir(apps) else { return Vec::new() };
    let mut choices: Vec<Choice> = entries
        .filter_map(Result::ok)
        .filter_map(|entry| {
            let name = name_in(&fs::read_to_string(entry.path().join("app.conf")).ok()?)?;
            let program = format!("{}{}", name.replace('-', "_"), std::env::consts::EXE_SUFFIX);
            let path = entry.path().join("zig-out/bin").join(program);
            path.is_file().then_some(Choice { name, path })
        })
        .collect();
    choices.sort_by(|a, b| a.name.cmp(&b.name));
    choices
}

/// The apps/ folder of the repository: beside the emulator or one of the folders above.
fn apps_folder() -> Option<PathBuf> {
    let current = std::env::current_dir().ok()?;
    current.ancestors().map(|directory| directory.join("apps")).find(|apps| apps.is_dir())
}

/// Qubix OS first, then the built apps.
pub fn find(system: Option<PathBuf>) -> Vec<Choice> {
    let system = system.map(|path| Choice { name: "qubix os".into(), path });
    system.into_iter().chain(apps_folder().map(|apps| built_in(&apps)).unwrap_or_default()).collect()
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn the_name_comes_from_app_conf() {
        assert_eq!(name_in("# an app\nname = christmas-tree\nlanguage = rust\n").as_deref(), Some("christmas-tree"));
        assert_eq!(name_in("language = zig\n"), None);
        assert_eq!(name_in("name =\n"), None);
        // Other lines and comments change nothing, whatever is in them.
        let conf = "# name = other\nsummary = name = nice\nauthor = Ada\nlicence = Apache-2.0\nname = tree\n";
        assert_eq!(name_in(conf).as_deref(), Some("tree"));
    }

    #[test]
    fn only_built_apps_are_offered() {
        let apps = std::env::temp_dir().join(format!("qubix-apps-{}", std::process::id()));
        for (folder, built) in [("tree", true), ("pet", false)] {
            let bin = apps.join(folder).join("zig-out/bin");
            fs::create_dir_all(&bin).unwrap();
            fs::write(apps.join(folder).join("app.conf"), format!("name = my-{folder}\n")).unwrap();
            if built {
                fs::write(bin.join(format!("my_{folder}{}", std::env::consts::EXE_SUFFIX)), "").unwrap();
            }
        }
        let choices = built_in(&apps);
        fs::remove_dir_all(&apps).unwrap();
        assert_eq!(choices.len(), 1);
        assert_eq!(choices[0].name, "my-tree");
    }
}
