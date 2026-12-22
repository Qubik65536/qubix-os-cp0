# Building

This guide is for people who want to build Qubix OS, its emulator or an app of their own. It says
what to install on macOS, Linux and Windows, how to build for your computer and for the
CardputerZero, and what to do when a build stops. You need a terminal and Git, and no knowledge of
this repository. When the tools are there, [Making apps](make-apps.md) takes you to your first app.

**On this page:** [what you need](#what-you-need) · [macOS](#macos) · [Linux](#linux) ·
[Windows](#windows) · [get the source](#get-the-source) · [desktop builds](#desktop-builds) ·
[CardputerZero cross build](#cardputerzero-cross-build) ·
[what is tested where](#what-is-tested-where) · [ready-made programs](#ready-made-programs) ·
[troubleshooting](#troubleshooting)

## What you need

Install only what your goal needs:

| You want to | Install |
| --- | --- |
| look at the screens, without building anything | nothing: open the [browser pages](../README.md#try-it-on-your-computer) |
| try Qubix OS in the emulator | Zig and Rust |
| make an app in Zig, C++ or Rust with `./qubix` | Zig, Rust and OCaml |
| make an app in OCaml | the same |
| put Qubix OS or an app on a CardputerZero | also `adb` and a USB-C data cable |
| build the browser pages | Zig and Python 3 |

| Tool | What it does here | Version |
| --- | --- | --- |
| [Zig](https://ziglang.org/download/) | builds the system, the kit and the apps. It also compiles the C++ of apps, so C++ needs no other compiler | 0.17. The automatic builds use 0.17.0. The system also builds with 0.17.1, tried on macOS |
| [Rust](https://rustup.rs) | builds the emulator, and apps in Rust | through rustup, which fetches the version the emulator asks for in [rust-toolchain.toml](../emulator/rust-toolchain.toml) by itself |
| [OCaml](https://ocaml.org/install) with [dune](https://dune.build) | builds the `./qubix` command, and apps in OCaml | OCaml 5. Tried with 5.3 and 5.5 |
| [adb](https://developer.android.com/tools/releases/platform-tools) | copies files to the device and runs commands there, over USB | any recent one |

**The kit** is the library that apps are built with. It is part of this repository, so there is
nothing to install for it.

The builds take room: about 2 GB for the system and 4 to 6 GB for the emulator.
[Troubleshooting](#troubleshooting) says how to get it back.

### macOS

```sh
xcode-select --install                            # Apple's command line tools: Git and a linker
brew install zig                                  # Zig
curl --proto '=https' --tlsv1.2 -sSf https://sh.rustup.rs | sh    # Rust
brew install ocaml dune                           # OCaml, for ./qubix
brew install --cask android-platform-tools        # adb, for a device
```

`brew` is [Homebrew](https://brew.sh). It always installs the newest Zig. When `zig version` no
longer starts with 0.17, take the archive for your Mac from the
[download page of Zig](https://ziglang.org/download/) instead, unpack it and add its folder to
`PATH`. The full Xcode isn't needed.

### Linux

These commands are for Debian 13 and Ubuntu. Zig comes as an archive from its own site:

```sh
sudo apt update
sudo apt install git curl xz-utils file python3
curl -LO https://ziglang.org/download/0.17.0/zig-$(uname -m)-linux-0.17.0.tar.xz
mkdir -p ~/.local
tar -xf zig-$(uname -m)-linux-0.17.0.tar.xz -C ~/.local
echo "export PATH=\"\$HOME/.local/zig-$(uname -m)-linux-0.17.0:\$PATH\"" >> ~/.profile
. ~/.profile
zig version
```

For the emulator and for apps in Rust, install a linker, the libraries for windows and sound, and
Rust:

```sh
sudo apt install build-essential pkg-config libasound2-dev libfontconfig-dev libwayland-dev \
  libx11-xcb-dev libxkbcommon-x11-dev libvulkan1 mesa-vulkan-drivers
curl --proto '=https' --tlsv1.2 -sSf https://sh.rustup.rs | sh
. ~/.profile
```

For `./qubix`, install OCaml 5. Debian 13 has it:

```sh
sudo apt install ocaml ocaml-dune
```

Ubuntu 24.04 has OCaml 4.14, which is too old. Install it with [opam](https://ocaml.org/install),
the package manager of OCaml:

```sh
sudo apt install build-essential unzip bubblewrap
bash -c "sh <(curl -fsSL https://opam.ocaml.org/install.sh)"
opam init
eval $(opam env)
opam install dune
```

For a device: `sudo apt install adb android-sdk-platform-tools-common`. The second package lets you
use adb without root, after `sudo usermod -aG plugdev $USER` and a new login. This part comes from
the [Android documentation](https://developer.android.com/studio/run/device). It hasn't been tried
with a CardputerZero.

**Other distributions** have the same tools and libraries under other names. Only the `apt` lines
differ. Zig's archive, rustup and opam are the same. None of them has been tried.

### Windows

Run these in PowerShell:

```powershell
winget install -e --id Git.Git
winget install -e --id zig.zig --version 0.17.0
winget install -e --id Rustlang.Rustup
winget install -e --id Google.PlatformTools
```

The last one is `adb`. Rust also needs the C++ build tools and the Windows SDK from Visual Studio.
The installer of rustup offers to install them; the
[rustup book](https://rust-lang.github.io/rustup/installation/windows-msvc.html) has the steps by
hand. Open a new PowerShell window afterwards, so that it finds the programs.

On Windows you can build the system and the emulator. **`./qubix` is a script for a Unix shell and
hasn't been tried on Windows**, and neither have apps in C++, Rust and OCaml. The commands above
were checked against the lists of winget, but not run.

## Get the source

On the page of this repository on GitHub, choose **Code** and copy the address. Then:

```sh
git clone <address> qubix-os
cd qubix-os
```

Every command in this guide starts in this folder.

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
[The ./qubix command](qubix.md#open-qubix-os-on-the-device) says what they change on the device and
how to undo it.

**Without the cable.** The device also runs an SSH server. You can copy an app over the
network instead, here for a [test copy](qubix.md#three-places-for-qubix-os) of Qubix OS. For the app `my-app`, in its folder, with the user name and
address of your device:

```sh
zig build device
ssh ada@192.0.2.10 mkdir -p qubix-dev/home/.local/share/qubix/apps/my-app
scp zig-out/device/my_app ada@192.0.2.10:qubix-dev/home/.local/share/qubix/apps/my-app/app
scp app.conf icon.txt ada@192.0.2.10:qubix-dev/home/.local/share/qubix/apps/my-app/
```

For the [installed](install.md) Qubix OS leave out `qubix-dev/home/` in the paths.

The program must be called `app` there. End the app on the device before you copy it again. This was
tried between a Debian container and itself, where Qubix OS found and opened the app, but not with a
device.

## What is tested where

"Automatic" means the [build workflow](../.github/workflows/build.yml), which runs for every change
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
list is the [Debian package](install.md) for a CardputerZero.

- **macOS** blocks the programs, because they aren't signed. Allow them under **Privacy & Security**
  in System Settings, or run `xattr -dr com.apple.quarantine <folder>`.
- **macOS and Linux:** when the terminal says `Permission denied`, run
  `chmod +x qubix-*` in the folder.
- **Linux** needs the libraries of the [Linux part](#linux).

A [release workflow](../.github/workflows/release.yml) is ready to make the downloads of a first
release.

## Troubleshooting

| It says | Do this |
| --- | --- |
| `struct 'std' has no member named 'lang'`, or another error in a `build.zig` | Zig is too old. `zig version` must start with 0.17. |
| `left out christmas-tree, which needs Rust` | Nothing is wrong. Install Rust if you want this demo. For the device it also needs `rustup target add aarch64-unknown-linux-gnu`. |
| ``linker `cc` not found`` | Install a C compiler, which brings the linker: `sudo apt install build-essential`, or `xcode-select --install` on macOS. |
| `The pkg-config command could not be found` | Install the libraries of the [Linux part](#linux). |
| ``can't find crate for `std` ``, with `the … target may not be installed` | `rustup target add aarch64-unknown-linux-gnu` |
| `exec: dune: not found` | Install OCaml and dune. If opam has them, run `eval $(opam env)` in this shell. |
| ``There is no app to run. Build the system with `zig build`, or give the path of an app.`` | Run `zig build` in the folder of the repository first. |
| `exec format error` | The program was built for the device. Start the one in `zig-out/bin` instead of `zig-out/device`. |
| `error: no such step: device` | The app is in OCaml, which has no build for the device yet. |
| `index out of bounds: index 108802, len 108800` in `zig build test`, or a test of the render scale fails in the emulator | You are on arm64 Linux. Build and test the system with `-Dmax-scale=4`. |

**The disk is full.** The folders `zig-out`, `.zig-cache` and `emulator/target` hold only what a
build can make again. Delete them when you need the room. An app has its own `zig-out` and
`.zig-cache`.

**A message of `./qubix` or `adb`** is in
[the troubleshooting of the command](qubix.md#troubleshooting).

---

[README](../README.md#documentation) · [Installing](install.md) · [Using Qubix OS](user-guide.md) · **Building** · [Making apps](make-apps.md) · [The ./qubix command](qubix.md) · [How it works](how-it-works.md) · [Device](device.md)
