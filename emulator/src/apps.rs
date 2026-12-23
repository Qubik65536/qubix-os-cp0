//! The apps that the side panel offers: Qubix OS, and the apps that Home shows. Those are the ones
//! built with Qubix OS, which lie beside it, and the installed ones. After them come the apps in
//! apps/ that were built alone and aren't among these.
//!
//! An app is a folder with an app.conf. An installed one has its program in app, and `./qubix run`
//! and `zig build` put it in zig-out/bin, named after the app with hyphens as underscores.

use std::ffi::OsString;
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

/// The apps with a program among the folders of a folder, by name. `program` gives the place of the
/// program in the folder of an app, from its name.
fn in_folders(folder: &Path, program: impl Fn(&str) -> PathBuf) -> Vec<Choice> {
    let Ok(entries) = fs::read_dir(folder) else { return Vec::new() };
    let mut choices: Vec<Choice> = entries
        .filter_map(Result::ok)
        .filter_map(|entry| {
            let name = name_in(&fs::read_to_string(entry.path().join("app.conf")).ok()?)?;
            let path = entry.path().join(program(&name));
            path.is_file().then_some(Choice { name, path })
        })
        .collect();
    choices.sort_by(|a, b| a.name.cmp(&b.name));
    choices
}

/// The apps in a folder that were built alone.
fn built_alone(apps: &Path) -> Vec<Choice> {
    in_folders(apps, |name| {
        Path::new("zig-out/bin").join(format!("{}{}", name.replace('-', "_"), std::env::consts::EXE_SUFFIX))
    })
}

/// The apps in the folder where `./qubix install` puts them.
fn installed(apps: &Path) -> Vec<Choice> {
    in_folders(apps, |_| format!("app{}", std::env::consts::EXE_SUFFIX).into())
}

/// The programs beside the system that aren't apps: the system, what looks up Chinese words, and in a
/// download the emulator.
const NO_APPS: [&str; 3] = ["system", "pinyin", "emulator"];

/// The apps beside the system, by name. Their programs are qubix-<name>.
fn beside(system: &Path) -> Vec<Choice> {
    let Some(Ok(entries)) = system.parent().map(fs::read_dir) else { return Vec::new() };
    let mut choices: Vec<Choice> = entries
        .filter_map(Result::ok)
        .filter_map(|entry| {
            let file = entry.file_name().into_string().ok()?;
            let name = file.strip_prefix("qubix-")?.strip_suffix(std::env::consts::EXE_SUFFIX)?;
            // Such as the debug information that Windows keeps in files of their own.
            let is_app = !NO_APPS.contains(&name) && !name.contains('.') && entry.path().is_file();
            is_app.then(|| Choice { name: name.to_string(), path: entry.path() })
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

/// The folder of the installed apps, as system/installed.zig finds it: the one that QUBIX_APPS names, unless it is empty.
fn installed_folder(named: Option<OsString>) -> Option<PathBuf> {
    let own = named.filter(|folder| !folder.is_empty()).map(PathBuf::from);
    own.or_else(|| Some(std::env::home_dir()?.join(".local/share/qubix/apps")))
}

/// Puts lists behind each other. The first app of a name counts, as on Home, where one that comes
/// with Qubix OS goes before an installed one.
fn joined(lists: impl IntoIterator<Item = Vec<Choice>>) -> Vec<Choice> {
    let mut choices: Vec<Choice> = Vec::new();
    for choice in lists.into_iter().flatten() {
        if choices.iter().all(|other| other.name != choice.name) {
            choices.push(choice);
        }
    }
    choices
}

/// Qubix OS first, then the apps.
pub fn find(system: Option<PathBuf>) -> Vec<Choice> {
    let with_system = system.as_deref().map(beside).unwrap_or_default();
    joined([
        system.map(|path| Choice { name: "Qubix OS".into(), path }).into_iter().collect(),
        with_system,
        installed_folder(std::env::var_os("QUBIX_APPS")).map(|apps| installed(&apps)).unwrap_or_default(),
        apps_folder().map(|apps| built_alone(&apps)).unwrap_or_default(),
    ])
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
    fn an_empty_apps_folder_is_the_usual_one() {
        let usual = installed_folder(None);
        assert!(usual.as_ref().is_some_and(|folder| folder.ends_with(".local/share/qubix/apps")));
        assert_eq!(installed_folder(Some("".into())), usual);
        assert_eq!(installed_folder(Some("/try/apps".into())), Some("/try/apps".into()));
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
        let choices = built_alone(&apps);
        fs::remove_dir_all(&apps).unwrap();
        assert_eq!(choices.len(), 1);
        assert_eq!(choices[0].name, "my-tree");
    }

    #[test]
    fn an_app_is_offered_once_and_the_one_beside_the_system_first() {
        let folder = std::env::temp_dir().join(format!("qubix-choices-{}", std::process::id()));
        let exe = std::env::consts::EXE_SUFFIX;
        let names = ["system", "pinyin", "emulator", "bank-shot", "files"].map(|name| format!("bin/qubix-{name}{exe}"));
        let own = ["installed/pet/app", "installed/files/app"].map(|path| format!("{path}{exe}"));
        for file in names.iter().chain(&own).chain([&"bin/qubix-files.pdb".to_string(), &"bin/headless".into()]) {
            fs::create_dir_all(folder.join(file).parent().unwrap()).unwrap();
            fs::write(folder.join(file), "").unwrap();
        }
        for name in ["pet", "files"] {
            fs::write(folder.join(format!("installed/{name}/app.conf")), format!("name = {name}\n")).unwrap();
        }
        let choices =
            joined([beside(&folder.join(format!("bin/qubix-system{exe}"))), installed(&folder.join("installed"))]);
        fs::remove_dir_all(&folder).unwrap();
        let names: Vec<&str> = choices.iter().map(|choice| choice.name.as_str()).collect();
        assert_eq!(names, ["bank-shot", "files", "pet"]);
        assert!(choices[1].path.ends_with(format!("bin/qubix-files{exe}")));
    }
}
