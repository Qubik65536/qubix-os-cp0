# Build and Test

How to build Qubix OS, the emulator and the browser pages from source, and how to test a change.

[Set Up Your Computer](../2-making-apps/01-set-up-your-computer.md) installs Zig, Rust and OCaml. For making an app, [The ./qubix Command](../2-making-apps/06-qubix-command.md) is enough. This page is for changing Qubix OS
itself.

## Desktop Builds

| Command, in the Folder of the Repository | What It Does |
| --- | --- |
| `zig build` | Builds Qubix OS and its apps for this computer, into `zig-out/bin`. |
| `cd emulator && cargo run` | Builds the emulator and opens Qubix OS in it. |
| `zig build test` | [runs the tests](#run-the-tests) |
| `zig build snapshots` | Saves the pictures of the screens again, after a change that you wanted. |
| `zig build catalogue` | Builds the [browser pages](#the-browser-pages). |

They are the same on macOS, Linux and Windows. The first build of each takes some minutes, later ones only build what changed. After a change to the system or an app, run `zig build` again and then
`cargo run`.

`left out christmas-tree, which needs Rust` is no error: this demo is written in Rust, and Home leaves its tile out.

### One Program Alone

To open a program without Home around it, give its path to the emulator:

```sh
cd emulator
cargo run -- ../zig-out/bin/qubix-calculator
```

An app from `./qubix new` has a build of its own. In its folder `zig build` makes the program in `zig-out/bin` and `zig build test` runs its tests. `zig build` calls cargo for an app in Rust and dune
for one in OCaml. A name with a hyphen, such as `my-app`, has an underscore in its program: `my_app`.

### Debug and Fast Builds

| Command | What You Get |
| --- | --- |
| `zig build` | The default, `-Doptimize=safe`: fast code that still checks for mistakes, such as reading past the end of a list. |
| `zig build -Doptimize=debug` | For a debugger. The programs are larger and slower. |
| `zig build -Doptimize=fast` | No checks. The release workflow uses it. |
| `zig build -Doptimize=small` | The smallest program. |
| `zig build -Dstrip` | Without the names of the source. About half the size, but a crash names no lines. The package uses it. |
| `cargo run --release`, In `emulator/` | A fast emulator. |

The four values of `-Doptimize` work for the system and for each app. They count for the code in Zig and C++. The Rust code of an app is always built for speed.

The largest **render scale** says how sharp text can be on a monitor: up to 4 pixels for each pixel of the device. For arm64 Linux the build takes 1, because the CardputerZero is such a computer. **On
another arm64 computer with Linux, add `-Dmax-scale=4`** to `zig build` and `zig build test` of the system. Without it the emulator shows only device pixels, and the tests fail.

### Where the Results Are

| Built With | Result |
| --- | --- |
| `zig build` | `zig-out/bin/qubix-system`, `qubix-<name>` for each built-in app, and `qubix-pinyin`. |
| `cargo build`, In `emulator/` | `emulator/target/debug/qubix-emulator`, Or `target/release` With `--release` |
| `zig build`, In an App | `zig-out/bin/<name>` in the folder of the app. |
| `zig build catalogue` | `zig-out/catalogue.html` and `zig-out/setup.html` |
| `./qubix package` | The Debian package, in `zig-out/package`. |

On Windows the programs end in `.exe`, and there is no `qubix-pinyin`. Git ignores all of these folders.

### Run the Tests

Start each line in the folder of the repository:

```sh
zig build test                              # the kit, the system and the built-in apps
zig build && cd emulator && cargo test      # the emulator, with the real system in it
cd scripts/qubix && dune test               # the ./qubix command and these documents
cd templates/zig && zig build test          # the catalogue in Zig; cpp, rust and ocaml are beside it
cd templates/starter/rust && zig build test # one starter; the others are beside it
```

`zig build test` prints nothing when all is well. Add `--summary all` to see each step. It also compares every screen with a saved picture in `system/snapshots`. When you changed a screen on purpose, run
`zig build snapshots` and look at the new pictures before you commit.

Before a commit also run `zig fmt build.zig kit system templates apps`, and in `emulator/` `cargo fmt` and `cargo clippy --all-targets -- -D warnings`.

### The Browser Pages

`zig build catalogue` makes two pages that work without a server: the catalogue of the kit's 72 demos, and the first-time setup. It needs Python 3 as `python3`, which comes with the command line tools on
macOS. [Browser catalogue](3-system/18-emulator.md#browser-catalogue) says how they are made.

## CardputerZero Cross Build

A **cross build** makes a program for another kind of computer than the one you build on. The CardputerZero runs Debian 13 on a 64-bit ARM processor, called `aarch64` or `arm64`.

**You need no cross compiler and no copy of the device's files** (a *sysroot*). Zig brings the compiler, the linker and the C and C++ libraries for arm64 Linux. Only Rust needs its own library for the device,
once:

```sh
rustup target add aarch64-unknown-linux-gnu
```

| What | Command | Result |
| --- | --- | --- |
| Qubix OS and its apps. | `zig build -Dtarget=aarch64-linux --prefix zig-out/device` | `zig-out/device/bin`. Without Rust's library it leaves out the Christmas tree. |
| One app, in its folder. | `zig build device` | `zig-out/device` |

You rarely need them: `./qubix push`, `./qubix package` and `./qubix install --device` build first. [The ./qubix command](../2-making-apps/06-qubix-command.md#send-a-test-copy) says what they change on the device and how to
undo it.

| Language of the App | The Program for the Device |
| --- | --- |
| Zig, C++ | One file with everything in it (*statically linked*), about 5 and 14 MB for the Counter app. |
| Rust | Uses the C library of the device, glibc. |
| OCaml | **No build for the device yet.** OCaml apps run in the emulator only. |

### Check the Result

`file` says what kind of program it is. For the Counter app in Zig:

```console
$ file zig-out/device/my_app
zig-out/device/my_app: ELF 64-bit LSB executable, ARM aarch64, version 1 (SYSV), statically linked, with debug_info, not stripped
```

`ELF` is the format of Linux programs, and `ARM aarch64` the processor of the device. For an app in Rust it says `dynamically linked`. Your computer can't start such a program unless it is an arm64 Linux computer
too.

### Without the USB Cable

The device also runs an SSH server, so you can copy an app over the network. For the app `my-app`, in its folder, with the user name and address of your device, and the [installed](../1-using-qubix-os/1-install.md) Qubix OS:

```sh
zig build device
ssh ada@192.0.2.10 mkdir -p .local/share/qubix/apps/my-app
scp zig-out/device/my_app ada@192.0.2.10:.local/share/qubix/apps/my-app/app
scp app.conf icon.txt ada@192.0.2.10:.local/share/qubix/apps/my-app/
```

For a [test copy](../2-making-apps/06-qubix-command.md#which-command-do-i-need) put `qubix-dev/home/` in front of `.local`. The program must be called `app` there. End the app on the device before you copy it again.

**Not tried with a device yet**, only between a Debian container and itself, where Qubix OS found and opened the app.

## What Is Tested Where

"Automatic" means the [build workflow](../../.github/workflows/build.yml), which runs for every change on GitHub's computers: Apple silicon for macOS, and 64-bit Intel for Linux and Windows. "By hand" is somebody at
a computer.

|  | macOS | Linux | Windows |
| --- | --- | --- | --- |
| The system and its tests. | By hand and automatic. | Automatic, and by hand in a Debian 13 container on arm64. | Automatic |
| The emulator: build and tests. | By hand and automatic. | Automatic, and by hand in the container. | Automatic |
| The emulator: its window. | Used every day. | **not used yet** | **not used yet** |
| Apps in Zig. | By hand and automatic. | Automatic, and by hand in the container. | Automatic |
| Apps in C++ and Rust. | By hand and automatic. | Automatic, and by hand in the container. | **not tested** |
| Apps in OCaml. | By Hand | By hand in the container. | **not tested** |
| `./qubix` | By Hand | Its tests and `package` automatic, the rest by hand in the container, without a device. | **not tested** |
| The system for the device. | By hand, and it runs on the device. | The build only. | The Build Only |
| One app for the device. | By hand. Apps in Zig and Rust run on the device. | The build only, by hand in the container. | **not tested** |

The commands for Debian were run on Dec 22, 2026 in a container of Debian 13 on arm64: the system, the emulator, their tests, and an app in each language. In a container of Ubuntu 24.04, Zig, OCaml through opam and two
apps were tried, but not the emulator. A container has no display, so nobody saw the window of the emulator. Macs with an Intel processor haven't been tried.

## How the Tests Work

- **Unit tests** cover the kit, the system and each app.
- **Snapshot tests** render each built screen and compare it with a saved picture, pixel by pixel.
- **The headless run** ([headless.zig](../../system/headless.zig)) starts the real system, sends it events and checks the frames, through both app interfaces, without a display. GPS records a walk for 15 seconds, 10 of them behind Editor,
  and must end on the same frame as a GPS that stayed in front. Then Editor is closed in the app switcher and must leave its draft. Last, a script that stands in for an official app draws over the display, and holding Esc
  must end it and bring Home back. Windows skips this.
- **Tests of `./qubix`** make a new app in each language. For the device commands they put stand-ins for `adb` and `zig` first on the `PATH` and run the real device script on a temporary folder. They never reach a real device.
- **Tests of the documents**, in the same `dune test`, look for links and anchors that lead nowhere, and for samples that don't match the code.
- **Window tests** click keys and controls of the side panel in a headless window.
- **Template comparison:** `./qubix compare` runs every demo of two or more templates with the same events and checks that their frames are the same: the four catalogues in `templates/<language>`, and the four starters in
  `templates/starter/<language>`, each also with `--fuzz 100`, a hundred runs with random keys.
- **Browser checks** run when you add `?test` to the address of a page, before any `#`. The result is at the top of the page and in the tab title. `catalogue.html?test` opens all 72 demos and their guides in both themes and searches for them
  ([checks.js](../../catalogue/checks.js)). `setup.html?test` goes through the first start on three starting systems, the lessons, the setup with its mistakes and failures, and all 24 examples, and compares the page with the real
  screens pixel by pixel ([setup-checks.js](../../catalogue/setup-checks.js)).

## Ready-made Programs

**There is no release yet.** Every automatic build keeps its programs for 90 days. GitHub gives them only to people who are signed in:

1. Open **Actions** on the page of this repository and choose **build** on the left.
2. Choose a run with a green tick.
3. Under **Artifacts**, take `qubix-emulator-macos`, `qubix-emulator-linux` or `qubix-emulator-windows`.
4. Unpack it and start `qubix-emulator`. It finds Qubix OS and its apps beside it.

`qubix-os-device` in the same list is the [Debian package](../1-using-qubix-os/1-install.md) for a CardputerZero.

| When | Do This |
| --- | --- |
| macOS blocks the programs, because they aren't signed. | Allow them under **Privacy & Security** in System Settings, or run `xattr -dr com.apple.quarantine <folder>`. |
| The terminal says `Permission denied`. | Run `chmod +x qubix-*` in the folder. |
| Linux misses a library. | Install those of the [Linux part](../2-making-apps/01-set-up-your-computer.md#linux). |

### Make a Release

A version tag such as `v0.1.0` starts the [release workflow](../../.github/workflows/release.yml). It builds the emulator for three systems, the Debian package, and `yaegi` for the device, and attaches them to a GitHub release. Started by hand, it only
builds them, to check a release before the tag.

**Next:** [Design Principles](2-design-principles.md) · **Back:** [Changing Qubix OS](README.md)
