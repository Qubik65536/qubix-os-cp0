# Build and test

## Desktop builds

### Qubix OS in the emulator

The commands are the same on macOS, Linux and Windows:

```sh
zig build        # Qubix OS and its apps, as programs for this computer
cd emulator
cargo run        # builds the emulator and opens Qubix OS in it
```

The first build of each takes some minutes, later ones only build what changed. After a change to
the system or an app, run `zig build` again and then `cargo run`.

`zig build` may say `left out christmas-tree, which needs Rust`. That is no error: this demo is
written in Rust, and Home leaves its tile out.

### One app

An app from `./qubix new` is a folder with a build of its own:

```sh
./qubix run my-app       # builds the app and Qubix OS, and opens the app in the emulator
./qubix test my-app      # its tests
```

Without `./qubix`, the same builds work in the folder of the app:

```sh
cd apps/my-app
zig build                # the program, in zig-out/bin
zig build test           # its tests
```

`zig build` calls cargo for an app in Rust and dune for one in OCaml. To open a program without Home
around it, give its path to the emulator. A name with a hyphen, such as `my-app`, has an underscore
in its program:

```sh
cd emulator
cargo run -- ../apps/my-app/zig-out/bin/my_app
```

### Debug and fast builds

| Command | What you get |
| --- | --- |
| `zig build` | the default, `-Doptimize=safe`: fast code that still checks for mistakes, such as reading past the end of a list |
| `zig build -Doptimize=debug` | for a debugger. The programs are larger and slower |
| `zig build -Doptimize=fast` | no checks. The release workflow uses it |
| `zig build -Doptimize=small` | the smallest program |
| `cargo run --release`, in `emulator/` | a fast emulator. Without `--release` it is a debug build |

The four values work for the system and for each app. They count for the code in Zig and C++. The
Rust code of an app is always built for speed.

The largest **render scale** says how sharp text can be on a monitor: up to 4 pixels for each pixel
of the device. For arm64 Linux the build takes 1, because the CardputerZero is such a computer. **On
another arm64 computer with Linux, add `-Dmax-scale=4`** to `zig build` and `zig build test` of the
system. Without it the emulator shows only device pixels, and the tests fail.

### Where the results are

| Built with | Result |
| --- | --- |
| `zig build` | `zig-out/bin/qubix-system`, and `qubix-<name>` for each built-in app beside it |
| `cargo build`, in `emulator/` | `emulator/target/debug/qubix-emulator`, or `target/release` with `--release` |
| `zig build`, in an app | `zig-out/bin/<name>` in the folder of the app |
| `zig build catalogue` | `zig-out/catalogue.html` and `zig-out/setup.html` |

On Windows the programs end in `.exe`. Git ignores all of these folders.

### Run the tests

```sh
zig build test                              # the kit, the system and the built-in apps
zig build && cd emulator && cargo test      # the emulator, with the real system in it
cd scripts/qubix && dune test               # the ./qubix command
cd templates/starter/rust && zig build test # one starter; the others are beside it
```

Start each line in the folder of the repository. `zig build test` prints nothing when all is well;
add `--summary all` to see each step. It also compares every screen with a saved picture. When you
changed a screen on purpose, `zig build snapshots` saves the new pictures. Look at them before you
commit.

### The browser pages

```sh
zig build catalogue
```

This makes two pages that work without a server: the catalogue of the kit's 72 demos and the
first-time setup. Open them in a browser. The build needs Python 3 as `python3`, which comes with
the command line tools on macOS.

## CardputerZero cross build

A **cross build** makes a program for another kind of computer than the one you build on. The
CardputerZero runs Debian 13 on a 64-bit ARM processor, called `aarch64` or `arm64`.

**You need no SDK, no cross compiler and no copy of the device's files** (a *sysroot*). Zig brings
the compiler, the linker and the C and C++ libraries for arm64 Linux. The kit talks to Linux itself,
for the display and the keys. Only Rust needs its own library for the device, once:

```sh
rustup target add aarch64-unknown-linux-gnu
```

### The whole system

```sh
zig build -Dtarget=aarch64-linux --prefix zig-out/device
```

The programs are in `zig-out/device/bin`. Without Rust's library the build leaves out the Christmas
tree and says so. You rarely need this command: `./qubix push` runs it for you.

### One app

In the folder of the app:

```sh
zig build device
```

| Language | The program in `zig-out/device` |
| --- | --- |
| Zig, C++ | one file with everything in it (*statically linked*), about 5 and 14 MB for the Counter app |
| Rust | uses the C library of the device, glibc. It needs Rust's library for the device, as above |
| OCaml | **no build for the device yet.** OCaml apps run in the emulator only |

### Check the result

`file` says what kind of program it is. For the Counter app in Zig:

```console
$ file zig-out/device/my_app
zig-out/device/my_app: ELF 64-bit LSB executable, ARM aarch64, version 1 (SYSV), statically linked, with debug_info, not stripped
```

`ELF` is the format of Linux programs, and `ARM aarch64` the processor of the device. For an app in
Rust it says `dynamically linked`. Your computer can't start such a program unless it is an arm64
Linux computer too.

### Put it on the device

Switch ADB on in the Settings of the device, set the side switch to **Slave**, connect the right USB-C port, and check that
`adb devices` lists it.

```sh
./qubix push                      # only if Qubix OS isn't installed there: a test copy
./qubix install --device my-app   # your app, as often as you like
```

Both build first, so you can skip the commands above.
[The ./qubix command](../make/commands.md#send-a-test-copy) says what they change on the device and
how to undo it.

**Without the cable.** The device also runs an SSH server. You can copy an app over the
network instead, here for a [test copy](../make/commands.md#which-command-do-i-need) of Qubix OS. For the app `my-app`, in its folder, with the user name and
address of your device:

```sh
zig build device
ssh ada@192.0.2.10 mkdir -p qubix-dev/home/.local/share/qubix/apps/my-app
scp zig-out/device/my_app ada@192.0.2.10:qubix-dev/home/.local/share/qubix/apps/my-app/app
scp app.conf icon.txt ada@192.0.2.10:qubix-dev/home/.local/share/qubix/apps/my-app/
```

For the [installed](../use/install.md) Qubix OS leave out `qubix-dev/home/` in the paths.

The program must be called `app` there. End the app on the device before you copy it again. This was
tried between a Debian container and itself, where Qubix OS found and opened the app, but not with a
device.

## What is tested where

"Automatic" means the [build workflow](../../.github/workflows/build.yml), which runs for every change
on GitHub's computers: Apple silicon for macOS, and 64-bit Intel for Linux and Windows. "By hand" is
somebody at a computer.

| | macOS | Linux | Windows |
| --- | --- | --- | --- |
| The system and its tests | by hand and automatic | automatic; by hand in a Debian 13 container on arm64 | automatic |
| The emulator: build and tests | by hand and automatic | automatic, and by hand in the container | automatic |
| The emulator: its window | used every day | **not used yet** | **not used yet** |
| Apps in Zig | by hand and automatic | automatic, and by hand in the container | automatic |
| Apps in C++ and Rust | by hand and automatic | automatic, and by hand in the container | **not tested** |
| Apps in OCaml | by hand | by hand in the container | **not tested** |
| `./qubix` | by hand | its tests and `package` automatic; the rest by hand in the container, without a device | **not tested** |
| The system for the device | by hand; it runs on the device | the build only | the build only |
| One app for the device | by hand; apps in Zig and Rust run on the device | the build only, by hand in the container | **not tested** |

The commands for Debian were run on Dec 22, 2026 in a container of Debian 13 on arm64: the system,
the emulator, their tests, and an app in each language. In a container of Ubuntu 24.04, Zig, OCaml
through opam and two apps were tried, but not the emulator. A container has no display, so nobody
saw the window of the emulator. Macs with an Intel processor haven't been tried.

## Ready-made programs

**There is no release yet.** Every automatic build keeps its programs for 90 days. GitHub gives them
only to people who are signed in:

1. Open **Actions** on the page of this repository and choose **build** on the left.
2. Choose a run with a green tick.
3. Under **Artifacts**, take `qubix-emulator-macos`, `qubix-emulator-linux` or
   `qubix-emulator-windows`.

Unpack it and start `qubix-emulator`. It finds Qubix OS and its apps beside it. `qubix-os-device` in the same
list is the [Debian package](../use/install.md) for a CardputerZero.

- **macOS** blocks the programs, because they aren't signed. Allow them under **Privacy & Security**
  in System Settings, or run `xattr -dr com.apple.quarantine <folder>`.
- **macOS and Linux:** when the terminal says `Permission denied`, run
  `chmod +x qubix-*` in the folder.
- **Linux** needs the libraries of the [Linux part](../make/set-up.md#linux).

A [release workflow](../../.github/workflows/release.yml) is ready to make the downloads of a first
release.

## How the tests work

- **Unit tests** cover the kit, the home screen, the keyboard layers and the protocol.
- **Snapshot tests** render each built screen and compare it pixel by pixel with a saved image.
  The [planned tool sketches](apps/README.md#tools-in-the-first-version) are outside these tests.
- **Integration tests** start the real system as a child process, send it events and check the frames, through
  both app interfaces. [headless.zig](../../system/headless.zig) runs the system with GPS and Editor beside it: GPS
  records a walk for 15 seconds, 10 of them behind Editor, and must end on the same frame as a GPS that stayed in
  front. Then Editor is closed in the switcher and must leave its draft. Last, a script that stands in for an
  official app draws over the display, and holding Esc must end it and bring Home back.
- **Tests of `./qubix`**, `dune test` in `scripts/qubix`, make a new app in each language and check
  that the samples and names in this document match the code. For the device commands they put
  stand-ins for `adb` and `zig` first on the `PATH` and run the real device script on a temporary
  folder. They never reach a real device.
- **Window tests** click keys and panel controls in a headless window.
- **Template comparison**: `./qubix compare` runs every demo of two or more templates with the
  same events and checks that their frames are the same: the four catalogues in
  `templates/<language>`, and the four starters in `templates/starter/<language>`, each also
  with `--fuzz 100`.
- **Browser checks** run when you append `?test` to the catalogue URL
  before any `#` fragment. The result appears at the top of the page
  and in the tab title. They check the index of all 72 entries and their sources, search by
  public names in any spelling, open every entry and its guide in both themes, reach demos with
  the device's keys, and check a reset, a state picked in a guide, ticks, a device event and the
  live launcher. Open `setup.html?test` for the
  [setup checks](../../catalogue/setup-checks.js). These cover three starting systems,
  all three cube faces, completing and skipping the keyboard guide,
  automatic recaps for all 24 examples, pausing and resuming, bilingual input,
  validation and failure recovery. A separate pass reads the highlighted
  action, sends browser key events or uses the on-screen control, and
  checks the visible instructions for stray design notes. It tries the
  switcher, closing an app in it, GPS recording behind Editor, the Files keys,
  selecting in Editor, file switching, remote Escape and the camera controls.
  For all 24 exercises, the checks compare the
  visible app area before the first key with the full-size app. In both themes they check the space between the last key hint
  and the completion mark. They exercise all four screen timeouts, Quick Controls,
  a misplaced number and cancelling a swap without opening help.
  The checks also compare the preview pixel by
  pixel with direct launcher input in both themes, including page turns,
  typing, locking and returning to the same query or app. A timed press
  in Messages checks that locking leaves Chat open and a tap opens Radio.

See [Build and test](../../README.md#build-and-test) for the commands.
