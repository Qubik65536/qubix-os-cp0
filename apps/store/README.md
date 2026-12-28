# Store

Store installs, updates and removes apps from two catalogues: Qubix's own and the official one of the device. [How to Use It](../../docs/1-using-qubix-os/6-apps/07-store.md) · [Design](../../docs/3-changing-qubix-os/4-apps/16-store.md)

## Parts

| File | What It Is For |
| --- | --- |
| [main.zig](src/main.zig) | It reads the environment and starts the app. |
| [store.zig](src/store.zig) | It has the screens of Qubix's catalogue, the search in both, and the change between them. |
| [source.zig](src/source.zig) | It says where Qubix's catalogue is, and downloads over HTTP for both. |
| [catalogue.zig](src/catalogue.zig), [version.zig](src/version.zig) | They read the index of Qubix's catalogue and compare its versions. |
| [lists.zig](src/lists.zig) | It makes the lists of the tabs, and ranks the matches of a search. |
| [job.zig](src/job.zig), [package.zig](src/package.zig), [installed.zig](src/installed.zig) | They download, unpack and move in an app of Qubix's catalogue. |
| [home.zig](src/home.zig) | It has the names that Qubix OS uses itself, and how many installed apps Home shows. |
| [official_screen.zig](src/official_screen.zig) | It has the screens of the official catalogue. |
| [official.zig](src/official.zig), [shelf.zig](src/shelf.zig) | They read the official registry, keep it, and compare it with what is installed. |
| [apt.zig](src/apt.zig) | It installs and removes Debian packages. |
| [reasons.zig](src/reasons.zig) | It turns errors into sentences. |
| [fixture.zig](src/fixture.zig) | It makes a catalogue for the tests. |

## How It Works

|  | Qubix's Catalogue | Official Catalogue |
| --- | --- | --- |
| List | A Text File, `index` | A JSON File, the Registry |
| App | A Tar Archive of the App's Folder | A Debian Package |
| Installed By | The Store, as the User | `apt-get`, as Root |

### Downloads

A download is a `GET` request over HTTPS with the client of Zig's standard library. It asks for no compression, so that the checksum fits the bytes. It runs as a task beside the screen, which looks at its progress on each tick. SHA-256, a **checksum**, is calculated while the bytes come. Any change of a file gives another checksum.

Only an address of the computer itself, `127.0.0.1`, `[::1]` or `localhost`, may have `http`. The app follows up to three redirects itself, because the library would also follow one from HTTPS to HTTP, and checks each address. The checksum is in the catalogue and nobody signs it, so it finds damage and not a dishonest catalogue.

### An App from Qubix's Catalogue

The comment at the top of [catalogue.zig](src/catalogue.zig) describes the index. A block with a mistake is left out, and the log says why.

1. An app with a name of Qubix OS is refused, and so is a new one when Home has its 96 apps. If the apps folder has a folder of that name without an `app.conf` of the same name, it is somebody else's. The Store stops there, before the download. The package goes into `.qubix-store`, a folder beside the apps folder.
2. Its size and SHA-256 must match the index.
3. It is unpacked there. Links, devices and paths with `..` are refused. The `app.conf` inside must have the name and version of the index and at most 2,048 bytes, as Home leaves out an app with more, and the program must be a file that isn't empty and may be run.
4. A rename moves the folder into the apps folder. An old version moves out first, and comes back if the new one cannot move in.

Removing an app first moves its folder into `.qubix-store` and then deletes it.

For each app the Store keeps **which one it saw**: the inode of the folder, the inode, size and time of the `app.conf` and of the program, and a hash of the `app.conf`. An install or update carries what the page showed, which can be a free place, and a removal what the question was about. The Store compares it before the download, right before the move and again after it. If it differs, everything stays and the page shows what is there now. Links inside are deleted and never followed, and a `.qubix-store` that is a link itself is refused.

`.qubix-store` serves every apps folder with the same parent. These rules keep one from harming another:

- One Store at a time works there. It holds a **lock** on the folder, which the kernel removes when the program ends. Another Store then changes nothing and says so.
- An app that moves out is called `old-<name>`, and the file `old-<name>.for` has the name of the apps folder that it came from. If that name is taken, a number follows, such as `old-<name>-2`.
- After an interruption, `old-<name>` goes back to that apps folder if the app is missing there, and is deleted if a [complete](../../docs/3-changing-qubix-os/3-system/15-how-apps-run.md#where-installed-apps-are) app is there. It waits while the app there is damaged. It is deleted once a new version is in place, and goes back when the damaged one is removed. Without its `.for`, with one that can't be read, or with that of another apps folder, it stays.
- Downloads, `unpack-<name>` and `gone-<name>` are deleted. Home moves an app that it removes to `removed-<name>`. It holds the same lock, but an older Qubix OS took none, so that one is deleted only after ten minutes. Anything else stays.

### The Official Catalogue

The registry is downloaded, read by a second task, and kept in a file, so the next start shows it at once. When it is older than an hour it is downloaded again. The addresses in `shelf.zig` are tried in turn. Characters that the fonts do not have are replaced or left out.

What is installed comes from `/var/lib/dpkg/status`, the list of Debian's package manager. Versions are compared by Debian's rules, with an epoch before `:` and a revision after `-`. It is read again each time the Store comes to the front. A missing file means that nothing is installed. When it can't be read, the tabs say so, and nothing is installed or removed.

An install goes through these steps:

1. The free space must be twice the size of the package and 16 MB more.
2. The package is downloaded, and its size and SHA-256 are checked.
3. `dpkg-deb -f <file> Package` must give the name that the registry has.
4. The installed version must still be the one that the page showed, or none.
5. This command runs. `--no-remove` makes `apt` stop when another package would have to go:

```sh
sudo -n LC_ALL=C DEBIAN_FRONTEND=noninteractive apt-get install -y --no-remove \
    -o Dpkg::Options::=--force-confold -o APT::Status-Fd=1 <file>
```

`sudo -n` never asks. If it wants a password, the prompt of the kit asks and the command runs again. `Status-Fd` makes `apt` report its progress in lines that the Store reads from a log file. `apt` has a process group of its own and holds a **lock** on the log, a mark that the kernel removes when it ends. So it goes on when the Store closes, and the next start deletes only the files of jobs without a lock.

Removing uses `apt-get remove -y <name>` in the same way, but that also removes the packages that need this one. So `LC_ALL=C apt-get -s remove <name>` says first what would go. The question names that, with the desktop entries that dpkg lists for the package. The same runs again right before `apt`, also after the password. When a package, a version or an entry differs, nothing goes and the question comes again.

## Files and Settings

| Path or Variable | What It Is |
| --- | --- |
| `~/.local/share/qubix/apps` | It is the apps folder. `QUBIX_APPS` names another one. |
| `~/.local/state/qubix/store` | It has `registry.json`, the last catalogue used in `catalogue`, and `job-<number>.deb` and `.log` during a job. |
| `QUBIX_STORE` | It names a folder with an index and packages. |
| `QUBIX_STORE_URL` | It gives the web address of an index. The line `store-url` in `settings.conf` does the same. |
| `QUBIX_STORE_OFFICIAL` | It gives another registry, as a file or a web address. |
| `QUBIX_LINUX_ROOT` | It names a folder that stands in for `/`. Then `apt` never runs. |
| `QUBIX_HARDWARE` | `real` lets the emulator start `sudo` and `apt`, and `none` forbids it on the device. Without it only the device may. [kit/apt.zig](../../kit/apt.zig) checks this where it starts them, and never starts the real ones in a test. |

The first of `QUBIX_STORE`, `QUBIX_STORE_URL` and `store-url` that is set counts. Without any, the catalogue is empty.

## Limits

They keep a wrong or hostile file from filling the memory or the disk.

| What | Qubix's Catalogue | Official Catalogue |
| --- | --- | --- |
| List | 64 KB, 64 Apps | 16 MB, 4,096 Apps |
| Package | 16 MB | 256 MB |
| Unpacked App | 64 MB, 64 Files | No Limit |
| Silence of the Server | 20 Seconds | 20 Seconds |
| Installed Apps | 96 on Home, 192 in the List | What Home Has Room For |

## When Something Fails

- Until the app moves in or `apt` starts, an error or Esc deletes the download, and nothing has changed.
- Nothing stops `apt` halfway. Its error is shown as a sentence, or as its own last line.
- What an interruption left in `.qubix-store` is put right at the next start. An app that was moved out comes back to the apps folder that it came from.
- If no address answers, the kept registry stays, and a notice says how old it is.
- A folder that is in the way stays as it is, and the page of the app names it.
- On a computer that is not arm64 Linux, and in the emulator, installing an official app says `Installing needs the device.`.

## Run and Test

From the folder of the repository, with the samples:

```sh
zig build
cd emulator
QUBIX_STORE=../apps/store/sample/store \
    QUBIX_STORE_OFFICIAL=../apps/store/sample/official/registry.json \
    QUBIX_LINUX_ROOT=../apps/store/sample/official \
    QUBIX_APPS=/tmp/qubix-apps cargo run -- ../zig-out/bin/qubix-store
```

```sh
./qubix test store
```

The unit tests use scripts in place of `apt-get`, `dpkg-deb` and `sudo`, and a web server inside the test. Then the built app starts without a screen, and installs and removes a sample app. `python3 apps/store/scripts/sample.py` makes the samples again.
