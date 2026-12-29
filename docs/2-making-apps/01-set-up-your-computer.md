# Set Up Your Computer

This page says what to install on macOS, Linux or Windows to make apps, to run the emulator, or to
build Qubix OS. You need a terminal.

## What You Need

Install only what your goal needs:

| You Want To | What to Do |
| --- | --- |
| Look at the Screens Without Building Anything | Open the [browser pages](../../README.md#try-it-on-your-computer). You need to install nothing. |
| Try Qubix OS in the Emulator | Install Zig and Rust. |
| **Make an App** in Zig, C++, Rust or OCaml | Install Zig, Rust and OCaml. Every language needs all three: Rust builds the emulator, and OCaml the `./qubix` command. |
| Put an App on a CardputerZero | Also install `adb`, and get a USB-C data cable. For an app in Rust, also run `rustup target add aarch64-unknown-linux-gnu`. |
| Put Qubix OS on a CardputerZero, from the Source | Install Zig, OCaml, `adb` and `xz`. With Rust and the same `rustup` line it also has the apps in Rust, such as Snake and Tank Battle. |
| Build the Browser Pages | Install Zig and Python 3. |

| Tool | What It Does Here | Version |
| --- | --- | --- |
| [Zig](https://ziglang.org/download/) | It builds Qubix OS and the apps, also those in C++. | Use **0.17**. The automatic builds use 0.17.0. The system also builds with 0.17.1, which was tried on macOS. |
| [Rust](https://rustup.rs) | It builds the emulator, and apps in Rust. | Install it through rustup, which fetches the version that [the emulator asks for](../../emulator/rust-toolchain.toml) by itself. |
| [OCaml](https://ocaml.org/install) with [Dune](https://dune.build) | It builds the `./qubix` command, and apps in OCaml. | Use OCaml 5. It was tried with 5.3 and 5.5. |
| [adb](https://developer.android.com/tools/releases/platform-tools) | It copies files to the device and runs commands there, over USB. Only the device needs it. | Use any recent version. |
| [xz](https://tukaani.org/xz/) | It packs the Debian package. Only `./qubix package` needs it. | Use any version. |
| [Python](https://www.python.org) | It puts the browser pages together. Only `zig build catalogue` needs it. | Use Python 3. |

The [kit](../glossary.md#making-apps) is part of this repository, so there is nothing to install for
it. The builds take room: about 2 GB for the system and 4 to 6 GB for the emulator.

### macOS

You need [Homebrew](https://brew.sh), which gives you `brew`. The full Xcode isn't needed.

```sh
xcode-select --install                            # Apple's command line tools: Git, a linker and Python
brew install zig                                  # Zig
curl --proto '=https' --tlsv1.2 -sSf https://sh.rustup.rs | sh    # Rust
brew install ocaml dune                           # OCaml, for ./qubix
brew install --cask android-platform-tools        # adb, only for a device
brew install xz                                   # only for ./qubix package
rustup target add aarch64-unknown-linux-gnu       # only for an app in Rust on a device
```

Homebrew always installs the newest Zig. When `zig version` doesn't start with 0.17, take the
archive for your Mac from the [download page of Zig](https://ziglang.org/download/) instead. Unpack
it and add its folder to `PATH`.

### Linux

These commands are for Debian 13 and Ubuntu.

1. Zig comes as an archive from its own site. At the end `zig version` prints `0.17.0`:

```sh
sudo apt update &&
sudo apt install git curl xz-utils file python3 &&
curl -fLO https://ziglang.org/download/0.17.0/zig-$(uname -m)-linux-0.17.0.tar.xz &&
printf '%s\n' "1cbe9df9f27e6b78d14ccbca43b6703a404ef79ef1c463de901d7f088d4e2026  zig-x86_64-linux-0.17.0.tar.xz" \
  "9e8d11661d4ae3bd57702a3832781e23ad151dde5798e16a5ccd503f65234ff8  zig-aarch64-linux-0.17.0.tar.xz" | sha256sum -c --ignore-missing &&
mkdir -p ~/.local &&
tar -xf zig-$(uname -m)-linux-0.17.0.tar.xz -C ~/.local &&
echo "export PATH=\"\$HOME/.local/zig-$(uname -m)-linux-0.17.0:\$PATH\"" >> ~/.profile &&
. ~/.profile &&
zig version
```

   `&&` runs the next line only if the one before it worked. `sha256sum` compares the archive with the checksums of the [download page of Zig](https://ziglang.org/download/)
   and has to say `OK`. Otherwise nothing is unpacked. fish doesn't read `~/.profile`. There, type
   `fish_add_path ~/.local/zig-$(uname -m)-linux-0.17.0` after these lines.

2. For the emulator and for apps in Rust, install a linker, the libraries for windows and sound, and
   Rust:

```sh
sudo apt install build-essential pkg-config libasound2-dev libfontconfig-dev libwayland-dev \
  libx11-xcb-dev libxkbcommon-x11-dev libvulkan1 mesa-vulkan-drivers
curl --proto '=https' --tlsv1.2 -sSf https://sh.rustup.rs | sh
. ~/.profile
```

3. For `./qubix`, install OCaml 5. Debian 13 has it:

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

4. Only for a device, install adb and let your user reach USB devices. An app in Rust also needs
   `rustup target add aarch64-unknown-linux-gnu`.

```sh
sudo apt install adb android-sdk-platform-tools-common
sudo usermod -aG plugdev $USER    # then log out and in again
```

The second package lets you use adb without root. This step comes from the
[Android documentation](https://developer.android.com/studio/run/device). It hasn't been tried with
a CardputerZero.

**Other distributions** have the same tools and libraries under other names. Only the `apt` lines
differ. None of them has been tried.

### Windows

You can build the system and the emulator. **`./qubix` is a script for a Unix shell and hasn't been
tried on Windows**, and neither have apps in C++, Rust and OCaml.

1. Run this in PowerShell:

```powershell
winget install -e --id Git.Git
winget install -e --id zig.zig --version 0.17.0
winget install -e --id Rustlang.Rustup
winget install -e --id Google.PlatformTools
```

2. Rust also needs the C++ build tools and the Windows SDK from Visual Studio. The installer of
   rustup offers to install them. The
   [rustup book](https://rust-lang.github.io/rustup/installation/windows-msvc.html) has the steps by
   hand.
3. Open a new PowerShell window, so that it finds the programs.

These commands were checked against the lists of winget, but not run.

## Get the Source

1. On the page of this repository on GitHub, choose **Code** and copy the address.
2. In a terminal, with this address:

```sh
git clone <address> qubix-os
cd qubix-os
```

Every command in this guide starts in this folder.

3. Check what your goal needs. A tool of another goal may be missing:

| For | Type This | What You See |
| --- | --- | --- |
| Everything | `zig version` | You see `0.17.0` or `0.17.1`. |
| The Emulator, and Making Apps | `cargo --version` | You see `cargo` and a number. |
| Making Apps, and the Device | `./qubix` | You see the list of its commands. The first time it takes a few seconds. This is for macOS and Linux. |
| The Device | `adb version` | You see `Android Debug Bridge` and a number. |
| `./qubix package` | `xz --version` | You see a number. |
| The Browser Pages | `python3 --version` | You see `Python 3` and a number. |

## Troubleshooting

| It Says | Do This |
| --- | --- |
| `struct 'std' has no member named 'lang'` | Zig is too old. `zig version` must start with 0.17. The same goes for another error in a `build.zig`. |
| `left out the apps in Rust` | Nothing is wrong. Install Rust if you want Snake, Tank Battle, Road Fighter, the [arcade games](../1-using-qubix-os/6-apps/25-games.md#arcade-games), Firework and Christmas Tree. For the device they also need `rustup target add aarch64-unknown-linux-gnu`. |
| ``linker `cc` not found`` | Install a C compiler, which brings the linker: `sudo apt install build-essential`, or `xcode-select --install` on macOS. |
| `The pkg-config command could not be found` | Install the libraries of the [Linux part](#linux). |
| ``can't find crate for `std` `` and `the … target may not be installed` | Run `rustup target add aarch64-unknown-linux-gnu`. |
| `exec: dune: not found` | Install OCaml and dune. If opam has them, run `eval $(opam env)` in this shell. |
| ``There is no app to run. Build the system with `zig build`, or give the path of an app.`` | Run `zig build` in the folder of the repository first. |
| `exec format error` | The program was built for the device. Start the one in `zig-out/bin` instead of `zig-out/device`. |
| `error: no such step: device` | The app is in OCaml, which has no build for the device yet. |
| `the_render_scale_changes_while_the_app_runs ... FAILED` | `cargo test` in `emulator/` says this on arm64 Linux. Build the system with `-Dmax-scale=4` first. |

**The disk is full.** The folders `zig-out`, `.zig-cache` and `emulator/target` hold only what a
build can make again. Delete them when you need the room. An app has its own `zig-out` and
`.zig-cache`.

**A message of `./qubix` or `adb`** is in
[the troubleshooting of the command](06-qubix-command.md#troubleshooting).

**Next:** [Your First App](02-your-first-app.md) · **Back:** [Making Apps](README.md)
