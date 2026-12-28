//! The apps that the side panel offers: Qubix OS, and the apps that Home shows. Those are the ones
//! built with Qubix OS, which lie beside it, and the installed ones. After them come the apps in
//! apps/ that were built alone and aren't among these.
//!
//! An app is a folder with an app.conf. An installed one has its program in app, and counts only when it
//! is complete, as system/installed.zig says. `zig build` puts the program of an app that was built alone
//! in zig-out/bin, mostly under the name in build.zig.zon.

use std::ffi::OsString;
use std::fs::{self, Metadata};
use std::io::Read;
use std::path::{Path, PathBuf};

#[derive(Clone, PartialEq, Eq, Debug)]
pub struct Choice {
    pub name: String,
    pub path: PathBuf,
}

/// The most that an app.conf may have, as in system/installed.zig.
const MAX_CONF: u64 = 2048;
/// The most of a build.zig.zon that is read. One of an app has less than 1 KiB.
const MAX_MANIFEST: u64 = 64 * 1024;

/// The value of `name = ...` in an app.conf.
fn name_in(conf: &str) -> Option<String> {
    let name = conf.lines().map(str::trim).filter(|line| !line.starts_with('#')).find_map(|line| {
        let (key, value) = line.split_once('=')?;
        (key.trim() == "name").then(|| value.trim().to_string())
    });
    name.filter(|name| !name.is_empty())
}

/// The name of the package in a build.zig.zon, such as `.name = .pixel_pet,`.
fn package_in(manifest: &str) -> Option<&str> {
    let line = manifest.lines().find_map(|line| line.trim().strip_prefix(".name = ."))?;
    line.split(',').next().filter(|name| !name.is_empty())
}

/// A text file, if it is a regular one with up to `most` bytes. Opening a pipe would wait for whoever
/// writes into it.
fn read_small(path: &Path, most: u64) -> Option<String> {
    if !fs::metadata(path).ok()?.is_file() {
        return None;
    }
    let mut bytes = Vec::new();
    fs::File::open(path).ok()?.take(most + 1).read_to_end(&mut bytes).ok()?;
    (bytes.len() as u64 <= most).then(|| String::from_utf8_lossy(&bytes).into_owned())
}

/// Whether a file is a program that can start. Windows has no permission to run a file.
fn can_start(file: &Metadata) -> bool {
    #[cfg(unix)]
    let may_run = std::os::unix::fs::PermissionsExt::mode(&file.permissions()) & 0o100 != 0;
    #[cfg(not(unix))]
    let may_run = true;
    file.is_file() && file.len() > 0 && may_run
}

/// The apps among the folders of a folder, by name.
fn in_folders(folder: &Path, app: impl Fn(&Path) -> Option<Choice>) -> Vec<Choice> {
    let Ok(entries) = fs::read_dir(folder) else { return Vec::new() };
    let mut choices: Vec<Choice> = entries.filter_map(Result::ok).filter_map(|entry| app(&entry.path())).collect();
    choices.sort_by(|a, b| a.name.cmp(&b.name));
    choices
}

/// The app in a folder of apps/, if it was built alone. The folder is the developer's own, so it may be a link.
fn standalone(folder: &Path) -> Option<Choice> {
    let name = name_in(&read_small(&folder.join("app.conf"), MAX_CONF)?)?;
    let manifest = read_small(&folder.join("build.zig.zon"), MAX_MANIFEST).unwrap_or_default();
    // A package can't have the name test, for one, so the program of that app is test_app. Some programs
    // have the name of their app instead, with its hyphens.
    let programs = [package_in(&manifest).unwrap_or_default(), &name.replace('-', "_"), &name]
        .map(|program| folder.join("zig-out/bin").join(format!("{program}{}", std::env::consts::EXE_SUFFIX)));
    let path = programs.into_iter().find(|path| fs::metadata(path).is_ok_and(|file| can_start(&file)))?;
    Some(Choice { name, path })
}

/// Whether Qubix OS uses a name itself, also when its program is missing. Home shows no installed app with one.
fn is_taken(name: &str) -> bool {
    let field = format!(".name = \"{name}\"");
    let mut lines = include_str!("../../system/apps.zig").lines().map(str::trim_start);
    matches!(name, "system" | "pinyin") || lines.any(|line| line.starts_with(".{ .kind = .") && line.contains(&field))
}

/// The installed app in a folder, if Home shows it: the folder has its name, which Qubix OS doesn't use itself, the program
/// can start, and no link is in the place of any of them.
fn complete(folder: &Path) -> Option<Choice> {
    let conf = folder.join("app.conf");
    let path = folder.join(format!("app{}", std::env::consts::EXE_SUFFIX));
    let is_own = fs::symlink_metadata(folder).ok()?.is_dir() && fs::symlink_metadata(&conf).ok()?.is_file();
    let name = is_own.then(|| read_small(&conf, MAX_CONF)).flatten().and_then(|conf| name_in(&conf))?;
    let has_program = can_start(&fs::symlink_metadata(&path).ok()?);
    (has_program && folder.file_name()? == name.as_str() && !is_taken(&name)).then_some(Choice { name, path })
}

/// The apps in a folder that were built alone.
fn built_alone(apps: &Path) -> Vec<Choice> {
    in_folders(apps, standalone)
}

/// The apps in the folder where `./qubix install` puts them.
fn installed(apps: &Path) -> Vec<Choice> {
    in_folders(apps, complete)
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

/// The folder of the installed apps, as kit/paths.zig finds it for Home: the one that QUBIX_APPS names, unless
/// it is empty, or else the usual one in the home folder. A home folder without its whole path counts as none.
fn installed_folder(variable: impl Fn(&str) -> Option<OsString>) -> Option<PathBuf> {
    if let Some(own) = variable("QUBIX_APPS").filter(|folder| !folder.is_empty()) {
        return Some(own.into());
    }
    let homes: &[&str] = if cfg!(windows) { &["HOME", "USERPROFILE"] } else { &["HOME"] };
    let home = homes.iter().filter_map(|name| variable(name)).map(PathBuf::from).find(|home| home.has_root())?;
    Some(home.join(".local/share/qubix/apps"))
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
        installed_folder(|name| std::env::var_os(name)).map(|apps| installed(&apps)).unwrap_or_default(),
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

    /// Writes a file, and the folders above it.
    fn put(path: &Path, text: &str) {
        fs::create_dir_all(path.parent().unwrap()).unwrap();
        fs::write(path, text).unwrap();
    }

    /// Writes a file that may be run, with the ending of a program.
    fn put_program(path: &Path) -> PathBuf {
        let path =
            path.with_file_name(format!("{}{}", path.file_name().unwrap().display(), std::env::consts::EXE_SUFFIX));
        put(&path, "program");
        #[cfg(unix)]
        fs::set_permissions(&path, std::os::unix::fs::PermissionsExt::from_mode(0o755)).unwrap();
        path
    }

    fn install(apps: &Path, name: &str) -> PathBuf {
        put(&apps.join(name).join("app.conf"), &format!("name = {name}\n"));
        put_program(&apps.join(name).join("app"))
    }

    fn names(choices: &[Choice]) -> Vec<&str> {
        choices.iter().map(|choice| choice.name.as_str()).collect()
    }

    #[test]
    fn installed_apps_are_in_their_folder_or_in_a_whole_home_folder() {
        let find = |variables: &[(&str, &str)]| {
            installed_folder(|name| variables.iter().find(|(key, _)| *key == name).map(|(_, value)| value.into()))
        };
        let usual = Some(PathBuf::from("/home/ada/.local/share/qubix/apps"));
        assert_eq!(find(&[("HOME", "/home/ada")]), usual);
        assert_eq!(find(&[("QUBIX_APPS", ""), ("HOME", "/home/ada")]), usual);
        assert_eq!(find(&[("QUBIX_APPS", "try/apps"), ("HOME", "/home/ada")]), Some("try/apps".into()));
        assert_eq!(find(&[]), None);
        // Only Windows names the home folder like this.
        let profile = if cfg!(windows) { usual } else { None };
        for home in ["", "ada"] {
            assert_eq!(find(&[("HOME", home)]), None);
            assert_eq!(find(&[("HOME", home), ("USERPROFILE", "/home/ada")]), profile);
        }
    }

    #[test]
    fn only_built_apps_are_offered() {
        let apps = crate::test_files::folder("apps");
        for name in ["my-tree", "my-pet", "my-rock", "test", "key-lab"] {
            put(&apps.join(name).join("app.conf"), &format!("name = {name}\n"));
        }
        put_program(&apps.join("my-tree/zig-out/bin/my_tree"));
        put(&apps.join(format!("my-rock/zig-out/bin/my_rock{}", std::env::consts::EXE_SUFFIX)), "");
        // The name of the package counts, and a program may have the name of the app itself.
        put(&apps.join("test/build.zig.zon"), ".{\n    .name = .test_app,\n    .version = \"0.1.0\",\n}\n");
        put(&apps.join("key-lab/build.zig.zon"), ".{\n    .name = .key_lab,\n}\n");
        let test = put_program(&apps.join("test/zig-out/bin/test_app"));
        put_program(&apps.join("key-lab/zig-out/bin/key-lab"));
        let choices = built_alone(&apps);
        assert_eq!(names(&choices), ["key-lab", "my-tree", "test"]);
        assert_eq!(choices[2].path, test);
    }

    #[test]
    fn a_damaged_install_never_hides_a_build_that_works() {
        let folder = crate::test_files::folder("damaged");
        let (own, apps) = (folder.join("installed"), folder.join("apps"));
        let damaged = ["missing", "folder", "empty", "long", "other"];
        for name in damaged {
            fs::remove_file(install(&own, name)).unwrap();
        }
        let program = |name: &str| own.join(name).join(format!("app{}", std::env::consts::EXE_SUFFIX));
        fs::create_dir(program("folder")).unwrap();
        fs::write(program("empty"), "").unwrap();
        for (name, conf) in [("long", format!("name = long\n#{}", "x".repeat(2048))), ("other", "name = pet\n".into())]
        {
            put_program(&own.join(name).join("app"));
            fs::write(own.join(name).join("app.conf"), conf).unwrap();
        }
        install(&own, "whole");
        for name in damaged.iter().chain(&["whole"]) {
            put(&apps.join(name).join("app.conf"), &format!("name = {name}\n"));
            put_program(&apps.join(name).join("zig-out/bin").join(name));
        }
        assert_eq!(names(&installed(&own)), ["whole"]);
        let choices = joined([installed(&own), built_alone(&apps)]);
        assert_eq!(choices.len(), damaged.len() + 1);
        for choice in choices {
            assert_eq!(choice.path.starts_with(&own), choice.name == "whole", "{}", choice.name);
        }
    }

    #[cfg(unix)]
    #[test]
    fn links_shut_programs_and_pipes_are_left_out() {
        use std::os::unix::fs::{PermissionsExt, symlink};
        let apps = crate::test_files::folder("unusual");
        let elsewhere = crate::test_files::folder("elsewhere");
        install(&apps, "whole");
        install(&elsewhere, "linked");
        symlink(elsewhere.join("linked"), apps.join("linked")).unwrap();
        fs::set_permissions(install(&apps, "shut"), PermissionsExt::from_mode(0o644)).unwrap();
        for (name, file) in [("linked-program", "app"), ("linked-conf", "app.conf")] {
            install(&apps, name);
            install(&elsewhere, name);
            fs::remove_file(apps.join(name).join(file)).unwrap();
            symlink(elsewhere.join(name).join(file), apps.join(name).join(file)).unwrap();
        }
        // Nobody writes into these, so opening one to read would wait for ever.
        for (name, file) in [("pipe-conf", "app.conf"), ("pipe-program", "app"), ("pipe-manifest", "build.zig.zon")] {
            install(&apps, name);
            let path = apps.join(name).join(file);
            let _ = fs::remove_file(&path);
            assert!(std::process::Command::new("mkfifo").arg(&path).status().unwrap().success());
        }
        assert_eq!(names(&installed(&apps)), ["pipe-manifest", "whole"]);
        put_program(&apps.join("pipe-manifest/zig-out/bin/pipe_manifest"));
        assert_eq!(names(&built_alone(&apps)), ["pipe-manifest"]);
    }

    #[test]
    fn an_installed_app_with_a_name_of_qubix_os_is_left_out() {
        let folder = crate::test_files::folder("taken-names");
        for name in ["snake", "calculator", "system", "pinyin", "snake-2", "sky-notes"] {
            install(&folder, name);
        }
        assert_eq!(names(&installed(&folder)), ["sky-notes", "snake-2"]);
    }

    #[test]
    fn an_app_is_offered_once_and_the_one_beside_the_system_first() {
        let folder = crate::test_files::folder("choices");
        let exe = std::env::consts::EXE_SUFFIX;
        let programs =
            ["system", "pinyin", "emulator", "bank-shot", "files"].map(|name| format!("bin/qubix-{name}{exe}"));
        for file in programs.iter().chain([&"bin/qubix-files.pdb".to_string(), &"bin/headless".into()]) {
            put(&folder.join(file), "");
        }
        for name in ["pet", "files"] {
            install(&folder.join("installed"), name);
        }
        let choices =
            joined([beside(&folder.join(format!("bin/qubix-system{exe}"))), installed(&folder.join("installed"))]);
        assert_eq!(names(&choices), ["bank-shot", "files", "pet"]);
        assert!(choices[1].path.ends_with(format!("bin/qubix-files{exe}")));
    }
}
