//! Reads and writes the small file of a game. It is written in one step, so that a crash or a full disk leaves the one from before.
//! Christmas Tree uses this file too.

use std::fs::{self, File, OpenOptions};
use std::io::{self, Write};
use std::path::{Path, PathBuf};

/// Reads an ordinary file. A named pipe in its place would hold the game up until another program writes to it.
pub fn read(path: &Path) -> io::Result<Vec<u8>> {
    if !fs::metadata(path)?.is_file() {
        return Err(io::Error::new(io::ErrorKind::InvalidInput, "this isn't an ordinary file"));
    }
    fs::read(path)
}

/// Lets a new file have at most the rights of the one that it takes the place of, from its first byte on. A file that can't
/// be examined may be private.
#[cfg(unix)]
fn limit_rights(options: &mut OpenOptions, path: &Path) {
    use std::os::unix::fs::{OpenOptionsExt, PermissionsExt};
    match fs::metadata(path) {
        Ok(old) => options.mode(old.permissions().mode() & 0o777),
        Err(error) if error.kind() == io::ErrorKind::NotFound => options,
        Err(_) => options.mode(0o600),
    };
}

#[cfg(not(unix))]
fn limit_rights(_: &mut OpenOptions, _: &Path) {}

/// Makes an empty file beside another one, under a name that nothing has yet.
fn create_beside(path: &Path) -> io::Result<(PathBuf, File)> {
    let mut options = OpenOptions::new();
    options.write(true).create_new(true);
    limit_rights(&mut options, path);
    for number in 0..100 {
        let new = path.with_extension(format!("{}-{number}.tmp", std::process::id()));
        match options.open(&new) {
            Err(error) if error.kind() == io::ErrorKind::AlreadyExists => {}
            created => return created.map(|file| (new, file)),
        }
    }
    Err(io::ErrorKind::AlreadyExists.into())
}

/// Writes the text beside the file, and gives it the real name then. No other file is touched.
pub fn replace(path: &Path, text: &str) -> io::Result<()> {
    if let Some(folder) = path.parent() {
        fs::create_dir_all(folder)?;
    }
    let (temporary, mut file) = create_beside(path)?;
    let written =
        file.write_all(text.as_bytes()).and_then(|()| file.sync_all()).and_then(|()| fs::rename(&temporary, path));
    if written.is_err() {
        let _ = fs::remove_file(&temporary);
    }
    written
}

#[cfg(all(test, unix))]
mod tests {
    use super::{read, replace};
    use std::fs::{self, Permissions};
    use std::os::unix::fs::PermissionsExt;

    #[test]
    fn a_pipe_is_no_file_to_read() {
        let folder = std::env::temp_dir().join(format!("qubix-read-{}", std::process::id()));
        fs::create_dir_all(&folder).unwrap();
        let (pipe, link) = (folder.join("game.conf"), folder.join("link.conf"));
        assert!(std::process::Command::new("mkfifo").arg(&pipe).status().unwrap().success());
        std::os::unix::fs::symlink(&pipe, &link).unwrap();
        for path in [&pipe, &link] {
            let path = path.clone();
            let (sender, answer) = std::sync::mpsc::channel();
            std::thread::spawn(move || sender.send(read(&path).map_err(|error| error.kind())));
            let answer = answer.recv_timeout(std::time::Duration::from_secs(10)).expect("it waits for the pipe");
            assert_eq!(answer, Err(std::io::ErrorKind::InvalidInput));
        }
        assert_eq!(read(&folder.join("none")).unwrap_err().kind(), std::io::ErrorKind::NotFound);
        fs::remove_dir_all(folder).unwrap();
    }

    #[test]
    fn a_private_file_stays_private() {
        let folder = std::env::temp_dir().join(format!("qubix-replace-{}", std::process::id()));
        let path = folder.join("deep/game.conf");
        replace(&path, "best 1\n").unwrap();
        for mode in [0o600, 0o640, 0o400] {
            fs::set_permissions(&path, Permissions::from_mode(mode)).unwrap();
            replace(&path, "best 2\n").unwrap();
            // The umask may take rights away, and nothing adds any.
            assert_eq!(fs::metadata(&path).unwrap().permissions().mode() & 0o777 & !mode, 0, "{mode:o}");
            assert_eq!(fs::read_to_string(&path).unwrap(), "best 2\n");
        }
        assert_eq!(fs::read_dir(folder.join("deep")).unwrap().count(), 1, "a temporary file is left");
        fs::remove_dir_all(folder).unwrap();
    }
}
